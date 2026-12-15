#!/usr/bin/env node
/**
 * Private Mode — monitoring panel.
 *
 * A dependency-free local server that reads what the Gate and Docker already
 * expose and renders it. It holds no credential and can only reach the Gate's
 * read-only status endpoint.
 *
 *   GET  /            the panel
 *   GET  /api/state   gate + sandbox + vault snapshot
 *   GET  /api/events  server-sent events, one Gate event per message
 *   POST /api/kill    kill switch: stop the stack, lock the vault
 *
 * Binds loopback only (PM_UI_BIND / PM_UI_PORT).
 */

"use strict";

const http = require("http");
const fs = require("fs");
const path = require("path");
const { execFile } = require("child_process");

const BIND = process.env.PM_UI_BIND || "127.0.0.1";
const PORT = parseInt(process.env.PM_UI_PORT || "7788", 10);
const ROOT = path.resolve(__dirname, "..");
const STATE_DIR = path.join(ROOT, "state");
const EVENTS_FILE = process.env.PM_EVENTS_FILE || path.join(STATE_DIR, "events.jsonl");
const GATE_STATUS = process.env.PM_GATE_STATUS || "http://172.31.244.1:8080/__pm/status";
const BACKLOG = 300;

/* ------------------------------------------------------------ event buffer */

const buffer = [];
let offset = 0;
let partial = "";
const clients = new Set();

function pushEvent(ev) {
  buffer.push(ev);
  if (buffer.length > BACKLOG * 4) buffer.splice(0, buffer.length - BACKLOG * 4);
  const frame = `data: ${JSON.stringify(ev)}\n\n`;
  for (const c of clients) {
    try {
      c.write(frame);
    } catch {
      clients.delete(c);
    }
  }
}

function ingest() {
  let st;
  try {
    st = fs.statSync(EVENTS_FILE);
  } catch {
    return;
  }
  if (st.size < offset) {
    offset = 0;
    partial = "";
  }
  if (st.size === offset) return;

  const len = st.size - offset;
  const buf = Buffer.alloc(len);
  const fd = fs.openSync(EVENTS_FILE, "r");
  try {
    fs.readSync(fd, buf, 0, len, offset);
  } finally {
    fs.closeSync(fd);
  }
  offset = st.size;

  const text = partial + buf.toString("utf8");
  const lines = text.split("\n");
  partial = lines.pop() || "";
  for (const line of lines) {
    if (!line.trim()) continue;
    try {
      pushEvent(JSON.parse(line));
    } catch {
      /* ignore a torn line */
    }
  }
}

// Seed the backlog so the panel is not empty on load.
function seed() {
  let text = "";
  try {
    text = fs.readFileSync(EVENTS_FILE, "utf8");
  } catch {
    return;
  }
  const lines = text.split("\n").filter((l) => l.trim());
  offset = Buffer.byteLength(text, "utf8");
  partial = "";
  for (const line of lines.slice(-BACKLOG)) {
    try {
      buffer.push(JSON.parse(line));
    } catch {
      /* skip */
    }
  }
}
seed();

try {
  fs.watch(STATE_DIR, { persistent: false }, () => ingest());
} catch {
  /* directory may not exist yet */
}
setInterval(ingest, 1000).unref();

/* --------------------------------------------------------------- snapshots */

function dockerState(name) {
  return new Promise((resolve) => {
    execFile(
      "docker",
      ["inspect", name, "--format", "{{.State.Status}}|{{.State.StartedAt}}"],
      { timeout: 4000 },
      (err, stdout) => {
        if (err) return resolve({ present: false, status: "absent" });
        const [status, started] = String(stdout).trim().split("|");
        resolve({ present: true, status, started_at: started });
      }
    );
  });
}

function vaultState() {
  // The vault counts as open when the sandbox has a gocryptfs mount.
  return new Promise((resolve) => {
    execFile(
      "docker",
      ["exec", "pm-agent", "sh", "-c", "mount | grep -c ' /vault-plain ' || true"],
      { timeout: 4000 },
      (err, stdout) => {
        if (err) return resolve({ status: "unknown" });
        resolve({ status: String(stdout).trim() === "0" ? "locked" : "open" });
      }
    );
  });
}

function gateState() {
  return new Promise((resolve) => {
    const req = http.get(GATE_STATUS, { timeout: 3000 }, (res) => {
      let body = "";
      res.on("data", (c) => (body += c));
      res.on("end", () => {
        try {
          resolve({ reachable: true, ...JSON.parse(body) });
        } catch {
          resolve({ reachable: false, error: "bad status payload" });
        }
      });
    });
    req.on("timeout", () => {
      req.destroy();
      resolve({ reachable: false, error: "timeout" });
    });
    req.on("error", (e) => resolve({ reachable: false, error: e.code || e.message }));
  });
}

/* ------------------------------------------------------------------ server */

const INDEX = path.join(__dirname, "index.html");

const server = http.createServer(async (req, res) => {
  const url = req.url.split("?")[0];

  if (url === "/api/state") {
    const [gate, agent, vault] = await Promise.all([
      gateState(),
      dockerState("pm-agent"),
      vaultState(),
    ]);
    const body = JSON.stringify({
      gate,
      sandbox: agent,
      vault,
      events: buffer.slice(-BACKLOG),
      now: new Date().toISOString(),
    });
    res.writeHead(200, { "content-type": "application/json", "cache-control": "no-store" });
    return res.end(body);
  }

  if (url === "/api/events") {
    res.writeHead(200, {
      "content-type": "text/event-stream",
      "cache-control": "no-store",
      connection: "keep-alive",
    });
    res.write(": connected\n\n");
    clients.add(res);
    const ping = setInterval(() => {
      try {
        res.write(": ping\n\n");
      } catch {
        /* closed */
      }
    }, 15000);
    req.on("close", () => {
      clearInterval(ping);
      clients.delete(res);
    });
    return;
  }

  if (url === "/api/kill" && req.method === "POST") {
    execFile(path.join(ROOT, "scripts", "killswitch.sh"), { timeout: 60000 }, (err, stdout, stderr) => {
      res.writeHead(err ? 500 : 200, { "content-type": "application/json" });
      res.end(
        JSON.stringify({
          ok: !err,
          output: (stdout || "") + (stderr || ""),
        })
      );
    });
    return;
  }

  if (url === "/" || url === "/index.html") {
    fs.readFile(INDEX, (err, buf) => {
      if (err) {
        res.writeHead(500, { "content-type": "text/plain" });
        return res.end("panel not built\n");
      }
      res.writeHead(200, { "content-type": "text/html; charset=utf-8", "cache-control": "no-store" });
      res.end(buf);
    });
    return;
  }

  res.writeHead(404, { "content-type": "text/plain" });
  res.end("not found\n");
});

server.listen(PORT, BIND, () => {
  process.stdout.write(
    JSON.stringify({
      ts: new Date().toISOString(),
      panel: "up",
      bind: `${BIND}:${PORT}`,
      events_file: EVENTS_FILE,
      gate_status: GATE_STATUS,
    }) + "\n"
  );
});
