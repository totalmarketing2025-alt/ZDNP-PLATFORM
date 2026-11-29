import assert from "node:assert/strict";
import test from "node:test";
import { DatabaseSync } from "node:sqlite";
import { EPodnesociStore, PBKDF2_ITERATIONS } from "../src/worker.js";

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
  const ctx = {
    storage: { sql },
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

  const payload = {
    requestType: "molba",
    otherRequestType: "",
    applicantName: "Test Applicant",
    applicantId: "000123456",
    applicantWing: "Крило А",
    rightToRequest: "yes",
    reportOrSanction: "no",
    activeBan: "unknown",
    oneTimeVisit: true,
    noPreviousOneTimeVisit: false,
    lastOneTimeVisit: "2026-11-20",
    body: "Ова е доволно долго образложение за симулацискиот тест.",
  };
  const submitted = await send(store, "/api/requests", {
    method: "POST",
    cookie: staffCookie,
    body: payload,
  });
  const submittedBody = await submitted.json();
  assert.equal(submitted.status, 201, JSON.stringify(submittedBody));

  const listed = await send(store, "/api/requests", { cookie: directorCookie });
  const item = (await listed.json()).requests.find((request) => request.id === submittedBody.id);
  assert.ok(item, "submitted request must appear in the staff user's list");
  assert.equal(item.requestType, "molba");
  assert.equal(item.applicantId, "000123456", "leading zeroes must be preserved");
  assert.equal(item.applicantWing, "Крило А");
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
