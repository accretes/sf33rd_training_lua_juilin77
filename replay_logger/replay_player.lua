-- Plays back a log made by replay_logger.lua, in FBNeo without Fightcade.
--
-- Use: load the same game (for 3rd Strike, sfiii3nr1), then Game > Lua Scripting > New Lua Script
-- Window, browse to this file and click Run. It plays the most recent log (logs/latest.txt names it).
-- To play another one, put its name (without .txt) in logs/play.txt.
-- Alt+1 restarts the playback. When it ends you have control of both players again.

local SCRIPT_DIR = (debug.getinfo(1, "S").source:match("^@(.*[/\\])") or "")
local LOG_DIR = SCRIPT_DIR .. "logs/"

local function read_first_line(_path)
  local _f = io.open(_path, "r")
  if not _f then return nil end
  local _l = _f:read("*l")
  _f:close()
  return _l and _l:match("^%s*(.-)%s*$")
end

local function hex32(_n) return string.format("%04x%04x", math.floor(_n / 65536), _n % 65536) end

local checksum = nil
if (emu.romname and emu.romname()) == "sfiii3nr1" then
  checksum = function()
    local _sum = 0
    for _, _base in ipairs({ 0x02068C6C, 0x02069104 }) do
      for _i = 0, 0x1FF, 4 do _sum = (_sum + memory.readdword(_base + _i)) % 4294967296 end
    end
    return _sum
  end
end

-- returns { name, rom, keys, frames = { mask strings }, checks = { [frame] = sum }, complete }
local function load_log(_name)
  local _f = io.open(LOG_DIR .. _name .. ".txt", "r")
  if not _f then return nil, "can't open logs/" .. _name .. ".txt" end
  local _log = { name = _name, keys = {}, frames = {}, checks = {}, complete = false }
  local _first = _f:read("*l")
  if not (_first and _first:match("^fcreplaylog 1")) then _f:close() return nil, "not a replay log" end
  for _raw in _f:lines() do
    local _line = _raw:gsub("\r$", "")
    local _mask, _count = _line:match("^(%x+)%*(%d+)$")
    if not _mask then _mask = _line:match("^(%x+)$") _count = 1 end
    if _mask then
      for _ = 1, tonumber(_count) do _log.frames[#_log.frames + 1] = _mask end
    elseif _line:match("^c ") then
      local _at, _sum = _line:match("^c (%d+) (%x+)$")
      if _at then _log.checks[tonumber(_at)] = _sum end
    elseif _line:match("^rom ") then
      _log.rom = _line:sub(5)
    elseif _line:match("^keys ") then
      for _k in (_line:sub(6) .. "|"):gmatch("(.-)|") do _log.keys[#_log.keys + 1] = _k end
    elseif _line:match("^end ") then
      _log.complete = true
    end
  end
  _f:close()
  return _log
end

-- mask string -> joypad table with every logged key set
local buttons = {} -- keys that are buttons here (FBNeo also lists settings such as Region, as numbers)
for _k, _v in pairs(joypad.get()) do if type(_v) == "boolean" then buttons[_k] = true end end

local function mask_to_input(_mask, _keys)
  local _input = {}
  local _len = #_mask
  for _i, _k in ipairs(_keys) do
    if buttons[_k] then
      local _d = _len - math.floor((_i - 1) / 4)
      local _n = _d >= 1 and tonumber(_mask:sub(_d, _d), 16) or 0
      _input[_k] = math.floor(_n / 2 ^ ((_i - 1) % 4)) % 2 == 1
    end
  end
  return _input
end

local name = read_first_line(LOG_DIR .. "play.txt") or read_first_line(LOG_DIR .. "latest.txt")
local log, err = nil, nil
if name and name ~= "" then log, err = load_log(name) else err = "no log yet (logs/latest.txt is missing)" end
if not log then
  print("Replay player: " .. err)
else
  local _rom = emu.romname and emu.romname()
  if log.rom and _rom and log.rom ~= _rom then
    print(string.format("Replay player: this log is for %s but %s is loaded", log.rom, _rom))
    log = nil
  else
    print(string.format("Replay player: playing logs/%s.txt, %d frames (%.1f s)%s", log.name, #log.frames,
      #log.frames / 60, log.complete and "" or ", the log was cut off at the end"))
  end
end

local frame = nil   -- next frame to play (0-based); nil = load the savestate first
local done = false
local desync = nil

emu.registerbefore(function()
  if not log or done then return end
  if frame == nil then
    savestate.load(savestate.create(LOG_DIR .. log.name .. ".fs"))
    frame, desync = 0, nil
  end
  if checksum and log.checks[frame] and not desync then
    local _now = hex32(checksum())
    if _now ~= log.checks[frame] then
      desync = frame
      print(string.format("Replay player: playback left the log at frame %d (checksum %s, log %s)", frame, _now, log.checks[frame]))
    end
  end
  if frame >= #log.frames then
    done = true
    print(string.format("Replay player: finished (%d frames)%s", frame, desync and "" or ", in sync the whole way"))
    return
  end
  joypad.set(mask_to_input(log.frames[frame + 1], log.keys))
  frame = frame + 1
end)

gui.register(function()
  if log and frame and not done then
    gui.text(2, 2, string.format("REPLAY %d:%02d / %d:%02d%s", math.floor(frame / 3600), math.floor(frame / 60) % 60,
      math.floor(#log.frames / 3600), math.floor(#log.frames / 60) % 60, desync and "  DESYNC" or ""), 0x44FF44FF)
  end
end)

input.registerhotkey(1, function()
  if log then frame, done = nil, false end
end)
