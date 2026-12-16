-- Fightcade replay logger
--
-- Saves the inputs of a Fightcade replay while you watch it, so it can be played back later in
-- FBNeo without Fightcade (see replay_player.lua).
--
-- Use: open a replay, then in its FBNeo window go to Game > Lua Scripting > New Lua Script Window,
-- browse to this file and click Run. Logging starts straight away. Alt+1 stops it (and Alt+1
-- again starts a new log). Closing FBNeo or the script also stops it; what was logged is kept.
--
-- Each log is two files in logs/:
--   <name>.fs   savestate of the first logged frame
--   <name>.txt  the inputs of every frame from there on (format below)
-- logs/latest.txt holds the name of the most recent log.
--
-- Log format (text):
--   fcreplaylog 1
--   rom <rom name>
--   keys <key 1>|<key 2>|...       FBNeo joypad names, in bit order (bit 0 = key 1)
--   then one line per run of frames with the same input: "<mask>" or "<mask>*<frame count>",
--   where <mask> is hex with bit n set when key n+1 is pressed
--   and, for sfiii3nr1, "c <frame> <checksum>" every 60 frames (used to check playback stays in sync)
--   end <frame count>               (missing if FBNeo closed before the log was finished)

local SCRIPT_DIR = (debug.getinfo(1, "S").source:match("^@(.*[/\\])") or "")
local LOG_DIR = SCRIPT_DIR .. "logs/"
local FLUSH_EVERY = 60
local CHECK_EVERY = 60

local rom = emu.romname and emu.romname() or "unknown"

-- sfiii3nr1: sum of both player structures, to check playback against the log
local checksum = nil
if rom == "sfiii3nr1" then
  checksum = function()
    local _sum = 0
    for _, _base in ipairs({ 0x02068C6C, 0x02069104 }) do
      for _i = 0, 0x1FF, 4 do _sum = (_sum + memory.readdword(_base + _i)) % 4294967296 end
    end
    return _sum
  end
end

local log = nil -- the log being written

local function write_line(_s) log.file:write(_s, "\n") end

-- 32-bit number as 8 hex digits (Lua 5.1's %x can't take values past 2^31 on Windows)
local function hex32(_n) return string.format("%04x%04x", math.floor(_n / 65536), _n % 65536) end

-- pressed keys as hex digits, 4 keys per digit, key 1 in the lowest bit of the last digit
local function input_mask(_input, _keys)
  local _digits = {}
  for _d = 0, math.ceil(#_keys / 4) - 1 do
    local _n = 0
    for _b = 0, 3 do
      local _v = _input[_keys[_d * 4 + _b + 1]]
      if _v == true then _n = _n + 2 ^ _b end
    end
    table.insert(_digits, 1, string.format("%x", _n))
  end
  local _s = table.concat(_digits):gsub("^0+", "")
  return _s == "" and "0" or _s
end

local function flush_run()
  if log.run_count > 0 then
    if log.run_count == 1 then write_line(log.run_mask)
    else write_line(string.format("%s*%d", log.run_mask, log.run_count)) end
  end
  log.run_count = 0
end

local function start_log(_input)
  local _name = string.format("%s_%s", rom, os.date("%Y-%m-%d_%H%M%S"))
  local _file = io.open(LOG_DIR .. _name .. ".txt", "w")
  if not _file then
    print("Replay logger: can't write to " .. LOG_DIR .. " (does the logs folder exist?)")
    return
  end
  savestate.save(savestate.create(LOG_DIR .. _name .. ".fs"))
  local _keys = {}
  -- buttons only: FBNeo also lists settings such as Region here, as numbers
  for _k, _v in pairs(_input) do if type(_v) == "boolean" then _keys[#_keys + 1] = _k end end
  table.sort(_keys)
  log = { name = _name, file = _file, keys = _keys, frames = 0, run_mask = "0", run_count = 0 }
  write_line("fcreplaylog 1")
  write_line("rom " .. rom)
  write_line("keys " .. table.concat(_keys, "|"))
  local _latest = io.open(LOG_DIR .. "latest.txt", "w")
  if _latest then _latest:write(_name, "\n") _latest:close() end
  print("Replay logger: logging to logs/" .. _name .. ".txt (Alt+1 stops)")
end

local function stop_log()
  if not log then return end
  flush_run()
  write_line(string.format("end %d", log.frames))
  log.file:close()
  print(string.format("Replay logger: saved %d frames (%.1f s) to logs/%s.txt", log.frames, log.frames / 60, log.name))
  log = nil
end

local wanted = true -- Alt+1 toggles this

emu.registerbefore(function()
  local _input = joypad.get()
  if wanted and not log then start_log(_input) end
  if not log then return end

  if checksum and log.frames % CHECK_EVERY == 0 then
    flush_run()
    write_line(string.format("c %d %s", log.frames, hex32(checksum())))
  end

  local _mask = input_mask(_input, log.keys)
  if _mask == log.run_mask then
    log.run_count = log.run_count + 1
  else
    flush_run()
    log.run_mask, log.run_count = _mask, 1
  end
  log.frames = log.frames + 1
  if log.frames % FLUSH_EVERY == 0 then
    flush_run()
    log.file:flush()
  end
end)

gui.register(function()
  if log then
    local _f = log.frames
    gui.text(2, 2, string.format("REPLAY LOG %d:%02d", math.floor(_f / 3600), math.floor(_f / 60) % 60), 0xFF4444FF)
  end
end)

input.registerhotkey(1, function()
  if log then wanted = false stop_log() else wanted = true end
end)

if emu.registerexit then emu.registerexit(stop_log) end

if emu.isreplay and not emu.isreplay() then
  print("Replay logger: this isn't a Fightcade replay; logging your own inputs instead")
end
