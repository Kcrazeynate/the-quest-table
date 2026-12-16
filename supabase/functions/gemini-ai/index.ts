// gemini-ai — Edge Function for The Quest Table (DM tools item 1).
// One site-wide AI connection: the host's Gemini key lives in
// Supabase Vault, and this function is the only path that loads it.
// The browser never sees the key. Design:
// DM-STORY-CREATOR-DESIGN.md, Stage 2 call path. Migration:
// migrations/ai-vault-edge-function.sql.
//
// Actions (POST, JSON body, caller's JWT in Authorization):
//   status   -> { ok, has_key, enabled } for the caller's account.
//               With a campaign_id: the same two booleans for the
//               EFFECTIVE campaign connection (plus is_own and
//               via_fallback), so a member can see whether the
//               campaign AI can run without ever seeing anyone's
//               row. Members only.
//   generate -> { ok, text } or { ok: false, message }. Body:
//               { prompt, json?, campaign_id? }. Checks the caller
//               is signed in, the connection is on, the paid-host
//               rule, campaign membership when a campaign_id is
//               given, and the rate limits, then calls Gemini.
//               With a campaign_id the call runs on the CAMPAIGN
//               HOST's connection (host = campaigns.owner_id):
//               the host's key, enabled flag, daily cap, image
//               flag, and usage log. ONE fallback (Nathan,
//               2026-12-12): only when the campaign owner has NO
//               KEY CONNECTED AT ALL, the call falls back to the
//               TABLE owner's connection (table =
//               campaigns.party_id, owner = parties.created_by,
//               the app's own isTableHost definition) — and only
//               while that owner still SITS at the table: a key
//               can only ever serve a table its owner currently
//               sits at (Nathan, 2026-12-12), so a table creator
//               who has left the table is not its host for key
//               purposes and the fallback never reaches back to
//               them. The call then runs on that host's key,
//               switch, cap, image flag, and bill. A campaign
//               owner whose key is switched off
//               or at its daily cap NEVER triggers the fallback —
//               off means off, cap means cap. Without a
//               campaign_id the call runs on the caller's own
//               connection, exactly as before. The key comes from
//               Vault; a row saved before the Vault cutover still
//               has the old plaintext copy, which is used until
//               the host re-saves the key (the cutover). Every
//               usage row also records the acting caller
//               (actor_id), so a host can see which member spent
//               a call (Nathan, 2026-12-12; column added by
//               migrations/ai-usage-log-actor.sql).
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

type AiConnectionRow = {
  vault_secret_id: string | null;
  api_key: string | null;
  enabled: boolean | null;
  daily_cap: unknown;
  allow_images: boolean | null;
};

// The helpers below only ever call .from() on the service
// client; a narrow structural type keeps that honest without
// fighting the client's generics.
// deno-lint-ignore no-explicit-any
type ServiceClient = { from: (table: string) => any };

// One owner's connection row (service role; the caller of this
// helper has already established who may spend it). maybeSingle:
// no row is a normal answer (no key saved), not an error.
async function loadConnection(
  service: ServiceClient,
  ownerId: string,
): Promise<AiConnectionRow | null> {
  const { data } = await service
    .from("ai_connections")
    .select("vault_secret_id, api_key, enabled, daily_cap, allow_images")
    .eq("owner_id", ownerId)
    .limit(1)
    .maybeSingle();
  return (data as AiConnectionRow | null) ?? null;
}

// Whether userId belongs to the campaign. The one membership
// check every campaign-scoped action runs before anything about
// the host's connection is read or spent.
async function isCampaignMember(
  service: ServiceClient,
  campaignId: string,
  userId: string,
): Promise<boolean> {
  const { data: member } = await service
    .from("campaign_members")
    .select("role")
    .eq("campaign_id", campaignId)
    .eq("user_id", userId)
    .limit(1)
    .maybeSingle();
  return !!member;
}

// "Has a key connected at all" — a row exists and points at a
// key (a Vault secret, or the pre-cutover plaintext copy). This
// is purely about the key's EXISTENCE, never its state: a key
// that is switched off or at its daily cap is still connected,
// and must never trigger the table-owner fallback.
function connectionHasKey(row: AiConnectionRow | null): boolean {
  return !!(row && (row.vault_secret_id || row.api_key));
}

// The campaign's owner and its table link. Null fields when the
// campaign does not exist or has no owner / no table recorded.
async function loadCampaignRef(
  service: ServiceClient,
  campaignId: string,
): Promise<{ ownerId: string | null; partyId: string | null }> {
  const { data: camp } = await service
    .from("campaigns")
    .select("owner_id, party_id")
    .eq("id", campaignId)
    .limit(1)
    .maybeSingle();
  const c = camp as { owner_id?: unknown; party_id?: unknown } | null;
  return {
    ownerId: typeof c?.owner_id === "string" && c.owner_id ? c.owner_id : null,
    partyId: typeof c?.party_id === "string" && c.party_id ? c.party_id : null,
  };
}

// The table's owner is whoever created the table
// (parties.created_by) — the app's own isTableHost definition —
// but ONLY while that person still sits at the table. Nathan
// (2026-12-12): "It should never go back to a person not at the
// table." The general principle, which governs every host
// resolution in this file: a key can only ever serve a table
// its owner currently sits at. "Sits at the table" is the
// schema's real membership structure — a party_members row for
// (party_id, user_id), the very rows the app's loadMyParties
// builds a user's table list from — so a creator who has left
// the table (their party_members row is gone) is not its host
// for key purposes: this returns null for them, the fallback
// never fires on their connection, and no refusal or status
// ever names them as a host who could cover or connect a key.
async function tableHostId(
  service: ServiceClient,
  partyId: string,
): Promise<string | null> {
  const { data: party } = await service
    .from("parties")
    .select("created_by")
    .eq("id", partyId)
    .limit(1)
    .maybeSingle();
  const creator = (party as { created_by?: unknown } | null)?.created_by;
  if (typeof creator !== "string" || !creator) return null;
  const { data: seat } = await service
    .from("party_members")
    .select("role")
    .eq("party_id", partyId)
    .eq("user_id", creator)
    .limit(1)
    .maybeSingle();
  return seat ? creator : null;
}

type CampaignConnection = {
  // The effective connection row; null when no key is connected
  // for this campaign anywhere.
  row: AiConnectionRow | null;
  // Whose connection pays (the effective row's owner). Null
  // exactly when row is null.
  ownerId: string | null;
  // "campaign": the campaign owner's connection. "table": the
  // table owner's connection, covering by fallback. "none": no
  // key connected anywhere.
  source: "campaign" | "table" | "none";
  campaignOwnerId: string | null;
  // A table owner exists who is not the campaign owner AND
  // still sits at the table (so a fallback COULD have applied,
  // and the no-key wording can name both hosts). A departed
  // creator never sets this: they are not this table's host.
  distinctTableOwner: boolean;
};

// Resolve which connection serves a campaign call. The
// campaign owner's connection is primary. ONLY when the
// campaign owner has no key connected at all (no row, or a row
// pointing at no key) does the table owner's connection cover
// instead — never when the campaign owner's key is switched
// off or at its cap, because connectionHasKey ignores state.
// And the "table owner" here is the table's creator WHO STILL
// SITS AT THE TABLE (see tableHostId): a key can only ever
// serve a table its owner currently sits at, so a creator who
// has left yields no fallback and no table host to name — the
// campaign is treated exactly as if its table had no host.
// The caller must already have been proven a member; this
// helper only ever reads, and only ids derived server-side
// from the campaign row can influence the result.
async function resolveCampaignConnection(
  service: ServiceClient,
  campaignId: string,
  callerId: string,
  callerRow: AiConnectionRow | null,
): Promise<CampaignConnection> {
  const rowFor = (ownerId: string): Promise<AiConnectionRow | null> =>
    ownerId === callerId
      ? Promise.resolve(callerRow)
      : loadConnection(service, ownerId);
  const ref = await loadCampaignRef(service, campaignId);
  if (ref.ownerId !== null) {
    const primary = await rowFor(ref.ownerId);
    if (connectionHasKey(primary)) {
      return {
        row: primary,
        ownerId: ref.ownerId,
        source: "campaign",
        campaignOwnerId: ref.ownerId,
        distinctTableOwner: false,
      };
    }
  }
  // The campaign owner has no key connected at all (or there
  // is no campaign owner): the one fallback, to the table
  // owner's connection. tableHostId returns the creator only
  // while they still sit at the table, so a departed creator
  // produces no fallback here and distinct stays false — no
  // wording downstream can name them as this table's host.
  const tableOwner = ref.partyId !== null
    ? await tableHostId(service, ref.partyId)
    : null;
  const distinct = tableOwner !== null && tableOwner !== ref.ownerId;
  if (distinct) {
    const fallback = await rowFor(tableOwner);
    if (connectionHasKey(fallback)) {
      return {
        row: fallback,
        ownerId: tableOwner,
        source: "table",
        campaignOwnerId: ref.ownerId,
        distinctTableOwner: true,
      };
    }
  }
  return {
    row: null,
    ownerId: null,
    source: "none",
    campaignOwnerId: ref.ownerId,
    distinctTableOwner: distinct,
  };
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
  const row = await loadConnection(service, user.id);

  if (action === "status") {
    // Campaign-scoped status: a member asking about a campaign
    // gets the EFFECTIVE connection's two booleans (never the
    // row, never the key), so the campaign surfaces can say
    // whether the AI can run here and whose switch controls
    // it. The effective connection is the campaign owner's, or
    // — only when the campaign owner has no key connected at
    // all — the table owner's covering by fallback
    // (via_fallback says which). Non-members learn nothing.
    const statusCampaignId =
      typeof body.campaign_id === "string" ? body.campaign_id : "";
    if (statusCampaignId) {
      if (!(await isCampaignMember(service, statusCampaignId, user.id))) {
        return jsonResponse(403, {
          ok: false,
          message: "You are not a member of that campaign.",
        });
      }
      const eff = await resolveCampaignConnection(
        service,
        statusCampaignId,
        user.id,
        row,
      );
      return jsonResponse(200, {
        ok: true,
        has_key: connectionHasKey(eff.row),
        enabled: eff.row ? eff.row.enabled !== false : true,
        // When a connection covers, is_own says whether it is
        // the caller's. When nothing covers, it keeps the
        // original meaning: the caller is the campaign owner.
        is_own: eff.ownerId !== null
          ? eff.ownerId === user.id
          : eff.campaignOwnerId === user.id,
        via_fallback: eff.source === "table",
        // A table owner exists who is not the campaign owner
        // AND still sits at the table — a departed creator is
        // never reported as cover, or as a host who could
        // connect a key here. Only consulted by the app when
        // nothing covers (in every other state it is exact
        // where it matters), so the no-key wording can name
        // both hosts truthfully — and never invent a table
        // host for a table-less campaign.
        has_table_host: eff.distinctTableOwner,
      });
    }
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

  if (action !== "generate" && action !== "generate_image") {
    return jsonResponse(400, { ok: false, message: "Unknown action." });
  }

  // --- Whose connection pays for this call? ---
  // No campaign_id: the caller's own connection, exactly as
  // before (story drafting, Settings tests). With a campaign_id:
  // the CAMPAIGN HOST's connection (campaigns.owner_id), with
  // the one fallback to the TABLE owner's connection when the
  // campaign owner has no key connected at all (see
  // resolveCampaignConnection). The caller must be a member of
  // the campaign — checked first, before anything about any
  // host's connection is read, so a non-member learns nothing
  // about it and spends nothing. When the caller IS the
  // connection's owner (the campaign host on their primary
  // connection, or the table host covering their own table),
  // the effective connection is simply their own row and the
  // wording stays the own one.
  const campaignId = typeof body.campaign_id === "string" ? body.campaign_id : "";
  let connRow: AiConnectionRow | null = row;
  let connOwner = user.id;
  // Which wording family the refusals below use: "own" (the
  // caller's own connection), "campaign" (the campaign host's),
  // "table" (the table host's, covering by fallback), or "none"
  // (no key connected for this campaign anywhere).
  let wording: "own" | "campaign" | "table" | "none" = "own";
  let noKeyNamesBothHosts = false;
  if (campaignId) {
    if (!(await isCampaignMember(service, campaignId, user.id))) {
      return jsonResponse(403, {
        ok: false,
        message: "You are not a member of that campaign.",
      });
    }
    const eff = await resolveCampaignConnection(service, campaignId, user.id, row);
    if (eff.ownerId !== null) {
      connRow = eff.row;
      connOwner = eff.ownerId;
      wording = eff.ownerId === user.id ? "own" : eff.source;
    } else {
      // No key connected for this campaign anywhere. The
      // campaign owner themself gets the own wording (it is
      // their key to connect); a member gets the host wording,
      // naming the table host too when there is one to name.
      connRow = null;
      wording = eff.campaignOwnerId === user.id ? "own" : "none";
      noKeyNamesBothHosts = eff.distinctTableOwner;
    }
  }

  // Refusal wording. A member spending someone else's
  // connection gets messages that name the host whose
  // connection it is as the one who can change things; the
  // own-connection path keeps its original wording.
  const hostNoKeyMessage =
    "This campaign's host has not connected an AI key yet. The host can connect one in Settings, Your AI. Until then the AI cannot run for this campaign.";
  const bothHostsNoKeyMessage =
    "This campaign's host has not connected an AI key yet, and neither has this table's host. The campaign's host can connect one in Settings, Your AI. Until then the AI cannot run for this campaign.";
  const noKeyMessage =
    wording === "own"
      ? "No AI key is saved on your account. Save one in Settings, or use the copy and paste option below."
      : wording === "campaign"
      ? hostNoKeyMessage
      : wording === "table"
      ? // The covering row claims a key that would not load —
        // the same broken-key edge the primary path has always
        // answered with its no-key text. Both hosts are named:
        // neither has a usable key for this campaign.
        bothHostsNoKeyMessage
      : // "none": name both hosts when there is a distinct
        // table owner to name, else the campaign host alone.
        noKeyNamesBothHosts
      ? bothHostsNoKeyMessage
      : hostNoKeyMessage;
  const offMessage =
    wording === "table"
      ? "This table's host has the AI switched off. The table host can turn it on in Settings, Your AI."
      : wording === "campaign"
      ? "This campaign's host has the AI switched off. The host can turn it on in Settings, Your AI."
      : "The AI is switched off on your account. Turn it on in Settings, Your AI.";
  const capMessage =
    wording === "table"
      ? "Today's AI limit on this table's host account is reached. It resets tomorrow, or the table host can raise it in Settings, AI usage."
      : wording === "campaign"
      ? "Today's AI limit on this campaign's host account is reached. It resets tomorrow, or the host can raise it in Settings, AI usage."
      : "Today's AI limit for this account is reached. Try again tomorrow.";

  // Image generation is off unless the key owner allows it.
  // The key is chat only by default, so it cannot be spent on
  // pictures without the owner's say-so. The flag lives on the
  // owner's ai_connections row (allow_images), checked here
  // server-side on every image action, never just by hiding the
  // UI. For a campaign call the owner is the host. No image
  // action exists yet; this gates one when it is added.
  if (action === "generate_image") {
    if (!connRow || connRow.allow_images !== true) {
      return jsonResponse(403, {
        ok: false,
        message: wording === "table"
          ? "Image generation is switched off. This table's host can allow it in Settings, AI usage."
          : wording === "campaign" || wording === "none"
          ? "Image generation is switched off. This campaign's host can allow it in Settings, AI usage."
          : "Image generation is switched off. The key owner can allow it in Settings, AI usage.",
      });
    }
    return jsonResponse(400, { ok: false, message: "Image generation is not available yet." });
  }

  // --- generate ---
  if (!connRow) {
    return jsonResponse(200, { ok: false, message: noKeyMessage });
  }
  if (connRow.enabled === false) {
    return jsonResponse(200, { ok: false, message: offMessage });
  }
  if (!(await paidHostAllowed(connOwner))) {
    return jsonResponse(402, {
      ok: false,
      message:
        "Connecting an AI needs a paid subscription. A key is part of the paid plan, at no extra cost.",
    });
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
  // Usage is counted against the connection's owner: for a
  // campaign call that is the host (the campaign owner, or the
  // table owner when the fallback is covering), whoever
  // actually asked. The row also records the acting caller
  // (actor_id, migrations/ai-usage-log-actor.sql) so the owner
  // can see which member spent the call; the counts and caps
  // stay the owner's either way, which is what the limits
  // enforce.
  await service
    .from("ai_usage_log")
    .insert({ owner_id: connOwner, action: "generate", actor_id: user.id });
  const { count: lastMinute } = await service
    .from("ai_usage_log")
    .select("id", { count: "exact", head: true })
    .eq("owner_id", connOwner)
    .gte("created_at", minuteAgo);
  if ((lastMinute ?? 0) > RATE_LIMIT_PER_MINUTE) {
    return jsonResponse(429, {
      ok: false,
      code: "rate_limited",
      message: "Too many AI calls in the last minute. Wait a little and try again.",
    });
  }
  // The daily cap comes from the connection owner's
  // ai_connections row (daily_cap), set by the owner in Settings
  // (default 500). There is no hardcoded fallback: if the cap is
  // missing or not a positive number, no daily cap is enforced,
  // so a host with a large AI subscription can set a high cap
  // and run as much as they want, and the code never imposes a
  // ceiling of its own.
  const capRaw = connRow.daily_cap;
  const capParsed = typeof capRaw === "number" ? capRaw : Number.parseInt(String(capRaw ?? ""), 10);
  const dailyCap = Number.isFinite(capParsed) && capParsed > 0 ? capParsed : null;
  const { count: lastDay } = await service
    .from("ai_usage_log")
    .select("id", { count: "exact", head: true })
    .eq("owner_id", connOwner)
    .gte("created_at", dayAgo);
  if (dailyCap !== null && (lastDay ?? 0) > dailyCap) {
    return jsonResponse(429, {
      ok: false,
      code: "rate_limited",
      message: capMessage,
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
  // rows saved before the cutover. The Vault read is scoped to
  // the connection's owner (the host, for a campaign call).
  let key = "";
  if (connRow.vault_secret_id) {
    const { data: vaultKey } = await service.rpc("ai_key_read", {
      p_owner: connOwner,
      p_secret_id: connRow.vault_secret_id,
    });
    if (typeof vaultKey === "string" && vaultKey) key = vaultKey;
  }
  if (!key && connRow.api_key) key = connRow.api_key;
  if (!key) {
    return jsonResponse(200, { ok: false, message: noKeyMessage });
  }

  const result = await geminiGenerate(prompt, useJson, key, false);
  return jsonResponse(200, result);
});
