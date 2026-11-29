# OrdCat 后端（Supabase + Lemon Squeezy）

1. Supabase 新建项目（地区 Singapore / Tokyo）。
2. SQL Editor 里运行 `schema.sql`，再运行 `square.sql`（任务广场 + 小鱼干），再运行 `signal.sql`（信号站📶 + 小猫等级 + 喵友 + 订阅会员）。完整顺序见文末：…→ `membership.sql` → `fish.sql`。
   **Lang：v0.2.41 起必须在 Supabase → SQL Editor 运行一次 `signal.sql`**，否则信号站、等级同步、加喵友都会提示「信号站服务器还没开通好」。可以重复运行。
3. Authentication → Providers：打开 Email（邮件模板里加入 `{{ .Token }}` 显示 6 位验证码）；要手机号就打开 Phone 并接入 Twilio 等短信服务。
4. 部署函数：`supabase functions deploy delete-account` 和 `supabase functions deploy lemon-webhook --no-verify-jwt`。
5. `supabase secrets set LEMON_WEBHOOK_SECRET=... LEMON_VARIANT_SKILLS='{"<variant id>":"x"}'`
6. Lemon Squeezy：建订阅商品「陪你刷推」¥39/月，打开 License keys；Webhook 指向 lemon-webhook。
7. 把 Project URL、anon key 写进 `config/remote.json` 的 `account`，付款链接写进 `billing.skills.x.checkout`，测试通过后把 `billing.enabled` 改成 true。

## 会员 + Stripe + OrdCat 托管模型（v0.2.46 起）

1. SQL Editor 运行 `account2.sql`，再运行 `membership.sql`（会员额度、用量记录、加油包、徽章分档）。`membership.sql` 要最后运行：以后重新运行 `signal.sql` 的话，记得再运行一次 `membership.sql`。
2. Stripe（Dashboard → Product catalog）建价格（方案 v2）：Pro €9.9/月、€95/年；Max €59/月、€566/年；加油包 €2.99（一次性，1500 条）；技能 喵推 / 喵手 / 喵传 各 €3/月，另建 8 折价 €2.4/月给 Pro / Max 会员（技能单独卖，任何会员都不包含）。
3. 部署函数：
   ```
   supabase functions deploy chat-proxy
   supabase functions deploy stripe-checkout
   supabase functions deploy stripe-webhook --no-verify-jwt
   ```
4. Secrets：
   ```
   supabase secrets set STRIPE_SECRET_KEY=sk_live_... STRIPE_WEBHOOK_SECRET=whsec_... SITE_URL=https://ordcat.de TOPUP_CREDITS=1500
   supabase secrets set STRIPE_PRICES='{"pro.month":"price_...","pro.year":"price_...","max.month":"price_...","max.year":"price_...","topup":"price_...","x.month":"price_...","agent.month":"price_...","miao.month":"price_...","x.month.member":"price_...","agent.month.member":"price_...","miao.month.member":"price_..."}'
   supabase secrets set DASHSCOPE_KEY=... OPENAI_KEY=... ZHIPU_KEY=...
   supabase secrets set HOSTED_MODELS='{"cn":{"base":"https://dashscope.aliyuncs.com/compatible-mode/v1","key":"DASHSCOPE_KEY","model":"qwen3.8-flash","in":0.11,"out":0.38,"extra":{"enable_thinking":false}},"intl":{"base":"https://api.openai.com/v1","key":"OPENAI_KEY","model":"gpt-6-luna","in":0.1,"out":0.5},"slow":{"base":"https://open.bigmodel.cn/api/paas/v4","key":"ZHIPU_KEY","model":"glm-4.7-flash","extra":{"thinking":{"type":"disabled"}}}}'
   ```
5. Stripe → Developers → Webhooks：URL `https://<project>.supabase.co/functions/v1/stripe-webhook`，事件 `checkout.session.completed`、`customer.subscription.created/updated/deleted`、`invoice.paid`。
6. Stripe → Settings → Billing → Customer portal：打开「取消订阅」「换卡」「换方案」。

## 小鱼干储值 + 邀请防刷（v0.2.62 起）

**运行顺序**（SQL Editor，每个都可以重复运行）：`schema.sql` → `square.sql` → `signal.sql` → `account2.sql` → `membership.sql` → **`fish.sql`**。
`fish.sql` 必须最后运行：它会替换 square.sql / account2.sql 里的几个函数（square_post / square_accept / square_cancel / fish_ensure / invite_my_code / invite_redeem）。以后重新运行了 square.sql 或 account2.sql，记得再运行一次 `fish.sql`。
第一次运行会把所有人现有的小鱼干余额搬进「奖励鱼干」（fish_wallets.reward），只搬一次。

1. Stripe → Product catalog 建 4 个一次性价格（EUR）：€5、€10、€30、€100（商品名比如「OrdCat 小鱼干 500 / 1050 / 3300 / 11500」）。
2. 把 price ID 加进 `STRIPE_PRICES`（保留原来的那些）：
   ```
   supabase secrets set STRIPE_PRICES='{…原来的…,"fish.5":"price_…","fish.10":"price_…","fish.30":"price_…","fish.100":"price_…"}'
   ```
   每档给多少条小鱼干由 stripe-checkout 里的 FISH_PACKS 决定（服务器说了算，App 传的数量不算）；`config/remote.json` 的 `billing.fishPacks` 只用来在 App 里显示（priceId 可以留空）。
   还没建商品时可以临时设 `STRIPE_FISH_INLINE=1`，按金额直接建临时价格（不建议长期用）。
3. 重新部署：`supabase functions deploy stripe-checkout` 和 `supabase functions deploy stripe-webhook --no-verify-jwt`。
4. Stripe → Webhooks：在原来的事件上再加 `checkout.session.async_payment_succeeded`（SEPA 等延迟到账的付款）。同一个 checkout session 只会加一次小鱼干。
5. 自动续费：`fish_autorenew_due()` 只给 service_role，续上 1 天内到期、开了自动续费的小鱼干会员 / 技能。以后用 pg_cron 或定时 Edge Function 每小时调一次，例如 `select cron.schedule('fish-renew', '17 * * * *', 'select public.fish_autorenew_due()');`。
6. 邀请奖励：`invite_settle()` 在邀请人打开邀请窗口时自动跑；也可以用 service_role 定时跑 `select public.invite_settle();` 给所有人结算。

函数一览（都是 security definer，锁行原子扣减，每笔写 fish_ledger，kind = paid | reward）：
- App 用：`fish_status(p_device)`、`fish_history(p_before, p_limit)`、`fish_buy(p_item, p_interval, p_auto)`（item：pro / max / x / agent / miao / credits）、`fish_set_autorenew(p_item, p_on)`、`invite_my_code(p_device)`、`invite_redeem(p_code, p_device)`、`invite_settle()`、`fish_balance()`（旧版 App 用，返回总数）
- 只给 service_role：`fish_topup(p_session, p_user, p_fish, p_cents, p_pack)`（stripe-webhook）、`fish_autorenew_due()`
- 内部：`fish_credit`、`fish_take`、`fish_price`、`fish_ensure`、`fish_note_device`

退款规则：猫帮圈任务记录了多少来自充值鱼干（square_tasks.fish_paid），取消时充值的部分退回充值鱼干、其余退回奖励鱼干。

## 喵副本 · 组队副本（v0.2.63 起）

**运行顺序**（SQL Editor，每个都可以重复运行）：`schema.sql` → `square.sql` → `signal.sql` → `account2.sql` → `membership.sql` → `fish.sql` → **`raids.sql`**。
`raids.sql` 用到 fish.sql 的 `fish_take` / `fish_credit` / `fish_note_device`，所以一定在 fish.sql 之后。它不改 square.sql 里的单人副本（square_tasks）。

1. SQL Editor 运行 `raids.sql`（新表 raids / raid_members / raid_steps / raid_jobs / raid_appeals / raid_ratings，全部开 RLS，只能通过函数写；raid_jobs 会加进 supabase_realtime）。
2. 部署 AI 裁判：`supabase functions deploy raid-judge --no-verify-jwt`（函数自己检查调用者：只认 service_role key 或 `JUDGE_HOOK_SECRET`）。
3. Secrets（裁判用 OpenAI 兼容接口；以后换成自建 RunPod 只改这三个）：
   ```
   supabase secrets set JUDGE_URL=https://…/v1 JUDGE_MODEL=… JUDGE_KEY=…
   supabase secrets set JUDGE_HOOK_SECRET=<随便一串长随机字符>
   ```
   没设 JUDGE_URL / JUDGE_MODEL / JUDGE_KEY 时，申诉一直是 `pending_judge`，不会被判，也不会自动退钱。
4. 定时调用裁判（也顺便跑 `raid_tick()`：72 小时自动通过、截止、结算）。Database → Extensions 打开 `pg_cron` 和 `pg_net`，然后：
   ```
   select cron.schedule('raid-judge', '*/10 * * * *', $$
     select net.http_post(url := 'https://<project>.supabase.co/functions/v1/raid-judge',
                          headers := '{"Content-Type":"application/json","x-judge-secret":"<JUDGE_HOOK_SECRET>"}'::jsonb,
                          body := '{}'::jsonb) $$);
   ```
   App 永远不直接调裁判。App 打开喵副本时也会跑 `raid_tick()`，所以不配 cron 也能结算，只是要有人打开。
5. 可选：完成奖励（只发奖励鱼干，默认每人每次 5 条，24 小时最多 3 次）。关掉：`insert into app_settings (key, value) values ('raid_bonus', '0') on conflict (key) do update set value = excluded.value;`

函数一览（都是 security definer，先锁副本行再动钱，每笔写 fish_ledger，task_id = 副本 id）：
- App 用：`raid_list(p_scope, p_limit)`、`raid_detail(p_raid)`、`raid_post_result(…)`、`raid_post_lend(…)`、`raid_join(…)`、`raid_leave`、`raid_kick`、`raid_cancel`、`raid_brief`、`raid_reassign`、`raid_submit`、`raid_decide`、`raid_appeal`、`raid_finish`、`raid_job_create`、`raid_job_cancel`、`raid_job_claim`、`raid_job_done`、`raid_job_fail`、`raid_rate`、`raid_captain_credit`、`raid_tick`
- 只给 service_role（raid-judge 用）：`raid_judge_claim`、`raid_judge_result`、`raid_judge_release`
- 内部：`raid_pay`（按奖池里充值 : 奖励的比例付出）、`raid_pay_step`、`raid_try_settle`、`raid_close`、`raid_start`、`raid_bonus`、`raid_lacks`、`raid_row`

规则摘要：结果副本奖池发布时锁住（先奖励鱼干再充值鱼干）；分钱比例、清单、奖池、价格发布后不能改（触发器也拦）；退回必须勾清单项 + 写理由；返工一次；72 小时不验收自动通过；申诉 10 条（不退），AI 裁判只按清单判、引用原文，判赢直接付钱并记队长「输掉申诉」；借猫副本每个活先按上限预留，做完按 min(上报, 单活上限, 2×字数+500, 每小时 60000 token) 计费，绝不超预算；结束时按用量付给队友，剩下退回队长。同一台设备或同一 IP 不能进同一个副本。

## Kündigungsbutton + Widerrufsfunktion（BGB §312k / §356a，2026-11-27 起）

官网 `kuendigen.html`（「Verträge hier kündigen」→ 确认页 →「jetzt kündigen」）和 `widerruf.html#widerrufen`（「Vertrag widerrufen」→「Widerruf bestätigen」）不用登录，直接 POST 到 Edge Function `cancel-contract`。

**运行顺序**（SQL Editor，可以重复运行）：`schema.sql` → `square.sql` → `signal.sql` → `account2.sql` → `membership.sql` → `fish.sql` → `raids.sql` → **`cancel.sql`**。
`cancel.sql` 建表 `cancel_requests`（开 RLS、没有 policy，只有 service_role 能读写）和两个只给 service_role 的函数：`cancel_find_user(p_email)`（邮箱 → auth.users.id）、`cancel_recent(p_ip_hash, p_email)`（限流计数）。

1. SQL Editor 运行 `cancel.sql`。
2. 部署（必须 `--no-verify-jwt`，网页没有登录 token）：
   ```
   supabase functions deploy cancel-contract --no-verify-jwt
   supabase functions deploy stripe-checkout
   ```
3. Secrets：
   ```
   supabase secrets set RESEND_API_KEY=re_…
   # 可选：CANCEL_MAIL_BCC=<你的邮箱>（每封确认抄送一份给自己），CANCEL_MAIL_FROM='OrdCat <noreply@ordcat.de>'
   ```
   Resend 里 `ordcat.de` 这个域名要是已验证状态（登录验证码已经在用 noreply@ordcat.de 的话就已经好了）。
   没设 `RESEND_API_KEY` 时：照样保存、网页照样显示可打印的确认，只是不发邮件（`email_sent = false`, `email_error = 'RESEND_API_KEY missing'`）。
   `STRIPE_SECRET_KEY` / `STRIPE_PRICES` 用已有的。
4. Stripe → Settings → Public details（Business details）里填 **Terms of service URL = https://ordcat.de/terms.html**。
   stripe-checkout 现在给每个 Checkout Session 加了必须勾选的 `consent_collection[terms_of_service]=required` 和 `custom_text[terms_of_service_acceptance]`（zh / en / de，按 App 传的 locale，其它用英文）；没填这个 URL 的话 Stripe 会拒绝创建付款页。

函数做的事：
- 校验输入（邮箱、合同 pro / max / x / agent / miao / all，特别解约要写理由，日期），蜜罐字段，按 IP 哈希限流（每 IP 每小时 8 次、每天 20 次；每个邮箱每天 3 次，billing_fix.sql 起）。邮件里用户填的理由 / 姓名 / 说明只转义、不变成链接（网址写成 hxxps[:]//…）。
- 先存 `cancel_requests`（收到时间 = 生效的送达时间），再处理：
  - Kündigung：按邮箱找账号的订阅（`subscriptions`，provider = stripe）+ Stripe 里同邮箱的 customer 的订阅，匹配的设 `cancel_at_period_end = true`；小鱼干开通的（provider = fish）关掉 `auto_renew`。合同选「all」就全部。
  - 特别解约（außerordentlich）、希望日期晚于当前周期结束 → 也停续费，但 `status = manual`，要你手动处理（立即解约要不要退款 / 按日期设 `cancel_at`）。
  - 找不到订阅 → `status = no_match`，邮件里说会人工核实。
  - Widerruf：只保存 + 确认，`status = manual`，退款你在 Stripe 里手动做（服务按已用天数扣）。
- 马上用 Resend 发确认邮件（内容、收到日期时间 UTC 和 Europe/Berlin、结束日期），网页只显示内容和收到时间（不在网页上透露这个邮箱有没有订阅）。

查待处理：
```
select id, received_at, action, kind, email, contract, requested_date, status, matched, reason
  from cancel_requests where status in ('manual','no_match','error') and handled_at is null order by received_at;
```

## 付款流程整理 · 结算单 · 确认邮件（v0.2.64，2026-11-27）

参考 ChatGPT Plus / Claude Pro / Cursor：一个「当前方案」卡片、一个方案选择（免费版 / Pro / Max，月付 / 年付）、换方案只走 Stripe Customer Portal（不会出现第二份订阅），付完有结算单页面和确认邮件。

**运行顺序**（SQL Editor，每个都可以重复运行）：`schema.sql` → `square.sql` → `signal.sql` → `account2.sql` → `membership.sql` → `fish.sql` → `raids.sql` → `cancel.sql` → **`receipts.sql`** → `plan_change.sql`（App 里换方案：预约降级的 pending_* 列 + 升级 / 预约邮件；已经跑过 receipts.sql 的只要跑这一个）。
`receipts.sql`：`subscriptions` 加 4 列（`billing_interval`、`cancel_at_period_end`、`amount_cents`、`currency`，App 的会员卡片显示用）+ 新表 `receipt_emails`（邮件幂等标记，开 RLS、只给 service_role）。没运行它之前 webhook 照样能开会员，只是不发邮件、App 看不到月付 / 年付和「已取消」。

### Lang 要做的（按顺序）
1. SQL Editor 运行 `receipts.sql`。
2. 部署 / 重新部署三个函数（Dashboard 编辑器里粘贴 `index.ts` 也行）：
   ```
   supabase functions deploy checkout-receipt --no-verify-jwt     # 新：结算单页面用，网页不登录，必须关 JWT
   supabase functions deploy stripe-checkout
   supabase functions deploy stripe-webhook --no-verify-jwt
   ```
   Secrets 不用新加（`RESEND_API_KEY`、`CANCEL_MAIL_BCC` 和 cancel-contract 共用；可选 `RECEIPT_ORIGINS`，默认 `https://ordcat.de,https://www.ordcat.de`）。
3. Stripe → Developers → Webhooks → 你的 endpoint → 事件里**加上 `invoice.payment_failed`**（完整列表：`checkout.session.completed`、`checkout.session.async_payment_succeeded`、`customer.subscription.created`、`customer.subscription.updated`、`customer.subscription.deleted`、`invoice.paid`、`invoice.payment_failed`）。
4. Stripe → Settings → Billing → **Customer portal**：
   - 打开「Customers can switch plans」，把 Pro 和 Max 两个商品（月付 + 年付 4 个价格）都加进去；
   - 升级：Prorate（立即按比例计费）；**降级：选「At the end of the billing period」**（等当期结束再降）；
   - 打开取消订阅（cancel at end of billing period）和更新付款方式。
   没打开「换方案」时，App 的「升级 / 降级 / 改为年付」会退回普通 Portal 页面（也能用，只是少一步直达）。
5. Stripe → Settings → Billing → Subscriptions and emails → Manage failed payments：建议开 Smart Retries，全部重试失败后「Cancel the subscription」（→ `customer.subscription.deleted` → 回到免费版）。

### 函数做的事
- **stripe-checkout**
  - `success_url = https://ordcat.de/thanks.html?session_id={CHECKOUT_SESSION_ID}`（结算单），`cancel_url = …/thanks.html?session_id={CHECKOUT_SESSION_ID}&cancelled=1`（「订单未完成，没有扣款」）。Stripe 官方只承诺在 success_url 里替换 `{CHECKOUT_SESSION_ID}`；如果 cancel_url 里没替换，页面照样显示「订单未完成」，只是不显示刚才选的商品。
  - 返回 `{url, id}`，App 用 id 打开同一张结算单。
  - 年付 Pro / Max：Stripe 付款按钮下面显示「原价 €118.80/年（€9.90 × 12），年付优惠 −€23.80，实付 €95/年」（zh / en / de，`custom_text[submit]`）。不用优惠券（优惠券会跟着订阅走，Portal 里换方案时也会带上）。价格表写在 `PLAN_CENTS`，改价时记得同步。
  - **不会有第二份订阅**：这个 Stripe 客户已经有 Pro / Max（或同一个技能）时，不建新 Checkout，而是返回 Portal：换方案 / 换月付年付 → `subscription_update_confirm` 直达确认页；同一个方案 → 普通 Portal；扣款失败中 → 先更新付款方式。
  - `{"portal":true,"flow":"payment"}` 直达「更新付款方式」，`{"portal":true,"flow":"cancel","item":"pro"}` 直达「取消订阅」。
  - 只买过小鱼干的人也复用同一个 Stripe customer（按 metadata.user_id 搜索）。
  - `metadata[lang]` / `subscription_data[metadata][lang]` = App 语言（邮件用）。
- **checkout-receipt**（新，`--no-verify-jwt`）：`GET ?session_id=cs_…` → 只返回结算单字段（商品、周期 / 小鱼干数量、金额、增值税、时间、卡品牌 + 后四位、**打码邮箱** m***@langgo.de、下次续费、Stripe 收据 / 发票 PDF 链接）。未付款的 session（返回 / 过期）只返回 `state: open|expired` 和商品，不含付款信息。CORS 只给 ordcat.de；每 IP 10 分钟 30 次、每个 session 20 次。
- **stripe-webhook**
  - 方案按价格 ID 认（Portal 里 Pro ↔ Max 换了以后 metadata 还是旧的）；写 `billing_interval` / `cancel_at_period_end` / `amount_cents` / `currency`；`invoice.payment_failed` → 订阅存成 `past_due`（会员照常，App 显示「更新付款方式」）；订阅删除 → `canceled` → 免费版。
  - 邮件（Resend，按 metadata.lang：zh / en / de，非德语时附德文版，以德文为准）：
    1. 购买确认（BGB §312f Vertragsbestätigung）：卖家、商品、含税价格、日期、付款方式、订阅的续费周期和怎么取消、付款时给的同意（数字内容 → 失去撤回权 §356 Abs. 6；服务 → 按天付费 §357a Abs. 2）、用户协议 / 撤回说明 / 结算单 / Stripe 收据链接，并附完整德文 Widerrufsbelehrung + Muster-Widerrufsformular。
    2. 续费收据（`invoice.paid`，`subscription_cycle`）。
    3. 扣款失败（每张发票一次，附 Stripe 付款链接）。
    4. 在 Portal 里取消的确认（kuendigen.html 取消的由 cancel-contract 自己发，不重复）。
  - 幂等：先在 `receipt_emails` 占位（`cs_…` / `in_…` / `fail:in_…` / `cancel:sub_…:<结束时间>`）再发；Resend 失败只记 `status = failed`，webhook 照样回 200。补发：删掉那一行，在 Stripe → Webhooks 里对那个事件点「Resend」。

### 本地测试（不连网，不用真 key）
```
cd app/OrdCat/supabase
deno test --import-map tests/import_map.json --allow-env --allow-read tests/      # 58 个：checkout / webhook / receipt / cancel-contract / chat-proxy / delete-account（billing_fix_test.ts = 审计修复）
python3 tests/site_check.py ../../../site /tmp/shots                               # 结算单 / 价格页 / 取消页，zh+en、深浅色
```
`tests/fake_stripe.ts` 假的 Stripe + Resend，`tests/fake_supabase.ts` 假的数据库（通过 import_map 换掉 npm:@supabase/supabase-js）。
网页演示：`https://ordcat.de/thanks.html?demo=1&state=paid|yearly|fish|processing|cancelled|updated|invalid`（标着「示例」，不发请求）。

查邮件状态：
```
select id, kind, item, lang, status, error, created_at from receipt_emails order by created_at desc limit 50;
```

## 付款审计修复（billing_fix.sql，2026-11-27）

审计报告里 3 个严重（S1–S3）+ 7 个中等（M1–M7）问题的修复。没改价格、额度、自定义鱼干上限（€10,000）。

**运行顺序**：线上库已经跑过前面所有文件，只要在最后运行 **`billing_fix.sql`**（可以重复运行）。
新装：`schema.sql` → `square.sql` → `signal.sql` → `account2.sql` → `membership.sql` → `fish.sql` → `raids.sql` → `cancel.sql` → `receipts.sql` → `plan_change.sql` → `unpaid_mail.sql` → `topup_off.sql` → `billing_fix.sql`（前面的文件里已经包含同样的改动，最后这个跑不跑结果一样）。

部署（先跑 SQL 再部署；chat-proxy 依赖新函数 proxy_reserve）：
```
supabase functions deploy chat-proxy --project-ref edmfdczdadfaafwkhohj
supabase functions deploy delete-account --project-ref edmfdczdadfaafwkhohj
supabase functions deploy stripe-checkout --project-ref edmfdczdadfaafwkhohj
supabase functions deploy stripe-webhook --no-verify-jwt --project-ref edmfdczdadfaafwkhohj
supabase functions deploy cancel-contract --no-verify-jwt --project-ref edmfdczdadfaafwkhohj
```
不用新 secret（delete-account 用已有的 `STRIPE_SECRET_KEY`）。受限密钥 `rk_…` 要有：Subscriptions 写、Checkout Sessions 写、Customers 读、Charges / Disputes 读、Invoices 读（含 invoice_payments）。

Stripe → Webhooks 事件（一共 16 个）：`checkout.session.completed`、`checkout.session.async_payment_succeeded`、`checkout.session.expired`、`customer.subscription.created`、`customer.subscription.updated`、`customer.subscription.deleted`、`invoice.paid`、`invoice.payment_failed`、`subscription_schedule.created`、`subscription_schedule.updated`、`subscription_schedule.released`、`subscription_schedule.canceled`、`subscription_schedule.completed`、`subscription_schedule.aborted`、**`charge.refunded`**、**`charge.dispute.created`**。

改了什么：
- S1 chat-proxy：先 `proxy_reserve`（锁钱包、马上扣额度并写 usage_ledger，限速 / 每日上限都按这一行算）再调模型，结束后 `proxy_settle` 多退少补；上游出错 `proxy_release` 全部退回；客户端中途断开，预扣的就是最终扣费。`max_tokens` 不是数字时用 1500。
- S2 delete-account：先立即取消这个账号在 Stripe 的所有还会扣钱的订阅（不按比例退款，见 terms.html §7.3；有预约的降级先 release），Stripe 失败就不删号、返回 409。webhook 遇到已删账号（外键错误）用 user_id = null 保存，不再 500。
- S3 退款 / 拒付：小鱼干充值 → `fish_reverse` 按退款（或拒付）金额比例收回充值鱼干（同一笔充值累计、每个退款步骤 / 拒付只算一次），不够的记 `fish_wallets.debt`；有欠款时充值鱼干冻结（`fish_take` 拒绝），新进来的充值鱼干先还欠款，欠款队长的副本付给别人只付奖励鱼干。订阅：拒付 → 立即取消（会员马上关）；订阅发票全额退款 → 立即取消。加油包退款只记日志。拒付赢了（钱退回来）要手动处理：`update fish_wallets set debt = …` 或 `fish_credit`。
- M1 订阅事件一律先从 Stripe 取最新订阅再保存。M2 `credit_new_period(p_user, p_invoice)` 每张发票一次（表 credit_periods）。M3 past_due 期间不发下个月额度（上月剩余清零，不结转）。M4 状态白名单 active / trialing / past_due（+ 旧 Lemon on_trial / cancelled）。M5 见上面 cancel-contract。M6 开新的订阅 Checkout 前，把这个用户同类（方案 / 同一技能）还开着的 Checkout 过期掉（不发未付款提醒）。M7 credit_topup / credit_new_period / ord_wallet_sync / fish_reverse 出错 → 500，Stripe 重试（都幂等）。

查欠款 / 收回记录：
```
select user_id, paid, reward, debt from fish_wallets where debt > 0;
select * from fish_reversals order by at desc limit 50;
```

## 拒付停用 + 欠款可见（dispute_stop.sql，2026-11-29）

**运行顺序**：线上库在 `billing_fix.sql` 之后运行 **`dispute_stop.sql`**（可以重复运行；再跑一次 billing_fix.sql 也不会覆盖它）。新装：`fish.sql` 里已经包含同样的内容。
先跑 SQL，再 `supabase functions deploy stripe-webhook --no-verify-jwt --project-ref edmfdczdadfaafwkhohj`（新 webhook 调 `fish_dispute_stop`；SQL 还没跑时拒付会 500，Stripe 重试）。不用新 secret / 新事件。

- `fish_status` 多返回 `debt`、`frozen`（debt > 0 = 充值鱼干冻结）；App 显示「欠 N 条小鱼干，充值后自动抵扣」。新充值先还欠款（`fish_credit`，流水 `debt_repay`）。
- 拒付（`charge.dispute.created`，小鱼干充值）：`fish_reverse` 之后 `fish_dispute_stop(session, dispute id)` 立刻停掉这个用户用小鱼干开的会员 / 技能（provider = 'fish'）中，**这笔充值到账之后**有过充值鱼干扣款（`buy:…` / `renew:…`）的那些：status canceled、ends_at = now、不续费、renew_error「拒付：已停用」，然后 `ord_wallet_sync`。不退小鱼干，不封号。停了哪些写在 `fish_reversals.stopped`。充值鱼干不分批次，所以规则是「充值之后用过任何充值鱼干就停」；充值之前买的不停。加油包（credit_wallets.bonus）、喵副本 / 猫帮圈的钱不动。
- Lang 主动退款（`charge.refunded`）：和以前一样，只收回鱼干 / 记欠款 / 冻结，不停东西。订阅付款被拒付：和以前一样立即取消。
- `fish_autorenew_due`：有欠款时不续费（关掉自动续费，renew_error 写原因）。

查拒付停用：`select id, user_id, reason, taken, debt, stopped from fish_reversals where cardinality(stopped) > 0 order by at desc;`
