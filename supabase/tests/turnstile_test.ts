// Cloudflare Turnstile in front of cancel-contract (kuendigen.html / widerruf.html, 2026-11-27).
//   cd app/OrdCat/supabase && deno test --import-map tests/import_map.json --allow-env --allow-read tests/
// siteverify is mocked; no network. TURNSTILE_SECRET is set per test and removed afterwards.
import { assert, assertEquals, assertStringIncludes } from "jsr:@std/assert@1";
import { db } from "./fake_supabase.ts";
import { installFetch, stripe } from "./fake_stripe.ts";

const env: Record<string, string> = {
  SUPABASE_URL: "https://x.supabase.co", SUPABASE_SERVICE_ROLE_KEY: "service", STRIPE_SECRET_KEY: "sk_test_fake",
  STRIPE_PRICES: JSON.stringify({ "pro.month": "price_pro_m" }), SITE_URL: "https://ordcat.de", RESEND_API_KEY: "re_test",
};
for (const [k, v] of Object.entries(env)) Deno.env.set(k, v);
installFetch();

// Fake siteverify: token "good" passes, anything else fails; mode "down" throws, "500" answers 500.
const cf = { calls: [] as Record<string, string>[], mode: "ok" as "ok" | "down" | "500", hostname: "ordcat.de" as string | null };
const inner = globalThis.fetch;
globalThis.fetch = (async (input: string | URL | Request, init?: RequestInit) => {
  const url = new URL(typeof input === "string" ? input : input instanceof URL ? input.href : input.url);
  if (url.host !== "challenges.cloudflare.com") return inner(input, init);
  const p = Object.fromEntries(new URLSearchParams(String(init?.body ?? "")));
  cf.calls.push(p);
  if (cf.mode === "down") throw new TypeError("network down");
  if (cf.mode === "500") return new Response("oops", { status: 500 });
  const ok = p.secret === "ts_secret" && p.response === "good";
  return new Response(JSON.stringify(ok
    ? { success: true, hostname: cf.hostname ?? undefined, "error-codes": [] }
    : { success: false, "error-codes": ["invalid-input-response"] }), { headers: { "Content-Type": "application/json" } });
}) as typeof fetch;

let handler: (r: Request) => Promise<Response> = null as any;
// @ts-ignore test stub
Deno.serve = (fn: any) => { handler = fn; return {} as any; };
await import("../functions/cancel-contract/index.ts?turnstile");

let ipN = 0;
function fresh(secret: string | null) {
  db.reset(); stripe.reset();
  cf.calls = []; cf.mode = "ok"; cf.hostname = "ordcat.de";
  db.rpc.set("cancel_recent", () => ({ ip: 0, email: 0, ip_day: 0, email_day: 0 }));
  db.rpc.set("cancel_find_user", () => null);
  if (secret) Deno.env.set("TURNSTILE_SECRET", secret); else Deno.env.delete("TURNSTILE_SECRET");
}
const send = (extra: Record<string, unknown> = {}, lang = "en") => handler(new Request("https://x", {
  method: "POST",
  headers: { "Content-Type": "application/json", "x-forwarded-for": `6.6.${++ipN}.1, 10.0.0.1` },
  body: JSON.stringify({ action: "withdraw", name: "Mia", email: "mia@example.com", contract: "pro", lang, ...extra }),
}));
const nothingWritten = () => {
  assertEquals(db.t("cancel_requests").length, 0, "no DB write");
  assertEquals(stripe.mails.length, 0, "no mail");
};

Deno.test("turnstile: no TURNSTILE_SECRET → no check, request goes through", async () => {
  fresh(null);
  const r = await send();
  assertEquals(r.status, 200);
  assertEquals((await r.json()).ok, true);
  assertEquals(cf.calls.length, 0);
  assertEquals(db.t("cancel_requests").length, 1);
});

Deno.test("turnstile: secret set + token missing → 400 before any write or mail (localized)", async () => {
  fresh("ts_secret");
  for (const [lang, txt] of [["zh", "请先完成人机验证"], ["en", "Please complete the verification"], ["de", "Bitte zuerst die Verifizierung abschließen"]]) {
    const r = await send({}, lang);
    assertEquals(r.status, 400);
    const j = await r.json();
    assertEquals(j.error, "turnstile");
    assertEquals(j.reason, "missing");
    assertStringIncludes(j.message, txt);
  }
  assertEquals(cf.calls.length, 0);
  nothingWritten();
  Deno.env.delete("TURNSTILE_SECRET");
});

Deno.test("turnstile: secret set + invalid token → 400, nothing stored", async () => {
  fresh("ts_secret");
  const r = await send({ turnstile_token: "forged" });
  assertEquals(r.status, 400);
  const j = await r.json();
  assertEquals([j.error, j.reason], ["turnstile", "invalid"]);
  assertEquals(cf.calls.length, 1);
  nothingWritten();
  Deno.env.delete("TURNSTILE_SECRET");
});

Deno.test("turnstile: secret set + valid token → proceeds; siteverify gets secret, token and first client IP", async () => {
  fresh("ts_secret");
  const r = await send({ turnstile_token: "good" });
  assertEquals(r.status, 200);
  assertEquals((await r.json()).ok, true);
  assertEquals(cf.calls.length, 1);
  assertEquals(cf.calls[0].secret, "ts_secret");
  assertEquals(cf.calls[0].response, "good");
  assertEquals(cf.calls[0].remoteip, `6.6.${ipN}.1`);
  assertEquals(db.t("cancel_requests").length, 1);
  assertEquals(stripe.mails.length, 1);
  Deno.env.delete("TURNSTILE_SECRET");
});

Deno.test("turnstile: valid token from a foreign hostname → 400; no hostname in answer → ok", async () => {
  fresh("ts_secret");
  cf.hostname = "evil.example";
  const r = await send({ turnstile_token: "good" });
  assertEquals(r.status, 400);
  assertEquals((await r.json()).reason, "invalid");
  nothingWritten();
  cf.hostname = null;
  assertEquals((await send({ turnstile_token: "good" })).status, 200);
  Deno.env.delete("TURNSTILE_SECRET");
});

Deno.test("turnstile: Cloudflare unreachable / 5xx → fail closed with 400 'unavailable'", async () => {
  fresh("ts_secret");
  for (const mode of ["down", "500"] as const) {
    cf.mode = mode;
    const r = await send({ turnstile_token: "good" }, "de");
    assertEquals(r.status, 400, mode);
    const j = await r.json();
    assertEquals([j.error, j.reason], ["turnstile", "unavailable"]);
    assert(String(j.message).includes("erneut"));
  }
  nothingWritten();
  Deno.env.delete("TURNSTILE_SECRET");
});
