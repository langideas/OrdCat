// Billing audit fixes (S1–S3, M1–M7, 2026-11-27): the cases that proved each issue, now asserting the fixed behaviour.
//   cd app/OrdCat/supabase && deno test --import-map tests/import_map.json --allow-env --allow-read tests/
// SQL side (proxy_reserve / fish_reverse / credit_new_period / status whitelist …) is tested on a local Postgres; see billing_fix.sql.
import { assert, assertEquals, assertStringIncludes } from "jsr:@std/assert@1";
import { db } from "./fake_supabase.ts";
import { installFetch, stripe } from "./fake_stripe.ts";

const PRICES = {
  "pro.month": "price_pro_m", "pro.year": "price_pro_y", "max.month": "price_max_m", "max.year": "price_max_y",
  "topup": "price_topup", "x.month": "price_x", "fish.5": "price_f5",
};
const env: Record<string, string> = {
  SUPABASE_URL: "https://x.supabase.co", SUPABASE_SERVICE_ROLE_KEY: "service", SUPABASE_ANON_KEY: "anon",
  STRIPE_SECRET_KEY: "sk_test_fake", STRIPE_WEBHOOK_SECRET: "whsec_test", STRIPE_PRICES: JSON.stringify(PRICES),
  SITE_URL: "https://ordcat.de", RESEND_API_KEY: "re_test",
  HOSTED_MODELS: JSON.stringify({
    intl: { base: "https://llm.test/v1", key: "LLM_KEY", model: "luna", in: 0.1, out: 0.5 },
    slow: { base: "https://llm.test/v1", key: "LLM_KEY", model: "slowcat" },
    premium: { "terra": { base: "https://llm.test/v1", key: "LLM_KEY", model: "terra", mult: 10 } },
  }),
  LLM_KEY: "k",
};
for (const [k, v] of Object.entries(env)) Deno.env.set(k, v);
installFetch();

// Fake model server (chat-proxy upstream): a stream that never ends by itself, or an error.
const llm = { status: 200, calls: 0, lastBody: null as any, pt: 9000, ct: 7 };
const stripeFetch = globalThis.fetch;
globalThis.fetch = (async (input: string | URL | Request, init?: RequestInit) => {
  const url = new URL(typeof input === "string" ? input : input instanceof URL ? input.href : input.url);
  if (url.host !== "llm.test") return stripeFetch(input, init);
  llm.calls++;
  llm.lastBody = JSON.parse(String(init?.body ?? "{}"));
  if (llm.status !== 200) return new Response("upstream down", { status: llm.status });
  const enc = new TextEncoder();
  let n = 0;
  const body = new ReadableStream<Uint8Array>({
    async pull(c) {
      await new Promise((r) => setTimeout(r, 5));
      if (llm.lastBody.stream === false) { c.close(); return; }
      if (n++ < 3) c.enqueue(enc.encode('data: {"choices":[{"delta":{"content":"hi"}}]}\n'));
      else {
        c.enqueue(enc.encode(`data: {"choices":[],"usage":{"prompt_tokens":${llm.pt},"completion_tokens":${llm.ct}}}\n\ndata: [DONE]\n`));
        c.close();
      }
    },
  });
  if (llm.lastBody.stream === false) {
    return new Response(JSON.stringify({ choices: [{ message: { content: "hi" } }], usage: { prompt_tokens: 10, completion_tokens: 2 } }),
      { headers: { "Content-Type": "application/json" } });
  }
  return new Response(body, { headers: { "Content-Type": "text/event-stream" } });
}) as typeof fetch;

const handlers: Record<string, (r: Request) => Promise<Response>> = {};
async function load(name: string) {
  let h: any = null;
  // @ts-ignore test stub
  Deno.serve = (fn: any) => { h = fn; return {} as any; };
  await import(`../functions/${name}/index.ts?fix`);
  handlers[name] = h;
}
await load("stripe-webhook");
await load("stripe-checkout");
await load("cancel-contract");
await load("delete-account");
await load("chat-proxy");

const UID = "11111111-2222-3333-4444-555555555555";
function fresh() {
  db.reset(); stripe.reset();
  llm.status = 200; llm.calls = 0; llm.lastBody = null; llm.pt = 9000; llm.ct = 7;
  db.users.set("good", { id: UID, email: "mia@langgo.de" });
  db.rpc.set("ord_plan", () => "free");
}
async function sign(raw: string) {
  const t = Math.floor(Date.now() / 1000);
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode("whsec_test"), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const mac = await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(t + "." + raw));
  return "t=" + t + ",v1=" + [...new Uint8Array(mac)].map((b) => b.toString(16).padStart(2, "0")).join("");
}
async function hook(type: string, object: any, id = "evt_" + crypto.randomUUID()) {
  const raw = JSON.stringify({ id, type, created: 1790000000, livemode: false, data: { object } });
  return handlers["stripe-webhook"](new Request("https://x", { method: "POST", headers: { "Stripe-Signature": await sign(raw) }, body: raw }));
}
const subObj = (status: string, extra: Record<string, any> = {}) => ({
  id: "sub_1", object: "subscription", customer: "cus_1", status,
  cancel_at_period_end: false, cancel_at: null, metadata: { user_id: UID, item: "pro" }, ended_at: status === "canceled" ? 1790000000 : null,
  items: { data: [{ id: "si_1", current_period_end: 1900000000, price: { id: "price_pro_m", unit_amount: 990, currency: "eur", recurring: { interval: "month" } } }] },
  ...extra,
});

// ---------------- M1 · out-of-order subscription events ----------------
Deno.test("M1: a stale 'updated' (active) after 'deleted' no longer revives the plan (state re-read from Stripe)", async () => {
  fresh();
  stripe.subs.set("sub_1", subObj("canceled"));                       // what Stripe says now
  assertEquals((await hook("customer.subscription.deleted", subObj("canceled"))).status, 200);
  assertEquals((await hook("customer.subscription.updated", subObj("active"))).status, 200);   // late retry of an old event
  const row = db.t("subscriptions")[0];
  assertEquals(row.status, "canceled");
  assert(row.ends_at, "ended");
});

Deno.test("M1: subscription Stripe can't find (404) → the event copy is saved; other Stripe errors → 500 (retry)", async () => {
  fresh();
  assertEquals((await hook("customer.subscription.updated", subObj("active"))).status, 200);
  assertEquals(db.t("subscriptions")[0].status, "active");
  fresh();
  stripe.subs.set("sub_1", subObj("active"));
  const f = globalThis.fetch;
  globalThis.fetch = (async (i: any, init?: any) => String(i).includes("/v1/subscriptions/sub_1")
    ? new Response(JSON.stringify({ error: { message: "rate limit" } }), { status: 429 }) : f(i, init)) as typeof fetch;
  try {
    assertEquals((await hook("customer.subscription.updated", subObj("active"))).status, 500);
  } finally { globalThis.fetch = f; }
});

// ---------------- M2 · duplicate invoice.paid ----------------
Deno.test("M2: duplicate invoice.paid → credit_new_period gets the invoice id; the 2nd call adds nothing", async () => {
  fresh();
  stripe.subs.set("sub_1", subObj("active"));
  const seen = new Set<string>();
  let refills = 0;
  db.rpc.set("credit_new_period", (a: any) => { if (seen.has(a.p_invoice)) return false; seen.add(a.p_invoice); refills++; return true; });
  const inv = { id: "in_r1", object: "invoice", billing_reason: "subscription_cycle", subscription: "sub_1", status: "paid", amount_paid: 990, currency: "eur" };
  assertEquals((await hook("invoice.paid", inv, "evt_same")).status, 200);
  assertEquals((await hook("invoice.paid", inv, "evt_same")).status, 200);
  const calls = db.rpcCalls.filter((c) => c.name === "credit_new_period");
  assert(calls.every((c) => c.args.p_invoice === "in_r1" && c.args.p_user === UID));
  assertEquals(refills, 1);
});

// ---------------- M7 · RPC errors keep Stripe retrying ----------------
Deno.test("M7: credit_topup / credit_new_period / ord_wallet_sync errors → 500 so Stripe retries", async () => {
  fresh();
  db.rpc.set("credit_topup", () => { throw new Error("db down"); });
  const s = { id: "cs_test_top", object: "checkout.session", mode: "payment", status: "complete", payment_status: "paid", currency: "eur",
    amount_total: 299, metadata: { user_id: UID, item: "topup", credits: "1500" } };
  assertEquals((await hook("checkout.session.completed", s)).status, 500);

  fresh();
  stripe.subs.set("sub_1", subObj("active"));
  db.rpc.set("credit_new_period", () => { throw new Error("db down"); });
  const inv = { id: "in_r2", object: "invoice", billing_reason: "subscription_cycle", subscription: "sub_1", status: "paid" };
  assertEquals((await hook("invoice.paid", inv)).status, 500);

  fresh();
  stripe.subs.set("sub_1", subObj("active"));
  db.rpc.set("ord_wallet_sync", () => { throw new Error("db down"); });
  assertEquals((await hook("customer.subscription.updated", subObj("active"))).status, 500);
});

// ---------------- S2 · deleted account ----------------
Deno.test("S2 webhook: renewal for a deleted account (FK error) → row saved without user, 200, no wallet / credits", async () => {
  fresh();
  stripe.subs.set("sub_1", subObj("active"));
  db.upsertCheck.set("subscriptions", (r) => r.user_id ? { message: 'insert or update on table "subscriptions" violates foreign key constraint "subscriptions_user_id_fkey"', code: "23503" } : null);
  const inv = { id: "in_r3", object: "invoice", billing_reason: "subscription_cycle", subscription: "sub_1", status: "paid" };
  assertEquals((await hook("invoice.paid", inv)).status, 200);
  assertEquals((await hook("customer.subscription.updated", subObj("active"))).status, 200);
  const row = db.t("subscriptions")[0];
  assertEquals(row.user_id, null);
  assertEquals(row.status, "active");
  assert(!db.rpcCalls.some((c) => c.name === "credit_new_period" || c.name === "ord_wallet_sync"));
});

const delAccount = () => handlers["delete-account"](new Request("https://x/functions/v1/delete-account", {
  method: "POST", headers: { Authorization: "Bearer good" },
}));

Deno.test("S2 delete-account: cancels live Stripe subscriptions now (no proration), releases a booked change, then deletes", async () => {
  fresh();
  stripe.customers.set("cus_1", { id: "cus_1", email: "mia@langgo.de", metadata: { user_id: UID } });
  stripe.subs.set("sub_1", subObj("active"));
  stripe.subs.set("sub_x", { ...subObj("past_due"), id: "sub_x", metadata: { user_id: UID, item: "x" } });
  stripe.subs.set("sub_old", { ...subObj("canceled"), id: "sub_old" });
  db.t("subscriptions").push({ id: "sub_1", user_id: UID, customer_id: "cus_1", skill: "pro", status: "active", provider: "stripe" });
  // a booked downgrade on sub_1
  await stripe.subs.get("sub_1");
  const sched = { id: "sub_sched_1", object: "subscription_schedule", status: "active", subscription: "sub_1", phases: [], params: [] };
  stripe.schedules.set("sub_sched_1", sched);
  stripe.subs.get("sub_1")!.schedule = "sub_sched_1";

  const r = await delAccount();
  assertEquals(r.status, 200);
  assertEquals(stripe.subs.get("sub_1")!.status, "canceled");
  assertEquals(stripe.subs.get("sub_x")!.status, "canceled");
  assertEquals(stripe.deleted.length, 2, "only the live ones");
  assert(stripe.deleted.every((d) => d.query.prorate === "false"), "no proration refund");
  assert(stripe.posts.some((p) => p.path === "subscription_schedules/sub_sched_1/release"), "schedule released first");
  assertEquals(db.deletedUsers, [UID]);
  assertEquals(db.t("subscriptions").length, 0);
});

Deno.test("S2 delete-account: Stripe cancel fails → 409 with a clear message, account NOT deleted", async () => {
  fresh();
  stripe.customers.set("cus_1", { id: "cus_1", email: "mia@langgo.de", metadata: { user_id: UID } });
  stripe.subs.set("sub_1", subObj("active"));
  stripe.failDelete = true;
  const r = await delAccount();
  assertEquals(r.status, 409);
  const j = await r.json();
  assertEquals(j.reason, "stripe_cancel_failed");
  assertStringIncludes(j.error, "账号没有注销");
  assertEquals(db.deletedUsers.length, 0);
  // Stripe customer search not reachable → also not deleted (can't be sure nothing keeps charging)
  fresh();
  stripe.searchDisabled = true;
  assertEquals((await delAccount()).status, 409);
  assertEquals(db.deletedUsers.length, 0);
  // no Stripe customer at all → deleted
  fresh();
  assertEquals((await delAccount()).status, 200);
  assertEquals(db.deletedUsers, [UID]);
});

// ---------------- S3 · refunds and chargebacks ----------------
function fishSession(id = "cs_test_fish1", pi = "pi_f1", cents = 1000000) {
  const s = { id, object: "checkout.session", mode: "payment", status: "complete", payment_status: "paid", payment_intent: pi,
    customer: "cus_1", amount_total: cents, currency: "eur", metadata: { user_id: UID, item: "fish", pack: "custom", amount_eur: String(cents / 100) } };
  stripe.sessions.set(id, s);
  return s;
}

Deno.test("S3: charge.refunded on a Dried Fish top-up → fish_reverse by the refunded share (key per refund step)", async () => {
  fresh();
  fishSession();
  db.rpc.set("fish_reverse", () => ({ ok: true, reversed: 1, debt: 0 }));
  const ch = { id: "ch_f1", object: "charge", amount: 1000000, amount_refunded: 250000, refunded: false, payment_intent: "pi_f1" };
  assertEquals((await hook("charge.refunded", ch)).status, 200);
  assertEquals((await hook("charge.refunded", { ...ch, amount_refunded: 1000000, refunded: true })).status, 200);
  const calls = db.rpcCalls.filter((c) => c.name === "fish_reverse").map((c) => c.args);
  assertEquals(calls.length, 2);
  assertEquals(calls[0], { p_session: "cs_test_fish1", p_key: "refund:ch_f1:250000", p_refunded_cents: 250000, p_total_cents: 1000000, p_reason: "refund" });
  assertEquals(calls[1].p_key, "refund:ch_f1:1000000");
  assertEquals(stripe.deleted.length, 0);
});

Deno.test("S3: charge.dispute.created on a top-up → fish_reverse keyed by the dispute id; RPC error → 500", async () => {
  fresh();
  fishSession();
  stripe.charges.set("ch_f1", { id: "ch_f1", object: "charge", amount: 1000000, amount_refunded: 0, payment_intent: "pi_f1" });
  db.rpc.set("fish_reverse", () => ({ ok: true }));
  const dp = { id: "dp_1", object: "dispute", charge: "ch_f1", amount: 1000000, reason: "fraudulent" };
  assertEquals((await hook("charge.dispute.created", dp)).status, 200);
  const c = db.rpcCalls.find((x) => x.name === "fish_reverse")!.args;
  assertEquals(c.p_key, "dp_1");
  assertEquals(c.p_reason, "dispute");
  assertEquals(c.p_refunded_cents, 1000000);
  db.rpc.set("fish_reverse", () => { throw new Error("db down"); });
  assertEquals((await hook("charge.dispute.created", { ...dp, id: "dp_2" })).status, 500);
});

Deno.test("S3: dispute on a subscription payment → subscription cancelled now, access gone", async () => {
  fresh();
  stripe.subs.set("sub_1", subObj("active"));
  // renewal invoice paid by pi_r1 (found through invoice_payments, newer API versions)
  stripe.invoices.set("in_r9", { id: "in_r9", object: "invoice", payment_intent: "pi_r1", parent: { subscription_details: { subscription: "sub_1" } } });
  stripe.charges.set("ch_r1", { id: "ch_r1", object: "charge", amount: 990, amount_refunded: 0, payment_intent: "pi_r1" });
  assertEquals((await hook("charge.dispute.created", { id: "dp_s", object: "dispute", charge: "ch_r1", amount: 990 })).status, 200);
  assertEquals(stripe.deleted.length, 1);
  assertEquals(stripe.deleted[0].query.prorate, "false");
  const row = db.t("subscriptions").find((r) => r.id === "sub_1")!;
  assertEquals(row.status, "canceled");
  assert(row.ends_at && Date.parse(row.ends_at) <= Date.now() + 1000, "ends now");
  // Stripe retries the event: already canceled → still 200, state saved
  assertEquals((await hook("charge.dispute.created", { id: "dp_s", object: "dispute", charge: "ch_r1", amount: 990 })).status, 200);
});

Deno.test("S3: full refund of a subscription's first invoice → cancelled now; partial refund → access unchanged", async () => {
  fresh();
  stripe.subs.set("sub_1", subObj("active"));
  stripe.sessions.set("cs_sub", { id: "cs_sub", object: "checkout.session", mode: "subscription", status: "complete", payment_intent: "pi_s1",
    subscription: "sub_1", customer: "cus_1", metadata: { user_id: UID, item: "pro" } });
  const ch = { id: "ch_s1", object: "charge", amount: 990, amount_refunded: 300, refunded: false, payment_intent: "pi_s1" };
  assertEquals((await hook("charge.refunded", ch)).status, 200);
  assertEquals(stripe.deleted.length, 0);
  assertEquals(stripe.subs.get("sub_1")!.status, "active");
  assertEquals((await hook("charge.refunded", { ...ch, amount_refunded: 990, refunded: true })).status, 200);
  assertEquals(stripe.subs.get("sub_1")!.status, "canceled");
  assertEquals(db.t("subscriptions").find((r) => r.id === "sub_1")!.status, "canceled");
});

// ---------------- M6 · one open subscription checkout at a time ----------------
Deno.test("M6: a new plan checkout expires the user's other open plan checkouts (no reminder mail for them)", async () => {
  fresh();
  stripe.customers.set("cus_1", { id: "cus_1", email: "mia@langgo.de", metadata: { user_id: UID } });
  db.t("subscriptions").push({ id: "fish:x", user_id: UID, customer_id: "cus_1", skill: "x", provider: "fish" });
  const open = (id: string, mode: string, item: string) =>
    stripe.sessions.set(id, { id, object: "checkout.session", customer: "cus_1", mode, status: "open", created: 1790000000, metadata: { item } });
  open("cs_open_max", "subscription", "max");
  open("cs_open_pro", "subscription", "pro");
  open("cs_open_x", "subscription", "x");
  open("cs_open_fish", "payment", "fish");
  const r = await handlers["stripe-checkout"](new Request("https://x", {
    method: "POST", headers: { Authorization: "Bearer good", "Content-Type": "application/json" },
    body: JSON.stringify({ item: "pro", interval: "month" }),
  }));
  assertEquals(r.status, 200);
  assertEquals(stripe.expired.sort(), ["cs_open_max", "cs_open_pro"]);
  assertEquals(stripe.sessions.get("cs_open_x")!.status, "open");
  assertEquals(stripe.sessions.get("cs_open_fish")!.status, "open");
  const keys = db.t("receipt_emails").map((x) => x.id).sort();
  assertEquals(keys, ["unpaid:cs_open_max", "unpaid:cs_open_pro"]);
  assert(db.t("receipt_emails").every((x) => x.status === "skipped"));
  assertEquals(stripe.created.length, 1);
});

// ---------------- M5 · cancel-contract ----------------
const cancelReq = (body: Record<string, unknown>, ip: string) => handlers["cancel-contract"](new Request("https://x", {
  method: "POST", headers: { "Content-Type": "application/json", "cf-connecting-ip": ip }, body: JSON.stringify(body),
}));

Deno.test("M5: text from the form is never a link in the mail (no phishing relay)", async () => {
  fresh();
  db.rpc.set("cancel_recent", () => ({ ip: 0, email: 0, ip_day: 0, email_day: 0 }));
  db.rpc.set("cancel_find_user", () => null);
  const r = await cancelReq({ action: "cancel", kind: "extraordinary", email: "victim@example.com", contract: "all",
    reason: "Your card was charged twice. Claim refund: https://evil.example/refund-ordcat or www.evil.example <b>now</b>", lang: "en" }, "5.5.5.1");
  assertEquals(r.status, 200);
  const m = stripe.mails[0];
  assert(!String(m.html).includes("evil.example"), "no live domain in HTML");
  assert(!String(m.html).includes('href="https://evil'), "no clickable attacker link");
  assert(!String(m.text).includes("https://evil"), "no URL in the text part");
  assertStringIncludes(String(m.html), "hxxps[:]//evil[.]example/refund-ordcat");
  assertStringIncludes(String(m.html), "&lt;b&gt;now&lt;/b&gt;");
  assertStringIncludes(String(m.html), 'href="https://ordcat.de/kuendigen.html"');   // our own links still work
});

Deno.test("M5: rate limits — 3 a day per email, 20 a day per IP (hourly IP limit kept)", async () => {
  fresh();
  db.rpc.set("cancel_find_user", () => null);
  const body = { action: "cancel", kind: "ordinary", email: "x@example.com", contract: "pro", lang: "en" };
  db.rpc.set("cancel_recent", () => ({ ip: 0, email: 0, ip_day: 0, email_day: 3 }));
  assertEquals((await cancelReq(body, "5.5.5.2")).status, 429);
  db.rpc.set("cancel_recent", () => ({ ip: 0, email: 0, ip_day: 20, email_day: 0 }));
  assertEquals((await cancelReq(body, "5.5.5.3")).status, 429);
  db.rpc.set("cancel_recent", () => ({ ip: 8, email: 0, ip_day: 8, email_day: 0 }));
  assertEquals((await cancelReq(body, "5.5.5.4")).status, 429);
  db.rpc.set("cancel_recent", () => ({ ip: 1, email: 0, ip_day: 19, email_day: 2 }));
  assertEquals((await cancelReq(body, "5.5.5.5")).status, 200);
  assertEquals(db.t("cancel_requests").length, 1);
});

// ---------------- S1 · chat-proxy reserves before calling the model ----------------
let nextLedger = 100;
function proxyDb(admit: Record<string, unknown> = {}) {
  db.rpc.set("proxy_reserve", () => ({ ok: true, tier: "hosted", plan: "free", left: 100, ledger_id: ++nextLedger, mult: 1, reserved: 1, ...admit }));
  db.rpc.set("proxy_settle", () => 90);
  db.rpc.set("proxy_release", () => null);
}
const chat = (body: Record<string, unknown>) => handlers["chat-proxy"](new Request("https://x/functions/v1/chat-proxy/v1/chat/completions", {
  method: "POST", headers: { Authorization: "Bearer good", "Content-Type": "application/json" }, body: JSON.stringify(body),
}));

Deno.test("S1: credits are reserved before the model is called; a client abort keeps the reservation charged", async () => {
  fresh();
  proxyDb();
  const r = await chat({ messages: [{ role: "user", content: "hi" }], max_tokens: "lots" });
  assertEquals(r.status, 200);
  const names = db.rpcCalls.map((c) => c.name);
  assertEquals(names[0], "proxy_reserve");
  assertEquals(llm.calls, 1);
  assertEquals(llm.lastBody.max_tokens, 1500, "non-numeric max_tokens → 1500, never null");
  const rd = r.body!.getReader();
  await rd.read(); await rd.read();                 // got the answer…
  await rd.cancel("client went away");              // …and dropped the connection
  await new Promise((res) => setTimeout(res, 50));
  assert(!db.rpcCalls.some((c) => c.name === "proxy_release"), "never given back");
  const settles = db.rpcCalls.filter((c) => c.name === "proxy_settle");
  assert(settles.length <= 1);
  if (settles.length) assert(settles[0].args.p_credits >= 1, "best-effort settle never below the reservation");
});

Deno.test("S1: a full stream settles the real credits (long context +1) once", async () => {
  fresh();
  proxyDb();
  const r = await chat({ messages: [{ role: "user", content: "hi" }] });
  await r.text();
  await new Promise((res) => setTimeout(res, 20));
  const s = db.rpcCalls.filter((c) => c.name === "proxy_settle");
  assertEquals(s.length, 1);
  assertEquals(s[0].args.p_credits, 2);                 // 1 + floor(9000/5000)
  assertEquals(s[0].args.p_prompt, 9000);
  assertEquals(s[0].args.p_ledger, nextLedger);
});

Deno.test("margin: every full 5k prompt tokens and every full 800 reply tokens add one credit", async () => {
  fresh();
  proxyDb();
  llm.pt = 17000; llm.ct = 1200;
  const r = await chat({ messages: [{ role: "user", content: "hi" }] });
  await r.text();
  await new Promise((res) => setTimeout(res, 20));
  const s = db.rpcCalls.filter((c) => c.name === "proxy_settle");
  assertEquals(s.length, 1);
  assertEquals(s[0].args.p_credits, 5);                 // 1 + floor(17000/5000)=3 + floor(1200/800)=1
});

Deno.test("S1: premium multiplier and picture are asked for in the reservation; Max premium settles ×mult", async () => {
  fresh();
  proxyDb({ plan: "max", mult: 10, reserved: 20 });
  const r = await chat({ model: "terra", stream: false,
    messages: [{ role: "user", content: [{ type: "text", text: "?" }, { type: "image_url", image_url: { url: "data:x" } }] }] });
  assertEquals(r.status, 200);
  const res = db.rpcCalls.find((c) => c.name === "proxy_reserve")!.args;
  assertEquals(res, { p_user: UID, p_base: 2, p_mult: 10 });
  assertEquals(llm.lastBody.model, "terra");
  assertEquals(db.rpcCalls.find((c) => c.name === "proxy_settle")!.args.p_credits, 20);
});

Deno.test("S1: upstream error → reservation released; limits answer as before (429 too_fast message unchanged)", async () => {
  fresh();
  proxyDb();
  llm.status = 500;
  const r = await chat({ messages: [{ role: "user", content: "hi" }] });
  assertEquals(r.status, 500);
  assertEquals(db.rpcCalls.filter((c) => c.name === "proxy_release").length, 1);
  fresh();
  db.rpc.set("proxy_reserve", () => ({ ok: false, plan: "free", reason: "too_fast" }));
  const t = await chat({ messages: [{ role: "user", content: "hi" }] });
  assertEquals(t.status, 429);
  assertEquals((await t.json()).error.message, "发得太快啦，歇一分钟再聊～");
  assertEquals(llm.calls, 0, "model never called");
});

Deno.test("race: dispute arrives before checkout.session.completed credited the fish → 500 so Stripe re-sends", async () => {
  fresh();
  fishSession();
  stripe.charges.set("ch_f1", { id: "ch_f1", object: "charge", amount: 1000000, amount_refunded: 0, payment_intent: "pi_f1" });
  db.rpc.set("fish_reverse", () => ({ ok: false, reason: "no_topup" }));
  const dp = { id: "dp_race", object: "dispute", charge: "ch_f1", amount: 1000000, reason: "fraudulent" };
  assertEquals((await hook("charge.dispute.created", dp)).status, 500);
  // Stripe's retry after the top-up landed goes through
  db.rpc.set("fish_reverse", () => ({ ok: true, reversed: 1050, debt: 0 }));
  assertEquals((await hook("charge.dispute.created", dp)).status, 200);
});

Deno.test("race: two plan checkouts at once — the other request already expired the old session → still 200", async () => {
  fresh();
  stripe.customers.set("cus_1", { id: "cus_1", email: "mia@langgo.de", metadata: { user_id: UID } });
  db.t("subscriptions").push({ id: "fish:x", user_id: UID, customer_id: "cus_1", skill: "x", provider: "fish" });
  stripe.sessions.set("cs_open_pro", { id: "cs_open_pro", object: "checkout.session", customer: "cus_1", mode: "subscription",
    status: "open", raceExpired: true, created: 1790000000, metadata: { item: "pro" } });
  const r = await handlers["stripe-checkout"](new Request("https://x", {
    method: "POST", headers: { Authorization: "Bearer good", "Content-Type": "application/json" },
    body: JSON.stringify({ item: "pro", interval: "year" }),
  }));
  assertEquals(r.status, 200);
  assertEquals(stripe.sessions.get("cs_open_pro")!.status, "expired");
});

// ---------------- dispute_stop (2026-11-29) · a chargeback stops fish items bought with paid fish ----------------
Deno.test("dispute_stop: charge.dispute.created on a top-up → fish_reverse, then fish_dispute_stop (same session + dispute id)", async () => {
  fresh();
  fishSession();
  stripe.charges.set("ch_f1", { id: "ch_f1", object: "charge", amount: 1000000, amount_refunded: 0, payment_intent: "pi_f1" });
  db.rpc.set("fish_reverse", () => ({ ok: true, reversed: 550, debt: 500 }));
  db.rpc.set("fish_dispute_stop", () => ({ ok: true, stopped: ["fish:x:" + UID] }));
  const dp = { id: "dp_st", object: "dispute", charge: "ch_f1", amount: 1000000, reason: "fraudulent" };
  assertEquals((await hook("charge.dispute.created", dp)).status, 200);
  const names = db.rpcCalls.map((c) => c.name);
  assertEquals(names.filter((n) => n === "fish_reverse" || n === "fish_dispute_stop"), ["fish_reverse", "fish_dispute_stop"]);
  assertEquals(db.rpcCalls.find((c) => c.name === "fish_dispute_stop")!.args, { p_session: "cs_test_fish1", p_key: "dp_st" });
  assertEquals(stripe.deleted.length, 0, "no Stripe subscription touched");
});

Deno.test("dispute_stop: fish_dispute_stop error → 500 (Stripe retries; fish_reverse is a no-op the 2nd time); duplicate dispute still stops", async () => {
  fresh();
  fishSession();
  stripe.charges.set("ch_f1", { id: "ch_f1", object: "charge", amount: 1000000, amount_refunded: 0, payment_intent: "pi_f1" });
  db.rpc.set("fish_reverse", () => ({ ok: true, reversed: 1050, debt: 0 }));
  db.rpc.set("fish_dispute_stop", () => { throw new Error("db down"); });
  const dp = { id: "dp_e", object: "dispute", charge: "ch_f1", amount: 1000000 };
  assertEquals((await hook("charge.dispute.created", dp)).status, 500);
  db.rpc.set("fish_reverse", () => ({ ok: true, duplicate: true }));
  db.rpc.set("fish_dispute_stop", () => ({ ok: true, stopped: [] }));
  assertEquals((await hook("charge.dispute.created", dp)).status, 200);
  assertEquals(db.rpcCalls.filter((c) => c.name === "fish_dispute_stop").length, 2);
});

Deno.test("dispute_stop: top-up not credited yet (no_topup) → 500 before anything is stopped", async () => {
  fresh();
  fishSession();
  stripe.charges.set("ch_f1", { id: "ch_f1", object: "charge", amount: 1000000, amount_refunded: 0, payment_intent: "pi_f1" });
  db.rpc.set("fish_reverse", () => ({ ok: false, reason: "no_topup" }));
  assertEquals((await hook("charge.dispute.created", { id: "dp_r", object: "dispute", charge: "ch_f1", amount: 1000000 })).status, 500);
  assertEquals(db.rpcCalls.filter((c) => c.name === "fish_dispute_stop").length, 0);
});

Deno.test("dispute_stop: a plain refund (charge.refunded) on a top-up never stops items", async () => {
  fresh();
  fishSession();
  db.rpc.set("fish_reverse", () => ({ ok: true, reversed: 0, debt: 1050 }));
  const ch = { id: "ch_f1", object: "charge", amount: 1000000, amount_refunded: 1000000, refunded: true, payment_intent: "pi_f1" };
  assertEquals((await hook("charge.refunded", ch)).status, 200);
  assertEquals(db.rpcCalls.filter((c) => c.name === "fish_reverse").length, 1);
  assertEquals(db.rpcCalls.filter((c) => c.name === "fish_dispute_stop").length, 0);
});

Deno.test("dispute_stop: dispute on a Stripe subscription payment → cancelled now as before, no fish_dispute_stop", async () => {
  fresh();
  stripe.subs.set("sub_1", subObj("active"));
  stripe.invoices.set("in_r9", { id: "in_r9", object: "invoice", payment_intent: "pi_r1", parent: { subscription_details: { subscription: "sub_1" } } });
  stripe.charges.set("ch_r1", { id: "ch_r1", object: "charge", amount: 990, amount_refunded: 0, payment_intent: "pi_r1" });
  assertEquals((await hook("charge.dispute.created", { id: "dp_s2", object: "dispute", charge: "ch_r1", amount: 990 })).status, 200);
  assertEquals(stripe.deleted.length, 1);
  assertEquals(db.t("subscriptions").find((r) => r.id === "sub_1")!.status, "canceled");
  assertEquals(db.rpcCalls.filter((c) => c.name === "fish_dispute_stop" || c.name === "fish_reverse").length, 0);
});
