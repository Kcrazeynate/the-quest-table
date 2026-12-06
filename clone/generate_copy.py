#!/usr/bin/env python3
"""Generate clone copy SQL from prod catalogs/data (prod read-only).
Redacts ai_connections.api_key/vault_secret_id and push_subscriptions
endpoint/p256dh/auth. Fake auth users reuse prod UUIDs."""
import json, subprocess, pathlib
OUT = pathlib.Path(__file__).parent
MGMT = str(pathlib.Path.home()/"workspace/dnd-hub/mgmt_query.py")

def q(sql):
    p = subprocess.run(["python3", MGMT, sql], capture_output=True, text=True, timeout=300)
    txt = p.stdout.strip()
    if not txt:
        raise SystemExit(f"empty response for {sql[:80]}: {p.stderr}")
    return json.loads(txt)

def scalar(sql):
    rows = q(sql)
    return rows[0]["s"] or ""

sections = {}

sections["01_tables"] = scalar("""
select string_agg(stmt, E'\\n' order by relname) as s from (
 select c.relname, format('create table public.%I (%s);', c.relname,
  (select string_agg(format('%I %s%s%s', a.attname, format_type(a.atttypid,a.atttypmod),
     case when a.attnotnull then ' not null' else '' end,
     case when d.adbin is not null then ' default '||pg_get_expr(d.adbin,d.adrelid) else '' end),
     ', ' order by a.attnum)
   from pg_attribute a left join pg_attrdef d on d.adrelid=a.attrelid and d.adnum=a.attnum
   where a.attrelid=c.oid and a.attnum>0 and not a.attisdropped)) as stmt
 from pg_class c join pg_namespace n on n.oid=c.relnamespace
 where n.nspname='public' and c.relkind='r') t""")

sections["02_functions"] = "set check_function_bodies = off;\n" + scalar("""
select string_agg(pg_get_functiondef(p.oid)||';', E'\\n' order by p.proname, pg_get_function_identity_arguments(p.oid)) as s
from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public'""")

# fake auth users
users = [
 ("b9544048-5add-48bf-b465-24cd339c5bb0","clone-nathan@example.com"),
 ("3872e26d-70db-400d-a1cc-126d91e80654","clone-angela@example.com"),
 ("91918c14-5d6c-4891-b111-4883b56329e7","clone-rick@example.com"),
]
auth = ["-- fake users, password CloneTest123! (clone only)"]
for uid,email in users:
    auth.append(f"""insert into auth.users (instance_id,id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at,confirmation_token,recovery_token,email_change_token_new,email_change)
values ('00000000-0000-0000-0000-000000000000','{uid}','authenticated','authenticated','{email}',extensions.crypt('CloneTest123!',extensions.gen_salt('bf')),now(),'{{"provider":"email","providers":["email"]}}','{{}}',now(),now(),'','','','')
on conflict (id) do nothing;
insert into auth.identities (provider_id,user_id,identity_data,provider,last_sign_in_at,created_at,updated_at)
values ('{uid}','{uid}',jsonb_build_object('sub','{uid}','email','{email}','email_verified',true),'email',now(),now(),now())
on conflict do nothing;""")
sections["03_auth_users"] = "\n".join(auth)

tables = q("select json_agg(tablename order by tablename) as j from pg_tables where schemaname='public'")[0]["j"]
redact = {"ai_connections":{"api_key":None,"vault_secret_id":None},
          "push_subscriptions":{"endpoint":"https://example.invalid/clone","p256dh":"clone-redacted","auth":"clone-redacted"}}
data_parts, counts = [], {}
for t in tables:
    rows = q(f'select coalesce(jsonb_agg(to_jsonb(tbl_row)),\'[]\'::jsonb) as j from public."{t}" tbl_row')[0]["j"]
    counts[t]=len(rows)
    for i,r in enumerate(rows):
        for k,v in redact.get(t,{}).items():
            if k in r: r[k]=v
        if t=="push_subscriptions": r["endpoint"]=f"https://example.invalid/clone-{i}"
    if rows:
        payload = json.dumps(rows)
        assert "$clonejson$" not in payload
        data_parts.append(f"insert into public.\"{t}\" select * from jsonb_populate_recordset(null::public.\"{t}\", $clonejson${payload}$clonejson$::jsonb);")
    print(t, len(rows))
sections["04_data"] = "\n".join(data_parts)

sections["05_constraints"] = scalar("""
select string_agg(format('alter table public.%I add constraint %I %s;', c.relname, con.conname, pg_get_constraintdef(con.oid)), E'\\n'
 order by case con.contype when 'p' then 0 when 'u' then 1 when 'c' then 2 else 3 end, c.relname, con.conname) as s
from pg_constraint con join pg_class c on c.oid=con.conrelid join pg_namespace n on n.oid=c.relnamespace
where n.nspname='public'""")

sections["06_indexes"] = scalar("""
select coalesce(string_agg(pg_get_indexdef(i.indexrelid)||';', E'\\n' order by ic.relname),'') as s
from pg_index i join pg_class ic on ic.oid=i.indexrelid join pg_class c on c.oid=i.indrelid
join pg_namespace n on n.oid=c.relnamespace
where n.nspname='public' and not exists (select 1 from pg_constraint con where con.conindid=i.indexrelid)""")

sections["07_triggers_rls"] = scalar("""
select coalesce(string_agg(pg_get_triggerdef(t.oid)||';', E'\\n' order by t.tgname),'') as s
from pg_trigger t join pg_class c on c.oid=t.tgrelid join pg_namespace n on n.oid=c.relnamespace
where n.nspname='public' and not t.tgisinternal""") + "\n" + scalar("""
select string_agg(format('alter table public.%I enable row level security;', relname), E'\\n' order by relname) as s
from pg_class c join pg_namespace n on n.oid=c.relnamespace
where n.nspname='public' and c.relkind='r' and c.relrowsecurity""")

sections["08_policies"] = scalar("""
select string_agg(format('create policy %I on public.%I as %s for %s to %s%s%s;',
 policyname, tablename, permissive, lower(cmd),
 (select string_agg(quote_ident(r),', ') from unnest(roles) r),
 case when qual is not null then ' using ('||qual||')' else '' end,
 case when with_check is not null then ' with check ('||with_check||')' else '' end),
 E'\\n' order by tablename, policyname) as s from pg_policies where schemaname='public'""")

# grants: schema, tables, columns, functions (revoke defaults first for functions? keep exact via revoke all from public/anon/auth/service then grant)
grant_sql = """
with g as (
 select 'schema' kind, n.nspname::text obj, null::text col, a.grantee, a.privilege_type, a.is_grantable
 from pg_namespace n, aclexplode(n.nspacl) a where n.nspname='public' and n.nspacl is not null
 union all
 select 'table', c.relname::text, null, a.grantee, a.privilege_type, a.is_grantable
 from pg_class c join pg_namespace n on n.oid=c.relnamespace, aclexplode(c.relacl) a
 where n.nspname='public' and c.relkind='r' and c.relacl is not null
 union all
 select 'column', c.relname::text, att.attname::text, a.grantee, a.privilege_type, a.is_grantable
 from pg_class c join pg_namespace n on n.oid=c.relnamespace
 join pg_attribute att on att.attrelid=c.oid and att.attnum>0 and att.attacl is not null,
 aclexplode(att.attacl) a where n.nspname='public' and c.relkind='r'
 union all
 select 'function', p.oid::regprocedure::text, null, a.grantee, a.privilege_type, a.is_grantable
 from pg_proc p join pg_namespace n on n.oid=p.pronamespace, aclexplode(p.proacl) a
 where n.nspname='public' and p.proacl is not null
)
select coalesce(string_agg(stmt, E'\\n' order by kind,obj,col,grantee,privilege_type),'') as s from (
 select *, format('grant %s%s on %s %s to %s%s;',
   privilege_type,
   case when kind='column' then format(' (%I)',col) else '' end,
   case kind when 'schema' then 'schema' when 'function' then 'function' else 'table' end,
   case kind when 'schema' then 'public' when 'function' then 'public.'||obj else format('public.%I',obj) end,
   case when grantee=0 then 'public' else quote_ident(pg_get_userbyid(grantee)) end,
   case when is_grantable then ' with grant option' else '' end) stmt
 from g where grantee<>0 or true) x
where pg_get_userbyid(grantee) is distinct from 'postgres' or grantee=0"""
revokes = scalar("""
select string_agg(format('revoke execute on function public.%s from public, anon, authenticated, service_role;', p.oid::regprocedure::text), E'\\n' order by p.proname) as s
from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public'""")
sections["09_grants"] = revokes + "\n" + scalar(grant_sql)
# NOTE: after 09, apply 09b_grant_fix.sql (targeted table revokes +
# PUBLIC execute for prod null-ACL functions) for effective-privilege parity.

# default privileges
sections["10_default_privileges"] = scalar("""
select coalesce(string_agg(format('alter default privileges %s%s grant %s on %s to %s%s;',
 case when d.defaclrole<>0 then 'for role '||quote_ident(pg_get_userbyid(d.defaclrole))||' ' else '' end,
 case when d.defaclnamespace<>0 then 'in schema '||quote_ident((select nspname from pg_namespace where oid=d.defaclnamespace))||' ' else '' end,
 a.privilege_type,
 case d.defaclobjtype when 'r' then 'tables' when 'S' then 'sequences' when 'f' then 'functions' when 'T' then 'types' when 'n' then 'schemas' end,
 case when a.grantee=0 then 'public' else quote_ident(pg_get_userbyid(a.grantee)) end,
 case when a.is_grantable then ' with grant option' else '' end), E'\\n'),'') as s
from pg_default_acl d, aclexplode(d.defaclacl) a""")

for name, sql in sections.items():
    (OUT/f"{name}.sql").write_text(sql+"\n")
    print(name, len(sql))
(OUT/"prod_counts.json").write_text(json.dumps(counts,indent=1))
full = "\n\n".join(f"-- {k}\n{v}" for k,v in sections.items())
(OUT/"clone-copy.sql").write_text(full+"\n")
print("clone-copy.sql", len(full), "total rows", sum(counts.values()))
