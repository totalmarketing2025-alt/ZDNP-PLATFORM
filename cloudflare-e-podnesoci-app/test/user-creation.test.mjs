import assert from "node:assert/strict";
import test from "node:test";
import { DatabaseSync } from "node:sqlite";
import { EPodnesociStore, PBKDF2_ITERATIONS, backupTimeForDay } from "../src/worker.js";

class SqlStorage {
  constructor() {
    this.db = new DatabaseSync(":memory:");
  }

  exec(sql, ...params) {
    if (params.length === 0 && /^\s*CREATE\s+/i.test(sql)) {
      this.db.exec(sql);
      return { toArray: () => [] };
    }

    const statement = this.db.prepare(sql);
    const rows = statement.columns().length > 0
      ? statement.all(...params)
      : (statement.run(...params), []);
    return { toArray: () => rows };
  }
}

function makeStore() {
  const sql = new SqlStorage();
  const objects = new Map();
  let alarmAt = null;
  const ctx = {
    storage: {
      sql,
      transactionSync: (callback) => {
        sql.db.exec("BEGIN");
        try { const result = callback(); sql.db.exec("COMMIT"); return result; }
        catch (error) { sql.db.exec("ROLLBACK"); throw error; }
      },
      getAlarm: async () => alarmAt,
      getBookmarkForTime: async (time) => "test-bookmark-" + time,
      setAlarm: async (value) => { alarmAt = value; },
      put: async (key, value) => { objects.set(key, value); },
      get: async (key) => objects.get(key) || null,
      delete: async (key) => objects.delete(key),
    },
    getWebSockets: () => [],
    acceptWebSocket: () => {},
  };
  const env = { NGAD_LOGIN_PASSWORD: "simulation-admin-password-123456" };
  return new EPodnesociStore(ctx, env);
}

async function send(store, path, { method = "GET", body, cookie } = {}) {
  const headers = new Headers();
  if (body !== undefined) {
    headers.set("content-type", "application/json");
    headers.set("origin", "https://api.test");
  }
  if (cookie) headers.set("cookie", cookie);

  return store.fetch(new Request("https://api.test" + path, {
    method,
    headers,
    body: body === undefined ? undefined : JSON.stringify(body),
  }));
}

async function sendAttachment(store, path, { cookie, file, caption = "" } = {}) {
  const headers = new Headers({ origin: "https://api.test" });
  if (cookie) headers.set("cookie", cookie);
  const form = new FormData();
  if (file) form.append("file", file);
  if (caption) form.append("caption", caption);
  return store.fetch(new Request("https://api.test" + path, {
    method: "POST", headers, body: form,
  }));
}

async function loginAsNgad(store) {
  const response = await send(store, "/api/login", {
    method: "POST",
    body: { username: "NGAD", password: "simulation-admin-password-123456" },
  });
  assert.equal(response.status, 200, await response.text());

  const sid = /(?:^|;\s*)sid=([a-f0-9]{64})(?:;|$)/i
    .exec(response.headers.get("set-cookie") || "")?.[1];
  assert.ok(sid, "NGAD login must set a valid session cookie");
  return "sid=" + sid;
}

test("Worker PBKDF2 cost remains within the Cloudflare WebCrypto ceiling", () => {
  assert.ok(PBKDF2_ITERATIONS <= 100_000, `Expected at most 100000 iterations, got ${PBKDF2_ITERATIONS}`);
});

test("NGAD can create a closed-unit account, see it, and the new user can log in", async () => {
  const store = makeStore();
  const cookie = await loginAsNgad(store);

  const response = await send(store, "/api/users", {
    method: "POST",
    cookie,
    body: {
      displayName: "test zatv",
      username: "test.zatv",
      role: "closed_unit",
      password: "simulation-user-password-123",
    },
  });
  const created = await response.json();

  assert.equal(response.status, 201, JSON.stringify(created));
  assert.equal(created.username, "test.zatv");
  assert.equal(created.role, "closed_unit");
  assert.equal(created.mustChangePassword, true);

  const listResponse = await send(store, "/api/users", { cookie });
  assert.equal(listResponse.status, 200);
  const users = (await listResponse.json()).users;
  assert.ok(users.some((user) =>
    user.username === "test.zatv" &&
    user.role === "closed_unit" &&
    user.enabled === 1
  ));

  const userLogin = await send(store, "/api/login", {
    method: "POST",
    body: { username: "test.zatv", password: "simulation-user-password-123" },
  });
  assert.equal(userLogin.status, 200, await userLogin.text());
});


test("source users submit structured requests and director sees every field", async () => {
  const store = makeStore();
  const adminCookie = await loginAsNgad(store);
  const createdUser = await send(store, "/api/users", {
    method: "POST",
    cookie: adminCookie,
    body: {
      displayName: "Caseworker",
      username: "caseworker",
      role: "closed_unit",
      password: "simulation-user-password-456",
    },
  });
  assert.equal(createdUser.status, 201, await createdUser.text());
  const staffLogin = await send(store, "/api/login", {
    method: "POST",
    body: { username: "caseworker", password: "simulation-user-password-456" },
  });
  assert.equal(staffLogin.status, 200, await staffLogin.text());
  const staffCookie =
      "sid=" + /(?:^|;\s*)sid=([a-f0-9]{64})(?:;|$)/i.exec(staffLogin.headers.get("set-cookie") || "")?.[1];

  const peerCreated = await send(store, "/api/users", {
    method: "POST", cookie: adminCookie,
    body: { displayName: "Second Caseworker", username: "caseworker.two", role: "closed_unit", password: "simulation-user-password-peer" },
  });
  assert.equal(peerCreated.status, 201, await peerCreated.text());
  const peerLogin = await send(store, "/api/login", {
    method: "POST",
    body: { username: "caseworker.two", password: "simulation-user-password-peer" },
  });
  assert.equal(peerLogin.status, 200, await peerLogin.text());
  const peerCookie = "sid=" + /(?:^|;\\s*)sid=([a-f0-9]{64})(?:;|$)/i.exec(peerLogin.headers.get("set-cookie") || "")?.[1];

  const directorCreated = await send(store, "/api/users", {
    method: "POST",
    cookie: adminCookie,
    body: {
      displayName: "Director",
      username: "director",
      role: "director",
      password: "simulation-director-password-789",
    },
  });
  assert.equal(directorCreated.status, 201, await directorCreated.text());
  const directorLogin = await send(store, "/api/login", {
    method: "POST",
    body: { username: "director", password: "simulation-director-password-789" },
  });
  assert.equal(directorLogin.status, 200, await directorLogin.text());
  const directorCookie =
      "sid=" + /(?:^|;\s*)sid=([a-f0-9]{64})(?:;|$)/i.exec(directorLogin.headers.get("set-cookie") || "")?.[1];

  async function createAndLogin(username, displayName, role, password) {
    const created = await send(store, "/api/users", {
      method: "POST",
      cookie: adminCookie,
      body: { username, displayName, role, password },
    });
    assert.equal(created.status, 201, await created.text());
    const loggedIn = await send(store, "/api/login", {
      method: "POST",
      body: { username, password },
    });
    assert.equal(loggedIn.status, 200, await loggedIn.text());
    const sid = /(?:^|;\\s*)sid=([a-f0-9]{64})(?:;|$)/i
      .exec(loggedIn.headers.get("set-cookie") || "")?.[1];
    assert.ok(sid, `${role} login must set a valid session cookie`);
    return "sid=" + sid;
  }
  const gateCookie = await createAndLogin(
    "maingate", "Main Gate", "main_gate", "simulation-gate-password-123");
  const visitationCookie = await createAndLogin(
    "visitation", "Visitation", "visitation", "simulation-visit-password-123");

  const payload = {
    requestType: "molba",
    otherRequestType: "",
    applicantName: "Test Applicant",
    applicantId: "000123456",
    applicantSector: "Зграда (затворено)",
    applicantWing: "1",
    rightToRequest: "yes",
    reportOrSanction: "no",
    activeBan: "unknown",
    purpose: "one_time_visit",
    oneTimeVisit: true,
    noPreviousOneTimeVisit: false,
    lastOneTimeVisit: "2026-11-20",
    body: "Ова е доволно долго образложение за симулацискиот тест.",
  };
  const offlineCreatedAt = new Date().toISOString();
  const offlinePayload = { ...payload, offlineId: "a".repeat(32), offlineCreatedAt };
  const submitted = await send(store, "/api/requests", {
    method: "POST",
    cookie: staffCookie,
    body: offlinePayload,
  });
  const submittedBody = await submitted.json();
  assert.equal(submitted.status, 201, JSON.stringify(submittedBody));
  const duplicateOffline = await send(store, "/api/requests", {
    method: "POST", cookie: staffCookie, body: offlinePayload,
  });
  assert.equal(duplicateOffline.status, 200);
  assert.equal((await duplicateOffline.json()).duplicate, true);

  const initialNotifications = await (await send(store,"/api/notifications",{cookie:directorCookie})).json();
  assert.deepEqual(initialNotifications.events,[]);
  assert.ok(initialNotifications.cursor > 0);
  const notices = async (cookie, after=0) => (await (await send(store,"/api/notifications?after="+after,{cookie})).json());
  assert.deepEqual((await notices(directorCookie)).events.map(e=>e.kind),["new_request"],"duplicate import emits only one notification");
  assert.deepEqual((await notices(staffCookie)).events,[]);
  assert.deepEqual((await notices(gateCookie)).events,[]);
  assert.equal((await send(store,"/api/notifications")).status,401);
  assert.equal((await send(store,"/api/notifications?after=-1",{cookie:directorCookie})).status,400);
  const rejectedSubmit = await send(store, "/api/requests", {
    method: "POST",
    cookie: staffCookie,
    body: { ...payload, applicantName: "Rejected Applicant", applicantId: "009999" },
  });
  const rejectedBody = await rejectedSubmit.json();
  assert.equal(rejectedSubmit.status, 201, JSON.stringify(rejectedBody));
  const peerSubmission = await send(store, "/api/requests", {
    method: "POST", cookie: peerCookie,
    body: { ...payload, applicantName: "Second Applicant", applicantId: "007777", purpose: "item_entry", itemName: "Test item", itemQuantity: 2, oneTimeVisit: false, noPreviousOneTimeVisit: false, lastOneTimeVisit: null },
  });
  const peerSubmissionBody = await peerSubmission.json();
  assert.equal(peerSubmission.status, 201, JSON.stringify(peerSubmissionBody));

  const sectorView = await send(store, "/api/requests", { cookie: peerCookie });
  const sectorRequests = (await sectorView.json()).requests;
  assert.deepEqual(new Set(sectorRequests.map((request) => request.id)),
    new Set([submittedBody.id, rejectedBody.id, peerSubmissionBody.id]),
    "all accounts in a sector see every sector submission");
  assert.ok(sectorRequests.every((request) => request.createdByRoleCode === "closed_unit"));
  const forgedSectorView = await send(store, "/api/requests?sourceRole=open_unit", { cookie: peerCookie });
  assert.equal((await forgedSectorView.json()).requests.length, 0,
    "a source account cannot read another sector by changing the filter");

  for (const [role, cookie] of [["main_gate", gateCookie], ["visitation", visitationCookie]]) {
    const pending = await send(store, "/api/requests", { cookie });
    assert.equal(pending.status, 200);
    assert.equal((await pending.json()).requests.length, 0,
      `${role} must not see requests waiting for the director`);
  }

  const listed = await send(store, "/api/requests", { cookie: directorCookie });
  const item = (await listed.json()).requests.find((request) => request.id === submittedBody.id);
  assert.ok(item, "submitted request must appear in the staff user's list");
  assert.equal(item.requestType, "molba");
  assert.equal(item.applicantId, "000123456", "leading zeroes must be preserved");
  assert.equal(item.applicantSector, "Зграда (затворено)");
  assert.equal(item.applicantWing, "1");
  assert.equal(item.offlineCreatedAt, offlineCreatedAt);
  assert.equal(item.rightToRequest, "yes");
  assert.equal(item.reportOrSanction, "no");
  assert.equal(item.activeBan, "unknown");
  assert.equal(item.oneTimeVisit, true);
  assert.equal(item.lastOneTimeVisit, "2026-11-20");

  const byId = await send(store,
    "/api/requests?q=000123456&sourceRole=closed_unit",
    { cookie: directorCookie });
  assert.equal(byId.status, 200);
  assert.equal((await byId.json()).requests.length, 1, "ID search should find the request");

  const byName = await send(store,
    "/api/requests?q=test%20applicant&sourceRole=closed_unit",
    { cookie: directorCookie });
  assert.equal((await byName.json()).requests.length, 1, "name search should be case-insensitive");

  const wrongGroup = await send(store,
    "/api/requests?q=test%20applicant&sourceRole=open_unit",
    { cookie: directorCookie });
  assert.equal((await wrongGroup.json()).requests.length, 0, "group filter should exclude other units");

  const invalidGroup = await send(store,
    "/api/requests?sourceRole=not-a-role",
    { cookie: directorCookie });
  assert.equal(invalidGroup.status, 400);

  const approved = await send(store, `/api/requests/${submittedBody.id}/decision`, {
    method: "POST",
    cookie: directorCookie,
    body: { decision: "approve", note: "Одобрено" },
  });
  assert.equal(approved.status, 200, await approved.text());
  const rejected = await send(store, `/api/requests/${rejectedBody.id}/decision`, {
    method: "POST",
    cookie: directorCookie,
    body: { decision: "reject", note: "Одбиено" },
  });
  assert.equal(rejected.status, 200, await rejected.text());

  assert.deepEqual((await notices(directorCookie,initialNotifications.cursor)).events.map(e=>e.kind),["new_request","new_request"]);
  const decisionNotices = await notices(staffCookie);
  assert.deepEqual(decisionNotices.events.map(e=>e.kind),["approved","rejected"]);
  assert.deepEqual((await notices(staffCookie,decisionNotices.cursor)).events,[]);
  assert.deepEqual((await notices(peerCookie)).events,[]);
  assert.deepEqual((await notices(gateCookie)).events,[]);
  assert.ok(decisionNotices.events.every(e=>Object.keys(e).sort().join(",")==="createdAt,id,kind"));
  const statusResponse = await send(store, "/api/requests", { cookie: peerCookie });
  const sectorStatusRows = (await statusResponse.json()).requests;
  assert.equal(sectorStatusRows.find((request) => request.id === submittedBody.id)?.status, "approved");
  assert.equal(sectorStatusRows.find((request) => request.id === rejectedBody.id)?.status, "rejected");
  assert.equal(sectorStatusRows.find((request) => request.id === peerSubmissionBody.id)?.status, "pending_director",
    "peers can see requests still awaiting approval");
  assert.equal(sectorStatusRows.find((request) => request.id === submittedBody.id)?.canForward, false,
    "sector peers can review approved requests without gaining the sender's forwarding control");
  assert.equal(sectorStatusRows.find((request) => request.id === peerSubmissionBody.id)?.canForward, false,
    "pending requests cannot be forwarded");

  for (const [role, cookie] of [["main_gate", gateCookie], ["visitation", visitationCookie]]) {
    const allApproved = await send(store, "/api/requests", { cookie });
    assert.equal(allApproved.status, 200);
    const visible = (await allApproved.json()).requests;
    assert.equal(visible.length, 1, `${role} sees only director-approved requests`);
    assert.equal(visible[0].applicantId, "000123456");
    const byIdAndGroup = await send(store,
      "/api/requests?q=000123456&sourceRole=closed_unit", { cookie });
    assert.equal((await byIdAndGroup.json()).requests.length, 1,
      `${role} can search approved requests by ID and source group`);
    const rejectedSearch = await send(store,
      "/api/requests?q=009999&sourceRole=closed_unit", { cookie });
    assert.equal((await rejectedSearch.json()).requests.length, 0,
      `${role} cannot see rejected requests`);
  }

  const beforeForward = await send(store, `/api/requests/${submittedBody.id}/realize`, { method: "POST", cookie: gateCookie, body: {} });
  assert.equal(beforeForward.status, 409, "Director approval alone is insufficient");
  const wrongRecipient = await send(store, `/api/requests/${submittedBody.id}/forward`, {
    method: "POST", cookie: staffCookie, body: { recipients: ["visitation"] },
  });
  assert.equal(wrongRecipient.status, 403);
  const forwarded = await send(store, `/api/requests/${submittedBody.id}/forward`, {
    method: "POST",
    cookie: staffCookie,
    body: { recipients: ["main_gate"] },
  });
  assert.equal(forwarded.status, 200, await forwarded.text());
  assert.deepEqual((await notices(gateCookie)).events.map(e=>e.kind),["forwarded"]);
  assert.deepEqual((await notices(visitationCookie)).events,[]);
  for (const [role, cookie] of [["main_gate", gateCookie], ["visitation", visitationCookie]]) {
    const afterForward = await send(store, "/api/requests?q=test%20applicant", { cookie });
    assert.equal((await afterForward.json()).requests.length, 1,
      `${role} continues to see it after forwarding`);
  }

  // Director's search includes every status; observers see all departments
  // but cannot change data or connect to chats and visits.
  const directorHistory = (await (await send(store, "/api/requests", { cookie: directorCookie })).json()).requests;
  assert.equal(directorHistory.length, 3);
  assert.ok(directorHistory.some(row => row.status === "rejected"));
  assert.ok(directorHistory.some(row => row.status === "forwarded" && row.decidedAt));
  const noOldRows = await send(store, "/api/requests?to=2000-01-01", { cookie: directorCookie });
  assert.equal((await noOldRows.json()).requests.length, 0);
  assert.equal((await send(store, "/api/requests?from=2026-02-30", { cookie: directorCookie })).status, 400);
  let observers = [];
  for (const observerRole of ["prison_police", "resocialization"]) {
    const cookie = await createAndLogin(observerRole, observerRole, observerRole, "simulation-observer-password");
    observers.push(cookie);
    const items = (await (await send(store, "/api/requests", { cookie })).json()).requests;
    assert.equal(items.length, 3);
    assert.equal(items.every(row => !row.canRealize && !row.canForward), true);
    for (const [path, method] of [
      ["/api/requests","POST"], ["/api/visits","GET"], ["/api/visits","POST"],
      ["/api/visit-bookings","GET"], ["/api/chat/conversations","GET"],
      ["/api/chat/live","GET"], ["/api/visits/live","GET"], ["/api/request-analytics","GET"],
      ["/api/users","GET"], [`/api/requests/${submittedBody.id}/decision`,"POST"],
      [`/api/requests/${submittedBody.id}/realize`,"POST"],
      [`/api/requests/${submittedBody.id}/forward`,"POST"],
    ]) {
      const response = await send(store, path, { cookie, method, ...(method === "POST" ? { body: {} } : {}) });
      assert.equal(response.status, 403, observerRole + " " + path);
    }
    const own = (await (await send(store, "/api/profile", { cookie })).json()).profile;
    assert.equal(own.stats.total, 0);
  }
  const profile = (await (await send(store, "/api/profile", { cookie: staffCookie })).json()).profile;
  assert.equal(profile.stats.total, 2);
  assert.equal(profile.stats.approved, 1);
  assert.equal(profile.stats.rejected, 1);
  assert.equal(profile.stats.pending, 0);
  const peerProfile = (await (await send(store, "/api/profile", { cookie: peerCookie })).json()).profile;
  assert.equal(peerProfile.stats.pending, 1);
  assert.equal((await send(store, "/api/request-analytics", { cookie: staffCookie })).status, 403);
  const analytics = (await (await send(store, "/api/request-analytics", { cookie: directorCookie })).json()).users;
  assert.ok(analytics.some(user => user.username === "caseworker" && user.stats.awaitingRealization === 1));
  assert.ok(analytics.some(user => user.username === "caseworker.two" && user.stats.pending === 1));
  assert.equal(analytics.some(user => "password_hash" in user), false);
  const realizedPath = `/api/requests/${submittedBody.id}/realize`;
  const doRealize = (cookie, path = realizedPath) => send(store, path, { cookie, method: "POST", body: {} });
  assert.equal((await doRealize(visitationCookie)).status, 403, "Non-recipient cannot realize forwarded request");
  assert.equal((await doRealize(staffCookie)).status, 403);
  assert.equal((await doRealize(visitationCookie, `/api/requests/${peerSubmissionBody.id}/realize`)).status, 409);
  const confirmation = await (await doRealize(gateCookie)).json();
  assert.ok(confirmation.realizedAt && confirmation.confirmedAt);
  const repeated = await (await doRealize(gateCookie)).json();
  assert.equal(repeated.confirmedAt, confirmation.confirmedAt);
  for (const cookie of [staffCookie, peerCookie, directorCookie, gateCookie, visitationCookie, ...observers]) {
    const visible = (await (await send(store, "/api/requests?q=000123456", { cookie })).json()).requests[0];
    assert.equal(visible.realizedAt, confirmation.realizedAt);
    assert.equal(visible.realizations.length, 1);
    assert.equal(visible.realizations[0].actorName, "Main Gate");
    assert.deepEqual(visible.requestHistory.map(e=>e.action), ["submit-request", "approved", "forward-request", "realize-request:main_gate"]);
    assert.equal(visible.requestHistory[1].actorName, "Director");
    assert.equal(visible.requestHistory[2].details.recipients[0], "main_gate");
  }
  assert.equal((await (await send(store, "/api/profile", { cookie: staffCookie })).json()).profile.stats.realized, 1);
  // Item entry is independent from visits: only visitation can act, after manual forwarding.
  const peerPath = `/api/requests/${peerSubmissionBody.id}`;
  assert.equal((await send(store, peerPath + "/decision", { cookie: directorCookie, method: "POST", body: { decision: "approve" } })).status, 200);
  assert.equal((await doRealize(visitationCookie, peerPath + "/realize")).status, 409);
  assert.equal((await send(store, peerPath + "/forward", { cookie: peerCookie, method: "POST", body: { recipients: ["main_gate", "visitation"] } })).status, 403);
  assert.equal((await send(store, peerPath + "/forward", { cookie: peerCookie, method: "POST", body: { recipients: ["visitation"] } })).status, 200);
  assert.equal((await doRealize(gateCookie, peerPath + "/realize")).status, 403);
  const second = await (await doRealize(visitationCookie, peerPath + "/realize")).json();
  assert.ok(second.realizedAt);
  const itemRow = (await (await send(store, "/api/requests?q=007777", { cookie: directorCookie })).json()).requests[0];
  assert.equal(itemRow.itemName, "Test item");
  assert.equal(itemRow.itemQuantity, 2);
  assert.equal((await (await send(store, "/api/profile", { cookie: peerCookie })).json()).profile.stats.realized, 1);
  // Other approved requests can be sent to BOTH services, but neither can act.
  const otherPayload = { ...payload, applicantId: "12345", purpose: "other", oneTimeVisit: false,
    noPreviousOneTimeVisit: false, lastOneTimeVisit: null };
  for (const forged of [{ purpose: undefined }, { purpose: "item_entry" }, { purpose: "item_entry", itemName: "Test", itemQuantity: 0 },
    { purpose: "item_entry", itemName: "Test", itemQuantity: 1.5 }, { purpose: "item_entry", itemName: "Test", itemQuantity: "2" },
    { purpose: "other", oneTimeVisit: true }, { purpose: "other", itemName: "Test", itemQuantity: 2 }]) {
    assert.equal((await send(store, "/api/requests", { cookie: staffCookie, method: "POST", body: { ...otherPayload, ...forged } })).status, 400);
  }
  const other = await send(store, "/api/requests", { cookie: staffCookie, method: "POST", body: otherPayload });
  assert.equal(other.status, 201);
  const otherId = (await other.json()).id, otherPath = `/api/requests/${otherId}`;
  assert.equal((await send(store, otherPath + "/decision", { cookie: directorCookie, method: "POST", body: { decision: "approve" } })).status, 200);
  assert.equal((await send(store, otherPath + "/forward", { cookie: staffCookie, method: "POST", body: { recipients: ["main_gate","visitation"] } })).status, 200);
  for (const cookie of [gateCookie, visitationCookie]) {
    const row = (await (await send(store, "/api/requests?q=12345", { cookie })).json()).requests.find(r => r.id === otherId);
    assert.ok(row); assert.equal(row.canRealize, false);
    assert.equal((await doRealize(cookie, otherPath + "/realize")).status, 403);
    assert.equal((await send(store, otherPath + "/decision", { cookie, method: "POST", body: { decision: "approve" } })).status, 403);
  }
  assert.equal((await (await send(store, "/api/profile", { cookie: staffCookie })).json()).profile.stats.awaitingRealization, 0);
  assert.equal((await send(store, `/api/requests/${rejectedBody.id}/forward`, { cookie: staffCookie, method: "POST", body: { recipients: ["main_gate"] } })).status, 409);
  // Legacy ambiguous data remains readable and inactive until director classifies it.
  const legacy = crypto.randomUUID(), old = new Date(Date.now() - 400*86400000).toISOString();
  store.sql.exec("INSERT INTO requests(id,request_number,created_by,title,body,status,created_at,updated_at,recipient_roles,forwarded_at) SELECT ?,?,created_by,'Legacy','Unclassified old request','forwarded',?,?,?,? FROM requests WHERE id=?",
    legacy, "EP-LEGACY", old, old, JSON.stringify(["main_gate"]), old, submittedBody.id);
  const oldPath = `/api/requests/${legacy}`;
  assert.equal((await doRealize(gateCookie, oldPath + "/realize")).status, 403);
  assert.equal((await send(store, oldPath + "/classification", { cookie: staffCookie, method: "POST", body: { purpose: "item_entry", itemName:"Test", itemQuantity:1 } })).status, 403);
  assert.equal((await send(store, oldPath + "/classification", { cookie: directorCookie, method: "POST", body: { purpose: "item_entry", itemName:"Test", itemQuantity:1 } })).status, 200);
  const classified = (await (await send(store, "/api/requests?q=EP-LEGACY", { cookie: directorCookie })).json()).requests[0];
  assert.equal(classified.status, "approved");
  assert.equal(classified.requestHistory[0].details.requiresNewForward, true);
  assert.equal(classified.requestHistory[0].details.previousForwardedAt, old);
  assert.equal((await doRealize(visitationCookie, oldPath + "/realize")).status, 409);
  assert.equal((await send(store, oldPath + "/forward", { cookie: staffCookie, method: "POST", body: { recipients: ["visitation"] } })).status, 200);
  assert.equal((await doRealize(visitationCookie, oldPath + "/realize")).status, 200);
  await store.alarm();
  assert.ok((await (await send(store, "/api/requests?q=EP-LEGACY", { cookie: directorCookie })).json()).requests[0].requestHistory.length === 3);

  const invalidVisit = await send(store, "/api/requests", {
    method: "POST",
    cookie: staffCookie,
    body: { ...payload, applicantId: "123", oneTimeVisit: true, noPreviousOneTimeVisit: false, lastOneTimeVisit: null },
  });
  assert.equal(invalidVisit.status, 400, await invalidVisit.text());

  const invalidOther = await send(store, "/api/requests", {
    method: "POST",
    cookie: staffCookie,
    body: { ...payload, applicantId: "123", requestType: "other", otherRequestType: "" },
  });
  assert.equal(invalidOther.status, 400, await invalidOther.text());
});

test("female unit, clinic, social service and admission unit have source-unit request permissions", async () => {
  const store = makeStore();
  const adminCookie = await loginAsNgad(store);

  async function createLogin(username, displayName, role) {
    const password = "simulation-role-password-" + username;
    const created = await send(store, "/api/users", {
      method: "POST", cookie: adminCookie,
      body: { username, displayName, role, password },
    });
    const account = await created.json();
    assert.equal(created.status, 201, `${role}: ${JSON.stringify(account)}`);
    assert.equal(account.role, role);
    const loggedIn = await send(store, "/api/login", {
      method: "POST", body: { username, password },
    });
    assert.equal(loggedIn.status, 200, `${role} login: ${await loggedIn.text()}`);
    const sid = /sid=([a-f0-9]{64})/i.exec(loggedIn.headers.get("set-cookie") || "")?.[1];
    assert.ok(sid, `${role} login must return a session`);
    return { id: account.id, cookie: "sid=" + sid };
  }

  const director = await createLogin("director.new-units", "Director", "director");
  const gate = await createLogin("gate.new-units", "Main Gate", "main_gate");
  const visitation = await createLogin("visit.new-units", "Visitation", "visitation");
  const newSourceUnits = [
    { role: "female_unit", username: "female.unit", label: "Женско одделение", recipient: "visitation" },
    { role: "internal_clinic", username: "internal.clinic", label: "Интерна амбуланта", recipient: "main_gate" },
    { role: "social_service", username: "social.service", label: "Социјална служба", recipient: "main_gate" },
    { role: "admission_unit", username: "admission.unit", label: "Приемно одделение", recipient: "visitation" },
  ];
  const payload = {
    requestType: "molba", otherRequestType: "", applicantName: "Applicant Test",
    applicantId: "100200300", applicantWing: "Крило А", rightToRequest: "yes",
    reportOrSanction: "no", activeBan: "no", oneTimeVisit: false,
    noPreviousOneTimeVisit: false, lastOneTimeVisit: "",
    body: "Симулирано барање за проверка на дозволите на новите одделенија.",
  };
  const approvedIds = [];

  for (const [index, unit] of newSourceUnits.entries()) {
    const source = await createLogin(unit.username, unit.label, unit.role);
    const submitted = await send(store, "/api/requests", {
      method: "POST", cookie: source.cookie,
      body: { ...payload, applicantId: `10020030${index}`, purpose: unit.recipient === "main_gate" ? "one_time_visit" : "item_entry", oneTimeVisit: unit.recipient === "main_gate", noPreviousOneTimeVisit: unit.recipient === "main_gate", itemName: unit.recipient === "visitation" ? "Test item" : "", itemQuantity: unit.recipient === "visitation" ? 3 : null },
    });
    const createdRequest = await submitted.json();
    assert.equal(submitted.status, 201, `${unit.role} must be able to submit: ${JSON.stringify(createdRequest)}`);
    approvedIds.push({ ...unit, id: createdRequest.id, cookie: source.cookie });
  }

  const directorList = await send(store, "/api/requests", { cookie: director.cookie });
  const directorRequests = (await directorList.json()).requests;
  for (const item of approvedIds) {
    const visible = directorRequests.find((request) => request.id === item.id);
    assert.ok(visible, `director can review ${item.role} requests`);
    assert.equal(visible.createdByRole, item.label);
    const scoped = (await (await send(store, "/api/requests", { cookie: item.cookie })).json()).requests;
    assert.deepEqual(scoped.map(row => row.id), [item.id]);
    const filtered = (await (await send(store, "/api/requests?sourceRole=" + item.role, { cookie: director.cookie })).json()).requests;
    assert.deepEqual(filtered.map(row => row.id), [item.id]);
    const decided = await send(store, `/api/requests/${item.id}/decision`, {
      method: "POST", cookie: director.cookie, body: { decision: "approve", note: "Одобрено" },
    });
    assert.equal(decided.status, 200, await decided.text());
    const forwarded = await send(store, `/api/requests/${item.id}/forward`, {
      method: "POST", cookie: item.cookie, body: { recipients: [item.recipient] },
    });
    assert.equal(forwarded.status, 200, `${item.role} can forward approved requests: ${await forwarded.text()}`);
  }

  for (const [role, cookie] of [["main_gate", gate.cookie], ["visitation", visitation.cookie]]) {
    const response = await send(store, "/api/requests", { cookie });
    assert.equal(response.status, 200);
    const visible = (await response.json()).requests;
    assert.equal(visible.length, newSourceUnits.length, `${role} can see approved and forwarded requests from every source unit`);
    assert.deepEqual(new Set(visible.map((request) => request.createdByRole)),
      new Set(newSourceUnits.map((unit) => unit.label)));
  }
  const social = approvedIds.find(item => item.role === "social_service");
  const old = new Date(Date.now() - 400 * 86400000).toISOString();
  await send(store, `/api/requests/${social.id}/realize`, {
    method: "POST", cookie: gate.cookie, body: {},
  });
  store.sql.exec("UPDATE requests SET created_at=?, updated_at=?, decided_at=?, forwarded_at=?, realized_at=? WHERE id=?", old, old, old, old, old, social.id);
  store.sql.exec("UPDATE request_realizations SET realized_at=? WHERE request_id=?", old, social.id);
  await store.alarm();
  const profile = await (await send(store, "/api/profile", { cookie: social.cookie })).json();
  assert.equal(profile.retentionDays, null);
  assert.equal(profile.profile.stats.total, 1);
  assert.equal(profile.profile.stats.realized, 1);
  const analytics = await (await send(store, "/api/request-analytics", { cookie: director.cookie })).json();
  assert.equal(analytics.requestRetention, "permanent");
  assert.equal(analytics.users.find(user => user.role === "social_service").stats.realized, 1);
  const archived = (await (await send(store, "/api/requests?sourceRole=social_service", { cookie: director.cookie })).json()).requests[0];
  assert.equal(archived.realizations[0].realizedAt, old);
});

test("duplicate usernames return HTTP 409 and do not escape the Worker error handler", async () => {
  const store = makeStore();
  const cookie = await loginAsNgad(store);
  const payload = {
    displayName: "simulation user",
    username: "same.user",
    role: "closed_unit",
    password: "simulation-user-password-123",
  };

  const first = await send(store, "/api/users", { method: "POST", cookie, body: payload });
  assert.equal(first.status, 201, await first.text());

  const duplicate = await send(store, "/api/users", { method: "POST", cookie, body: payload });
  const result = await duplicate.json();
  assert.equal(duplicate.status, 409, JSON.stringify(result));
  assert.match(result.error, /веќе постои/i);
});

test("visit bookings reserve sixteen tables per group and support shared edits", async () => {
  const store = makeStore();
  const cookie = await loginAsNgad(store);
  const nextDay = (weekday) => {
    const date = new Date(Date.now() + 2 * 86400000);
    while (date.getUTCDay() !== weekday) date.setUTCDate(date.getUTCDate() + 1);
    return date.toISOString().slice(0, 10);
  };
  const saturday = nextDay(6);
  const sunday = new Date(Date.parse(saturday + "T00:00:00Z") + 86400000).toISOString().slice(0, 10);
  const tuesday = nextDay(2);
  const payload = {
    date: saturday,
    groupNumber: 2,
    bookingName: "Test Visitor",
    bookingIdNumber: "000123456",
    visitedPersonName: "Person Visited",
    sector: "Sector A",
    wing: "Wing 2",
    oneTimeVisit: true,
  };

  const first = await send(store, "/api/visit-bookings", { method: "POST", cookie, body: payload });
  const firstBody = await first.json();
  assert.equal(first.status, 201, JSON.stringify(firstBody));
  assert.equal(firstBody.booking.tableNumber, 1);
  assert.equal(firstBody.booking.bookingIdNumber, "000123456");
  assert.equal(firstBody.booking.sector, "Sector A");
  assert.equal(firstBody.booking.wing, "Wing 2");
  assert.equal(firstBody.booking.oneTimeVisit, true);

  assert.equal(firstBody.booking.createdBy, "NGAD");
  const staffCreated = await send(store, "/api/users", { method: "POST", cookie, body: {
    username: "visit.staff", displayName: "Visit Staff", role: "visitation", password: "simulation-visit-password-123",
  } });
  assert.equal(staffCreated.status, 201);
  const staffLogin = await send(store, "/api/login", { method: "POST", body: {
    username: "visit.staff", password: "simulation-visit-password-123",
  } });
  const staffCookie = /sid=[a-f0-9]{64}/.exec(staffLogin.headers.get("set-cookie") || "")?.[0];
  assert.ok(staffCookie);
  const edited = await send(store, "/api/visit-bookings", {
    method: "POST",
    cookie: staffCookie,
    body: { ...payload, id: firstBody.booking.id, bookingName: "Edited Visitor", oneTimeVisit: false },
  });
  const editedBody = await edited.json();
  assert.equal(edited.status, 200, JSON.stringify(editedBody));
  assert.equal(editedBody.booking.tableNumber, 1);
  assert.equal(editedBody.booking.bookingName, "Edited Visitor");
  assert.equal(editedBody.booking.oneTimeVisit, false);
  assert.equal(editedBody.booking.createdBy, "NGAD");
  assert.equal(editedBody.booking.updatedBy, "Visit Staff");

  const invalidWeekdayGroup = await send(store, "/api/visit-bookings", {
    method: "POST", cookie, body: { ...payload, date: tuesday, groupNumber: 2 },
  });
  assert.equal(invalidWeekdayGroup.status, 400);

  const pastDate = new Date(Date.now() - 2 * 86400000).toISOString().slice(0, 10);
  const pastBooking = await send(store, "/api/visit-bookings", {
    method: "POST", cookie, body: { ...payload, date: pastDate },
  });
  assert.equal(pastBooking.status, 400);

  const weekendGroup3 = { ...payload, date: sunday, groupNumber: 3, oneTimeVisit: false };
  for (let table = 1; table <= 16; table += 1) {
    const response = await send(store, "/api/visit-bookings", { method: "POST", cookie, body: weekendGroup3 });
    const result = await response.json();
    assert.equal(response.status, 201, JSON.stringify(result));
    const { booking } = result;
    assert.equal(booking.tableNumber, table);
  }
  const full = await send(store, "/api/visit-bookings", { method: "POST", cookie, body: weekendGroup3 });
  assert.equal(full.status, 409);
  assert.match((await full.json()).error, /16 маси/);

  const listed = await send(store, `/api/visit-bookings?from=${saturday}&to=${sunday}`, { cookie });
  const bookings = (await listed.json()).bookings;
  assert.equal(bookings.length, 17);
  assert.equal(bookings[0].sector, "Sector A");
  assert.equal(bookings[0].wing, "Wing 2");
  assert.equal(bookings[0].createdBy, "NGAD");
  assert.equal(bookings[0].updatedBy, "Visit Staff");

  const deleted = await send(store, "/api/visit-bookings/" + firstBody.booking.id, { method: "DELETE", cookie, body: {} });
  assert.equal(deleted.status, 200);
  const afterDelete = await send(store, `/api/visit-bookings?from=${saturday}&to=${saturday}`, { cookie });
  assert.equal((await afterDelete.json()).bookings.length, 0);
});


test("all signed-in users can create direct chats and join, leave, and delete group chats", async () => {
  const store = makeStore();
  const adminCookie = await loginAsNgad(store);

  async function createLogin(username, displayName) {
    const password = "simulation-chat-password-" + username;
    const created = await send(store, "/api/users", {
      method: "POST",
      cookie: adminCookie,
      body: { username, displayName, role: "closed_unit", password },
    });
    const createdBody = await created.json();
    assert.equal(created.status, 201, JSON.stringify(createdBody));
    const login = await send(store, "/api/login", {
      method: "POST",
      body: { username, password },
    });
    assert.equal(login.status, 200, await login.text());
    const sid = /sid=([a-f0-9]{64})/i.exec(login.headers.get("set-cookie") || "")?.[1];
    assert.ok(sid);
    return { cookie: "sid=" + sid, id: createdBody.id };
  }

  const alice = await createLogin("chat.alice", "Alice Test");
  const bob = await createLogin("chat.bob", "Bob Test");
  const carol = await createLogin("chat.carol", "Carol Test");
  const dave = await createLogin("chat.dave", "Dave Test");

  const createdGroup = await send(store, "/api/chat/conversations", {
    method: "POST", cookie: bob.cookie, body: { type: "group", title: "Смена" },
  });
  const group = await createdGroup.json();
  assert.equal(createdGroup.status, 201, JSON.stringify(group));

  const directory = await send(store, "/api/chat/conversations", { cookie: alice.cookie });
  const publicGroup = (await directory.json()).conversations.find((item) => item.id === group.id);
  assert.equal(publicGroup.joined, 0);
  assert.equal(publicGroup.lastMessage, "", "non-members must not see group message previews");

  const joined = await send(store, "/api/chat/conversations/" + group.id + "/join", {
    method: "POST", cookie: alice.cookie, body: {},
  });
  assert.equal(joined.status, 200);

  const membersBefore = await send(store, "/api/chat/conversations/" + group.id + "/members", { cookie: bob.cookie });
  assert.equal(membersBefore.status, 200);
  const memberListBefore = await membersBefore.json();
  assert.equal(memberListBefore.canManage, true);
  assert.equal(memberListBefore.members.length, 2);
  assert.ok(memberListBefore.members.some((member) => member.id === alice.id));

  const added = await send(store, "/api/chat/conversations/" + group.id + "/members", {
    method: "POST", cookie: alice.cookie, body: { userIds: [carol.id] },
  });
  const addedBody = await added.json();
  assert.equal(added.status, 200, JSON.stringify(addedBody));
  assert.equal(addedBody.addedCount, 1);
  const membersAfter = await send(store, "/api/chat/conversations/" + group.id + "/members", { cookie: bob.cookie });
  assert.equal((await membersAfter.json()).members.length, 3);

  const forbiddenRemoval = await send(store, "/api/chat/conversations/" + group.id + "/members/" + carol.id, {
    method: "DELETE", cookie: alice.cookie, body: {},
  });
  assert.equal(forbiddenRemoval.status, 403, "a regular member cannot remove someone else");

  const posted = await send(store, "/api/chat/conversations/" + group.id + "/messages", {
    method: "POST", cookie: alice.cookie, body: { body: "Пробна порака во група" },
  });
  assert.equal(posted.status, 201, await posted.text());
  const bobNotices = await (await send(store,"/api/notifications?after=0",{cookie:bob.cookie})).json();
  assert.deepEqual(bobNotices.events.map(e=>e.kind),["chat"]);
  for (const user of [alice,dave]) assert.deepEqual((await (await send(store,"/api/notifications?after=0",{cookie:user.cookie})).json()).events,[]);
  assert.ok(!JSON.stringify(bobNotices).includes("Пробна порака"));
  assert.deepEqual((await (await send(store,"/api/notifications?after="+bobNotices.cursor,{cookie:bob.cookie})).json()).events,[]);

  const forbidden = await send(store, "/api/chat/conversations/" + group.id + "/messages", {
    cookie: dave.cookie,
  });
  assert.equal(forbidden.status, 403, "non-members must not read group messages");

  const bobMessages = await send(store, "/api/chat/conversations/" + group.id + "/messages", {
    cookie: bob.cookie,
  });
  assert.equal((await bobMessages.json()).messages[0].body, "Пробна порака во група");

  const removed = await send(store, "/api/chat/conversations/" + group.id + "/members/" + carol.id, {
    method: "DELETE", cookie: bob.cookie, body: {},
  });
  assert.equal(removed.status, 200, "the group creator can remove a member");
  const carolBlocked = await send(store, "/api/chat/conversations/" + group.id + "/messages", { cookie: carol.cookie });
  assert.equal(carolBlocked.status, 403, "a removed member loses access immediately");

  const directA = await send(store, "/api/chat/conversations", {
    method: "POST", cookie: alice.cookie,
    body: { type: "direct", peerUserId: bob.id },
  });
  const directAResult = await directA.json();
  assert.equal(directA.status, 201, JSON.stringify(directAResult));
  const directB = await send(store, "/api/chat/conversations", {
    method: "POST", cookie: bob.cookie,
    body: { type: "direct", peerUserId: alice.id },
  });
  assert.equal((await directB.json()).id, directAResult.id, "one pair shares one direct conversation");

  const directMessage = await send(store, "/api/chat/conversations/" + directAResult.id + "/messages", {
    method: "POST", cookie: bob.cookie, body: { body: "Приватна директна порака" },
  });
  assert.equal(directMessage.status, 201);
  const directRead = await send(store, "/api/chat/conversations/" + directAResult.id + "/messages", {
    cookie: alice.cookie,
  });
  assert.equal((await directRead.json()).messages[0].body, "Приватна директна порака");

  const left = await send(store, "/api/chat/conversations/" + group.id + "/leave", {
    method: "POST", cookie: alice.cookie, body: {},
  });
  assert.equal(left.status, 200);
  const blockedAfterLeave = await send(store, "/api/chat/conversations/" + group.id + "/messages", {
    cookie: alice.cookie,
  });
  assert.equal(blockedAfterLeave.status, 403);

  const rejoined = await send(store, "/api/chat/conversations/" + group.id + "/join", {
    method: "POST", cookie: alice.cookie, body: {},
  });
  assert.equal(rejoined.status, 200);
  const deleted = await send(store, "/api/chat/conversations/" + group.id, {
    method: "DELETE", cookie: alice.cookie, body: {},
  });
  assert.equal(deleted.status, 200, "any current member can delete a group");
  const afterDelete = await send(store, "/api/chat/conversations", { cookie: bob.cookie });
  assert.equal((await afterDelete.json()).conversations.some((item) => item.id === group.id), false);
});

test("chat attachments round-trip in direct and group chats and remain member-only", async () => {
  const store = makeStore();
  const adminCookie = await loginAsNgad(store);

  async function createLogin(username) {
    const password = "simulation-chat-password-" + username;
    const created = await send(store, "/api/users", {
      method: "POST", cookie: adminCookie,
      body: { username, displayName: username, role: "closed_unit", password },
    });
    const account = await created.json();
    assert.equal(created.status, 201, JSON.stringify(account));
    const loggedIn = await send(store, "/api/login", {
      method: "POST", body: { username, password },
    });
    assert.equal(loggedIn.status, 200, await loggedIn.text());
    const sid = /sid=([a-f0-9]{64})/i.exec(loggedIn.headers.get("set-cookie") || "")?.[1];
    assert.ok(sid);
    return { id: account.id, cookie: "sid=" + sid };
  }

  const alice = await createLogin("attach.alice");
  const bob = await createLogin("attach.bob");
  const outsider = await createLogin("attach.outside");

  const directResponse = await send(store, "/api/chat/conversations", {
    method: "POST", cookie: alice.cookie,
    body: { type: "direct", peerUserId: bob.id },
  });
  const direct = await directResponse.json();
  assert.equal(directResponse.status, 201, JSON.stringify(direct));

  const imageBytes = new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0x01, 0x02]);
  const directUpload = await sendAttachment(
    store,
    `/api/chat/conversations/${direct.id}/attachments`,
    { cookie: alice.cookie, file: new File([imageBytes], "photo.png", { type: "image/png" }), caption: "Опис" },
  );
  const uploaded = await directUpload.json();
  assert.equal(directUpload.status, 201, JSON.stringify(uploaded));
  assert.equal(uploaded.fileName, "photo.png");
  assert.equal(uploaded.fileType, "image/png");
  assert.equal(uploaded.size, imageBytes.length);

  const directRead = await store.fetch(new Request(
    `https://api.test/api/chat/conversations/${direct.id}/attachments/${uploaded.attachmentId}`,
    { headers: { cookie: bob.cookie } },
  ));
  assert.equal(directRead.status, 200);
  assert.equal(directRead.headers.get("content-type"), "image/png");
  assert.deepEqual(new Uint8Array(await directRead.arrayBuffer()), imageBytes);

  const outsiderRead = await store.fetch(new Request(
    `https://api.test/api/chat/conversations/${direct.id}/attachments/${uploaded.attachmentId}`,
    { headers: { cookie: outsider.cookie } },
  ));
  assert.equal(outsiderRead.status, 403, "non-participants cannot download direct-chat files");

  const groupResponse = await send(store, "/api/chat/conversations", {
    method: "POST", cookie: alice.cookie,
    body: { type: "group", title: "Прилози" },
  });
  const group = await groupResponse.json();
  assert.equal(groupResponse.status, 201, JSON.stringify(group));
  const joined = await send(store, `/api/chat/conversations/${group.id}/join`, {
    method: "POST", cookie: bob.cookie, body: {},
  });
  assert.equal(joined.status, 200);

  const groupUpload = await sendAttachment(
    store,
    `/api/chat/conversations/${group.id}/attachments`,
    { cookie: bob.cookie, file: new File(["group attachment"], "note.txt", { type: "text/plain" }) },
  );
  const groupFile = await groupUpload.json();
  assert.equal(groupUpload.status, 201, JSON.stringify(groupFile));
  const groupMessages = await send(store, `/api/chat/conversations/${group.id}/messages`, { cookie: alice.cookie });
  const storedMessage = (await groupMessages.json()).messages[0];
  assert.equal(storedMessage.attachmentId, groupFile.attachmentId);
  assert.equal(storedMessage.attachmentName, "note.txt");
  assert.equal(storedMessage.attachmentSize, "group attachment".length);

  const outsiderUpload = await sendAttachment(
    store,
    `/api/chat/conversations/${group.id}/attachments`,
    { cookie: outsider.cookie, file: new File(["no"], "no.txt", { type: "text/plain" }) },
  );
  assert.equal(outsiderUpload.status, 403, "non-members cannot upload to group chats");
});

test("chat attachment limit accepts exactly 10 MiB and rejects larger or empty files", async () => {
  const store = makeStore();
  const adminCookie = await loginAsNgad(store);
  const password = "simulation-limit-password-123";
  const created = await send(store, "/api/users", {
    method: "POST", cookie: adminCookie,
    body: { username: "attach.limit", displayName: "Limit Test", role: "closed_unit", password },
  });
  const user = await created.json();
  assert.equal(created.status, 201, JSON.stringify(user));
  const login = await send(store, "/api/login", { method: "POST", body: { username: "attach.limit", password } });
  assert.equal(login.status, 200, await login.text());
  const sid = /sid=([a-f0-9]{64})/i.exec(login.headers.get("set-cookie") || "")?.[1];
  assert.ok(sid);
  const cookie = "sid=" + sid;

  const createdDirect = await send(store, "/api/chat/conversations", {
    method: "POST", cookie, body: { type: "direct", peerUserId: "ngad" },
  });
  const conversation = await createdDirect.json();
  assert.equal(createdDirect.status, 201, JSON.stringify(conversation));
  const path = `/api/chat/conversations/${conversation.id}/attachments`;

  const empty = await sendAttachment(store, path, {
    cookie, file: new File([], "empty.txt", { type: "text/plain" }),
  });
  assert.equal(empty.status, 413, "empty attachments are rejected");

  const atLimit = await sendAttachment(store, path, {
    cookie, file: new File([new Uint8Array(10 * 1024 * 1024)], "limit.bin"),
  });
  assert.equal(atLimit.status, 201, await atLimit.text());

  const overLimit = await sendAttachment(store, path, {
    cookie, file: new File([new Uint8Array(10 * 1024 * 1024 + 1)], "too-large.bin"),
  });
  assert.equal(overLimit.status, 413, "attachments larger than 10 MiB are rejected");
});

test("permanent request and realization archive survives maintenance; chat and visits expire after 30 days", async () => {
  const store = makeStore();
  const now = Date.now();
  const iso = (daysAgo) => new Date(now - daysAgo * 86400000).toISOString();

  store.sql.exec(
    "INSERT INTO requests(id,request_number,created_by,title,body,status,created_at,updated_at) VALUES(?,?,?,?,?,?,?,?)",
    "request-old", "EP-OLD", "user-a", "Old request", "Content", "forwarded", iso(31), iso(31),
  );
  store.sql.exec(
    "INSERT INTO requests(id,request_number,created_by,title,body,status,created_at,updated_at) VALUES(?,?,?,?,?,?,?,?)",
    "request-recent", "EP-RECENT", "user-a", "Recent request", "Content", "pending_director", iso(29), iso(29),
  );

  store.sql.exec(
    "INSERT INTO chat_conversations(id,type,title,created_by,created_at,updated_at) VALUES(?,?,?,?,?,?)",
    "group-retained", "group", "Retained group", "user-a", iso(20), iso(2),
  );
  store.sql.exec(
    "INSERT INTO chat_conversations(id,type,title,direct_key,created_by,created_at,updated_at) VALUES(?,?,?,?,?,?,?)",
    "direct-expired", "direct", "", "user-a:user-b", "user-a", iso(35), iso(32),
  );
  store.sql.exec(
    "INSERT INTO chat_messages(id,conversation_id,sender_id,body,created_at,attachment_id,attachment_name,attachment_type,attachment_size) VALUES(?,?,?,?,?,?,?,?,?)",
    "message-expired", "group-retained", "user-a", "Expired", iso(31), "expired-file", "expired.txt", "text/plain", 7,
  );
  await store.ctx.storage.put("chat-attachment:group-retained:expired-file", new TextEncoder().encode("expired"));
  store.sql.exec(
    "INSERT INTO chat_messages(id,conversation_id,sender_id,body,created_at) VALUES(?,?,?,?,?)",
    "message-current", "group-retained", "user-a", "Current", iso(29),
  );
  store.sql.exec(
    "INSERT INTO chat_messages(id,conversation_id,sender_id,body,created_at) VALUES(?,?,?,?,?)",
    "message-direct-expired", "direct-expired", "user-a", "Expired direct", iso(31),
  );

  store.sql.exec("INSERT INTO requests(id,request_number,created_by,title,body,status,created_at,updated_at) VALUES(?,?,?,?,?,?,?,?)",
    "request-pending", "EP-PENDING", "user-a", "Unresolved", "Content", "pending_director", iso(40), iso(40));
  for (const [id, status, realized] of [
    ["request-rejected", "rejected", null], ["request-approved", "approved", null],
    ["request-realized", "forwarded", iso(500)],
  ]) {
    store.sql.exec("INSERT INTO requests(id,request_number,created_by,title,body,status,created_at,updated_at,realized_at) VALUES(?,?,?,?,?,?,?,?,?)",
      id, id, "user-a", "Archive Test", "Retained body", status, iso(730), iso(500), realized);
  }
  store.sql.exec("INSERT INTO request_realizations(request_id,role,actor_id,actor_name,realized_at) VALUES(?,?,?,?,?)",
    "request-realized", "main_gate", "test-gate", "Test Gate", iso(500));
  const visitDate = days => iso(days).slice(0,10);
  for (const [id, date] of [["old-visit", visitDate(32)], ["new-visit", visitDate(2)], ["future-visit", visitDate(-60)]]) {
    store.sql.exec("INSERT INTO visits(id,visit_date,visit_type,updated_by,updated_by_name,updated_at) VALUES(?,?,?,?,?,?)",
      id,date,"free_viewing","ngad","NGAD",iso(35));
    store.sql.exec("INSERT INTO visit_bookings(id,visit_date,group_number,table_number,booking_name,booking_id_number,visited_person_name,created_by,created_by_name,created_at,updated_at) VALUES(?,?,?,?,?,?,?,?,?,?,?)",
      id,date,1,1,"Visit","123","Person","ngad","NGAD",iso(35),iso(35));
  }
  await store.alarm();

  const requestIds = store.sql.exec("SELECT id FROM requests").toArray().map((row) => row.id);
  assert.deepEqual(requestIds.sort(), ["request-approved", "request-old", "request-pending", "request-realized", "request-recent", "request-rejected"]);
  const adminCookie = await loginAsNgad(store);
  const archived = (await (await send(store, "/api/requests?q=Archive%20Test", { cookie: adminCookie })).json()).requests;
  assert.equal(archived.length, 3);
  assert.ok(archived.every(row => row.body === "Retained body"));
  assert.equal(archived.find(row => row.id === "request-realized").realizations[0].actorName, "Test Gate");
  const olderRange = (await (await send(store, "/api/requests?to=" + iso(365).slice(0,10), { cookie: adminCookie })).json()).requests;
  assert.equal(olderRange.length, 3);
  assert.equal((await (await send(store, "/api/health")).json()).requestRetention, "permanent");
  for (const table of ["visits","visit_bookings"]) assert.deepEqual(store.sql.exec("SELECT id FROM " + table + " ORDER BY id").toArray().map(r=>r.id), ["future-visit","new-visit"]);
  const groupMessages = store.sql.exec(
    "SELECT id FROM chat_messages WHERE conversation_id='group-retained'",
  ).toArray().map((row) => row.id);
  assert.deepEqual(groupMessages, ["message-current"]);
  assert.equal(await store.ctx.storage.get("chat-attachment:group-retained:expired-file"), null,
    "the retention alarm must remove expired attachment bytes as well as message metadata");
  const conversations = store.sql.exec("SELECT id FROM chat_conversations").toArray().map((row) => row.id);
  assert.deepEqual(conversations, ["group-retained"], "stale direct conversations are removed while groups remain");
});

test("backup checkpoint uses Skopje civil time and is idempotent", async () => {
  assert.equal(new Date(backupTimeForDay("2026-12-24")).toISOString(), "2026-12-24T16:30:00.000Z");
  assert.equal(new Date(backupTimeForDay("2026-07-24")).toISOString(), "2026-07-24T15:30:00.000Z");
  const store = makeStore();
  const scheduled = Date.parse("2026-12-24T16:30:00Z");
  assert.equal(store.nextMaintenanceTime(scheduled - 10000), scheduled);
  await store.recordDailyBackup(scheduled - 1000);
  await store.recordDailyBackup(scheduled + 1000);
  await store.recordDailyBackup(scheduled + 10000);
  const rows = store.sql.exec("SELECT * FROM backup_checkpoints ORDER BY day").toArray();
  assert.equal(rows.length, 2);
  assert.equal(rows[1].day, "2026-12-24");
  assert.equal(rows[1].scheduled_at, "2026-12-24T16:30:00.000Z");
  assert.ok(rows[1].bookmark);
  const cookie = await loginAsNgad(store);
  const response = await send(store, "/api/system/backup", { cookie });
  assert.equal(response.status, 200);
  const status = await response.json();
  assert.equal(status.latest.day,"2026-12-24");
  assert.equal(status.latest.bookmark,undefined);
});

test("failed daily recovery point prevents destructive retention and schedules a retry", async () => {
  const store = makeStore();
  store.ctx.storage.getBookmarkForTime = async () => { throw new Error("simulated backup failure"); };
  store.sql.exec("INSERT INTO chat_messages(id,conversation_id,sender_id,body,created_at) VALUES(?,?,?,?,?)",
    "old","c","u","old",new Date(Date.now() - 32*86400000).toISOString());
  await assert.rejects(store.alarm(), /simulated backup failure/);
  assert.ok(await store.ctx.storage.getAlarm());
  assert.equal(store.sql.exec("SELECT id FROM chat_messages").toArray().length,1);
});

test("sixteen free viewings are allowed, edits still work when full", async () => {
  const store = makeStore();
  const cookie = await loginAsNgad(store);
  const date = new Date(Date.now()+2*86400000).toISOString().slice(0,10);
  const body = { date, type:"free_viewing", time:"11:00", details:"Simulation" };
  let id;
  for(let i=0;i<16;i++) {
    const response = await send(store,"/api/visits",{method:"POST",cookie,body});
    assert.equal(response.status,201);
    id=(await response.json()).id;
  }
  assert.equal((await send(store,"/api/visits",{method:"POST",cookie,body})).status,400);
  assert.equal((await send(store,"/api/visits",{method:"POST",cookie,body:{...body,id,details:"Edited"}})).status,200);
});

test("expired attachment cannot be downloaded even before maintenance runs", async () => {
  const store = makeStore();
  const now = Date.now();
  store.sql.exec("INSERT INTO chat_members(conversation_id,user_id,joined_at) VALUES(?,?,?)","c","ngad",new Date(now).toISOString());
  store.sql.exec("INSERT INTO chat_messages(id,conversation_id,sender_id,body,created_at,attachment_id,attachment_name,attachment_type,attachment_size) VALUES(?,?,?,?,?,?,?,?,?)",
    "m","c","ngad","old",new Date(now-31*86400000).toISOString(),"file","old.txt","text/plain",3);
  await store.ctx.storage.put("chat-attachment:c:file",new Uint8Array([1,2,3]));
  const cookie=await loginAsNgad(store);
  assert.equal((await send(store,"/api/chat/conversations/c/attachments/file",{cookie})).status,404);
});

test("chat history paginates past 200 messages within 30 days without duplicates", async () => {
  const store = makeStore();
  const cookie = await loginAsNgad(store);
  const now = Date.now();
  const stamp = new Date(now-20*86400000).toISOString();
  store.sql.exec("INSERT INTO chat_members(conversation_id,user_id,joined_at) VALUES(?,?,?)","page","ngad",stamp);
  for (let i=0;i<205;i++) {
    store.sql.exec("INSERT INTO chat_messages(id,conversation_id,sender_id,body,created_at) VALUES(?,?,?,?,?)",
      String(i).padStart(4,"0"),"page","ngad","Simulation",stamp);
  }
  const result = await send(store,"/api/chat/conversations/page/messages",{cookie});
  const first = await result.json();
  assert.equal(first.messages.length,200);
  assert.equal(first.hasMore,true);
  const boundary=first.messages[0];
  const second=await (await send(store,"/api/chat/conversations/page/messages?"+new URLSearchParams({before:boundary.createdAt,beforeId:boundary.id}),{cookie})).json();
  assert.equal(second.messages.length,5);
  assert.equal(second.hasMore,false);
  assert.equal(new Set([...first.messages,...second.messages].map(m=>m.id)).size,205);
});

test("legacy migration preserves archived requests and gate confirmation times without guessing item entry", () => {
  const old = makeStore();
  const timestamp = "2025-07-01T10:00:00.000Z";
  const confirmed = "2025-07-02T11:15:00.000Z";
  old.sql.exec("ALTER TABLE requests DROP COLUMN purpose");
  old.sql.exec("ALTER TABLE requests DROP COLUMN item_name");
  old.sql.exec("ALTER TABLE requests DROP COLUMN item_quantity");
  for (const [id, purposeFlag, recipients, body] of [
    ["old-visit", 1, '["main_gate","visitation"]', "Recorded visit"],
    ["old-unknown", 0, '["visitation"]', "Item mentioned in old text"],
  ]) {
    old.sql.exec("INSERT INTO requests(id,request_number,created_by,title,body,status,created_at,updated_at,one_time_visit,recipient_roles,forwarded_at) VALUES(?,?,?,?,?,?,?,?,?,?,?)",
      id,id,"sender","Archive",body,"forwarded",timestamp,timestamp,purposeFlag,recipients,timestamp);
  }
  old.sql.exec("INSERT INTO request_realizations(request_id,role,actor_id,actor_name,realized_at) VALUES(?,?,?,?,?)",
    "old-visit","main_gate","gate","Gate officer",confirmed);
  const migrated = new EPodnesociStore(old.ctx,old.env);
  const rows = migrated.sql.exec("SELECT id,purpose,created_at,realized_at,item_quantity,body FROM requests ORDER BY id").toArray();
  assert.equal(rows.length,2);
  assert.equal(rows[0].purpose,"legacy");
  assert.equal(rows[0].body,"Item mentioned in old text");
  assert.equal(rows[0].realized_at,null);
  assert.equal(rows[1].purpose,"one_time_visit");
  assert.equal(rows[1].created_at,timestamp);
  assert.equal(rows[1].realized_at,confirmed);
  assert.equal(rows[1].item_quantity,null);
  new EPodnesociStore(old.ctx,old.env);
  assert.equal(migrated.sql.exec("SELECT COUNT(*) AS total FROM requests").toArray()[0].total,2);
  assert.equal(migrated.sql.exec("SELECT realized_at FROM request_realizations WHERE request_id='old-visit'").toArray()[0].realized_at,confirmed);
});

test("notification cursor pages without duplicates and excludes expired events", async () => {
  const store=makeStore(), cookie=await loginAsNgad(store);
  const now=new Date().toISOString(), old=new Date(Date.now()-31*86400000).toISOString();
  store.notifyEvent({id:"other"},"role","admin","new_request",old);
  for(let i=0;i<205;i++) store.notifyEvent({id:"other"},"role","admin","new_request",now);
  store.notifyEvent({id:"other"},"role","main_gate","forwarded",now);
  let cursor=0, seen=[];
  for(let i=0;i<3;i++){
    const page=await (await send(store,"/api/notifications?after="+cursor,{cookie})).json();
    seen.push(...page.events.map(e=>e.id)); cursor=page.cursor;
    assert.equal(page.hasMore,i<2);
  }
  assert.equal(seen.length,205);
  assert.equal(new Set(seen).size,205);
  assert.equal((await (await send(store,"/api/notifications?after="+cursor,{cookie})).json()).events.length,0);
  await store.alarm();
  assert.equal(store.sql.exec("SELECT COUNT(*) AS count FROM notification_events WHERE created_at=?",old).toArray()[0].count,0);
});
