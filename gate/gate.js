#!/usr/bin/env node
/**
 * Nexus Private Mode — Gate
 *
 * The Gate is the ONLY network exit for a Private Mode sandbox, and the only
 * process that ever holds the inference credential.
 *
 * Three roles on one listener (default 172.31.244.1:8080):
 *
 *   1. Inference reverse proxy — origin-form requests under /v1 (what an
 *      OpenAI-compatible client pointed at http://gate:8080/v1 sends) are
 *      forwarded to UPSTREAM with the credential injected. The sandbox's own
 *      Authorization header is discarded, so the sandbox can hold a dummy
 *      token (or none) and still work. Streaming (SSE) is piped through.
 *
 *   2. Allowlisted forward proxy — absolute-form http:// requests and CONNECT
 *      tunnels are checked against the host allowlist. Allowlisted hosts are
 *      tunneled; everything else is refused with 403 and recorded as a
 *      `blocked` event.
 *
 *   3. Status endpoint — GET /__pm/status returns a JSON snapshot for the UI.
 *
 * Fail-closed: unknown schemes, malformed requests, unserved paths and
 * upstream failures all refuse rather than pass.
 *
 * Events are one JSON object per line, on stdout and in EVENTS_FILE:
 *   {ts, verdict:"allowed"|"blocked", host, method, path, status, bytes, reason}
 * Authorization headers, request bodies and query strings are never logged.
 *
 * Env:
 *   BIND              listen address          (default 0.0.0.0)
 *   PORT              listen port             (default 8080)
 *   UPSTREAM          inference upstream base (default http://127.0.0.1:4000)
 *   UPSTREAM_PREFIX   reverse-proxy prefix    (default /v1)
 *   UPSTREAM_KEY      credential to inject    (required for real inference)
 *   ALLOWLIST         extra CONNECT hosts, comma separated
 *   EVENTS_FILE       append events here      (default /events/events.jsonl)
 */

"use strict";

const http = require("http");
const https = require("https");
const net = require("net");
const fs = require("fs");
const { URL } = require("url");

const BIND = process.env.BIND || "0.0.0.0";
const PORT = parseInt(process.env.PORT || "8080", 10);
const UPSTREAM = new URL(process.env.UPSTREAM || "http://127.0.0.1:4000");
const UPSTREAM_PREFIX = process.env.UPSTREAM_PREFIX || "/v1";
const UPSTREAM_KEY =
  process.env.UPSTREAM_KEY || process.env.FIREWORKS_API_KEY || "";
const EVENTS_FILE = process.env.EVENTS_FILE || "/events/events.jsonl";
const EXTRA_ALLOW = (process.env.ALLOWLIST || "")
  .split(",")
  .map((s) => s.trim().toLowerCase())
  .filter(Boolean);

// Only hosts named in ALLOWLIST may be reached by CONNECT/absolute-form.
// The inference upstream is deliberately NOT in this set: it is reached by the
// reverse proxy, which rewrites the request and injects the credential. Adding
// it here would let the sandbox open a raw tunnel to the upstream host — and if
// the upstream is on loopback, to every other loopback service as well.
const CONNECT_ALLOW = new Set(EXTRA_ALLOW);
const UPSTREAM_MOD = UPSTREAM.protocol === "https:" ? https : http;
const STARTED_AT = new Date();

/* ------------------------------------------------------------------ events */

let eventsFd = null;
const EVENTS_DIR = require("path").dirname(EVENTS_FILE);

function openEvents() {
  try {
    fs.mkdirSync(EVENTS_DIR, { recursive: true });
    eventsFd = fs.openSync(EVENTS_FILE, "a");
  } catch {
    eventsFd = null; /* stdout still carries every event */
  }
}
openEvents();

const counters = { allowed: 0, blocked: 0, bytes: 0 };

function logEvent(ev) {
  const rec = { ts: new Date().toISOString(), ...ev };
  const line = JSON.stringify(rec) + "\n";
  counters[ev.verdict] = (counters[ev.verdict] || 0) + 1;
  counters.bytes += ev.bytes || 0;
  process.stdout.write(line);
  if (eventsFd !== null) {
    try {
      fs.writeSync(eventsFd, line);
    } catch {
      // The log file can be rotated or deleted underneath us. Reopen once so
      // events keep landing on disk instead of quietly going to a dead inode.
      try {
        fs.closeSync(eventsFd);
      } catch {
        /* already gone */
      }
      eventsFd = null;
      openEvents();
      if (eventsFd !== null) {
        try {
          fs.writeSync(eventsFd, line);
        } catch {
          /* keep serving even if the log disk is full */
        }
      }
    }
  }
}

/* ------------------------------------------------------------------ helpers */

function stripHopByHop(headers) {
  const h = { ...headers };
  for (const k of [
    "host",
    "connection",
    "keep-alive",
    "proxy-connection",
    "transfer-encoding",
    "upgrade",
    "te",
    "trailer",
    "proxy-authorization",
    "authorization", // the Gate owns auth
  ]) {
    delete h[k];
  }
  return h;
}

function readBody(req, limit = 32 * 1024 * 1024) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    let total = 0;
    req.on("data", (c) => {
      total += c.length;
      if (total > limit) {
        reject(new Error("body too large"));
        req.destroy();
        return;
      }
      chunks.push(c);
    });
    req.on("end", () => resolve(Buffer.concat(chunks)));
    req.on("error", reject);
  });
}

const bareHost = (h) => String(h || "").split(":")[0].toLowerCase();
const allowedHost = (h) => CONNECT_ALLOW.has(bareHost(h));
const pathOnly = (u) => String(u || "").split("?")[0];

/* ---------------------------------------------- role 1: inference proxy */

async function handleInference(req, res) {
  const target = new URL(
    UPSTREAM.href.replace(/\/+$/, "") + (req.url.startsWith("/") ? req.url : "/" + req.url)
  );

  let body;
  try {
    body = await readBody(req);
  } catch (e) {
    logEvent({
      verdict: "blocked",
      host: UPSTREAM.hostname,
      method: req.method,
      path: pathOnly(req.url),
      status: 413,
      bytes: 0,
      reason: e.message,
    });
    res.writeHead(413, { "content-type": "text/plain" });
    return res.end("gate: request body too large\n");
  }

  const headers = stripHopByHop(req.headers);
  if (body.length) headers["content-length"] = String(body.length);
  if (UPSTREAM_KEY) headers["authorization"] = `Bearer ${UPSTREAM_KEY}`;

  const upReq = UPSTREAM_MOD.request(
    target,
    { method: req.method, headers },
    (upRes) => {
      const outHeaders = { ...upRes.headers };
      delete outHeaders["transfer-encoding"];
      if (!outHeaders["content-type"]) outHeaders["content-type"] = "application/json";

      let bytes = 0;
      res.writeHead(upRes.statusCode || 502, outHeaders);
      upRes.on("data", (c) => {
        bytes += c.length;
        res.write(c);
      });
      upRes.on("end", () => {
        res.end();
        logEvent({
          verdict: upRes.statusCode && upRes.statusCode < 400 ? "allowed" : "blocked",
          host: UPSTREAM.hostname,
          method: req.method,
          path: pathOnly(req.url),
          status: upRes.statusCode,
          bytes,
          reason: upRes.statusCode && upRes.statusCode < 400
            ? "inference"
            : `upstream ${upRes.statusCode}`,
        });
      });
      upRes.on("error", () => res.destroy());
    }
  );

  upReq.on("error", (e) => {
    logEvent({
      verdict: "blocked",
      host: UPSTREAM.hostname,
      method: req.method,
      path: pathOnly(req.url),
      status: 502,
      bytes: 0,
      reason: `upstream unreachable: ${e.code || e.message}`,
    });
    if (!res.headersSent) res.writeHead(502, { "content-type": "text/plain" });
    res.end("gate: upstream unreachable\n");
  });

  // abort the upstream call if the sandbox hangs up
  req.on("close", () => upReq.destroy());

  if (body.length) upReq.write(body);
  upReq.end();
}

/* ------------------------------------------- role 2: allowlisted forward */

function handleAbsolute(req, res) {
  let target;
  try {
    target = new URL(req.url);
  } catch {
    return refuse(res, req, "", "malformed absolute URL");
  }
  const host = target.hostname.toLowerCase();

  if (!allowedHost(host)) {
    return refuse(res, req, host, "host not in allowlist");
  }
  if (target.protocol !== "http:") {
    return refuse(res, req, host, "https requires CONNECT");
  }

  // Allowed plain-HTTP host: relay it, never the sandbox's own headers.
  const headers = stripHopByHop(req.headers);
  const upReq = http.request(
    {
      host: target.hostname,
      port: target.port || 80,
      path: target.pathname + target.search,
      method: req.method,
      headers,
    },
    (upRes) => {
      let bytes = 0;
      res.writeHead(upRes.statusCode || 502, upRes.headers);
      upRes.on("data", (c) => {
        bytes += c.length;
        res.write(c);
      });
      upRes.on("end", () => {
        res.end();
        logEvent({
          verdict: "allowed",
          host,
          method: req.method,
          path: pathOnly(target.pathname),
          status: upRes.statusCode,
          bytes,
          reason: "forwarded (allowlisted)",
        });
      });
    }
  );
  upReq.on("error", (e) => {
    logEvent({
      verdict: "blocked",
      host,
      method: req.method,
      path: pathOnly(target.pathname),
      status: 502,
      bytes: 0,
      reason: `upstream unreachable: ${e.code || e.message}`,
    });
    if (!res.headersSent) res.writeHead(502, { "content-type": "text/plain" });
    res.end("gate: upstream unreachable\n");
  });
  req.pipe(upReq);
}

function handleConnect(req, clientSocket, head) {
  const hostPort = String(req.url || "");
  const host = bareHost(hostPort);
  const port = parseInt(hostPort.split(":")[1] || "443", 10);

  if (!allowedHost(host)) {
    logEvent({
      verdict: "blocked",
      host,
      method: "CONNECT",
      path: "",
      status: 403,
      bytes: 0,
      reason: "host not in allowlist",
    });
    clientSocket.end("HTTP/1.1 403 gate: blocked (host not allowed)\r\n\r\n");
    return;
  }

  const upstream = net.connect({ host, port }, () => {
    clientSocket.write("HTTP/1.1 200 Connection Established\r\n\r\n");
    let c2s = 0;
    let s2c = 0;
    if (head && head.length) {
      upstream.write(head);
      c2s += head.length;
    }
    upstream.on("data", (c) => {
      s2c += c.length;
      clientSocket.write(c);
    });
    clientSocket.on("data", (c) => {
      c2s += c.length;
      upstream.write(c);
    });
    const finish = () => {
      logEvent({
        verdict: "allowed",
        host,
        method: "CONNECT",
        path: "",
        status: 200,
        bytes: c2s + s2c,
        reason: "tunnel (allowlisted)",
      });
      clientSocket.removeAllListeners("close");
      upstream.removeAllListeners("close");
    };
    upstream.on("close", finish);
    clientSocket.on("close", finish);
    upstream.on("error", () => clientSocket.destroy());
    clientSocket.on("error", () => upstream.destroy());
  });

  upstream.on("error", (e) => {
    logEvent({
      verdict: "blocked",
      host,
      method: "CONNECT",
      path: "",
      status: 502,
      bytes: 0,
      reason: `tunnel failed: ${e.code || e.message}`,
    });
    clientSocket.end("HTTP/1.1 502 gate: tunnel failed\r\n\r\n");
  });
}

function refuse(res, req, host, reason) {
  logEvent({
    verdict: "blocked",
    host,
    method: req.method,
    path: pathOnly(req.url),
    status: 403,
    bytes: 0,
    reason,
  });
  if (!res.headersSent) res.writeHead(403, { "content-type": "text/plain" });
  res.end("gate: blocked (" + reason + ")\n");
}

/* ------------------------------------------------------------- role 3: UI */

function handleStatus(res) {
  const snapshot = {
    gate: "up",
    started_at: STARTED_AT.toISOString(),
    uptime_s: Math.round(process.uptime()),
    bind: `${BIND}:${PORT}`,
    upstream: UPSTREAM.href,
    upstream_prefix: UPSTREAM_PREFIX,
    credential_injected: Boolean(UPSTREAM_KEY),
    allowlist: [...CONNECT_ALLOW],
    counters,
  };
  const body = JSON.stringify(snapshot, null, 2);
  res.writeHead(200, {
    "content-type": "application/json",
    "cache-control": "no-store",
  });
  res.end(body);
}

/* ------------------------------------------------------------------ server */

const server = http.createServer((req, res) => {
  try {
    if (req.url === "/__pm/status") return handleStatus(res);

    // absolute-form -> forward proxy
    if (/^https?:\/\//i.test(req.url)) return handleAbsolute(req, res);

    // origin-form under the inference prefix -> reverse proxy
    if (
      req.url === UPSTREAM_PREFIX ||
      req.url.startsWith(UPSTREAM_PREFIX + "/") ||
      req.url.startsWith(UPSTREAM_PREFIX + "?")
    ) {
      return void handleInference(req, res).catch(() => res.destroy());
    }

    refuse(res, req, "", `path not served (only ${UPSTREAM_PREFIX}/*)`);
  } catch (e) {
    if (!res.headersSent) res.writeHead(500, { "content-type": "text/plain" });
    res.end("gate: internal error\n");
  }
});

server.on("connect", handleConnect);

server.on("clientError", (err, socket) => {
  try {
    socket.end("HTTP/1.1 400 bad request\r\n\r\n");
  } catch {
    /* socket already gone */
  }
});

/* Bind, retrying while the sandbox bridge interface comes up. */
let attempts = 0;
function listen() {
  server.listen(PORT, BIND, () => {
    const info = {
      ts: new Date().toISOString(),
      gate: "up",
      bind: `${BIND}:${PORT}`,
      upstream: UPSTREAM.href,
      allowlist: [...CONNECT_ALLOW],
      credential_injected: Boolean(UPSTREAM_KEY),
    };
    process.stderr.write(JSON.stringify(info) + "\n");
  });
}

server.on("error", (e) => {
  if (e.code === "EADDRNOTAVAIL" || e.code === "EADDRINUSE") {
    if (attempts++ < 60) {
      process.stderr.write(
        JSON.stringify({ ts: new Date().toISOString(), gate: "waiting", bind: `${BIND}:${PORT}`, error: e.code }) + "\n"
      );
      return setTimeout(listen, 500);
    }
  }
  process.stderr.write(
    JSON.stringify({ ts: new Date().toISOString(), gate: "fatal", error: e.code || e.message }) + "\n"
  );
  process.exit(1);
});

listen();

for (const sig of ["SIGTERM", "SIGINT"]) {
  process.on(sig, () => {
    process.stderr.write(
      JSON.stringify({ ts: new Date().toISOString(), gate: "down", signal: sig }) + "\n"
    );
    server.close(() => process.exit(0));
    setTimeout(() => process.exit(0), 1500).unref();
  });
}
