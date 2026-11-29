-- OrdCat · 付款审计修复（S1–S3、M2–M5，2026-11-27）。Supabase → SQL Editor 运行；可以重复运行。
-- 线上库：在所有已有文件之后运行这一个就够（… → raids.sql → cancel.sql → receipts.sql → plan_change.sql → unpaid_mail.sql → topup_off.sql → **billing_fix.sql**）。
-- 新装：membership.sql / signal.sql / fish.sql / raids.sql / cancel.sql 里已经包含同样的内容，按 README 顺序跑完后再跑这个也没问题。
--
--   S1  chat-proxy 先预扣再调模型：proxy_reserve（锁钱包 + 立刻写 usage_ledger + 扣额度 + 限速按这一行算）
--       → proxy_settle（按实际多退少补）/ proxy_release（上游出错，全部退回并删掉这行）。客户端中途断开：预扣就是最终扣费。
--   S3  退款 / 拒付：fish_reverse 按退款比例收回充值鱼干（同一个 re_… / dp_… 只处理一次；同一笔充值累计不超过比例），
--       不够的记在 fish_wallets.debt；有欠款时充值鱼干冻结（fish_take 拒绝用充值鱼干；新进来的充值鱼干先还欠款；
--       欠款人发的副本付给别人时只付奖励鱼干）。
--   M2  credit_new_period(p_user, p_invoice)：同一张发票只发一次新周期额度（credit_periods）。
--   M3  ord_wallet_sync：Stripe 订阅 past_due（扣款失败中）时不发下个月额度；上个月没用完的清零（不结转，见条款 7.7）。
--   M4  ord_is_member / ord_plan / ord_has_skill：状态白名单 active / trialing / past_due（+ 旧 Lemon 的 on_trial，
--       Lemon cancelled 到 ends_at 前仍有效）。
--   M5  cancel_recent 多返回 24 小时内的次数（同一邮箱每天最多 3 次，同一 IP 每天最多 20 次，在 cancel-contract 里判断）。
-- 新函数都是 security definer + set search_path = public，只给 service_role（revoke public / anon / authenticated）。

-- =====================================================================
-- M4 · 会员 / 方案 / 技能：状态白名单
-- =====================================================================
create or replace function public.ord_is_member(p_user uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from subscriptions s
                 where s.user_id = p_user and s.skill in ('pro', 'max')
                   and (s.status in ('active', 'trialing', 'past_due')
                        or (s.provider = 'lemon' and s.status in ('on_trial', 'cancelled')))
                   and coalesce(s.ends_at, s.renews_at, now() + interval '32 days') > now());
$$;

create or replace function public.ord_plan(p_user uuid) returns text
language sql stable security definer set search_path = public as $$
  select coalesce((select case when bool_or(s.skill = 'max') then 'max' else 'pro' end
                   from subscriptions s
                   where s.user_id = p_user and s.skill in ('pro', 'max')
                     and (s.status in ('active', 'trialing', 'past_due')
                          or (s.provider = 'lemon' and s.status in ('on_trial', 'cancelled')))
                     and coalesce(s.ends_at, s.renews_at, now() + interval '32 days') > now()
                   having count(*) > 0), 'free');
$$;

create or replace function public.ord_has_skill(p_user uuid, p_skill text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from subscriptions s
                 where s.user_id = p_user and s.skill = p_skill
                   and (s.status in ('active', 'trialing', 'past_due')
                        or (s.provider = 'lemon' and s.status in ('on_trial', 'cancelled')))
                   and coalesce(s.ends_at, s.renews_at, now() + interval '32 days') > now());
$$;

-- =====================================================================
-- M3 · 扣款失败（past_due）期间不发新周期额度
-- =====================================================================
create or replace function public.ord_wallet_sync(p_user uuid) returns public.credit_wallets
language plpgsql security definer set search_path = public as $$
declare
  w credit_wallets;
  p text := ord_plan(p_user);
  pend timestamptz;
begin
  insert into credit_wallets (user_id) values (p_user) on conflict do nothing;
  select * into w from credit_wallets where user_id = p_user for update;
  if p = 'free' then
    if w.plan <> 'free' then
      update credit_wallets set plan = 'free', monthly_left = 0, period_end = null, updated_at = now()
       where user_id = p_user returning * into w;
    end if;
    return w;
  end if;
  -- Renewal failed (Stripe past_due, retrying): the plan stays, but the next month of credits waits for invoice.paid
  -- (credit_new_period). Last period's unused credits don't roll over.
  if w.plan = p and w.period_end is not null and w.period_end <= now()
     and exists (select 1 from subscriptions s where s.user_id = p_user and s.skill = p
                   and s.provider = 'stripe' and s.status = 'past_due')
     and not exists (select 1 from subscriptions s where s.user_id = p_user and s.skill = p
                       and s.status in ('active', 'trialing')
                       and coalesce(s.ends_at, s.renews_at, now() + interval '32 days') > now()) then
    if w.monthly_left <> 0 then
      update credit_wallets set monthly_left = 0, updated_at = now() where user_id = p_user returning * into w;
    end if;
    return w;
  end if;
  if w.plan <> p or w.period_end is null or w.period_end <= now() then
    pend := greatest(now() + interval '1 month',
                     coalesce((select max(coalesce(s.renews_at, s.ends_at)) from subscriptions s
                               where s.user_id = p_user and s.skill = p), now()));
    if pend > now() + interval '13 months' then pend := now() + interval '1 month'; end if;
    -- Yearly plans still get credits month by month.
    if pend > now() + interval '32 days' then pend := now() + interval '1 month'; end if;
    update credit_wallets
       set plan = p,
           monthly_left = case when w.plan = 'pro' and p = 'max' and w.period_end > now()
                               then ord_quota('max') - (ord_quota('pro') - w.monthly_left)   -- upgrade mid-month
                               else ord_quota(p) end,
           period_end = pend, updated_at = now()
     where user_id = p_user returning * into w;
  end if;
  return w;
end $$;

-- =====================================================================
-- M2 · 新周期额度：同一张发票只发一次
-- =====================================================================
create table if not exists public.credit_periods (
  invoice_id text primary key,              -- Stripe invoice id (in_…)
  user_id uuid not null references auth.users(id) on delete cascade,
  at timestamptz not null default now()
);
alter table public.credit_periods enable row level security;
revoke all on table public.credit_periods from public, anon, authenticated;
grant all on table public.credit_periods to service_role;

drop function if exists public.credit_new_period(uuid);
create or replace function public.credit_new_period(p_user uuid, p_invoice text) returns boolean
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if p_user is null or coalesce(p_invoice, '') = '' then raise exception 'credit_new_period: user and invoice required'; end if;
  insert into credit_periods (invoice_id, user_id) values (p_invoice, p_user) on conflict (invoice_id) do nothing;
  get diagnostics n = row_count;
  if n = 0 then return false; end if;                       -- this invoice already started its period
  insert into credit_wallets (user_id) values (p_user) on conflict do nothing;
  update credit_wallets set period_end = null where user_id = p_user;
  perform ord_wallet_sync(p_user);
  return true;
end $$;

-- =====================================================================
-- S1 · chat-proxy：先预扣，再调模型，最后多退少补
-- =====================================================================
alter table public.usage_ledger add column if not exists res_m int not null default 0;          -- 这行从本月额度扣了多少
alter table public.usage_ledger add column if not exists res_b int not null default 0;          -- 从 bonus（试用 / 加油包）扣了多少
alter table public.usage_ledger add column if not exists settled boolean not null default true; -- false = 只预扣，回答还没结束

-- Admit + reserve in one locked step. p_base = credits of one message before the model multiplier (1, +1 with a picture);
-- p_mult = the premium model's multiplier the app asked for (only Max gets it). The ledger row is written now, so the
-- per-minute limit and the daily cap count it even if the client never reads the end of the stream.
create or replace function public.proxy_reserve(p_user uuid, p_base int default 1, p_mult int default 1) returns json
language plpgsql security definer set search_path = public as $$
declare
  w credit_wallets;
  used int;
  slow int;
  recent int;
  mult int;
  n int;
  take_m int;
  take_b int;
  lid bigint;
begin
  if p_user is null then raise exception 'proxy_reserve: no user'; end if;
  perform ord_wallet_sync(p_user);
  select * into w from credit_wallets where user_id = p_user for update;     -- one request per user at a time from here
  select coalesce(sum(credits) filter (where tier = 'hosted'), 0), count(*) filter (where tier = 'slow')
    into used, slow from usage_ledger where user_id = p_user and at > date_trunc('day', now());
  select count(*) into recent from usage_ledger where user_id = p_user and at > now() - interval '1 minute';
  if recent >= (case when w.plan = 'max' then 40 else 20 end) then
    return json_build_object('ok', false, 'plan', w.plan, 'reason', 'too_fast');
  end if;
  if w.monthly_left + w.bonus > 0 and used < ord_daily_cap(w.plan) then
    mult := case when w.plan = 'max' then greatest(coalesce(p_mult, 1), 1) else 1 end;
    n := greatest(coalesce(p_base, 1), 1) * mult;
    take_m := least(n, greatest(w.monthly_left, 0));
    take_b := least(n - take_m, greatest(w.bonus, 0));
    update credit_wallets set monthly_left = monthly_left - take_m, bonus = bonus - take_b, updated_at = now()
     where user_id = p_user;
    insert into usage_ledger (user_id, tier, model, credits, res_m, res_b, settled)
    values (p_user, 'hosted', '', take_m + take_b, take_m, take_b, false) returning id into lid;
    return json_build_object('ok', true, 'tier', 'hosted', 'plan', w.plan, 'left', w.monthly_left + w.bonus,
                             'ledger_id', lid, 'mult', mult, 'reserved', take_m + take_b);
  end if;
  if slow < ord_slow_cap(w.plan) then
    insert into usage_ledger (user_id, tier, model, credits, settled) values (p_user, 'slow', '', 0, false) returning id into lid;
    return json_build_object('ok', true, 'tier', 'slow', 'plan', w.plan, 'ledger_id', lid, 'mult', 1, 'reserved', 0,
                             'reason', case when used >= ord_daily_cap(w.plan) then 'daily_cap' else 'no_credits' end);
  end if;
  return json_build_object('ok', false, 'plan', w.plan, 'reason', 'slow_cap');
end $$;

-- After the answer: the real credits (monthly first, then bonus), tokens and cost. Takes more or gives back the difference.
-- Only once per row (a second call returns null).
create or replace function public.proxy_settle(p_ledger bigint, p_credits int, p_model text,
                                               p_prompt int, p_completion int, p_cost numeric) returns int
language plpgsql security definer set search_path = public as $$
declare
  l usage_ledger;
  w credit_wallets;
  n int;
  d int;
  m int := 0;
  b int := 0;
  back_b int;
  back_m int;
begin
  select * into l from usage_ledger where id = p_ledger for update;
  if not found or l.settled then return null; end if;
  select * into w from credit_wallets where user_id = l.user_id for update;
  if l.tier = 'hosted' then
    n := greatest(coalesce(p_credits, 0), 0);
    d := n - l.credits;
    if d > 0 then
      m := least(d, greatest(w.monthly_left, 0));
      b := least(d - m, greatest(w.bonus, 0));
      update credit_wallets set monthly_left = monthly_left - m, bonus = bonus - b, updated_at = now() where user_id = l.user_id;
    elsif d < 0 then
      back_b := least(-d, l.res_b);
      back_m := least(-d - back_b, l.res_m);
      update credit_wallets set bonus = bonus + back_b,
                                monthly_left = least(monthly_left + back_m, greatest(ord_quota(plan), monthly_left)),
                                updated_at = now()
       where user_id = l.user_id;
      m := -back_m; b := -back_b;
    end if;
  end if;
  update usage_ledger
     set credits = case when l.tier = 'hosted' then l.credits + m + b else 0 end,
         res_m = l.res_m + m, res_b = l.res_b + b,
         model = left(coalesce(nullif(p_model, ''), l.model), 80),
         prompt_tokens = coalesce(p_prompt, 0), completion_tokens = coalesce(p_completion, 0),
         cost_usd = coalesce(p_cost, 0), settled = true
   where id = p_ledger;
  select * into w from credit_wallets where user_id = l.user_id;
  return w.monthly_left + w.bonus;
end $$;

-- Upstream failed / not configured before anything was answered: give the reservation back and drop the row
-- (as before: a failed call costs nothing and doesn't count towards the per-minute limit).
create or replace function public.proxy_release(p_ledger bigint) returns void
language plpgsql security definer set search_path = public as $$
declare l usage_ledger;
begin
  select * into l from usage_ledger where id = p_ledger for update;
  if not found or l.settled then return; end if;
  perform 1 from credit_wallets where user_id = l.user_id for update;
  update credit_wallets set bonus = bonus + l.res_b,
                            monthly_left = least(monthly_left + l.res_m, greatest(ord_quota(plan), monthly_left)),
                            updated_at = now()
   where user_id = l.user_id;
  delete from usage_ledger where id = p_ledger;
end $$;

-- =====================================================================
-- S3 · 退款 / 拒付：收回充值鱼干，不够记欠款并冻结
-- =====================================================================
alter table public.fish_wallets add column if not exists debt int not null default 0;
alter table public.fish_wallets drop constraint if exists fish_wallets_debt_check;
alter table public.fish_wallets add constraint fish_wallets_debt_check check (debt >= 0);

create table if not exists public.fish_reversals (
  id text primary key,                      -- Stripe refund / dispute id (re_… / dp_… / ch_…:refund) = idempotency key
  session_id text not null,                 -- fish_topups.id (cs_…)
  user_id uuid not null references auth.users(id) on delete cascade,
  reason text not null default '',          -- refund | dispute
  target int not null default 0,            -- fish that should be reversed for this session after this event (cumulative)
  taken int not null default 0,             -- taken from paid fish by this event
  debt int not null default 0,              -- not there any more → added to fish_wallets.debt
  at timestamptz not null default now()
);
create index if not exists fish_reversals_session on public.fish_reversals (session_id);
alter table public.fish_reversals enable row level security;
revoke all on table public.fish_reversals from public, anon, authenticated;
grant all on table public.fish_reversals to service_role;

-- Add fish to one bucket. Paid fish pay an open refund debt first.
create or replace function public.fish_credit(uid uuid, p_kind text, p_amount int, p_reason text,
                                              p_task uuid default null, p_ref text default null) returns void
language plpgsql security definer set search_path = public as $$
declare owed int; x int;
begin
  if p_amount is null or p_amount <= 0 then return; end if;
  if p_kind not in ('paid', 'reward') then raise exception 'bad fish kind %', p_kind; end if;
  perform fish_ensure(uid);
  select debt into owed from fish_wallets where user_id = uid for update;
  if p_kind = 'paid' then
    x := least(coalesce(owed, 0), p_amount);
    update fish_wallets set paid = paid + p_amount - x, debt = debt - x where user_id = uid;
  else update fish_wallets set reward = reward + p_amount where user_id = uid; end if;
  insert into fish_ledger (user_id, delta, reason, kind, task_id, ref) values (uid, p_amount, p_reason, p_kind, p_task, p_ref);
  if p_kind = 'paid' and x > 0 then
    insert into fish_ledger (user_id, delta, reason, kind, task_id, ref) values (uid, -x, 'debt_repay', 'paid', p_task, p_ref);
  end if;
end $$;

-- Take p_amount: reward first (at most p_reward_cap), the rest from paid. Returns {from_reward, from_paid}.
-- With an open refund / chargeback debt, paid fish are frozen.
create or replace function public.fish_take(uid uuid, p_amount int, p_reward_cap int, p_reason text,
                                            p_task uuid default null, p_ref text default null) returns int[]
language plpgsql security definer set search_path = public as $$
declare w fish_wallets; r int; p int;
begin
  if p_amount is null or p_amount <= 0 then return array[0, 0]; end if;
  perform fish_ensure(uid);
  select * into w from fish_wallets where user_id = uid for update;
  r := least(w.reward, greatest(coalesce(p_reward_cap, 0), 0), p_amount);
  p := p_amount - r;
  if p > 0 and coalesce(w.debt, 0) > 0 then
    raise exception '充值鱼干已冻结：有一笔退款 / 拒付还欠 % 条小鱼干，请联系 support@ordcat.de / Paid Dried Fish are frozen (refund or chargeback: % owed)', w.debt, w.debt;
  end if;
  if w.paid < p then
    if p_reward_cap < p_amount then
      raise exception '小鱼干不够：要 % 条，奖励鱼干能抵 % 条，还差 % 条充值鱼干', p_amount, least(w.reward, p_reward_cap), p - w.paid;
    end if;
    raise exception '小鱼干不够（还有 % 条）', w.paid + w.reward;
  end if;
  update fish_wallets set reward = reward - r, paid = paid - p where user_id = uid;
  if r > 0 then insert into fish_ledger (user_id, delta, reason, kind, task_id, ref) values (uid, -r, p_reason, 'reward', p_task, p_ref); end if;
  if p > 0 then insert into fish_ledger (user_id, delta, reason, kind, task_id, ref) values (uid, -p, p_reason, 'paid', p_task, p_ref); end if;
  return array[r, p];
end $$;

-- Stripe webhook (service_role only): a fish top-up was refunded / disputed. Reverses round(fish × refunded / amount)
-- for the session in total (cumulative over all its refunds and disputes, never more than the top-up), from paid fish
-- down to 0; the rest becomes debt (paid fish frozen until it is paid back by new paid fish). Each p_key only once.
create or replace function public.fish_reverse(p_session text, p_key text, p_refunded_cents bigint, p_total_cents bigint,
                                               p_reason text default 'refund') returns json
language plpgsql security definer set search_path = public as $$
declare t fish_topups; v_target int; v_done int; v_delta int; w fish_wallets; v_take int; v_owe int; n int;
begin
  if coalesce(p_session, '') = '' or coalesce(p_key, '') = '' then raise exception 'fish_reverse: session and key required'; end if;
  select * into t from fish_topups where id = p_session for update;            -- serializes events of the same top-up
  if not found then return json_build_object('ok', false, 'reason', 'no_topup'); end if;
  insert into fish_reversals (id, session_id, user_id, reason) values (p_key, p_session, t.user_id, left(coalesce(p_reason, ''), 40))
  on conflict (id) do nothing;
  get diagnostics n = row_count;
  if n = 0 then return json_build_object('ok', true, 'duplicate', true); end if;
  if coalesce(p_total_cents, 0) <= 0 then
    v_target := t.fish;
  else
    v_target := least(t.fish, round(t.fish::numeric * greatest(least(coalesce(p_refunded_cents, 0), p_total_cents), 0) / p_total_cents)::int);
  end if;
  select coalesce(sum(r.taken + r.debt), 0) into v_done from fish_reversals r where r.session_id = p_session and r.id <> p_key;
  v_delta := v_target - v_done;
  if v_delta <= 0 then
    update fish_reversals set target = v_target where id = p_key;
    return json_build_object('ok', true, 'reversed', 0, 'debt', 0, 'target', v_target);
  end if;
  perform fish_ensure(t.user_id);
  select * into w from fish_wallets where user_id = t.user_id for update;
  v_take := least(v_delta, greatest(w.paid, 0));
  v_owe := v_delta - v_take;
  update fish_wallets set paid = paid - v_take, debt = debt + v_owe where user_id = t.user_id;
  if v_take > 0 then
    insert into fish_ledger (user_id, delta, reason, kind, ref)
    values (t.user_id, -v_take, 'reverse:' || left(coalesce(p_reason, ''), 30), 'paid', p_key);
  end if;
  update fish_reversals set target = v_target, taken = v_take, debt = v_owe where id = p_key;
  return json_build_object('ok', true, 'user_id', t.user_id, 'reversed', v_take, 'debt', v_owe, 'target', v_target);
end $$;

-- 喵副本: while the captain owes a refund / chargeback debt, payouts to other members are reward fish only
-- (paid fish never leave a debtor's pool for someone else's wallet).
create or replace function public.raid_pay(p_raid uuid, p_uid uuid, p_amount int, p_reason text, p_ref text default null)
returns void language plpgsql security definer set search_path = public as $$
declare r raids; target int; pp int;
begin
  if p_amount is null or p_amount <= 0 then return; end if;
  select * into r from raids where id = p_raid for update;
  if r.spent + p_amount > r.pool then raise exception '副本奖池不够了'; end if;
  target := floor((r.spent + p_amount)::numeric * r.pool_paid / r.pool)::int;
  pp := least(greatest(target - r.spent_paid, 0), p_amount, r.pool_paid - r.spent_paid);
  if p_uid <> r.captain_id and coalesce((select debt from fish_wallets where user_id = r.captain_id), 0) > 0 then pp := 0; end if;
  update raids set spent = spent + p_amount, spent_paid = spent_paid + pp where id = p_raid;
  perform fish_credit(p_uid, 'paid', pp, p_reason, p_raid, p_ref);
  perform fish_credit(p_uid, 'reward', p_amount - pp, p_reason, p_raid, p_ref);
end $$;

-- =====================================================================
-- M5 · kuendigen / widerruf 限流：多返回 24 小时的次数
-- =====================================================================
create or replace function public.cancel_recent(p_ip_hash text, p_email text) returns json
language sql stable security definer set search_path = public as $$
  select json_build_object(
    'ip', (select count(*) from cancel_requests where ip_hash = p_ip_hash and received_at > now() - interval '1 hour'),
    'email', (select count(*) from cancel_requests where lower(email) = lower(trim(p_email)) and received_at > now() - interval '1 hour'),
    'ip_day', (select count(*) from cancel_requests where ip_hash = p_ip_hash and received_at > now() - interval '24 hours'),
    'email_day', (select count(*) from cancel_requests where lower(email) = lower(trim(p_email)) and received_at > now() - interval '24 hours'))
$$;

-- =====================================================================
-- grants
-- =====================================================================
revoke all on function public.ord_wallet_sync(uuid), public.credit_new_period(uuid, text), public.ord_plan(uuid),
  public.proxy_reserve(uuid, int, int), public.proxy_settle(bigint, int, text, int, int, numeric), public.proxy_release(bigint),
  public.fish_reverse(text, text, bigint, bigint, text), public.fish_credit(uuid, text, int, text, uuid, text),
  public.fish_take(uuid, int, int, text, uuid, text), public.raid_pay(uuid, uuid, int, text, text),
  public.cancel_recent(text, text)
  from public, anon, authenticated;
grant execute on function public.ord_wallet_sync(uuid), public.credit_new_period(uuid, text), public.ord_plan(uuid),
  public.proxy_reserve(uuid, int, int), public.proxy_settle(bigint, int, text, int, int, numeric), public.proxy_release(bigint),
  public.fish_reverse(text, text, bigint, bigint, text), public.cancel_recent(text, text)
  to service_role;
