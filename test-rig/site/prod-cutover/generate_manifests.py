#!/usr/bin/env python3
import subprocess, json, collections, os
OUT=os.path.expanduser('~/workspace/dnd-hub/prod-cutover')
def q(sql):
    open('/tmp/prod_q.sql','w').write(sql)
    r=subprocess.run(['python3','/tmp/prod_mgmt.py','query','/tmp/prod_q.sql'],capture_output=True,text=True,timeout=300)
    try: return json.loads(r.stdout)
    except Exception: raise SystemExit(f"query failed: {r.stdout[:500]} {r.stderr[:500]}")
tables=q("select grantee, table_name, privilege_type, is_grantable from information_schema.role_table_grants where table_schema='public' and grantee in ('anon','authenticated') order by grantee, table_name, privilege_type")
cols=q("select grantee, table_name, column_name, privilege_type, is_grantable from information_schema.role_column_grants where table_schema='public' and grantee in ('anon','authenticated') order by grantee, table_name, column_name, privilege_type")
funcs=q("""select case when a.grantee=0 then 'PUBLIC' else a.grantee::regrole::text end as grantee,
 p.oid::regprocedure::text as sig, a.privilege_type, a.is_grantable
 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 cross join lateral aclexplode(coalesce(p.proacl, acldefault('f',p.proowner))) a
 where n.nspname='public' and (a.grantee=0 or a.grantee::regrole::text in ('anon','authenticated'))
 order by grantee, sig""")
# sig from regprocedure includes schema? strip public.
for f in funcs: f['sig']=f['sig'].removeprefix('public.')
json.dump({'tables':tables,'columns':cols,'functions':funcs},open(f'{OUT}/acl-snapshot.json','w'),indent=1)
print('tables',len(tables),'cols',len(cols),'funcs',len(funcs))
print([f for f in funcs if 'set_party_active' in f['sig']])

HELPERS={'is_admin()','is_campaign_member(uuid)','is_party_member(uuid)'}
# PAUSE
lines=['-- generated pause manifest prod cutover','begin;']
g=collections.defaultdict(list)
for t in tables:
    if t['privilege_type']!='SELECT': g[(t['grantee'],t['table_name'])].append(t['privilege_type'])
for (gr,tn),ps in sorted(g.items()):
    lines.append(f'revoke {",".join(sorted(ps))} on table public."{tn}" from {gr};')
for c in cols:
    if c['privilege_type']!='SELECT':
        lines.append(f'revoke {c["privilege_type"]} ("{c["column_name"]}") on table public."{c["table_name"]}" from {c["grantee"]};')
for f in funcs:
    if f['grantee']=='authenticated' and f['sig'] in HELPERS: continue
    lines.append(f"revoke execute on function public.{f['sig']} from {f['grantee'].lower()};")
lines.append('commit;')
open(f'{OUT}/pause-manifest.sql','w').write('\n'.join(lines)+'\n')

# REOPEN transformed: no TRUNCATE/TRIGGER/REFERENCES, no campaigns DELETE, function sig updates
SIGMAP={'set_party_active_campaign(uuid,uuid,text)':'set_party_active_campaign(uuid,uuid,text,uuid)',
'create_party_campaign(uuid,text,text,text)':'create_party_campaign(uuid,text,text,text,uuid)'}
# check actual old sigs present
print('func sigs sample', [f['sig'] for f in funcs if 'create_party_campaign' in f['sig'] or 'bring' in f['sig'] or 'move_char' in f['sig']])
lines=['-- generated Phase B reopen manifest prod','begin;']
g=collections.defaultdict(list)
for t in tables:
    p=t['privilege_type']
    if p in ('TRUNCATE','TRIGGER','REFERENCES'): continue
    if t['table_name']=='campaigns' and p=='DELETE': continue
    g[(t['grantee'],t['table_name'])].append(p)
for (gr,tn),ps in sorted(g.items()):
    lines.append(f'grant {",".join(sorted(ps))} on table public."{tn}" to {gr};')
for c in cols:
    p=c['privilege_type']
    if p in ('TRUNCATE','TRIGGER','REFERENCES'): continue
    if c['table_name']=='campaigns' and p=='DELETE': continue
    lines.append(f'grant {p} ("{c["column_name"]}") on table public."{c["table_name"]}" to {c["grantee"]};')
for f in funcs:
    if f['grantee']=='authenticated' and f['sig'] in HELPERS: continue
    sig=SIGMAP.get(f['sig'],f['sig'])
    lines.append(f"grant execute on function public.{sig} to {f['grantee'].lower()};")
for sig in ['create_character_at_table(uuid, jsonb)','leave_table_character(uuid)','create_quest(uuid, text, text)','set_quest_status(uuid, text)','reassign_quest(uuid, uuid)']:
    lines.append(f'grant execute on function public.{sig} to authenticated;')
lines.append('commit;')
open(f'{OUT}/reopen-manifest.sql','w').write('\n'.join(lines)+'\n')

# counts snapshot
tnames=q("select table_name from information_schema.tables where table_schema='public' and table_type='BASE TABLE' order by 1")
counts={}
for r in tnames:
    tn=r['table_name']
    counts[tn]=q(f'select count(*)::int as n from public."{tn}"')[0]['n']
json.dump(counts,open(f'{OUT}/prod_counts.json','w'),indent=1)
print(counts)
