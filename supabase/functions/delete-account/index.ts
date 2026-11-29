// 注销账号：先立即取消这个账号在 Stripe 的有效订阅（billing audit S2），再删除头像、订阅绑定、资料和登录账号。
// Stripe 取消失败 → 不删号，返回 409 + 说明（App 显示「注销失败：…」），用户稍后再试或联系 support@ordcat.de。
// 立即取消、不按比例退款（terms.html §7.3：可以随时取消，没有按比例退款，法律要求的除外）。
// Secrets：STRIPE_SECRET_KEY（和 stripe-checkout 共用）。
import { createClient } from "npm:@supabase/supabase-js@2";

// Subscription states that can still charge the customer.
const CHARGEABLE = ["active", "trialing", "past_due", "unpaid", "incomplete", "paused"];

const json = (o: unknown, status = 200) =>
  new Response(JSON.stringify(o), { status, headers: { "Content-Type": "application/json" } });

async function stripe(method: "GET" | "POST" | "DELETE", path: string, params?: Record<string, string>) {
  const qs = method === "DELETE" && params ? (path.includes("?") ? "&" : "?") + new URLSearchParams(params) : "";
  const r = await fetch("https://api.stripe.com/v1/" + path + qs, {
    method,
    headers: { Authorization: `Bearer ${Deno.env.get("STRIPE_SECRET_KEY")}`, "Content-Type": "application/x-www-form-urlencoded" },
    body: method === "POST" ? new URLSearchParams(params ?? {}) : undefined,
  });
  const j = await r.json().catch(() => ({}));
  if (!r.ok) {
    const e = new Error(j?.error?.message ?? `Stripe ${r.status}`) as Error & { status?: number };
    e.status = r.status;
    throw e;
  }
  return j;
}

/** Cancels every chargeable Stripe subscription of this account right away (no proration refund). Throws on any failure. */
async function cancelStripeSubs(admin: any, uid: string): Promise<string[]> {
  const { data: rows, error } = await admin.from("subscriptions").select("id, customer_id, status, provider").eq("user_id", uid);
  if (error) throw new Error(error.message);
  const stripeRows = (rows ?? []).filter((r: any) => r.provider === "stripe");
  if (!Deno.env.get("STRIPE_SECRET_KEY")) {
    if (stripeRows.some((r: any) => CHARGEABLE.includes(String(r.status)))) throw new Error("STRIPE_SECRET_KEY missing");
    return [];
  }
  const customers = new Set<string>(stripeRows.map((r: any) => r.customer_id).filter(Boolean));
  // Stripe customers made for this account (also Dried-Fish-only buyers, whose subscription may not be saved yet).
  const q = encodeURIComponent(`metadata['user_id']:'${uid}'`);
  const found = await stripe("GET", `customers/search?query=${q}&limit=10`);
  for (const c of found.data ?? []) customers.add(c.id);

  const subIds = new Set<string>(stripeRows.filter((r: any) => CHARGEABLE.includes(String(r.status))).map((r: any) => String(r.id)));
  for (const c of customers) {
    const l = await stripe("GET", `subscriptions?customer=${encodeURIComponent(c)}&status=all&limit=100`);
    for (const s of l.data ?? []) if (CHARGEABLE.includes(s.status)) subIds.add(s.id);
  }
  const done: string[] = [];
  for (const id of subIds) {
    const sub = await stripe("GET", `subscriptions/${encodeURIComponent(id)}`);
    if (!CHARGEABLE.includes(sub.status)) continue;
    // A booked plan change (Subscription Schedule) is released first, then the subscription is cancelled now.
    const sched = typeof sub.schedule === "string" ? sub.schedule : sub.schedule?.id;
    if (sched) await stripe("POST", `subscription_schedules/${encodeURIComponent(sched)}/release`, {});
    await stripe("DELETE", `subscriptions/${encodeURIComponent(id)}`, { prorate: "false", invoice_now: "false" });
    done.push(id);
  }
  return done;
}

Deno.serve(async (req) => {
  const auth = req.headers.get("Authorization") ?? "";
  const url = Deno.env.get("SUPABASE_URL")!;
  const userClient = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, { global: { headers: { Authorization: auth } } });
  const { data: { user }, error } = await userClient.auth.getUser();
  if (error || !user) return new Response(JSON.stringify({ error: "not signed in" }), { status: 401 });

  const admin = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  try {
    const cancelled = await cancelStripeSubs(admin, user.id);
    if (cancelled.length) console.log("delete-account: cancelled", user.id, cancelled.join(","));
  } catch (e) {
    console.error("delete-account: Stripe cancel failed", user.id, (e as Error).message);
    return json({
      error: "没能取消你在 Stripe 的订阅，账号没有注销。请稍后再试，或写信到 support@ordcat.de。" +
        " / Your subscription could not be cancelled, so your account was not deleted. Please try again later or email support@ordcat.de.",
      reason: "stripe_cancel_failed",
    }, 409);
  }
  await admin.storage.from("avatars").remove([`${user.id}.png`]);
  await admin.from("subscriptions").delete().eq("user_id", user.id);
  await admin.from("profiles").delete().eq("id", user.id);
  const { error: delErr } = await admin.auth.admin.deleteUser(user.id);
  if (delErr) return new Response(JSON.stringify({ error: delErr.message }), { status: 500 });
  return new Response(JSON.stringify({ ok: true }), { headers: { "Content-Type": "application/json" } });
});
