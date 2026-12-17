// Disposable harness keys only. Never read or overwrite preview credentials.
import { randomBytes } from "node:crypto";
import { mkdir, writeFile } from "node:fs/promises";
import { join } from "node:path";
import { REPO_ROOT } from "./lib/environment.mjs";

const dir = join(REPO_ROOT, "data/qa");
const host = process.env.GITHUB_ACTIONS === "true" ? "172.31.80.1" : "host.docker.internal";
const secret = () => randomBytes(32).toString("hex");
await mkdir(dir, { recursive: true, mode: 0o700 });
await writeFile(join(dir, "media-local.env"), [
  "LIVEKIT_API_KEY=lk" + secret().slice(0, 14),
  "LIVEKIT_API_SECRET=" + secret(),
  "TURN_SHARED_SECRET=" + secret(),
  "TURN_RELAY_MIN_PORT=49160",
  "TURN_RELAY_MAX_PORT=49200",
  "CALLS_WEBHOOK_URL=http://" + host + ":8080/v1/internal/calls/livekit-webhook",
  ""
].join("\n"), { flag: "wx", mode: 0o600 });
