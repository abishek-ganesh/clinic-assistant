-- Migration 9: two budget guards, so no single caller can use up the month for everyone.
-- Before this, the monthly cap was one pool: a visitor hammering the open booking page, or
-- one class token, could spend all of it and pause the endpoint for the whole class.
--   1. The open pages that call the paid model (the demo and the booking agent) get their
--      own slice of the month. When it is gone they stop and the class endpoint carries on.
--   2. Each class token gets a daily spend allowance on top of its request counts.
-- Both are sums over usage_log, like every other limit. The app writes a request's row
-- before it calls the model, holding an estimate that the real cost replaces afterwards, so
-- a request still in flight (or one that timed out) counts here too.

insert into public.app_settings (key, value) values
  ('open_spend_cap_usd', '2'),
  ('token_daily_spend_usd', '0.25');

-- Same checks as before plus the daily spend allowance, which is checked last.
create or replace function public.authorize_request(p_token_hash text)
returns jsonb
language plpgsql
stable
set search_path = public
as $$
declare
  v_token public.student_tokens%rowtype;
  v_cap numeric;
  v_spent numeric;
  v_allowance numeric;
  v_day_spent numeric;
  v_minute int;
  v_day int;
  -- Days and months follow class time (ET), not UTC
  v_day_start timestamptz :=
    date_trunc('day', now() at time zone 'America/New_York') at time zone 'America/New_York';
  v_month_start timestamptz :=
    date_trunc('month', now() at time zone 'America/New_York') at time zone 'America/New_York';
begin
  if coalesce((select (value #>> '{}')::boolean from app_settings where key = 'kill_switch'), false)
  then
    return jsonb_build_object('allowed', false, 'reason', 'kill_switch');
  end if;

  select * into v_token from student_tokens where token_hash = p_token_hash;
  if not found then
    return jsonb_build_object('allowed', false, 'reason', 'invalid_token');
  end if;
  if v_token.revoked_at is not null then
    return jsonb_build_object('allowed', false, 'reason', 'revoked', 'token_id', v_token.id);
  end if;

  select (value #>> '{}')::numeric into v_cap from app_settings where key = 'spend_cap_usd';
  select coalesce(sum(estimated_cost_usd), 0) into v_spent
    from usage_log where created_at >= v_month_start;
  if v_cap is not null and v_spent >= v_cap then
    return jsonb_build_object('allowed', false, 'reason', 'spend_cap', 'token_id', v_token.id);
  end if;

  -- Denied requests are logged too but don't count, so retrying doesn't extend a lockout.
  -- Check-then-log is not atomic: requests sent in the same few milliseconds can all pass.
  -- That's acceptable at class scale and a good Stage 4 discussion.
  select count(*) filter (where created_at >= now() - interval '1 minute'),
         count(*) filter (where created_at >= v_day_start),
         coalesce(sum(estimated_cost_usd) filter (where created_at >= v_day_start), 0)
    into v_minute, v_day, v_day_spent
    from usage_log
   where token_id = v_token.id
     and outcome <> 'denied'
     and created_at >= least(v_day_start, now() - interval '1 minute');

  if v_minute >= v_token.rpm_limit then
    return jsonb_build_object('allowed', false, 'reason', 'rate_limit_minute',
      'token_id', v_token.id, 'retry_after_seconds', 60);
  end if;
  if v_day >= v_token.daily_limit then
    return jsonb_build_object('allowed', false, 'reason', 'rate_limit_day', 'token_id', v_token.id);
  end if;

  -- One token's share of the class budget for a day. No value set means no allowance.
  select (value #>> '{}')::numeric into v_allowance
    from app_settings where key = 'token_daily_spend_usd';
  if v_allowance is not null and v_day_spent >= v_allowance then
    return jsonb_build_object('allowed', false, 'reason', 'spend_limit_day',
      'token_id', v_token.id);
  end if;

  return jsonb_build_object(
    'allowed', true,
    'reason', null,
    'token_id', v_token.id,
    'label', v_token.label,
    'remaining_minute', v_token.rpm_limit - v_minute - 1,
    'remaining_day', v_token.daily_limit - v_day - 1
  );
end;
$$;

-- Same checks as before plus the open pages' slice, which is deliberately the last check:
-- a caller told "open_spend_cap" has passed every other limit. The app relies on that for
-- the token page and the MCP tools, which call no paid model and so carry on when the slice
-- is used up (see authorize_demo in app/access.py).
create or replace function public.authorize_demo_request(p_ip_hash text)
returns jsonb
language plpgsql
stable
set search_path = public
as $$
declare
  v_cap numeric;
  v_spent numeric;
  v_open_cap numeric;
  v_open_spent numeric;
  v_limit int;
  v_minute int;
  -- Months follow class time (ET), not UTC
  v_month_start timestamptz :=
    date_trunc('month', now() at time zone 'America/New_York') at time zone 'America/New_York';
begin
  if coalesce((select (value #>> '{}')::boolean from app_settings where key = 'kill_switch'), false)
  then
    return jsonb_build_object('allowed', false, 'reason', 'kill_switch');
  end if;

  -- The month's budget for every surface (the same sum authorize_request uses), and the
  -- part of it the demo and the booking agent have spent
  select (value #>> '{}')::numeric into v_cap from app_settings where key = 'spend_cap_usd';
  select coalesce(sum(estimated_cost_usd), 0),
         coalesce(sum(estimated_cost_usd) filter (where surface in ('demo', 'booking')), 0)
    into v_spent, v_open_spent
    from usage_log where created_at >= v_month_start;
  if v_cap is not null and v_spent >= v_cap then
    return jsonb_build_object('allowed', false, 'reason', 'spend_cap');
  end if;

  -- Denied requests don't count, and check-then-log is not atomic: see authorize_request.
  -- Class-endpoint rows carry a token, not an address, so they never match here.
  select (value #>> '{}')::int into v_limit from app_settings where key = 'demo_rpm_per_ip';
  select count(*) into v_minute
    from usage_log
   where client_ip_hash = p_ip_hash
     and outcome <> 'denied'
     and created_at >= now() - interval '1 minute';

  if v_limit is not null and v_minute >= v_limit then
    return jsonb_build_object('allowed', false, 'reason', 'rate_limit_minute',
      'retry_after_seconds', 60);
  end if;

  -- The open pages' own slice of the month. No value set means no slice.
  select (value #>> '{}')::numeric into v_open_cap
    from app_settings where key = 'open_spend_cap_usd';
  if v_open_cap is not null and v_open_spent >= v_open_cap then
    return jsonb_build_object('allowed', false, 'reason', 'open_spend_cap',
      'remaining_minute', v_limit - v_minute - 1);
  end if;

  return jsonb_build_object(
    'allowed', true,
    'reason', null,
    'remaining_minute', v_limit - v_minute - 1
  );
end;
$$;
