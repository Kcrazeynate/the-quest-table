#!/usr/bin/env python3
"""Nightly production backup export for The Quest Table.

Reads the PRODUCTION Supabase project (ref lstaouwvgalwceswnwvi) through the
existing production helper (prod_mgmt.py, Management API SQL). READ-ONLY:
every statement this script issues is a SELECT.

What it does:
  1. Enumerates every BASE TABLE in the public schema from
     information_schema (no hard-coded table list).
  2. Exports each table's full contents to a per-table JSON file, paged
     (500 rows per query, ordered by ctid), and verifies the number of
     rows written equals a count(*) taken in the same run. Any mismatch,
     error, or unparseable response fails the run loudly (exit 1).
  3. Captures a definitions snapshot (function definitions, triggers,
     RLS policies) as SQL text.
  4. Writes backups/production/<YYYY-MM-DD>/ plus a manifest.json with
     per-table row counts and sizes, and a <YYYY-MM-DD>.zip beside it
     (the zip is what gets mirrored to Nathan's PC).
  5. Retention: keeps the newest 14 dated backups, prunes older ones
     (never the one just written).
  6. Updates mirror-state.json: dates exported but not yet mirrored are
     listed under "pending" so the next run can catch the PC mirror up.

Usage: export_backup.py [--date YYYY-MM-DD]   (default: today, local time)
Exit: 0 on success, 1 on any failure (message on stderr).
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import zipfile
from datetime import datetime

BASE = os.path.dirname(os.path.abspath(__file__))
PROD_DIR = os.path.join(BASE, "production")
HELPER = os.path.expanduser(
    "~/workspace/dnd-hub/achievement-rehearsal/2026-12-08-prod-run/prod_mgmt.py"
)
MIRROR_STATE = os.path.join(BASE, "mirror-state.json")
PAGE_SIZE = 500
KEEP = 14


def fail(msg):
    print(f"BACKUP FAILED: {msg}", file=sys.stderr)
    sys.exit(1)


def run_query(sql):
    """Run one SELECT through prod_mgmt.py; return parsed JSON rows.

    The helper's exit code is not trusted (it can be 1 even when data came
    back); the returned body is the success signal. Anything unparseable
    is a hard failure.
    """
    fd, path = tempfile.mkstemp(prefix="backup-q-", suffix=".sql")
    try:
        with os.fdopen(fd, "w") as fh:
            fh.write(sql)
        proc = subprocess.run(
            [sys.executable, HELPER, "query", path],
            capture_output=True, text=True, timeout=600,
        )
    finally:
        try:
            os.unlink(path)
        except OSError:
            pass
    out = (proc.stdout or "").strip()
    if not out:
        fail(f"empty response from helper for query: {sql[:120]}")
    try:
        data = json.loads(out)
    except json.JSONDecodeError:
        fail(f"unparseable response from helper: {out[:300]}")
    if isinstance(data, dict) and ("message" in data or "error" in data):
        fail(f"database error for query {sql[:120]}: {json.dumps(data)[:300]}")
    if not isinstance(data, list):
        fail(f"unexpected response shape for query {sql[:120]}: {out[:300]}")
    return data


def qident(name):
    return '"' + name.replace('"', '""') + '"'


def export_table(table, dest_dir):
    rows_count = run_query(
        f"select count(*)::bigint as n from public.{qident(table)}"
    )
    total = int(rows_count[0]["n"])
    out_path = os.path.join(dest_dir, f"{table}.json")
    written = 0
    with open(out_path, "w", encoding="utf-8") as fh:
        fh.write("[\n")
        first = True
        offset = 0
        while written < total:
            page = run_query(
                f"select to_jsonb(t) as j from public.{qident(table)} t "
                f"order by ctid limit {PAGE_SIZE} offset {offset}"
            )
            if not page:
                break
            for row in page:
                if not first:
                    fh.write(",\n")
                json.dump(row["j"], fh, ensure_ascii=False)
                first = False
                written += 1
            offset += PAGE_SIZE
        fh.write("\n]\n")
    if written != total:
        fail(
            f"table {table}: wrote {written} rows but count(*) says {total} "
            "(truncated or changed mid-export)"
        )
    return {"table": table, "rows": total, "file": f"{table}.json",
            "bytes": os.path.getsize(out_path)}


def definitions_snapshot(dest_dir):
    parts = []
    errors = []

    def add_section(title, sql, key="line"):
        try:
            rows = run_query(sql)
            parts.append(f"\n-- ===== {title} ({len(rows)}) =====\n")
            for r in rows:
                parts.append(str(r[key]) + "\n")
            return len(rows)
        except SystemExit:
            raise
        except Exception as exc:  # run_query fails via SystemExit; keep guard
            errors.append(f"{title}: {exc}")
            return 0

    counts = {}
    counts["functions"] = add_section(
        "FUNCTIONS",
        "select pg_get_functiondef(p.oid) as line from pg_proc p "
        "join pg_namespace n on n.oid = p.pronamespace "
        "where n.nspname = 'public' order by p.proname",
    )
    counts["triggers"] = add_section(
        "TRIGGERS",
        "select pg_get_triggerdef(t.oid) as line from pg_trigger t "
        "join pg_class c on c.oid = t.tgrelid "
        "join pg_namespace n on n.oid = c.relnamespace "
        "where n.nspname = 'public' and not t.tgisinternal order by 1",
    )
    counts["rls_flags"] = add_section(
        "ROW LEVEL SECURITY FLAGS",
        "select '-- ' || relname || ': RLS ' || "
        "case when relrowsecurity then 'ENABLED' else 'disabled' end || "
        "', FORCE ' || case when relforcerowsecurity then 'on' else 'off' end "
        "as line from pg_class c join pg_namespace n "
        "on n.oid = c.relnamespace where n.nspname = 'public' "
        "and c.relkind = 'r' order by relname",
    )
    counts["policies"] = add_section(
        "RLS POLICIES",
        "select 'CREATE POLICY ' || quote_ident(policyname) || ' ON ' || "
        "quote_ident(schemaname) || '.' || quote_ident(tablename) || "
        "' AS ' || permissive || ' FOR ' || cmd || ' TO ' || "
        "array_to_string(roles, ', ') || "
        "' USING (' || coalesce(qual, 'true') || ')' || "
        "case when with_check is null then '' else "
        "' WITH CHECK (' || with_check || ')' end || ';' as line "
        "from pg_policies where schemaname = 'public' order by tablename, policyname",
    )
    out_path = os.path.join(dest_dir, "definitions.sql")
    with open(out_path, "w", encoding="utf-8") as fh:
        fh.write("-- The Quest Table production definitions snapshot\n")
        fh.write(f"-- Captured {datetime.now().isoformat(timespec='seconds')}\n")
        fh.writelines(parts)
    return {"file": "definitions.sql", "bytes": os.path.getsize(out_path),
            "counts": counts, "errors": errors}


def prune(keep_date):
    dated = []
    for name in os.listdir(PROD_DIR):
        full = os.path.join(PROD_DIR, name)
        if os.path.isdir(full) and len(name) == 10 and name[4] == "-":
            dated.append(name)
    dated.sort(reverse=True)
    removed = []
    for old in dated[KEEP:]:
        if old == keep_date:
            continue
        shutil.rmtree(os.path.join(PROD_DIR, old), ignore_errors=True)
        zip_path = os.path.join(PROD_DIR, old + ".zip")
        if os.path.exists(zip_path):
            os.unlink(zip_path)
        removed.append(old)
    return removed


def update_mirror_state(new_date, removed):
    state = {"mirrored": {}, "pending": []}
    if os.path.exists(MIRROR_STATE):
        try:
            with open(MIRROR_STATE, encoding="utf-8") as fh:
                state = json.load(fh)
        except (json.JSONDecodeError, OSError):
            pass
    mirrored = state.get("mirrored", {})
    existing = sorted(
        name for name in os.listdir(PROD_DIR)
        if os.path.isdir(os.path.join(PROD_DIR, name))
        and len(name) == 10 and name[4] == "-"
    )
    state["pending"] = [d for d in existing if d not in mirrored]
    state["last_export"] = new_date
    state["pruned"] = [d for d in state.get("pruned", []) if d not in removed] + removed
    with open(MIRROR_STATE, "w", encoding="utf-8") as fh:
        json.dump(state, fh, indent=2)
    return state


def main():
    date = None
    if len(sys.argv) > 2 and sys.argv[1] == "--date":
        date = sys.argv[2]
    if not date:
        date = datetime.now().strftime("%Y-%m-%d")
    os.makedirs(PROD_DIR, exist_ok=True)
    staging = os.path.join(PROD_DIR, f".staging-{date}-{os.getpid()}")
    if os.path.exists(staging):
        shutil.rmtree(staging)
    os.makedirs(staging)
    try:
        tables = [
            r["table_name"]
            for r in run_query(
                "select table_name from information_schema.tables "
                "where table_schema = 'public' and table_type = 'BASE TABLE' "
                "order by table_name"
            )
        ]
        if not tables:
            fail("information_schema returned no public tables")
        entries = []
        total_rows = 0
        for t in tables:
            e = export_table(t, staging)
            entries.append(e)
            total_rows += e["rows"]
            print(f"  {t}: {e['rows']} rows")
        defs = definitions_snapshot(staging)
        manifest = {
            "date": date,
            "exported_at": datetime.now().isoformat(timespec="seconds"),
            "source": "production (lstaouwvgalwceswnwvi), public schema",
            "tables": entries,
            "table_count": len(entries),
            "total_rows": total_rows,
            "definitions": defs,
        }
        with open(os.path.join(staging, "manifest.json"), "w", encoding="utf-8") as fh:
            json.dump(manifest, fh, indent=2)
        manifest["total_bytes"] = sum(
            os.path.getsize(os.path.join(staging, f)) for f in os.listdir(staging)
        )
        with open(os.path.join(staging, "manifest.json"), "w", encoding="utf-8") as fh:
            json.dump(manifest, fh, indent=2)

        final_dir = os.path.join(PROD_DIR, date)
        if os.path.exists(final_dir):
            shutil.rmtree(final_dir)
        os.rename(staging, final_dir)

        zip_path = os.path.join(PROD_DIR, date + ".zip")
        if os.path.exists(zip_path):
            os.unlink(zip_path)
        with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED) as zf:
            for name in sorted(os.listdir(final_dir)):
                zf.write(os.path.join(final_dir, name), arcname=f"{date}/{name}")

        removed = prune(date)
        state = update_mirror_state(date, removed)
        print(
            f"BACKUP OK {date}: {len(entries)} tables, {total_rows} rows, "
            f"{manifest['total_bytes']} bytes; zip {os.path.getsize(zip_path)} bytes; "
            f"pruned {removed or 'none'}; mirror pending: {state['pending']}"
        )
        return 0
    except SystemExit:
        shutil.rmtree(staging, ignore_errors=True)
        raise
    except Exception as exc:
        shutil.rmtree(staging, ignore_errors=True)
        fail(str(exc))


if __name__ == "__main__":
    sys.exit(main())
