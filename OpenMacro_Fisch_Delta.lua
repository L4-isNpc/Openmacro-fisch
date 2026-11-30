--[[
================================================================================
 OpenMacro Fisch - Delta Android Edition   (UNOFFICIAL community port)
 Version 0.2.63-delta.4   Status: early in-game test only (see FEATURE_MATRIX.md)
================================================================================
 SPDX-License-Identifier: AGPL-3.0-only

 This is a DERIVATIVE WORK of "OpenMacro XTernal v0.2.63"
   Copyright (c) 2026 (@anorexc).  Licensed under AGPL-3.0-only.
 It is NOT an official OpenMacro release and is not endorsed by its authors.
 Original credits: designed and developed by Misery (@anorexc);
 maintained by Shinkting (@Invermatic1).

 Behaviour (reel PWM/PID balancing, cast/shake phases, task queue, Appraise,
 Totem, Sovereign Recharge, rod controllers) is adapted from the original
 AutoHotkey sources, redesigned around Roblox's own Instance API instead of
 Windows process-memory reading. Auto Harpoon / Auto Spear are new.

 NOTICE (reproduced from the original project, as its license requires):
   - retain this NOTICE and reproduce it in accompanying documentation and/or
     a user-visible About/Credits location (see Settings > About);
   - retain all copyright, license and authorship notices;
   - make the complete Corresponding Source available under AGPL-3.0.
 This single .lua file IS the complete corresponding source of this port.
 Full license text: https://www.gnu.org/licenses/agpl-3.0.txt (LICENSE file
 is shipped alongside this script).

 No telemetry. No device identifiers. No anti-cheat bypass. Network use is
 limited to the Discord webhook URL YOU enter (optional, off by default).
 Using any executor violates the Roblox Terms of Use: your account may be
 actioned. You use this at your own risk.
================================================================================
]]

local OM_VERSION = "0.2.63-delta.4"
local typeof = typeof or type
local ENV = (type(getgenv) == "function" and getgenv()) or _G
local OM = { version = OM_VERSION, alive = true, cleanups = {} }

--------------------------------------------------------------------------------
-- Util (portable: Luau + Lua 5.4 subset, no Luau-only builtins)
--------------------------------------------------------------------------------
local U = {}
U.unpack = table.unpack or unpack
function U.ms() return os.clock() * 1000 end
function U.clamp(v, lo, hi) if v < lo then return lo elseif v > hi then return hi end return v end
function U.round(v, p) local m = 10 ^ (p or 0); return math.floor(v * m + 0.5) / m end
function U.isNum(v) return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge end
function U.trim(s) s = tostring(s or ""); s = s:gsub("^%s+", ""); s = s:gsub("%s+$", ""); return s end
function U.lower(s) return string.lower(tostring(s or "")) end
function U.contains(h, n)
  if n == nil or n == "" then return false end
  return string.find(string.lower(tostring(h or "")), string.lower(n), 1, true) ~= nil
end
function U.normText(s)
  s = tostring(s or ""); s = s:gsub("<[^>]+>", ""); s = s:gsub("[\r\n]", " "); s = s:gsub("%s+", " ")
  return string.lower(U.trim(s))
end
function U.find(t, v) for i = 1, #t do if t[i] == v then return i end end return nil end
function U.split(s, sep)
  local out = {}
  for part in string.gmatch(tostring(s or "") .. sep, "(.-)" .. sep:gsub("%p", "%%%0")) do
    part = U.trim(part); if part ~= "" then out[#out + 1] = part end
  end
  return out
end
function U.copy(t)
  if type(t) ~= "table" then return t end
  local o = {}; for k, v in pairs(t) do o[k] = U.copy(v) end; return o
end
function U.fmtDur(sec)
  sec = math.max(0, math.floor(sec or 0)); local h, m, s = math.floor(sec / 3600), math.floor(sec % 3600 / 60), sec % 60
  if h > 0 then return string.format("%dh %dm %ds", h, m, s) end
  if m > 0 then return string.format("%dm %ds", m, s) end
  return string.format("%ds", s)
end
function U.fmtInt(n)
  local s = tostring(math.floor(math.abs(n or 0))); local out = ""
  while #s > 3 do out = "," .. s:sub(-3) .. out; s = s:sub(1, -4) end
  return ((n or 0) < 0 and "-" or "") .. s .. out
end
function U.hexColor(hex, fb)
  hex = tostring(hex or ""):gsub("#", "")
  if #hex ~= 6 or not hex:match("^%x+$") then return fb end
  return Color3.fromRGB(tonumber(hex:sub(1, 2), 16), tonumber(hex:sub(3, 4), 16), tonumber(hex:sub(5, 6), 16))
end
function U.safeName(n)
  n = U.trim(tostring(n or "")):gsub("[^%w _%-]", ""); n = U.trim(n)
  return n:sub(1, 32)
end
function U.cleanup(fn) OM.cleanups[#OM.cleanups + 1] = fn end

--------------------------------------------------------------------------------
-- Env: services + executor capability probing (nothing is assumed)
--------------------------------------------------------------------------------
local Env = { caps = {}, order = {}, svc = {} }
function Env.service(name)
  if Env.svc[name] ~= nil then return Env.svc[name] or nil end
  local ok, s = pcall(function() return game:GetService(name) end)
  Env.svc[name] = ok and s or false
  return ok and s or nil
end
function Env.fn(name) local v = ENV[name]; if type(v) == "function" then return v end return nil end
local function cap(name, ok, note)
  if Env.caps[name] == nil then Env.order[#Env.order + 1] = name end
  Env.caps[name] = { ok = ok and true or false, note = note or "" }
end
function Env.hasMethod(obj, m)
  if obj == nil then return false end
  local ok, f = pcall(function() return obj[m] end)
  return ok and type(f) == "function"
end
function Env.probe()
  Env.Players = Env.service("Players"); Env.RunService = Env.service("RunService")
  Env.UIS = Env.service("UserInputService"); Env.GuiService = Env.service("GuiService")
  Env.Http = Env.service("HttpService"); Env.RS = Env.service("ReplicatedStorage")
  Env.Workspace = Env.service("Workspace"); Env.CoreGui = Env.service("CoreGui")
  Env.VIM = Env.service("VirtualInputManager"); Env.VUser = Env.service("VirtualUser")
  Env.Market = Env.service("MarketplaceService")
  Env.writefile, Env.readfile, Env.isfile = Env.fn("writefile"), Env.fn("readfile"), Env.fn("isfile")
  Env.isfolder, Env.makefolder, Env.listfiles = Env.fn("isfolder"), Env.fn("makefolder"), Env.fn("listfiles")
  Env.delfile, Env.gethui = Env.fn("delfile"), Env.fn("gethui")
  Env.setclipboard = Env.fn("setclipboard") or Env.fn("toclipboard")
  Env.firesignal, Env.fireprompt = Env.fn("firesignal"), Env.fn("fireproximityprompt")
  Env.request = Env.fn("request") or Env.fn("http_request")
  if not Env.request and type(ENV.syn) == "table" and type(ENV.syn.request) == "function" then Env.request = ENV.syn.request end
  local idf = Env.fn("identifyexecutor"); Env.executor = "unknown"
  if idf then local ok, a, b = pcall(idf); if ok and a then Env.executor = tostring(a) .. (b and (" " .. tostring(b)) or "") end end
  cap("Players/LocalPlayer", Env.Players ~= nil and Env.Players.LocalPlayer ~= nil, "required")
  cap("RunService", Env.RunService ~= nil, "required")
  cap("HttpService:JSON", Env.Http ~= nil and Env.hasMethod(Env.Http, "JSONEncode"), "config + webhook")
  cap("VirtualInputManager mouse", Env.hasMethod(Env.VIM, "SendMouseButtonEvent"), "holds/clicks")
  cap("VirtualInputManager touch", Env.hasMethod(Env.VIM, "SendTouchEvent"), "touch fallback")
  cap("VirtualInputManager key", Env.hasMethod(Env.VIM, "SendKeyEvent"), "keys (Tranquility, inventory)")
  cap("VirtualUser (anti-AFK)", Env.hasMethod(Env.VUser, "CaptureController"), "anti-AFK")
  cap("file persistence", Env.writefile ~= nil and Env.readfile ~= nil and Env.isfile ~= nil, "settings/profiles")
  cap("folders (listfiles)", Env.makefolder ~= nil and Env.isfolder ~= nil and Env.listfiles ~= nil, "profile list")
  cap("http request()", Env.request ~= nil, "Discord webhook")
  cap("setclipboard", Env.setclipboard ~= nil, "export convenience")
  cap("gethui", Env.gethui ~= nil, "GUI parent (else CoreGui/PlayerGui)")
  cap("firesignal", Env.firesignal ~= nil, "UI-click fallback")
  cap("fireproximityprompt", Env.fireprompt ~= nil, "Appraiser prompt fallback")
  cap("screen capture / image recognition", false, "UNSUPPORTED: not needed, Instance tree is read directly")
end

--------------------------------------------------------------------------------
-- Log + Stats
--------------------------------------------------------------------------------
local Log = { lines = {}, max = 120, debug = false }
function Log.add(level, msg)
  if level == "debug" and not Log.debug then return end
  Log.lines[#Log.lines + 1] = string.format("[%s] %s", level, tostring(msg))
  if #Log.lines > Log.max then table.remove(Log.lines, 1) end
end
function Log.info(m) Log.add("info", m) end
function Log.warn(m) Log.add("warn", m) end
function Log.err(m) Log.add("error", m) end
function Log.dbg(m) Log.add("debug", m) end

local Stats = {}
function Stats.reset()
  Stats.caught, Stats.lost, Stats.castTimeouts, Stats.totemPops = 0, 0, 0, 0
  Stats.activeMs, Stats.startedAt, Stats.faults = 0, 0, 0
  Stats.harpoon = { shots = 0, hits = 0, misses = 0, pulls = 0, errors = 0, blocked = 0, last = "---" }
  Stats.spear = { pokes = 0, minigames = 0, completed = 0, failed = 0, errors = 0 }
  Stats.appraise = { rolls = 0, found = 0, failed = 0, spent = 0 }
  Stats.recharge = { rounds = 0, failures = 0 }
end
Stats.reset()
function Stats.rate() local t = Stats.caught + Stats.lost; return t > 0 and Stats.caught / t * 100 or 0 end

--------------------------------------------------------------------------------
-- Config: schema-driven profile settings + global settings, persisted if possible
--------------------------------------------------------------------------------
local Cfg = { DIR = "OpenMacroFisch", profile = {}, global = {}, dirty = false, persistent = false, active = "" }
-- t: int|num|bool|str|enum ; profile settings travel with profiles (like the original `main`)
Cfg.SCHEMA = {
  { "update_rate", "int", 21, 1, 35, "Update rate (ms)" },
  { "prediction_strength", "num", 7.5, 1, 20, "Prediction strength" },
  { "neutral_duty_cycle", "num", 0.5, 0.2, 0.6, "Neutral duty cycle" },
  { "close_threshold", "num", 0.01, 0.01, 0.1, "Close threshold" },
  { "velocity_damping", "int", 38, 10, 60, "Velocity damping" },
  { "proportional_gain", "num", 0.42, 0.1, 1.5, "Proportional gain" },
  { "derivative_gain", "num", 0.55, 0, 1, "Derivative gain" },
  { "edge_boundary", "num", 0.1, 0.02, 0.3, "Edge boundary" },
  { "cast_mode", "enum", "short", { "perfect", "short", "custom" }, nil, "Cast mode" },
  { "cast_power_custom", "num", 96, 1, 100, "Custom cast power %" },
  { "cast_timeout_ms", "int", 15000, 5000, 120000, "Cast timeout (ms)" },
  { "pre_cast_delay_ms", "int", 0, 0, 10000, "Cycle start delay (ms)" },
  { "post_cast_delay_ms", "int", 150, 0, 5000, "Post-cast delay (ms)" },
  { "cast_on_timeout", "bool", true, nil, nil, "Retry cast on timeout" },
  { "fishing_action_delay_ms", "int", 0, 0, 1000, "Min action delay (ms)" },
  { "completion_threshold", "num", 99.7, 0, 100, "Completion threshold %" },
  { "shake_interval_ms", "int", 25, 10, 500, "Shake interval (ms)" },
  { "shake_method", "enum", "click", { "click", "nav", "signal" }, nil, "Shake method" },
  { "reel_read_mode", "enum", "scale", { "scale", "absolute" }, nil, "Reel read mode" },
  { "rod_name_override", "str", "", nil, nil, "Rod tool name (blank=auto)" },
  { "auto_appraise_mutation", "str", "Mythical", nil, nil, "Desired mutation" },
  { "auto_totem_enabled", "bool", false, nil, nil, "Auto Totem" },
  { "public_server_enabled", "bool", false, nil, nil, "Public server mode" },
  { "auto_totem_name", "str", "Aurora Totem", nil, nil, "Totem" },
  { "auto_totem_mode", "enum", "expire", { "expire", "interval" }, nil, "Totem use mode" },
  { "auto_totem_interval_sec", "int", 900, 1, 86400, "Totem interval (s)" },
  { "sovereign_recharge_enabled", "bool", false, nil, nil, "Sovereign Recharge" },
  { "sovereign_recharge_relic", "str", "Enchant Relic", nil, nil, "Relic" },
  { "sovereign_recharge_min_percent", "num", 95, 0, 100, "Recharge below %" },
  { "sovereign_recharge_max_percent", "num", 100, 0, 100, "Recharge up to %" },
  -- Auto Harpoon (new; defaults from researched gun table, see RESEARCH_NOTES.md)
  { "harpoon_enabled", "bool", false, nil, nil, "Auto Harpoon" },
  { "harpoon_target_source", "enum", "highlight", { "highlight", "names" }, nil, "Target source" },
  { "harpoon_name_filter", "str", "", nil, nil, "Include names (comma)" },
  { "harpoon_name_exclude", "str", "", nil, nil, "Exclude names (comma)" },
  { "harpoon_target_priority", "enum", "nearest", { "nearest", "crosshair" }, nil, "Target priority" },
  { "harpoon_range_override", "num", 0, 0, 300, "Range override (0=per gun)" },
  { "harpoon_range_margin", "num", 0.92, 0.5, 1, "Range safety margin" },
  { "harpoon_max_range", "int", 500, 10, 500, "Maximum range cap (studs; long shots hit terrain)" },
  { "harpoon_block_after_misses", "int", 3, 0, 20, "Block a target after N misses (0 = never)" },
  { "harpoon_cooldown_override_s", "num", 0, 0, 30, "Cooldown override (0=per gun)" },
  { "harpoon_aim_method", "enum", "camera", { "camera", "cursor", "none" }, nil, "Aim method" },
  { "harpoon_aim_lead_s", "num", 0, 0, 1, "Aim lead (s)" },
  { "harpoon_hold_aim", "bool", false, nil, nil, "Hold aim button (PC style)" },
  { "harpoon_hit_window_s", "num", 2.5, 0.5, 8, "Hit window (s)" },
  { "harpoon_pull_enabled", "bool", true, nil, nil, "Auto PULL clicks" },
  { "harpoon_pull_interval_ms", "int", 70, 30, 500, "PULL click interval (ms)" },
  { "harpoon_click_curse", "bool", false, nil, nil, "Also click CURSE buttons" },
  { "harpoon_max_pull_s", "num", 25, 3, 90, "Max PULL time (s)" },
  { "harpoon_retry_delay_s", "num", 1, 0.2, 10, "Retry delay after miss (s)" },
  -- Auto Spear (heuristic: sources disagree; every value is user-tunable)
  { "spear_enabled", "bool", false, nil, nil, "Auto Spear" },
  { "spear_target_source", "enum", "highlight", { "highlight", "names" }, nil, "Target source" },
  { "spear_name_filter", "str", "", nil, nil, "Include names (comma)" },
  { "spear_name_exclude", "str", "", nil, nil, "Exclude names (comma)" },
  { "spear_target_priority", "enum", "nearest", { "nearest", "crosshair" }, nil, "Target priority" },
  { "spear_range_studs", "num", 10, 1, 80, "Poke range (studs, ASSUMED)" },
  { "spear_approach", "bool", false, nil, nil, "Walk toward target" },
  { "spear_input_mode", "enum", "left", { "left", "alternate" }, nil, "Minigame input" },
  { "spear_click_interval_ms", "int", 80, 30, 500, "Minigame click interval (ms)" },
  { "spear_start_window_s", "num", 1.5, 0.5, 6, "Minigame start window (s)" },
  { "spear_minigame_max_s", "num", 10, 2, 40, "Minigame max (s)" },
  { "spear_cooldown_s", "num", 1.5, 0.3, 20, "Cooldown (s, ASSUMED)" },
}
Cfg.INDEX = {}
for _, e in ipairs(Cfg.SCHEMA) do Cfg.INDEX[e[1]] = e end
Cfg.LULLABY = { "Prismatic", "Quickening", "Strengthening", "Resistant", "Fortuitous" }
Cfg.THEMES = {
  Default = { "5aa9ff", "0b0d11", "f5f7fa", "2a2f3a" }, Crimson = { "ff4c4c", "1a0a0a", "f5e6e6", "3a1f1f" },
  Emerald = { "3ddfa0", "0a1512", "e6f5ef", "1f3a2d" }, Amber = { "ffb347", "15120a", "f5f0e6", "3a331f" },
  Lavender = { "b388ff", "120e18", "ede6f5", "2d1f3a" }, Arctic = { "88cfff", "e8edf2", "1a1e24", "c0c8d4" },
  Slate = { "78909c", "1e272e", "cfd8dc", "37474f" },
}
Cfg.THEME_ORDER = { "Default", "Crimson", "Emerald", "Amber", "Lavender", "Arctic", "Slate", "Custom" }
function Cfg.defaultGlobal()
  return {
    appearance = { theme = "Default", accent = "5aa9ff", bg = "0b0d11", text = "f5f7fa", border = "2a2f3a", scale = 1,
      w = 440, h = 320, x = 40, y = 40, px = 12, py = 56, minimized = false, min_on_start = true },
    webhook = { url = "", enabled = false, interval_min = 30, fish = true, rate = true, rod = true, config = true,
      totem = true, pops = true, runtime = true, timeouts = true, alert_totem = true },
    dev = { input_method = "auto", ui_click_method = "auto", hold_x = 0.5, hold_y = 0.5, click_dx = 0, click_dy = 0,
      anti_afk = true, debug = false, shake_path = "shakeui/safezone/button" },
    user = { lullaby_mode = "Prismatic" },
    last_config = "",
  }
end
function Cfg.sanitizeValue(e, v)
  local t = e[2]
  if t == "bool" then if type(v) == "boolean" then return v end return e[3] end
  if t == "int" or t == "num" then
    v = tonumber(v); if not U.isNum(v) then return e[3] end
    v = U.clamp(v, e[4], e[5]); if t == "int" then v = math.floor(v + 0.5) end; return v
  end
  if t == "enum" then if U.find(e[4], v) then return v end return e[3] end
  if type(v) == "string" then return v:sub(1, 200) end
  return e[3]
end
function Cfg.defaultProfile() local p = {}; for _, e in ipairs(Cfg.SCHEMA) do p[e[1]] = e[3] end return p end
function Cfg.sanitizeProfile(src)
  local p = {}
  src = type(src) == "table" and src or {}
  for _, e in ipairs(Cfg.SCHEMA) do p[e[1]] = Cfg.sanitizeValue(e, src[e[1]]) end
  if p.sovereign_recharge_max_percent < p.sovereign_recharge_min_percent then
    p.sovereign_recharge_max_percent = p.sovereign_recharge_min_percent
  end
  return p
end
function Cfg.get(k) return Cfg.profile[k] end
function Cfg.set(k, v)
  local e = Cfg.INDEX[k]; if not e then return end
  Cfg.profile[k] = Cfg.sanitizeValue(e, v); Cfg.dirty = true
end
function Cfg.mergeGlobal(dst, src, def)
  for k, dv in pairs(def) do
    local sv = type(src) == "table" and src[k] or nil
    if type(dv) == "table" then dst[k] = {}; Cfg.mergeGlobal(dst[k], sv, dv)
    elseif type(sv) == type(dv) then dst[k] = sv else dst[k] = dv end
  end
end
function Cfg.encode(t) local ok, s = pcall(function() return Env.Http:JSONEncode(t) end); return ok and s or nil end
function Cfg.decode(s) local ok, t = pcall(function() return Env.Http:JSONDecode(s) end); if ok and type(t) == "table" then return t end return nil end
function Cfg.fsOk() return Env.writefile ~= nil and Env.readfile ~= nil and Env.isfile ~= nil end
function Cfg.ensureDirs()
  if not (Env.makefolder and Env.isfolder) then return false end
  for _, d in ipairs({ Cfg.DIR, Cfg.DIR .. "/configs" }) do
    local ok, ex = pcall(Env.isfolder, d)
    if ok and not ex then pcall(Env.makefolder, d) end
  end
  return true
end
function Cfg.writeFile(path, text)
  if not Cfg.fsOk() then return false end
  Cfg.ensureDirs()
  local ok = pcall(Env.writefile, path, text); return ok
end
function Cfg.readFile(path)
  if not Cfg.fsOk() then return nil end
  local ok, ex = pcall(Env.isfile, path); if not (ok and ex) then return nil end
  local ok2, s = pcall(Env.readfile, path); if ok2 then return s end return nil
end
function Cfg.save()
  local data = { global = Cfg.global, main = Cfg.profile, schema = 1 }
  local s = Cfg.encode(data); if not s then return false end
  local ok = Cfg.writeFile(Cfg.DIR .. "/settings.json", s)
  if ok then Cfg.dirty = false end
  return ok
end
function Cfg.load()
  Cfg.persistent = Cfg.fsOk()
  local def = Cfg.defaultGlobal(); Cfg.global = {}
  local raw = Cfg.readFile(Cfg.DIR .. "/settings.json"); local data = raw and Cfg.decode(raw) or nil
  Cfg.mergeGlobal(Cfg.global, data and data.global, def)
  Cfg.profile = Cfg.sanitizeProfile(data and data.main)
  Cfg.active = Cfg.global.last_config or ""
  Log.debug = Cfg.global.dev.debug
  if raw and not data then Log.warn("settings.json unreadable; defaults used") end
end
function Cfg.profilePath(name) return Cfg.DIR .. "/configs/" .. name .. ".json" end
function Cfg.listProfiles()
  local out = {}
  if Env.listfiles then
    Cfg.ensureDirs()
    local ok, files = pcall(Env.listfiles, Cfg.DIR .. "/configs")
    if ok and type(files) == "table" then
      for _, f in ipairs(files) do local n = tostring(f):match("([^/\\]+)%.json$"); if n then out[#out + 1] = n end end
    end
  end
  table.sort(out); return out
end
function Cfg.saveProfile(name)
  name = U.safeName(name); if name == "" then return false, "invalid name" end
  local s = Cfg.encode({ config_version = 1, main = Cfg.profile }); if not s then return false, "JSON unavailable" end
  if not Cfg.writeFile(Cfg.profilePath(name), s) then return false, "file write unavailable (use Export)" end
  Cfg.active = name; Cfg.global.last_config = name; Cfg.dirty = true; return true
end
function Cfg.loadProfile(name)
  local raw = Cfg.readFile(Cfg.profilePath(name)); local t = raw and Cfg.decode(raw)
  if not t then return false, "not found / unreadable" end
  Cfg.profile = Cfg.sanitizeProfile(t.main); Cfg.active = name; Cfg.global.last_config = name; Cfg.dirty = true
  return true
end
function Cfg.newProfile(name)
  name = U.safeName(name); if name == "" then return false, "invalid name" end
  local old = Cfg.profile; Cfg.profile = Cfg.defaultProfile()
  local ok, e = Cfg.saveProfile(name); if not ok then Cfg.profile = old end
  return ok, e
end
function Cfg.deleteProfile(name)
  if not Env.delfile then return false, "delfile unsupported" end
  local ok = pcall(Env.delfile, Cfg.profilePath(name))
  if ok and Cfg.active == name then Cfg.active = ""; Cfg.global.last_config = "" end
  return ok
end
function Cfg.exportProfile() return Cfg.encode({ config_version = 1, main = Cfg.profile }) end  -- never includes webhook URL
function Cfg.importText(text, name)
  local t = Cfg.decode(text); if not t or type(t.main) ~= "table" then return false, "not a valid profile JSON" end
  local p = Cfg.sanitizeProfile(t.main)
  if name and name ~= "" then
    local old = Cfg.profile; Cfg.profile = p; local ok, e = Cfg.saveProfile(name); if not ok then Cfg.profile = old end; return ok, e
  end
  Cfg.profile = p; Cfg.dirty = true; return true
end

--------------------------------------------------------------------------------
-- Webhook (Discord only, user-entered URL, off by default, no identifiers sent)
--------------------------------------------------------------------------------
local Webhook = { lastSummary = 0 }
function Webhook.validUrl(u)
  u = tostring(u or "")
  return u:match("^https://discord%.com/api/webhooks/") or u:match("^https://discordapp%.com/api/webhooks/")
    or u:match("^https://ptb%.discord%.com/api/webhooks/") or u:match("^https://canary%.discord%.com/api/webhooks/")
end
function Webhook.post(title, lines, color)
  local w = Cfg.global.webhook
  if not (w.enabled and Webhook.validUrl(w.url)) then return false, "webhook disabled or URL invalid" end
  if not Env.request then return false, "no http request() function in this executor" end
  local c = U.hexColor(Cfg.global.appearance.accent, nil)
  local body = Cfg.encode({ embeds = { { title = title, description = table.concat(lines, "\n"),
    color = color or 0x5aa9ff, footer = { text = "OpenMacro Fisch (unofficial Delta port)" } } } })
  if not body then return false, "JSON unavailable" end
  local ok, res = pcall(Env.request, { Url = w.url, Method = "POST", Headers = { ["Content-Type"] = "application/json" }, Body = body })
  if not ok then return false, tostring(res) end
  local code = type(res) == "table" and (res.StatusCode or res.status_code) or nil
  if code and code >= 200 and code < 300 then return true end
  return false, "HTTP " .. tostring(code)
end
function Webhook.summaryLines(rodName)
  local w, l = Cfg.global.webhook, {}
  if w.runtime then l[#l + 1] = "**Session runtime:** " .. U.fmtDur(Stats.activeMs / 1000) end
  if w.fish then l[#l + 1] = "**Caught:** " .. Stats.caught; l[#l + 1] = "**Lost:** " .. Stats.lost end
  if w.rate then l[#l + 1] = string.format("**Success Rate:** %.1f%%", Stats.rate()) end
  if w.timeouts then l[#l + 1] = "**Cast Timeouts:** " .. Stats.castTimeouts end
  if w.pops then l[#l + 1] = "**Totems Popped:** " .. Stats.totemPops end
  if w.rod then l[#l + 1] = "**Rod:** " .. ((rodName and rodName ~= "") and rodName or "---") end
  if w.config then l[#l + 1] = "**Config:** " .. (Cfg.active ~= "" and Cfg.active or "---") end
  l[#l + 1] = string.format("**Harpoon:** %d shots / %d hits", Stats.harpoon.shots, Stats.harpoon.hits)
  l[#l + 1] = string.format("**Spear:** %d pokes / %d completed", Stats.spear.pokes, Stats.spear.completed)
  return l
end
function Webhook.maybeSummary(rodName)
  local w = Cfg.global.webhook; if not w.enabled then return end
  local now = U.ms()
  if Webhook.lastSummary > 0 and now - Webhook.lastSummary < math.max(1, w.interval_min) * 60000 then return end
  if Webhook.lastSummary == 0 then Webhook.lastSummary = now; return end
  Webhook.lastSummary = now
  task.spawn(function() Webhook.post("XTernal Summary", Webhook.summaryLines(rodName)) end)
end

--------------------------------------------------------------------------------
-- World: Instance-API access (replaces the original's process-memory walking)
--------------------------------------------------------------------------------
local W = {}
function W.player() return Env.Players and Env.Players.LocalPlayer end
function W.playerGui() local p = W.player(); return p and p:FindFirstChild("PlayerGui") end
function W.character() local p = W.player(); return p and p.Character end
function W.humanoid() local c = W.character(); return c and c:FindFirstChildOfClass("Humanoid") end
function W.root() local c = W.character(); return c and c:FindFirstChild("HumanoidRootPart") end
function W.camera() return Env.Workspace and Env.Workspace.CurrentCamera end
function W.path(root, path)
  local n = root
  for _, name in ipairs(path) do if not n then return nil end; n = n:FindFirstChild(name) end
  return n
end
function W.pathStr(root, s) return W.path(root, U.split(s, "/")) end
function W.text(inst) if inst and inst.Text ~= nil then return tostring(inst.Text) end return "" end
function W.visible(inst)
  local n, d = inst, 0
  while n and d < 40 do
    if n:IsA("ScreenGui") or n:IsA("BillboardGui") or n:IsA("SurfaceGui") then return n.Enabled ~= false end
    if n:IsA("GuiObject") and n.Visible == false then return false end
    n = n.Parent; d = d + 1
  end
  return inst ~= nil
end
function W.viewport() local c = W.camera(); return c and c.ViewportSize or Vector2.new(800, 400) end
function W.inset()
  local ok, a = pcall(function() return Env.GuiService:GetGuiInset() end)
  if ok and a then return a end
  return Vector2.new(0, 0)
end
-- screen point (VIM coordinate space) for the centre of a GuiObject, ScreenGui or BillboardGui
function W.guiPoint(inst)
  local d = Cfg.global.dev
  local bb = inst:FindFirstAncestorWhichIsA("BillboardGui")
  local ap, as = inst.AbsolutePosition, inst.AbsoluteSize
  if bb then
    local adornee, cam = bb.Adornee, W.camera()
    if not (adornee and cam) then return nil end
    local part = adornee:IsA("BasePart") and adornee or adornee:FindFirstChildWhichIsA("BasePart")
    if not part then return nil end
    local half = part.Size * 0.5
    local camOff = bb.StudsOffset + bb.ExtentsOffset * half
    local worldOff = bb.StudsOffsetWorldSpace + bb.ExtentsOffsetWorldSpace * half
    local anchor = part.Position + cam.CFrame:VectorToWorldSpace(camOff) + part.CFrame:VectorToWorldSpace(worldOff)
    local v, on = cam:WorldToViewportPoint(anchor)
    if not on then return nil end
    local cs = bb.AbsoluteSize
    return v.X - cs.X / 2 + ap.X + as.X / 2 + d.click_dx, v.Y - cs.Y / 2 + ap.Y + as.Y / 2 + d.click_dy
  end
  local sg = inst:FindFirstAncestorWhichIsA("ScreenGui")
  local inset = (sg and sg.IgnoreGuiInset) and Vector2.new(0, 0) or W.inset()
  local x, y = ap.X + as.X / 2 + inset.X + d.click_dx, ap.Y + as.Y / 2 + inset.Y + d.click_dy
  local vp = W.viewport()
  if x < 0 or y < 0 or x > vp.X or y > vp.Y then return nil end
  return x, y
end

--------------------------------------------------------------------------------
-- Tools: classification, equip, harpoon/spear tables
--------------------------------------------------------------------------------
local Tools = {}
-- Per-gun stats from the Fisch harpoon guide (v1.95): range studs, reload seconds. Unknown guns use the Steady values.
Tools.HARPOONS = {
  ["steady harpoon gun"] = { 64, 6 }, ["fungal harpoon gun"] = { 64, 5 }, ["relic piercer"] = { 90, 2.5 },
  ["trident striker"] = { 100, 2.5 }, ["frost biter"] = { 80, 3.5 }, ["great dream waker"] = { 128, 2.5 },
  ["crystal crasher"] = { 110, 2.5 },
}
Tools.SPEARS = { "flimsy spear", "mini spear", "steady spear", "barbed spear", "poison-tipped spear", "coral spear",
  "withered spear", "royal spear", "poseidon's spear", "prism spear", "artisan spear", "bone lance", "chitin piercer" }
Tools.SPECIAL_RODS = { "pinion", "bellona", "waraxe", "tranquility", "dreambreaker", "lullaby", "requiem", "stellarwave" }
function Tools.classify(name)
  local n = U.lower(name)
  if n == "" then return "none" end
  if Tools.HARPOONS[n] or n:find("harpoon", 1, true) then return "harpoon" end
  if U.find(Tools.SPEARS, n) or n:find("spear", 1, true) then return "spear" end
  if n:find("totem", 1, true) then return "totem" end
  if n:find("relic", 1, true) or n:find("song of the deep", 1, true) then return "relic" end
  if n:find("rod", 1, true) then return "rod" end
  for _, p in ipairs(Tools.SPECIAL_RODS) do if n:find(p, 1, true) then return "rod" end end
  return "other"
end
function Tools.harpoonStats(name)
  local s = Tools.HARPOONS[U.lower(name)]; if s then return s[1], s[2], true end
  return 64, 6, false
end
function Tools.equipped() local c = W.character(); return c and c:FindFirstChildOfClass("Tool") end
function Tools.equippedName() local t = Tools.equipped(); return t and t.Name or "" end
function Tools.all()
  local out, c, p = {}, W.character(), W.player()
  if c then for _, t in ipairs(c:GetChildren()) do if t:IsA("Tool") then out[#out + 1] = t end end end
  local bp = p and p:FindFirstChildOfClass("Backpack")
  if bp then for _, t in ipairs(bp:GetChildren()) do if t:IsA("Tool") then out[#out + 1] = t end end end
  return out
end
function Tools.find(name)
  local want = U.lower(name); local fuzzy
  for _, t in ipairs(Tools.all()) do
    local n = U.lower(t.Name); if n == want then return t end
    if not fuzzy and n:find(want, 1, true) then fuzzy = t end
  end
  return fuzzy
end
function Tools.listByClass(cls)
  local out = {}
  for _, t in ipairs(Tools.all()) do if Tools.classify(t.Name) == cls then out[#out + 1] = t.Name end end
  return out
end
function Tools.equip(tool)
  if not tool then return false end
  local h = W.humanoid(); if not h then return false end
  pcall(function() h:EquipTool(tool) end)
  return true
end
function Tools.rodTool()
  local ov = Cfg.get("rod_name_override")
  if ov ~= "" then return Tools.find(ov) end
  local e = Tools.equipped(); if e and Tools.classify(e.Name) == "rod" then return e end
  if Tools.lastRod then local t = Tools.find(Tools.lastRod); if t then return t end end
  for _, t in ipairs(Tools.all()) do if Tools.classify(t.Name) == "rod" then return t end end
end
function Tools.ensureRod()
  local e = Tools.equipped()
  if e and Tools.classify(e.Name) == "rod" then Tools.lastRod = e.Name; return true end
  return Tools.equip(Tools.rodTool())
end
function Tools.isRodEquipped() local e = Tools.equipped(); return e ~= nil and Tools.classify(e.Name) == "rod" end

--------------------------------------------------------------------------------
-- Input: holds, taps, keys through VirtualInputManager (probed), with safe release
--------------------------------------------------------------------------------
local Input = { held = { left = false, right = false }, since = { left = 0, right = 0 }, lastAt = { left = 0, right = 0 }, touchId = 11 }
function Input.method()
  local want = Cfg.global.dev.input_method
  local function avail(m)
    if m == "mouse" then return Env.caps["VirtualInputManager mouse"] and Env.caps["VirtualInputManager mouse"].ok end
    if m == "touch" then return Env.caps["VirtualInputManager touch"] and Env.caps["VirtualInputManager touch"].ok end
    return m == "tool"
  end
  if want ~= "auto" and avail(want) then return want end
  for _, m in ipairs({ "mouse", "touch", "tool" }) do if avail(m) then return m end end
  return "none"
end
function Input.holdPoint()
  local vp, d = W.viewport(), Cfg.global.dev
  return vp.X * d.hold_x, vp.Y * d.hold_y
end
local function sendBtn(btn, down, x, y)
  local m = Input.method()
  if m == "mouse" then
    if down then Env.VIM:SendMouseMoveEvent(x, y, game) end
    Env.VIM:SendMouseButtonEvent(x, y, btn == "left" and 0 or 1, down, game, 1); return true
  elseif m == "touch" then
    if btn ~= "left" then return false end
    Env.VIM:SendTouchEvent(Input.touchId, down and 0 or 2, x, y); return true
  elseif m == "tool" then
    if btn ~= "left" then return false end
    local t = Tools.equipped(); if not t then return false end
    if down then t:Activate() else t:Deactivate() end; return true
  end
  return false
end
-- belief is committed only after the send succeeded, so a failed release is retried
function Input.set(btn, down, force)
  if Input.held[btn] == down and not (force and not down) then return false end
  local x, y = Input.holdPoint()
  local ok, res = pcall(sendBtn, btn, down, x, y)
  if not (ok and res) then return false end
  Input.held[btn] = down; Input.lastAt[btn] = U.ms(); Input.since[btn] = down and U.ms() or 0
  return true
end
function Input.releaseAll(force) Input.set("left", false, force); Input.set("right", false, force) end
function Input.enforce(maxMs)
  local now = U.ms()
  for _, b in ipairs({ "left", "right" }) do
    if Input.held[b] and Input.since[b] > 0 and now - Input.since[b] > maxMs then Input.set(b, false, true); Log.warn("watchdog released " .. b) end
  end
end
function Input.tapPoint(x, y, fast)
  local m = Input.method()
  local ok = pcall(function()
    if m == "mouse" then
      Env.VIM:SendMouseMoveEvent(x, y, game)
      if not fast then task.wait(0.015); Env.VIM:SendMouseMoveEvent(x + 3, y, game); task.wait(0.015); Env.VIM:SendMouseMoveEvent(x, y, game); task.wait(0.015) end
      Env.VIM:SendMouseButtonEvent(x, y, 0, true, game, 1); task.wait(0.03); Env.VIM:SendMouseButtonEvent(x, y, 0, false, game, 1)
    elseif m == "touch" then
      Env.VIM:SendTouchEvent(Input.touchId + 1, 0, x, y); task.wait(0.03); Env.VIM:SendTouchEvent(Input.touchId + 1, 2, x, y)
    elseif m == "tool" then
      local t = Tools.equipped(); if t then t:Activate() else error("no tool") end
    else error("no input backend") end
  end)
  return ok
end
function Input.centerTap(fast) local x, y = Input.holdPoint(); return Input.tapPoint(x, y, fast) end
function Input.signalClick(inst)
  if not Env.firesignal then return false end
  local ok = pcall(function()
    if inst:IsA("GuiButton") then Env.firesignal(inst.MouseButton1Click); pcall(function() Env.firesignal(inst.Activated) end) else error("not a button") end
  end)
  return ok
end
function Input.clickGui(inst, fast)
  if not inst then return false end
  local mth = Cfg.global.dev.ui_click_method
  if mth == "signal" and Input.signalClick(inst) then return true end
  local x, y = W.guiPoint(inst)
  if x and Input.tapPoint(x, y, fast) then return true end
  if mth ~= "vim" then return Input.signalClick(inst) end
  return false
end
function Input.key(name, down)
  if not (Env.caps["VirtualInputManager key"] and Env.caps["VirtualInputManager key"].ok) then return false end
  local ok = pcall(function() Env.VIM:SendKeyEvent(down, Enum.KeyCode[name], false, game) end); return ok
end
function Input.tapKey(name)
  if not Input.key(name, true) then return false end
  task.wait(0.03); Input.key(name, false); return true
end

--------------------------------------------------------------------------------
-- Fishing: reel context, PWM/PID controller (port of FishingController), rod controllers, phases
--------------------------------------------------------------------------------
local Reel = {}
function Reel.guis()
  local out, pg = {}, W.playerGui()
  if not pg then return out end
  for _, c in ipairs(pg:GetChildren()) do
    if c.Name == "reel" and c:IsA("ScreenGui") and c.Enabled then out[#out + 1] = c end
  end
  return out
end
function Reel.ctx(gui)
  if not gui or not gui.Parent then return nil end
  local bar = gui:FindFirstChild("bar"); if not bar then return nil end
  local fish, pb = bar:FindFirstChild("fish"), bar:FindFirstChild("playerbar")
  if not (fish and pb) then return nil end
  return { gui = gui, bar = bar, fish = fish, pb = pb, prog = W.path(bar, { "progress", "bar" }), barX = bar.Position.X.Scale }
end
function Reel.contexts()
  local out = {}
  for _, g in ipairs(Reel.guis()) do local c = Reel.ctx(g); if c then out[#out + 1] = c end end
  table.sort(out, function(a, b) return a.barX < b.barX end)
  return out
end
function Reel.read(ctx)  -- fishCenter, playerbarPos, playerbarHalfWidth   (all in bar-width units)
  if Cfg.get("reel_read_mode") == "absolute" then
    local w = ctx.bar.AbsoluteSize.X
    if w > 1 then
      local x0 = ctx.bar.AbsolutePosition.X
      return (ctx.fish.AbsolutePosition.X + ctx.fish.AbsoluteSize.X / 2 - x0) / w,
        (ctx.pb.AbsolutePosition.X + ctx.pb.AbsoluteSize.X / 2 - x0) / w, ctx.pb.AbsoluteSize.X / w / 2
    end
  end
  return ctx.fish.Position.X.Scale + ctx.fish.Size.X.Scale / 2, ctx.pb.Position.X.Scale, ctx.pb.Size.X.Scale / 2
end
function Reel.progress(ctx)
  if ctx.prog and ctx.prog.Parent then return ctx.prog.Size.X.Scale * 100 end
  return nil
end

local Fish = { phase = "OFF", faults = 0, lastFault = "" }
function Fish.rodKind()
  local n = U.lower(Tools.equippedName()); if n == "" then n = U.lower(Tools.lastRod or "") end
  if n:find("bellona", 1, true) or n:find("waraxe", 1, true) then return "bellona" end
  for _, k in ipairs({ "pinion", "tranquility", "lullaby", "requiem", "stellarwave", "dreambreaker" }) do
    if n:find(k, 1, true) then return k end
  end
  return "standard"
end
function Fish.actionDelay() if Fish.rodKind() == "requiem" then return 165 end return Cfg.get("fishing_action_delay_ms") end
function Fish.throttled(side)
  if Fish.phase ~= "FISHING" then return false end
  local d = Fish.actionDelay(); if d <= 0 then return false end
  local last = Input.lastAt[side]; return last > 0 and U.ms() - last < d
end
function Fish.press(side, down)
  if down then
    if Input.held[side] or Fish.throttled(side) then return end
    Input.set(side, true)
  else
    if not Input.held[side] or Fish.throttled(side) then return end
    Input.set(side, false)
  end
end

-- Controller base ------------------------------------------------------------
local Ctl = {}; Ctl.__index = Ctl
function Ctl.new(side) return setmetatable({ side = side or "left", lastPb = nil, lastFish = nil, pwm = 0 }, Ctl) end
function Ctl:reset() self.lastPb, self.lastFish, self.pwm = nil, nil, 0; Input.releaseAll(true) end
function Ctl:fishPos(ctx) local f = Reel.read(ctx); return f end
function Ctl:setHold(on, inverted) if inverted then on = not on end; Fish.press(self.side, on) end
function Ctl:update(ctx, k)
  local _, pb, half = Reel.read(ctx)
  local fish = self:fishPos(ctx)
  if not (fish and pb) then return end
  local prog = Reel.progress(ctx)
  local inv = Fish.rodKind() == "dreambreaker" and prog ~= nil and prog >= 40
  if self.lastPb == nil then self.lastPb, self.lastFish = pb, fish end
  local pbVel, fishVel = (pb - self.lastPb) * k, (fish - self.lastFish) * k
  self.lastPb, self.lastFish = pb, fish
  local c = Cfg.profile
  local err = fish - pb
  if pb < c.edge_boundary then self:setHold(true, inv); return end
  if pb > 1 - c.edge_boundary then self:setHold(false, inv); return end
  local predErr = fish - (pb + pbVel * c.prediction_strength)
  local sameSide = err * predErr > 0
  local approaching = err * pbVel > 0
  local remaining = math.max(0, math.abs(err) - c.close_threshold)
  local look = math.abs(pbVel) * 8
  local preSlow = approaching and look >= remaining
  if math.abs(err) > c.close_threshold and sameSide and not preSlow then self:setHold(err > 0, inv); return end
  local duty
  if preSlow and look > 0 then
    local urgency = 1 - math.min(1, remaining / look)
    if err > 0 then duty = c.neutral_duty_cycle * (1 - urgency) else duty = c.neutral_duty_cycle + (1 - c.neutral_duty_cycle) * urgency end
  else
    duty = U.clamp(c.neutral_duty_cycle + c.proportional_gain * err + c.derivative_gain * fishVel - c.velocity_damping * pbVel, 0, 1)
  end
  self.pwm = self.pwm + duty
  if self.pwm >= 1 then self.pwm = self.pwm - 1; self:setHold(true, inv) else self:setHold(false, inv) end
end

-- Pinion: chase note targets (port of PinionController) ---------------------------
local Pinion = setmetatable({}, { __index = Ctl }); Pinion.__index = Pinion
function Pinion.new() local o = Ctl.new("left"); o.notes, o.counted, o.resonance = 0, false, false; return setmetatable(o, Pinion) end
function Pinion:reset() Ctl.reset(self); self.notes, self.counted, self.resonance = 0, false, false end
local function activeNote(bar)
  local cont = bar:FindFirstChild("noteContainer"); if not cont then return nil end
  local best, bestY = nil, -999999
  for _, n in ipairs({ "note1", "note2" }) do
    local f = cont:FindFirstChild(n)
    if f then
      local sx, sy = f.Position.X.Scale, f.Position.Y.Scale
      if not (sy > 0.55 or sy < -30) and sy > bestY then bestY = sy; best = { sx = sx, sy = sy } end
    end
  end
  return best
end
function Pinion:fishPos(ctx)
  local fishX, pbX, half = Reel.read(ctx)
  local note = activeNote(ctx.bar); if not note then return fishX end
  if self.resonance then return note.sx end
  if not self.counted and note.sy >= -0.8 and note.sy <= 0.53 then
    if note.sx >= pbX - half - 0.1 and note.sx <= pbX + half + 0.1 then self.counted = true; self.notes = self.notes + 1
    else self.notes = 0; self.resonance = false; self.counted = true end
  end
  if note.sy < -8 then self.counted = false end
  if self.notes >= 7 then self.resonance = true end
  local dz = U.clamp(-16.5 - math.abs(note.sx - pbX) * 30 - math.abs(note.sx - fishX) * 10, -22, -16.5)
  if note.sy <= dz then return fishX end
  local dist = math.abs(note.sx - fishX)
  if dist > half * 4 then return note.sx end
  if dist <= half * 2 then return fishX end
  return note.sx > fishX and note.sx - half * 2 or note.sx + half * 2
end

-- Stellarwave: zodiac wheel (port of StellarwaveController; glyph ids come from the original) --
local ZODIAC = {
  ["125302445958483"]="Aries",
  ["117513835761256"]="Taurus",
  ["118230882140700"]="Gemini",
  ["115079204174105"]="Cancer",
  ["125344705992662"]="Leo",
  ["136666079531813"]="Virgo",
  ["78728966038999"]="Libra",
  ["108794287269065"]="Scorpio",
  ["72337254711587"]="Sagittarius",
  ["81139403523874"]="Capricorn",
  ["104541677855659"]="Aquarius",
  ["86735374079048"]="Pisces",
  ["87713177367461"]="Aries",
  ["79785331277449"]="Taurus",
  ["131660825899150"]="Gemini",
  ["112848958832289"]="Cancer",
  ["101622591206402"]="Leo",
  ["134568966081333"]="Virgo",
  ["78633129282959"]="Libra",
  ["85750329590074"]="Scorpio",
  ["135640910512677"]="Sagittarius",
  ["118096235948723"]="Capricorn",
  ["82332081547151"]="Aquarius",
  ["131990023531922"]="Pisces",
  ["113241679006265"]="Aries",
  ["139876409598017"]="Taurus",
  ["136966459699557"]="Gemini",
  ["113321480934426"]="Cancer",
  ["129072950219218"]="Leo",
  ["88060410759370"]="Virgo",
  ["92031092823033"]="Libra",
  ["89738590852503"]="Scorpio",
  ["104158216634955"]="Sagittarius",
  ["81034559612359"]="Capricorn",
  ["136036324989147"]="Aquarius",
  ["125767396757241"]="Pisces",
}
local function assetId(img) local best = ""; for d in string.gmatch(tostring(img or ""), "%d+") do if #d > #best then best = d end end return best end
local Stella = setmetatable({}, { __index = Ctl }); Stella.__index = Stella
function Stella.new() local o = Ctl.new("left"); o.answered = {}; o.round = nil; return setmetatable(o, Stella) end
function Stella:reset() Ctl.reset(self); self.answered = {}; self.round = nil end
local function zBoard(container)
  local board = {}
  for _, b in ipairs(container:GetChildren()) do
    if b:IsA("TextButton") then
      local ids, sign = {}, ""
      for _, layer in ipairs({ "baseSign", "glowSign", "glowSign2" }) do
        local g = b:FindFirstChild(layer)
        if g and g.Image and g.Image ~= "" then
          local id = assetId(g.Image); if id ~= "" then ids[id] = true end
          if sign == "" and ZODIAC[id] then sign = ZODIAC[id] end
        end
      end
      if next(ids) then board[#board + 1] = { button = b, sign = sign, ids = ids, visible = b.AbsoluteSize.X > 0 } end
    end
  end
  return board
end
local function zOrder(reelGui)
  local sb = reelGui:FindFirstChild("signbar")
  if not sb then for _, c in ipairs(reelGui:GetChildren()) do if c.Name ~= "bar" then sb = c:FindFirstChild("signbar"); if sb then break end end end end
  if not sb then return {} end
  local stars = {}
  for _, s in ipairs(sb:GetChildren()) do
    if s.Name == "star" then local g = s:FindFirstChild("sign"); stars[#stars + 1] = { x = s.AbsolutePosition.X, image = g and g.Image or "" } end
  end
  table.sort(stars, function(a, b) return a.x < b.x end)
  local out = {}; for _, s in ipairs(stars) do out[#out + 1] = s.image end; return out
end
function Stella:answer(ctx)
  local cont = ctx.bar:FindFirstChild("signContainer")
  if not (cont and W.visible(cont)) then return end
  local board = zBoard(cont); if #board == 0 then self.answered = {}; self.round = nil; return end
  if self.round ~= cont then self.answered = {}; self.round = cont end
  local counts, unplaceable = {}, false
  for _, b in ipairs(board) do
    if b.sign == "" then unplaceable = true end
    for id in pairs(b.ids) do counts[id] = (counts[id] or 0) + 1 end
  end
  for _, image in ipairs(zOrder(ctx.gui)) do
    local id, sign = assetId(image), ZODIAC[assetId(image)] or ""
    if id == "" then return end
    local match
    for _, b in ipairs(board) do
      if (not (counts[id] and counts[id] > 1) and b.ids[id]) or (sign ~= "" and b.sign == sign) then match = b; break end
    end
    if not match then
      if unplaceable or sign == "" then return end
    elseif not self.answered[match.button] then
      if match.visible then Input.set("left", false, true); Input.clickGui(match.button, true); self.answered[match.button] = true end
      return
    end
  end
end
function Stella:update(ctx, k) self:answer(ctx); Ctl.update(self, ctx, k) end

-- Lullaby: click once per pass through the buff's scoring window(s) --------------
local LULL = {
  quickening = { { 0, 90 } }, strengthening = { { 76, 104 } }, strenghtening = { { 76, 104 } }, fortuitous = { { 90, 180 } },
  prismatic = { { 0, 20 }, { 160, 180 } }, serenity = { { 0, 20 }, { 160, 180 } }, ["prismatic/serenity"] = { { 0, 20 }, { 160, 180 } },
  resistant = { { 0, 20 }, { 76, 104 }, { 160, 180 } },
}
local Lullaby = { clicked = false }
function Lullaby.reset() Lullaby.clicked = false; Input.releaseAll(true) end
function Lullaby.update(reelGui)
  local t = W.path(reelGui, { "bar", "Details", "Metronome", "Ticker" })
  if not (t and W.visible(t)) then Lullaby.clicked = false; return false end
  local rot, inWin = t.Rotation, false
  for _, w in ipairs(LULL[U.lower(Cfg.global.user.lullaby_mode)] or {}) do if rot >= w[1] and rot <= w[2] then inWin = true end end
  if not inWin then Lullaby.clicked = false; return true end
  if Lullaby.clicked then return true end
  Input.set("left", true); Lullaby.clicked = true
  task.delay(0.03, function() Input.set("left", false, true) end)
  return true
end

-- Tranquility: rhythm lanes, keys A/S/D/F (key events; falls back to tapping the lane) -------
local Tranq = { hit = {}, lastKey = {} }
function Tranq.gui() local pg = W.playerGui(); local g = pg and pg:FindFirstChild("TranquilityRodRhythmGame"); if g and g:IsA("ScreenGui") and g.Enabled then return g end end
function Tranq.reset() Tranq.hit, Tranq.lastKey = {}, {} end
function Tranq.update()
  local g = Tranq.gui(); local root = g and g:FindFirstChild("RhythmGame"); local lc = root and root:FindFirstChild("LaneContainer")
  if not lc then return false end
  Input.set("left", false)
  local seen, fallback = {}, { "A", "S", "D", "F" }
  for i = 1, 4 do
    local lane = lc:FindFirstChild("Lane" .. i)
    if lane and W.visible(lane) then
      local lbl = root:FindFirstChild("KeyLabel" .. i) or lane:FindFirstChild("KeyLabel")
      local key = lbl and U.trim(lbl.Text) or ""; if #key ~= 1 then key = fallback[i] end; key = key:upper()
      for _, n in ipairs(lane:GetChildren()) do
        if n.Name == "Note" and n:IsA("ImageLabel") then
          seen[n] = true
          local sy = n.Position.Y.Scale
          if not Tranq.hit[n] and W.visible(n) and sy >= 0.78 and sy <= 0.90 and U.ms() - (Tranq.lastKey[key] or 0) >= 30 then
            local ok = Input.tapKey(key); if not ok then Input.clickGui(lane, true) end
            Tranq.lastKey[key] = U.ms(); Tranq.hit[n] = true
          end
        end
      end
    end
  end
  for n in pairs(Tranq.hit) do if not seen[n] then Tranq.hit[n] = nil end end
  return true
end

-- Phase machine (CASTING -> CASTED -> SHAKE -> FISHING -> DONE) -----------------------
Fish.endGraceMs, Fish.maxHoldMs = 100, 20000
function Fish.castThreshold()
  local m = Cfg.get("cast_mode")
  if m == "perfect" then return 96 elseif m == "short" then return 28 end
  return Cfg.get("cast_power_custom")
end
function Fish.readPower()
  local root = W.root(); local p = root and root:FindFirstChild("power"); local bar = p and p:FindFirstChild("bar", true)
  if bar then return bar.Size.Y.Scale * 100 end
  return nil
end
function Fish.makeController()
  local k = Fish.rodKind()
  if k == "bellona" then return { kind = "bellona", l = Ctl.new("left"), r = Ctl.new("right") } end
  if k == "pinion" then return { kind = k, c = Pinion.new() } end
  if k == "stellarwave" then return { kind = k, c = Stella.new() } end
  return { kind = k, c = Ctl.new("left") }
end
function Fish.startCycle()
  Input.releaseAll(true)
  Fish.phase, Fish.t0, Fish.ctl, Fish.progress, Fish.lastActive, Fish.sawTranq = "CASTING", U.ms(), nil, nil, 0, false
  Fish.castPressedAt, Fish.releasedAt, Fish.lastShake = 0, 0, 0
  Fish.power = nil; Tranq.reset(); Lullaby.reset()
end
function Fish.stop() Input.releaseAll(true); Fish.phase = "OFF"; Fish.ctl = nil end
function Fish.restart(why) Log.warn("cycle restart: " .. why); Fish.startCycle() end
function Fish.onTimeout(why)
  Stats.castTimeouts = Stats.castTimeouts + 1; Input.releaseAll(true)
  if Cfg.get("cast_on_timeout") then Tools.ensureRod(); Fish.restart(why) else Fish.phase = "TIMEOUT_STOP"; Fish.stopRequested = why end
end
function Fish.findShake()
  local pg = W.playerGui(); if not pg then return nil end
  local b = W.pathStr(pg, Cfg.global.dev.shake_path)
  if b and b:IsA("GuiButton") then return b end
  local g = pg:FindFirstChild("shakeui")
  if g then for _, d in ipairs(g:GetDescendants()) do if d:IsA("GuiButton") and W.visible(d) then return d end end end
  return nil
end
function Fish.shake()
  local b = Fish.findShake()
  if not b then
    if U.ms() - (Fish.warnedShake or 0) > 5000 then Fish.warnedShake = U.ms(); Log.dbg("shake button not found (use Settings > Scan UI)") end
    return
  end
  if not W.visible(b) then return end
  local m = Cfg.get("shake_method")
  if m == "nav" and Env.GuiService then
    pcall(function() Env.GuiService.SelectedObject = b end); Input.tapKey("Return")
  elseif m == "signal" then Input.signalClick(b)
  else Input.clickGui(b, true) end
end
function Fish.activeFishing()
  if Tranq.gui() then return true end
  return #Reel.contexts() > 0
end
function Fish.resolve(caught)
  Input.releaseAll(true)
  if caught then Stats.caught = Stats.caught + 1 else Stats.lost = Stats.lost + 1 end
  Log.info(string.format("reel finished: %s (last progress %s)", caught and "CAUGHT" or "LOST", Fish.progress and string.format("%.0f%%", Fish.progress) or "n/a"))
  Fish.phase = "DONE"; Fish.doneAt = U.ms(); Fish.ctl = nil
end
function Fish.tick(k)
  local now, c = U.ms(), Cfg.profile
  if Fish.phase == "CASTING" then
    if now - Fish.t0 < c.pre_cast_delay_ms then return end
    if Fish.castPressedAt == 0 then Fish.castPressedAt = now end
    Input.set("left", true)
    Fish.power = Fish.readPower()
    if Fish.power and Fish.power >= Fish.castThreshold() then
      Input.set("left", false, true); Fish.releasedAt = now; Fish.phase = "CASTED"; return
    end
    if now - Fish.castPressedAt > c.cast_timeout_ms then Fish.onTimeout("cast bar never reached threshold") end
  elseif Fish.phase == "CASTED" then
    Input.set("left", false)
    if now - Fish.releasedAt >= c.post_cast_delay_ms then Fish.phase = "SHAKE" end
  elseif Fish.phase == "SHAKE" then
    Input.set("left", false)
    if Fish.activeFishing() then Fish.phase = "FISHING"; Fish.ctl = Fish.makeController(); return end
    if now - Fish.lastShake >= c.shake_interval_ms then Fish.lastShake = now; Fish.shake() end
    if now - Fish.releasedAt > c.cast_timeout_ms then Fish.onTimeout("fishing UI never appeared") end
  elseif Fish.phase == "FISHING" then
    local tq = Tranq.update()
    local ctxs = Reel.contexts()
    if tq then Fish.sawTranq = true; Fish.lastActive = now end
    if #ctxs > 0 then
      Fish.lastActive = now
      local ctl = Fish.ctl or Fish.makeController(); Fish.ctl = ctl
      local main = ctxs[1]
      if ctl.kind == "bellona" then
        local l, r = ctxs[1], ctxs[#ctxs]
        if #ctxs == 1 then if ctxs[1].barX < 0.5 then r = nil else l = nil end end
        if l then ctl.l:update(l, k) end
        if r then ctl.r:update(r, k) end
        local p1, p2 = l and Reel.progress(l), r and Reel.progress(r)
        Fish.progress = (p1 and p2) and math.min(p1, p2) or p1 or p2 or Fish.progress
      else
        local isLull = ctl.kind == "lullaby" and Lullaby.update(main.gui)
        if not isLull then ctl.c:update(main, k) end
        Fish.progress = Reel.progress(main) or Fish.progress
      end
    elseif not tq and now - Fish.lastActive >= Fish.endGraceMs then
      Fish.resolve(Fish.sawTranq or (Fish.progress or 0) >= c.completion_threshold)
    end
  elseif Fish.phase == "DONE" then
    if now - Fish.doneAt >= 150 then Fish.startCycle() end
  end
end

--------------------------------------------------------------------------------
-- Game-state helpers + Tasks (Totem, Sovereign Recharge) + Appraise
--------------------------------------------------------------------------------
local Core = {}
local Game = {}
function Game.cycle() local w = Env.RS and Env.RS:FindFirstChild("world"); local c = w and w:FindFirstChild("cycle"); return c and tostring(c.Value) or "" end
function Game.weather() local w = Env.RS and Env.RS:FindFirstChild("world"); local c = w and w:FindFirstChild("weather"); return c and tostring(c.Value) or "" end
function Game.meteor()
  local w = Env.RS and Env.RS:FindFirstChild("world"); local c = w and w:FindFirstChild("weather"); local m = c and c:FindFirstChild("meteorological")
  return m and tostring(m.Value) or ""
end
function Game.isNight() return U.contains(Game.cycle(), "night") end
function Game.auroraActive() return U.contains(Game.meteor(), "aurora") or U.contains(Game.weather(), "aurora") end
function Game.inventory() local pg = W.playerGui(); return W.path(pg, { "backpack", "inventory" }) end
function Game.inventoryOpen() local i = Game.inventory(); return i ~= nil and W.visible(i) and i or nil end
function Game.hotbar() return W.path(W.playerGui(), { "backpack", "hotbar" }) end
function Game.toggleInventory()
  if Input.tapKey("G") then return end
  Log.warn("inventory toggle needs the G key event; unsupported here")
end
function Game.closeInventory()
  local inv = Game.inventory(); if not inv then return false end
  local btn = W.path(inv, { "TopButtons", "Close" })
  if btn then return Input.clickGui(btn) end
  return Input.tapKey("G")
end

local Tasks = { list = {}, active = nil }
function Tasks.register(t) Tasks.list[#Tasks.list + 1] = t end
function Tasks.update()   -- returns true while a task owns this tick
  if Tasks.active then
    local still = Tasks.active:update()
    if not still then Tasks.active = nil; Fish.startCycle() end
    return true
  end
  if Fish.phase ~= "CASTING" or Input.held.left or Fish.castPressedAt > 0 then return false end  -- only at the cast boundary
  for _, t in ipairs(Tasks.list) do
    if t:enabled() and t:due() then Tasks.active = t; t:begin(); return true end
  end
  return false
end
function Tasks.abort() if Tasks.active then pcall(function() Tasks.active:abort() end); Tasks.active = nil end end
function Tasks.statusText() return Tasks.active and Tasks.active.name or "none" end

-- Totem (Aurora workflow from Totem.ahk: Sundial -> night -> Aurora; other totems: generic timed use) ----------
local Totem = { name = "Auto Totem", state = "IDLE", t0 = 0, lastUse = 0, covered = false, retries = 0, status = "" }
function Totem.detected() return Tools.listByClass("totem") end
function Totem.enabled() return Cfg.get("auto_totem_enabled") end
function Totem.blocked()
  if not Cfg.get("public_server_enabled") then return false end
  local w = U.lower(Game.weather() .. " " .. Game.meteor()); return w:find("starfall", 1, true) or w:find("rainbow", 1, true)
end
function Totem.due()
  if Totem.blocked() then return false end
  local nowS = U.ms() / 1000
  if Cfg.get("auto_totem_mode") == "interval" or not U.contains(Cfg.get("auto_totem_name"), "aurora") then
    return Totem.lastUse == 0 or nowS - Totem.lastUse >= Cfg.get("auto_totem_interval_sec")
  end
  if Totem.covered then
    if Game.isNight() or Game.cycle() == "" then return false end
    Totem.covered = false
  end
  return true
end
function Totem.setState(s) Totem.state, Totem.t0 = s, U.ms(); Totem.status = s end
function Totem.begin() Totem.retries = 0; Totem.setState("START") end
function Totem.use(name)
  local tool = Tools.find(name); if not tool then return false, "'" .. name .. "' not in inventory" end
  Tools.equip(tool); task.wait(0.2)
  Input.centerTap(true); task.wait(0.15)
  return true
end
function Totem.fail(why)
  Log.warn("Totem: " .. why); Totem.state = "IDLE"; Totem.status = "failed: " .. why
  Webhook.post("Auto Totem Failed", { why }, 0xff4c4c); return false
end
function Totem.finish(pop) if pop then Stats.totemPops = Stats.totemPops + 1 end; Totem.lastUse = U.ms() / 1000; Totem.covered = true; Totem.state = "IDLE"; Tools.ensureRod(); return false end
function Totem.update()
  local el, name = U.ms() - Totem.t0, Cfg.get("auto_totem_name")
  local aurora = U.contains(name, "aurora")
  if not aurora then
    local ok, e = Totem.use(name); if not ok then return Totem.fail(e) end
    Totem.lastUse = U.ms() / 1000; Stats.totemPops = Stats.totemPops + 1; Totem.state = "IDLE"; Tools.ensureRod(); return false
  end
  if Totem.state == "START" then
    if Game.auroraActive() then return Totem.finish(false) end
    if Game.isNight() then Totem.setState("USE_AURORA") else Totem.setState("USE_SUNDIAL") end
  elseif Totem.state == "USE_SUNDIAL" then
    local ok, e = Totem.use("Sundial Totem"); if not ok then return Totem.fail(e) end
    Totem.setState("WAIT_NIGHT")
  elseif Totem.state == "WAIT_NIGHT" then
    if Game.isNight() then Totem.setState("USE_AURORA")
    elseif el > 30000 then Totem.retries = Totem.retries + 1; if Totem.retries > 1 then return Totem.fail("night did not start") end; Totem.setState("USE_SUNDIAL") end
  elseif Totem.state == "USE_AURORA" then
    local ok, e = Totem.use(name); if not ok then return Totem.fail(e) end
    Totem.setState("WAIT_AURORA")
  elseif Totem.state == "WAIT_AURORA" then
    if Game.auroraActive() then return Totem.finish(true)
    elseif el > 20000 then Totem.retries = Totem.retries + 1; if Totem.retries > 1 then return Totem.fail("aurora did not start") end; Totem.setState("USE_AURORA") end
  end
  return true
end
function Totem.abort() Totem.state = "IDLE"; Tools.ensureRod() end
Tasks.register({ name = "Totem", enabled = Totem.enabled, due = Totem.due, begin = Totem.begin, update = Totem.update, abort = Totem.abort })

-- Sovereign Recharge (state machine from Recharge.ahk; typing replaced by TextBox.Text, clicks by GUI taps) --------
local Rech = { name = "Sovereign Recharge", state = "IDLE", t0 = 0, retries = 0, outOfRelics = false, checkedAt = 0, isDue = false, power = nil, before = nil, tile = nil, enchantAfter = 0 }
Rech.RELICS = { "Enchant Relic", "Exalted Relic", "Crested Relic", "Dune Relic", "Invincible Relic", "Song of the Deep", "Cosmic Relic", "Empyrean Relic" }
Rech.PASS_ID = "1359918468"
function Rech.readPower()
  local hb = Game.hotbar(); local bar = hb and W.path(hb, { "Folder", "Frame", "powerbar" })
  if not (bar and W.visible(bar)) then return nil end
  local lbl = W.path(bar, { "bar", "powerLabel" }); local m = lbl and W.text(lbl):match("^%s*(%d+%.?%d*)%%%s*Power%s*$")
  if not m then error("could not read Keeperbound power") end
  return tonumber(m)
end
function Rech.hasPass()
  local p = W.player(); if not p then return false end
  local ps = Env.Workspace and Env.Workspace:FindFirstChild("PlayerStats")
  local n = W.path(ps, { p.Name, "T", p.Name, "Gamepasses", Rech.PASS_ID })
  if n then return true end
  if Env.Market then local ok, r = pcall(function() return Env.Market:UserOwnsGamePassAsync(p.UserId, tonumber(Rech.PASS_ID)) end); return ok and r == true end
  return false
end
function Rech.enabled() return Cfg.get("sovereign_recharge_enabled") and not Rech.outOfRelics end
function Rech.due()
  if U.ms() - Rech.checkedAt < 1000 then return Rech.isDue end
  Rech.checkedAt = U.ms()
  local ok, p = pcall(Rech.readPower); Rech.power = ok and p or nil
  Rech.isDue = ok and p ~= nil and p <= Cfg.get("sovereign_recharge_min_percent"); return Rech.isDue
end
function Rech.setState(s) Rech.state, Rech.t0 = s, U.ms() end
function Rech.timedOut() return U.ms() - Rech.t0 >= 4000 end
function Rech.retry() Rech.retries = Rech.retries + 1; Rech.t0 = U.ms(); return Rech.retries <= 3 end
function Rech.fail(why) Stats.recharge.failures = Stats.recharge.failures + 1; Rech.state = "IDLE"; Log.warn("Recharge: " .. why); Core.stop("Sovereign Recharge: " .. why); return false end
function Rech.done() Rech.state = "IDLE"; Rech.retries = 0; Game.closeInventory(); Tools.ensureRod(); return false end
function Rech.begin() Rech.setState("START") end
local function isRelic(name, relic) name, relic = U.lower(name), U.lower(relic); return name == relic or name:sub(-#relic - 1) == " " .. relic end
function Rech.update()
  local relic, st = Cfg.get("sovereign_recharge_relic"), Rech.state
  local inv = Game.inventoryOpen()
  if st == "START" then
    if not Rech.hasPass() then return Rech.fail("needs the Enchant Anywhere gamepass") end
    local ok, p = pcall(Rech.readPower); if not ok then return Rech.fail(tostring(p)) end
    if p == nil then return Rech.fail("needs a Keeperbound rod equipped") end
    if p >= Cfg.get("sovereign_recharge_max_percent") then return Rech.done() end
    Rech.before, Rech.retries = p, 0
    if not inv then Game.toggleInventory() end
    Rech.setState("OPEN")
  elseif st == "OPEN" then
    if inv then Rech.setState("SEARCH")
    elseif Rech.timedOut() then if not Rech.retry() then return Rech.fail("inventory did not open") end; Game.toggleInventory() end
  elseif st == "SEARCH" then
    local box = W.path(inv, { "Topbar", "Search", "TextBox" }); if not box then return Rech.fail("search box not found") end
    pcall(function() box:CaptureFocus() end); task.wait(0.05)
    box.Text = "mutation:no " .. U.lower(relic); task.wait(0.05)
    pcall(function() box:ReleaseFocus(true) end)
    Rech.setState("PICK")
  elseif st == "PICK" then
    local cont = inv and inv:FindFirstChild("itemContainer"); if not cont then return Rech.fail("inventory items not found") end
    local plain, sized
    for _, t in ipairs(cont:GetChildren()) do
      if t.Name == "ItemTemplate" and W.visible(t) then
        local nl = t:FindFirstChild("ItemName"); local n = nl and U.normText(nl.Text) or ""
        if n == U.lower(relic) then plain = plain or t elseif isRelic(n, relic) then sized = sized or t end
      end
    end
    local tile = plain or sized
    if tile then Rech.tile = tile; Input.clickGui(tile); Rech.setState("HOLD")
    elseif Rech.timedOut() then Rech.outOfRelics = true; return Rech.done() end
  elseif st == "HOLD" then
    if U.ms() < Rech.enchantAfter then return true end
    if isRelic(Tools.equippedName(), relic) then
      local b = inv and W.path(inv, { "TopButtons", "Enchant" }); if not b then return Rech.fail("Enchant Rod button not found") end
      Input.clickGui(b); Rech.setState("CONFIRM")
    elseif Rech.timedOut() then
      if not Rech.retry() then return Rech.fail("relic could not be equipped") end
      if Rech.tile then Input.clickGui(Rech.tile) end
    end
  elseif st == "CONFIRM" then
    local dlg = inv and inv:FindFirstChild("Confirmation"); local title = dlg and W.visible(dlg) and dlg:FindFirstChild("Title")
    if title and U.contains(title.Text, "Enchant your Rod") then
      local c = dlg:FindFirstChild("Confirm"); if c then Input.clickGui(c) else Input.tapKey("Return") end
      Rech.setState("RESULT")
    elseif Rech.timedOut() then if not Rech.retry() then return Rech.fail("confirmation did not appear") end; Rech.setState("HOLD") end
  elseif st == "RESULT" then
    local pc = W.path(W.playerGui(), { "PromptConfirmation", "Frame" })
    if pc and W.visible(pc) and U.contains(W.text(pc:FindFirstChild("Header")), "The Keepers Await") and U.ms() - Rech.t0 > 500 then
      local opts = pc:FindFirstChild("Options")
      if opts then for _, o in ipairs(opts:GetChildren()) do local l = o:FindFirstChild("Label"); if l and U.trim(l.Text) == "[Enchant Fishing Rod]" then Input.clickGui(o) end end end
      return true
    end
    local dlg = inv and inv:FindFirstChild("Confirmation"); local msg = dlg and W.visible(dlg) and W.text(dlg:FindFirstChild("Title")) or ""
    if U.contains(msg, "Enchant your Rod") then if Rech.timedOut() then if not Rech.retry() then return Rech.fail("could not confirm") end; local c = dlg:FindFirstChild("Confirm"); if c then Input.clickGui(c) end end; return true end
    if msg ~= "" then
      if U.contains(msg, "still recharging") then
        if not Rech.retry() then return Rech.fail("altar still recharging") end
        local c = dlg:FindFirstChild("Confirm"); if c then Input.clickGui(c) end
        Rech.enchantAfter = U.ms() + 1500; Rech.setState("HOLD"); return true
      end
      local c = dlg:FindFirstChild("Confirm"); if c then Input.clickGui(c) end
      if U.contains(msg, "maximum power") then return Rech.done() end
      return Rech.fail(U.normText(msg))
    end
    if U.ms() - Rech.t0 < 800 then return true end
    Tools.ensureRod(); Rech.setState("EQUIP")
  elseif st == "EQUIP" then
    if inv and Tools.isRodEquipped() and Rech.timedOut() then Game.closeInventory() end
    if Tools.isRodEquipped() and not inv then
      local ok, p = pcall(Rech.readPower)
      if ok and p and p > (Rech.before or 0) then
        Stats.recharge.rounds = Stats.recharge.rounds + 1
        if p >= Cfg.get("sovereign_recharge_max_percent") then return Rech.done() end
        Rech.setState("START"); return true
      end
    end
    if Rech.timedOut() then if not Rech.retry() then return Rech.fail("relic used but power did not rise") end; Tools.ensureRod() end
  end
  return true
end
function Rech.abort() Rech.state = "IDLE"; Game.closeInventory() end
Tasks.register({ name = "Sovereign Recharge", enabled = Rech.enabled, due = Rech.due, begin = Rech.begin, update = Rech.update, abort = Rech.abort })

-- Appraise (Appraise.ahk: prompt -> dialogue options -> roll until the desired mutation appears) ---------------
local Appr = { state = "OFF", t0 = 0, retries = 0, before = nil, status = "Ready.", startCoins = nil, lastKey = "", since = 0, text = "" }
function Appr.coins() local n = W.path(W.playerGui(), { "hud", "safezone", "coins" }); local d = n and W.text(n):gsub("%D", ""); return d and d ~= "" and tonumber(d) or nil end
function Appr.set(s) Appr.status = s end
function Appr.enter(s) Appr.state, Appr.t0 = s, U.ms() end
function Appr.heldInfo()
  local c = W.character(); local sv = c and W.path(c, { "fishinfo", "Info", "Subvalues" })
  return sv and W.visible(sv) and U.normText(sv.Text) or ""
end
function Appr.track()
  local key = Tools.equippedName() .. "|" .. Appr.heldInfo()
  if key ~= Appr.lastKey then Appr.lastKey, Appr.since, Appr.text = key, U.ms(), Appr.heldInfo() end
end
function Appr.dialogue()
  local o = W.path(W.playerGui(), { "options" }); local sz = o and o:FindFirstChild("safezone"); if not sz then return nil end
  if o:IsA("LayerCollector") and not o.Enabled then return nil end
  local c = W.character(); local link = c and c:FindFirstChild("dialoglink"); local sp = link and link.Value
  if not (sp and tostring(sp.Name):sub(-8) == "Appraiser") then return nil end
  local opts, sig = {}, ""
  for _, row in ipairs(sz:GetChildren()) do
    local t, b = row:FindFirstChild("text"), row:FindFirstChild("button")
    if t and b and W.visible(row) and b.AbsoluteSize.X > 0 then
      opts[#opts + 1] = { text = U.normText(t.Text), button = b, top = b.AbsolutePosition.Y, h = b.AbsoluteSize.Y }; sig = sig .. "|" .. U.normText(t.Text)
    end
  end
  if #opts == 0 then return nil end
  return { opts = opts, sig = sig }
end
function Appr.opt(d, phrase) for _, o in ipairs(d.opts) do if o.text:find(phrase, 1, true) then return o end end end
function Appr.start()
  if Tools.equippedName() == "" then Appr.set("Hold the fish you want appraised first."); return false end
  if U.trim(Cfg.get("auto_appraise_mutation")) == "" then Appr.set("Choose a desired mutation."); return false end
  Input.releaseAll(true); Appr.startCoins, Appr.retries, Appr.before = Appr.coins(), 0, nil
  Appr.enter("DIALOGUE"); Appr.set("Starting."); return true
end
function Appr.finish(ok, msg)
  Appr.state = "OFF"; Appr.set(msg)
  if ok then Stats.appraise.found = Stats.appraise.found + 1 else Stats.appraise.failed = Stats.appraise.failed + 1 end
  local e = Appr.coins(); local lines = { "**Desired Mutation:** " .. Cfg.get("auto_appraise_mutation"), "**Result:** " .. msg }
  if Appr.startCoins and e then Stats.appraise.spent = Stats.appraise.spent + math.max(0, Appr.startCoins - e); lines[#lines + 1] = "**C$ Spent:** " .. U.fmtInt(math.max(0, Appr.startCoins - e)) end
  task.spawn(function() Webhook.post(ok and "Appraisal Finished" or "Appraisal Failed", lines) end)
  return false
end
function Appr.retry(why) Appr.retries = Appr.retries + 1; if Appr.retries > 3 then return Appr.finish(false, why) end; Appr.enter("DIALOGUE") end
function Appr.update()   -- returns false when the cycle ended
  Appr.track(); local el = U.ms() - Appr.t0
  if Appr.state == "DIALOGUE" then
    if not (Appr.heldInfo() ~= "" and U.ms() - Appr.since >= 300) then
      if el >= 10000 then return Appr.finish(false, "Hold the fish you want appraised, then start again.") end; return true
    end
    local want = U.normText(Cfg.get("auto_appraise_mutation"))
    if Appr.text:find(want, 1, true) then return Appr.finish(true, "Found " .. Cfg.get("auto_appraise_mutation") .. ".") end
    local d = Appr.dialogue()
    if not d then
      local prompts = W.path(W.playerGui(), { "ProximityPrompts" }); local keyName
      if prompts then for _, p in ipairs(prompts:GetChildren()) do
        local ot = W.path(p, { "Frame", "TextFrame", "ObjectText" })
        if ot and W.text(ot):sub(-8) == "Appraiser" then
          local bt = W.path(p, { "Frame", "InputFrame", "Frame", "ButtonText" }); keyName = bt and U.trim(bt.Text) or ""
          local frame = W.path(p, { "Frame", "InputFrame" })
          Appr.set("Talking to the Appraiser.")
          if not (keyName ~= "" and Input.tapKey(keyName:upper())) then Input.clickGui(frame or p) end
          Appr.dlgBefore = ""; Appr.enter("ADVANCING"); return true
        end
      end end
      if el >= 5000 then return Appr.finish(false, "Stand next to the Appraiser, then start again.") end
      return true
    end
    if d.sig ~= Appr.layoutSig then Appr.layoutSig, Appr.layoutAt = d.sig, U.ms() end
    if U.ms() - (Appr.layoutAt or 0) < 150 then return true end
    local roll = Appr.opt(d, "yes!") or Appr.opt(d, "can you appraise it again?")
    if roll then Appr.set("Appraising."); Appr.before = Tools.equipped(); Stats.appraise.rolls = Stats.appraise.rolls + 1; Input.clickGui(roll.button); Appr.enter("APPRAISING"); return true end
    local req = Appr.opt(d, "can you appraise this fish?")
    if req then Appr.set("Asking for an appraisal."); Appr.dlgBefore = d.sig; Input.clickGui(req.button); Appr.enter("ADVANCING"); return true end
    if el >= 3000 then return Appr.finish(false, "The Appraiser is not offering an appraisal.") end
  elseif Appr.state == "ADVANCING" then
    local d = Appr.dialogue()
    if d and d.sig ~= Appr.dlgBefore then Appr.retries = 0; Appr.enter("DIALOGUE") elseif el >= 3000 then return Appr.retry("The Appraiser did not answer.") end
  elseif Appr.state == "APPRAISING" then
    local t = Tools.equipped()
    if t and t ~= Appr.before then Appr.retries = 0; Appr.set("Reading the result."); Appr.enter("DIALOGUE")
    elseif el >= 10000 then return Appr.retry("The appraisal did not go through.") end
  end
  return true
end

--------------------------------------------------------------------------------
-- Targets, Aim, Pull scanner, Auto Harpoon, Auto Spear (new features; heuristic, see RESEARCH_NOTES.md)
--------------------------------------------------------------------------------
local Targets = { hl = {}, named = {}, filterKey = nil, conns = {}, watching = false }
local function matchAny(name, list) for _, s in ipairs(list) do if U.contains(name, s) then return true end end return false end
function Targets.index(inst, names)
  if inst:IsA("Highlight") then Targets.hl[inst] = true
  elseif #names > 0 and (inst:IsA("Model") or inst:IsA("BasePart")) and matchAny(inst.Name, names) then Targets.named[inst] = true end
end
function Targets.names() local a = U.split(Cfg.get("harpoon_name_filter"), ","); for _, s in ipairs(U.split(Cfg.get("spear_name_filter"), ",")) do a[#a + 1] = s end return a end
function Targets.ensure()
  local want = Cfg.get("harpoon_enabled") or Cfg.get("spear_enabled")
  if not want then
    if Targets.watching then for _, c in ipairs(Targets.conns) do pcall(function() c:Disconnect() end) end; Targets.conns, Targets.watching, Targets.hl, Targets.named = {}, false, {}, {} end
    return
  end
  local names = Targets.names(); local key = table.concat(names, "|")
  if Targets.watching and key == Targets.filterKey then return end
  if Targets.watching then for _, c in ipairs(Targets.conns) do pcall(function() c:Disconnect() end) end end
  Targets.conns, Targets.hl, Targets.named, Targets.filterKey, Targets.watching = {}, {}, {}, key, true
  local ws = Env.Workspace; if not ws then return end
  Targets.conns[1] = ws.DescendantAdded:Connect(function(d) Targets.index(d, names) end)
  Targets.conns[2] = ws.DescendantRemoving:Connect(function(d) Targets.hl[d] = nil; Targets.named[d] = nil end)
  task.spawn(function()
    local n = 0
    for _, d in ipairs(ws:GetDescendants()) do
      if Targets.filterKey ~= key or not OM.alive then return end
      Targets.index(d, names); n = n + 1; if n % 1500 == 0 then task.wait() end
    end
  end)
end
local function pos(inst)
  if inst:IsA("Model") then local ok, cf = pcall(function() return inst:GetPivot() end); return ok and cf.Position or nil end
  if inst:IsA("BasePart") then return inst.Position end
end
function Targets.collect(source, include, exclude, blocked)
  local inc, exc, out, char = U.split(include, ","), U.split(exclude, ","), {}, W.character()
  local function add(model)
    if not model or not model.Parent or (char and (model == char or model:IsDescendantOf(char))) then return end
    if blocked and blocked[model] then return end
    if Env.Players and model:IsA("Model") and Env.Players:GetPlayerFromCharacter(model) then return end
    if #inc > 0 and not matchAny(model.Name, inc) then return end
    if #exc > 0 and matchAny(model.Name, exc) then return end
    local p = pos(model); if p then out[#out + 1] = { inst = model, pos = p, name = model.Name } end
  end
  if source == "highlight" then
    for h in pairs(Targets.hl) do
      if h.Parent and h.Enabled then
        local t = h.Adornee or h.Parent
        add(t:IsA("Model") and t or (t:FindFirstAncestorOfClass("Model") or t))
      end
    end
  else for i in pairs(Targets.named) do add(i) end end
  return out
end
function Targets.pick(list, maxRange, priority)
  local root, cam = W.root(), W.camera(); if not root then return nil end
  local best, bestScore
  for _, t in ipairs(list) do
    local d = (t.pos - root.Position).Magnitude
    if d <= maxRange then
      local score = d
      if priority == "crosshair" and cam then
        local dir = (t.pos - cam.CFrame.Position).Unit; score = -dir:Dot(cam.CFrame.LookVector)
      end
      if not bestScore or score < bestScore then best, bestScore = t, score; t.dist = d end
    end
  end
  return best
end
local Aim = { bound = false }
function Aim.lock(getPos)
  Aim.unlock()
  local rs = Env.RunService; if not rs then return end
  pcall(function()
    rs:BindToRenderStep("OM_Aim", Enum.RenderPriority.Camera.Value + 1, function()
      local cam, p = W.camera(), getPos()
      if cam and p then cam.CFrame = CFrame.lookAt(cam.CFrame.Position, p) end
    end); Aim.bound = true
  end)
end
function Aim.unlock() if Aim.bound then pcall(function() Env.RunService:UnbindFromRenderStep("OM_Aim") end); Aim.bound = false end end
U.cleanup(Aim.unlock)
local function enabledGuis()
  local s, pg = {}, W.playerGui(); if not pg then return s end
  for _, g in ipairs(pg:GetChildren()) do if g:IsA("ScreenGui") and g.Enabled and g ~= OM.gui then s[g] = true end end
  return s
end
local Pull = {}
function Pull.find(curse)
  local out, pg = {}, W.playerGui(); if not pg then return out end
  for _, g in ipairs(pg:GetChildren()) do
    if g:IsA("ScreenGui") and g.Enabled and g ~= OM.gui then
      for _, d in ipairs(g:GetDescendants()) do
        if d:IsA("TextButton") or d:IsA("TextLabel") then
          local t = U.normText(d.Text)
          if (t:match("^pull%W*$") or (curse and t:match("^curse%W*$"))) and W.visible(d) then
            out[#out + 1] = d:IsA("GuiButton") and d or (d:FindFirstAncestorWhichIsA("GuiButton") or d)
          end
        end
      end
    end
  end
  return out
end
local function viewPoint(p) local cam = W.camera(); if not cam then return nil end; local v, on = cam:WorldToViewportPoint(p); if on then return v.X, v.Y end end

-- Auto Harpoon ---------------------------------------------------------------------
local Harpoon = { state = "OFF", status = "disabled", nextShot = 0, t0 = 0, lastClick = {}, noneSince = 0, target = nil, blocked = {}, missCount = {} }
function Harpoon.clearBlocked() Harpoon.blocked, Harpoon.missCount = {}, {}; Stats.harpoon.blocked = 0 end
function Harpoon.reset(why) if Harpoon.state ~= "OFF" then Input.set("right", false, true); Aim.unlock() end; Harpoon.state, Harpoon.status = "OFF", why or "idle" end
function Harpoon.step()
  local c = Cfg.profile
  if not c.harpoon_enabled then return Harpoon.reset("disabled") end
  local tool = Tools.equipped(); local name = tool and tool.Name or ""
  if Tools.classify(name) ~= "harpoon" then return Harpoon.reset("no harpoon equipped") end
  if Tasks.active or Appr.state ~= "OFF" then return Harpoon.reset("paused: another automation is active") end
  local range, reload, known = Tools.harpoonStats(name)
  if c.harpoon_range_override > 0 then range = c.harpoon_range_override end
  if c.harpoon_cooldown_override_s > 0 then reload = c.harpoon_cooldown_override_s end
  range = math.min(range * c.harpoon_range_margin, c.harpoon_max_range)
  local now = U.ms()
  if Harpoon.state == "OFF" then Harpoon.state = "IDLE" end
  if Harpoon.state == "IDLE" then
    if now < Harpoon.nextShot then Harpoon.status = string.format("reloading %.1fs", (Harpoon.nextShot - now) / 1000); return end
    local t = Targets.pick(Targets.collect(c.harpoon_target_source, c.harpoon_name_filter, c.harpoon_name_exclude, Harpoon.blocked), range, c.harpoon_target_priority)
    if not t then Harpoon.status = "ready, no target in range" .. (known and "" or " (unknown gun: Steady stats)"); return end
    Harpoon.state, Harpoon.target, Harpoon.status = "AIM", t, "aiming at " .. t.name
    local function aimPos() local p = pos(t.inst); if not p then return nil end
      if c.harpoon_aim_lead_s > 0 and t.inst:IsA("Model") and t.inst.PrimaryPart then p = p + t.inst.PrimaryPart.AssemblyLinearVelocity * c.harpoon_aim_lead_s end
      return p end
    if c.harpoon_aim_method == "camera" then Aim.lock(aimPos) end
    if c.harpoon_hold_aim then Input.set("right", true) end
    task.wait(0.12)
    local ax, ay
    if c.harpoon_aim_method == "cursor" then local p = aimPos(); if p then ax, ay = viewPoint(p) end end
    Harpoon.baseline = enabledGuis()
    local ok
    if ax then ok = Input.tapPoint(ax, ay, true) else ok = Input.centerTap(true) end
    Stats.harpoon.shots = Stats.harpoon.shots + 1; if not ok then Stats.harpoon.errors = Stats.harpoon.errors + 1 end
    Harpoon.fireAt, Harpoon.nextShot = U.ms(), U.ms() + reload * 1000
    task.wait(0.1); Aim.unlock(); if c.harpoon_hold_aim then Input.set("right", false, true) end
    Harpoon.state, Harpoon.status = "WAIT", "checking for a hit"
  elseif Harpoon.state == "WAIT" then
    if #Pull.find(c.harpoon_click_curse) > 0 then Stats.harpoon.hits = Stats.harpoon.hits + 1; if Harpoon.target and Harpoon.target.inst then Harpoon.missCount[Harpoon.target.inst] = nil end; Harpoon.state, Harpoon.t0, Harpoon.noneSince = "PULL", now, 0; Harpoon.status = "hit: PULL minigame"
    elseif now - Harpoon.fireAt > c.harpoon_hit_window_s * 1000 then
      Stats.harpoon.misses = Stats.harpoon.misses + 1
      local tg = Harpoon.target
      if tg and tg.inst and c.harpoon_block_after_misses > 0 then
        local n = (Harpoon.missCount[tg.inst] or 0) + 1; Harpoon.missCount[tg.inst] = n
        if n >= c.harpoon_block_after_misses then Harpoon.blocked[tg.inst] = true; Stats.harpoon.blocked = Stats.harpoon.blocked + 1; Log.info("harpoon: blocked " .. tostring(tg.name) .. " after " .. n .. " misses") end
      end
      Stats.harpoon.last = (tg and tg.name or "?") .. " - missed"
      Harpoon.nextShot = math.max(Harpoon.nextShot, now + c.harpoon_retry_delay_s * 1000); Harpoon.state, Harpoon.status = "IDLE", "missed" end
  elseif Harpoon.state == "PULL" then
    local btns = c.harpoon_pull_enabled and Pull.find(c.harpoon_click_curse) or {}
    local any = #Pull.find(c.harpoon_click_curse) > 0
    for _, b in ipairs(btns) do
      if now - (Harpoon.lastClick[b] or 0) >= c.harpoon_pull_interval_ms then Harpoon.lastClick[b] = now; Input.clickGui(b, true) end
    end
    if any then Harpoon.noneSince = 0 elseif Harpoon.noneSince == 0 then Harpoon.noneSince = now end
    if (Harpoon.noneSince > 0 and now - Harpoon.noneSince > 800) or now - Harpoon.t0 > c.harpoon_max_pull_s * 1000 then
      Stats.harpoon.pulls = Stats.harpoon.pulls + 1; Stats.harpoon.last = (Harpoon.target and Harpoon.target.name or "?") .. " - pull finished (result unknown)"; Harpoon.state, Harpoon.status, Harpoon.lastClick = "IDLE", "pull finished", {} end
  end
end

-- Auto Spear (heuristic: poke the target, spam-click while a new GUI (minigame) is up) -----------------
local Spear = { state = "OFF", status = "disabled", nextPoke = 0, t0 = 0 }
function Spear.reset(why) if Spear.state ~= "OFF" then Input.set("right", false, true); Aim.unlock() end; Spear.state, Spear.status = "OFF", why or "idle" end
function Spear.newGuis() local now, out = enabledGuis(), 0; for g in pairs(now) do if not Spear.baseline[g] then out = out + 1 end end; return out end
function Spear.step()
  local c = Cfg.profile
  if not c.spear_enabled then return Spear.reset("disabled") end
  local tool = Tools.equipped(); local name = tool and tool.Name or ""
  if Tools.classify(name) ~= "spear" then return Spear.reset("no spear equipped") end
  if Tasks.active or Appr.state ~= "OFF" then return Spear.reset("paused: another automation is active") end
  local now = U.ms()
  if Spear.state == "OFF" then Spear.state = "IDLE" end
  if Spear.state == "IDLE" then
    if now < Spear.nextPoke then Spear.status = "cooldown"; return end
    local list = Targets.collect(c.spear_target_source, c.spear_name_filter, c.spear_name_exclude)
    local t = Targets.pick(list, c.spear_range_studs, c.spear_target_priority)
    if not t then
      Spear.status = "ready, no target in range"
      if c.spear_approach then local far = Targets.pick(list, 60, "nearest"); local h = W.humanoid(); if far and h then pcall(function() h:MoveTo(far.pos) end); Spear.status = "approaching " .. far.name end end
      return
    end
    local h = W.humanoid(); if h then pcall(function() h:MoveTo(W.root().Position) end) end
    Aim.lock(function() return pos(t.inst) end); task.wait(0.12)
    Spear.baseline = enabledGuis()
    Input.centerTap(true); Stats.spear.pokes = Stats.spear.pokes + 1
    task.wait(0.1); Aim.unlock()
    Spear.t0, Spear.state, Spear.status = U.ms(), "START", "poked " .. t.name
  elseif Spear.state == "START" then
    if Spear.newGuis() > 0 then Stats.spear.minigames = Stats.spear.minigames + 1; Spear.state, Spear.t0, Spear.goneAt, Spear.status = "MINI", now, 0, "minigame"
    elseif now - Spear.t0 > c.spear_start_window_s * 1000 then Stats.spear.failed = Stats.spear.failed + 1; Spear.nextPoke = now + c.spear_cooldown_s * 1000; Spear.state, Spear.status = "IDLE", "no minigame started" end
  elseif Spear.state == "MINI" then
    if c.spear_input_mode == "alternate" then Input.set("right", true); task.wait(0.02); Input.set("right", false, true); end
    Input.centerTap(true)
    if Spear.newGuis() == 0 then if Spear.goneAt == 0 then Spear.goneAt = now end else Spear.goneAt = 0 end
    if Spear.goneAt > 0 and now - Spear.goneAt > 500 then Stats.spear.completed = Stats.spear.completed + 1; Spear.nextPoke = now + c.spear_cooldown_s * 1000; Spear.state, Spear.status = "IDLE", "minigame finished"
    elseif now - Spear.t0 > c.spear_minigame_max_s * 1000 then Stats.spear.failed = Stats.spear.failed + 1; Spear.nextPoke = now + c.spear_cooldown_s * 1000; Spear.state, Spear.status = "IDLE", "minigame timed out" end
  end
end

--------------------------------------------------------------------------------
-- Core coordinator: lifecycle, tool arbitration, fault tolerance, respawn handling
--------------------------------------------------------------------------------
Core.running, Core.paused, Core.mode, Core.status, Core.acc, Core.strayAt, Core.strayTries, Core.rodGrace = false, false, "fishing", "STOPPED", 0, 0, 0, 0
function Core.busy() return Tasks.active ~= nil or Appr.state ~= "OFF" end
function Core.yieldTo()
  local cls = Tools.classify(Tools.equippedName())
  if cls == "harpoon" and Cfg.get("harpoon_enabled") then return "harpoon" end
  if cls == "spear" and Cfg.get("spear_enabled") then return "spear" end
end
function Core.start()
  if Core.running then return end
  Stats.startedAt = Stats.startedAt > 0 and Stats.startedAt or U.ms()
  if Cfg.global.dev.input_method ~= nil and Input.method() == "none" then Log.err("No input backend available; see Settings > Compatibility") end
  Core.running, Core.paused, Core.faultCount, Core.acc = true, false, 0, 0
  if Appr.state == "DIALOGUE" then Core.mode = "appraise" end
  if Core.mode == "appraise" then if not Appr.start() then Core.running = false; return end
  else
    Core.mode = "fishing"
    if not Core.yieldTo() and not Tools.isRodEquipped() then Tools.ensureRod() end
    Fish.startCycle()
  end
  Core.status = "RUNNING"; Log.info("started (" .. Core.mode .. ")")
end
function Core.startAppraise() Core.mode = "appraise"; Appr.state = "DIALOGUE"; Core.start() end
function Core.stop(reason)
  local was = Core.running
  Core.running, Core.paused = false, false
  Tasks.abort(); Fish.stop(); Input.releaseAll(true)
  if Appr.state ~= "OFF" then Appr.state = "OFF" end
  Core.mode, Core.status = "fishing", reason and ("STOPPED: " .. reason) or "STOPPED"
  if was then Log.info("stopped" .. (reason and (": " .. reason) or "")) end
end
function Core.pause() if Core.running and not Core.paused then Core.paused = true; Input.releaseAll(true); Core.status = "PAUSED" end end
function Core.resume() if Core.running and Core.paused then Core.paused = false; Core.status = "RUNNING"; if Core.mode == "fishing" then Fish.startCycle() end end end
function Core.emergency()
  Core.stop("emergency stop"); Cfg.set("harpoon_enabled", false); Cfg.set("spear_enabled", false)
  Harpoon.reset("emergency stop"); Spear.reset("emergency stop"); Aim.unlock(); Input.releaseAll(true)
end
function Core.fault(err)
  Input.releaseAll(true); Stats.faults = Stats.faults + 1; Core.faultCount = (Core.faultCount or 0) + 1; Fish.lastFault = tostring(err)
  Log.err(tostring(err)); if Core.faultCount >= 25 then Core.stop("too many errors: " .. tostring(err)) end
end
function Core.run(k)
  if Core.mode == "appraise" then
    if not Appr.update() then Core.running = false; Core.status = "DONE: " .. Appr.status; Core.mode = "fishing"; Input.releaseAll(true) end
    return
  end
  if Fish.phase == "RESPAWN" then return end
  local y = Core.yieldTo()
  if y then
    if Core.status ~= "YIELD: " .. y then Input.releaseAll(true); Fish.phase = "CASTING"; Fish.castPressedAt = 0 end
    Core.status = "YIELD: " .. y; Core.rodGrace = U.ms(); return
  end
  if Core.status:sub(1, 5) == "YIELD" then Core.status = "RUNNING"; Fish.startCycle() end
  if Tasks.update() then return end
  local rod, now = Tools.isRodEquipped(), U.ms()
  if not rod then
    if Fish.phase == "CASTING" then
      Input.set("left", false)
      if now - Core.rodGrace > 1500 then Core.rodGrace = now; Tools.ensureRod() end
      return
    elseif Fish.phase ~= "DONE" then Fish.restart("tool changed"); return end
  end
  if Game.inventoryOpen() and Fish.phase ~= "OFF" then
    if now - Core.strayAt > 1000 and Core.strayTries < 3 then Core.strayAt = now; Core.strayTries = Core.strayTries + 1; Game.closeInventory() end
    return
  else Core.strayTries = 0 end
  Fish.tick(k)
  if Fish.phase ~= Fish.loggedPhase then   -- phase trail in the Dashboard log, so a stuck step is visible
    Log.info(string.format("fishing: %s -> %s%s", tostring(Fish.loggedPhase or "-"), Fish.phase, Fish.power and string.format("  (cast power %.0f%%)", Fish.power) or ""))
    Fish.loggedPhase = Fish.phase
  end
  if Fish.stopRequested then local r = Fish.stopRequested; Fish.stopRequested = nil; Core.stop(r) end
  Webhook.maybeSummary(Tools.lastRod)
end
function Core.tick(dtMs)
  Input.enforce(Fish.maxHoldMs)
  if Core.running and not Core.paused then Stats.activeMs = Stats.activeMs + dtMs end
  if not Core.running or Core.paused then return end
  Core.acc = Core.acc + dtMs
  if Core.acc < Cfg.get("update_rate") then return end
  local k = U.clamp(Cfg.get("update_rate") / Core.acc, 0.25, 2); Core.acc = 0
  local ok, err = pcall(Core.run, k)
  if ok then Core.faultCount = 0 else Core.fault(err) end
end
function Core.onRespawn()
  Input.releaseAll(true); Tasks.abort(); Aim.unlock(); Harpoon.reset("respawn"); Spear.reset("respawn")
  if Core.running and not Core.paused then
    Fish.phase = "RESPAWN"
    task.delay(1.5, function() if Core.running and not Core.paused and Core.mode == "fishing" and Fish.phase == "RESPAWN" then Fish.startCycle() end end)
  end
end

--------------------------------------------------------------------------------
-- Mobile GUI toolkit (Instance.new only; touch-first; theme-aware)
--------------------------------------------------------------------------------
local UI = { themed = {}, tabs = {}, pages = {}, updaters = {}, current = nil, built = false }
function UI.col(role)
  local a = Cfg.global.appearance
  local map = { accent = a.accent, bg = a.bg, text = a.text, border = a.border }
  local c = U.hexColor(map[role], nil)
  if c then return c end
  local d = Cfg.defaultGlobal().appearance
  return U.hexColor(d[role], Color3.new(1, 1, 1))
end
function UI.shade(c, f) return Color3.new(U.clamp(c.R * f, 0, 1), U.clamp(c.G * f, 0, 1), U.clamp(c.B * f, 0, 1)) end
function UI.paint(o, kind) UI.themed[#UI.themed + 1] = { o = o, kind = kind } end
function UI.applyTheme()
  local acc, bg, tx, bd = UI.col("accent"), UI.col("bg"), UI.col("text"), UI.col("border")
  local dark = (bg.R + bg.G + bg.B) / 3 < 0.5
  local raise = dark and 1.35 or 0.93
  for i = #UI.themed, 1, -1 do
    local t = UI.themed[i]
    if not t.o or not t.o.Parent then table.remove(UI.themed, i)
    else
      local k = t.kind
      if k == "bg" then t.o.BackgroundColor3 = bg
      elseif k == "panel" then t.o.BackgroundColor3 = UI.shade(bg, raise)
      elseif k == "raised" then t.o.BackgroundColor3 = UI.shade(bg, raise * 1.25 + (dark and 0.15 or 0))
      elseif k == "accent" then t.o.BackgroundColor3 = acc
      elseif k == "text" then t.o.TextColor3 = tx
      elseif k == "dim" then t.o.TextColor3 = UI.shade(tx, 0.65)
      elseif k == "accenttext" then t.o.TextColor3 = acc
      elseif k == "border" then t.o.Color = bd
      elseif k == "ontext" then t.o.TextColor3 = (acc.R + acc.G + acc.B) / 3 > 0.55 and Color3.new(0, 0, 0) or Color3.new(1, 1, 1)
      end
    end
  end
end
local function new(class, props, parent)
  local o = Instance.new(class)
  for k, v in pairs(props or {}) do o[k] = v end
  if parent then o.Parent = parent end
  return o
end
UI.new = new
function UI.corner(o, r) new("UICorner", { CornerRadius = UDim.new(0, r or 6) }, o) end
function UI.stroke(o) local s = new("UIStroke", { Thickness = 1 }, o); UI.paint(s, "border") end
function UI.label(parent, text, kind, size, order)
  local l = new("TextLabel", { BackgroundTransparency = 1, Text = text, Font = Enum.Font.Gotham, TextSize = size or 14, TextXAlignment = Enum.TextXAlignment.Left,
    TextWrapped = true, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = order or 0, RichText = false }, parent)
  UI.paint(l, kind or "text"); return l
end
function UI.row(parent, h)
  local r = new("Frame", { Size = UDim2.new(1, 0, 0, h or 38), BackgroundTransparency = 0 }, parent)
  UI.paint(r, "panel"); UI.corner(r, 6); return r
end
function UI.button(parent, text, cb, kind, w)
  local b = new("TextButton", { Text = text, Font = Enum.Font.GothamBold, TextSize = 14, AutoButtonColor = true, Size = UDim2.new(w or 1, 0, 0, 38), BorderSizePixel = 0 }, parent)
  UI.corner(b, 6); UI.paint(b, kind == "accent" and "accent" or "raised"); UI.paint(b, kind == "accent" and "ontext" or "text")
  if kind == "danger" then b.BackgroundColor3 = Color3.fromRGB(200, 50, 50); b.TextColor3 = Color3.new(1, 1, 1); UI.themed[#UI.themed] = nil; UI.themed[#UI.themed] = nil end
  b.Activated:Connect(function() local ok, e = pcall(cb, b); if not ok then Log.err("ui: " .. tostring(e)) end end)
  return b
end
function UI.section(page, text) local l = UI.label(page, text, "text", 14); l.Font = Enum.Font.GothamBold; return l end
function UI.status(page, fn, lines)
  local l = UI.label(page, "", "dim", 13); local box = l
  UI.updaters[#UI.updaters + 1] = { page = page, fn = function() local ok, s = pcall(fn); box.Text = ok and tostring(s) or ("(error) " .. tostring(s)) end }
  return l
end
-- label (left) / live value (right) card row, like a status card
function UI.stat(page, label, fn, colorFn)
  local r = UI.row(page, 30)
  local l = new("TextLabel", { BackgroundTransparency = 1, Text = label, Font = Enum.Font.Gotham, TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left,
    Size = UDim2.new(0.42, -10, 1, 0), Position = UDim2.new(0, 10, 0, 0), TextTruncate = Enum.TextTruncate.AtEnd }, r); UI.paint(l, "text")
  local v = new("TextLabel", { BackgroundTransparency = 1, Text = "---", Font = Enum.Font.GothamBold, TextSize = 13, TextXAlignment = Enum.TextXAlignment.Right,
    Size = UDim2.new(0.58, -10, 1, 0), Position = UDim2.new(0.42, 0, 0, 0), TextTruncate = Enum.TextTruncate.AtEnd }, r); UI.paint(v, "accenttext")
  UI.updaters[#UI.updaters + 1] = { page = page, fn = function() local ok, s = pcall(fn); v.Text = ok and tostring(s) or "(err)"; if colorFn then local ok2, c = pcall(colorFn); if ok2 and c then v.TextColor3 = c end end end }
  return r
end
function UI.stats(page, defs) for _, d in ipairs(defs) do UI.stat(page, d[1], d[2], d[3]) end end
UI.GOOD, UI.BAD = Color3.fromRGB(80, 210, 120), Color3.fromRGB(235, 90, 90)

-- generic setting widgets: get/set closures
-- a setting row: title (+ optional one-line description under it), control area on the right
local function settingRow(page, text, desc, wFrac)
  local r = UI.row(page, desc and 54 or 40)
  local w = wFrac or 0.55
  local lb = new("TextLabel", { BackgroundTransparency = 1, Text = text, Font = Enum.Font.Gotham, TextSize = 14, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = desc and Enum.TextYAlignment.Top or Enum.TextYAlignment.Center,
    Size = UDim2.new(w, -14, 0, desc and 22 or 40), Position = UDim2.new(0, 10, 0, desc and 6 or 0), TextTruncate = Enum.TextTruncate.AtEnd }, r); UI.paint(lb, "text")
  if desc then
    local d = new("TextLabel", { BackgroundTransparency = 1, Text = desc, Font = Enum.Font.Gotham, TextSize = 11, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
      TextWrapped = true, Size = UDim2.new(w, -14, 0, 24), Position = UDim2.new(0, 10, 0, 27) }, r); UI.paint(d, "dim")
  end
  return r
end
function UI.toggle(page, text, get, set, desc)
  local r = settingRow(page, text, desc, 0.78)
  local b = new("TextButton", { Text = "", Size = UDim2.new(0, 50, 0, 26), Position = UDim2.new(1, -60, 0.5, -13), BorderSizePixel = 0, AutoButtonColor = false }, r); UI.corner(b, 13)
  local dot = new("Frame", { Size = UDim2.new(0, 20, 0, 20), BorderSizePixel = 0, BackgroundColor3 = Color3.new(1, 1, 1) }, b); UI.corner(dot, 10)
  local function draw() local on = get(); dot.Position = on and UDim2.new(1, -23, 0.5, -10) or UDim2.new(0, 3, 0.5, -10); b.BackgroundColor3 = on and UI.col("accent") or Color3.fromRGB(70, 74, 84) end
  b.Activated:Connect(function() set(not get()); draw() end); draw()
  UI.updaters[#UI.updaters + 1] = { page = page, fn = draw }
  return r
end
function UI.input(page, text, get, set, numeric, desc)
  local r = settingRow(page, text, desc, 0.55)
  local tb = new("TextBox", { Text = tostring(get()), ClearTextOnFocus = false, Font = Enum.Font.Gotham, TextSize = 14, Size = UDim2.new(0.45, -10, 0, 28), Position = UDim2.new(0.55, 0, 0.5, -14),
    BorderSizePixel = 0, TextTruncate = Enum.TextTruncate.AtEnd, PlaceholderText = "" }, r); UI.corner(tb, 5); UI.paint(tb, "raised"); UI.paint(tb, "text")
  tb.FocusLost:Connect(function() set(tb.Text); tb.Text = tostring(get()) end)
  UI.updaters[#UI.updaters + 1] = { page = page, fn = function() if not tb:IsFocused() then tb.Text = tostring(get()) end end }
  return tb
end
function UI.enum(page, text, get, set, options, desc)
  local r = settingRow(page, text, desc, 0.55)
  local b = new("TextButton", { Text = tostring(get()) .. "  v", Font = Enum.Font.GothamBold, TextSize = 13, Size = UDim2.new(0.45, -10, 0, 28), Position = UDim2.new(0.55, 0, 0.5, -14), BorderSizePixel = 0 }, r)
  UI.corner(b, 5); UI.paint(b, "raised"); UI.paint(b, "accenttext")
  b.Activated:Connect(function() local i = U.find(options, get()) or 0; set(options[(i % #options) + 1]); b.Text = tostring(get()) .. "  v" end)
  UI.updaters[#UI.updaters + 1] = { page = page, fn = function() b.Text = tostring(get()) .. "  v" end }
  return b
end
-- one-line explanations shown under setting titles
UI.DESC = {
  harpoon_enabled = "Fires an equipped harpoon at targets in range, then plays the pull minigame",
  harpoon_max_range = "In studs, 10 to 500. Longer shots are likelier to hit terrain",
  harpoon_block_after_misses = "Skip a target after this many misses. 0 never blocks",
  harpoon_target_source = "highlight = the game's glowing targets, names = the filter below",
  harpoon_name_filter = "Comma list of names to hunt. Blank = any",
  harpoon_range_override = "0 uses the equipped gun's own range",
  spear_enabled = "Pokes the nearest target, then clicks through the minigame",
  spear_range_studs = "ASSUMED value, tune it on your device",
  spear_cooldown_s = "ASSUMED value, tune it on your device",
  cast_mode = "short or perfect release point; custom uses the power below",
  cast_timeout_ms = "Give up and recast if nothing bites in this time",
  shake_method = "click taps the shake button, nav selects it, signal fires its event",
  update_rate = "Controller tick in ms. Lower is smoother but heavier",
  completion_threshold = "Reel progress that counts as a catch",
  auto_totem_enabled = "Places totems for you between casts",
  auto_totem_name = "Which totem to place",
  auto_appraise_mutation = "Stops when the held fish rolls this mutation",
  sovereign_recharge_enabled = "Needs the Enchant Anywhere gamepass; runs between casts",
  rod_name_override = "Blank = detect the rod automatically",
}
function UI.setting(page, key)   -- builds the right widget for a profile schema key
  local e = Cfg.INDEX[key]; if not e then return end
  local t = e[2]
  local get = function() return Cfg.profile[key] end
  local set = function(v) Cfg.set(key, v) end
  local d = UI.DESC[key]
  if t == "bool" then return UI.toggle(page, e[6], get, set, d)
  elseif t == "enum" then return UI.enum(page, e[6], get, set, e[4], d)
  elseif t == "str" then return UI.input(page, e[6], get, set, nil, d)
  else return UI.input(page, e[6], get, set, true, d or ("Range " .. tostring(e[4]) .. " to " .. tostring(e[5]))) end
end
function UI.gsetting(page, group, key, text, kind, opts, lo, hi)
  local tbl = Cfg.global[group]
  local get = function() return tbl[key] end
  local function set(v)
    if kind == "bool" then tbl[key] = v and true or false
    elseif kind == "num" then local n = tonumber(v); if U.isNum(n) then tbl[key] = U.clamp(n, lo or -1e9, hi or 1e9) end
    elseif kind == "enum" then tbl[key] = v
    else tbl[key] = tostring(v) end
    Cfg.dirty = true
  end
  if kind == "bool" then return UI.toggle(page, text, get, set)
  elseif kind == "enum" then return UI.enum(page, text, get, set, opts)
  else return UI.input(page, text, get, set) end
end

-- page / tab creation ---------------------------------------------------------------
UI.TITLES = { Dashboard = "Dashboard", Fishing = "Fishing", Appraise = "Auto Appraise", Totems = "Fishing Add-ons", Recharge = "Sovereign Recharge", Harpoon = "Harpoon", Spear = "Spear", Statistics = "Statistics", Settings = "Settings" }
function UI.newPage(name)
  local sf = new("ScrollingFrame", { Name = name, BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.new(1, 0, 1, 0), CanvasSize = UDim2.new(0, 0, 0, 0),
    AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 4, Visible = false, ScrollingDirection = Enum.ScrollingDirection.Y }, UI.content)
  new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, sf)
  new("UIPadding", { PaddingRight = UDim.new(0, 8), PaddingLeft = UDim.new(0, 2), PaddingBottom = UDim.new(0, 10) }, sf)
  local t = UI.label(sf, UI.TITLES[name] or name, "text", 22); t.Font = Enum.Font.GothamBold; t.Size = UDim2.new(1, 0, 0, 34)
  UI.pages[name] = sf; return sf
end
function UI.show(name)
  UI.current = name
  for n, p in pairs(UI.pages) do p.Visible = (n == name) end
  local bg = UI.col("bg"); local dark = (bg.R + bg.G + bg.B) / 3 < 0.5
  for n, b in pairs(UI.tabs) do
    local on = (n == name)
    b.TextColor3 = on and UI.col("accent") or UI.shade(UI.col("text"), 0.7); b.Font = on and Enum.Font.GothamBold or Enum.Font.Gotham
    b.BackgroundTransparency = on and 0 or 1; b.BackgroundColor3 = UI.shade(bg, dark and 2.1 or 0.88)
  end
  UI.refresh()
end
function UI.refresh()
  for _, u in ipairs(UI.updaters) do
    if u.page == UI.pages[UI.current] or u.page == UI.top then pcall(u.fn) end
  end
end
function UI.notify(msg) if UI.toast then UI.toast.Text = tostring(msg); UI.toastAt = U.ms() end; Log.info(msg) end
function UI.textBox(page, height, text)   -- read-only multi-line box (selectable for copy)
  local tb = new("TextBox", { Text = text or "", MultiLine = true, TextEditable = true, ClearTextOnFocus = false, TextWrapped = true, Font = Enum.Font.Code, TextSize = 12,
    TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, Size = UDim2.new(1, 0, 0, height or 120), BorderSizePixel = 0 }, page)
  UI.corner(tb, 6); UI.paint(tb, "raised"); UI.paint(tb, "text"); return tb
end

--------------------------------------------------------------------------------
-- Text builders used by status lines
--------------------------------------------------------------------------------
local function runState()
  if not Core.running then return Core.status end
  return Core.status .. " | " .. Core.mode .. " | " .. (Core.mode == "fishing" and Fish.phase or Appr.state)
end
local function dashText()
  return string.format("State: %s\nRod: %s   Task: %s\nProgress: %s\nCaught %d  Lost %d  (%.1f%%)   Timeouts %d   Totems %d\nRuntime: %s   Faults: %d%s",
    runState(), Tools.equippedName() ~= "" and Tools.equippedName() or "---", Tasks.statusText(), Fish.progress and string.format("%.0f%%", Fish.progress) or "---",
    Stats.caught, Stats.lost, Stats.rate(), Stats.castTimeouts, Stats.totemPops, U.fmtDur(Stats.activeMs / 1000), Stats.faults,
    Fish.lastFault ~= "" and ("\nLast error: " .. Fish.lastFault) or "")
end
local function scanUI()
  local out, pg, n = {}, W.playerGui(), 0
  if not pg then return "PlayerGui not found" end
  for _, g in ipairs(pg:GetChildren()) do
    if g:IsA("ScreenGui") and g ~= OM.gui then
      out[#out + 1] = (g.Enabled and "[on ] " or "[off] ") .. g.Name
      if g.Enabled then
        for _, d in ipairs(g:GetDescendants()) do
          if (d:IsA("TextButton") or d:IsA("TextLabel")) and W.visible(d) and U.trim(d.Text) ~= "" then
            n = n + 1; if n > 160 then break end
            out[#out + 1] = "   " .. d.ClassName:sub(1, 5) .. " " .. d.Name .. " = " .. U.trim(d.Text):sub(1, 40) .. "  @" .. g.Name
          end
        end
      end
    end
  end
  return table.concat(out, "\n")
end
local function compatText()
  local out = { "Executor: " .. tostring(Env.executor), "Input backend in use: " .. Input.method(), "" }
  for _, name in ipairs(Env.order) do local c = Env.caps[name]; out[#out + 1] = (c.ok and "[OK]  " or "[--]  ") .. name .. "  (" .. c.note .. ")" end
  out[#out + 1] = ""; out[#out + 1] = "Settings persist to disk: " .. (Cfg.persistent and "yes" or "NO (memory only; use Export)")
  return table.concat(out, "\n")
end
local function listText(cls, none) local l = Tools.listByClass(cls); return #l > 0 and ("Detected: " .. table.concat(l, ", ")) or none end

--------------------------------------------------------------------------------
-- Panel: draggable / resizable window, minimise pill, tabs, always-visible STOP
--------------------------------------------------------------------------------
local NOTICE_TEXT = [[OpenMacro Fisch - Delta Android Edition (UNOFFICIAL port)
Derivative work of "OpenMacro XTernal v0.2.63"
Copyright (c) 2026 (@anorexc). License: AGPL-3.0-only.
Original design and development: Misery (@anorexc). Maintained by: Shinkting (@Invermatic1).
This port is not an official OpenMacro release and is not endorsed by its authors.

NOTICE (reproduced as the original license requires): retain this NOTICE and reproduce it in documentation and/or a user-visible About/Credits location; retain all copyright, license and authorship notices; make the complete Corresponding Source available under AGPL-3.0. This single .lua file is the complete corresponding source of this port. Full license: https://www.gnu.org/licenses/agpl-3.0.txt

No telemetry. No device identifiers. No anti-cheat bypass. The only network use is the Discord webhook URL you enter yourself (off by default).
Executors violate the Roblox Terms of Use; your account may be actioned. Use at your own risk.]]

function UI.drag(handle, target, onEnd)
  local dragging, startPos, orig = false, nil, nil
  handle.InputBegan:Connect(function(i)
    if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
      dragging, startPos, orig = true, i.Position, target.Position
      i.Changed:Connect(function() if i.UserInputState == Enum.UserInputState.End then dragging = false; if onEnd then onEnd() end end end)
    end
  end)
  local c = Env.UIS.InputChanged:Connect(function(i)
    if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
      local sc = U.clamp(Cfg.global.appearance.scale, 0.6, 2)
      local d = (i.Position - startPos) / sc
      local vp = W.viewport() / sc
      local x = U.clamp(orig.X.Offset + d.X, 0, math.max(0, vp.X - 80)); local y = U.clamp(orig.Y.Offset + d.Y, 0, math.max(0, vp.Y - 40))
      target.Position = UDim2.new(0, x, 0, y)
    end
  end)
  U.cleanup(function() c:Disconnect() end)
end
function UI.resizer(handle, target, onEnd)
  local active, startPos, orig = false, nil, nil
  handle.InputBegan:Connect(function(i)
    if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
      active, startPos, orig = true, i.Position, target.Size
      i.Changed:Connect(function() if i.UserInputState == Enum.UserInputState.End then active = false; if onEnd then onEnd() end end end)
    end
  end)
  local c = Env.UIS.InputChanged:Connect(function(i)
    if active and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
      local sc = U.clamp(Cfg.global.appearance.scale, 0.6, 2)
      local d = (i.Position - startPos) / sc
      local vp = W.viewport() / sc
      target.Size = UDim2.new(0, U.clamp(orig.X.Offset + d.X, 300, vp.X), 0, U.clamp(orig.Y.Offset + d.Y, 220, vp.Y))
    end
  end)
  U.cleanup(function() c:Disconnect() end)
end
local function btnRow(page, defs)
  local f = new("Frame", { Size = UDim2.new(1, 0, 0, 38), BackgroundTransparency = 1 }, page)
  new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, f)
  for i, d in ipairs(defs) do local b = UI.button(f, d[1], d[2], d[3], 1 / #defs); b.Size = UDim2.new(1 / #defs, -6 * (#defs - 1) / #defs, 1, 0); b.LayoutOrder = i end
  return f
end
-- The window can cover the on-screen joystick / the game's SHAKE button, so Start folds it into the small pill.
local function afterStart() if Core.running and Cfg.global.appearance.min_on_start and UI.setMin then UI.setMin(true) end end
local function startStop(page)
  btnRow(page, {
    { "Start", function() Core.start(); UI.notify(Core.status); afterStart() end, "accent" },
    { "Pause/Resume", function() if Core.paused then Core.resume() else Core.pause() end end },
    { "Stop", function() Core.stop() end },
  })
end

function UI.build()
  local parent
  local ok, h = pcall(function() return Env.gethui and Env.gethui() end)
  if ok and h then parent = h end
  if not parent then local ok2 = pcall(function() local t = Instance.new("ScreenGui"); t.Parent = Env.CoreGui; t:Destroy() end); if ok2 then parent = Env.CoreGui end end
  if not parent then parent = W.playerGui() end
  local a = Cfg.global.appearance
  do  -- keep a saved window on-screen when the device/viewport changed
    local vp = W.viewport() / U.clamp(a.scale, 0.6, 2)
    a.w = U.clamp(a.w, 300, math.max(300, vp.X)); a.h = U.clamp(a.h, 220, math.max(220, vp.Y))
    a.x = U.clamp(a.x, 0, math.max(0, vp.X - 120)); a.y = U.clamp(a.y, 0, math.max(0, vp.Y - 50))
    a.px = U.clamp(a.px, 0, math.max(0, vp.X - 160)); a.py = U.clamp(a.py, 0, math.max(0, vp.Y - 40))
  end
  local gui = new("ScreenGui", { Name = "OpenMacroFisch_" .. tostring(math.random(1000, 9999)), ResetOnSpawn = false, DisplayOrder = 9999, IgnoreGuiInset = true, ZIndexBehavior = Enum.ZIndexBehavior.Sibling })
  pcall(function() gui.Parent = parent end)
  if not gui.Parent then gui.Parent = W.playerGui() end
  OM.gui = gui; U.cleanup(function() pcall(function() gui:Destroy() end) end)
  UI.top = {}
  new("UIScale", { Scale = U.clamp(a.scale, 0.6, 2) }, gui); UI.scale = gui:FindFirstChildOfClass("UIScale")

  -- window
  local panel = new("Frame", { Name = "Panel", Size = UDim2.new(0, a.w, 0, a.h), Position = UDim2.new(0, a.x, 0, a.y), BorderSizePixel = 0, Visible = not a.minimized, ClipsDescendants = true }, gui)
  UI.corner(panel, 10); UI.stroke(panel); UI.paint(panel, "bg"); UI.panel = panel
  local title = new("Frame", { Size = UDim2.new(1, 0, 0, 36), BorderSizePixel = 0 }, panel); UI.paint(title, "panel")
  local tl = new("TextLabel", { BackgroundTransparency = 1, Text = "OpenMacro Fisch  v" .. OM_VERSION, Font = Enum.Font.GothamBold, TextSize = 14, TextXAlignment = Enum.TextXAlignment.Left,
    Size = UDim2.new(1, -200, 1, 0), Position = UDim2.new(0, 30, 0, 0), TextTruncate = Enum.TextTruncate.AtEnd }, title); UI.paint(tl, "text")
  local dot = new("Frame", { Size = UDim2.new(0, 12, 0, 12), Position = UDim2.new(0, 10, 0.5, -6), BorderSizePixel = 0 }, title); UI.corner(dot, 6)
  local stopB = new("TextButton", { Text = "STOP", Font = Enum.Font.GothamBold, TextSize = 13, Size = UDim2.new(0, 56, 0, 26), Position = UDim2.new(1, -128, 0.5, -13), BackgroundColor3 = Color3.fromRGB(200, 50, 50),
    TextColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0 }, title); UI.corner(stopB, 6)
  local minB = new("TextButton", { Text = "-", Font = Enum.Font.GothamBold, TextSize = 18, Size = UDim2.new(0, 28, 0, 26), Position = UDim2.new(1, -66, 0.5, -13), BorderSizePixel = 0 }, title)
  UI.corner(minB, 6); UI.paint(minB, "raised"); UI.paint(minB, "text")
  local clsB = new("TextButton", { Text = "X", Font = Enum.Font.GothamBold, TextSize = 14, Size = UDim2.new(0, 28, 0, 26), Position = UDim2.new(1, -34, 0.5, -13), BorderSizePixel = 0 }, title)
  UI.corner(clsB, 6); UI.paint(clsB, "raised"); UI.paint(clsB, "text")

  local function savePos() a.x, a.y = panel.Position.X.Offset, panel.Position.Y.Offset; a.w, a.h = panel.Size.X.Offset, panel.Size.Y.Offset; Cfg.dirty = true end
  UI.drag(title, panel, savePos)

  -- sidebar navigation (replaces the old top tab bar)
  local side = new("ScrollingFrame", { Size = UDim2.new(0, 70, 1, -64), Position = UDim2.new(0, 4, 0, 40), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 0,
    CanvasSize = UDim2.new(0, 0, 0, 0), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollingDirection = Enum.ScrollingDirection.Y }, panel)
  new("UIListLayout", { Padding = UDim.new(0, 3), SortOrder = Enum.SortOrder.LayoutOrder }, side)
  local divider = new("Frame", { Size = UDim2.new(0, 1, 1, -64), Position = UDim2.new(0, 77, 0, 40), BorderSizePixel = 0 }, panel); UI.paint(divider, "raised")
  UI.content = new("Frame", { Size = UDim2.new(1, -88, 1, -66), Position = UDim2.new(0, 82, 0, 40), BackgroundTransparency = 1 }, panel)
  UI.toast = new("TextLabel", { Size = UDim2.new(1, -30, 0, 20), Position = UDim2.new(0, 8, 1, -22), BackgroundTransparency = 1, Text = "", Font = Enum.Font.Gotham, TextSize = 12,
    TextXAlignment = Enum.TextXAlignment.Left }, panel); UI.paint(UI.toast, "accenttext")
  local grip = new("TextButton", { Text = "//", Font = Enum.Font.GothamBold, TextSize = 12, Size = UDim2.new(0, 26, 0, 22), Position = UDim2.new(1, -26, 1, -22), BackgroundTransparency = 1 }, panel); UI.paint(grip, "dim")
  UI.resizer(grip, panel, savePos)

  -- minimised pill
  local pill = new("Frame", { Size = UDim2.new(0, 150, 0, 34), Position = UDim2.new(0, a.px, 0, a.py), BorderSizePixel = 0, Visible = a.minimized }, gui); UI.corner(pill, 17); UI.stroke(pill); UI.paint(pill, "panel")
  local pdot = new("Frame", { Size = UDim2.new(0, 12, 0, 12), Position = UDim2.new(0, 10, 0.5, -6), BorderSizePixel = 0 }, pill); UI.corner(pdot, 6)
  local pOpen = new("TextButton", { Text = "OpenMacro", Font = Enum.Font.GothamBold, TextSize = 13, Size = UDim2.new(0, 80, 1, 0), Position = UDim2.new(0, 26, 0, 0), BackgroundTransparency = 1 }, pill); UI.paint(pOpen, "text")
  local pStop = new("TextButton", { Text = "STOP", Font = Enum.Font.GothamBold, TextSize = 11, Size = UDim2.new(0, 40, 0, 22), Position = UDim2.new(1, -44, 0.5, -11), BackgroundColor3 = Color3.fromRGB(200, 50, 50),
    TextColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0 }, pill); UI.corner(pStop, 6)
  local function setMin(m)
    a.minimized = m; panel.Visible = not m; pill.Visible = m; Cfg.dirty = true
  end
  UI.setMin = setMin
  UI.drag(pill, pill, function() a.px, a.py = pill.Position.X.Offset, pill.Position.Y.Offset; Cfg.dirty = true end)
  minB.Activated:Connect(function() setMin(true) end); pOpen.Activated:Connect(function() setMin(false) end)
  local function eStop() Core.emergency(); UI.notify("EMERGENCY STOP: macro, harpoon and spear disabled"); UI.refresh() end
  stopB.Activated:Connect(eStop); pStop.Activated:Connect(eStop)
  clsB.Activated:Connect(function() UI.notify("Closing..."); task.defer(function() if ENV.__OpenMacroFischDelta then ENV.__OpenMacroFischDelta.shutdown() end end) end)

  UI.updaters[#UI.updaters + 1] = { page = UI.top, fn = function()
    local c = Core.paused and Color3.fromRGB(240, 190, 50) or (Core.running and Color3.fromRGB(70, 210, 110) or Color3.fromRGB(140, 140, 150))
    if Harpoon.state ~= "OFF" or Spear.state ~= "OFF" then if not Core.running then c = Color3.fromRGB(90, 160, 255) end end
    dot.BackgroundColor3 = c; pdot.BackgroundColor3 = c
    if UI.toastAt and U.ms() - UI.toastAt > 6000 then UI.toast.Text = ""; UI.toastAt = nil end
  end }

  -- tabs + pages ------------------------------------------------------------------
  local order = { "Dashboard", "Fishing", "Appraise", "Totems", "Recharge", "Harpoon", "Spear", "Statistics", "Settings" }
  local short = { Dashboard = "Home", Statistics = "Stats", Appraise = "Appraise" }
  for i, name in ipairs(order) do
    local b = new("TextButton", { Text = short[name] or name, Font = Enum.Font.Gotham, TextSize = 12, Size = UDim2.new(1, 0, 0, 36), BackgroundTransparency = 1, BorderSizePixel = 0, LayoutOrder = i, AutoButtonColor = false }, side)
    UI.corner(b, 6)
    b.Activated:Connect(function() UI.show(name) end); UI.tabs[name] = b
  end
  UI.buildPages()
  UI.applyTheme(); UI.show("Dashboard")
  UI.built = true
end

--------------------------------------------------------------------------------
-- Pages
--------------------------------------------------------------------------------
function UI.buildPages()
  local P
  -- Dashboard
  P = UI.newPage("Dashboard")
  UI.section(P, "Status")
  UI.stats(P, {
    { "State", runState }, { "Rod", function() local n = Tools.equippedName(); return n ~= "" and n or "---" end }, { "Task", Tasks.statusText },
    { "Reel progress", function() return Fish.progress and string.format("%.0f%%", Fish.progress) or "---" end },
    { "Runtime", function() return U.fmtDur(Stats.activeMs / 1000) end },
    { "Caught", function() return Stats.caught end, function() return UI.GOOD end }, { "Lost", function() return Stats.lost end, function() return Stats.lost > 0 and UI.BAD or nil end },
    { "Faults", function() return Stats.faults end },
  })
  UI.status(P, function() return Fish.lastFault ~= "" and ("Last error: " .. Fish.lastFault) or "" end)
  startStop(P)
  btnRow(P, { { "Emergency STOP ALL", function() Core.emergency(); UI.notify("EMERGENCY STOP") end, "danger" } })
  UI.stats(P, { { "Harpoon", function() return Harpoon.status end }, { "Spear", function() return Spear.status end } })
  UI.section(P, "Recent log")
  local lg = UI.textBox(P, 130, ""); UI.updaters[#UI.updaters + 1] = { page = P, fn = function() if not lg:IsFocused() then local n = #Log.lines; local t = {}; for i = math.max(1, n - 9), n do t[#t + 1] = Log.lines[i] end; lg.Text = table.concat(t, "\n") end end }

  -- Fishing
  P = UI.newPage("Fishing")
  UI.section(P, "Status")
  UI.stats(P, {
    { "Phase", function() return Core.running and Fish.phase or "stopped" end }, { "Rod kind", function() return Fish.rodKind() end },
    { "Cast power", function() return Fish.power and string.format("%.0f%%", Fish.power) or "---" end },
    { "Reel progress", function() return Fish.progress and string.format("%.0f%%", Fish.progress) or "---" end },
    { "Input", function() return Input.held.left and "holding" or "released" end },
    { "Caught / Lost", function() return Stats.caught .. " / " .. Stats.lost end }, { "Success rate", function() return string.format("%.1f%%", Stats.rate()) end },
  })
  startStop(P)
  UI.section(P, "Configuration")
  for _, k in ipairs({ "cast_mode", "cast_power_custom", "cast_timeout_ms", "pre_cast_delay_ms", "post_cast_delay_ms", "cast_on_timeout", "rod_name_override" }) do UI.setting(P, k) end
  UI.section(P, "Shake / completion")
  for _, k in ipairs({ "shake_method", "shake_interval_ms", "completion_threshold", "fishing_action_delay_ms", "reel_read_mode" }) do UI.setting(P, k) end
  UI.gsetting(P, "dev", "shake_path", "Shake button path (UNVERIFIED)", "str")
  UI.section(P, "Reel controller (PWM / PID)")
  for _, k in ipairs({ "update_rate", "prediction_strength", "neutral_duty_cycle", "close_threshold", "velocity_damping", "proportional_gain", "derivative_gain", "edge_boundary" }) do UI.setting(P, k) end
  UI.section(P, "Lullaby")
  UI.enum(P, "Lullaby buff to chase", function() return Cfg.global.user.lullaby_mode end, function(v) Cfg.global.user.lullaby_mode = v; Cfg.dirty = true end, Cfg.LULLABY)
  UI.label(P, "Rods are auto-detected from the equipped tool name: Bellona, Pinion, Requiem, Tranquility, Lullaby, Stellarwave, Dreambreaker.", "dim", 12)

  -- Appraise
  P = UI.newPage("Appraise")
  UI.label(P, "Stand next to the Appraiser, hold the fish to roll, then press Start. Costs in-game coins every roll.", "dim", 12)
  UI.status(P, function() return "Status: " .. Appr.status .. "\nRolls " .. Stats.appraise.rolls .. "   Found " .. Stats.appraise.found .. "   Failed " .. Stats.appraise.failed .. "   C$ spent " .. U.fmtInt(Stats.appraise.spent) end)
  UI.setting(P, "auto_appraise_mutation")
  btnRow(P, { { "Start Appraise", function() if Core.running then UI.notify("Stop the macro first") else Core.startAppraise(); UI.notify(Appr.status); afterStart() end end, "accent" }, { "Stop", function() Core.stop() end } })

  -- Totems
  P = UI.newPage("Totems")
  UI.status(P, function() return listText("totem", "No totem tool detected in inventory.") .. "\nState: " .. Totem.state .. "  " .. Totem.status .. "\nPopped: " .. Stats.totemPops end)
  for _, k in ipairs({ "auto_totem_enabled", "auto_totem_name", "auto_totem_mode", "auto_totem_interval_sec", "public_server_enabled" }) do UI.setting(P, k) end
  UI.label(P, "Aurora Totem workflow: Sundial Totem to reach night, then Aurora Totem. Runs between casts only. Blocked in public servers unless Public server mode is on.", "dim", 12)

  -- Recharge
  P = UI.newPage("Recharge")
  UI.status(P, function() local pw = Rech.readPower(); return string.format("State: %s\nPower: %s\nGamepass: %s\nRounds %d   Failures %d%s", Rech.state, pw and (pw .. "%") or "---", tostring(Rech.hasPass()), Stats.recharge.rounds, Stats.recharge.failures, Rech.outOfRelics and "\nOut of relics: disabled until restart" or "") end)
  for _, k in ipairs({ "sovereign_recharge_enabled", "sovereign_recharge_relic", "sovereign_recharge_min_percent", "sovereign_recharge_max_percent" }) do UI.setting(P, k) end
  UI.label(P, "Needs the Enchant Anywhere gamepass and Sovereign rod. Runs between casts only.", "dim", 12)

  -- Harpoon
  P = UI.newPage("Harpoon")
  UI.label(P, "EXPERIMENTAL. Aims and fires the equipped harpoon gun at highlighted targets in range, then clicks PULL. Per-gun range/reload come from community guides; the in-game GUI names are unverified, so use Settings > Scan UI if PULL is not detected.", "dim", 12)
  UI.section(P, "Hunt")
  UI.stats(P, {
    { "Status", function() return Harpoon.status end },
    { "Gun", function() local n = Tools.equippedName(); if Tools.classify(n) ~= "harpoon" then return listText("harpoon", "none found"):gsub("^Detected: ", "") end; local r, c, known = Tools.harpoonStats(n); return string.format("%s  %s studs / %ss%s", n, r, c, known and "" or " (defaults)") end },
    { "Shots", function() return Stats.harpoon.shots end }, { "Hits", function() return Stats.harpoon.hits end }, { "Missed", function() return Stats.harpoon.misses end },
    { "Blocked targets", function() return Stats.harpoon.blocked end }, { "Errors", function() return Stats.harpoon.errors end },
  })
  UI.section(P, "Catches")
  UI.stats(P, { { "Pull minigames finished", function() return Stats.harpoon.pulls end, function() return UI.GOOD end }, { "Last", function() return Stats.harpoon.last end } })
  UI.label(P, "The game does not expose a caught/escaped result to this script, so finished pulls are counted without a verdict.", "dim", 12)
  btnRow(P, { { "Clear blocked", function() Harpoon.clearBlocked(); UI.notify("Blocked targets cleared") end } })
  UI.toggle(P, "Auto Harpoon (acts only while a harpoon is equipped)", function() return Cfg.profile.harpoon_enabled end, function(v) Cfg.set("harpoon_enabled", v) end, UI.DESC.harpoon_enabled)
  btnRow(P, { { "Equip harpoon", function() local l = Tools.listByClass("harpoon"); if l[1] then Tools.equip(Tools.find(l[1])); UI.notify("Equipped " .. l[1]) else UI.notify("No harpoon found") end end }, { "Equip rod", function() Tools.ensureRod() end } })
  for _, k in ipairs({ "harpoon_target_source", "harpoon_name_filter", "harpoon_name_exclude", "harpoon_target_priority", "harpoon_max_range", "harpoon_block_after_misses", "harpoon_range_override", "harpoon_range_margin", "harpoon_cooldown_override_s", "harpoon_aim_method", "harpoon_aim_lead_s", "harpoon_hold_aim", "harpoon_hit_window_s", "harpoon_pull_enabled", "harpoon_pull_interval_ms", "harpoon_click_curse", "harpoon_max_pull_s", "harpoon_retry_delay_s" }) do UI.setting(P, k) end

  -- Spear
  P = UI.newPage("Spear")
  UI.label(P, "EXPERIMENTAL / HEURISTIC. Guides disagree on how spear fishing works and give no range or cooldown, so those values are ASSUMED and user-tunable. The bot pokes the nearest target, then clicks while a new on-screen minigame is present.", "dim", 12)
  UI.section(P, "Hunt")
  UI.stats(P, { { "Status", function() return Spear.status end }, { "Spear", function() return listText("spear", "none found"):gsub("^Detected: ", "") end },
    { "Pokes", function() return Stats.spear.pokes end }, { "Minigames", function() return Stats.spear.minigames end }, { "Completed", function() return Stats.spear.completed end, function() return UI.GOOD end }, { "Failed", function() return Stats.spear.failed end } })
  UI.toggle(P, "Auto Spear (acts only while a spear is equipped)", function() return Cfg.profile.spear_enabled end, function(v) Cfg.set("spear_enabled", v) end, UI.DESC.spear_enabled)
  btnRow(P, { { "Equip spear", function() local l = Tools.listByClass("spear"); if l[1] then Tools.equip(Tools.find(l[1])); UI.notify("Equipped " .. l[1]) else UI.notify("No spear found") end end }, { "Equip rod", function() Tools.ensureRod() end } })
  for _, k in ipairs({ "spear_target_source", "spear_name_filter", "spear_name_exclude", "spear_target_priority", "spear_range_studs", "spear_approach", "spear_input_mode", "spear_click_interval_ms", "spear_start_window_s", "spear_minigame_max_s", "spear_cooldown_s" }) do UI.setting(P, k) end

  -- Statistics
  P = UI.newPage("Statistics")
  UI.section(P, "Fishing")
  UI.stats(P, { { "Caught", function() return Stats.caught end, function() return UI.GOOD end }, { "Lost", function() return Stats.lost end }, { "Success rate", function() return string.format("%.1f%%", Stats.rate()) end },
    { "Cast timeouts", function() return Stats.castTimeouts end }, { "Totems popped", function() return Stats.totemPops end }, { "Active time", function() return U.fmtDur(Stats.activeMs / 1000) end } })
  UI.section(P, "Other")
  UI.stats(P, { { "Harpoon shots / hits / pulls", function() return Stats.harpoon.shots .. " / " .. Stats.harpoon.hits .. " / " .. Stats.harpoon.pulls end },
    { "Spear pokes / completed", function() return Stats.spear.pokes .. " / " .. Stats.spear.completed end },
    { "Appraise found / failed", function() return Stats.appraise.found .. " / " .. Stats.appraise.failed end }, { "Recharge failures", function() return Stats.recharge.failures end } })
  btnRow(P, { { "Reset stats", function() Stats.reset(); UI.notify("Stats reset") end } })
  UI.section(P, "Discord webhook (optional, off by default)")
  UI.label(P, "Only discord.com webhook URLs are accepted. The URL is stored in settings.json on this device and is never included in exported profiles.", "dim", 12)
  UI.gsetting(P, "webhook", "enabled", "Webhook enabled", "bool")
  UI.gsetting(P, "webhook", "url", "Webhook URL", "str")
  UI.gsetting(P, "webhook", "interval_min", "Summary interval (min)", "num", nil, 1, 1440)
  for _, f in ipairs({ { "runtime", "Include runtime" }, { "fish", "Include caught/lost" }, { "rate", "Include success rate" }, { "timeouts", "Include timeouts" }, { "pops", "Include totem pops" }, { "rod", "Include rod" }, { "config", "Include config name" } }) do UI.gsetting(P, "webhook", f[1], f[2], "bool") end
  btnRow(P, { { "Send test", function() task.spawn(function() local ok, e = Webhook.post("OpenMacro test", { "Webhook works." }); UI.notify(ok and "Webhook sent" or ("Webhook failed: " .. tostring(e))) end) end } })

  -- Settings
  P = UI.newPage("Settings")
  UI.section(P, "Appearance")
  UI.enum(P, "Theme", function() return Cfg.global.appearance.theme end, function(v)
    local a = Cfg.global.appearance; a.theme = v; local t = Cfg.THEMES[v]
    if t then a.accent, a.bg, a.text, a.border = t[1], t[2], t[3], t[4] end; Cfg.dirty = true; UI.applyTheme(); UI.show(UI.current)
  end, Cfg.THEME_ORDER)
  for _, f in ipairs({ { "accent", "Accent (hex)" }, { "bg", "Background (hex)" }, { "text", "Text (hex)" }, { "border", "Border (hex)" } }) do
    UI.input(P, f[2], function() return Cfg.global.appearance[f[1]] end, function(v) v = tostring(v):gsub("#", ""); if U.hexColor(v, nil) then Cfg.global.appearance[f[1]] = v; Cfg.global.appearance.theme = "Custom"; Cfg.dirty = true; UI.applyTheme(); UI.show(UI.current) end end)
  end
  UI.toggle(P, "Fold panel into the small pill when Start is pressed (keeps the joystick free)", function() return Cfg.global.appearance.min_on_start end, function(v) Cfg.global.appearance.min_on_start = v; Cfg.dirty = true end)
  UI.input(P, "UI scale [0.6-2]", function() return Cfg.global.appearance.scale end, function(v) local n = tonumber(v); if U.isNum(n) then Cfg.global.appearance.scale = U.clamp(n, 0.6, 2); UI.scale.Scale = Cfg.global.appearance.scale; Cfg.dirty = true end end)
  UI.section(P, "Profiles")
  UI.status(P, function() return "Active: " .. (Cfg.active ~= "" and Cfg.active or "(none)") .. "\nSaved: " .. (#Cfg.listProfiles() > 0 and table.concat(Cfg.listProfiles(), ", ") or "(none / file access unavailable)") end)
  local pname = ""
  UI.input(P, "Profile name", function() return pname end, function(v) pname = U.safeName(v) end)
  local function res(ok, e, okmsg) UI.notify(ok and okmsg or ("Failed: " .. tostring(e))); UI.refresh() end
  btnRow(P, { { "Save", function() res(Cfg.saveProfile(pname ~= "" and pname or Cfg.active), nil, "Saved") end }, { "Load", function() local ok, e = Cfg.loadProfile(pname); res(ok, e, "Loaded"); UI.show(UI.current) end } })
  btnRow(P, { { "New (defaults)", function() local ok, e = Cfg.newProfile(pname); res(ok, e, "Created") end }, { "Delete", function() local ok = Cfg.deleteProfile(pname); res(ok, "delfile unsupported", "Deleted") end } })
  local prev = ENV.__OpenMacroFischDelta
  if type(prev) == "table" and type(prev.shutdown) == "function" then pcall(prev.shutdown); task.wait(0.2) end
  Env.probe()
  if not (Env.Players and Env.Players.LocalPlayer and Env.RunService and Env.UIS) then
    warn("[OpenMacro] required services missing; aborting"); return
  end
  Cfg.load()
  ENV.__OpenMacroFischDelta = { version = OM_VERSION, shutdown = shutdown }
  Log.info("OpenMacro Fisch " .. OM_VERSION .. " loaded on " .. tostring(Env.executor))
  if not Cfg.persistent then Log.warn("No file API: settings live in memory only (use Export)") end
  if Input.method() == "none" then Log.warn("No input backend; see Settings > Compatibility") end

  local okUI, errUI = pcall(UI.build)
  if not okUI then Log.err("UI failed: " .. tostring(errUI)); warn("[OpenMacro] UI failed: " .. tostring(errUI)) end

  local function loop(period, fn)
    task.spawn(function() while OM.alive do local ok, e = pcall(fn); if not ok then Log.err(tostring(e)) end; task.wait(period) end end)
  end
  -- main macro loop: sequential on Heartbeat so yielding inputs never overlap
  task.spawn(function()
    while OM.alive do
      local dt = Env.RunService.Heartbeat:Wait()
      local ok, e = pcall(Core.tick, dt * 1000); if not ok then Log.err(tostring(e)) end
    end
  end)
  -- harpoon / spear agents (idle unless their tool is equipped and enabled)
  task.spawn(function()
    while OM.alive do
      local ok, e = pcall(Harpoon.step); if not ok then Stats.harpoon.errors = Stats.harpoon.errors + 1; Log.err("harpoon: " .. tostring(e)); Harpoon.reset("error") end
      ok, e = pcall(Spear.step); if not ok then Stats.spear.errors = Stats.spear.errors + 1; Log.err("spear: " .. tostring(e)); Spear.reset("error") end
      task.wait(0.05)
    end
  end)
  loop(1, Targets.ensure)
  loop(5, function() if Cfg.dirty then Cfg.save() end end)
  loop(0.5, function() if UI.built and UI.panel and UI.panel.Visible or (UI.built and OM.gui) then UI.refresh() end end)

  local lp = Env.Players.LocalPlayer
  local c1 = lp.CharacterAdded:Connect(function() Core.onRespawn() end); U.cleanup(function() c1:Disconnect() end)
  if Env.hasMethod(Env.VUser, "CaptureController") then
    local c2 = lp.Idled:Connect(function()
      if Cfg.global.dev.anti_afk then pcall(function() Env.VUser:CaptureController(); Env.VUser:ClickButton2(Vector2.new()) end) end
    end); U.cleanup(function() c2:Disconnect() end)
  end
  Core.status = "STOPPED"
  Log.info("Ready. Equip your rod and press Start.")
end

local ok, err = pcall(main)
if not ok then warn("[OpenMacro] fatal: " .. tostring(err)) end
