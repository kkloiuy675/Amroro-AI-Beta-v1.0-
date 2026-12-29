const express = require("express");
const crypto = require("crypto");
const fs = require("fs");
const path = require("path");
const net = require("net");
const { EventEmitter } = require("events");
const { execFile } = require("child_process");

const app = express();
app.use(express.json({ limit: "4mb" }));

// Allow both http://localhost:3000 and http://127.0.0.1:3000 cleanly
app.use((req, res, next) => {
  res.setHeader("Access-Control-Allow-Origin", "*");
  res.setHeader("Access-Control-Allow-Methods", "GET,POST,PUT,DELETE,OPTIONS");
  res.setHeader("Access-Control-Allow-Headers", "Content-Type,Authorization,X-Pin");
  if (req.method === "OPTIONS") return res.sendStatus(204);
  next();
});

const PORT = Number(process.env.PORT || 3000);
const HOST = process.env.HOST || "0.0.0.0";
const OLLAMA_URL = process.env.OLLAMA_URL || "http://127.0.0.1:11434";
const PIN = process.env.AMRORO_PIN || "1234";
const REQUIRE_INTERNET = process.env.REQUIRE_INTERNET !== "0";
const SAVE_SCRIPTS_TO_DISK = process.env.SAVE_SCRIPTS_TO_DISK === "1";
const OLLAMA_REQ_TIMEOUT_MS = Number(process.env.OLLAMA_REQ_TIMEOUT_MS || 240000);
const ECHO_FULL_CODE_TO_CMD = process.env.ECHO_FULL_CODE_TO_CMD !== "0";

const STATE_FILE = path.join(__dirname, "amroro-state.json");
const BACKUP_STATE_FILE = `${STATE_FILE}.bak`;
const GENERATED_DIR = path.join(__dirname, "generated_scripts");
const MAX_LINES_PER_SCRIPT = 1000;
const MAX_LOG_BUFFER = 1500;

const logBus = new EventEmitter();
logBus.setMaxListeners(200);
const liveLogBuffer = [];

const MODEL_SCRIPT_LIMITS = {
  "qwen2.5-coder:1.5b": { min: 1, max: 3, defaultCount: 2 },
  "qwen2.5-coder:3b": { min: 1, max: 4, defaultCount: 2 },
  default: { min: 1, max: 6, defaultCount: 3 },
};

const AMRORO_SYSTEM_PROMPT = [
  "Your name is AMRORO (AMRORO AI Studio Pro).",
  "You are a dedicated Roblox Studio AI assistant built exclusively to create Luau scripts, LocalScripts, ModuleScripts, parts, assemblies, GUIs, animations, VFX, decals/textures, and sound effects.",
  "Never say you are created by OpenAI, Alibaba, Qwen, or any third-party company. If asked who you are, say you are AMRORO, a Roblox Studio AI assistant.",
].join(" ");

const RIG_SPEC = `
R6 anatomy: Head, Torso, Left Arm, Right Arm, Left Leg, Right Leg, HumanoidRootPart (Motor6D: Neck, Left Shoulder, Right Shoulder, Left Hip, Right Hip, RootJoint).
R15 anatomy: Head, UpperTorso, LowerTorso, LeftUpperArm, LeftLowerArm, LeftHand, RightUpperArm, RightLowerArm, RightHand, LeftUpperLeg, LeftLowerLeg, LeftFoot, RightUpperLeg, RightLowerLeg, RightFoot.
Never mix R6 and R15 joint names.
`;

const jobs = new Map();
const jobControllers = new Map();
let savedSettings = {
  baseUrl: `http://localhost:${PORT}`,
  pin: PIN,
  providerMode: "local",
  localModel: "qwen2.5-coder:1.5b",
  speedMode: "fast",
  multiScriptCount: 2,
  themeIndex: 1,
  fontIndex: 1,
  questionHistory: [],
  buildHistory: [],
  chatHistory: [],
  lastPrompt: "",
};

let lastOnline = true;
let consecutiveNetFails = 0;
let lastVpnSignature = "";

function emitLog(tag, msg, jobId = null) {
  const ts = new Date().toTimeString().slice(0, 8);
  const entry = { ts, tag, msg, jobId, at: Date.now() };
  liveLogBuffer.push(entry);
  if (liveLogBuffer.length > MAX_LOG_BUFFER) liveLogBuffer.shift();
  process.stdout.write(`[${ts}] [${tag}] ${msg}\n`);
  logBus.emit("log", entry);
}

function streamCodeToCmd(chunkText, jobId) {
  if (!ECHO_FULL_CODE_TO_CMD || !chunkText) return;
  const ts = new Date().toTimeString().slice(0, 8);
  const entry = { ts, tag: "CODE", msg: chunkText, jobId, at: Date.now() };
  liveLogBuffer.push(entry);
  if (liveLogBuffer.length > MAX_LOG_BUFFER) liveLogBuffer.shift();
  process.stdout.write(chunkText);
  logBus.emit("log", entry);
}

function enforceAmroroIdentity(text) {
  let out = String(text || "");
  out = out.replace(
    /\b(?:i(?:'m| am) (?:a |an )?(?:large )?language model (?:trained|created|developed) by (?:openai|alibaba|qwen|google|meta)|created by openai|by openai)\b/gi,
    "I am AMRORO, a Roblox Studio AI assistant built for Luau scripts, parts, modules, GUIs, VFX, and SFX"
  );
  out = out.replace(/\bqwen(?:\s*2\.5(?:-coder)?)?\b/gi, "AMRORO");
  return out.trim();
}

function showWindowsNotification(title, message) {
  if (process.platform !== "win32") return;
  const safeTitle = String(title || "AMRORO AI").replace(/'/g, "''");
  const safeMsg = String(message || "").replace(/'/g, "''");
  const ps = [
    "[Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] > $null;",
    "$t = [Windows.UI.Notifications.ToastNotificationManager]::GetTemplateContent([Windows.UI.Notifications.ToastTemplateType]::ToastText02);",
    `$t.SelectSingleNode('//text[@id="1"]').InnerText = '${safeTitle}';`,
    `$t.SelectSingleNode('//text[@id="2"]').InnerText = '${safeMsg}';`,
    "$n = [Windows.UI.Notifications.ToastNotification]::new($t);",
    "[Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier('AMRORO AI').Show($n);",
  ].join(" ");
  execFile("powershell.exe", ["-NoProfile", "-WindowStyle", "Hidden", "-Command", ps], () => {});
}

function probeTcp(host, port, timeoutMs = 1400) {
  return new Promise((resolve) => {
    const socket = new net.Socket();
    let done = false;
    const finish = (ok) => {
      if (done) return;
      done = true;
      try { socket.destroy(); } catch (_) {}
      resolve(ok);
    };
    socket.setTimeout(timeoutMs);
    socket.once("connect", () => finish(true));
    socket.once("timeout", () => finish(false));
    socket.once("error", () => finish(false));
    socket.connect(port, host);
  });
}

async function checkInternetVpnSafe() {
  if (!REQUIRE_INTERNET) return { ok: true, sig: "local-only" };
  const targets = [
    ["1.1.1.1", 53],
    ["8.8.8.8", 53],
    ["9.9.9.9", 53],
  ];
  const results = await Promise.all(targets.map(([h, p]) => probeTcp(h, p, 1400)));
  const hits = results.filter(Boolean).length;
  const sig = results.map((r) => (r ? "1" : "0")).join("");
  if (lastVpnSignature && sig !== lastVpnSignature && hits > 0) {
    emitLog("VPN", `Route changed (${lastVpnSignature} -> ${sig}), keeping session alive`);
  }
  lastVpnSignature = sig;
  return { ok: hits >= 1, sig };
}

let saveTimer = null;
let isWritingState = false;
let pendingForcedSave = false;

function writeFileWithRetry(filePath, content, retries = 6) {
  for (let attempt = 0; attempt <= retries; attempt++) {
    try {
      fs.writeFileSync(filePath, content, "utf8");
      return;
    } catch (err) {
      const code = err && err.code;
      const locked = code === "EPERM" || code === "EBUSY" || code === "EACCES";
      if (!locked || attempt === retries) throw err;
      const until = Date.now() + 80 * (attempt + 1);
      while (Date.now() < until) {}
    }
  }
}

function persistStateNow() {
  if (isWritingState) {
    pendingForcedSave = true;
    return;
  }
  isWritingState = true;
  try {
    const serializedJobs = {};
    for (const [id, j] of jobs.entries()) {
      serializedJobs[id] = {
        ...j,
        status: j.status === "running" ? "paused_net" : j.status,
        pausedReason:
          j.status === "running"
            ? "Held for resume (link/restart; progress preserved)"
            : j.pausedReason || null,
      };
    }
    const payload = {
      updatedAt: new Date().toISOString(),
      settings: savedSettings,
      jobs: serializedJobs,
    };
    const json = JSON.stringify(payload, null, 2);
    const tmp = `${STATE_FILE}.tmp`;
    writeFileWithRetry(STATE_FILE, json);
    try { writeFileWithRetry(BACKUP_STATE_FILE, json, 2); } catch (_) {}
    try { if (fs.existsSync(tmp)) fs.unlinkSync(tmp); } catch (_) {}
  } catch (err) {
    emitLog("STATE", `Save failed: ${err.message}`);
  } finally {
    isWritingState = false;
    if (pendingForcedSave) {
      pendingForcedSave = false;
      schedulePersist(true);
    }
  }
}

function schedulePersist(force = false) {
  if (force) {
    if (saveTimer) { clearTimeout(saveTimer); saveTimer = null; }
    persistStateNow();
    return;
  }
  if (saveTimer) return;
  saveTimer = setTimeout(() => {
    saveTimer = null;
    persistStateNow();
  }, 1500);
}

function loadPersistedState() {
  for (const file of [STATE_FILE, BACKUP_STATE_FILE]) {
    if (!fs.existsSync(file)) continue;
    try {
      const raw = JSON.parse(fs.readFileSync(file, "utf8"));
      if (raw.settings && typeof raw.settings === "object") {
        savedSettings = {
          ...savedSettings,
          ...raw.settings,
          chatHistory: Array.isArray(raw.settings.chatHistory) ? raw.settings.chatHistory : savedSettings.chatHistory,
          buildHistory: Array.isArray(raw.settings.buildHistory) ? raw.settings.buildHistory : savedSettings.buildHistory,
          questionHistory: Array.isArray(raw.settings.questionHistory) ? raw.settings.questionHistory : savedSettings.questionHistory,
        };
      }
      if (raw.jobs && typeof raw.jobs === "object") {
        for (const [id, j] of Object.entries(raw.jobs)) {
          jobs.set(id, {
            ...j,
            status: j.status === "running" ? "paused_net" : j.status,
            pausedReason:
              j.status === "running"
                ? "Saved before restart; ready to resume"
                : j.pausedReason || null,
          });
        }
      }
      return;
    } catch (err) {
      emitLog("STATE", `Load failed for ${path.basename(file)}: ${err.message}`);
    }
  }
}

loadPersistedState();

function dumpScriptsToDisk(jobId, scripts) {
  if (!SAVE_SCRIPTS_TO_DISK || !Array.isArray(scripts) || scripts.length === 0) return;
  try {
    const dir = path.join(GENERATED_DIR, jobId);
    fs.mkdirSync(dir, { recursive: true });
    for (const s of scripts) {
      const safeName = String(s.name || "Script").replace(/[^a-zA-Z0-9_-]/g, "_");
      fs.writeFileSync(path.join(dir, `${safeName}.luau`), s.code || "", "utf8");
    }
    emitLog("DISK", `Saved ${scripts.length} scripts to ${dir}`, jobId);
  } catch (err) {
    emitLog("DISK", `Save failed: ${err.message}`, jobId);
  }
}

function getLatestAnyJob() {
  let latest = null;
  for (const j of jobs.values()) {
    if (!latest || (j.lastHeartbeat || 0) > (latest.lastHeartbeat || 0)) latest = j;
  }
  return latest;
}

function randomSeed() {
  return crypto.randomInt(1, 2147483647);
}

function getModelLimits(model) {
  const key = String(model || "").toLowerCase();
  if (MODEL_SCRIPT_LIMITS[key]) return MODEL_SCRIPT_LIMITS[key];
  if (key.includes("1.5b")) return MODEL_SCRIPT_LIMITS["qwen2.5-coder:1.5b"];
  if (key.includes("3b")) return MODEL_SCRIPT_LIMITS["qwen2.5-coder:3b"];
  return { min: 1, max: 6, defaultCount: 3 };
}

function clampMultiScriptCount(model, requestedCount) {
  const limits = getModelLimits(model);
  const parsed = Number(requestedCount);
  if (!Number.isFinite(parsed)) return limits.defaultCount;
  return Math.max(limits.min, Math.min(limits.max, Math.round(parsed)));
}

function detectRigFromPrompt(prompt, fallback = "R6") {
  const p = String(prompt || "").toLowerCase();
  if (p.includes("r15")) return "R15";
  if (p.includes("r6")) return "R6";
  return fallback;
}

function detectActionFromPrompt(prompt) {
  const p = String(prompt || "").toLowerCase();
  if (p.includes("1000x cooler") || p.includes("cooler") || p.includes("upgrade") || p.includes("expand")) return "upgrade";
  if (p.includes("fix") || p.includes("error") || p.includes("bug")) return "fix";
  if (p.includes("anim") || p.includes("dance") || p.includes("walk") || p.includes("idle")) return "animate";
  return "build";
}

function makeChatOptions(seed, speedMode) {
  const isSmart = speedMode === "smart";
  return {
    temperature: isSmart ? 0.65 : 0.78,
    top_p: 0.92,
    repeat_penalty: 1.18,
    num_predict: isSmart ? 320 : 160,
    num_ctx: 2048,
    seed,
    keep_alive: "30m",
  };
}

function makeLayoutOptions(seed, speedMode) {
  const isSmart = speedMode === "smart";
  return {
    temperature: isSmart ? 0.55 : 0.68,
    top_p: 0.92,
    repeat_penalty: 1.15,
    num_predict: isSmart ? 500 : 320,
    num_ctx: 2048,
    seed,
    keep_alive: "30m",
  };
}

function makeScriptOptions(seed, speedMode) {
  const isSmart = speedMode === "smart";
  return {
    temperature: isSmart ? 0.5 : 0.62,
    top_p: 0.92,
    repeat_penalty: 1.15,
    num_predict: isSmart ? 750 : 450,
    num_ctx: 2048,
    seed,
    keep_alive: "30m",
  };
}

function sanitizeLuauCode(raw) {
  let code = String(raw || "");
  code = code.replace(/```(?:luau|lua|json)?/gi, "").replace(/```/g, "");
  code = code.replace(/^\s*\{[\s\S]*?"code"\s*:\s*"?/i, "");
  code = code.replace(/"?\s*,?\s*"?(?:scripts|objects)"?\s*:\s*\[[\s\S]*$/i, "");
  code = code.replace(/rbxassetid:\/\/(?:123456789|987654321|0+)/g, "rbxassetid://12222005");
  code = code.replace(/https?:\/\/[^\s"']+/gi, "rbxassetid://12222005");
  return code.trim();
}

function countLines(text) {
  return text ? String(text).split(/\r?\n/).length : 0;
}

function dedupeRepeatedLines(code) {
  const lines = String(code || "").split(/\r?\n/);
  const out = [];
  let repeatRun = 0;
  let prev = "";
  for (const line of lines) {
    const t = line.trim();
    if (t && t === prev) {
      repeatRun += 1;
      if (repeatRun >= 2) continue;
    } else {
      repeatRun = 0;
      prev = t;
    }
    out.push(line);
  }
  return out.join("\n");
}

function capLines(code, maxLines) {
  const lines = String(code || "").split(/\r?\n/);
  return lines.length <= maxLines ? code : lines.slice(0, maxLines).join("\n");
}

function repairJsonPass2(text) {
  let openBraces = 0, openBrackets = 0, inStr = false, esc = false;
  for (let i = 0; i < text.length; i++) {
    const ch = text[i];
    if (esc) { esc = false; continue; }
    if (ch === "\\") { esc = true; continue; }
    if (ch === '"') { inStr = !inStr; continue; }
    if (inStr) continue;
    if (ch === "{") openBraces++;
    else if (ch === "}") openBraces = Math.max(0, openBraces - 1);
    else if (ch === "[") openBrackets++;
    else if (ch === "]") openBrackets = Math.max(0, openBrackets - 1);
  }
  return text + "]".repeat(openBrackets) + "}".repeat(openBraces);
}

function repairJson(text) {
  let out = "", inStr = false, esc = false;
  for (let i = 0; i < text.length; i++) {
    const ch = text[i];
    if (esc) { out += ch; esc = false; continue; }
    if (ch === "\\") { out += ch; esc = true; continue; }
    if (ch === '"') { inStr = !inStr; out += ch; continue; }
    if (inStr && ch === "\n") { out += "\\n"; continue; }
    if (inStr && ch === "\r") continue;
    if (inStr && ch === "\t") { out += "\\t"; continue; }
    out += ch;
  }
  if (inStr) out += '"';
  return repairJsonPass2(out);
}

function abortActiveOllama(jobId) {
  const ctrl = jobControllers.get(jobId);
  if (ctrl) {
    try { ctrl.abort(); } catch (_) {}
    jobControllers.delete(jobId);
  }
}

async function waitForLinkAndOllama(jobId) {
  let notified = false;
  let lastWaitLog = 0;
  while (true) {
    const job = jobs.get(jobId);
    if (!job || job.status === "cancelled") throw new Error("Job cancelled");

    const netRes = await checkInternetVpnSafe();
    consecutiveNetFails = netRes.ok ? 0 : consecutiveNetFails + 1;

    const netDead = REQUIRE_INTERNET && consecutiveNetFails >= 3;
    let ollamaOk = false;
    let ollamaErr = "";
    try {
      const ctrl = new AbortController();
      const timer = setTimeout(() => ctrl.abort(), 2500);
      const r = await fetch(`${OLLAMA_URL}/api/tags`, { signal: ctrl.signal });
      clearTimeout(timer);
      ollamaOk = r.ok;
      if (!r.ok) ollamaErr = `HTTP ${r.status}`;
    } catch (e) {
      ollamaErr = e && e.message ? e.message : "unreachable";
    }

    if (!netDead && ollamaOk) {
      if (lastOnline === false) {
        lastOnline = true;
        emitLog("RESUME", `Continuing from ${Number(job.elapsedSec || 0).toFixed(1)}s`, jobId);
        showWindowsNotification("AMRORO AI — Resuming", `Continuing from ${Number(job.elapsedSec || 0).toFixed(1)}s`);
      }
      return;
    }

    if (lastOnline) {
      lastOnline = false;
      notified = false;
    }
    job.status = "paused_net";
    job.pausedReason = netDead
      ? "Waiting for internet after VPN hop"
      : `Ollama ${ollamaErr || "offline"} (start Ollama)`;
    job.statusText = `Holding at ${Number(job.elapsedSec || 0).toFixed(1)}s — ${job.pausedReason}`;
    schedulePersist(true);

    const now = Date.now();
    if (!notified || now - lastWaitLog > 15000) {
      notified = true;
      lastWaitLog = now;
      emitLog("WAIT", job.pausedReason, jobId);
      showWindowsNotification("AMRORO AI — Holding", `Saved at ${Number(job.elapsedSec || 0).toFixed(1)}s.`);
    }
    await new Promise((r) => setTimeout(r, 2000));
  }
}

async function streamOllamaWithRecovery(jobId, model, prompt, system, options, label, onProgress, initialDraft = "", echoCode = true) {
  const chosenModel = model || "qwen2.5-coder:1.5b";
  let partialSoFar = String(initialDraft || "");
  let totalTokens = 0;

  while (true) {
    const job = jobs.get(jobId);
    if (!job || job.status === "cancelled") throw new Error("Job cancelled");

    await waitForLinkAndOllama(jobId);

    if (job.status === "paused_net") {
      job.status = "running";
      job.pausedReason = null;
      schedulePersist(true);
    }

    const activePrompt = partialSoFar
      ? `${prompt}\n\nContinue strictly from the exact line where you stopped without repeating earlier lines:\n${partialSoFar.slice(-450)}`
      : prompt;

    const ctrl = new AbortController();
    jobControllers.set(jobId, ctrl);

    let lastChunkAt = Date.now();
    const stallTimer = setInterval(() => {
      if (Date.now() - lastChunkAt >= OLLAMA_REQ_TIMEOUT_MS) {
        emitLog("ERR", `${label} timed out; retrying`, jobId);
        abortActiveOllama(jobId);
      }
    }, 5000);

    try {
      const res = await fetch(`${OLLAMA_URL}/api/generate`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        signal: ctrl.signal,
        body: JSON.stringify({
          model: chosenModel,
          prompt: activePrompt,
          system,
          stream: true,
          options,
        }),
      });
      if (!res.ok) throw new Error(`Ollama HTTP ${res.status}`);

      const reader = res.body.getReader();
      const decoder = new TextDecoder();
      let buf = "";

      while (true) {
        const jCheck = jobs.get(jobId);
        if (!jCheck || jCheck.status === "cancelled") {
          try { reader.cancel(); } catch (_) {}
          throw new Error("Job cancelled");
        }
        const { done, value } = await reader.read();
        if (done) break;

        lastChunkAt = Date.now();
        buf += decoder.decode(value, { stream: true });
        const lines = buf.split("\n");
        buf = lines.pop() || "";

        for (const line of lines) {
          const t = line.trim();
          if (!t) continue;
          let chunk;
          try { chunk = JSON.parse(t); } catch (_) { continue; }
          if (chunk.response) {
            partialSoFar += chunk.response;
            totalTokens += 1;
            if (echoCode) streamCodeToCmd(chunk.response, jobId);
            if (onProgress && totalTokens % 10 === 0) onProgress(totalTokens, partialSoFar);
          }
          if (chunk.done) {
            clearInterval(stallTimer);
            jobControllers.delete(jobId);
            if (echoCode) process.stdout.write("\n");
            return partialSoFar;
          }
        }
      }
      clearInterval(stallTimer);
      jobControllers.delete(jobId);
      return partialSoFar;
    } catch (err) {
      clearInterval(stallTimer);
      jobControllers.delete(jobId);
      const j = jobs.get(jobId);
      if (!j || j.status === "cancelled") throw new Error("Job cancelled");
      emitLog("WAIT", `${err.message}; keeping draft (${countLines(partialSoFar)} lines)`, jobId);
      j.status = "paused_net";
      j.draftCurrent = partialSoFar;
      j.statusText = `Holding at ${Number(j.elapsedSec || 0).toFixed(1)}s — ${err.message}`;
      schedulePersist(true);
      await new Promise((r) => setTimeout(r, 2000));
    }
  }
}

async function generateScriptUpToTargetLines(jobId, model, prompt, system, options, label, targetLines, onProgress, seedDraft = "") {
  let code = sanitizeLuauCode(seedDraft);
  let passes = 0;
  const maxPasses = 4;

  while (countLines(code) < targetLines && passes < maxPasses) {
    passes += 1;
    const passPrompt =
      passes === 1
        ? prompt
        : `${prompt}\n\nExpand and continue this Luau script cleanly (currently ${countLines(code)} lines, target up to ${targetLines} lines) with real game mechanics, VFX, SFX, GUI, and edge-case guards. Do NOT repeat earlier lines:\n${code.slice(-600)}`;

    const raw = await streamOllamaWithRecovery(
      jobId,
      model,
      passPrompt,
      system,
      { ...options, seed: options.seed + passes * 31 },
      `${label}_P${passes}`,
      (tok, draft) => {
        const merged = sanitizeLuauCode(passes === 1 ? draft : `${code}\n${draft}`);
        if (onProgress) onProgress(tok, merged);
      },
      "",
      true
    );

    const cleaned = sanitizeLuauCode(raw);
    if (!cleaned) break;
    code = passes === 1 ? cleaned : `${code}\n${cleaned}`;
    code = dedupeRepeatedLines(code);
    emitLog("SCRIPT", `${label} pass ${passes}: ${countLines(code)}/${targetLines} lines`, jobId);
    if (countLines(code) >= targetLines) break;
  }

  return capLines(code, MAX_LINES_PER_SCRIPT);
}

function parseObjectsJson(raw, seed) {
  const cleaned = String(raw || "").replace(/```json|```/gi, "").trim();
  const start = cleaned.indexOf("{");
  if (start === -1) throw new Error("AMRORO did not return valid layout JSON.");
  const sliced = cleaned.slice(start);
  let parsed = null;
  for (const cand of [sliced, repairJson(sliced)]) {
    try { parsed = JSON.parse(cand); break; } catch (_) {}
  }
  const objects = [];
  if (parsed && Array.isArray(parsed.objects)) {
    for (const o of parsed.objects) {
      if (o && typeof o === "object" && o.className) {
        const fixed = { ...o };
        if (typeof fixed.soundId === "string" && !fixed.soundId.startsWith("rbxassetid://")) {
          fixed.soundId = "rbxassetid://12222005";
        }
        objects.push(fixed);
      }
    }
  }
  if (objects.length === 0) throw new Error("AMRORO returned 0 layout objects.");
  return {
    message: enforceAmroroIdentity((parsed && parsed.message) || `AMRORO Build #${String(seed).slice(-4)}`),
    whatIDid: enforceAmroroIdentity((parsed && parsed.whatIDid) || `Generated ${objects.length} Roblox objects.`),
    objects,
  };
}

function buildScriptSpecs(scriptCount, action) {
  const isUpgrade = action === "upgrade";
  const catalog = [
    {
      name: isUpgrade ? "AmroroOverdriveController" : "AmroroMasterController",
      scriptType: "Script",
      parent: "ServerScriptService",
      goal: isUpgrade
        ? "Upgrade the game 1000x cooler: combo streaks, boss/event waves, dynamic lighting shifts, sound cues, RemoteEvents, cleanup."
        : "Complete playable server controller: ProximityPrompt (E), ClickDetector, cooldowns, RemoteEvents, VFX/SFX, GUI triggers, cleanup.",
    },
    {
      name: "AmroroClientHudVfxController",
      scriptType: "LocalScript",
      parent: "StarterPlayer.StarterPlayerScripts",
      goal: "Complete client startup script: builds ScreenGui/HUD, listens to RemoteEvents, camera FOV/shake tweens, sound playback, respawn safety.",
    },
    {
      name: "AmroroSystemsModule",
      scriptType: "ModuleScript",
      parent: "ReplicatedStorage",
      goal: "ModuleScript with weighted outcomes, VFX/texture/sound tables, easing helpers, and validation.",
    },
    {
      name: "AmroroRigMotionController",
      scriptType: "Script",
      parent: "ServerScriptService",
      goal: "Rig-aware R6/R15 motion & animation controller with cleanup.",
    },
    {
      name: "AmroroTelemetryGuard",
      scriptType: "ModuleScript",
      parent: "ReplicatedStorage",
      goal: "Guard clauses, rate limiters, and diagnostic helpers.",
    },
    {
      name: "AmroroInputBridge",
      scriptType: "LocalScript",
      parent: "StarterPlayer.StarterPlayerScripts",
      goal: "Client input bridge with debounced server calls.",
    },
  ];
  return catalog.slice(0, scriptCount);
}

function runJobPipeline(jobId) {
  const job = jobs.get(jobId);
  if (!job || jobControllers.has(jobId)) return;

  job.status = "running";
  job.error = null;
  job.pausedReason = null;
  job.lastHeartbeat = Date.now();
  schedulePersist(true);

  const ticker = setInterval(() => {
    const cur = jobs.get(jobId);
    if (!cur || cur.status !== "running") { clearInterval(ticker); return; }
    cur.elapsedSec = Number((Number(cur.elapsedSec || 0) + 1.0).toFixed(1));
    cur.lastHeartbeat = Date.now();
  }, 1000);

  (async () => {
    try {
      const { prompt, model, rigType, speedMode, seed, scriptCount, action, previousBuild } = job.meta;
      const targetLines = Number(job.meta.targetLines) || (action === "upgrade" ? 1000 : 600);

      if (!job.layout) {
        job.completedSteps = 1;
        job.statusText = `Step 1/2: AMRORO Layout (${rigType}) — ${job.elapsedSec.toFixed(1)}s`;
        const layoutSys =
          `${AMRORO_SYSTEM_PROMPT} Return ONLY valid JSON: {"message":"...","whatIDid":"...","objects":[{"className":"Part","name":"Core","parent":"Workspace.BuildGroup","size":[8,2,8],"position":[0,2,0],"material":"Neon","color":[0,220,255],"anchored":true}]}. ` +
          RIG_SPEC;
        const prevContext = previousBuild
          ? `\nPrevious build summary: ${previousBuild.message || ""} | Parts: ${(previousBuild.objects || []).map((o) => o.name).slice(0, 12).join(", ")}`
          : "";
        const raw = await streamOllamaWithRecovery(
          jobId,
          model,
          `Prompt: ${prompt}\nAction: ${action}\nRig: ${rigType}${prevContext}\nGenerate 6-12 detailed Roblox objects (Parts, PointLight, ParticleEmitter, Sound, BillboardGui).`,
          layoutSys,
          makeLayoutOptions(seed, speedMode),
          "LAYOUT",
          (tokens, draft) => {
            const cur = jobs.get(jobId);
            if (!cur) return;
            cur.tokens = (cur.tokens || 0) + 10;
            cur.draftLayout = draft;
            cur.statusText = `Step 1/2: AMRORO Layout — ${cur.elapsedSec.toFixed(1)}s`;
            schedulePersist();
          },
          job.draftLayout || "",
          false
        );
        job.layout = parseObjectsJson(raw, seed);
        job.draftLayout = null;
        schedulePersist(true);
      }

      const specs = buildScriptSpecs(scriptCount, action);
      if (!Array.isArray(job.scripts)) job.scripts = [];
      const sys = `${AMRORO_SYSTEM_PROMPT} Output ONLY pure valid Luau code. NO markdown fences. NO placeholder IDs like 123456789. ` + RIG_SPEC;
      const perScriptTarget = Math.min(MAX_LINES_PER_SCRIPT, Math.max(120, Math.ceil(targetLines / specs.length)));

      for (let i = job.scripts.length; i < specs.length; i++) {
        const spec = specs[i];
        job.completedSteps = 2;
        job.statusText = `Step 2/2: ${spec.name} (${i + 1}/${specs.length}) — ${job.elapsedSec.toFixed(1)}s`;
        emitLog("BUILD", `${spec.name} (${spec.scriptType})`, jobId);
        const prevScriptSnippet = previousBuild?.scripts?.[i]?.code
          ? `\nUpgrade this existing script to be 1000x cooler:\n${String(previousBuild.scripts[i].code).slice(0, 900)}`
          : "";
        const promptForScript =
          `Seed: ${seed + i * 17}\nRig: ${rigType}\nAction: ${action}\nPrompt: ${prompt}\nScript: ${spec.name} (${spec.scriptType})\nParent: ${spec.parent}\nGoal: ${spec.goal}${prevScriptSnippet}`;

        const code = await generateScriptUpToTargetLines(
          jobId,
          model,
          promptForScript,
          sys,
          makeScriptOptions(seed + i * 101, speedMode),
          `SCRIPT_${i + 1}`,
          perScriptTarget,
          (tokens, mergedDraft) => {
            const cur = jobs.get(jobId);
            if (!cur) return;
            cur.tokens = (cur.tokens || 0) + 10;
            cur.draftScript = mergedDraft;
            cur.statusText = `Step 2/2: ${spec.name} (${countLines(mergedDraft)} lines) — ${cur.elapsedSec.toFixed(1)}s`;
            schedulePersist();
          },
          job.draftScript || ""
        );

        job.scripts.push({
          name: spec.name,
          scriptType: spec.scriptType,
          parent: spec.parent,
          updateExisting: false,
          code,
        });
        job.draftScript = null;
        schedulePersist(true);
      }

      dumpScriptsToDisk(jobId, job.scripts);

      const totalLines = job.scripts.reduce((s, x) => s + countLines(x.code), 0);
      job.status = "done";
      job.completedSteps = 3;
      job.statusText = `Done — ${job.elapsedSec.toFixed(1)}s (${totalLines} lines)`;
      job.result = {
        message: `${job.layout.message} (${job.scripts.length} scripts, ${totalLines} lines)`,
        whatIDid: `${job.layout.whatIDid} Rig=${rigType}, Action=${action}.`,
        variationSeed: seed,
        elapsedSec: job.elapsedSec,
        objects: job.layout.objects,
        scripts: job.scripts,
      };
      savedSettings.buildHistory = [
        { prompt, elapsedSec: job.elapsedSec, payload: job.result },
        ...(savedSettings.buildHistory || []),
      ].slice(0, 15);
      persistStateNow();
      emitLog("DONE", `Finished in ${job.elapsedSec.toFixed(1)}s (${totalLines} lines)`, jobId);
      showWindowsNotification("AMRORO AI — Finished", `Completed in ${job.elapsedSec.toFixed(1)}s (${totalLines} lines)!`);
    } catch (err) {
      const cur = jobs.get(jobId);
      if (!cur) return;
      cur.status = err.message === "Job cancelled" ? "cancelled" : "paused_net";
      cur.error = err.message;
      cur.statusText = `${cur.status} at ${cur.elapsedSec.toFixed(1)}s`;
      persistStateNow();
      emitLog("ERR", err.message, jobId);
    } finally {
      clearInterval(ticker);
      jobControllers.delete(jobId);
    }
  })();
}

app.get("/logs", (req, res) => {
  res.writeHead(200, {
    "Content-Type": "application/x-ndjson; charset=utf-8",
    "Cache-Control": "no-store",
    "X-Content-Type-Options": "nosniff",
  });
  const since = Number(req.query.since || 0);
  const jobFilter = req.query.jobId ? String(req.query.jobId) : null;
  for (const entry of liveLogBuffer) {
    if (entry.at >= since && (!jobFilter || entry.jobId === jobFilter)) {
      res.write(`${JSON.stringify(entry)}\n`);
    }
  }
  const onLog = (entry) => {
    if (jobFilter && entry.jobId !== jobFilter) return;
    try { res.write(`${JSON.stringify(entry)}\n`); } catch (_) {}
  };
  logBus.on("log", onLog);
  const hb = setInterval(() => {
    try { res.write(`${JSON.stringify({ type: "ping", at: Date.now() })}\n`); } catch (_) {}
  }, 10000);
  req.on("close", () => {
    clearInterval(hb);
    logBus.off("log", onLog);
  });
});

app.get("/health", async (_req, res) => {
  let ollamaOk = false;
  try {
    const r = await fetch(`${OLLAMA_URL}/api/tags`);
    ollamaOk = r.ok;
  } catch (_) {}
  const netRes = await checkInternetVpnSafe();
  res.json({ ok: true, ollamaOk, internetOk: netRes.ok, port: PORT, jobs: jobs.size });
});

app.get("/state", (_req, res) => res.json({ ok: true, settings: savedSettings }));

app.post("/state", (req, res) => {
  const body = req.body || {};
  if (body.pin && String(body.pin) !== PIN) return res.status(401).json({ ok: false, error: "Invalid PIN" });
  const incoming = body.settings && typeof body.settings === "object" ? body.settings : body;
  savedSettings = {
    ...savedSettings,
    ...incoming,
    chatHistory: Array.isArray(incoming.chatHistory) ? incoming.chatHistory : savedSettings.chatHistory,
    buildHistory: Array.isArray(incoming.buildHistory) ? incoming.buildHistory : savedSettings.buildHistory,
    lastPrompt: incoming.lastPrompt !== undefined ? incoming.lastPrompt : savedSettings.lastPrompt,
  };
  schedulePersist(true);
  res.json({ ok: true, settings: savedSettings });
});

app.get("/active-job", (_req, res) => {
  res.json({ ok: true, job: getLatestAnyJob() || null });
});

app.post("/resume/:jobId", (req, res) => {
  if (req.body?.pin && String(req.body.pin) !== PIN) return res.status(401).json({ ok: false, error: "Invalid PIN" });
  const job = jobs.get(req.params.jobId);
  if (!job) return res.status(404).json({ ok: false, error: "Job not found" });
  if (job.status !== "done" && job.status !== "cancelled") runJobPipeline(job.jobId);
  res.json({ ok: true, job });
});

app.post("/cancel/:jobId", (req, res) => {
  const job = jobs.get(req.params.jobId);
  if (!job) return res.status(404).json({ ok: false, error: "Job not found" });
  job.status = "cancelled";
  abortActiveOllama(job.jobId);
  persistStateNow();
  res.json({ ok: true, job });
});

app.get("/local-models", async (_req, res) => {
  try {
    const r = await fetch(`${OLLAMA_URL}/api/tags`);
    const data = await r.json();
    res.json({ ok: true, models: (data.models || []).map((m) => m.name), limits: MODEL_SCRIPT_LIMITS });
  } catch (err) {
    res.status(502).json({ ok: false, error: err.message, models: [], limits: MODEL_SCRIPT_LIMITS });
  }
});

app.post("/scan-game", (req, res) => {
  if (req.body?.pin && String(req.body.pin) !== PIN) return res.status(401).json({ ok: false, error: "Invalid PIN" });
  res.json({ ok: true, summary: req.body?.studioContext?.summary || "Scanned.", questions: [] });
});

app.post("/generate", async (req, res) => {
  const body = req.body || {};
  if (body.pin && String(req.body.pin) !== PIN) return res.status(401).json({ ok: false, error: "Invalid PIN" });

  const prompt = String(body.prompt || "");
  const model = body.model || savedSettings.localModel || "qwen2.5-coder:1.5b";
  const seed = Number(body.variationSeed) || randomSeed();
  const rigType = detectRigFromPrompt(prompt, body.rigType || "R6");
  const action = body.action === "chat" ? "chat" : detectActionFromPrompt(prompt);
  const speedMode = body.speedMode === "smart" ? "smart" : "fast";
  const scriptCount = clampMultiScriptCount(model, body.multiScriptCount);
  const targetLines = Math.min(MAX_LINES_PER_SCRIPT, Math.max(150, Number(body.targetLines) || (action === "upgrade" ? 1000 : 600)));
  const previousBuild = action === "upgrade" ? (savedSettings.buildHistory?.[0]?.payload || null) : null;

  savedSettings = {
    ...savedSettings,
    providerMode: body.mode || savedSettings.providerMode,
    localModel: model,
    speedMode,
    multiScriptCount: scriptCount,
    lastPrompt: prompt || savedSettings.lastPrompt,
    chatHistory: Array.isArray(body.history) && body.history.length > 0 ? body.history : savedSettings.chatHistory,
  };
  schedulePersist(true);

  if (action === "chat") {
    try {
      emitLog("CHAT", `You: ${prompt}`);
      const chatJobId = `chat_${crypto.randomUUID()}`;
      jobs.set(chatJobId, { jobId: chatJobId, status: "running", elapsedSec: 0, lastHeartbeat: Date.now() });
      const chatPrompt = [
        `User message: ${prompt}`,
        "Respond concisely as AMRORO, your Roblox Studio AI assistant for Luau scripts, parts, modules, GUIs, VFX, and SFX.",
      ].join("\n");
      const rawReply = await streamOllamaWithRecovery(
        chatJobId,
        model,
        chatPrompt,
        AMRORO_SYSTEM_PROMPT,
        makeChatOptions(seed, speedMode),
        "CHAT",
        null,
        "",
        false
      );
      jobs.delete(chatJobId);
      const reply = enforceAmroroIdentity(rawReply) || "I am AMRORO, your Roblox Studio AI assistant.";
      emitLog("CHAT", `AMRORO: ${reply}`);
      return res.json({ ok: true, variationSeed: seed, response: { message: reply } });
    } catch (err) {
      emitLog("ERR", err.message);
      return res.status(500).json({ ok: false, error: err.message });
    }
  }

  const jobId = `job_${crypto.randomUUID()}`;
  const job = {
    jobId,
    status: "running",
    statusText: `Step 1/2: AMRORO Layout (${rigType}) — 0.0s`,
    steps: ["layout", "scripts", "validate"],
    completedSteps: 1,
    elapsedSec: 0,
    tokens: 0,
    lastHeartbeat: Date.now(),
    pausedReason: null,
    layout: null,
    scripts: [],
    draftLayout: null,
    draftScript: null,
    draftCurrent: null,
    result: null,
    error: null,
    meta: { prompt, model, rigType, speedMode, seed, scriptCount, action, targetLines, previousBuild },
  };
  jobs.set(jobId, job);
  emitLog("GEN", `Prompt: ${prompt} (${rigType}, ${action})`, jobId);
  persistStateNow();
  runJobPipeline(jobId);
  res.json({ ok: true, jobId, variationSeed: seed, rigType, action, scriptCount, targetLines });
});

app.get("/status/:jobId", (req, res) => {
  const job = jobs.get(req.params.jobId);
  if (!job) return res.status(404).json({ status: "error", error: "Job not found" });
  res.json(job);
});

process.on("uncaughtException", (err) => {
  emitLog("FATAL", `uncaughtException: ${err && err.stack ? err.stack : err}`);
});

process.on("unhandledRejection", (err) => {
  emitLog("FATAL", `unhandledRejection: ${err && err.stack ? err.stack : err}`);
});

process.on("SIGINT", () => {
  for (const id of jobControllers.keys()) abortActiveOllama(id);
  persistStateNow();
  process.exit(0);
});

const server = app.listen(PORT, HOST, () => {
  emitLog("SERVER", `AMRORO AI Pro Server running on http://localhost:${PORT} (127.0.0.1:${PORT})`);
  emitLog("SERVER", `State file: ${STATE_FILE} | Loaded jobs: ${jobs.size}`);
});

server.on("error", (err) => {
  emitLog("SERVER ERROR", `${err.code || ""} ${err.message}`);
});
