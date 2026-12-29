-- Assertions for the budget guards: the open pages' own slice of the month, each token's
-- daily spend allowance, and in-flight requests counted at the amount they reserved.
\set ON_ERROR_STOP on
do $$
declare r jsonb; t uuid; other uuid;
begin
  -- migration_checks.sql leaves the kill switch on and its own rows behind
  update app_settings set value = 'false' where key = 'kill_switch';
  update app_settings set value = '3' where key = 'demo_rpm_per_ip';
  delete from usage_log;

  assert (select value from app_settings where key = 'open_spend_cap_usd') = '2'::jsonb,
    'open_spend_cap_usd must be seeded at 2';
  assert (select value from app_settings where key = 'token_daily_spend_usd') = '0.25'::jsonb,
    'token_daily_spend_usd must be seeded at 0.25';

  insert into student_tokens (label, token_hash, token_prefix)
  values ('budget', 'hb1', 'sk-bootcamp-') returning id into t;
  insert into student_tokens (label, token_hash, token_prefix)
  values ('budget-other', 'hb2', 'sk-bootcamp-') returning id into other;

  -- The open pages stop at their own slice. Class spend does not count toward it.
  insert into usage_log (token_id, surface, outcome, estimated_cost_usd)
  values (other, 'endpoint', 'answered', 0.2);
  insert into usage_log (surface, client_ip_hash, outcome, estimated_cost_usd)
  values ('booking', 'ip-a', 'replied', 1.2), ('demo', 'ip-b', 'answered', 0.7);
  r := authorize_demo_request('ip-c');
  assert (r->>'allowed')::boolean, 'under the open slice must pass: ' || r::text;

  -- A request still in flight counts at what it reserved
  insert into usage_log (surface, client_ip_hash, outcome, estimated_cost_usd)
  values ('booking', 'ip-a', 'started', 0.1);
  r := authorize_demo_request('ip-c');
  assert r->>'reason' = 'open_spend_cap', 'open slice reached must deny: ' || r::text;

  -- The class endpoint keeps working
  r := authorize_request('hb1');
  assert (r->>'allowed')::boolean, 'open pages must not starve the class endpoint: ' || r::text;

  -- The slice is the last check: the per-minute limit and the month's cap both win over it.
  -- The app counts on that when it lets the token page and the MCP tools carry on.
  insert into usage_log (surface, client_ip_hash, outcome)
  select 'token', 'ip-d', 'refused' from generate_series(1, 3);
  r := authorize_demo_request('ip-d');
  assert r->>'reason' = 'rate_limit_minute', 'the rate limit must win: ' || r::text;
  update app_settings set value = '2.1' where key = 'spend_cap_usd';
  r := authorize_demo_request('ip-c');
  assert r->>'reason' = 'spend_cap', 'the month''s cap must win: ' || r::text;
  update app_settings set value = '10' where key = 'spend_cap_usd';

  -- No open slice set means no slice, like the cap
  update app_settings set value = 'null' where key = 'open_spend_cap_usd';
  r := authorize_demo_request('ip-c');
  assert (r->>'allowed')::boolean, 'a null open cap must mean no slice: ' || r::text;
  update app_settings set value = '2' where key = 'open_spend_cap_usd';
  delete from usage_log;

  -- A token stops at its daily allowance. Another token's spend is not its problem.
  insert into usage_log (token_id, surface, outcome, estimated_cost_usd)
  values (other, 'endpoint', 'answered', 5), (t, 'endpoint', 'answered', 0.2);
  r := authorize_request('hb1');
  assert (r->>'allowed')::boolean, 'under the daily allowance must pass: ' || r::text;
  insert into usage_log (token_id, surface, outcome, estimated_cost_usd)
  values (t, 'endpoint', 'started', 0.05);
  r := authorize_request('hb1');
  assert r->>'reason' = 'spend_limit_day' and r->>'token_id' = t::text, r::text;
  r := authorize_request('hb2');
  assert r->>'reason' = 'spend_limit_day', 'the other token spent 5 today: ' || r::text;

  -- Yesterday's spend does not count toward today
  update usage_log
     set created_at = date_trunc('day', now() at time zone 'America/New_York')
                      at time zone 'America/New_York' - interval '1 second'
   where token_id = t;
  r := authorize_request('hb1');
  assert (r->>'allowed')::boolean, 'yesterday''s spend counted: ' || r::text;

  -- No allowance set means no daily spend limit
  update app_settings set value = 'null' where key = 'token_daily_spend_usd';
  r := authorize_request('hb2');
  assert (r->>'allowed')::boolean, 'a null allowance must mean no limit: ' || r::text;
  update app_settings set value = '0.25' where key = 'token_daily_spend_usd';

  -- Leave things as the next check file expects to find them
  delete from usage_log;
  delete from student_tokens where id in (t, other);
  update app_settings set value = 'true' where key = 'kill_switch';
  raise notice 'ALL BUDGET CHECKS PASSED';
end $$;
