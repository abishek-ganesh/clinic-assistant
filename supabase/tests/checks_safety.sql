-- Assertions about the whole public schema, so they also cover tables and functions that
-- later migrations add: row level security is on everywhere, the two client roles (anon,
-- authenticated) can reach nothing, and a new table or sequence starts out closed to them.
-- Why it matters: the Supabase URL and the publishable key are not secrets, so anything
-- those roles can reach, anyone on the internet can reach.
\set ON_ERROR_STOP on
do $$
declare
  r record;
begin
  for r in
    select c.relname
      from pg_class c join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'public' and c.relkind in ('r', 'p') and not c.relrowsecurity
  loop
    raise exception 'table public.% has row level security off', r.relname;
  end loop;

  for r in
    select c.relname, role.name as role_name
      from pg_class c join pg_namespace n on n.oid = c.relnamespace,
           (values ('anon'), ('authenticated')) as role(name)
     where n.nspname = 'public'
       and ((c.relkind in ('r', 'p', 'v', 'm', 'f') and has_table_privilege(role.name, c.oid,
              'select, insert, update, delete, truncate, references, trigger'))
         or (c.relkind = 'S' and has_sequence_privilege(role.name, c.oid,
              'usage, select, update')))
  loop
    raise exception '% has a privilege on public.%', r.role_name, r.relname;
  end loop;

  -- has_function_privilege also sees what a role gets through PUBLIC, which is how a new
  -- function is open to everyone until its migration revokes that
  for r in
    select p.oid::regprocedure as signature, role.name as role_name
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace,
           (values ('anon'), ('authenticated')) as role(name)
     where n.nspname = 'public' and has_function_privilege(role.name, p.oid, 'execute')
  loop
    raise exception '% can execute %', r.role_name, r.signature;
  end loop;

  -- A table or sequence created from now on, by a migration that forgets its revoke line
  create table public.safety_probe (id bigint generated always as identity primary key);
  for r in select name from (values ('anon'), ('authenticated')) as role(name) loop
    assert not has_table_privilege(r.name, 'public.safety_probe',
      'select, insert, update, delete, truncate, references, trigger'),
      'a new table starts out granted to ' || r.name;
    assert not has_sequence_privilege(r.name, 'public.safety_probe_id_seq',
      'usage, select, update'),
      'a new sequence starts out granted to ' || r.name;
  end loop;
  -- The server's role keeps its access to new tables: only the client roles are closed
  assert has_table_privilege('service_role', 'public.safety_probe', 'select, insert'),
    'service_role must still reach a new table';
  drop table public.safety_probe;

  raise notice 'ALL SAFETY CHECKS PASSED';
end $$;
