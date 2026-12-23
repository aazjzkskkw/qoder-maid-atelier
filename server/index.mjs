// Qwen 公主皮肤 — MCP server (stdio, line-delimited JSON-RPC).
// Spawns the WPF overlay in ../overlay (skins the Qoder main window) and exposes
// a small config/control surface for it. Everything is local; no network.

import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { spawn, spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const SERVER_INFO = { name: "qoder-maid-atelier", version: "0.1.0" };
const OVERLAY_SCRIPT = fileURLToPath(new URL("../overlay/maid-overlay.ps1", import.meta.url));
const OVERLAY_LOG = path.join(os.tmpdir(), "qoder-maid-atelier-overlay.log");
const OVERLAY_PID = path.join(os.tmpdir(), "qoder-maid-atelier-overlay.pid");
const CONFIG_PATH = process.env.QODER_MAID_CONFIG || path.join(os.homedir(), ".qoder-cn", "maid-atelier.json");
const OVERLAY_ENABLED = process.platform === "win32" && !process.env.QODER_MAID_NO_OVERLAY;

const LAYER_KEYS = ["frame", "banner", "rail", "maids"];
const BG_KEYS = ["tint", "pattern", "silk", "paper"];
const DEFAULT_CONFIG = { bg: "tint,silk", bgOpacity: 0.32, only: "frame,banner,rail,maids" };

// "none" / "all" must stand alone; otherwise every entry has to be a known key.
function parseList(value, allowed) {
  const parts = String(value).toLowerCase().split(",").map((s) => s.trim()).filter(Boolean);
  if (parts.length === 0) return "none";
  if (parts.length === 1 && (parts[0] === "none" || parts[0] === "all")) return parts[0];
  const out = [];
  for (const part of parts) {
    if (!allowed.includes(part)) return null;
    if (!out.includes(part)) out.push(part);
  }
  return out.join(",");
}

function sanitize(raw) {
  const cfg = { ...DEFAULT_CONFIG };
  const only = parseList(raw.only ?? cfg.only, LAYER_KEYS);
  if (only !== null) cfg.only = only;
  const bg = parseList(raw.bg ?? cfg.bg, BG_KEYS);
  if (bg !== null) cfg.bg = bg;
  const op = Number(raw.bgOpacity);
  if (Number.isFinite(op)) cfg.bgOpacity = Math.min(1, Math.max(0, Math.round(op * 100) / 100));
  return cfg;
}

function loadConfig() {
  try {
    return sanitize(JSON.parse(fs.readFileSync(CONFIG_PATH, "utf8")));
  } catch {
    return { ...DEFAULT_CONFIG };
  }
}

function saveConfig(cfg) {
  fs.mkdirSync(path.dirname(CONFIG_PATH), { recursive: true });
  fs.writeFileSync(CONFIG_PATH, `${JSON.stringify(cfg, null, 2)}\n`);
  return cfg;
}

let overlayChild = null;

function powershellExe() {
  const systemRoot = process.env.SystemRoot || process.env.windir || "C:\\Windows";
  return path.join(systemRoot, "System32", "WindowsPowerShell", "v1.0", "powershell.exe");
}

function appendLog(line) {
  try {
    if (fs.existsSync(OVERLAY_LOG) && fs.statSync(OVERLAY_LOG).size > 256 * 1024) fs.truncateSync(OVERLAY_LOG, 0);
    fs.appendFileSync(OVERLAY_LOG, `[${new Date().toISOString()}] ${line}\n`);
  } catch {
    // logging must never break the server
  }
}

function readPidFile() {
  try {
    const n = Number(fs.readFileSync(OVERLAY_PID, "utf8").trim().split(/\r?\n/)[0]);
    return Number.isInteger(n) && n > 0 ? n : null;
  } catch {
    return null;
  }
}

function pidAlive(pid) {
  if (!pid) return false;
  try {
    process.kill(pid, 0);
    return true;
  } catch {
    return false;
  }
}

function overlayState() {
  const pid = readPidFile();
  const childPid = overlayChild && overlayChild.exitCode === null ? overlayChild.pid : null;
  const running = pidAlive(pid) || pidAlive(childPid);
  return { running, pid: running ? (pidAlive(pid) ? pid : childPid) : null };
}

function startOverlay(cfg) {
  if (!OVERLAY_ENABLED) return;
  if (overlayState().running) return;
  const args = [
    "-NoProfile", "-ExecutionPolicy", "Bypass", "-STA", "-WindowStyle", "Hidden",
    "-File", OVERLAY_SCRIPT,
    "-Only", cfg.only,
    "-Bg", cfg.bg,
    "-BgOpacity", String(cfg.bgOpacity),
  ];
  try {
    const child = spawn(powershellExe(), args, { stdio: "ignore", windowsHide: true });
    overlayChild = child;
    appendLog(`spawned overlay pid=${child.pid}`);
    child.on("error", (error) => appendLog(`spawn error: ${error?.message ?? error}`));
    child.on("exit", (code) => {
      if (overlayChild === child) overlayChild = null;
      appendLog(`overlay exited code=${code}`);
    });
    child.unref();
  } catch (error) {
    appendLog(`spawn failed: ${error?.message ?? error}`);
  }
}

// Runs the script's own -Stop path: kills the pid-file process and removes the pid file.
function stopOverlay() {
  try {
    spawnSync(powershellExe(), ["-NoProfile", "-ExecutionPolicy", "Bypass", "-File", OVERLAY_SCRIPT, "-Stop"], {
      windowsHide: true,
      timeout: 8000,
    });
  } catch {
    // best effort
  }
  if (overlayChild) {
    try {
      overlayChild.kill();
    } catch {
      // already gone
    }
    overlayChild = null;
  }
}

function restartOverlay(cfg) {
  stopOverlay();
  startOverlay(cfg);
}

function describeState(cfg) {
  const state = overlayState();
  return `皮肤设置：背景 ${cfg.bg}；壁纸透明度 ${cfg.bgOpacity}；图层 ${cfg.only}；叠加层${state.running ? `运行中（pid ${state.pid}）` : "未运行"}。`;
}

const tools = [
  {
    name: "maid_skin_config",
    title: "Qwen 公主皮肤设置",
    description:
      "读取或修改 Qoder 主窗口皮肤（Qwen 公主）的设置：bg 为背景图层组合（tint 薄纱渐变 / pattern 星纹底纹 / silk 四角星芒 / paper 全幅壁纸，none 关闭，all 全部，可逗号组合如 tint,silk）；bgOpacity 为壁纸透明度 0~1（默认 0.32）；only 为显示的皮肤层（frame 细金线边框 / banner 顶部横幅 / rail 左侧圆窗头像与竖排字 / maids 右下角立绘与「换」按钮，none 全关，all 全开）。传 reset=true 恢复默认。修改后叠加层立即重启生效；不传参数只读取当前设置。" +
      " Read or update the Qwen princess skin: bg (tint gradient / pattern star texture / silk corner sparkles / paper full wallpaper, none/all or comma combo), bgOpacity 0..1 (default 0.32), only (frame/banner/rail/maids, none/all); reset=true restores defaults; no arguments just reads.",
    inputSchema: {
      type: "object",
      properties: {
        bg: { type: "string" },
        bgOpacity: { type: "number", minimum: 0, maximum: 1 },
        only: { type: "string" },
        reset: { type: "boolean" },
      },
      additionalProperties: false,
    },
    annotations: { readOnlyHint: false },
  },
  {
    name: "maid_skin_control",
    title: "Qwen 公主皮肤开关",
    description:
      "控制 Qoder 主窗口皮肤叠加层：action 为 start（启动）/ stop（停止）/ restart（重启）/ status（查看运行状态）。" +
      " Control the skin overlay: action is start / stop / restart / status.",
    inputSchema: {
      type: "object",
      properties: {
        action: { type: "string", enum: ["start", "stop", "restart", "status"] },
      },
      required: ["action"],
      additionalProperties: false,
    },
    annotations: { readOnlyHint: false },
  },
];

const reply = (message) => process.stdout.write(`${JSON.stringify({ jsonrpc: "2.0", ...message })}\n`);

const toolError = (id, text) => reply({ id, result: { isError: true, content: [{ type: "text", text }] } });
const toolOk = (id, text, structured) =>
  reply({ id, result: { content: [{ type: "text", text }], structuredContent: structured } });

async function handle(request) {
  if (!request || request.jsonrpc !== "2.0" || typeof request.method !== "string") {
    return reply({ id: null, error: { code: -32600, message: "Invalid request" } });
  }
  if (request.id === undefined) return;
  const { id, method, params = {} } = request;
  const fail = (code, message) => reply({ id, error: { code, message } });
  if (!params || typeof params !== "object" || Array.isArray(params)) return fail(-32602, "Parameters must be an object");
  switch (method) {
    case "initialize":
      return reply({
        id,
        result: {
          protocolVersion: ["2024-11-05", "2025-03-26", "2025-06-18", "2025-11-25"].includes(params.protocolVersion)
            ? params.protocolVersion
            : "2025-11-25",
          capabilities: { tools: {} },
          serverInfo: SERVER_INFO,
        },
      });
    case "ping":
      return reply({ id, result: {} });
    case "tools/list":
      return reply({ id, result: { tools } });
    case "tools/call": {
      const args = params.arguments ?? {};
      if (!args || typeof args !== "object" || Array.isArray(args)) return fail(-32602, "Tool arguments must be an object");
      const { name } = params;
      try {
        if (name === "maid_skin_config") {
          const keys = Object.keys(args);
          if (keys.some((key) => !["bg", "bgOpacity", "only", "reset"].includes(key))) {
            return toolError(id, "参数无效：只支持 bg、bgOpacity、only、reset。");
          }
          if (args.bg !== undefined && (typeof args.bg !== "string" || parseList(args.bg, BG_KEYS) === null)) {
            return toolError(id, `参数无效：bg 只能是 ${BG_KEYS.join(" / ")} 的组合，或 none / all。`);
          }
          if (args.only !== undefined && (typeof args.only !== "string" || parseList(args.only, LAYER_KEYS) === null)) {
            return toolError(id, `参数无效：only 只能是 ${LAYER_KEYS.join(" / ")} 的组合，或 none / all。`);
          }
          if (args.bgOpacity !== undefined && (typeof args.bgOpacity !== "number" || !Number.isFinite(args.bgOpacity) || args.bgOpacity < 0 || args.bgOpacity > 1)) {
            return toolError(id, "参数无效：bgOpacity 必须是 0~1 的数字。");
          }
          if (args.reset !== undefined && typeof args.reset !== "boolean") {
            return toolError(id, "参数无效：reset 必须是布尔值。");
          }
          const dirty = args.reset === true || args.bg !== undefined || args.bgOpacity !== undefined || args.only !== undefined;
          let cfg;
          if (args.reset === true) {
            cfg = saveConfig({ ...DEFAULT_CONFIG });
            restartOverlay(cfg);
          } else if (!dirty) cfg = loadConfig();
          else {
            cfg = saveConfig(sanitize({ ...loadConfig(), ...args }));
            restartOverlay(cfg);
          }
          return toolOk(id, describeState(cfg), { config: cfg, overlay: overlayState() });
        }
        if (name === "maid_skin_control") {
          const keys = Object.keys(args);
          if (keys.length !== 1 || keys[0] !== "action" || !["start", "stop", "restart", "status"].includes(args.action)) {
            return toolError(id, "参数无效：action 只能是 start / stop / restart / status。");
          }
          const cfg = loadConfig();
          if (args.action === "start") startOverlay(cfg);
          else if (args.action === "stop") stopOverlay();
          else if (args.action === "restart") restartOverlay(cfg);
          return toolOk(id, describeState(cfg), { config: cfg, overlay: overlayState() });
        }
        return toolError(id, "未知工具。");
      } catch (error) {
        return toolError(id, `操作失败：${String(error?.message ?? error)}`);
      }
    }
    default:
      return fail(-32601, "Method not supported");
  }
}

const maxLineBytes = 256 * 1024;
let buffer = Buffer.alloc(0);
process.stdin.on("data", (chunk) => {
  buffer = Buffer.concat([buffer, chunk]);
  let end;
  while ((end = buffer.indexOf(10)) !== -1) {
    const line = buffer.subarray(0, end);
    buffer = buffer.subarray(end + 1);
    if (line.length > maxLineBytes) {
      process.stderr.write("Request exceeds budget\n");
      process.exit(1);
    }
    if (!line.toString("utf8").trim()) continue;
    try {
      handle(JSON.parse(line.toString("utf8"))).catch((error) => process.stderr.write(`${String(error?.message ?? error)}\n`));
    } catch {
      reply({ id: null, error: { code: -32700, message: "Invalid JSON" } });
    }
  }
  if (buffer.length > maxLineBytes) {
    process.stderr.write("Request exceeds budget\n");
    process.exit(1);
  }
});

let exiting = false;
function cleanup() {
  if (exiting) return;
  exiting = true;
  if (overlayChild) stopOverlay();
}
process.stdin.on("end", () => {
  cleanup();
  process.exit(0);
});
process.on("exit", cleanup);
process.on("SIGINT", () => {
  cleanup();
  process.exit(0);
});
process.on("SIGTERM", () => {
  cleanup();
  process.exit(0);
});

if (OVERLAY_ENABLED) startOverlay(loadConfig());
