#!/usr/bin/env node
// Execute the live API smoke matrix without touching an existing preview.
import { spawn } from "node:child_process";
import { randomBytes } from "node:crypto";
import { appendFileSync } from "node:fs";
import { mkdtemp, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { buildApp } from "../services/api/dist/app.js";
import { loadConfig } from "../services/api/dist/config.js";

const dir = await mkdtemp(join(tmpdir(), "luxora-api-smoke-"));
const log = join(dir, "server.log");
const admin = join(dir, "admin.txt");
const canaries = join(dir, "canaries.env");
const origin = "http://127.0.0.1:4173";
const secret = () => randomBytes(32).toString("base64url");
const keys = { JWT_SECRET: secret(), ADMIN_TOKEN: secret(), DATA_KEY: secret() };
let app;
try {
  await writeFile(admin, keys.ADMIN_TOKEN, { mode: 0o600 });
  await writeFile(canaries, Object.entries(keys).map(([k, v]) => k + "=" + v).join("\n"), { mode: 0o600 });
  app = await buildApp({
    config: loadConfig({
      NODE_ENV: "production", HOST: "127.0.0.1", CORS_ORIGINS: origin,
      DATABASE_PATH: join(dir, "api.db"), STORAGE_LOCAL_PATH: join(dir, "blobs"),
      UPLOAD_STAGING_PATH: join(dir, "uploads"), JWT_SECRET: keys.JWT_SECRET,
      ADMIN_TOKEN: keys.ADMIN_TOKEN, ACTIVE_DATA_ENCRYPTION_KEY_ID: "main",
      DATA_ENCRYPTION_KEYS: JSON.stringify({ main: keys.DATA_KEY })
    }),
    logger: true,
    logStream: { write: line => appendFileSync(log, line, { mode: 0o600 }) }
  });
  const url = await app.listen({ host: "127.0.0.1", port: 0 });
  const code = await new Promise((resolve, reject) => {
    const child = spawn(process.execPath, [
      fileURLToPath(new URL("./qa-api-smoke.mjs", import.meta.url)),
      "--base-url", url, "--cors-origin", origin, "--expect-admin", "configured",
      "--admin-token-file", admin, "--server-log", log, "--server-env", canaries
    ], { cwd: dir, stdio: "inherit", windowsHide: true, timeout: 180_000 });
    child.once("error", reject);
    child.once("close", resolve);
  });
  process.exitCode = code ?? 1;
} finally {
  try {
    await app?.close();
  } finally {
    await rm(dir, { recursive: true, force: true, maxRetries: 3 });
  }
}
