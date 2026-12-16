// gemini-ai — Edge Function for The Quest Table (DM tools item 1).
// One site-wide AI connection: the host's Gemini key lives in
// Supabase Vault, and this function is the only path that loads it.
// The browser never sees the key. Design:
// DM-STORY-CREATOR-DESIGN.md, Stage 2 call path. Migration:
// migrations/ai-vault-edge-function.sql.
//
// Actions (POST, JSON body, caller's JWT in Authorization):
//   status   -> { ok, has_key, enabled } for the caller's account.
//   generate -> { ok, text } or { ok: false, message }. Body:
//               { prompt, json?, campaign_id? }. Checks the caller
//               is signed in, the host's connection is on, the
//               paid-host rule, campaign membership when a
//               campaign_id is given, and the rate limits, then
//               calls Gemini with the host's key. The key comes
//               from Vault; a row saved before the Vault cutover
//               still has the old plaintext copy, which is used
//               until the host re-saves the key (the cutover).
//   save_key -> { ok } or { ok: false, message }. Body: { api_key }.
//               Validates the key with one small Gemini call, then
//               stores it in Vault and clears the old plaintext
//               copy. This is the cutover step.
//   clear_key -> { ok }. Deletes the Vault secret and the row.
//
// The key is never logged. Rate limits and the paid rule live here,
// in one clearly-marked place each. A 429 from Gemini is never
// retried; a 503 is retried once after 2 seconds (same rules as
// the app's old direct path).

import { createClient } from "jsr:@supabase/supabase-js@2";

const GEMINI_MODEL = "gemini-3.5-flash-lite";
const GEMINI_API_URL =
  "https://generativelanguage.googleapis.com/v1beta/models/" +
  GEMINI_MODEL +
  ":generateContent";

// Rate limits. The per-minute limit is burst protection and
// lives here: a story draft, parse, or checklist check is one
// call each; a DM drafts a handful of times per session, never
// hundreds, and 30 in a minute stops a runaway loop from
// hammering the key in seconds. The per-day limit is the key
// owner's daily cap, and it does NOT live here: it is a column
// on the owner's ai_connections row (daily_cap, default 500),
// set by the owner in Settings (AI usage). There is no
// hardcoded fallback and no ceiling in the code, so a host with
// a large AI subscription can set a high cap and run multiple
// campaigns without the code imposing a ceiling of its own. If
// the cap is missing or not a positive number, no daily cap is
// enforced. Both are per owner (the account that saved the
// key), rolling windows, counted in the ai_usage_log table.
// The image flag (allow_images, default false, same row) keeps
// the key chat only: no image action runs unless the owner has
// allowed it in Settings.
const RATE_LIMIT_PER_MINUTE = 30;

// Paid-host rule (Nathan, 2026-12-01): attaching an API key
// requires a paid subscription, but a paying subscriber pays
// nothing extra to attach a key, it is part of the subscription;
// a free account cannot attach a key. Until subscriptions exist
// this check starts OPEN (allow), so Nathan's own key keeps
// working. When subscriptions are built, check the caller's
// subscription here and return false for a free account. Do not
// invent a subscriptions table.
const PAID_CHECK_OPEN = true;

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SUPABASE_ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
const SUPABASE_SERVICE_ROLE_KEY =
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";

const corsHeaders: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type, x-quest-client-contract",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

type AiResult = { ok: boolean; text?: string; message?: string };

function jsonResponse(status: number, body: Record<string, unknown>): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

// One Gemini call. Retries once on a 503 (model unavailable),
// never loops on a 429 (rate limit). Returns plain messages the
// app can show as-is.
async function geminiGenerate(
  promptText: string,
  useJson: boolean,
  key: string,
  retried: boolean,
): Promise<AiResult> {
  const body: Record<string, unknown> = {
    contents: [{ parts: [{ text: promptText }] }],
  };
  if (useJson) {
    body.generationConfig = { responseMimeType: "application/json" };
  }
  let res: Response;
  try {
    res = await fetch(GEMINI_API_URL, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "x-goog-api-key": key,
      },
      body: JSON.stringify(body),
    });
  } catch (_e) {
    return {
      ok: false,
      message: "Gemini could not be reached. Check the connection and try again.",
    };
  }
  if (res.status === 401 || res.status === 403) {
    return {
      ok: false,
      message: "That key was not accepted. Check the key in Settings and save it again.",
    };
  }
  if (res.status === 429) {
    return {
      ok: false,
      message: "Gemini is rate limited right now. Wait a little and try again.",
    };
  }
  if (res.status === 503) {
    if (!retried) {
      await new Promise((r) => setTimeout(r, 2000));
      return geminiGenerate(promptText, useJson, key, true);
    }
    return {
      ok: false,
      message: "Gemini is unavailable right now. Try again in a bit.",
    };
  }
  if (!res.ok) {
    return { ok: false, message: "Gemini returned an error. Try again in a bit." };
  }
  let parsed: { candidates?: Array<{ content?: { parts?: Array<{ text?: string }> } }> };
  try {
    parsed = await res.json();
  } catch (_e) {
    return {
      ok: false,
      message: "Gemini sent back something unreadable. Try again.",
    };
  }
  let text = "";
  try {
    const parts = parsed.candidates?.[0]?.content?.parts ?? [];
    text = parts.map((p) => p.text || "").join("");
  } catch (_e) {
    text = "";
  }
  if (!text) {
    return { ok: false, message: "Gemini sent back nothing. Try again." };
  }
  return { ok: true, text };
}

async function paidHostAllowed(_userId: string): Promise<boolean> {
  if (PAID_CHECK_OPEN) return true;
  // Subscriptions check goes here when they exist: return false
  // for a free account (attaching a key needs a paid plan).
  return false;
}

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return jsonResponse(405, { ok: false, message: "POST only." });
  }

  // The caller is whoever the JWT says, verified here. The service
  // client below is only ever scoped by that verified id, never by
  // an id the caller supplies in the body.
  const authHeader = req.headers.get("Authorization") ?? "";
  const userClient = createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
    global: { headers: { Authorization: authHeader } },
  });
  const {
    data: { user },
    error: authError,
  } = await userClient.auth.getUser();
  if (authError || !user) {
    return jsonResponse(401, { ok: false, message: "Sign in first." });
  }
  const service = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch (_e) {
    return jsonResponse(400, { ok: false, message: "Bad request." });
  }
  const action = typeof body.action === "string" ? body.action : "";

  // The caller's connection row. maybeSingle: no row is a normal
  // answer (no key saved), not an error.
  const { data: row } = await service
    .from("ai_connections")
    .select("vault_secret_id, api_key, enabled, daily_cap, allow_images")
    .eq("owner_id", user.id)
    .limit(1)
    .maybeSingle();

  if (action === "status") {
    return jsonResponse(200, {
      ok: true,
      has_key: !!(row?.vault_secret_id || row?.api_key),
      enabled: row ? row.enabled !== false : true,
    });
  }

  if (action === "save_key") {
    const key = typeof body.api_key === "string" ? body.api_key.trim() : "";
    if (!key || key.length > 512) {
      return jsonResponse(400, { ok: false, message: "Paste a key first." });
    }
    if (!(await paidHostAllowed(user.id))) {
      return jsonResponse(402, {
        ok: false,
        message:
          "Connecting an AI needs a paid subscription. A key is part of the paid plan, at no extra cost.",
      });
    }
    // Validate with one small test call before storing anything,
    // so a bad key is caught here and never saved.
    const check = await geminiGenerate("Say hello in three words.", false, key, false);
    if (!check.ok) {
      return jsonResponse(400, { ok: false, message: check.message });
    }
    // One database call: the ai_key_save wrapper stores the key
    // in Vault and points the row at it in a single transaction,
    // clearing the old plaintext copy. That clear is the cutover
    // for keys saved the old way. A save cannot leave an orphaned
    // secret or a stale row.
    const { data: secretId, error: saveError } = await service.rpc("ai_key_save", {
      p_owner: user.id,
      p_secret: key,
    });
    if (saveError || !secretId) {
      return jsonResponse(500, {
        ok: false,
        message: "Could not save the key. Check the connection and try again.",
      });
    }
    return jsonResponse(200, { ok: true });
  }

  if (action === "clear_key") {
    // One database call: the ai_key_clear wrapper deletes the
    // Vault secret and the row together, so a clear cannot leave
    // a stale row the plaintext fallback would resurrect.
    const { error: clearError } = await service.rpc("ai_key_clear", {
      p_owner: user.id,
    });
    if (clearError) {
      return jsonResponse(500, {
        ok: false,
        message: "Could not clear the key. Check the connection and try again.",
      });
    }
    return jsonResponse(200, { ok: true });
  }

  // Image generation is off unless the key owner allows it.
  // The key is chat only by default, so it cannot be spent on
  // pictures without the DM's say-so. The flag lives on the
  // owner's ai_connections row (allow_images), checked here
  // server-side on every image action, never just by hiding the
  // UI. No image action exists yet; this gates one when it is
  // added.
  if (action === "generate_image") {
    if (!row || row.allow_images !== true) {
      return jsonResponse(403, {
        ok: false,
        message: "Image generation is switched off. The key owner can allow it in Settings, AI usage.",
      });
    }
    return jsonResponse(400, { ok: false, message: "Image generation is not available yet." });
  }

  if (action !== "generate") {
    return jsonResponse(400, { ok: false, message: "Unknown action." });
  }

  // --- generate ---
  if (!row) {
    return jsonResponse(200, {
      ok: false,
      message:
        "No AI key is saved on your account. Save one in Settings, or use the copy and paste option below.",
    });
  }
  if (row.enabled === false) {
    return jsonResponse(200, {
      ok: false,
      message: "The AI is switched off on your account. Turn it on in Settings, Your AI.",
    });
  }
  if (!(await paidHostAllowed(user.id))) {
    return jsonResponse(402, {
      ok: false,
      message:
        "Connecting an AI needs a paid subscription. A key is part of the paid plan, at no extra cost.",
    });
  }
  // Campaign calls run on the host's key for everyone in the
  // campaign, so the caller must be a member of that campaign.
  // Story drafting passes no campaign_id and skips this check:
  // the caller is the host, using their own key.
  const campaignId = typeof body.campaign_id === "string" ? body.campaign_id : "";
  if (campaignId) {
    const { data: member } = await service
      .from("campaign_members")
      .select("role")
      .eq("campaign_id", campaignId)
      .eq("user_id", user.id)
      .limit(1)
      .maybeSingle();
    if (!member) {
      return jsonResponse(403, {
        ok: false,
        message: "You are not a member of that campaign.",
      });
    }
  }
  const prompt = typeof body.prompt === "string" ? body.prompt : "";
  if (!prompt.trim() || prompt.length > 100000) {
    return jsonResponse(400, { ok: false, message: "Nothing to ask the AI." });
  }
  const useJson = body.json === true;

  // Rate limits (the per-minute limit lives in the constants at
  // the top; the daily cap comes from the owner's ai_connections
  // row, read below).
  // Reserve this call's slot first, then count including it: a
  // call proceeds only while the count after its own insert is
  // within the limit, so concurrent calls cannot both slip under
  // the same limit. A call that errors still counts, and a retry
  // loop cannot hammer the key. A rejected call keeps its row,
  // so it still counts against later calls.
  const now = Date.now();
  const minuteAgo = new Date(now - 60 * 1000).toISOString();
  const dayAgo = new Date(now - 24 * 60 * 60 * 1000).toISOString();
  await service
    .from("ai_usage_log")
    .insert({ owner_id: user.id, action: "generate" });
  const { count: lastMinute } = await service
    .from("ai_usage_log")
    .select("id", { count: "exact", head: true })
    .eq("owner_id", user.id)
    .gte("created_at", minuteAgo);
  if ((lastMinute ?? 0) > RATE_LIMIT_PER_MINUTE) {
    return jsonResponse(429, {
      ok: false,
      code: "rate_limited",
      message: "Too many AI calls in the last minute. Wait a little and try again.",
    });
  }
  // The daily cap comes from the owner's ai_connections row
  // (daily_cap), set by the owner in Settings (default 500).
  // There is no hardcoded fallback: if the cap is missing or
  // not a positive number, no daily cap is enforced, so a host
  // with a large AI subscription can set a high cap and run as
  // much as they want, and the code never imposes a ceiling of
  // its own.
  const capRaw = row.daily_cap;
  const capParsed = typeof capRaw === "number" ? capRaw : Number.parseInt(String(capRaw ?? ""), 10);
  const dailyCap = Number.isFinite(capParsed) && capParsed > 0 ? capParsed : null;
  const { count: lastDay } = await service
    .from("ai_usage_log")
    .select("id", { count: "exact", head: true })
    .eq("owner_id", user.id)
    .gte("created_at", dayAgo);
  if (dailyCap !== null && (lastDay ?? 0) > dailyCap) {
    return jsonResponse(429, {
      ok: false,
      code: "rate_limited",
      message: "Today's AI limit for this account is reached. Try again tomorrow.",
    });
  }
  // Prune old rows so the log does not grow forever. A failure
  // here is not worth failing the call over.
  try {
    await service
      .from("ai_usage_log")
      .delete()
      .lt("created_at", new Date(now - 2 * 24 * 60 * 60 * 1000).toISOString());
  } catch (_e) {
    // Ignore pruning failures.
  }

  // Load the key: Vault first, the old plaintext column only for
  // rows saved before the cutover.
  let key = "";
  if (row.vault_secret_id) {
    const { data: vaultKey } = await service.rpc("ai_key_read", {
      p_owner: user.id,
      p_secret_id: row.vault_secret_id,
    });
    if (typeof vaultKey === "string" && vaultKey) key = vaultKey;
  }
  if (!key && row.api_key) key = row.api_key;
  if (!key) {
    return jsonResponse(200, {
      ok: false,
      message:
        "No AI key is saved on your account. Save one in Settings, or use the copy and paste option below.",
    });
  }

  const result = await geminiGenerate(prompt, useJson, key, false);
  return jsonResponse(200, result);
});
