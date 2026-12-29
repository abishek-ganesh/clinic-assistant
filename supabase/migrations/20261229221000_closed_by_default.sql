-- Migration 10: new tables and sequences start out closed to the client roles.
-- Supabase sets default privileges that hand every new object in public to anon and
-- authenticated. Each migration so far has taken those grants back by hand, which works
-- until one forgets. This turns the default itself off for objects created by the role
-- that runs migrations. service_role, the role the server uses, keeps its default access.
-- supabase/tests/checks_safety.sql fails the build if any table, sequence or function in
-- public is ever reachable by a client role.

alter default privileges in schema public revoke all on tables from anon, authenticated;
alter default privileges in schema public revoke all on sequences from anon, authenticated;

-- The earlier migrations took back the grants on their tables but not on the sequences
-- behind the identity columns. A sequence alone lets a client role do nothing useful, but
-- "can reach nothing" is a simpler rule to check than "can reach nothing that matters".
revoke all on all sequences in schema public from anon, authenticated;

-- Functions keep needing their own revoke line. Postgres lets everyone (PUBLIC) execute a
-- new function, and that default cannot be switched off for a single schema. This removes
-- only the extra grant Supabase adds for the two client roles.
alter default privileges in schema public revoke execute on functions from anon, authenticated;
