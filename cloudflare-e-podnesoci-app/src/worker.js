const encoder = new TextEncoder();
const SESSION_MS = 8 * 60 * 60 * 1000;
const SESSION_COOKIE = "sid";
export const PBKDF2_ITERATIONS = 100_000;
const DAY_MS = 86400000;
const RETENTION_DAYS = 30;
const VISIT_CAPACITY = 16;
const CHAT_ATTACHMENT_MAX_BYTES = 10 * 1024 * 1024;
const ROLES = new Set(["admin", "director", "closed_unit", "open_unit", "semi_open_unit", "female_unit", "internal_clinic", "social_service", "admission_unit", "main_gate", "visitation", "prison_police", "resocialization"]);
const READ_ONLY_ROLES = new Set(["prison_police", "resocialization"]);
const SOURCE_ROLES = new Set(["closed_unit", "open_unit", "semi_open_unit", "female_unit", "internal_clinic", "social_service", "admission_unit"]);
const TARGET_ROLES = new Set(["main_gate", "visitation"]);
const PURPOSE_LABELS = { one_time_visit: "Еднократна посета", item_entry: "Влез на предмет", other: "Друга намена", legacy: "Некласифициран стар поднесок" };
const executionRole = purpose => purpose === "one_time_visit" ? "main_gate" : purpose === "item_entry" ? "visitation" : null;
function allowedRecipients(purpose) {
  const target = executionRole(purpose);
  return target ? [target] : purpose === "other" ? [...TARGET_ROLES] : [];
}
function requestPurpose(body) {
  const purpose = body?.purpose;
  if (!["one_time_visit", "item_entry", "other"].includes(purpose)) return null;
  const rawItem = body?.itemName;
  const itemName = typeof rawItem === "string" ? rawItem.trim() : "";
  const itemQuantity = body?.itemQuantity;
  if (purpose === "item_entry") {
    if (!itemName || itemName.length > 200 || !Number.isSafeInteger(itemQuantity) || itemQuantity < 1 || itemQuantity > 1000000) return null;
    return { purpose, itemName, itemQuantity };
  }
  if ((rawItem !== undefined && rawItem !== null && typeof rawItem !== "string") || itemName || (itemQuantity !== null && itemQuantity !== undefined)) return null;
  return { purpose, itemName: "", itemQuantity: null };
}
function requestRecipients(row) { return JSON.parse(row.recipient_roles || "[]"); }
function canRoute(row) {
  if (row.realized_at || !allowedRecipients(row.purpose).length) return false;
  if (row.status === "approved") return true;
  // Repair only historical misrouting without re-opening realized requests.
  const target = executionRole(row.purpose);
  return row.status === "forwarded" && target && !requestRecipients(row).includes(target);
}
const ROLE_LABELS = {
  admin: "Централен администратор",
  director: "Директор",
  closed_unit: "Зграда (затворено)",
  open_unit: "Отворено одделение",
  semi_open_unit: "Полуотворено одделение",
  female_unit: "Женско одделение",
  internal_clinic: "Интерна амбуланта",
  social_service: "Социјална служба",
  admission_unit: "Приемно одделение",
  main_gate: "Главна капија",
  visitation: "Посетувална",
  prison_police: "Затворска полиција",
  resocialization: "Ресоцијализација",
};

function json(data, status = 200, headers = {}) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store", "x-content-type-options": "nosniff", "referrer-policy": "no-referrer", ...headers },
  });
}
function hex(value) { return Array.from(new Uint8Array(value), (byte) => byte.toString(16).padStart(2, "0")).join(""); }
function randomHex(size = 32) { return hex(crypto.getRandomValues(new Uint8Array(size))); }
async function sha256(value) { return hex(await crypto.subtle.digest("SHA-256", encoder.encode(value))); }
async function passwordHash(password, salt = randomHex()) {
  const key = await crypto.subtle.importKey("raw", encoder.encode(password), "PBKDF2", false, ["deriveBits"]);
  const bits = await crypto.subtle.deriveBits({ name: "PBKDF2", salt: encoder.encode(salt), iterations: PBKDF2_ITERATIONS, hash: "SHA-256" }, key, 256);
  return { salt, hash: hex(bits) };
}
function safeEqual(a, b) {
  if (typeof a !== "string" || typeof b !== "string" || a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i += 1) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}
async function verifyPassword(password, user) {
  if (!user || typeof password !== "string" || password.length > 256) return false;
  const derived = await passwordHash(password, user.password_salt);
  return safeEqual(derived.hash, user.password_hash);
}
function sessionCookie(value, maxAge) {
  return SESSION_COOKIE + "=" + value + "; HttpOnly; Secure; SameSite=Strict; Path=/; Max-Age=" + maxAge;
}
async function readJson(request) {
  const type = request.headers.get("content-type") || "";
  if (!type.toLowerCase().includes("application/json")) return null;
  const text = await request.text();
  if (text.length > 16000) return null;
  try { return JSON.parse(text); } catch { return null; }
}
function validUsername(value) { return typeof value === "string" && /^[a-zA-Z0-9_.-]{3,32}$/.test(value); }
function cleanText(value, max) { return typeof value === "string" ? value.trim().slice(0, max) : ""; }
function currentSkopjeDate(now = new Date()) {
  const parts = Object.fromEntries(new Intl.DateTimeFormat("en-US", {
    timeZone: "Europe/Skopje", year: "numeric", month: "2-digit", day: "2-digit",
  }).formatToParts(now).filter((part) => part.type !== "literal").map((part) => [part.type, part.value]));
  return parts.year + "-" + parts.month + "-" + parts.day;
}

// Europe/Skopje changes offset seasonally. Compute the UTC timestamp for the
// local civil day, rather than using a fixed UTC cron hour.
export function backupTimeForDay(day) {
  const target = Date.parse(day + "T17:30:00Z");
  const parts = Object.fromEntries(new Intl.DateTimeFormat("en-GB", {
    timeZone: "Europe/Skopje", year: "numeric", month: "2-digit", day: "2-digit",
    hour: "2-digit", minute: "2-digit", hourCycle: "h23",
  }).formatToParts(new Date(target)).map(p => [p.type, p.value]));
  const local = Date.parse(parts.year + "-" + parts.month + "-" + parts.day +
    "T" + parts.hour + ":" + parts.minute + ":00Z");
  return target - (local - target);
}
function offsetDay(day, days) {
  return new Date(Date.parse(day + "T00:00:00Z") + days * DAY_MS).toISOString().slice(0, 10);
}
function retentionCutoff(now = Date.now()) {
  return new Date(now - RETENTION_DAYS * DAY_MS).toISOString();
}

export class EPodnesociStore {
  constructor(ctx, env) {
    this.ctx = ctx;
    this.env = env;
    this.sql = ctx.storage.sql;
    this.sql.exec(`
      CREATE TABLE IF NOT EXISTS users (
        id TEXT PRIMARY KEY, username TEXT NOT NULL COLLATE NOCASE UNIQUE,
        display_name TEXT NOT NULL, role TEXT NOT NULL, password_salt TEXT NOT NULL,
        password_hash TEXT NOT NULL, enabled INTEGER NOT NULL DEFAULT 1,
        must_change_password INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
      );
      CREATE UNIQUE INDEX IF NOT EXISTS one_active_director ON users(role) WHERE role='director' AND enabled=1;
      CREATE TABLE IF NOT EXISTS sessions (
        token_hash TEXT PRIMARY KEY, user_id TEXT NOT NULL,
        expires_at INTEGER NOT NULL, created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
      );
      CREATE TABLE IF NOT EXISTS requests (
        id TEXT PRIMARY KEY, request_number TEXT NOT NULL UNIQUE, created_by TEXT NOT NULL,
        title TEXT NOT NULL, body TEXT NOT NULL, status TEXT NOT NULL,
        director_note TEXT NOT NULL DEFAULT '', recipient_roles TEXT NOT NULL DEFAULT '[]',
        created_at TEXT NOT NULL, updated_at TEXT NOT NULL, decided_at TEXT, forwarded_at TEXT
      );
      CREATE TABLE IF NOT EXISTS request_realizations (
        request_id TEXT NOT NULL, role TEXT NOT NULL, actor_id TEXT NOT NULL,
        actor_name TEXT NOT NULL, realized_at TEXT NOT NULL,
        PRIMARY KEY(request_id,role)
      );
      CREATE INDEX IF NOT EXISTS requests_created_by ON requests(created_by, created_at);
      CREATE INDEX IF NOT EXISTS users_by_role ON users(role, id);
      CREATE INDEX IF NOT EXISTS requests_status ON requests(status, created_at);
      CREATE INDEX IF NOT EXISTS requests_by_created_at ON requests(created_at);
      CREATE TABLE IF NOT EXISTS visits (
        id TEXT PRIMARY KEY, visit_date TEXT NOT NULL,
        group_number INTEGER, visit_type TEXT NOT NULL,
        time_text TEXT NOT NULL DEFAULT '', details TEXT NOT NULL DEFAULT '',
        updated_by TEXT NOT NULL, updated_by_name TEXT NOT NULL,
        updated_at TEXT NOT NULL
      );
      CREATE UNIQUE INDEX IF NOT EXISTS one_visit_group_slot
        ON visits(visit_date, group_number) WHERE visit_type='group';
      CREATE INDEX IF NOT EXISTS visits_by_date ON visits(visit_date, visit_type, group_number);
      CREATE TABLE IF NOT EXISTS visit_bookings (
        id TEXT PRIMARY KEY, visit_date TEXT NOT NULL, group_number INTEGER NOT NULL,
        table_number INTEGER NOT NULL, booking_name TEXT NOT NULL, booking_id_number TEXT NOT NULL,
        visited_person_name TEXT NOT NULL, sector TEXT NOT NULL DEFAULT '', wing TEXT NOT NULL DEFAULT '', one_time_visit INTEGER NOT NULL DEFAULT 0,
        created_by TEXT NOT NULL, created_by_name TEXT NOT NULL, created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
        UNIQUE(visit_date, group_number, table_number)
      );
      CREATE INDEX IF NOT EXISTS visit_bookings_by_date ON visit_bookings(visit_date, group_number, table_number);
      CREATE TABLE IF NOT EXISTS chat_conversations (
        id TEXT PRIMARY KEY, type TEXT NOT NULL CHECK(type IN ('direct','group')),
        title TEXT NOT NULL DEFAULT '', direct_key TEXT UNIQUE,
        created_by TEXT NOT NULL, created_at TEXT NOT NULL, updated_at TEXT NOT NULL
      );
      CREATE INDEX IF NOT EXISTS chat_conversations_updated ON chat_conversations(updated_at DESC);
      CREATE TABLE IF NOT EXISTS chat_members (
        conversation_id TEXT NOT NULL, user_id TEXT NOT NULL,
        joined_at TEXT NOT NULL, PRIMARY KEY(conversation_id,user_id)
      );
      CREATE INDEX IF NOT EXISTS chat_members_user ON chat_members(user_id,conversation_id);
      CREATE TABLE IF NOT EXISTS chat_read_state (
        conversation_id TEXT NOT NULL, user_id TEXT NOT NULL,
        last_read_at TEXT NOT NULL, PRIMARY KEY(conversation_id,user_id)
      );
      CREATE TABLE IF NOT EXISTS chat_messages (
        id TEXT PRIMARY KEY, conversation_id TEXT NOT NULL, sender_id TEXT NOT NULL,
        body TEXT NOT NULL, created_at TEXT NOT NULL,
        attachment_id TEXT, attachment_name TEXT, attachment_type TEXT, attachment_size INTEGER
      );
      CREATE INDEX IF NOT EXISTS chat_messages_recent ON chat_messages(conversation_id,created_at DESC);
      CREATE INDEX IF NOT EXISTS chat_messages_by_created_at ON chat_messages(created_at);
      CREATE TABLE IF NOT EXISTS audit_events (
        id INTEGER PRIMARY KEY AUTOINCREMENT, actor_id TEXT NOT NULL,
        action TEXT NOT NULL, target_id TEXT, created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
      );
      CREATE TABLE IF NOT EXISTS notification_events (
        id INTEGER PRIMARY KEY AUTOINCREMENT, actor_id TEXT NOT NULL,
        audience_type TEXT NOT NULL, audience_id TEXT NOT NULL,
        kind TEXT NOT NULL, created_at TEXT NOT NULL
      );
      CREATE INDEX IF NOT EXISTS notification_audience ON notification_events(audience_type,audience_id,id);
      CREATE INDEX IF NOT EXISTS notification_age ON notification_events(created_at);
      CREATE TABLE IF NOT EXISTS system_settings (
        setting_key TEXT PRIMARY KEY, setting_value TEXT NOT NULL,
        updated_by TEXT NOT NULL, updated_at TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS backup_checkpoints (
        day TEXT PRIMARY KEY, scheduled_at TEXT NOT NULL, recorded_at TEXT NOT NULL,
        bookmark TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS offline_import_receipts (
        offline_id TEXT PRIMARY KEY
      );
      CREATE TABLE IF NOT EXISTS login_attempts (
        fingerprint TEXT PRIMARY KEY, attempts INTEGER NOT NULL,
        window_started INTEGER NOT NULL, locked_until INTEGER NOT NULL DEFAULT 0
      );
    `);

    const bookingColumns = new Set(this.sql.exec("PRAGMA table_info(visit_bookings)").toArray().map((column) => column.name));
    if (!bookingColumns.has("sector")) this.sql.exec("ALTER TABLE visit_bookings ADD COLUMN sector TEXT NOT NULL DEFAULT ''");
    if (!bookingColumns.has("wing")) this.sql.exec("ALTER TABLE visit_bookings ADD COLUMN wing TEXT NOT NULL DEFAULT ''");
    this.sql.exec("UPDATE visit_bookings SET wing='Самица' WHERE wing='Самичка'");
    // Preserve the original scheduling account; older rows reflect the last
    // recorded creator (the previous implementation overwrote it on edit).
    if (!bookingColumns.has("updated_by")) this.sql.exec("ALTER TABLE visit_bookings ADD COLUMN updated_by TEXT");
    if (!bookingColumns.has("updated_by_name")) this.sql.exec("ALTER TABLE visit_bookings ADD COLUMN updated_by_name TEXT");


    const visitColumns = new Set(this.sql.exec("PRAGMA table_info(visits)").toArray().map(column => column.name));
    if (!visitColumns.has("created_by")) this.sql.exec("ALTER TABLE visits ADD COLUMN created_by TEXT");
    if (!visitColumns.has("created_by_name")) this.sql.exec("ALTER TABLE visits ADD COLUMN created_by_name TEXT");
    this.sql.exec("UPDATE visits SET created_by=updated_by, created_by_name=updated_by_name WHERE created_by IS NULL");

    const requestColumns = new Set(this.sql.exec("PRAGMA table_info(requests)").toArray().map((column) => column.name));
    const requestColumnMigrations = [
      ["request_type", "TEXT NOT NULL DEFAULT 'baranje'"],
      ["other_request_type", "TEXT NOT NULL DEFAULT ''"],
      ["applicant_name", "TEXT NOT NULL DEFAULT ''"],
      ["applicant_id", "TEXT NOT NULL DEFAULT ''"],
      ["applicant_sector", "TEXT NOT NULL DEFAULT ''"],
      ["applicant_wing", "TEXT NOT NULL DEFAULT ''"],
      ["right_to_request", "TEXT NOT NULL DEFAULT 'unknown'"],
      ["report_or_sanction", "TEXT NOT NULL DEFAULT 'unknown'"],
      ["active_ban", "TEXT NOT NULL DEFAULT 'unknown'"],
      ["one_time_visit", "INTEGER NOT NULL DEFAULT 0"],
      ["no_previous_one_time_visit", "INTEGER NOT NULL DEFAULT 0"],
      ["last_one_time_visit", "TEXT"],
      ["offline_id", "TEXT"],
      ["offline_created_at", "TEXT"],
      ["realized_at", "TEXT"],
      ["purpose", "TEXT NOT NULL DEFAULT 'legacy'"],
      ["item_name", "TEXT NOT NULL DEFAULT ''"],
      ["item_quantity", "INTEGER"],
    ];
    for (const [column, definition] of requestColumnMigrations) {
      if (!requestColumns.has(column)) this.sql.exec(`ALTER TABLE requests ADD COLUMN ${column} ${definition}`);
    }
    if (!requestColumns.has("purpose")) {
      // The old checkbox explicitly recorded one-time visits; never infer
      // physical-item entry from free-form text or old recipients.
      this.sql.exec("UPDATE requests SET purpose='one_time_visit' WHERE one_time_visit=1 AND purpose='legacy'");
      // Previously a request sent to both services could have a valid gate
      // confirmation but still wait for the other service. Retain that
      // recorded time and close only a matching, forwarded visit.
      this.sql.exec(`UPDATE requests SET realized_at=(SELECT realized_at FROM request_realizations c WHERE c.request_id=requests.id AND c.role='main_gate')
        WHERE purpose='one_time_visit' AND status='forwarded' AND realized_at IS NULL
          AND EXISTS(SELECT 1 FROM json_each(recipient_roles) WHERE value='main_gate')
          AND EXISTS(SELECT 1 FROM request_realizations c WHERE c.request_id=requests.id AND c.role='main_gate')`);
    }
    const auditCols = new Set(this.sql.exec("PRAGMA table_info(audit_events)").toArray().map(column => column.name));
    for (const [column, definition] of [["actor_name", "TEXT"], ["actor_role", "TEXT"], ["details", "TEXT"]]) {
      if (!auditCols.has(column)) this.sql.exec(`ALTER TABLE audit_events ADD COLUMN ${column} ${definition}`);
    }
    this.sql.exec("CREATE INDEX IF NOT EXISTS audit_target ON audit_events(target_id,id)");
    this.sql.exec("CREATE UNIQUE INDEX IF NOT EXISTS requests_offline_id_unique ON requests(offline_id) WHERE offline_id IS NOT NULL");
    this.sql.exec("INSERT OR IGNORE INTO offline_import_receipts(offline_id) SELECT offline_id FROM requests WHERE offline_id IS NOT NULL");
    const chatColumns = new Set(this.sql.exec("PRAGMA table_info(chat_messages)").toArray().map((column) => column.name));
    for (const [column, definition] of [
      ["attachment_id", "TEXT"], ["attachment_name", "TEXT"], ["attachment_type", "TEXT"], ["attachment_size", "INTEGER"],
    ]) {
      if (!chatColumns.has(column)) this.sql.exec("ALTER TABLE chat_messages ADD COLUMN " + column + " " + definition);
    }
  }

  async fetch(request) {
    const url = new URL(request.url);
    const path = url.pathname;
    const method = request.method.toUpperCase();
    let actor = null;
    try {
      if (path === "/internal/daily-maintenance" && method === "POST") {
        await this.alarm();
        return json({ ok: true });
      }
      await this.ensureRetentionAlarm();
      if (path === "/api/health" && method === "GET") return json({ ok: true, service: "zdnp-e-podnesoci-app-api", storage: "durable-object-sqlite", requestRetention: "permanent", requestRouting: "purpose-v1", notifications: "cursor-v1", serverTime: new Date().toISOString(), serverDate: currentSkopjeDate() });

      if (path === "/api/login" && method === "POST") return await this.login(request);
      if (path === "/api/logout" && method === "POST") {
        const user = await this.current(request);
        if (user) this.sql.exec("DELETE FROM sessions WHERE user_id=?", user.id);
        return json({ ok: true }, 200, { "set-cookie": sessionCookie("", 0) });
      }

      actor = await this.current(request);
      if (!actor) return json({ error: "unauthorized" }, 401);
      // Restrict observer roles at the API boundary, including live connections.
      if (READ_ONLY_ROLES.has(actor.role) && !(
        (method === "GET" && ["/api/me", "/api/profile", "/api/requests", "/api/notifications"].includes(path)) ||
        (method === "POST" && path === "/api/change-password")
      )) return json({ error: "forbidden" }, 403);
      if (path === "/api/notifications" && method === "GET") return this.listNotifications(actor, url);
      if (path === "/api/visits/live" && method === "GET") return this.connectVisits(request, actor);
      if (path === "/api/chat/live" && method === "GET") return this.connectChat(request, actor);
      if (method !== "GET" && method !== "HEAD") {
        const origin = request.headers.get("origin");
        if (origin && origin !== url.origin) return json({ error: "invalid origin" }, 403);
        const pathParts = path.split("/").filter(Boolean);
        const isChatAttachmentUpload = method === "POST" && pathParts.length === 5 &&
          pathParts[0] === "api" && pathParts[1] === "chat" && pathParts[2] === "conversations" && pathParts[4] === "attachments";
        const contentType = (request.headers.get("content-type") || "").toLowerCase();
        if (!contentType.includes("application/json") && !(isChatAttachmentUpload && contentType.startsWith("multipart/form-data; boundary="))) {
          return json({ error: "JSON or chat attachment upload required" }, 415);
        }
      }

      if (path === "/api/system/backup" && method === "GET") {
        if (actor.role !== "admin") return json({ error: "forbidden" }, 403);
        const latest = this.sql.exec("SELECT day,scheduled_at AS scheduledAt,recorded_at AS recordedAt FROM backup_checkpoints ORDER BY day DESC LIMIT 1").toArray()[0];
        return json({ type: "pitr", timeZone: "Europe/Skopje", schedule: "17:30", retentionDays: RETENTION_DAYS, latest: latest || null });
      }
      if (path === "/api/system/mode" && method === "GET") {
        const setting = this.sql.exec(
          "SELECT setting_value,updated_at FROM system_settings WHERE setting_key=?",
          "lan_visual_mode",
        ).toArray()[0];
        return json({
          lanEnabled: setting?.setting_value === "enabled",
          updatedAt: setting?.updated_at || null,
        });
      }
      if (path === "/api/system/mode" && method === "POST") {
        if (actor.role !== "admin") return json({ error: "forbidden" }, 403);
        const body = await readJson(request);
        if (typeof body?.lanEnabled !== "boolean") {
          return json({ error: "Избери дали визуелната LAN ознака е вклучена." }, 400);
        }
        const updatedAt = new Date().toISOString();
        const settingValue = body.lanEnabled ? "enabled" : "disabled";
        this.sql.exec(
          "INSERT INTO system_settings(setting_key,setting_value,updated_by,updated_at) VALUES(?,?,?,?) ON CONFLICT(setting_key) DO UPDATE SET setting_value=excluded.setting_value,updated_by=excluded.updated_by,updated_at=excluded.updated_at",
          "lan_visual_mode", settingValue, actor.id, updatedAt,
        );
        this.sql.exec(
          "INSERT INTO audit_events(actor_id,action,target_id) VALUES(?,?,?)",
          actor.id, body.lanEnabled ? "lan-visual-mode-enabled" : "lan-visual-mode-disabled", "lan_visual_mode",
        );
        return json({ ok: true, lanEnabled: body.lanEnabled, updatedAt });
      }
      if (path === "/api/me" && method === "GET") return json({ id: actor.id, username: actor.username, displayName: actor.display_name, role: actor.role, roleLabel: ROLE_LABELS[actor.role], mustChangePassword: !!actor.must_change_password, centralAdmin: actor.role === "admin" });
      if (path === "/api/change-password" && method === "POST") return await this.changePassword(request, actor);

      if (path === "/api/users" && method === "GET") {
        if (actor.role !== "admin") return json({ error: "forbidden" }, 403);
        const users = this.sql.exec("SELECT id,username,display_name,role,enabled,must_change_password,created_at FROM users ORDER BY created_at DESC").toArray();
        users.unshift({ id: "ngad", username: "NGAD", display_name: "NGAD", role: "admin", enabled: 1, must_change_password: 0 });
        return json({ users });
      }
      if (path === "/api/users" && method === "POST") return await this.createUser(request, actor);
      const userAction = path.match(/^\/api\/users\/([a-f0-9-]{36})\/(disable|reset-password)$/i);
      if (userAction && method === "POST") return await this.userAction(request, actor, userAction[1], userAction[2]);


      if (path === "/api/chat/users" && method === "GET") return this.listChatUsers(actor);
      if (path === "/api/chat/conversations" && method === "GET") return this.listChatConversations(actor);
      if (path === "/api/chat/conversations" && method === "POST") return await this.createChatConversation(request, actor);
      const chatParts = path.split("/").filter(Boolean);
      if (chatParts[0] === "api" && chatParts[1] === "chat" && chatParts[2] === "conversations" && chatParts.length >= 4) {
        const conversationId = chatParts[3];
        const action = chatParts[4] || "";
        if (action === "join" && method === "POST") return this.joinChatGroup(actor, conversationId);
        if (action === "leave" && method === "POST") return this.leaveChatGroup(actor, conversationId);
        if (action === "members" && method === "GET") return this.listChatMembers(actor, conversationId);
        if (action === "members" && method === "POST") return await this.addChatMembers(request, actor, conversationId);
        if (action === "members" && chatParts.length === 6 && method === "DELETE") {
          return this.removeChatMember(actor, conversationId, chatParts[5]);
        }
        if (action === "messages" && method === "GET") return this.listChatMessages(actor, conversationId, url);
        if (action === "messages" && method === "POST") return await this.sendChatMessage(request, actor, conversationId);
        if (action === "read" && method === "POST") return this.markChatRead(actor, conversationId);
        if (action === "attachments" && method === "POST" && chatParts.length === 5) return await this.uploadChatAttachment(request, actor, conversationId);
        if (action === "attachments" && method === "GET" && chatParts.length === 6) return await this.getChatAttachment(actor, conversationId, chatParts[5]);
        if (!action && method === "DELETE") return this.deleteChatGroup(actor, conversationId);
      }
      if (path === "/api/profile" && method === "GET") {
        const profile = this.requestAnalytics(actor.id)[0];
        return json({ profile, retentionDays: null, requestRetention: "permanent" });
      }
      if (path === "/api/request-analytics" && method === "GET") {
        if (!["admin", "director"].includes(actor.role)) return json({ error: "forbidden" }, 403);
        return json({ users: this.requestAnalytics(), retentionDays: null, requestRetention: "permanent" });
      }
      if (path === "/api/requests" && method === "GET") return this.listRequests(actor, url);
      if (path === "/api/requests" && method === "POST") return await this.createRequest(request, actor);
      const decision = path.match(/^\/api\/requests\/([a-f0-9-]{36})\/decision$/i);
      if (decision && method === "POST") return await this.decideRequest(request, actor, decision[1]);
      const classification = path.match(/^\/api\/requests\/([a-f0-9-]{36})\/classification$/i);
      if (classification && method === "POST") return await this.classifyRequest(request, actor, classification[1]);
      const forward = path.match(/^\/api\/requests\/([a-f0-9-]{36})\/forward$/i);
      if (forward && method === "POST") return await this.forwardRequest(request, actor, forward[1]);
      const realization = path.match(/^\/api\/requests\/([a-f0-9-]{36})\/realize$/i);
      if (realization && method === "POST") return this.realizeRequest(actor, realization[1]);
      if (path === "/api/visit-bookings" && method === "GET") return this.listVisitBookings(url);
      if (path === "/api/visit-bookings" && method === "POST") return await this.saveVisitBooking(request, actor);
      const bookingAction = path.match(/^\/api\/visit-bookings\/([a-f0-9-]{36})$/i);
      if (bookingAction && method === "DELETE") return this.deleteVisitBooking(actor, bookingAction[1]);
      if (path === "/api/visits" && method === "GET") return this.listVisits(url);
      if (path === "/api/visits" && method === "POST") return await this.saveVisit(request, actor);
      const visitAction = path.match(/^\/api\/visits\/([a-f0-9-]{36})$/i);
      if (visitAction && method === "DELETE") return this.deleteVisit(actor, visitAction[1]);
      if (path === "/api/analytics" && method === "GET" && actor.role === "admin") {
        const total = this.sql.exec("SELECT COUNT(*) AS total FROM audit_events").toArray()[0]?.total || 0;
        const recent = this.sql.exec("SELECT actor_id AS actorId,action,target_id AS targetId,created_at AS at FROM audit_events ORDER BY id DESC LIMIT 30").toArray();
        return json({ total, recent });
      }
      return json({ error: "not found" }, 404);
    } catch (error) {
      const message = String(error?.message || "");
      if (message.includes("UNIQUE constraint failed: users.role")) return json({ error: "Директорска сметка веќе постои. Исклучи ја старата сметка за да додадеш нова." }, 409);
      if (message.includes("UNIQUE constraint failed: users.username")) return json({ error: "Корисничкото име веќе постои." }, 409);
      const errorName = error?.name || "Error";
      console.error("epodnesoci.api_error", { path, errorName, error: message.slice(0, 180) });
      // Return a short diagnostic only to the authenticated central administrator
      // while debugging account creation. All other users get the generic response.
      if (path === "/api/users" && actor?.role === "admin") {
        const diagnostic = (errorName + ": " + message).replace(/[\\r\\n]+/g, " ").slice(0, 180);
        return json({ error: "Барањето не успеа. Дијагностика: " + diagnostic }, 500);
      }
      return json({ error: "Барањето не успеа." }, 500);
    }
  }

  async login(request) {
    const body = await readJson(request);
    if (!body || typeof body.username !== "string" || typeof body.password !== "string") return json({ error: "Погрешно корисничко име или лозинка." }, 401);
    const username = body.username.trim();
    const ip = request.headers.get("CF-Connecting-IP") || "unknown";
    const fingerprint = await sha256(username.toLowerCase() + ":" + ip);
    const now = Date.now();
    const attempt = this.sql.exec("SELECT attempts,window_started,locked_until FROM login_attempts WHERE fingerprint=?", fingerprint).toArray()[0];
    if (attempt && attempt.locked_until > now) return json({ error: "Најавата е привремено заклучена. Почекај 15 минути." }, 429);
    let actor = null;
    if (username.toUpperCase() === "NGAD") {
      if (this.env.NGAD_LOGIN_PASSWORD && safeEqual(body.password, this.env.NGAD_LOGIN_PASSWORD)) {
        actor = { id: "ngad", username: "NGAD", display_name: "NGAD", role: "admin", must_change_password: 0 };
      }
    } else {
      const user = this.sql.exec("SELECT * FROM users WHERE username=? COLLATE NOCASE AND enabled=1", username).toArray()[0];
      if (await verifyPassword(body.password, user)) actor = user;
    }
    if (!actor) {
      const withinWindow = attempt && attempt.window_started > now - 15 * 60 * 1000;
      const failures = withinWindow ? Number(attempt.attempts) + 1 : 1;
      const lockUntil = failures >= 8 ? now + 15 * 60 * 1000 : 0;
      this.sql.exec("INSERT INTO login_attempts(fingerprint,attempts,window_started,locked_until) VALUES(?,?,?,?) ON CONFLICT(fingerprint) DO UPDATE SET attempts=excluded.attempts,window_started=excluded.window_started,locked_until=excluded.locked_until", fingerprint, failures, withinWindow ? attempt.window_started : now, lockUntil);
      return lockUntil
        ? json({ error: "Најавата е привремено заклучена. Почекај 15 минути." }, 429)
        : json({ error: "Погрешно корисничко име или лозинка." }, 401);
    }
    this.sql.exec("DELETE FROM login_attempts WHERE fingerprint=?", fingerprint);
    const token = randomHex();
    this.sql.exec("INSERT INTO sessions(token_hash,user_id,expires_at) VALUES(?,?,?)", await sha256(token), actor.id, now + SESSION_MS);
    this.sql.exec("INSERT INTO audit_events(actor_id,action) VALUES(?,?)", actor.id, "login");
    return json({ ok: true }, 200, { "set-cookie": sessionCookie(token, Math.floor(SESSION_MS / 1000)) });
  }

  async current(request) {
    const match = /(?:^|;\s*)sid=([a-f0-9]{64})(?:;|$)/i.exec(request.headers.get("cookie") || "");
    if (!match) return null;
    const tokenHash = await sha256(match[1].toLowerCase());
    const session = this.sql.exec("SELECT user_id FROM sessions WHERE token_hash=? AND expires_at>?", tokenHash, Date.now()).toArray()[0];
    if (!session) return null;
    if (session.user_id === "ngad") {
      if (!this.env.NGAD_LOGIN_PASSWORD) return null;
      return { id: "ngad", username: "NGAD", display_name: "NGAD", role: "admin", enabled: 1, must_change_password: 0 };
    }
    const actor = this.sql.exec("SELECT * FROM users WHERE id=? AND enabled=1", session.user_id).toArray()[0];
    return actor || null;
  }

  async changePassword(request, actor) {
    if (actor.id === "ngad") return json({ error: "За NGAD смени ја тајната NGAD_LOGIN_PASSWORD во GitHub и пушти deploy." }, 409);
    const body = await readJson(request);
    if (!body || typeof body.oldPassword !== "string" || typeof body.newPassword !== "string" || body.newPassword.length < 12 || body.newPassword.length > 256) return json({ error: "Новата лозинка мора да има најмалку 12 знаци." }, 400);
    const currentUser = this.sql.exec("SELECT * FROM users WHERE id=?", actor.id).toArray()[0];
    if (!(await verifyPassword(body.oldPassword, currentUser))) return json({ error: "Старата лозинка не е точна." }, 401);
    const next = await passwordHash(body.newPassword);
    this.sql.exec("UPDATE users SET password_salt=?,password_hash=?,must_change_password=0 WHERE id=?", next.salt, next.hash, actor.id);
    this.sql.exec("DELETE FROM sessions WHERE user_id=?", actor.id);
    this.sql.exec("INSERT INTO audit_events(actor_id,action) VALUES(?,?)", actor.id, "change-password");
    return json({ ok: true, loginAgain: true }, 200, { "set-cookie": sessionCookie("", 0) });
  }

  async createUser(request, actor) {
    if (actor.role !== "admin") return json({ error: "forbidden" }, 403);
    const body = await readJson(request);
    const username = cleanText(body?.username, 32);
    const displayName = cleanText(body?.displayName, 120);
    const role = body?.role;
    const password = body?.password;
    if (!validUsername(username) || username.toUpperCase() === "NGAD" || !displayName || !ROLES.has(role) || role === "admin" || typeof password !== "string" || password.length < 12 || password.length > 256) {
      return json({ error: "Внеси валидно корисничко име, име, група и лозинка од најмалку 12 знаци." }, 400);
    }
    const id = crypto.randomUUID();
    const hashed = await passwordHash(password);
    this.sql.exec("INSERT INTO users(id,username,display_name,role,password_salt,password_hash,must_change_password) VALUES(?,?,?,?,?,?,1)", id, username, displayName, role, hashed.salt, hashed.hash);
    this.sql.exec("INSERT INTO audit_events(actor_id,action,target_id) VALUES(?,?,?)", actor.id, "create-user", id);
    return json({ id, username, role, mustChangePassword: true }, 201);
  }

  async userAction(request, actor, id, action) {
    if (actor.role !== "admin" || id === actor.id || id === "ngad") return json({ error: "forbidden" }, 403);
    const user = this.sql.exec("SELECT * FROM users WHERE id=?", id).toArray()[0];
    if (!user) return json({ error: "Корисникот не е пронајден." }, 404);
    if (action === "disable") {
      this.sql.exec("UPDATE users SET enabled=0 WHERE id=?", id);
      this.sql.exec("DELETE FROM sessions WHERE user_id=?", id);
    } else {
      const body = await readJson(request);
      if (typeof body?.password !== "string" || body.password.length < 12 || body.password.length > 256) return json({ error: "Привремената лозинка мора да има најмалку 12 знаци." }, 400);
      const hashed = await passwordHash(body.password);
      this.sql.exec("UPDATE users SET password_salt=?,password_hash=?,must_change_password=1 WHERE id=?", hashed.salt, hashed.hash, id);
      this.sql.exec("DELETE FROM sessions WHERE user_id=?", id);
    }
    this.sql.exec("INSERT INTO audit_events(actor_id,action,target_id) VALUES(?,?,?)", actor.id, action, id);
    return json({ ok: true });
  }

  requestAnalytics(userId = null) {
    const users = this.sql.exec(
      "SELECT id,username,display_name AS displayName,role,enabled FROM users" +
      (userId ? " WHERE id=?" : "") + " ORDER BY display_name COLLATE NOCASE",
      ...(userId ? [userId] : []),
    ).toArray();
    if (!userId || userId === "ngad") users.unshift({ id: "ngad", username: "NGAD", displayName: "NGAD", role: "admin", enabled: 1 });
    const counts = this.sql.exec(
      `SELECT created_by, COUNT(*) AS total,
        SUM(CASE WHEN request_type='molba' THEN 1 ELSE 0 END) AS molba,
        SUM(CASE WHEN request_type='baranje' THEN 1 ELSE 0 END) AS baranje,
        SUM(CASE WHEN request_type='other' THEN 1 ELSE 0 END) AS other,
        SUM(CASE WHEN status IN ('approved','forwarded') THEN 1 ELSE 0 END) AS approved,
        SUM(CASE WHEN status='rejected' THEN 1 ELSE 0 END) AS rejected,
        SUM(CASE WHEN status='pending_director' THEN 1 ELSE 0 END) AS pending,
        SUM(CASE WHEN realized_at IS NOT NULL THEN 1 ELSE 0 END) AS realized,
        SUM(CASE WHEN status IN ('approved','forwarded') AND realized_at IS NULL AND purpose IN ('one_time_visit','item_entry') THEN 1 ELSE 0 END) AS awaitingRealization
        FROM requests ${userId ? "WHERE created_by=?" : ""} GROUP BY created_by`,
      ...(userId ? [userId] : []),
    ).toArray();
    const byUser = new Map(counts.map(({ created_by, ...stats }) => [created_by, stats]));
    const empty = { total: 0, molba: 0, baranje: 0, other: 0, approved: 0, rejected: 0, pending: 0, realized: 0, awaitingRealization: 0 };
    return users.map(user => ({ ...user, roleLabel: ROLE_LABELS[user.role], stats: byUser.get(user.id) || empty }));
  }

  async listRequests(actor, url) {
    const search = cleanText(url.searchParams.get("q") || "", 120).toLocaleLowerCase();
    const sourceRole = url.searchParams.get("sourceRole") || "all";
    if (sourceRole !== "all" && !SOURCE_ROLES.has(sourceRole)) {
      return json({ error: "Одделението за пребарување не е валидно." }, 400);
    }
    const from = url.searchParams.get("from") || "";
    const to = url.searchParams.get("to") || "";
    const dateValid = value => !value || (/^\d{4}-\d{2}-\d{2}$/.test(value) && Number.isFinite(Date.parse(value)) && new Date(value).toISOString().slice(0,10) === value);
    if (!dateValid(from) || !dateValid(to) || (from && to && from > to)) return json({ error: "Невалиден период." }, 400);
    const sectorUser = SOURCE_ROLES.has(actor.role);
    let rows;
    if (actor.role === "admin") {
      rows = this.sql.exec("SELECT * FROM requests ORDER BY created_at DESC").toArray();
    } else if (actor.role === "director" || READ_ONLY_ROLES.has(actor.role)) {
      rows = this.sql.exec("SELECT * FROM requests ORDER BY created_at DESC").toArray();
    } else if (TARGET_ROLES.has(actor.role)) {
      // Main gate and visitation need the full list of director-approved requests
      // to do their work, whether or not a sender has forwarded a copy to them.
      rows = this.sql.exec("SELECT * FROM requests WHERE status IN ('approved','forwarded') ORDER BY COALESCE(forwarded_at,decided_at,created_at) DESC").toArray();
    } else if (sectorUser) {
      // Share the full sector inbox across accounts while enforcing scope from the
      // authenticated user's role rather than the caller-supplied filter.
      rows = this.sql.exec(
        "SELECT r.* FROM requests r JOIN users u ON u.id=r.created_by WHERE u.role=? ORDER BY r.created_at DESC",
        actor.role,
      ).toArray();
    } else {
      rows = this.sql.exec("SELECT * FROM requests WHERE created_by=? ORDER BY created_at DESC", actor.id).toArray();
    }
    const users = this.sql.exec("SELECT id,username,display_name,role FROM users").toArray();
    const names = new Map(users.map((user) => [user.id, user]));
    names.set("ngad", { display_name: "NGAD", role: "admin" });
    const realizations = new Map();
    for (const confirmation of this.sql.exec("SELECT request_id,role,actor_id AS actorId,actor_name AS actorName,realized_at AS realizedAt FROM request_realizations ORDER BY realized_at").toArray()) {
      const { request_id, ...item } = confirmation;
      if (!realizations.has(request_id)) realizations.set(request_id, []);
      realizations.get(request_id).push(item);
    }
    const history = new Map();
    const visibleIds = new Set(rows.map(row => row.id));
    for (const entry of this.sql.exec("SELECT target_id,actor_id,actor_name,actor_role,action,created_at,details FROM audit_events WHERE action IN ('submit-request','approved','rejected','forward-request','classify-request','realize-request:main_gate','realize-request:visitation') ORDER BY id").toArray()) {
      if (!visibleIds.has(entry.target_id)) continue;
      const name = names.get(entry.actor_id);
      const when = entry.created_at.includes("T") ? entry.created_at : entry.created_at.replace(" ", "T") + "Z";
      const event = { actorId: entry.actor_id, actorName: entry.actor_name || name?.display_name || "Корисник",
        role: entry.actor_role || name?.role || "", action: entry.action, at: when,
        details: entry.details ? JSON.parse(entry.details) : null };
      if (!history.has(entry.target_id)) history.set(entry.target_id, []);
      history.get(entry.target_id).push(event);
    }
    const mapped = rows.map((row) => ({
      purpose: row.purpose,
      purposeLabel: PURPOSE_LABELS[row.purpose] || PURPOSE_LABELS.legacy,
      itemName: row.item_name, itemQuantity: row.item_quantity,
      allowedRecipients: allowedRecipients(row.purpose),
      canClassify: actor.role === "director" && row.purpose === "legacy" && !row.realized_at && ["pending_director","approved","forwarded"].includes(row.status),
      requestHistory: history.get(row.id) || [],
      realizedAt: row.realized_at,
      realizations: realizations.get(row.id) || [],
      canRealize: row.status === "forwarded" && !row.realized_at && executionRole(row.purpose) === actor.role &&
        requestRecipients(row).includes(actor.role) && !(realizations.get(row.id) || []).some(item => item.role === actor.role),
      id: row.id, requestNumber: row.request_number, title: row.title, body: row.body,
      status: row.status, directorNote: row.director_note, recipientRoles: JSON.parse(row.recipient_roles || "[]"),
      requestType: row.request_type, otherRequestType: row.other_request_type,
      applicantName: row.applicant_name, applicantId: row.applicant_id, applicantSector: row.applicant_sector, applicantWing: row.applicant_wing,
      rightToRequest: row.right_to_request, reportOrSanction: row.report_or_sanction, activeBan: row.active_ban,
      oneTimeVisit: !!row.one_time_visit, noPreviousOneTimeVisit: !!row.no_previous_one_time_visit,
      lastOneTimeVisit: row.last_one_time_visit,
      offlineCreatedAt: row.offline_created_at,
      createdAt: row.created_at, updatedAt: row.updated_at, decidedAt: row.decided_at,
      forwardedAt: row.forwarded_at,
      createdByName: names.get(row.created_by)?.display_name || "Корисник",
      canForward: !!(sectorUser && row.created_by === actor.id && canRoute(row)),
      createdByRole: ROLE_LABELS[names.get(row.created_by)?.role] || "",
      createdByRoleCode: names.get(row.created_by)?.role || "",
    }));
    const filtered = mapped.filter((item) => {
      if (sourceRole !== "all" && item.createdByRoleCode !== sourceRole) return false;
      if (from || to) {
        const day = currentSkopjeDate(new Date(item.createdAt));
        if ((from && day < from) || (to && day > to)) return false;
      }
      if (!search) return true;
      const searchable = [item.requestNumber, item.applicantId, item.applicantName, item.createdByName,
        item.applicantSector, item.applicantWing, item.createdByRole, item.title, item.body, item.directorNote, item.purposeLabel, item.itemName].join(" ").toLocaleLowerCase();
      return searchable.includes(search);
    });
    return json({ requests: filtered });
  }


  nextMaintenanceTime(now) {
    const day = currentSkopjeDate(new Date(now));
    const today = backupTimeForDay(day);
    const nextBackup = now < today ? today : backupTimeForDay(offsetDay(day, 1));
    return Math.min(now + 60 * 60 * 1000, nextBackup);
  }

  async ensureRetentionAlarm() {
    const now = Date.now();
    const next = this.nextMaintenanceTime(now);
    const scheduled = await this.ctx.storage.getAlarm();
    if (scheduled === null || scheduled > next) await this.ctx.storage.setAlarm(next);
  }

  async recordDailyBackup(now) {
    const today = currentSkopjeDate(new Date(now));
    const day = now >= backupTimeForDay(today) ? today : offsetDay(today, -1);
    if (this.sql.exec("SELECT 1 FROM backup_checkpoints WHERE day=?", day).toArray().length) return;
    const scheduled = backupTimeForDay(day);
    // PITR includes SQL and KV attachments. This is a recovery point, not a
    // separate exported database; never expose the bookmark to staff clients.
    const bookmark = await this.ctx.storage.getBookmarkForTime(scheduled);
    if (typeof bookmark !== "string" || !bookmark) throw new Error("Backup bookmark missing");
    this.sql.exec("INSERT OR IGNORE INTO backup_checkpoints(day,scheduled_at,recorded_at,bookmark) VALUES(?,?,?,?)",
      day, new Date(scheduled).toISOString(), new Date(now).toISOString(), bookmark);
  }

  async alarm() {
    const now = Date.now();
    // Schedule before attempting I/O so a transient error cannot stop future runs.
    await this.ctx.storage.setAlarm(this.nextMaintenanceTime(now));
    // Never perform destructive retention if the recovery checkpoint failed.
    await this.recordDailyBackup(now);
    const cutoff = retentionCutoff(now);
    // The request archive, including rejected/forwarded/realized requests and
    // their confirmation history, has no automatic expiry. Chat, visits and
    // recovery checkpoints alone retain their separate 30-day policy.
    this.sql.exec("INSERT OR IGNORE INTO offline_import_receipts(offline_id) SELECT offline_id FROM requests WHERE offline_id IS NOT NULL");
    const dateCutoff = offsetDay(currentSkopjeDate(new Date(now)), -RETENTION_DAYS);
    this.sql.exec("DELETE FROM visit_bookings WHERE visit_date < ?", dateCutoff);
    this.sql.exec("DELETE FROM visits WHERE visit_date < ?", dateCutoff);
    const expiredMessages = this.sql.exec("SELECT id,attachment_id,conversation_id FROM chat_messages WHERE created_at < ?", cutoff).toArray();
    for (const message of expiredMessages) {
      if (message.attachment_id) await this.ctx.storage.delete(this.chatAttachmentKey(message.conversation_id, message.attachment_id));
    }
    this.sql.exec("DELETE FROM chat_messages WHERE created_at < ?", cutoff);
    this.sql.exec("DELETE FROM notification_events WHERE created_at < ?", cutoff);
    // Only remove empty stale direct conversations; group membership persists.
    const staleDirects = this.sql.exec(
      "SELECT id FROM chat_conversations c WHERE type='direct' AND updated_at < ? AND NOT EXISTS (SELECT 1 FROM chat_messages m WHERE m.conversation_id=c.id)", cutoff,
    ).toArray();
    for (const item of staleDirects) {
      this.sql.exec("DELETE FROM chat_read_state WHERE conversation_id=?", item.id);
      this.sql.exec("DELETE FROM chat_members WHERE conversation_id=?", item.id);
      this.sql.exec("DELETE FROM chat_conversations WHERE id=?", item.id);
    }
    this.sql.exec("DELETE FROM backup_checkpoints WHERE scheduled_at < ?", cutoff);
  }

  listChatUsers(actor) {
    const users = this.sql.exec(
      "SELECT id,username,display_name AS displayName,role FROM users WHERE enabled=1 AND id<>? AND role NOT IN ('prison_police','resocialization') ORDER BY display_name COLLATE NOCASE",
      actor.id,
    ).toArray();
    if (actor.id !== "ngad") users.unshift({ id: "ngad", username: "NGAD", displayName: "NGAD", role: "admin" });
    return json({ users });
  }

  listChatConversations(actor) {
    const cutoff = retentionCutoff();
    const conversations = this.sql.exec(
      "SELECT c.id,c.type," +
      "CASE WHEN c.type='direct' THEN COALESCE((SELECT u.display_name FROM chat_members peer LEFT JOIN users u ON u.id=peer.user_id WHERE peer.conversation_id=c.id AND peer.user_id<>? LIMIT 1),'NGAD') ELSE c.title END AS title," +
      "CASE WHEN c.type='direct' THEN COALESCE((SELECT peer.user_id FROM chat_members peer WHERE peer.conversation_id=c.id AND peer.user_id<>? LIMIT 1),'') ELSE '' END AS peerUserId," +
      "c.created_at AS createdAt,c.updated_at AS updatedAt," +
      "CASE WHEN m.user_id IS NULL THEN 0 ELSE 1 END AS joined," +
      "(SELECT COUNT(*) FROM chat_members cm WHERE cm.conversation_id=c.id) AS memberCount," +
      "CASE WHEN m.user_id IS NOT NULL THEN COALESCE((SELECT body FROM chat_messages msg WHERE msg.conversation_id=c.id AND msg.created_at>=? ORDER BY msg.created_at DESC LIMIT 1),'') ELSE '' END AS lastMessage," +
      "CASE WHEN m.user_id IS NOT NULL THEN COALESCE((SELECT created_at FROM chat_messages msg WHERE msg.conversation_id=c.id AND msg.created_at>=? ORDER BY msg.created_at DESC LIMIT 1),'') ELSE '' END AS lastMessageAt," +
      "CASE WHEN m.user_id IS NULL THEN 0 ELSE (SELECT COUNT(*) FROM chat_messages unread WHERE unread.conversation_id=c.id AND unread.sender_id<>? AND unread.created_at>COALESCE(rs.last_read_at,m.joined_at,?) AND unread.created_at>=?) END AS unreadCount " +
      "FROM chat_conversations c LEFT JOIN chat_members m ON m.conversation_id=c.id AND m.user_id=? " +
      "LEFT JOIN chat_read_state rs ON rs.conversation_id=c.id AND rs.user_id=? " +
      "WHERE c.type='group' OR m.user_id IS NOT NULL ORDER BY c.updated_at DESC LIMIT 200",
      actor.id, actor.id, cutoff, cutoff, actor.id, cutoff, cutoff, actor.id, actor.id,
    ).toArray();
    return json({ conversations });
  }

  async createChatConversation(request, actor) {
    const body = await readJson(request);
    const type = body?.type;
    const now = new Date().toISOString();
    if (type === "group") {
      const title = cleanText(body?.title, 80);
      if (title.length < 2) return json({ error: "Внеси име на групата (најмалку 2 знаци)." }, 400);
      const id = crypto.randomUUID();
      this.sql.exec("INSERT INTO chat_conversations(id,type,title,created_by,created_at,updated_at) VALUES(?,'group',?,?,?,?)", id, title, actor.id, now, now);
      this.sql.exec("INSERT INTO chat_members(conversation_id,user_id,joined_at) VALUES(?,?,?)", id, actor.id, now);
      this.sql.exec("INSERT INTO audit_events(actor_id,action,target_id) VALUES(?,?,?)", actor.id, "chat-group-create", id);
      this.broadcastChat(id, { type: "conversation", conversationId: id, action: "created" });
      return json({ id, type, title, joined: true }, 201);
    }
    if (type !== "direct") return json({ error: "Избери група или директен разговор." }, 400);
    const peerId = cleanText(body?.peerUserId, 36);
    if (!peerId || peerId === actor.id) return json({ error: "Избери друг корисник." }, 400);
    const peer = peerId === "ngad" ? { id: "ngad" } :
      this.sql.exec("SELECT id FROM users WHERE id=? AND enabled=1 AND role NOT IN ('prison_police','resocialization')", peerId).toArray()[0];
    if (!peer) return json({ error: "Корисникот не постои или е деактивиран." }, 404);
    const directKey = [actor.id, peerId].sort().join(":");
    let conversation = this.sql.exec("SELECT id FROM chat_conversations WHERE type='direct' AND direct_key=?", directKey).toArray()[0];
    if (!conversation) {
      const id = crypto.randomUUID();
      this.sql.exec("INSERT INTO chat_conversations(id,type,title,direct_key,created_by,created_at,updated_at) VALUES(?,'direct','',?,?,?,?)", id, directKey, actor.id, now, now);
      this.sql.exec("INSERT INTO chat_members(conversation_id,user_id,joined_at) VALUES(?,?,?)", id, actor.id, now);
      this.sql.exec("INSERT INTO chat_members(conversation_id,user_id,joined_at) VALUES(?,?,?)", id, peerId, now);
      conversation = { id };
    }
    this.broadcastChat(conversation.id, { type: "conversation", conversationId: conversation.id, action: "created" });
    return json({ id: conversation.id, type: "direct", joined: true }, 201);
  }

  isChatMember(conversationId, userId) {
    return !!this.sql.exec("SELECT 1 AS yes FROM chat_members WHERE conversation_id=? AND user_id=?", conversationId, userId).toArray()[0];
  }

  joinChatGroup(actor, conversationId) {
    const conversation = this.sql.exec("SELECT id,type FROM chat_conversations WHERE id=?", conversationId).toArray()[0];
    if (!conversation || conversation.type !== "group") return json({ error: "Групата не постои." }, 404);
    const now = new Date().toISOString();
    this.sql.exec("INSERT OR IGNORE INTO chat_members(conversation_id,user_id,joined_at) VALUES(?,?,?)", conversationId, actor.id, now);
    this.broadcastChat(conversationId, { type: "members", conversationId, action: "joined" });
    return json({ ok: true });
  }

  leaveChatGroup(actor, conversationId) {
    const conversation = this.sql.exec("SELECT id,type FROM chat_conversations WHERE id=?", conversationId).toArray()[0];
    if (!conversation || conversation.type !== "group") return json({ error: "Групата не постои." }, 404);
    if (!this.isChatMember(conversationId, actor.id)) return json({ error: "Не си член на оваа група." }, 403);
    this.sql.exec("DELETE FROM chat_members WHERE conversation_id=? AND user_id=?", conversationId, actor.id);
    this.broadcastChat(conversationId, { type: "members", conversationId, action: "left" });
    for (const socket of this.ctx.getWebSockets("chat")) {
      const attachment = socket.deserializeAttachment();
      if (attachment?.userId === actor.id) {
        try { socket.send(JSON.stringify({ type: "members", conversationId, action: "left" })); } catch {}
      }
    }
    return json({ ok: true });
  }

  listChatMembers(actor, conversationId) {
    const conversation = this.sql.exec(
      "SELECT id,type,created_by AS createdBy FROM chat_conversations WHERE id=?",
      conversationId,
    ).toArray()[0];
    if (!conversation || conversation.type !== "group") return json({ error: "Групата не постои." }, 404);
    if (!this.isChatMember(conversationId, actor.id)) return json({ error: "Само член може да ги види членовите на групата." }, 403);
    const members = this.sql.exec(
      "SELECT cm.user_id AS id,COALESCE(u.username,CASE WHEN cm.user_id='ngad' THEN 'NGAD' ELSE '' END) AS username," +
      "COALESCE(u.display_name,CASE WHEN cm.user_id='ngad' THEN 'NGAD' ELSE 'Корисник' END) AS displayName," +
      "COALESCE(u.role,CASE WHEN cm.user_id='ngad' THEN 'admin' ELSE '' END) AS role,cm.joined_at AS joinedAt " +
      "FROM chat_members cm LEFT JOIN users u ON u.id=cm.user_id " +
      "WHERE cm.conversation_id=? ORDER BY cm.joined_at ASC",
      conversationId,
    ).toArray();
    return json({
      members,
      canManage: actor.role === "admin" || conversation.createdBy === actor.id,
    });
  }

  async addChatMembers(request, actor, conversationId) {
    const conversation = this.sql.exec(
      "SELECT id,type FROM chat_conversations WHERE id=?",
      conversationId,
    ).toArray()[0];
    if (!conversation || conversation.type !== "group") return json({ error: "Групата не постои." }, 404);
    if (!this.isChatMember(conversationId, actor.id)) return json({ error: "Само член може да додава корисници во групата." }, 403);
    const body = await readJson(request);
    const input = Array.isArray(body?.userIds) ? body.userIds : [];
    const userIds = [...new Set(input.map((id) => cleanText(id, 36)).filter(Boolean))];
    if (userIds.length < 1 || userIds.length > 50) return json({ error: "Избери од 1 до 50 корисници." }, 400);
    const added = [];
    const now = new Date().toISOString();
    for (const userId of userIds) {
      const user = userId === "ngad"
        ? { id: "ngad" }
        : this.sql.exec("SELECT id FROM users WHERE id=? AND enabled=1 AND role NOT IN ('prison_police','resocialization')", userId).toArray()[0];
      if (!user) return json({ error: "Еден од избраните корисници не постои или е деактивиран." }, 404);
      if (this.isChatMember(conversationId, userId)) continue;
      this.sql.exec(
        "INSERT OR IGNORE INTO chat_members(conversation_id,user_id,joined_at) VALUES(?,?,?)",
        conversationId, userId, now,
      );
      added.push(userId);
      this.sql.exec("INSERT INTO audit_events(actor_id,action,target_id) VALUES(?,?,?)", actor.id, "chat-group-member-add", userId);
    }
    this.sql.exec("UPDATE chat_conversations SET updated_at=? WHERE id=?", now, conversationId);
    this.broadcastChat(conversationId, { type: "members", conversationId, action: "changed" });
    return json({ ok: true, addedCount: added.length });
  }

  removeChatMember(actor, conversationId, targetUserId) {
    const conversation = this.sql.exec(
      "SELECT id,type,created_by AS createdBy FROM chat_conversations WHERE id=?",
      conversationId,
    ).toArray()[0];
    if (!conversation || conversation.type !== "group") return json({ error: "Групата не постои." }, 404);
    if (!this.isChatMember(conversationId, actor.id)) return json({ error: "Немаш пристап до оваа група." }, 403);
    if (targetUserId === actor.id) return this.leaveChatGroup(actor, conversationId);
    if (actor.role !== "admin" && conversation.createdBy !== actor.id) {
      return json({ error: "Само креирачот или администраторот може да отстрани друг член." }, 403);
    }
    if (!this.isChatMember(conversationId, targetUserId)) return json({ error: "Корисникот не е член на групата." }, 404);
    this.sql.exec("DELETE FROM chat_members WHERE conversation_id=? AND user_id=?", conversationId, targetUserId);
    this.sql.exec("INSERT INTO audit_events(actor_id,action,target_id) VALUES(?,?,?)", actor.id, "chat-group-member-remove", targetUserId);
    this.broadcastChat(conversationId, { type: "members", conversationId, action: "changed" });
    for (const socket of this.ctx.getWebSockets("chat")) {
      const attachment = socket.deserializeAttachment();
      if (attachment?.userId === targetUserId) {
        try { socket.send(JSON.stringify({ type: "members", conversationId, action: "removed" })); } catch {}
      }
    }
    return json({ ok: true });
  }

  async deleteChatGroup(actor, conversationId) {
    const conversation = this.sql.exec("SELECT id,type FROM chat_conversations WHERE id=?", conversationId).toArray()[0];
    if (!conversation || conversation.type !== "group") return json({ error: "Групата не постои или не е групен разговор." }, 404);
    if (!this.isChatMember(conversationId, actor.id)) return json({ error: "Само член на групата може да ја избрише." }, 403);
    this.broadcastChat(conversationId, { type: "conversation", conversationId, action: "deleted" });
    await this.deleteChatAttachments(conversationId);
    this.sql.exec("DELETE FROM chat_messages WHERE conversation_id=?", conversationId);
    this.sql.exec("DELETE FROM chat_read_state WHERE conversation_id=?", conversationId);
    this.sql.exec("DELETE FROM chat_members WHERE conversation_id=?", conversationId);
    this.sql.exec("DELETE FROM chat_conversations WHERE id=?", conversationId);
    this.sql.exec("INSERT INTO audit_events(actor_id,action,target_id) VALUES(?,?,?)", actor.id, "chat-group-delete", conversationId);
    return json({ ok: true });
  }

  chatAttachmentKey(conversationId, attachmentId) {
    return "chat-attachment:" + conversationId + ":" + attachmentId;
  }

  async deleteChatAttachments(conversationId) {
    const rows = this.sql.exec("SELECT attachment_id FROM chat_messages WHERE conversation_id=? AND attachment_id IS NOT NULL", conversationId).toArray();
    for (const row of rows) await this.ctx.storage.delete(this.chatAttachmentKey(conversationId, row.attachment_id));
  }

  async uploadChatAttachment(request, actor, conversationId) {
    if (!this.isChatMember(conversationId, actor.id)) return json({ error: "Немаш пристап до овој разговор." }, 403);
    const length = Number(request.headers.get("content-length") || 0);
    if (length > CHAT_ATTACHMENT_MAX_BYTES + 65536) return json({ error: "Прилогот е поголем од дозволените 10 MB." }, 413);
    let form;
    try { form = await request.formData(); } catch { return json({ error: "Прилогот не може да се прочита." }, 400); }
    const file = form.get("file");
    if (!file || typeof file.arrayBuffer !== "function") return json({ error: "Избери фотографија или датотека." }, 400);
    if (file.size < 1 || file.size > CHAT_ATTACHMENT_MAX_BYTES) return json({ error: "Дозволени се прилози до 10 MB." }, 413);
    const caption = cleanText(form.get("caption"), 4000);
    const fileName = (typeof file.name === "string" ? file.name : "attachment")
      .replace(/[\u0000-\u001f\u007f]/g, "").replace(/[\/\\]/g, "_").trim().slice(0, 160) || "attachment";
    const rawType = typeof file.type === "string" ? file.type.toLowerCase() : "";
    const fileType = /^[a-z0-9][a-z0-9!#$&^_.+-]*\/[a-z0-9][a-z0-9!#$&^_.+-]*$/.test(rawType) ? rawType : "application/octet-stream";
    const attachmentId = crypto.randomUUID();
    const now = new Date().toISOString();
    const key = this.chatAttachmentKey(conversationId, attachmentId);
    await this.ctx.storage.put(key, new Uint8Array(await file.arrayBuffer()));
    try {
      this.ctx.storage.transactionSync(() => {
        this.sql.exec("INSERT INTO chat_messages(id,conversation_id,sender_id,body,created_at,attachment_id,attachment_name,attachment_type,attachment_size) VALUES(?,?,?,?,?,?,?,?,?)",
          crypto.randomUUID(), conversationId, actor.id, caption, now, attachmentId, fileName, fileType, file.size);
        this.sql.exec("UPDATE chat_conversations SET updated_at=? WHERE id=?", now, conversationId);
        this.notifyEvent(actor, "conversation", conversationId, "chat", now);
      });
    } catch (error) {
      await this.ctx.storage.delete(key);
      throw error;
    }
    this.broadcastChat(conversationId, { type: "message", conversationId });
    return json({ ok: true, attachmentId, fileName, fileType, size: file.size, createdAt: now }, 201);
  }

  async getChatAttachment(actor, conversationId, attachmentId) {
    if (!this.isChatMember(conversationId, actor.id)) return json({ error: "Немаш пристап до овој разговор." }, 403);
    const row = this.sql.exec("SELECT attachment_name AS fileName,attachment_type AS fileType,attachment_size AS size FROM chat_messages WHERE conversation_id=? AND attachment_id=? AND created_at>=?",
      conversationId, attachmentId, retentionCutoff()).toArray()[0];
    if (!row) return json({ error: "Прилогот не е пронајден." }, 404);
    const bytes = await this.ctx.storage.get(this.chatAttachmentKey(conversationId, attachmentId));
    if (!bytes) return json({ error: "Прилогот е истечен или не е пронајден." }, 404);
    const safeName = row.fileName.replace(/[\r\n"]/g, "_");
    return new Response(bytes, { headers: {
      "content-type": row.fileType || "application/octet-stream",
      "content-length": String(row.size),
      "content-disposition": "attachment; filename=\"" + safeName + "\"; filename*=UTF-8''" + encodeURIComponent(row.fileName),
      "cache-control": "private, no-store", "x-content-type-options": "nosniff", "referrer-policy": "no-referrer",
    }});
  }

  markChatRead(actor, conversationId) {
    if (!this.isChatMember(conversationId, actor.id)) return json({ error: "Немаш пристап до овој разговор." }, 403);
    const row = this.sql.exec("SELECT MAX(created_at) AS lastReadAt FROM chat_messages WHERE conversation_id=?", conversationId).toArray()[0];
    const lastReadAt = row?.lastReadAt || new Date().toISOString();
    this.sql.exec(
      "INSERT INTO chat_read_state(conversation_id,user_id,last_read_at) VALUES(?,?,?) " +
      "ON CONFLICT(conversation_id,user_id) DO UPDATE SET last_read_at=MAX(chat_read_state.last_read_at,excluded.last_read_at)",
      conversationId, actor.id, lastReadAt,
    );
    this.broadcastChat(conversationId, { type: "read", conversationId });
    return json({ ok: true, lastReadAt });
  }

  async listChatMessages(actor, conversationId, url) {
    if (!this.isChatMember(conversationId, actor.id)) return json({ error: "Немаш пристап до овој разговор." }, 403);
    const cutoff = retentionCutoff();
    const before = url?.searchParams.get("before");
    const beforeId = url?.searchParams.get("beforeId");
    if ((before || beforeId) && (!before || !beforeId || !Number.isFinite(Date.parse(before)) || beforeId.length > 80)) {
      return json({ error: "Невалиден курсор за пораки." }, 400);
    }
    const cursor = before ? " AND (m.created_at < ? OR (m.created_at = ? AND m.id < ?))" : "";
    const args = before ? [conversationId, cutoff, before, before, beforeId] : [conversationId, cutoff];
    const messages = this.sql.exec(
      "SELECT m.id,m.sender_id AS senderId,COALESCE(u.display_name,CASE WHEN m.sender_id='ngad' THEN 'NGAD' ELSE 'Корисник' END) AS senderName,m.body,m.created_at AS createdAt," +
      "m.attachment_id AS attachmentId,m.attachment_name AS attachmentName,m.attachment_type AS attachmentType,m.attachment_size AS attachmentSize " +
      "FROM chat_messages m LEFT JOIN users u ON u.id=m.sender_id WHERE m.conversation_id=? AND m.created_at>=?" + cursor + " ORDER BY m.created_at DESC,m.id DESC LIMIT 201",
      ...args).toArray();
    const hasMore = messages.length > 200;
    return json({ messages: messages.slice(0,200).reverse(), hasMore, cutoff });
  }

  async sendChatMessage(request, actor, conversationId) {
    if (!this.isChatMember(conversationId, actor.id)) return json({ error: "Немаш пристап до овој разговор." }, 403);
    const body = await readJson(request);
    const message = cleanText(body?.body, 4000);
    if (!message) return json({ error: "Пораката не може да биде празна." }, 400);
    const now = new Date().toISOString();
    const id = crypto.randomUUID();
    this.ctx.storage.transactionSync(() => {
      this.sql.exec("INSERT INTO chat_messages(id,conversation_id,sender_id,body,created_at) VALUES(?,?,?,?,?)", id, conversationId, actor.id, message, now);
      this.sql.exec("UPDATE chat_conversations SET updated_at=? WHERE id=?", now, conversationId);
      this.notifyEvent(actor, "conversation", conversationId, "chat", now);
    });
    this.broadcastChat(conversationId, { type: "message", conversationId });
    return json({ id, createdAt: now }, 201);
  }

  connectChat(request, actor) {
    if ((request.headers.get("Upgrade") || "").toLowerCase() !== "websocket") return json({ error: "WebSocket upgrade required." }, 426);
    const pair = new WebSocketPair();
    const [client, server] = Object.values(pair);
    server.serializeAttachment({ userId: actor.id });
    this.ctx.acceptWebSocket(server, ["chat"]);
    return new Response(null, { status: 101, webSocket: client });
  }

  broadcastChat(conversationId, event) {
    const payload = JSON.stringify(event);
    for (const socket of this.ctx.getWebSockets("chat")) {
      const attachment = socket.deserializeAttachment();
      if (!attachment?.userId || !this.isChatMember(conversationId, attachment.userId)) continue;
      try { socket.send(payload); } catch { try { socket.close(1011, "chat broadcast failed"); } catch {} }
    }
  }

  async createRequest(request, actor) {
    if (!SOURCE_ROLES.has(actor.role)) return json({ error: "Само овластени корисници од одделенијата и службите можат да испраќаат барања до директорот." }, 403);
    const body = await readJson(request);
    const requestType = body?.requestType;
    const otherRequestType = cleanText(body?.otherRequestType, 120);
    const applicantName = cleanText(body?.applicantName, 120);
    const applicantId = cleanText(body?.applicantId, 32);
    const applicantSector = cleanText(body?.applicantSector, 80);
    const applicantWing = cleanText(body?.applicantWing, 120);
    const message = cleanText(body?.body, 6000);
    const answers = [body?.rightToRequest, body?.reportOrSanction, body?.activeBan];
    const validAnswer = (value) => ["yes", "no", "unknown"].includes(value);
    const oneTimeVisit = body?.oneTimeVisit === true;
    const noPreviousOneTimeVisit = body?.noPreviousOneTimeVisit === true;
    const lastOneTimeVisit = typeof body?.lastOneTimeVisit === "string" ? body.lastOneTimeVisit : "";
    const offlineId = body?.offlineId == null ? "" : cleanText(body.offlineId, 32).toLowerCase();
    const offlineCreatedAt = body?.offlineCreatedAt == null ? "" : cleanText(body.offlineCreatedAt, 40);
    const classification = requestPurpose(body);
    const validDate = (value) => /^\d{4}-\d{2}-\d{2}$/.test(value)
      && Number.isFinite(Date.parse(value + "T00:00:00Z"))
      && new Date(value + "T00:00:00Z").toISOString().slice(0, 10) === value;
    if (!["molba", "baranje", "other"].includes(requestType)
      || (requestType === "other" && otherRequestType.length < 2)
      || applicantName.length < 3
      || !/^\d{1,32}$/.test(applicantId)
      || !applicantWing
      || message.length < 10
      || !answers.every(validAnswer)
      || (oneTimeVisit && !noPreviousOneTimeVisit && !validDate(lastOneTimeVisit))
      || (oneTimeVisit && noPreviousOneTimeVisit && lastOneTimeVisit)
      || (!oneTimeVisit && (noPreviousOneTimeVisit || lastOneTimeVisit))
      || (offlineId && !/^[a-f0-9]{32}$/.test(offlineId))
      || (!!offlineId !== !!offlineCreatedAt)
      || (offlineCreatedAt && !Number.isFinite(Date.parse(offlineCreatedAt)))) {
      return json({ error: "Пополнете ги задолжителните податоци, прашањата и податокот за еднократната посета." }, 400);
    }
    if (offlineId) {
      const alreadyUploaded = this.sql.exec("SELECT offline_id FROM offline_import_receipts WHERE offline_id=?", offlineId).toArray()[0];
      if (alreadyUploaded) return json({ duplicate: true });
    }
    if (!classification || typeof body?.oneTimeVisit !== "boolean" || oneTimeVisit !== (classification.purpose === "one_time_visit")) {
      return json({ error: "Избери намена на поднесокот. За влез на предмет внеси предмет и целобројна количина (1–1000000)." }, 400);
    }
    const typeLabels = { molba: "Молба", baranje: "Барање", other: "Друго барање" };
    const title = (requestType === "other"
      ? typeLabels[requestType] + ": " + otherRequestType
      : typeLabels[requestType]) + " — " + applicantName;
    const id = crypto.randomUUID();
    const now = new Date().toISOString();
    const requestNumber = "EP-" + now.slice(0, 4) + "-" + randomHex(4).toUpperCase();
    this.ctx.storage.transactionSync(() => {
    this.sql.exec(
      "INSERT INTO requests(id,request_number,created_by,title,body,status,created_at,updated_at,request_type,other_request_type,applicant_name,applicant_id,applicant_sector,applicant_wing,right_to_request,report_or_sanction,active_ban,one_time_visit,no_previous_one_time_visit,last_one_time_visit,offline_id,offline_created_at,purpose,item_name,item_quantity) VALUES(?,?,?,?,?,'pending_director',?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
      id, requestNumber, actor.id, title, message, now, now, requestType, otherRequestType,
      applicantName, applicantId, applicantSector, applicantWing, body.rightToRequest, body.reportOrSanction,
      body.activeBan, oneTimeVisit ? 1 : 0, noPreviousOneTimeVisit ? 1 : 0,
      oneTimeVisit && !noPreviousOneTimeVisit ? lastOneTimeVisit : null,
      offlineId || null, offlineCreatedAt || null, classification.purpose, classification.itemName, classification.itemQuantity,
    );
    if (offlineId) this.sql.exec("INSERT OR IGNORE INTO offline_import_receipts(offline_id) VALUES(?)", offlineId);
    this.logRequestEvent(actor, id, "submit-request", now, { purpose: classification.purpose });
    });
    return json({ id, requestNumber, status: "pending_director" }, 201);
  }

  notifyEvent(actor, audienceType, audienceId, kind, now) {
    this.sql.exec("INSERT INTO notification_events(actor_id,audience_type,audience_id,kind,created_at) VALUES(?,?,?,?,?)",
      actor.id, audienceType, audienceId, kind, now);
  }

  listNotifications(actor, url) {
    const latest = Number(this.sql.exec("SELECT COALESCE(MAX(id),0) AS seq FROM notification_events").toArray()[0]?.seq || 0);
    const raw = url.searchParams.get("after");
    if (raw === null) return json({ cursor: latest, events: [], hasMore: false });
    if (!/^\d{1,16}$/.test(raw) || !Number.isSafeInteger(Number(raw))) return json({ error: "Invalid notification cursor" }, 400);
    const after = Number(raw);
    if (after > latest) return json({ cursor: latest, events: [], hasMore: false, reset: true });
    const cutoff = retentionCutoff(Date.now());
    const rows = this.sql.exec(`SELECT n.id,n.kind,n.created_at AS createdAt FROM notification_events n
      WHERE n.id>? AND n.created_at>=? AND n.actor_id<>? AND (
        (n.audience_type='user' AND n.audience_id=?) OR
        (n.audience_type='role' AND n.audience_id=?) OR
        (n.audience_type='conversation' AND ?=1 AND EXISTS(
          SELECT 1 FROM chat_members m WHERE m.conversation_id=n.audience_id AND m.user_id=? AND m.joined_at<=n.created_at
        ))
      ) ORDER BY n.id LIMIT 101`, after, cutoff, actor.id, actor.id, actor.role,
      READ_ONLY_ROLES.has(actor.role) ? 0 : 1, actor.id).toArray();
    const events = rows.slice(0,100);
    const hasMore = rows.length > 100;
    return json({ cursor: hasMore ? events[events.length-1].id : latest, events, hasMore });
  }

  logRequestEvent(actor, id, action, now, details = null) {
    this.sql.exec("INSERT INTO audit_events(actor_id,action,target_id,created_at,actor_name,actor_role,details) VALUES(?,?,?,?,?,?,?)",
      actor.id, action, id, now, actor.display_name, actor.role, details ? JSON.stringify(details) : null);
    const row = this.sql.exec("SELECT created_by FROM requests WHERE id=?", id).toArray()[0];
    if (!row) return;
    // No names, applicant identifiers, message bodies or request contents in notifications.
    if (action === "submit-request") {
      for (const role of ["director", "admin", ...READ_ONLY_ROLES]) this.notifyEvent(actor, "role", role, "new_request", now);
    } else if (action === "approved" || action === "rejected") {
      this.notifyEvent(actor, "user", row.created_by, action, now);
    } else if (action === "forward-request") {
      for (const role of details?.recipients || []) this.notifyEvent(actor, "role", role, "forwarded", now);
    } else if (action.startsWith("realize-request:")) {
      this.notifyEvent(actor, "user", row.created_by, "realized", now);
      this.notifyEvent(actor, "role", "director", "realized", now);
    }
  }

  async classifyRequest(request, actor, id) {
    if (actor.role !== "director") return json({ error: "Само директорот може да ја потврди намената." }, 403);
    const body = await readJson(request);
    const classification = requestPurpose(body);
    if (!classification || classification.purpose === "one_time_visit") {
      return json({ error: "Избери влез на предмет со количина или друга намена. Старите еднократни посети се препознаваат по постојната ознака." }, 400);
    }
    const row = this.sql.exec("SELECT * FROM requests WHERE id=?", id).toArray()[0];
    if (!row || row.purpose !== "legacy" || row.realized_at || !["pending_director","approved","forwarded"].includes(row.status)) {
      return json({ error: "Намената не може да се измени." }, 409);
    }
    const now = new Date().toISOString();
    const target = executionRole(classification.purpose);
    const previousRecipients = requestRecipients(row);
    // Preserve previous forwarding in the audit and require a fresh manual
    // forward if a formerly unclassified request was sent to the wrong service.
    const reroute = !!(row.status === "forwarded" && target && !previousRecipients.includes(target));
    const prior = !reroute && target && row.status === "forwarded"
      ? this.sql.exec("SELECT realized_at FROM request_realizations WHERE request_id=? AND role=?", id, target).toArray()[0] : null;
    return this.ctx.storage.transactionSync(() => {
      this.sql.exec("UPDATE requests SET purpose=?,item_name=?,item_quantity=?,status=?,recipient_roles=?,forwarded_at=?,updated_at=?,realized_at=? WHERE id=?",
        classification.purpose, classification.itemName, classification.itemQuantity, reroute ? "approved" : row.status,
        reroute ? "[]" : row.recipient_roles, reroute ? null : row.forwarded_at, now, prior?.realized_at || null, id);
      this.logRequestEvent(actor, id, "classify-request", now, { purpose: classification.purpose, previousRecipients, previousForwardedAt: row.forwarded_at, requiresNewForward: reroute, existingConfirmationAt: prior?.realized_at || null });
      return json({ ok: true });
    });
  }

  async decideRequest(request, actor, id) {
    if (actor.role !== "director") return json({ error: "Само директорот може да одлучува." }, 403);
    const body = await readJson(request);
    if (!["approve", "reject"].includes(body?.decision)) return json({ error: "Избери одобрување или одбивање." }, 400);
    const item = this.sql.exec("SELECT * FROM requests WHERE id=?", id).toArray()[0];
    if (!item || item.status !== "pending_director") return json({ error: "Барањето веќе е обработено или не постои." }, 404);
    if (body.decision === "approve" && item.purpose === "legacy") return json({ error: "Прво потврди ја намената на стариот поднесок." }, 409);
    const status = body.decision === "approve" ? "approved" : "rejected";
    const note = cleanText(body.note, 1000);
    const now = new Date().toISOString();
    this.ctx.storage.transactionSync(() => {
      this.sql.exec("UPDATE requests SET status=?,director_note=?,updated_at=?,decided_at=? WHERE id=? AND status='pending_director'", status, note, now, now, id);
      this.logRequestEvent(actor, id, status, now);
    });
    return json({ ok: true, status });
  }

  async forwardRequest(request, actor, id) {
    if (!SOURCE_ROLES.has(actor.role)) return json({ error: "Само испраќачот може да препрати одобрено барање." }, 403);
    const body = await readJson(request);
    const recipients = Array.isArray(body?.recipients) ? [...new Set(body.recipients)] : [];
    if (!recipients.length || recipients.some((role) => !TARGET_ROLES.has(role))) return json({ error: "Избери главна капија и/или посетувална." }, 400);
    const item = this.sql.exec("SELECT * FROM requests WHERE id=? AND created_by=?", id, actor.id).toArray()[0];
    if (!item || !canRoute(item)) return json({ error: "Може да се препрати само одобрено, класифицирано, нереализирано барање." }, 409);
    const permitted = allowedRecipients(item.purpose);
    if (recipients.some(role => !permitted.includes(role))) return json({ error: "Службата не е надлежна за оваа намена." }, 403);
    const now = new Date().toISOString();
    this.ctx.storage.transactionSync(() => {
      this.sql.exec("UPDATE requests SET status='forwarded',recipient_roles=?,updated_at=?,forwarded_at=? WHERE id=?", JSON.stringify(recipients), now, now, id);
      this.logRequestEvent(actor, id, "forward-request", now, { recipients, previousRecipients: requestRecipients(item) });
    });
    return json({ ok: true, recipients });
  }

  realizeRequest(actor, id) {
    if (!TARGET_ROLES.has(actor.role)) return json({ error: "forbidden" }, 403);
    const item = this.sql.exec("SELECT * FROM requests WHERE id=?", id).toArray()[0];
    if (!item || item.status !== "forwarded") return json({ error: "Потребно е одобрено и рачно препратено барање." }, 409);
    if (executionRole(item.purpose) !== actor.role || !requestRecipients(item).includes(actor.role)) return json({ error: "Службата не е надлежна за реализација на овој поднесок." }, 403);
    const previous = this.sql.exec("SELECT realized_at FROM request_realizations WHERE request_id=? AND role=?", id, actor.role).toArray()[0];
    if (previous) return json({ ok: true, realizedAt: item.realized_at, confirmedAt: previous.realized_at });
    if (item.realized_at) return json({ error: "Поднесокот е веќе реализиран." }, 409);
    const now = new Date().toISOString();
    // Commit the confirmation, derived completion timestamp and audit atomically.
    return this.ctx.storage.transactionSync(() => {
      this.sql.exec("INSERT INTO request_realizations(request_id,role,actor_id,actor_name,realized_at) VALUES(?,?,?,?,?)", id, actor.role, actor.id, actor.display_name, now);
      const realizedAt = now;
      this.sql.exec("UPDATE requests SET realized_at=?,updated_at=? WHERE id=?", realizedAt, now, id);
      this.logRequestEvent(actor, id, "realize-request:" + actor.role, now);
      return json({ ok: true, realizedAt, confirmedAt: now });
    });
  }

  async connectVisits(request, actor) {
    if ((request.headers.get("Upgrade") || "").toLowerCase() !== "websocket") {
      return json({ error: "WebSocket upgrade required." }, 426);
    }
    const pair = new WebSocketPair();
    const [client, server] = Object.values(pair);
    server.serializeAttachment({ userId: actor.id });
    this.ctx.acceptWebSocket(server, ["visits"]);
    return new Response(null, { status: 101, webSocket: client });
  }

  listVisits(url) {
    const from = url.searchParams.get("from") || "";
    const to = url.searchParams.get("to") || "";
    if (!/^\d{4}-\d{2}-\d{2}$/.test(from) || !/^\d{4}-\d{2}-\d{2}$/.test(to)) {
      return json({ error: "Периодот на календарот не е валиден." }, 400);
    }
    const start = Date.parse(from + "T00:00:00Z");
    const end = Date.parse(to + "T00:00:00Z");
    if (!Number.isFinite(start) || !Number.isFinite(end) || end < start || end - start > 31 * 86400000) {
      return json({ error: "Избери календарски период до 32 дена." }, 400);
    }
    const visits = this.sql.exec(
      "SELECT id,visit_date AS date,group_number AS groupNumber,visit_type AS type,time_text AS time,details,created_by_name AS createdBy,updated_by_name AS updatedBy,updated_at AS updatedAt FROM visits WHERE visit_date>=? AND visit_date<=? ORDER BY visit_date,CASE WHEN visit_type='group' THEN 0 ELSE 1 END,group_number,time_text",
      [from, offsetDay(currentSkopjeDate(), -RETENTION_DAYS)].sort().at(-1), to,
    ).toArray();
    return json({ visits });
  }

  listVisitBookings(url) {
    const from = url.searchParams.get("from") || "";
    const to = url.searchParams.get("to") || "";
    if (!/^\d{4}-\d{2}-\d{2}$/.test(from) || !/^\d{4}-\d{2}-\d{2}$/.test(to)) {
      return json({ error: "Периодот на календарот не е валиден." }, 400);
    }
    const start = Date.parse(from + "T00:00:00Z");
    const end = Date.parse(to + "T00:00:00Z");
    if (!Number.isFinite(start) || !Number.isFinite(end) || end < start || end - start > 31 * 86400000) {
      return json({ error: "Избери календарски период до 32 дена." }, 400);
    }
    const bookings = this.sql.exec(
      "SELECT id,visit_date AS date,group_number AS groupNumber,table_number AS tableNumber,booking_name AS bookingName,booking_id_number AS bookingIdNumber,visited_person_name AS visitedPersonName,sector,wing,one_time_visit AS oneTimeVisit,created_by_name AS createdBy,created_by AS createdById,COALESCE(updated_by_name,created_by_name) AS updatedBy,created_at AS createdAt,updated_at AS updatedAt FROM visit_bookings WHERE visit_date>=? AND visit_date<=? ORDER BY visit_date,group_number,table_number",
      [from, offsetDay(currentSkopjeDate(), -RETENTION_DAYS)].sort().at(-1), to,
    ).toArray().map((row) => ({ ...row, oneTimeVisit: !!row.oneTimeVisit }));
    return json({ bookings });
  }

  async saveVisitBooking(request, actor) {
    const body = await readJson(request);
    const date = typeof body?.date === "string" ? body.date : "";
    const groupNumber = Number(body?.groupNumber);
    const bookingName = cleanText(body?.bookingName, 120);
    const bookingIdNumber = cleanText(body?.bookingIdNumber, 32);
    const visitedPersonName = cleanText(body?.visitedPersonName, 120);
    const sector = cleanText(body?.sector, 80);
    const wing = cleanText(body?.wing, 80);
    const oneTimeVisit = body?.oneTimeVisit === true;
    if (!/^\d{4}-\d{2}-\d{2}$/.test(date)
      || !Number.isFinite(Date.parse(date + "T00:00:00Z"))
      || new Date(date + "T00:00:00Z").toISOString().slice(0, 10) !== date) {
      return json({ error: "Датумот не е валиден." }, 400);
    }
    if (date < currentSkopjeDate()) return json({ error: "Не може да резервираш посета за датум што поминал." }, 400);
    if (date < offsetDay(currentSkopjeDate(), -RETENTION_DAYS)) return json({ error: "Датумот е надвор од периодот за чување." }, 400);
    const weekday = new Date(date + "T00:00:00Z").getUTCDay();
    const maxGroup = weekday === 0 || weekday === 6 ? 3 : 1;
    if (!Number.isInteger(groupNumber) || groupNumber < 1 || groupNumber > maxGroup) {
      return json({ error: weekday === 0 || weekday === 6
        ? "За сабота и недела се дозволени групи 1, 2 и 3."
        : "Од понеделник до петок е дозволена само група 1." }, 400);
    }
    if (bookingName.length < 3 || !/^\d{1,32}$/.test(bookingIdNumber) || visitedPersonName.length < 2 || sector.length < 1 || wing.length < 1) {
      return json({ error: "Внеси име на лицето што закажува, ID-број, лице што се посетува, сектор и крило." }, 400);
    }

    const now = new Date().toISOString();
    const actorName = actor.display_name || actor.username;
    if (body?.id) {
      const id = cleanText(body.id, 36);
      const existing = this.sql.exec("SELECT id,visit_date AS date,group_number AS groupNumber,table_number AS tableNumber FROM visit_bookings WHERE id=?", id).toArray()[0];
      if (!existing) return json({ error: "Резервацијата не е пронајдена." }, 404);
      this.sql.exec(
        "UPDATE visit_bookings SET booking_name=?,booking_id_number=?,visited_person_name=?,sector=?,wing=?,one_time_visit=?,updated_by=?,updated_by_name=?,updated_at=? WHERE id=?",
        bookingName, bookingIdNumber, visitedPersonName, sector, wing, oneTimeVisit ? 1 : 0, actor.id, actorName, now, id,
      );
      this.sql.exec("INSERT INTO audit_events(actor_id,action,target_id) VALUES(?,?,?)", actor.id, "edit-visit-booking", id);
      this.broadcastVisits({ type: "visits.changed", booking: true, id, date: existing.date, changedAt: now });
      const booking = this.sql.exec(
        "SELECT id,visit_date AS date,group_number AS groupNumber,table_number AS tableNumber,booking_name AS bookingName,booking_id_number AS bookingIdNumber,visited_person_name AS visitedPersonName,sector,wing,one_time_visit AS oneTimeVisit,created_by_name AS createdBy,created_by AS createdById,COALESCE(updated_by_name,created_by_name) AS updatedBy,created_at AS createdAt,updated_at AS updatedAt FROM visit_bookings WHERE id=?",
        id,
      ).toArray()[0];
      return json({ booking: { ...booking, oneTimeVisit: !!booking.oneTimeVisit } });
    }

    for (let tableNumber = 1; tableNumber <= VISIT_CAPACITY; tableNumber += 1) {
      const id = crypto.randomUUID();
      this.sql.exec(
        "INSERT INTO visit_bookings(id,visit_date,group_number,table_number,booking_name,booking_id_number,visited_person_name,sector,wing,one_time_visit,created_by,created_by_name,created_at,updated_at) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?) ON CONFLICT(visit_date,group_number,table_number) DO NOTHING",
        id, date, groupNumber, tableNumber, bookingName, bookingIdNumber, visitedPersonName, sector, wing, oneTimeVisit ? 1 : 0, actor.id, actorName, now, now,
      );
      const booking = this.sql.exec(
        "SELECT id,visit_date AS date,group_number AS groupNumber,table_number AS tableNumber,booking_name AS bookingName,booking_id_number AS bookingIdNumber,visited_person_name AS visitedPersonName,sector,wing,one_time_visit AS oneTimeVisit,created_by_name AS createdBy,created_by AS createdById,COALESCE(updated_by_name,created_by_name) AS updatedBy,created_at AS createdAt,updated_at AS updatedAt FROM visit_bookings WHERE id=?",
        id,
      ).toArray()[0];
      if (booking) {
        this.sql.exec("INSERT INTO audit_events(actor_id,action,target_id) VALUES(?,?,?)", actor.id, "create-visit-booking", id);
        this.broadcastVisits({ type: "visits.changed", booking: true, id, date, changedAt: now });
        return json({ booking: { ...booking, oneTimeVisit: !!booking.oneTimeVisit } }, 201);
      }
    }
    return json({ error: "Сите 16 маси за оваа група се резервирани." }, 409);
  }

  deleteVisitBooking(actor, id) {
    const existing = this.sql.exec("SELECT id,visit_date AS date FROM visit_bookings WHERE id=?", id).toArray()[0];
    if (!existing) return json({ error: "Резервацијата не е пронајдена." }, 404);
    this.sql.exec("DELETE FROM visit_bookings WHERE id=?", id);
    this.sql.exec("INSERT INTO audit_events(actor_id,action,target_id) VALUES(?,?,?)", actor.id, "delete-visit-booking", id);
    this.broadcastVisits({ type: "visits.changed", booking: true, id, date: existing.date, deleted: true, changedAt: new Date().toISOString() });
    return json({ ok: true });
  }

  async saveVisit(request, actor) {
    const body = await readJson(request);
    const date = typeof body?.date === "string" ? body.date : "";
    const type = body?.type;
    const groupNumber = body?.groupNumber == null ? null : Number(body.groupNumber);
    const time = cleanText(body?.time, 40);
    const details = cleanText(body?.details, 1200);
    if (!/^\d{4}-\d{2}-\d{2}$/.test(date) || !Number.isFinite(Date.parse(date + "T00:00:00Z")) || new Date(date + "T00:00:00Z").toISOString().slice(0, 10) !== date) {
      return json({ error: "Датумот не е валиден." }, 400);
    }
    if (date < offsetDay(currentSkopjeDate(), -RETENTION_DAYS)) return json({ error: "Датумот е надвор од периодот за чување." }, 400);
    const weekday = new Date(date + "T00:00:00Z").getUTCDay();
    const maxGroup = weekday === 0 || weekday === 6 ? 3 : 1;
    if (type === "group") {
      if (!Number.isInteger(groupNumber) || groupNumber < 1 || groupNumber > maxGroup) {
        return json({ error: weekday === 0 || weekday === 6 ? "За сабота и недела се дозволени три групи." : "Од понеделник до петок е дозволена една група." }, 400);
      }
    } else if (type === "free_viewing" && groupNumber === null) {
      const count = this.sql.exec("SELECT COUNT(*) AS count FROM visits WHERE visit_date=? AND visit_type='free_viewing'", date).toArray()[0]?.count || 0;
      if (!body?.id && Number(count) >= VISIT_CAPACITY) return json({ error: "Достигнат е дневниот лимит за слободни видувања." }, 400);
    } else {
      return json({ error: "Избраниот тип на посета не е валиден." }, 400);
    }
    const existing = body?.id
      ? this.sql.exec("SELECT * FROM visits WHERE id=?", cleanText(body.id, 36)).toArray()[0]
      : type === "group"
        ? this.sql.exec("SELECT * FROM visits WHERE visit_date=? AND group_number=? AND visit_type='group'", date, groupNumber).toArray()[0]
        : null;
    if (body?.id && !existing) return json({ error: "Посетата не е пронајдена." }, 404);
    const id = existing?.id || crypto.randomUUID();
    if (existing && (existing.visit_type !== type || existing.visit_date !== date || Number(existing.group_number) !== Number(groupNumber))) {
      return json({ error: "Датумот и групата на постојната посета не може да се менуваат. Избриши ја и додади нова." }, 400);
    }
    const now = new Date().toISOString();
    const actorName = actor.display_name || actor.username;
    if (type === "group") {
      if (existing) {
        this.sql.exec("UPDATE visits SET time_text=?,details=?,updated_by=?,updated_by_name=?,updated_at=? WHERE id=?", time, details, actor.id, actorName, now, id);
      } else {
        this.sql.exec("INSERT INTO visits(id,visit_date,group_number,visit_type,time_text,details,updated_by,updated_by_name,updated_at,created_by,created_by_name) VALUES(?,?,?,'group',?,?,?,?,?,?,?)", id, date, groupNumber, time, details, actor.id, actorName, now, actor.id, actorName);
      }
    } else {
      if (existing) {
        this.sql.exec("UPDATE visits SET time_text=?,details=?,updated_by=?,updated_by_name=?,updated_at=? WHERE id=?", time, details, actor.id, actorName, now, id);
      } else {
        this.sql.exec("INSERT INTO visits(id,visit_date,group_number,visit_type,time_text,details,updated_by,updated_by_name,updated_at,created_by,created_by_name) VALUES(?,?,NULL,'free_viewing',?,?,?,?,?,?,?)", id, date, time, details, actor.id, actorName, now, actor.id, actorName);
      }
    }
    this.sql.exec("INSERT INTO audit_events(actor_id,action,target_id) VALUES(?,?,?)", actor.id, "save-visit", id);
    this.broadcastVisits({ type: "visits.changed", id, date, changedAt: now });
    return json({ id, date, type, groupNumber, time, details, createdBy: existing?.created_by_name || actorName, updatedBy: actorName, updatedAt: now }, existing ? 200 : 201);
  }

  deleteVisit(actor, id) {
    const existing = this.sql.exec("SELECT id,visit_date AS date FROM visits WHERE id=?", id).toArray()[0];
    if (!existing) return json({ error: "Посетата не е пронајдена." }, 404);
    this.sql.exec("DELETE FROM visits WHERE id=?", id);
    this.sql.exec("INSERT INTO audit_events(actor_id,action,target_id) VALUES(?,?,?)", actor.id, "delete-visit", id);
    this.broadcastVisits({ type: "visits.changed", id, date: existing.date, deleted: true, changedAt: new Date().toISOString() });
    return json({ ok: true });
  }

  broadcastVisits(event) {
    const payload = JSON.stringify(event);
    for (const socket of this.ctx.getWebSockets("visits")) {
      try { socket.send(payload); } catch { try { socket.close(1011, "broadcast failed"); } catch {} }
    }
  }

  webSocketMessage(socket, message) {
    if (message === "ping") socket.send("pong");
  }

  webSocketClose(socket) {
    try { socket.close(); } catch {}
  }

  webSocketError(socket) {
    try { socket.close(1011, "socket error"); } catch {}
  }
}

export default {
  async scheduled(_event, env, ctx) {
    const id = env.APP_STORE.idFromName("zdnp-e-podnesoci");
    ctx.waitUntil((async () => {
      const response = await env.APP_STORE.get(id).fetch("https://maintenance.internal/internal/daily-maintenance", { method: "POST" });
      if (!response.ok) throw new Error("Daily maintenance failed: " + response.status);
    })());
  },
  async fetch(request, env) {
    const url = new URL(request.url);
    if (url.pathname === "/api/health" && request.method === "GET") {
      const id = env.APP_STORE.idFromName("zdnp-e-podnesoci");
      return env.APP_STORE.get(id).fetch(request);
    }
    if (!url.pathname.startsWith("/api/")) return json({ error: "not found" }, 404);
    if (!env.APP_STORE) return json({ error: "Складиштето на апликацијата не е поставено." }, 503);
    const id = env.APP_STORE.idFromName("zdnp-e-podnesoci");
    return env.APP_STORE.get(id).fetch(request);
  },
};
