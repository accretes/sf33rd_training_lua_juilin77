-- src/control/takeover.lua
-- Takeover tab: play a recorded match (a Match Recording slot, e.g. cut from a Fightcade replay) and
-- take over one side at any frame, while the other side keeps playing what was recorded.
--
-- Self-contained and optional: it only reads the Match Recording files in saved/recording_matches/
-- (match_slot_N.json / .inputs.json / .state.json / .fs) and changes nothing in the Recording code.
-- sf33rd_training.lua calls it through guarded hooks, so the script runs the same without this file:
--   takeover_is_active()          a takeover owns the game (training features that write to the game are off)
--   takeover_before_frame(_input) after the other input features, before joypad.set
--   takeover_draw()               on_gui, when the menu is closed
--   takeover_menu_entries()       entries for the Takeover tab
--
-- How a takeover runs:
--   seek   load the slot's savestate and fast-forward (recorded inputs, both sides) to the start frame
--   watch  play both sides as recorded; press anything (or reach Take Over At) to take over
--   live   your controller drives your side; the other side keeps playing its recording
--   done   the recording has run out; Coin goes back to the takeover point
-- Coin (or closing the menu) retries from the takeover point, with a short lead-in of the recording.
--
-- Save My Take writes your latest try as a new Match Recording slot: the recording up to the takeover
-- point, then your inputs and the opponent's from there on, in the same format as Match Recording (so
-- it can be taken over again, replayed with Replay Match, or refined take after take).
--
-- Import Replay Log turns a stretch of a whole-replay log (replay_logger/ in this repository) into a slot: it plays the log from its start in turbo and records the stretch the way Match
-- Recording does, into the Save Take To slot.

local MATCH_DIR = "saved/recording_matches/"
local LOG_DIR = "replay_logger/logs/"  -- where replay_logger/replay_logger.lua saves its logs
local SETTINGS_PATH = "saved/takeover_settings.json"
local SLOT_COUNT = 10
local LEAD_IN = 60                -- frames of the recording shown before the takeover point on a retry

takeover_settings = { slot = 1, side = 1, start_frame = 0, take_at = 0, save_slot = 2, import_from = 0, import_to = 0 }
takeover_slot_names = {}

local tk = nil                    -- the running takeover
-- savestate loads asked for during a frame (Coin, closing the menu, the developer hook) run between frames,
-- from takeover_draw, like the menu's own: loaded inside a frame, that frame's game state is already read,
-- and the first recorded frame would be played one frame late
local pending_load = nil

local BUTTON_KEYS = { up = "Up", down = "Down", LP = "Weak Punch", MP = "Medium Punch", HP = "Strong Punch",
                      LK = "Weak Kick", MK = "Medium Kick", HK = "Strong Kick" }
local ALL_KEYS = { "Up", "Down", "Left", "Right", "Weak Punch", "Medium Punch", "Strong Punch",
                   "Weak Kick", "Medium Kick", "Strong Kick" }

-- ---------------------------------------------------------------- slots
local function slot_paths(_n)
  local _base = string.format("%smatch_slot_%d", MATCH_DIR, _n)
  return { meta = _base .. ".json", inputs = _base .. ".inputs.json", state = _base .. ".state.json", fs = _base .. ".fs" }
end

local function file_exists(_path)
  local _f = io.open(_path, "rb")
  if _f then _f:close() return true end
  return false
end

local c_white, c_yellow, c_green, c_red, c_grey = 0xFFFFFFFF, 0xFFE040FF, 0x40FF40FF, 0xFF4040FF, 0xB0B0B0FF

local function first_line(_path)
  local _f = io.open(_path, "r")
  if not _f then return nil end
  local _l = _f:read("*l")
  _f:close()
  _l = _l and _l:match("^%s*(.-)%s*$")
  return _l ~= "" and _l or nil
end

-- Developer hook: saved/takeover_import holding "from_s to_s slot" imports the latest log that way
local import_hook_wait = 150

local function refresh_slot_names()
  for _n = 1, SLOT_COUNT do
    local _meta = read_object_from_json_file(slot_paths(_n).meta)
    local _name = _meta and _meta.name
    if _name then
      -- match_urien_sa3_necro_sa3_3730-5279 -> "urien vs necro"
      local _a, _b = _name:match("^match_(%w+)_sa%S-_(%w+)_sa")
      _name = _a and string.format("%s vs %s", _a, _b) or _name
    end
    takeover_slot_names[_n] = string.format("slot %d: %s", _n, _name or "empty")
  end
end

local function load_slot(_n)
  local _p = slot_paths(_n)
  local _meta = read_object_from_json_file(_p.meta)
  local _inputs = read_object_from_json_file(_p.inputs)
  if not (_meta and _inputs and _inputs.p1 and #_inputs.p1 > 0 and file_exists(_p.fs)) then return nil end
  return { meta = _meta, inputs = _inputs, state = read_object_from_json_file(_p.state) or {}, fs = _p.fs,
           frames = #_inputs.p1 }
end

local function save_settings() write_object_to_json_file(takeover_settings, SETTINGS_PATH) end

local function load_settings()
  local _s = read_object_from_json_file(SETTINGS_PATH)
  if _s then for _k, _v in pairs(_s) do takeover_settings[_k] = _v end end
end

-- ---------------------------------------------------------------- inputs
-- recorded directions are relative to facing ("forward"/"back"), as Match Recording stores them
local function apply_recorded(_input, _player, _names)
  local _prefix = _player.prefix
  for _, _k in ipairs(ALL_KEYS) do _input[_prefix .. " " .. _k] = false end
  for _, _n in ipairs(_names or {}) do
    if _n == "forward" then _input[_prefix .. (_player.flip_input and " Right" or " Left")] = true
    elseif _n == "back" then _input[_prefix .. (_player.flip_input and " Left" or " Right")] = true
    elseif BUTTON_KEYS[_n] then _input[_prefix .. " " .. BUTTON_KEYS[_n]] = true end
  end
end

local function controller_pressed(_input)
  for _, _k in ipairs(ALL_KEYS) do if _input["P1 " .. _k] then return true end end
  return false
end

-- the per-frame record Match Recording keeps for each player (same fields, so takes stay compatible)
local function player_state(_p)
  return { thr = _p.is_being_thrown, sfd = _p.superfreeze_decount, atk = _p.is_attacking,
           frz = _p.remaining_freeze_frames, hit = _p.has_just_been_hit, act = _p.action, x = _p.pos_x,
           y = _p.pos_y, char = _p.char_str, life = _p.life, mg = _p.meter_gauge, mc = _p.meter_count,
           face = _p.flip_x, sa = _p.selected_sa, blk = _p.has_just_blocked, par = _p.has_just_parried,
           pst = _p.posture, wkup = _p.is_wakingup, cfw = _p.can_fast_wakeup }
end

-- the inputs held this frame by a player, as Match Recording names them ("forward", "LP", ...)
local function held_names(_input, _p)
  local _names = {}
  for _, _k in ipairs(ALL_KEYS) do
    if _input[_p.prefix .. " " .. _k] then
      local _n = stick_input_to_sequence_input(_p, _k)
      if _n ~= "" then table.insert(_names, _n) end
    end
  end
  return _names
end

-- ---------------------------------------------------------------- running
function takeover_is_active() return tk ~= nil end

local function set_mode(_m)
  tk.mode = _m
  tk.timer = 0
  emu.speedmode(_m == "seek" and "turbo" or "normal")
end

-- (re)load the slot's savestate and fast-forward to _frame (0 = the first recorded frame)
local function seek_to(_frame, _then)
  if tk.point_state and tk.point_frame == _frame then
    savestate.load(tk.point_state)
    tk.f = _frame
    set_mode(_then)
    return
  end
  savestate.load(savestate.create(tk.slot.fs))
  tk.f = 0
  tk.seek_target, tk.after_seek = _frame, _then
  set_mode("seek")
end

function takeover_start()
  refresh_slot_names()
  local _slot = load_slot(takeover_settings.slot)
  if not _slot then
    print(string.format("Takeover: slot %d is empty or incomplete (record one with Match Recording, Alt+5)", takeover_settings.slot))
    return
  end
  save_settings()
  local _start = math.max(0, math.min(takeover_settings.start_frame or 0, _slot.frames - 1))
  local _take = takeover_settings.take_at or 0
  if _take > 0 then _take = math.max(_start, math.min(_take, _slot.frames - 1)) end
  tk = { slot = _slot, side = takeover_settings.side, start = _start, take_at = _take > 0 and _take or nil,
         f = 0, mode = "seek", timer = 0, take = nil, desync = nil, tries = 0 }
  seek_to(_start, "watch")
end

function takeover_stop()
  if tk then emu.speedmode("normal") end
  tk = nil
end

-- back to the takeover point (or the start, if no takeover happened yet)
local function retry()
  if tk.take then
    tk.tries = tk.tries + 1
    local _from = math.max(tk.start, tk.take - LEAD_IN)
    tk.lead_from = _from
    seek_to(_from, "watch")
  else
    seek_to(tk.start, "watch")
  end
end

local function check_sync()
  -- positions on this frame must match the recording while both sides play it
  local _st = tk.slot.state
  if not (_st.p1 and _st.p1[tk.f + 1] and _st.p2 and _st.p2[tk.f + 1]) then return end
  if P1.pos_x ~= _st.p1[tk.f + 1].x or P2.pos_x ~= _st.p2[tk.f + 1].x then
    if not tk.desync then
      tk.desync = tk.f
      print(string.format("Takeover: playback left the recording at frame %d (P1 x %d vs %d, P2 x %d vs %d)", tk.f,
        P1.pos_x, _st.p1[tk.f + 1].x, P2.pos_x, _st.p2[tk.f + 1].x))
    end
  end
end

-- Developer hook: saved/takeover_open holding "slot side start_frame take_at" (e.g. "1 1 0 600")
-- starts that takeover once the script has been running 2 seconds. The file is removed once read.
local open_wait = 120

function takeover_before_frame(_input)
  if open_wait > 0 then
    open_wait = open_wait - 1
    if open_wait == 0 and file_exists("saved/takeover_open") then
      local _f = io.open("saved/takeover_open", "r")
      local _line = _f and _f:read("*l") or ""
      if _f then _f:close() end
      os.remove("saved/takeover_open")
      local _n = {}
      for _v in _line:gmatch("%-?%d+") do _n[#_n + 1] = tonumber(_v) end
      takeover_settings.slot, takeover_settings.side = _n[1] or 1, _n[2] or 1
      takeover_settings.start_frame, takeover_settings.take_at = _n[3] or 0, _n[4] or 0
      print("Takeover: opening " .. _line)
      pending_load = takeover_start
    end
  end
  if import_hook_wait > 0 then
    import_hook_wait = import_hook_wait - 1
    if import_hook_wait == 0 and file_exists("saved/takeover_import") then
      local _line = first_line("saved/takeover_import") or ""
      os.remove("saved/takeover_import")
      local _n = {}
      for _v in _line:gmatch("%d+") do _n[#_n + 1] = tonumber(_v) end
      takeover_settings.import_from, takeover_settings.import_to = _n[1] or 0, _n[2] or 0
      if _n[3] then takeover_settings.save_slot = _n[3] end
      print("Takeover: importing " .. _line)
      takeover_import_log()
    end
  end
  if tk == nil then return end
  if tk.mode == "import" then import_frame(_input) return end
  tk.timer = tk.timer + 1
  -- Developer hook: saved/takeover_save holding a slot number saves the current take there
  if tk.timer % 30 == 0 and file_exists("saved/takeover_save") then
    local _f = io.open("saved/takeover_save", "r")
    local _n = _f and tonumber((_f:read("*l") or ""):match("%d+"))
    if _f then _f:close() end
    os.remove("saved/takeover_save")
    if _n then takeover_settings.save_slot = _n end
    takeover_save_take()
  end

  -- the training menu freezes the game; go back to the takeover point when it closes
  if is_menu_open then tk.menu_open = true return end
  if tk.menu_open then tk.menu_open = false pending_load = retry return end
  if P1.input and P1.input.pressed and P1.input.pressed.coin and tk.mode ~= "seek" then pending_load = retry return end
  -- Coin and Start belong to the takeover (they are read from the controller): keep them from the game
  for _, _k in ipairs({ "P1 Coin", "P1 Start", "P2 Coin", "P2 Start" }) do _input[_k] = false end

  local _you = player_objects[tk.side]
  local _other = player_objects[3 - tk.side]
  local _rec = tk.slot.inputs
  local _i = tk.f + 1

  if tk.mode == "seek" then
    if tk.f >= tk.seek_target then
      -- keep a savestate of this point so the next retry starts here straight away
      tk.point_state = savestate.create("saved/takeover_point.fs")
      savestate.save(tk.point_state)
      tk.point_frame = tk.f
      set_mode(tk.after_seek)
    else
      check_sync()
      apply_recorded(_input, P1, _rec.p1[_i])
      apply_recorded(_input, P2, _rec.p2[_i])
      tk.f = tk.f + 1
      return
    end
  end

  if tk.mode == "watch" then
    if _i > tk.slot.frames then set_mode("done") return end
    local _take_now
    if tk.take then _take_now = tk.f >= tk.take                       -- a retry: same point as before
    elseif tk.take_at then _take_now = tk.f >= tk.take_at              -- fixed frame from the menu
    else _take_now = controller_pressed(_input) end                    -- any press takes over
    if _take_now then
      tk.take = tk.take or tk.f
      tk.try = { from = tk.take, inputs = { p1 = {}, p2 = {} }, state = { p1 = {}, p2 = {} } }
      set_mode("live")
    else
      check_sync()
      apply_recorded(_input, P1, _rec.p1[_i])
      apply_recorded(_input, P2, _rec.p2[_i])
      tk.f = tk.f + 1
      return
    end
  end

  if tk.mode == "live" then
    if _i > tk.slot.frames then set_mode("done") return end
    -- this frame's state, before the inputs: the same point Match Recording records it
    table.insert(tk.try.state.p1, player_state(P1))
    table.insert(tk.try.state.p2, player_state(P2))
    if tk.side == 2 then
      -- your controller is P1: move it over to P2
      for _, _k in ipairs(ALL_KEYS) do _input["P2 " .. _k] = _input["P1 " .. _k] end
    end
    local _other_side = tk.side == 1 and "p2" or "p1"
    apply_recorded(_input, _other, _rec[_other_side][_i])
    table.insert(tk.try.inputs[tk.side == 1 and "p1" or "p2"], held_names(_input, _you))
    table.insert(tk.try.inputs[_other_side], _rec[_other_side][_i] or {})
    tk.f = tk.f + 1
    return
  end

  if tk.mode == "done" then
    -- let the game run on with nobody pressing anything until Coin
    for _, _k in ipairs(ALL_KEYS) do _input["P1 " .. _k] = false; _input["P2 " .. _k] = false end
  end
end

-- ---------------------------------------------------------------- saving a take
local function copy_file(_from, _to)
  local _in = io.open(_from, "rb")
  if not _in then return false end
  local _data = _in:read("*a")
  _in:close()
  local _out = io.open(_to, "wb")
  if not _out then return false end
  _out:write(_data)
  _out:close()
  return true
end

local function first_empty_slot(_except)
  for _n = 1, SLOT_COUNT do
    if _n ~= _except and read_object_from_json_file(slot_paths(_n).meta) == nil then return _n end
  end
  return nil
end

function takeover_can_save() return tk ~= nil and tk.try ~= nil and #tk.try.inputs.p1 > 0 end

function takeover_save_take()
  if not takeover_can_save() then
    print("Takeover: nothing to save yet (take over first)")
    return
  end
  local _to = takeover_settings.save_slot
  local _from_paths, _to_paths = slot_paths(takeover_settings.slot), slot_paths(_to)
  local _rec, _st, _try = tk.slot.inputs, tk.slot.state, tk.try
  local _inputs, _state = { p1 = {}, p2 = {} }, { p1 = {}, p2 = {} }
  for _, _side in ipairs({ "p1", "p2" }) do
    -- the recording up to the takeover point, then the take
    for _i = 1, _try.from do
      _inputs[_side][_i] = _rec[_side][_i] or {}
      if _st[_side] then _state[_side][_i] = _st[_side][_i] end
    end
    for _, _v in ipairs(_try.inputs[_side]) do table.insert(_inputs[_side], _v) end
    for _, _v in ipairs(_try.state[_side]) do table.insert(_state[_side], _v) end
  end
  if _to ~= takeover_settings.slot and not copy_file(_from_paths.fs, _to_paths.fs) then
    print("Takeover: could not copy the savestate to slot " .. _to)
    return
  end
  local _frames = #_inputs.p1
  local _name = string.format("match_%s_sa%s_%s_sa%s_take%d-%d", P1.char_str or "?", tostring(P1.selected_sa or "?"),
    P2.char_str or "?", tostring(P2.selected_sa or "?"), _try.from, _frames)
  write_object_to_json_file({ name = _name, savestate_path = _to_paths.fs }, _to_paths.meta)
  write_object_to_json_file(_inputs, _to_paths.inputs)
  write_object_to_json_file(_state, _to_paths.state)
  -- let Match Recording (Replay Match) see the new slot too
  if load_missions_from_files then load_missions_from_files() end
  refresh_slot_names()
  tk.saved_message = string.format("Saved your take to slot %d (%d frames, yours from frame %d)", _to, _frames, _try.from)
  tk.saved_timer = 240
  print("Takeover: " .. tk.saved_message)
  -- if the source slot was overwritten, keep playing the new version from now on
  if _to == takeover_settings.slot then tk.slot = load_slot(_to) or tk.slot end
  takeover_settings.save_slot = first_empty_slot(takeover_settings.slot) or _to
  save_settings()
end

-- ---------------------------------------------------------------- importing a replay log
-- Log format: see replay_logger/replay_logger.lua. One hex mask per frame (bit n = key n+1 of the
-- "keys" line), run-length coded as "<mask>*<count>", plus "c <frame> <checksum>" sync checks.
import_message, import_message_timer, import_message_color = nil, 0, 0xFFFFFFFF

local function show_import_message(_text, _color)
  import_message, import_message_timer, import_message_color = _text, 300, _color
  print("Takeover: " .. _text)
end

-- logs/play.txt (if there) or logs/latest.txt names the log to use, as in replay_player.lua
function latest_log_name()
  return first_line(LOG_DIR .. "play.txt") or first_line(LOG_DIR .. "latest.txt")
end

local function read_log(_name)
  local _f = io.open(LOG_DIR .. _name .. ".txt", "r")
  if not _f then return nil end
  local _log = { name = _name, keys = {}, frames = {}, checks = {} }
  if not (_f:read("*l") or ""):match("^fcreplaylog 1") then _f:close() return nil end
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
    end
  end
  _f:close()
  return _log
end

-- the same checksum the logger writes: both player structures
local function log_checksum()
  local _sum = 0
  for _, _base in ipairs({ 0x02068C6C, 0x02069104 }) do
    for _i = 0, 0x1FF, 4 do _sum = (_sum + memory.readdword(_base + _i)) % 4294967296 end
  end
  return string.format("%04x%04x", math.floor(_sum / 65536), _sum % 65536)
end

-- the log's P1/P2 keys for frame _i, written into _input
local function apply_log_frame(_input, _log, _i)
  local _mask = _log.frames[_i]
  local _len = #_mask
  for _k, _key in ipairs(_log.keys) do
    if _key:match("^P[12] ") then
      local _d = _len - math.floor((_k - 1) / 4)
      local _n = _d >= 1 and tonumber(_mask:sub(_d, _d), 16) or 0
      _input[_key] = math.floor(_n / 2 ^ ((_k - 1) % 4)) % 2 == 1
    end
  end
end

function takeover_import_log()
  local _name = latest_log_name()
  if not _name then show_import_message("No replay log found in " .. LOG_DIR, c_red) return end
  local _log = read_log(_name)
  if not _log or #_log.frames == 0 then show_import_message("Can't read the log " .. _name, c_red) return end
  if _log.rom and _log.rom ~= rom_name then show_import_message("That log is for " .. _log.rom, c_red) return end
  if not file_exists(LOG_DIR .. _name .. ".fs") then show_import_message("The log's savestate is missing", c_red) return end
  local _total = #_log.frames
  -- from frame 1 at the earliest: the frame the savestate is loaded on uses this frame's (older) game state
  local _from = math.max(1, math.min(takeover_settings.import_from * 60, _total - 1))
  local _to = takeover_settings.import_to > 0 and math.min(takeover_settings.import_to * 60, _total) or _total
  if _to <= _from then show_import_message("Import To must be after Import From", c_red) return end
  tk = { mode = "import", log = _log, f = 0, from = _from, to = _to, slot_n = takeover_settings.save_slot,
         rec = { inputs = { p1 = {}, p2 = {} }, state = { p1 = {}, p2 = {} } } }
  savestate.load(savestate.create(LOG_DIR .. _name .. ".fs"))
  emu.speedmode("turbo")
end

local function finish_import()
  local _p = slot_paths(tk.slot_n)
  local _name = string.format("match_%s_sa%s_%s_sa%s_%d-%d", P1.char_str or "?", tostring(P1.selected_sa or "?"),
    P2.char_str or "?", tostring(P2.selected_sa or "?"), tk.from, tk.to)
  write_object_to_json_file({ name = _name, savestate_path = _p.fs }, _p.meta)
  write_object_to_json_file(tk.rec.inputs, _p.inputs)
  write_object_to_json_file(tk.rec.state, _p.state)
  if load_missions_from_files then load_missions_from_files() end
  refresh_slot_names()
  takeover_settings.slot = tk.slot_n
  takeover_settings.start_frame, takeover_settings.take_at = 0, 0
  takeover_settings.save_slot = first_empty_slot(tk.slot_n) or takeover_settings.save_slot
  save_settings()
  local _text = string.format("Imported %d frames (%d-%d s) into slot %d", tk.to - tk.from,
    math.floor(tk.from / 60), math.floor(tk.to / 60), tk.slot_n)
  if tk.desync then
    show_import_message(string.format("%s, but the game left the log at frame %d", _text, tk.desync), c_red)
  else
    show_import_message(_text, c_green)
  end
  tk = nil
  emu.speedmode("normal")
end

-- one frame of an import: play the log; from tk.from, record like Match Recording
function import_frame(_input)
  -- the menu freezes the game; when it closes, start over from the log's savestate (which also puts back
  -- the game's own freeze byte)
  if is_menu_open then tk.menu_open = true return end
  local _log = tk.log
  if tk.menu_open then
    tk.menu_open = false
    tk.f, tk.desync = 0, nil
    tk.rec = { inputs = { p1 = {}, p2 = {} }, state = { p1 = {}, p2 = {} } }
    savestate.load(savestate.create(LOG_DIR .. _log.name .. ".fs"))
  end
  if _log.checks[tk.f] and not tk.desync and log_checksum() ~= _log.checks[tk.f] then tk.desync = tk.f end
  if tk.f >= tk.to then finish_import() return end
  apply_log_frame(_input, _log, tk.f + 1)
  if tk.f == tk.from then
    savestate.save(savestate.create(slot_paths(tk.slot_n).fs))
  end
  if tk.f >= tk.from then
    table.insert(tk.rec.state.p1, player_state(P1))
    table.insert(tk.rec.state.p2, player_state(P2))
    table.insert(tk.rec.inputs.p1, held_names(_input, P1))
    table.insert(tk.rec.inputs.p2, held_names(_input, P2))
  end
  tk.f = tk.f + 1
end

-- ---------------------------------------------------------------- drawing

local function original(_side, _frame, _field)
  local _st = tk.slot.state[_side == 1 and "p1" or "p2"]
  local _e = _st and _st[math.max(1, math.min(_frame, #_st))]
  return _e and _e[_field]
end

function takeover_draw()
  if pending_load then
    local _load = pending_load
    pending_load = nil
    if tk or _load == takeover_start then _load() end
  end
  if import_message and import_message_timer > 0 then
    import_message_timer = import_message_timer - 1
    gui.text(8, 40, import_message, import_message_color)
  end
  if tk == nil then return end
  if tk.mode == "import" then
    gui.text(8, 40, string.format("Importing %s: frame %d of %d (recording from %d)", tk.log.name, tk.f, tk.to, tk.from), c_white)
    return
  end
  local _x, _y = 8, 40
  local _you = player_objects[tk.side]
  gui.text(_x, _y, string.format("TAKEOVER  %s   You: P%d %s", takeover_slot_names[takeover_settings.slot] or "",
    tk.side, _you and _you.char_str or ""), c_yellow)
  _y = _y + 10
  local _frame_text = string.format("frame %d / %d", tk.f, tk.slot.frames)
  if tk.mode == "seek" then
    gui.text(_x, _y, string.format("Going to frame %d...  (%d)", tk.seek_target, tk.f), c_white)
  elseif tk.mode == "watch" then
    if tk.take then
      gui.text(_x, _y, string.format("Get ready: you take over in %d frames   %s", tk.take - tk.f, _frame_text), c_yellow)
    elseif tk.take_at then
      gui.text(_x, _y, string.format("Watching: you take over at frame %d   %s", tk.take_at, _frame_text), c_white)
    else
      gui.text(_x, _y, "Watching the recording: press anything to take over   " .. _frame_text, c_white)
    end
  elseif tk.mode == "live" or tk.mode == "done" then
    local _o = 3 - tk.side
    local _you_life, _opp_life = player_objects[tk.side].life or 0, player_objects[_o].life or 0
    local _you_orig, _opp_orig = original(tk.side, tk.f, "life") or 0, original(_o, tk.f, "life") or 0
    local _head = tk.mode == "live" and string.format("YOU ARE IN CONTROL  (took over at frame %d)", tk.take)
      or "End of the recording"
    gui.text(_x, _y, _head .. "   " .. _frame_text, tk.mode == "live" and c_green or c_yellow)
    _y = _y + 10
    local function diff(_a, _b) return _a == _b and "same" or string.format("%+d", _a - _b) end
    gui.text(_x, _y, string.format("Your life %d (original %d, %s)   Opponent %d (original %d, %s)",
      _you_life, _you_orig, diff(_you_life, _you_orig), _opp_life, _opp_orig, diff(_opp_life, _opp_orig)), c_white)
  end
  if tk.saved_message and (tk.saved_timer or 0) > 0 then
    tk.saved_timer = tk.saved_timer - 1
    gui.text(_x, _y + 20, tk.saved_message, c_green)
  end
  if tk.desync then
    gui.text(_x, _y + 10, string.format("Playback left the recording at frame %d: what follows may differ", tk.desync), c_red)
  end
  gui.text(8, 214, "Coin: back to the takeover point   Start: menu", c_grey)
end

-- ---------------------------------------------------------------- menu
function takeover_menu_entries()
  load_settings()
  refresh_slot_names()
  local function close_menu_and(_fn)
    return function()
      is_menu_open = false
      menu_stack_clear()
      local _ok, _err = pcall(_fn)
      if not _ok then print("Takeover error: " .. tostring(_err)) end
    end
  end

  local _slot = list_menu_item("Slot", takeover_settings, "slot", takeover_slot_names)
  _slot.legend = function() return "Match Recording slot to play (record one from a Fightcade replay with Alt+5)" end
  local _side = list_menu_item("You Play", takeover_settings, "side", { "P1", "P2" })
  _side.legend = function() return "The side you take over; the other side keeps playing the recording" end
  local _start_frame = integer_menu_item("Start From Frame", takeover_settings, "start_frame", 0, 9999, false, 0, 4)
  _start_frame.legend = function() return "Where playback starts (frames into the recording, 60 = 1 second)" end
  local _take_at = integer_menu_item("Take Over At Frame", takeover_settings, "take_at", 0, 9999, false, 0, 4)
  _take_at.legend = function() return "0: take over when you press anything. Otherwise: hand over at this frame" end

  local _start = button_menu_item("Start Takeover", close_menu_and(takeover_start))
  _start.legend = function() return "LP: Play the slot and take over your side" end
  local _stop = button_menu_item("Stop Takeover", close_menu_and(takeover_stop))
  _stop.is_disabled = function() return tk == nil end

  local _save_slot = list_menu_item("Save Take To", takeover_settings, "save_slot", takeover_slot_names)
  _save_slot.legend = function()
    local _empty = takeover_slot_names[takeover_settings.save_slot] and takeover_slot_names[takeover_settings.save_slot]:find("empty")
    return _empty and "Slot your take is saved to" or "Slot your take is saved to (this slot is in use: saving replaces it)"
  end
  local _save = button_menu_item("Save My Take", close_menu_and(takeover_save_take))
  _save.is_disabled = function() return not takeover_can_save() end
  _save.legend = function()
    if not takeover_can_save() then return "Take over first: your latest try is what gets saved" end
    return string.format("LP: Save the recording up to frame %d plus your try from there", tk.try.from)
  end

  local _from = integer_menu_item("Import From (s)", takeover_settings, "import_from", 0, 3600, false, 0, 4)
  _from.legend = function()
    local _name = latest_log_name()
    return _name and ("Start of the stretch to import from " .. _name) or "No replay log yet (log a replay with replay_logger/replay_logger.lua)"
  end
  local _to = integer_menu_item("Import To (s)", takeover_settings, "import_to", 0, 3600, false, 0, 4)
  _to.legend = function() return "End of the stretch, in seconds into the log (0: to the end of the log)" end
  local _import = button_menu_item("Import Replay Log", close_menu_and(takeover_import_log))
  _import.legend = function()
    return string.format("LP: Import the stretch into slot %d (Save Take To)", takeover_settings.save_slot)
  end

  return { _slot, _side, _start_frame, _take_at, _start, _stop, _save_slot, _save, _from, _to, _import }
end

load_settings()
refresh_slot_names()
if read_object_from_json_file(slot_paths(takeover_settings.save_slot).meta) ~= nil then
  takeover_settings.save_slot = first_empty_slot(takeover_settings.slot) or takeover_settings.save_slot
end
