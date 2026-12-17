// Real SFU, synthetic browser input. Only the local ephemeral API is used.
import assert from "node:assert/strict";
import { randomBytes, randomUUID, createHash, X509Certificate } from "node:crypto";
import { mkdtemp, mkdir, readFile, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { connect } from "node:tls";
import { parseEnv } from "node:util";
import { createRequire } from "node:module";
import { pathToFileURL } from "node:url";
import puppeteer from "puppeteer-core";
import { buildApp } from "../../services/api/dist/app.js";
import { loadConfig } from "../../services/api/dist/config.js";
import { findChromeExecutable, generateDevSecrets, REPO_ROOT, TOOL_ROOT } from "./lib/environment.mjs";

const origin = "http://127.0.0.1:4176";
// On Linux CI the SFU reaches the disposable API via its private Docker bridge.
const host = process.env.GITHUB_ACTIONS === "true" ? "172.31.80.1" : "127.0.0.1";
const api = "http://" + host + ":8080";
const output = join(TOOL_ROOT, "artifacts", "calls");
const webRoot = join(REPO_ROOT, "apps/web");
const { preview } = await import(pathToFileURL(createRequire(join(webRoot, "package.json")).resolve("vite")));
const env = parseEnv(await readFile(join(REPO_ROOT, "data/qa/media-local.env"), "utf8"));
assert.equal(env.CALLS_WEBHOOK_URL, api.replace("127.0.0.1", "host.docker.internal") + "/v1/internal/calls/livekit-webhook");
const secrets = generateDevSecrets();
const password = randomBytes(24).toString("base64url");
const dir = await mkdtemp(join(tmpdir(), "luxora-call-test-"));
let browser, server, app;
let grantRequests = 0;

async function post(path, body, token) {
  const response = await fetch(api + path, {
    method: "POST", redirect: "error", body: JSON.stringify(body),
    headers: { "content-type": "application/json", ...(token && { authorization: "Bearer " + token }) }
  });
  assert.ok(response.ok, path + " HTTP " + response.status);
  return response.json();
}

async function open(account, chat) {
  const page = await (await browser.createBrowserContext()).newPage();
  page.on("request", request => {
    if (new URL(request.url()).pathname.endsWith("/join-grant")) grantRequests++;
  });
  // Observe real capture and release, including attempts before acceptance.
  await page.evaluateOnNewDocument(() => {
    const devices = navigator.mediaDevices;
    if (!devices) return;
    const capture = devices.getUserMedia.bind(devices);
    window.captureAttempts = 0;
    window.capturedTracks = [];
    devices.getUserMedia = async constraints => {
      window.captureAttempts++;
      const stream = await capture(constraints);
      window.capturedTracks.push(...stream.getTracks());
      return stream;
    };
  });
  page.on("response", response => {
    const path = new URL(response.url()).pathname;
    if (path.startsWith("/v1/calls") && response.request().method() === "POST") {
      console.log(account.user.username, path.split("/").at(-1), response.status());
    }
  });
  await page.goto(origin + "/app");
  await page.waitForSelector('[data-testid="auth-username"]');
  await page.type('[data-testid="auth-username"]', account.user.username);
  await page.type('[data-testid="auth-password"]', password);
  await page.click('[data-testid="auth-submit"]');
  const row = '[data-testid="chat-row-' + chat + '"]';
  await page.waitForSelector(row);
  await page.click(row);
  await page.waitForSelector('[data-testid="message-input"]');
  return page;
}

try {
  await mkdir(output, { recursive: true });
  app = await buildApp({ logger: false, config: loadConfig({
    NODE_ENV: "production", HOST: host, PORT: "8080", CORS_ORIGINS: origin,
    DATABASE_PATH: join(dir, "calls.db"), STORAGE_LOCAL_PATH: join(dir, "blobs"),
    UPLOAD_STAGING_PATH: join(dir, "uploads"), JWT_SECRET: secrets.jwtSecret,
    DATA_ENCRYPTION_KEYS: secrets.dataEncryptionKeys, ACTIVE_DATA_ENCRYPTION_KEY_ID: "main",
    CALLS_LIVEKIT_URL: "wss://localhost:7443", CALLS_LIVEKIT_API_KEY: env.LIVEKIT_API_KEY,
    CALLS_LIVEKIT_API_SECRET: env.LIVEKIT_API_SECRET, CALLS_TURN_SHARED_SECRET: env.TURN_SHARED_SECRET,
    CALLS_TURN_URLS: "turn:127.0.0.1:3478?transport=udp"
  }) });
  await app.listen({ host, port: 8080 });
  server = await preview({ root: webRoot, configFile: false, preview: {
    host: "127.0.0.1", port: 4176, strictPort: true,
    proxy: { "/v1": { target: api }, "/v2": { target: api, ws: true } }
  } });
  // Verify Caddy against the supplied local CA, then pin this certificate
  // for this disposable browser only. Never change OS trust or sandbox flags.
  const pin = await new Promise((resolve, reject) => {
    const socket = connect({ host: "127.0.0.1", port: 7443, servername: "localhost" }, () => {
      const cert = new X509Certificate(socket.getPeerCertificate().raw);
      socket.end();
      resolve(createHash("sha256").update(cert.publicKey.export({ type: "spki", format: "der" })).digest("base64"));
    });
    socket.once("error", reject);
  });
  browser = await puppeteer.launch({ executablePath: findChromeExecutable(), headless: true, args: [
    "--use-fake-device-for-media-stream", "--use-fake-ui-for-media-stream",
    "--ignore-certificate-errors-spki-list=" + pin
  ] });
  const [a, b] = await Promise.all(["alice", "bob"].map(username =>
    post("/v1/auth/register", { username: "qa_" + username, displayName: username, password })
  ));
  const { request } = await post("/v1/message-requests", {
    recipientUserId: b.user.id, body: "Media QA", clientNonce: randomUUID()
  }, a.tokens.accessToken);
  const { chat } = await post("/v1/message-requests/" + request.id + "/accept", {}, b.tokens.accessToken);
  const pages = await Promise.all([open(a, chat.id), open(b, chat.id)]);
  const [caller, receiver] = pages;
  await caller.click('[data-testid="call-video"]');
  await receiver.waitForSelector('[data-testid="call-decline"]');
  await receiver.click('[data-testid="call-decline"]');
  await caller.waitForSelector('[data-testid="call-overlay"]', { hidden: true });
  await receiver.waitForSelector('[data-testid="call-incoming-banner"]', { hidden: true });
  assert.equal(grantRequests, 0);
  for (const page of pages) assert.equal(await page.evaluate(() => window.captureAttempts), 0);
  console.log("PASS declined video without grants or device access");
  for (const mode of ["audio", "video"]) {
    console.log("Starting", mode);
    await caller.click('[data-testid="call-' + mode + '"]');
    await receiver.waitForSelector('[data-testid="call-accept"]');
    await receiver.click('[data-testid="call-accept"]');
    await Promise.all(pages.map(async (page, index) => {
      await page.waitForFunction(mode => {
        const audio = document.querySelector('[data-testid="remote-audio"]');
        const video = document.querySelector('[data-testid="remote-video"]');
        return audio && !audio.paused && !audio.muted && audio.currentTime > 0.3 &&
          (mode === "video" ? video && video.videoWidth > 0 && video.currentTime > 0.3 &&
            video.getVideoPlaybackQuality().totalVideoFrames > 2 : !video);
      }, { timeout: 35000 }, mode);
      assert.doesNotMatch(await page.evaluate(() => document.body.innerText), /calls are not connected in this build/i);
      assert.ok(await page.evaluate(() => {
        const card = document.querySelector(".call-card");
        return card.scrollHeight <= card.clientHeight + 1;
      }), "call controls and privacy notice should fit the viewport");
      await page.screenshot({ path: join(output, mode + "-" + index + ".png") });
    }));
    const history = await fetch(api + "/v1/calls?chatId=" + chat.id, {
      headers: { authorization: "Bearer " + a.tokens.accessToken }
    });
    assert.ok((await history.json()).calls.some(c => c.state === "active" && c.mediaMode === mode));
    for (const pressed of [true, false]) {
      await caller.click('[data-testid="call-mute"]');
      await caller.waitForSelector(`[data-testid="call-mute"][aria-pressed="${pressed}"]`);
    }
    await caller.click('[data-testid="call-hangup"]');
    await Promise.all(pages.map(async (p, index) => {
      try {
        await p.waitForSelector('[data-testid="call-overlay"]', { hidden: true, timeout: 12000 });
        await p.waitForFunction(mode =>
          window.capturedTracks.some(track => track.kind === mode) &&
          window.capturedTracks.every(track => track.readyState === "ended"),
        { timeout: 10000 }, mode);
      } catch (error) {
        await p.screenshot({ path: join(output, mode + "-stuck-" + index + ".png") });
        throw error;
      }
    }));
    console.log("PASS", mode, "two-way playback, active server state, hangup");
  }
  await caller.setViewport({ width: 1280, height: 860 });
  await receiver.setViewport({ width: 1280, height: 860 });
  const sent = caller.waitForResponse(r => r.url().endsWith("/messages") && r.request().method() === "POST");
  await caller.type('[data-testid="message-input"]', "Привет из Luxora");
  await caller.click('[data-testid="message-send"]');
  const { message } = await (await sent).json();
  const row = `[data-testid="message-row-${message.id}"]`;
  await receiver.waitForSelector(row);
  await receiver.hover(row);
  await receiver.click(row + " .bubble__action");
  await receiver.waitForSelector(".quick-reactions__emoji");
  await receiver.click(".quick-reactions__emoji");
  await caller.waitForSelector(row + ' .reaction[aria-pressed="false"]');
  await receiver.waitForSelector(row + ' .reaction[aria-pressed="true"]');
  const headers = { authorization: "Bearer " + a.tokens.accessToken };
  const pinUrl = api + "/v1/chats/" + chat.id + "/pins/" + message.id;
  assert.equal((await fetch(pinUrl, { method: "PUT", headers })).status, 200);
  await Promise.all(pages.map(page => page.waitForSelector(row + " .msg-row__pinned")));
  await receiver.screenshot({ path: join(output, "reaction-pin.png") });
  assert.ok(await receiver.$eval(row + " .bubble__time", time => {
    const range = document.createRange();
    range.selectNodeContents(time);
    return range.getClientRects().length === 1;
  }), "timestamp must fit on one line");
  assert.equal((await fetch(pinUrl, { method: "DELETE", headers })).status, 204);
  await Promise.all(pages.map(page => page.waitForSelector(row + " .msg-row__pinned", { hidden: true })));
  console.log("PASS message, per-viewer reaction, pin and unpin");

  await caller.click('[data-testid="profile-menu"]');
  const bio = '[data-testid="profile-edit-bio"]';
  await caller.waitForSelector(bio);
  await caller.type(bio, "Тест связи");
  await caller.click('[data-testid="profile-save"]');
  await caller.waitForSelector(".profile-form__saved");
  const me = await fetch(api + "/v1/me", { headers });
  assert.equal((await me.json()).user.bio, "Тест связи");
  await caller.screenshot({ path: join(output, "profile.png") });
  await caller.type(bio, " офлайн");
  await caller.setOfflineMode(true);
  const failed = caller.waitForRequest(r => r.url().endsWith("/v1/me") && r.method() === "PATCH");
  await caller.click('[data-testid="profile-save"]');
  await failed;
  await caller.waitForSelector('[data-testid="profile-save"]:enabled');
  assert.equal(await caller.$(".profile-form__saved"), null, "failed update must not show saved");
  assert.equal(await caller.$eval(bio, field => field.value), "Тест связи офлайн");
  await caller.setOfflineMode(false);
  await caller.click('[data-testid="profile-save"]');
  await caller.waitForSelector(".profile-form__saved");
  const retried = await fetch(api + "/v1/me", { headers });
  assert.equal((await retried.json()).user.bio, "Тест связи офлайн");
  console.log("PASS profile persisted, offline edit preserved, retry saved");
} finally {
  await browser?.close();
  await server?.close();
  await app?.close();
  await rm(dir, { recursive: true, force: true });
}
