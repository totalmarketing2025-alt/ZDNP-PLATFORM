const encoder = new TextEncoder();
const SESSION_SECONDS = 8 * 60 * 60;
const DEMO_CASES = [
  { id: "demo-0048", case_number: "ДЕМО-2026-0048", institution_id: "IDR", category: "Барање за информација", status: "Во постапка", created_at: "2026-11-28T10:30:00Z", confidential: 0 },
  { id: "demo-0047", case_number: "ДЕМО-2026-0047", institution_id: "PRI", category: "Административно барање", status: "На разгледување", created_at: "2026-11-27T14:05:00Z", confidential: 0 },
  { id: "demo-0046", case_number: "ДЕМО-2026-0046", institution_id: "STI", category: "Барање за уверение", status: "Одговорено", created_at: "2026-11-26T09:15:00Z", confidential: 0 },
];

const DEMO_USERS = [
  { id: "demo-ngad", username: "NGAD", display_name: "NGAD", role: "institution_admin", enabled: 1, must_change_password: 0, institutionId: "IDR" },
  { id: "demo-educator", username: "DEMO.EDUCATOR", display_name: "Демо воспитувач", role: "educator", enabled: 1, must_change_password: 0, institutionId: "IDR" },
  { id: "demo-director", username: "DEMO.DIRECTOR", display_name: "Демо директор", role: "director", enabled: 1, must_change_password: 0, institutionId: "PRI" },
];

const DEMO_EVENTS = [
  { institutionId: "IDR", actorId: "demo-ngad", action: "demo-login", at: "2026-11-29T00:00:00Z" },
  { institutionId: "PRI", actorId: "demo-director", action: "demo-case-review", at: "2026-11-28T14:20:00Z" },
  { institutionId: "STI", actorId: "demo-educator", action: "demo-case-update", at: "2026-11-28T11:45:00Z" },
];

function json(data, status = 200, headers = {}) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store", ...headers },
  });
}

function hex(bytes) {
  return Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join("");
}

function fromHex(value) {
  const bytes = new Uint8Array(value.length / 2);
  for (let i = 0; i < bytes.length; i += 1) bytes[i] = Number.parseInt(value.slice(i * 2, i * 2 + 2), 16);
  return bytes;
}

function constantTimeEqual(left, right) {
  if (typeof left !== "string" || typeof right !== "string" || left.length === 0 || right.length === 0) return false;
  const a = encoder.encode(left);
  const b = encoder.encode(right);
  let difference = a.length ^ b.length;
  const count = Math.max(a.length, b.length);
  for (let i = 0; i < count; i += 1) difference |= (a[i] || 0) ^ (b[i] || 0);
  return difference === 0;
}

async function signature(secret, message) {
  const key = await crypto.subtle.importKey("raw", encoder.encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  return new Uint8Array(await crypto.subtle.sign("HMAC", key, encoder.encode(message)));
}

async function createSessionId(env) {
  const expires = Math.floor(Date.now() / 1000) + SESSION_SECONDS;
  const expiresHex = expires.toString(16).padStart(8, "0");
  const mac = await signature(env.NGAD_RECOVERY_TOKEN, "zdnp-e-podnesoci-app|NGAD|" + expiresHex);
  return expiresHex + hex(mac.slice(0, 28));
}

async function authenticated(request, env) {
  if (!env.NGAD_RECOVERY_TOKEN) return false;
  const cookie = request.headers.get("cookie") || "";
  const match = /(?:^|;\s*)sid=([a-f0-9]{64})(?:;|$)/i.exec(cookie);
  if (!match) return false;
  const token = match[1].toLowerCase();
  const expiresHex = token.slice(0, 8);
  const expires = Number.parseInt(expiresHex, 16);
  const now = Math.floor(Date.now() / 1000);
  if (!Number.isFinite(expires) || expires <= now || expires > now + SESSION_SECONDS + 60) return false;
  const expected = await signature(env.NGAD_RECOVERY_TOKEN, "zdnp-e-podnesoci-app|NGAD|" + expiresHex);
  return constantTimeEqual(token.slice(8), hex(expected.slice(0, 28)));
}

function sessionCookie(value, maxAge) {
  return "sid=" + value + "; HttpOnly; Secure; SameSite=Strict; Path=/; Max-Age=" + maxAge;
}

async function readJson(request) {
  if (!(request.headers.get("content-type") || "").toLowerCase().includes("application/json")) return null;
  const text = await request.text();
  if (text.length > 8192) return null;
  try { return JSON.parse(text); } catch { return null; }
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const method = request.method.toUpperCase();
    const path = url.pathname;

    if (path === "/api/health" && method === "GET") {
      return json({ ok: true, service: "zdnp-e-podnesoci-app-api", mode: "presentation-no-database" });
    }

    if (path === "/api/login" && method === "POST") {
      const body = await readJson(request);
      if (!body || typeof body.username !== "string" || typeof body.password !== "string") {
        return json({ error: "invalid credentials" }, 401);
      }
      if (!env.NGAD_LOGIN_PASSWORD || !env.NGAD_RECOVERY_TOKEN) {
        return json({ error: "NGAD sign-in is not configured on the isolated app service" }, 503);
      }
      const validUser = body.username.trim().toUpperCase() === "NGAD";
      if (!validUser || !constantTimeEqual(body.password, env.NGAD_LOGIN_PASSWORD)) {
        return json({ error: "invalid credentials" }, 401);
      }
      const sid = await createSessionId(env);
      return json(
        { ok: true, mustChangePassword: false },
        200,
        { "set-cookie": sessionCookie(sid, SESSION_SECONDS) },
      );
    }

    if (path === "/api/logout" && method === "POST") {
      return json({ ok: true }, 200, { "set-cookie": sessionCookie("", 0) });
    }

    if (!(await authenticated(request, env))) return json({ error: "unauthorized" }, 401);

    if (path === "/api/me" && method === "GET") {
      return json({
        id: "demo-ngad",
        username: "NGAD",
        role: "institution_admin",
        institutionId: "IDR",
        mustChangePassword: false,
        centralAdmin: true,
        temporaryTestAccess: false,
        presentationMode: true,
      });
    }

    if (path === "/api/users" && method === "GET") return json({ users: DEMO_USERS });
    if (path === "/api/cases" && method === "GET") return json({ cases: DEMO_CASES });
    if (path === "/api/analytics" && method === "GET") {
      return json({ total: DEMO_EVENTS.length, byAction: [], recent: DEMO_EVENTS });
    }

    if (path === "/api/change-password" && method === "POST") {
      return json({ error: "Во презентацискиот режим лозинката се менува преку GitHub Secret NGAD_LOGIN_PASSWORD." }, 409);
    }

    if (path === "/api/admin/recover-ngad" && method === "POST") {
      if (!env.NGAD_RECOVERY_TOKEN || !constantTimeEqual(request.headers.get("x-recovery-token") || "", env.NGAD_RECOVERY_TOKEN)) {
        return json({ error: "recovery unavailable" }, 404);
      }
      return json({ error: "Постави нова вредност во GitHub Secret NGAD_LOGIN_PASSWORD и повторно пушти го одвоениот API." }, 409);
    }

    return json({ error: "not found" }, 404);
  },
};
