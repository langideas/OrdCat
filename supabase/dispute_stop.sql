-- OrdCat · 拒付（chargeback）停用 + 欠款可见（2026-11-29）。Supabase → SQL Editor 运行；可以重复运行。
-- 线上库：在 billing_fix.sql 之后运行这一个（… → topup_off.sql → billing_fix.sql → **dispute_stop.sql**）。
-- 新装：fish.sql 里已经包含同样的内容，按 README 顺序跑完后再跑这个也没问题。
--
--   1  fish_status 多返回 debt（退款 / 拒付还欠多少条小鱼干）和 frozen（debt > 0 = 充值鱼干冻结），App 显示
--      「欠 500 条小鱼干，充值后自动抵扣」。新的充值本来就先还欠款（fish_credit：paid 先抵 debt，写一行 debt_repay）。
--   2  fish_dispute_stop(p_session, p_key)：一笔小鱼干充值被拒付（charge.dispute.created，只有拒付，不是 Lang 主动退款）时，
--      立刻停掉这个用户「用小鱼干买、并且用到了充值鱼干」的会员 / 技能：
--        规则：provider = 'fish' 的订阅行，仍有效，并且在这笔充值到账之后（fish_ledger 里 topup 那一行之后）
--        有过一笔 kind = 'paid' 的 buy:… / renew:… 扣款（ref = 这一行的 id）。
--        充值鱼干不分批次，没法精确知道花的是哪一笔充值的鱼干，所以「充值之后用过任何充值鱼干」就停。
--        充值之前买的（只可能用更早的充值鱼干）不停；只用奖励鱼干的不可能（奖励鱼干最多抵 30%）。
--      停用 = status 'canceled'、ends_at = now()、不续费（auto_renew = false）、renew_error 写原因；然后 ord_wallet_sync。
--      不退小鱼干。停了哪些记在 fish_reversals.stopped。可以重复调用（已经停了的不会再动）。不封号。
--   3  fish_autorenew_due：有欠款时不续费（关掉自动续费，renew_error 写原因）。以前靠 fish_take 冻结也会失败，这里写明。
-- 新函数 security definer + set search_path = public，只给 service_role。

alter table public.fish_reversals add column if not exists stopped text[] not null default '{}';  -- subscriptions.id stopped by a dispute

-- ---------- 1. fish_status: + debt / frozen ----------
create or replace function public.fish_status(p_device text default null) returns json
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); w fish_wallets;
begin
  if uid is null then raise exception '还没登录'; end if;
  perform fish_ensure(uid);
  perform fish_note_device(uid, p_device);
  select * into w from fish_wallets where user_id = uid;
  return json_build_object(
    'total', w.paid + w.reward, 'paid', w.paid, 'reward', w.reward, 'reward_cap_pct', 30,
    'debt', coalesce(w.debt, 0), 'frozen', coalesce(w.debt, 0) > 0,
    'plan', ord_plan(uid),
    'prices', json_build_object('pro.month', 990, 'pro.year', 9504, 'max.month', 5900, 'max.year', 56640,
                                'skill.month', fish_price('x', 'month', uid), 'credits', 300, 'credits_messages', 1500),
    'subs', coalesce((select json_agg(json_build_object('item', s.skill, 'interval', s.fish_interval, 'ends_at', s.ends_at,
                                                        'auto_renew', s.auto_renew, 'renew_error', s.renew_error)
                                      order by s.ends_at desc)
                      from subscriptions s where s.user_id = uid and s.provider = 'fish' and s.ends_at > now() - interval '30 days'),
                     '[]'::json));
end $$;

-- ---------- 2. 拒付：停掉用到充值鱼干的小鱼干会员 / 技能 ----------
create or replace function public.fish_dispute_stop(p_session text, p_key text default null) returns json
language plpgsql security definer set search_path = public as $$
declare t fish_topups; tid bigint; s record; ids text[] := '{}';
begin
  if coalesce(p_session, '') = '' then raise exception 'fish_dispute_stop: session required'; end if;
  select * into t from fish_topups where id = p_session for update;            -- same lock as fish_reverse
  if not found then return json_build_object('ok', false, 'reason', 'no_topup'); end if;
  select min(l.id) into tid from fish_ledger l
   where l.user_id = t.user_id and l.reason = 'topup' and l.ref = p_session and l.delta > 0;
  for s in select x.* from subscriptions x
           where x.user_id = t.user_id and x.provider = 'fish'
             and x.status in ('active', 'trialing', 'past_due')
             and coalesce(x.ends_at, x.renews_at, now() + interval '1 day') > now()
             and exists (select 1 from fish_ledger l
                         where l.user_id = t.user_id and l.ref = x.id and l.kind = 'paid' and l.delta < 0
                           and (l.reason like 'buy:%' or l.reason like 'renew:%')
                           and (case when tid is not null then l.id > tid else l.created_at >= t.at end))
           order by x.id for update of x loop
    update subscriptions
       set status = 'canceled', ends_at = now(), renews_at = null, auto_renew = false,
           renew_error = '拒付：已停用 / Stopped after a chargeback', updated_at = now()
     where id = s.id;
    ids := ids || s.id;
  end loop;
  perform ord_wallet_sync(t.user_id);
  if p_key is not null and cardinality(ids) > 0 then
    update fish_reversals set stopped = (select array(select distinct unnest(stopped || ids))) where id = p_key;
  end if;
  return json_build_object('ok', true, 'user_id', t.user_id, 'stopped', to_json(ids));
end $$;

-- ---------- 3. 自动续费：有欠款不续 ----------
create or replace function public.fish_autorenew_due() returns json
language plpgsql security definer set search_path = public as $$
declare s record; price int; ok int := 0; bad int := 0; owed int;
begin
  for s in select * from subscriptions
           where provider = 'fish' and auto_renew and ends_at <= now() + interval '1 day' and ends_at > now() - interval '7 days'
           order by ends_at for update skip locked loop
    begin
      owed := coalesce((select debt from fish_wallets where user_id = s.user_id), 0);
      if owed > 0 then
        raise exception '充值鱼干已冻结：有一笔退款 / 拒付还欠 % 条小鱼干，不自动续费 / Not renewed: % Dried Fish owed', owed, owed;
      end if;
      price := fish_price(s.skill, coalesce(s.fish_interval, 'month'), s.user_id);
      perform fish_take(s.user_id, price, price * 30 / 100, 'renew:' || s.skill || '.' || coalesce(s.fish_interval, 'month'), null, s.id);
      update subscriptions set
        ends_at = greatest(ends_at, now()) + case when fish_interval = 'year' then interval '365 days' else interval '30 days' end,
        status = 'active', renew_error = null, updated_at = now()
      where id = s.id;
      update subscriptions set renews_at = ends_at where id = s.id;
      if s.skill in ('pro', 'max') then perform ord_wallet_sync(s.user_id); end if;
      ok := ok + 1;
    exception when others then
      update subscriptions set auto_renew = false, renews_at = null, renew_error = left(sqlerrm, 200), updated_at = now()
      where id = s.id;
      bad := bad + 1;
    end;
  end loop;
  return json_build_object('renewed', ok, 'failed', bad);
end $$;

-- ---------- grants ----------
revoke all on function public.fish_dispute_stop(text, text), public.fish_autorenew_due() from public, anon, authenticated;
grant execute on function public.fish_dispute_stop(text, text), public.fish_autorenew_due() to service_role;
revoke all on function public.fish_status(text) from public, anon;
grant execute on function public.fish_status(text) to authenticated;
