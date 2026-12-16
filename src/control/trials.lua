-- src/control/trials.lua
-- Trials tab: the Trial Mode of SF3: 3rd Strike Online Edition (Xbox 360) on sfiii3nr1.
--
-- Trial data (data/<rom>/trials_3soe.lua) is converted from the 360 game's own trial replays
-- by convert_3soe_trials.py (kept outside this repo). Each recording starts on the first frame of the round where
-- players can move, so a trial is: a savestate taken on that exact frame + the recording
-- played back frame for frame from there.
--   Parry trials: the dummy (P2) plays its recording, the player parries.
--   Combo trials: the recording is a demo of the combo on P1. It is played once to learn the
--                 reference (hit count and moves), then the player has to match it.
--   Handicap trials: a real fight against the game's own CPU, with P1's life cut and the CPU's
--                 difficulty set as the 360 version does (no recording).
--
-- Entry points used by sf33rd_training.lua:
--   trials_is_active()            a trial owns the game (dummy features are off)
--   trials_owns_character_select() automatic character select is running
--   trials_before_frame(_input)   after the training features, before joypad.set
--   trials_draw()                 on_gui, when the menu is closed
--   trials_menu_entries()         entries for the Trials tab

local trials_dir = "saved/trials"
local trials_progress_path = trials_dir.."/progress.json"
local trials_refs_path = trials_dir.."/combo_references.json"
local trials_solutions_path = trials_dir.."/parry_solutions.json"

trials_data = nil
trials_settings = { category = 1, character = 1, parry_number = 1, combo_number = 1, handicap_number = 1, marathon = false,
                    parry_helper = false, hide_description = false, show_solution = true,
                    show_combo = true, show_inputs = false, demo_preview = false }
trials_category_names = { "Parry", "Combo", "Handicap" }
trials_character_names = {}      -- display names, combo characters
local trials_character_keys = {} -- matching character keys

local trial_display_names = {
  gill = "Gill", alex = "Alex", ryu = "Ryu", yun = "Yun", dudley = "Dudley", necro = "Necro",
  hugo = "Hugo", ibuki = "Ibuki", elena = "Elena", oro = "Oro", yang = "Yang", ken = "Ken",
  sean = "Sean", urien = "Urien", gouki = "Akuma", chunli = "Chun-Li", makoto = "Makoto",
  q = "Q", twelve = "Twelve", remy = "Remy",
}

local parry_labels = {
  ryu_hadouken = "Ryu - Hadouken", ryu_ex_hadouken = "Ryu - EX Hadouken",
  ken_shoryuken = "Ken - Shoryuken", ken_ex_shoryuken = "Ken - EX Shoryuken",
  ryu_super = "Ryu - Super Art 1", dudley_super = "Dudley - Super Art 1",
  oro_yagyoudama = "Oro - Yagyou Dama", ryu_redparry = "Ryu - Red Parry",
  q_super = "Q - Super Art 1", chunli_super = "Chun-Li - Evo Moment #37",
}

-- 3SOE replay button bits -> FBNeo inputs (directions are absolute)
local trial_button_map = {
  { 0x001, {"Up"} }, { 0x002, {"Down"} }, { 0x004, {"Left"} }, { 0x008, {"Right"} },
  { 0x010, {"Weak Punch"} }, { 0x020, {"Medium Punch"} }, { 0x040, {"Strong Punch"} },
  { 0x080, {"Weak Punch", "Medium Punch", "Strong Punch"} },
  { 0x100, {"Weak Kick"} }, { 0x200, {"Medium Kick"} }, { 0x400, {"Strong Kick"} },
  { 0x800, {"Weak Kick", "Medium Kick", "Strong Kick"} },
}
local trial_buttons = {"Up", "Down", "Left", "Right", "Weak Punch", "Medium Punch", "Strong Punch", "Weak Kick", "Medium Kick", "Strong Kick"}

-- Which recording frame is played on the first frame with control. The 360 version reads one
-- recording frame per game tick from the moment its replay session starts (see TRIALS.md);
-- 0 = that session starts on the first frame where players can move. The parry trials start
-- in the same place for any offset from -30 to +30; some combo trials shift by a few pixels.
local FRAME0_OFFSET = 0

local settle_frames = 30      -- both players idle this long after the recording = attack over
local settle_timeout = 600
local result_frames = 150

-- state
local trial = nil             -- the running trial definition
local trial_kind = nil        -- "parry" | "combo" | "handicap"
local trial_mode = "off"      -- off, select, wrong_chars, demo, playing, settling, result
local trial_timer = 0
local trial_state = nil       -- savestate object at frame 0
local attempt = nil
local progress = {}           -- [id] = { attempts, clears }
local combo_refs = {}         -- [id] = { hits, moves }
local solutions = {}          -- [id] = { "forward" | "down" | "air" | "block" | "?", ... } one per hit
-- Parry solutions ship with the trials (data/<rom>/parry_solutions.lua), worked out once by
-- the solver below; they are only solved at run time for a trial missing from that file.
-- To redo the file: create saved/trials/solve_all (empty file) and load the script.
local solve_all = nil         -- { results = {}, next = n } while solving every parry trial
-- Developer hook: saved/trials/open_trial holding a trial id (e.g. combo_gouki_1) opens that trial
-- when the script loads, without the menu. The file is removed once read.
local open_trial = nil
-- Developer hook: saved/trials/check_demos plays every combo trial's demo in turbo and writes
-- saved/trials/demo_check_<offset>.txt (did the combo land in one piece, do its moves match the notation).
-- It also re-learns every combo reference. The file is removed once read.
local check_demos = nil
local start_solve             -- defined with the solver below
local was_menu_open = false
local prepare = nil           -- fast-forward to the trial's start point

-- ---------------------------------------------------------------- helpers
local function file_exists(_path)
  local _f = io.open(_path, "rb")
  if _f then _f:close() return true end
  return false
end

local function make_directory(_path)
  os.execute(string.format('mkdir "%s" 2>nul', string.gsub(_path, "/", "\\")))
end

local function set_trial_mode(_m)
  trial_mode = _m
  trial_timer = 0
end

local function savestate_path(_t) return string.format("%s/%s.fs", trials_dir, _t.id) end

local function trial_label(_t, _kind)
  if _kind == "parry" then return parry_labels[_t.name] or _t.title end
  if _kind == "handicap" then
    return string.format("%s - %s vs CPU %s", _t.title, trial_display_names[_t.player] or _t.player, trial_display_names[_t.dummy] or _t.dummy)
  end
  return string.format("%s - %s", trial_display_names[_t.character] or _t.character, _t.title)
end

local function get_progress(_id)
  progress[_id] = progress[_id] or { attempts = 0, clears = 0 }
  return progress[_id]
end

local function save_trials_files()
  write_object_to_json_file({ settings = trials_settings, progress = progress }, trials_progress_path)
end

function trials_load()
  if trials_data ~= nil then return end
  local _ok, _data = pcall(dofile, "data/"..rom_name.."/trials_3soe.lua")
  if not _ok then
    print("Trials: could not load data/"..rom_name.."/trials_3soe.lua ("..tostring(_data)..")")
    trials_data = { parry = {}, combo = {}, handicap = {} }
  else
    trials_data = _data
  end
  -- descriptions are written for this script (trials_descriptions.lua), not taken from the game
  local _dok, _descriptions = pcall(dofile, "data/"..rom_name.."/trials_descriptions.lua")
  if _dok and type(_descriptions) == "table" then
    for _, _list in pairs(trials_data) do
      for _, _t in ipairs(_list) do _t.description = _descriptions[_t.id] or _t.description or "" end
    end
  end
  -- FBNeo-only demo fixes: a few 360 recordings need retimed inputs to land on the arcade game
  local _fok, _fixes = pcall(dofile, "data/"..rom_name.."/trials_demo_fixes.lua")
  if _fok and type(_fixes) == "table" then
    for _, _t in ipairs(trials_data.combo) do
      for _k, _v in pairs(_fixes[_t.id] or {}) do _t[_k] = _v end
    end
  end
  local _seen = {}
  for _, _t in ipairs(trials_data.combo) do
    if not _seen[_t.character] then
      _seen[_t.character] = true
      table.insert(trials_character_keys, _t.character)
    end
  end
  table.sort(trials_character_keys, function(a, b) return (trial_display_names[a] or a) < (trial_display_names[b] or b) end)
  for _i, _k in ipairs(trials_character_keys) do trials_character_names[_i] = trial_display_names[_k] or _k end

  make_directory(trials_dir)
  local _saved = read_object_from_json_file(trials_progress_path) or {}
  for _k, _v in pairs(_saved.settings or {}) do trials_settings[_k] = _v end
  progress = _saved.progress or {}
  combo_refs = read_object_from_json_file(trials_refs_path) or {}
  solutions = read_object_from_json_file(trials_solutions_path) or {}
  local _ok, _shipped = pcall(dofile, "data/"..rom_name.."/parry_solutions.lua")
  if _ok and type(_shipped) == "table" then
    for _id, _sol in pairs(_shipped) do solutions[_id] = _sol end
  end
  local _of = io.open(trials_dir.."/open_trial", "r")
  if _of then
    open_trial = (_of:read("*l") or ""):match("^%s*(%S+)")
    _of:close()
    os.remove(trials_dir.."/open_trial")
  end
  if file_exists(trials_dir.."/check_demos") then
    -- optional first line: a frame offset for the demos (+N skips N recording frames, -N waits N frames)
    local _cf = io.open(trials_dir.."/check_demos", "r")
    local _offset = _cf and tonumber((_cf:read("*l") or ""):match("(-?%d+)")) or 0
    local _only = nil
    local _realtime = false
    if _cf then
      for _line in _cf:lines() do
        if _line:match("^%s*realtime%s*$") then _realtime = true end
        local _id = _line:match("^%s*(combo_%w+_%d)%s*$")
        if _id then _only = _only or {}; _only[_id] = true end
      end
      _cf:close()
    end
    os.remove(trials_dir.."/check_demos")
    check_demos = { next = 1, lines = {}, offset = _offset, only = _only, realtime = _realtime }
    -- saved/trials/demo_variants.lua (returns { { id =, name =, p1 = }, ... }) plays those inputs instead
    local _vok, _variants = pcall(dofile, trials_dir.."/demo_variants.lua")
    if _vok and type(_variants) == "table" then
      check_demos.variants = _variants
      os.remove(trials_dir.."/demo_variants.lua")
    end
    print("Trials: checking every combo demo (saved/trials/check_demos found)")
  end
  if file_exists(trials_dir.."/solve_all") then
    solve_all = { results = {}, next = 1, only = nil }
    -- the file may list trial ids (one per line) to solve just those
    local _f = io.open(trials_dir.."/solve_all", "r")
    if _f then
      for _line in _f:lines() do
        local _id = _line:match("^%s*(parry_%d+)%s*$")
        if _id then solve_all.only = solve_all.only or {}; solve_all.only[_id] = true end
      end
      _f:close()
    end
    print("Trials: solving every parry trial (saved/trials/solve_all found)")
  end
end

function trials_selected()
  trials_load()
  if trials_settings.category == 1 then
    trials_settings.parry_number = math.max(1, math.min(trials_settings.parry_number, #trials_data.parry))
    return trials_data.parry[trials_settings.parry_number], "parry"
  end
  if trials_settings.category == 3 then
    trials_settings.handicap_number = math.max(1, math.min(trials_settings.handicap_number or 1, #trials_data.handicap))
    return trials_data.handicap[trials_settings.handicap_number], "handicap"
  end
  local _char = trials_character_keys[trials_settings.character] or trials_character_keys[1]
  for _, _t in ipairs(trials_data.combo) do
    if _t.character == _char and _t.number == trials_settings.combo_number then return _t, "combo" end
  end
  return nil, "combo"
end

-- trials of the current category in order, used by Marathon
local function trials_order()
  local _list = {}
  if trials_settings.category == 1 then
    for _i = 1, #trials_data.parry do table.insert(_list, { parry_number = _i }) end
  elseif trials_settings.category == 3 then
    for _i = 1, #trials_data.handicap do table.insert(_list, { handicap_number = _i }) end
  else
    for _ci = 1, #trials_character_keys do
      for _n = 1, 5 do table.insert(_list, { character = _ci, combo_number = _n }) end
    end
  end
  return _list
end

local function trials_position()
  local _list = trials_order()
  for _i, _e in ipairs(_list) do
    if (_e.parry_number and _e.parry_number == trials_settings.parry_number)
      or (_e.handicap_number and _e.handicap_number == trials_settings.handicap_number)
      or (_e.character and _e.character == trials_settings.character and _e.combo_number == trials_settings.combo_number) then
      return _i, _list
    end
  end
  return 1, _list
end

-- Marathon: after a clear, go straight to the next trial of the category
local marathon = nil          -- { cleared, fails, total, finished }

function trials_is_active() return trial_mode ~= "off" end

-- the round clock is frozen during trials, except handicap trials, which are real fights
function trials_freezes_time() return trial_mode ~= "off" and trial_kind ~= "handicap" end

function trials_owns_character_select() return trial_mode == "select" and loading_setup end

-- ---------------------------------------------------------------- loading the trial's setup
-- Characters, Super Arts and stage are written straight into the character select state and
-- both players are marked as locked in, so the game goes from the select screen to the match
-- without any cursor input.
loading_setup = false
local auto_status = ""

local setup_addr = {
  match_state = 0x020154A7,
  stage = 0x020154F5,
  players = {
    { id = 0x02011387, sa = 0x0201138B, sa_cursor = 0x020154D3, state = 0x0201553D, locked = 0x020154C6 },
    { id = 0x02011388, sa = 0x0201138C, sa_cursor = 0x020154D5, state = 0x02015545, locked = 0x020154C8 },
  },
}

local function rom_character_id(_name)
  for _i, _c in ipairs(characters) do
    if _c == _name then return _i - 1 end
  end
  error("unknown character ".._name)
end

local function write_setup()
  local _setup = {
    { rom_character_id(trial.player), (trial.player_sa or 1) - 1 },
    { rom_character_id(trial.dummy), (trial.dummy_sa or 1) - 1 },
  }
  for _p = 1, 2 do
    local _a = setup_addr.players[_p]
    memory.writebyte(_a.id, _setup[_p][1])
    memory.writebyte(_a.sa, _setup[_p][2])
    memory.writebyte(_a.sa_cursor, _setup[_p][2])
  end
  if trial.stage then memory.writebyte(setup_addr.stage, trial.stage) end
end

local function start_select()
  trial_state = nil
  start_character_select_sequence()
  write_setup()
  for _p = 1, 2 do
    memory.writebyte(setup_addr.players[_p].state, 5)
    memory.writebyte(setup_addr.players[_p].locked, 0xFF)
  end
  loading_setup = true
  auto_status = string.format("Loading %s vs %s...", trial_display_names[trial.player] or trial.player, trial_display_names[trial.dummy] or trial.dummy)
  emu.speedmode("turbo")
  set_trial_mode("select")
end

local function update_autoselect(_input)
  make_input_empty(_input)
  -- keep the setup in place until the match has loaded the characters
  if memory.readbyte(setup_addr.match_state) ~= 2 then write_setup() end
  if trial_timer > 3000 then
    print("Trials: the match did not start after loading the setup. Pick the characters by hand (P1 first, then P2).")
    loading_setup = false
    emu.speedmode("normal")
  end
end

-- ---------------------------------------------------------------- attempts
-- a playback position in a recording, seeked to _frame
local function make_cursor(_seq, _frame)
  if _seq == nil then return nil end
  local _c = { seq = _seq, step = 1, step_frame = 0 }
  local _left = _frame or 0
  while _c.seq[_c.step] and _left >= _c.seq[_c.step][1] do
    _left = _left - _c.seq[_c.step][1]
    _c.step = _c.step + 1
  end
  _c.step_frame = _left
  return _c
end

local function new_attempt()
  -- the trial savestate sits at start_frame, so playback continues from there
  local _start = trial.start_frame or 0
  attempt = { frame = 0, p1 = make_cursor(trial.p1, _start), p2 = make_cursor(trial.p2, _start),
              parries = 0, red_parries = 0, blocks = 0, hits = 0, last_block_frame = -1000,
              max_combo = 0, moves = {}, failed_reason = nil, passed = false }
end

local function start_attempt(_demo)
  savestate.load(trial_state)
  new_attempt()
  if _demo and check_demos and check_demos.offset ~= 0 then
    attempt.p1 = make_cursor(trial.p1, math.max(check_demos.offset, 0))
    attempt.demo_delay = math.max(-check_demos.offset, 0)
  end
  if _demo then set_trial_mode("demo") else set_trial_mode("playing") end
end

local function characters_match()
  return P1.char_str == trial.player and P2.char_str == trial.dummy
    and P1.selected_sa == (trial.player_sa or 1) and P2.selected_sa == (trial.dummy_sa or 1)
end

local function begin_after_setup()
  -- parry trials are solved once (hidden) so their solution can be shown
  if trial_kind == "parry" and (solve_all or solutions[trial.id] == nil) then
    start_solve()
    return
  end
  -- combo trials without a reference play the demo first, which is also how the reference is learned
  if trial_kind == "combo" and (combo_refs[trial.id] == nil or trials_settings.demo_preview or check_demos) then
    start_attempt(true)
  else
    start_attempt(false)
  end
end

local restore_handicap   -- defined with the handicap trials below

function trials_start(_demo, _from_menu)
  local _t, _kind = trials_selected()
  if _t == nil then return end
  -- the dummy recorder is not used in trials (Coin restarts them): stop any recording or replay
  if set_recording_state then set_recording_state({}, 1) end
  if trial_kind == "handicap" and _kind ~= "handicap" and trial_mode ~= "off" then restore_handicap() end
  if _from_menu then
    marathon = nil
    if trials_settings.marathon and not _demo then
      local _i, _list = trials_position()
      marathon = { cleared = 0, fails = 0, total = #_list - _i + 1, finished = false }
    end
  end
  trial, trial_kind = _t, _kind
  if file_exists(savestate_path(trial)) then
    trial_state = savestate.create(savestate_path(trial))
    if _demo then start_attempt(true) else begin_after_setup() end
  else
    start_select()
  end
  save_trials_files()
end

function trials_stop()
  if trial_kind == "handicap" and trial_mode ~= "off" then restore_handicap() end
  if trial_mode == "select" or trial_mode == "prepare" or trial_mode == "solve" then emu.speedmode("normal") end
  solve = nil
  loading_setup = false
  set_trial_mode("off")
  trial = nil
  marathon = nil
end

-- moves the selection to the next trial; returns false at the end of the category
local function select_next_trial()
  local _i, _list = trials_position()
  local _next = _list[_i + 1]
  if _next == nil then return false end
  for _k, _v in pairs(_next) do trials_settings[_k] = _v end
  return true
end

function trials_setup_again()
  local _t, _kind = trials_selected()
  if _t == nil then return end
  trial, trial_kind = _t, _kind
  start_select()
end

-- full meter, like the 360 trials (MAX). As in the training script's own meter refill: a timed
-- Super Art (Genei Jin, Seiei Enbu, ...) also needs its gauge full, the others an empty gauge
local meter_low_frames = { 0, 0 }
local METER_REFILL_DELAY = 10   -- frames the meter stays below full before it is topped up again

local function refill_meter(_p, _always)
  if not is_in_match or _p.is_in_timed_sa then return end
  local _cs = character_specific and character_specific[_p.char_str]
  local _timed = _cs and _cs.timed_sa and _cs.timed_sa[_p.selected_sa]
  local _gauge = _timed and _p.max_meter_gauge or 0
  local _full = memory.readbyte(_p.meter_addr[2]) == _p.max_meter_count and memory.readbyte(_p.gauge_addr) == _gauge
  local _i = _p.id or 1
  meter_low_frames[_i] = _full and 0 or meter_low_frames[_i] + 1
  if _full then return end
  -- idle: refill straight away. Mid-combo (combo trials): only after a short delay, so an EX move
  -- or super that just spent the meter starts normally, and never for a timed Super Art (topping
  -- it up mid-combo breaks its activation)
  if not _p.is_idle then
    if not _always or _timed or meter_low_frames[_i] < METER_REFILL_DELAY then return end
  end
  do
    memory.writebyte(_p.gauge_addr, _gauge)
    memory.writebyte(_p.meter_addr[2], _p.max_meter_count)
    memory.writebyte(_p.meter_update_flag, 0x01)
  end
end

local function apply_recording_input(_input, _prefix, _buttons)
  for _, _b in ipairs(trial_buttons) do _input[_prefix.." ".._b] = false end
  for _, _entry in ipairs(trial_button_map) do
    if bit.band(_buttons, _entry[1]) ~= 0 then
      for _, _b in ipairs(_entry[2]) do _input[_prefix.." ".._b] = true end
    end
  end
end

-- advances the recording by one frame; returns false once it has ended
local function play_recording(_input, _prefix, _cursor)
  if _cursor == nil then
    apply_recording_input(_input, _prefix, 0)
    return false
  end
  local _step = _cursor.seq[_cursor.step]
  if _step == nil then
    apply_recording_input(_input, _prefix, 0)
    return false
  end
  apply_recording_input(_input, _prefix, _step[2])
  _cursor.step_frame = _cursor.step_frame + 1
  if _cursor.step_frame >= _step[1] then
    _cursor.step = _cursor.step + 1
    _cursor.step_frame = 0
  end
  return true
end

-- P1's animation on each hit -> the moves of the combo, in order (repeated hits of one move collapse)
local function combo_steps(_moves)
  local _steps = {}
  for _, _m in ipairs(_moves or {}) do
    if _m ~= _steps[#_steps] then table.insert(_steps, _m) end
  end
  return _steps
end

-- Combo notation, as the 360 version stores each combo trial (command-list tokens, read from its
-- executable by convert_3soe_trials.py). Directions are relative to facing.
local NOTATION = {
  [1] = "+", [2] = "[b]f", [3] = "[d]u", [4] = "db", [6] = "d", [7] = "360", [9] = "hcb", [10] = "hcf",
  [11] = "HK", [12] = "HP", [13] = "K", [14] = "b", [15] = "LK", [16] = "LP", [17] = "", [18] = "P",
  [19] = "qcb", [20] = "qcf", [21] = "(mash)", [22] = "f", [25] = "u", [26] = "rdp", [27] = "dp",
  [28] = "MP", [29] = "MK", [30] = "PPP", [31] = "j.", [32] = "(hold)", [35] = "KKK", [37] = "(close)",
  [39] = "or",
}
local NOTATION_BUTTONS = { [11] = true, [12] = true, [13] = true, [15] = true, [16] = true, [18] = true,
                           [28] = true, [29] = true, [30] = true, [35] = true }

-- { { text = "d+MK", link = nil | "," | "xx", attack = true }, ... }
local function notation_steps(_tokens)
  local _steps, _cur, _link = {}, nil, nil
  local function close()
    if _cur then table.insert(_steps, _cur) end
    _cur = nil
  end
  for _, _t in ipairs(_tokens or {}) do
    if _t == 40 or _t == 41 then
      close()
      _link = (_t == 40) and "," or "xx"
    else
      if _cur == nil then _cur = { text = "", tokens = {}, link = _link, attack = false }; _link = nil end
      table.insert(_cur.tokens, _t)
      local _s = NOTATION[_t] or ("?" .. _t)
      local _last = _cur.text:sub(-1)
      if _t == 1 or _cur.text == "" or _last == "+" or _last == "." or _s == "" then
        _cur.text = _cur.text .. _s
      else
        _cur.text = _cur.text .. " " .. _s
      end
      if NOTATION_BUTTONS[_t] then _cur.attack = true end
    end
  end
  close()
  return _steps
end

-- how far the attempt has got through the reference combo: matched steps, and the wrong step (or nil)
local function combo_progress(_ref_moves, _moves)
  local _want, _got = combo_steps(_ref_moves), combo_steps(_moves)
  local _done = 0
  for _i = 1, math.min(#_want, #_got) do
    if _want[_i] ~= _got[_i] then return _done, _i, #_want end
    _done = _i
  end
  return _done, nil, #_want
end

local function finish_attempt()
  if attempt.failed_reason == nil then
    if trial_kind == "parry" then
      if attempt.parries == 0 then
        attempt.failed_reason = "No parries"
      elseif trial.needs_red_parry and attempt.red_parries == 0 then
        attempt.failed_reason = "That was not a red parry - block first, then parry"
      elseif trial.allowed_blocks > 0 and attempt.blocks < trial.allowed_blocks then
        attempt.failed_reason = "Block the first hit"
      end
    else
      local _ref = combo_refs[trial.id]
      if _ref then
        -- the moves have to be the demo's, in the same order (a multi-hit move is one step)
        local _, _wrong, _total = combo_progress(_ref.moves, attempt.moves)
        if _wrong then
          attempt.failed_reason = string.format("Wrong move at step %d of %d - watch the demo", _wrong, _total)
        end
        if attempt.failed_reason == nil and attempt.max_combo < _ref.hits then
          attempt.failed_reason = string.format("Combo dropped at %d of %d hits", attempt.max_combo, _ref.hits)
        end
      end
    end
  end
  attempt.passed = attempt.failed_reason == nil
  local _p = get_progress(trial.id)
  _p.attempts = _p.attempts + 1
  if attempt.passed then _p.clears = _p.clears + 1 end
  if marathon then
    if attempt.passed then marathon.cleared = marathon.cleared + 1 else marathon.fails = marathon.fails + 1 end
  end
  save_trials_files()
  set_trial_mode("result")
end

-- parry trials: what happened to P1 this frame
local function judge_parry_frame()
  attempt.frame = attempt.frame + 1
  if P1.has_just_been_hit then
    attempt.hits = attempt.hits + 1
    attempt.failed_reason = "You got hit"
  end
  if P1.has_just_blocked then
    attempt.blocks = attempt.blocks + 1
    attempt.last_block_frame = attempt.frame
    if attempt.blocks > trial.allowed_blocks then
      attempt.failed_reason = (trial.allowed_blocks == 0) and "You blocked - parry it instead" or "Too many blocks - parry the rest"
    end
  end
  if P1.has_just_parried then
    attempt.parries = attempt.parries + 1
    if attempt.frame - attempt.last_block_frame < 30 then attempt.red_parries = attempt.red_parries + 1 end
  end
end

-- combo trials: returns true when a combo has just ended
local demo_hit                -- defined with the demo press tracking below
local function judge_combo_frame()
  attempt.frame = attempt.frame + 1
  -- combo leeway (trials_demo_fixes.lua): a few 360 combos drop for a moment on the arcade game
  -- (Twelve's X.C.O.P.Y. outlasts the hitstun), so a hit within this many frames of the game's
  -- counter dropping still continues the combo
  local _leeway = trial.combo_leeway or 0
  local _raw = P1.combo or 0
  if _raw == 0 and (attempt.last_raw or 0) > 0 and _leeway > 0 then
    attempt.carry = (attempt.carry or 0) + attempt.last_raw
  end
  attempt.last_raw = _raw
  local _combo = _raw > 0 and (attempt.carry or 0) + _raw or 0
  if _raw == 0 then attempt.gap = (attempt.gap or 0) + 1 else attempt.gap = 0 end
  local _within = _leeway > 0 and attempt.gap <= _leeway
  -- some 360 demos keep going after the combo (more tries, mashing): the reference is the first combo
  if trial_mode == "demo" and attempt.max_combo > 0 and _combo == 0 and P2.is_idle and not _within then
    attempt.zero_frames = (attempt.zero_frames or 0) + 1
    if attempt.zero_frames >= 10 then attempt.first_combo_over = true end
  else
    attempt.zero_frames = 0
  end
  if attempt.first_combo_over then return false end
  if P2.has_just_been_hit then
    if trial_mode == "demo" then demo_hit() end
    table.insert(attempt.moves, P1.animation or "")
    attempt.hit_frames = attempt.hit_frames or {}
    table.insert(attempt.hit_frames, attempt.frame)
  end
  if _combo > attempt.max_combo then attempt.max_combo = _combo end
  local _ended = attempt.max_combo > 0 and _combo == 0 and P2.is_idle and not _within
  return _ended
end

local function update_parry(_input)
  refill_meter(P2)
  if trial_mode == "playing" then
    local _playing = play_recording(_input, "P2", attempt.p2)
    judge_parry_frame()
    if attempt.hits > 0 then finish_attempt()
    elseif not _playing then set_trial_mode("settling") end
  elseif trial_mode == "settling" then
    apply_recording_input(_input, "P2", 0)
    judge_parry_frame()
    if attempt.hits > 0 then finish_attempt()
    elseif not (P1.is_idle and P2.is_idle) then
      attempt.settle_total = (attempt.settle_total or 0) + 1
      trial_timer = 0
      if attempt.settle_total > settle_timeout then finish_attempt() end
    elseif trial_timer >= settle_frames then
      finish_attempt()
    end
  end
end

-- the demo's button presses, in order: each step of the combo's notation has exactly one press
-- (a multi-button press like PPP counts once), so press N is notation step N
local DEMO_BUTTONS = { "Weak Punch", "Medium Punch", "Strong Punch", "Weak Kick", "Medium Kick", "Strong Kick" }
local BUTTON_NAME = { ["Weak Punch"] = "LP", ["Medium Punch"] = "MP", ["Strong Punch"] = "HP",
                      ["Weak Kick"] = "LK", ["Medium Kick"] = "MK", ["Strong Kick"] = "HK" }
local PUNCHES, KICKS = { LP = true, MP = true, HP = true }, { LK = true, MK = true, HK = true }

-- does one press (the set of buttons that went down together) satisfy a notation button token?
local function token_pressed(_t, _set)
  local _p, _k = 0, 0
  for _b in pairs(_set) do
    if PUNCHES[_b] then _p = _p + 1 elseif KICKS[_b] then _k = _k + 1 end
  end
  if _t == 18 then return _p > 0 end            -- any punch
  if _t == 13 then return _k > 0 end            -- any kick
  if _t == 30 then return _p >= 2 end           -- PPP (EX: two or three punches)
  if _t == 35 then return _k >= 2 end           -- KKK
  local _name = ({ [16] = "LP", [28] = "MP", [12] = "HP", [15] = "LK", [29] = "MK", [11] = "HK" })[_t]
  return _name ~= nil and _set[_name] == true
end

-- the presses a combo needs, in order: { { step = k, tokens = { button tokens pressed together } }, ... }
-- ("d+MK" is one press of MK, "LP+LK" one press of both, "LP LP f LK HP" four presses)
local function combo_presses(_notation)
  local _out, _k = {}, 0
  for _, _s in ipairs(notation_steps(_notation)) do
    if _s.attack then
      _k = _k + 1
      local _group = nil
      for _i, _t in ipairs(_s.tokens) do
        if NOTATION_BUTTONS[_t] then
          -- "button + button" is one press of both
          if _group and _s.tokens[_i - 1] == 1 and NOTATION_BUTTONS[_s.tokens[_i - 2]] then
            table.insert(_group.tokens, _t)
          else
            _group = { step = _k, tokens = { _t } }
            table.insert(_out, _group)
          end
        end
      end
    end
  end
  return _out
end

local function press_matches(_group, _set)
  for _, _t in ipairs(_group.tokens) do if not token_pressed(_t, _set) then return false end end
  return true
end

-- the demo's button presses: each is matched, in order, to the next press the combo needs (extra
-- presses - mashing, plinking - are skipped). A hit after the press that finishes a step completes
-- that step, which is how the combo list follows the demo.
local function record_demo_press(_input)
  attempt.presses = attempt.presses or {}
  attempt.held = attempt.held or {}
  attempt.needed = attempt.needed or combo_presses(trial.notation)
  attempt.need_i = attempt.need_i or 1
  local _set, _any = {}, false
  for _, _b in ipairs(DEMO_BUTTONS) do
    local _down = _input["P1 " .. _b] and true or false
    if _down and not attempt.held[_b] then _set[BUTTON_NAME[_b]] = true; _any = true end
    attempt.held[_b] = _down
  end
  if not _any or attempt.first_combo_over then return end
  local _f = attempt.frame
  local _last = attempt.presses[#attempt.presses]
  local _repeat = false
  for _b in pairs(_set) do if _last and _last.set[_b] then _repeat = true end end
  -- a press that already matched its step stays apart from one that matches the next step by itself
  -- (Akuma's HK xx LP LP f LK HP: the LP comes 2 frames after the HK)
  local _need_now = attempt.needed[attempt.need_i]
  local _own = _last and _last.step and _need_now and press_matches(_need_now, _set)
  if _own and _last.group then
    -- ... unless its buttons belong to the last press (the third punch of a staggered PPP)
    for _, _t in ipairs(_last.group.tokens) do
      if (_t == 30 or _t == 18) then for _b in pairs(_set) do if PUNCHES[_b] then _own = false end end end
      if (_t == 35 or _t == 13) then for _b in pairs(_set) do if KICKS[_b] then _own = false end end end
    end
  end
  if _last and _f - _last.frame <= 2 and not _repeat and not _own then
    for _b in pairs(_set) do _last.set[_b] = true end      -- pressed together (a few frames apart)
  else
    _last = { frame = _f, set = _set }
    table.insert(attempt.presses, _last)
  end
  -- match against the next needed press (a merged press may now satisfy it)
  local _need = attempt.needed[attempt.need_i]
  if _need and not _last.step and press_matches(_need, _last.set) then
    _last.step = _need.step
    _last.group = _need
    attempt.need_i = attempt.need_i + 1
    local _following = attempt.needed[attempt.need_i]
    if not _following or _following.step ~= _need.step then _last.finishes = _need.step end
  end
end

-- a hit during the demo: the step whose last press came before it is done
demo_hit = function()
  for _i = #(attempt.presses or {}), 1, -1 do
    local _p = attempt.presses[_i]
    if _p.finishes then
      attempt.demo_done = math.max(attempt.demo_done or 0, _p.finishes)
      return
    end
  end
end

-- the reference a demo leaves: hit count, P1's animation on each hit, and for each of the combo's
-- moves (repeated hits of one animation = one move) the notation step it belongs to
local function make_combo_ref()
  local _needed = combo_presses(trial.notation)
  local _ref = { hits = attempt.max_combo, moves = attempt.moves, move_steps = {},
                 aligned = (attempt.need_i or 1) > #_needed and #_needed > 0 }
  local _last = nil
  for _i, _m in ipairs(attempt.moves) do
    if _m ~= _last then
      local _hit_frame = (attempt.hit_frames or {})[_i] or 0
      local _step = 1
      for _, _p in ipairs(attempt.presses or {}) do
        if _p.step and _p.frame < _hit_frame then _step = _p.step end
      end
      table.insert(_ref.move_steps, _step)
      _last = _m
    end
  end
  return _ref
end

-- trial.corner = "right" | "left" (trials_demo_fixes.lua): the dummy starts against that wall, P1 at the
-- recorded distance. Some 360 combos only work cornered (Alex 5 in the 360 video, Ken at the right wall).
local function place_in_corner()
  -- written for the first 8 frames: right after a savestate load the stage and positions read stale
  if not trial.corner or attempt.frame > 8 then return end
  local _l, _r = get_stage_limits(current_stage, P2.char_str)
  if attempt.corner_gap == nil and (trial.corner_gap or attempt.frame >= 2) then
    attempt.corner_gap = trial.corner_gap or (P2.pos_x - P1.pos_x)
  end
  if attempt.corner_gap == nil then return end
  local _p2x = trial.corner == "right" and _r or _l
  local _p1x = _p2x - attempt.corner_gap
  local _entry = stage_data.stages[current_stage] or stage_data.stages[0]
  local _cam = math.min(math.max(math.floor((_p1x + _p2x) / 2), _entry.screen_left), _entry.screen_right)
  memory.writeword(adresses.global.screen_pos_x, _cam)
  write_pos_x(P2, _p2x)
  write_pos_x(P1, _p1x)
end

local function update_combo(_input)
  place_in_corner()
  -- the 360 combo trials keep the meter at MAX throughout (trial.refill_until: only up to that frame)
  if not trial.refill_until or attempt.frame < trial.refill_until then refill_meter(P1, true) end
  apply_recording_input(_input, "P2", 0)       -- the dummy stands still
  if trial_mode == "demo" then
    local _playing = true
    if (attempt.demo_delay or 0) > 0 then
      attempt.demo_delay = attempt.demo_delay - 1
    else
      _playing = play_recording(_input, "P1", attempt.p1)
    end
    -- variant shots = { from, to, step }: saves the screen to saved/trials/shots/<frame>.gd (frame-by-frame comparisons)
    local _sh = check_demos and check_demos.shots
    if _sh and attempt.frame >= _sh[1] and attempt.frame <= _sh[2] and (attempt.frame - _sh[1]) % (_sh[3] or 1) == 0 and gui.gdscreenshot then
      if not check_demos.shots_dir then make_directory(trials_dir .. "/shots"); check_demos.shots_dir = true end
      local _f = io.open(string.format("%s/shots/%04d.gd", trials_dir, attempt.frame), "wb")
      if _f then _f:write(gui.gdscreenshot()); _f:close() end
    end
    local _tr = check_demos and check_demos.variants and check_demos.trace
    if check_demos and check_demos.variants and (attempt.frame % 10 == 0 or (_tr and attempt.frame >= _tr[1] and attempt.frame <= _tr[2])) then
      -- frame:distance:P1 animation:combo:P2 animation (every 10 frames, every frame in the variant's trace range)
      attempt.trace = attempt.trace or {}
      table.insert(attempt.trace, string.format("%d:%d:%s:%d:%s", attempt.frame, math.abs((P2.pos_x or 0) - (P1.pos_x or 0)), tostring(P1.animation), P1.combo or 0, tostring(P2.animation)))
    end
    record_demo_press(_input)
    judge_combo_frame()
    -- the demo is over once the recording has ended and both players have been idle a while
    if not _playing and P1.is_idle and P2.is_idle and (P1.combo or 0) == 0 then
      attempt.idle_frames = (attempt.idle_frames or 0) + 1
    else
      attempt.idle_frames = 0
    end
    if attempt.idle_frames >= settle_frames then
      if check_demos then
        local _attacks = 0
        for _, _s in ipairs(notation_steps(trial.notation)) do if _s.attack then _attacks = _attacks + 1 end end
        local _ref = make_combo_ref()
        local _moves = #combo_steps(attempt.moves)
        -- every move of the notation has to be found in the demo's first combo, in order
        local _ok = attempt.max_combo > 0 and _ref.aligned and (attempt.demo_done or 0) >= _attacks
        table.insert(check_demos.lines, string.format("%-16s %s  combo %2d  hits %2d  moves %2d  steps done %2d of %2d", check_demos.label or trial.id,
          _ok and "OK  " or "FAIL", attempt.max_combo, #attempt.moves, _moves, attempt.demo_done or 0, _attacks))
        if check_demos.variants then
          local _pr = {}
          for _, _p in ipairs(attempt.presses or {}) do
            local _b = {}
            for _n in pairs(_p.set) do table.insert(_b, _n) end
            table.sort(_b)
            table.insert(_pr, string.format("%d:%s%s", _p.frame, table.concat(_b, "+"), _p.step and ("#".._p.step) or ""))
          end
          table.insert(check_demos.lines, "    presses " .. table.concat(_pr, " "))
          table.insert(check_demos.lines, "    hits " .. table.concat(attempt.hit_frames or {}, " ") .. "  moves " .. table.concat(attempt.moves or {}, " "))
          table.insert(check_demos.lines, "    " .. table.concat(attempt.trace or {}, " "))
        end
        if attempt.max_combo > 0 and not check_demos.variants then combo_refs[trial.id] = make_combo_ref() end
        write_object_to_json_file(combo_refs, trials_refs_path)
        local _f = io.open(string.format("%s/demo_check_%d.txt", trials_dir, check_demos.offset), "w")
        if _f then _f:write(table.concat(check_demos.lines, "\n") .. "\n"); _f:close() end
        trials_stop()
        return
      end
      if combo_refs[trial.id] == nil and attempt.max_combo > 0 then
        combo_refs[trial.id] = make_combo_ref()
        write_object_to_json_file(combo_refs, trials_refs_path)
        print(string.format("Trials: learned %s (%d hits)", trial.id, attempt.max_combo))
      end
      start_attempt(false)
    end
  elseif trial_mode == "playing" then
    if judge_combo_frame() then finish_attempt() end
  end
end

-- ---------------------------------------------------------------- parry solver
-- Plays the trial from its start with P1 parrying: whenever a hit connects, it rewinds a few
-- frames and taps forward, then down, at a few timings until one of them parries. Hits the trial
-- says to block are blocked. The inputs that worked are the trial's solution.
-- A savestate is a ~780 KB file write, so one is kept every SOLVE_EVERY frames (not every frame);
-- a retry loads the newest one at or before the frame it wants and replays forward from there.
local SOLVE_RING = 9
local SOLVE_EVERY = 10
local SOLVE_MAX_STEPS = 12000   -- emulated frames, retries included; gives up past this
local solve_ring = nil
local solve = nil
local solve_options = {}
for _, _o in ipairs({ 3, 1, 6, 2, 8, 4, 5, 7, 0, 9, 10, 11, 12, 13, 14 }) do
  table.insert(solve_options, { _o, "forward" })
  table.insert(solve_options, { _o, "down" })
end
-- a hit the trial allows to be blocked is blocked like a player would: back is held from a few
-- frames before it (holding back all along walks P1 away and changes what the dummy's moves do)
local block_then_parry_options = { {8, "block"}, {4, "block"}, {12, "block"}, {2, "block"} }
for _, _o in ipairs(solve_options) do table.insert(block_then_parry_options, _o) end
-- Offsets count frames the game actually ran: inputs are not read during a super freeze, so a
-- hit that lands right as a freeze ends has to be parried before the flash.
local function frames_back(_s, _f, _o)
  local _t = _f
  while _o > 0 and _t > 0 do
    _t = _t - 1
    if not _s.frozen[_t] then _o = _o - 1 end
  end
  return _t
end

local function copy_cursor(_c) return _c and { seq = _c.seq, step = _c.step, step_frame = _c.step_frame } or nil end

start_solve = function()
  if solve_ring == nil then
    solve_ring = {}
    for _i = 0, SOLVE_RING - 1 do solve_ring[_i] = savestate.create(string.format("%s/_solve_%d.fs", trials_dir, _i)) end
  end
  savestate.load(trial_state)
  solve = { frame = 0, p2 = make_cursor(trial.p2, trial.start_frame or 0), plan = {}, tries = {}, snaps = {},
            result = {}, blocks_left = trial.allowed_blocks or 0, idle = 0, fwd = "Right", steps = 0,
            frozen = {}, unparried_at = nil, at = {} }
  emu.speedmode("turbo")
  set_trial_mode("solve")
end

local function finish_solve()
  solutions[trial.id] = solve.result
  -- recording frame of each input (trial start_frame + solver frame), and the last frame of a held block
  local _frames, _holds = {}, {}
  for _i, _a in ipairs(solve.at) do
    _frames[_i] = _a[1] >= 0 and (trial.start_frame or 0) + _a[1] or -1
    _holds[_i] = _a[2] > 0 and (trial.start_frame or 0) + _a[2] or 0
  end
  solve.result.frames, solve.result.holds = _frames, _holds
  if not solve_all then write_object_to_json_file(solutions, trials_solutions_path) end
  print(string.format("Trials: solution for %s: %s", trial.id, table.concat(solve.result, " ")))
  solve = nil
  emu.speedmode("normal")
  if solve_all then
    solve_all.results[trial.id] = solutions[trial.id]
    trials_stop()
  else
    start_attempt(false)
  end
end

local function write_shipped_solutions(_results)
  local _path = "data/"..rom_name.."/parry_solutions.lua"
  local _f = io.open(_path, "w")
  if _f == nil then print("Trials: could not write ".._path) return end
  _f:write("-- Parry trial solutions, one entry per hit: forward / down / air / block (? = not found).\n")
  _f:write("-- Worked out by the solver in src/control/trials.lua (saved/trials/solve_all).\n")
  _f:write("return {\n")
  for _i = 1, #trials_data.parry do
    local _id = trials_data.parry[_i].id
    local _r = _results[_id]
    if _r then
      local _q = {}
      for _, _d in ipairs(_r) do table.insert(_q, string.format("%q", _d)) end
      local _extra = ""
      if _r.frames then
        local _fs, _hs = {}, {}
        for _j = 1, #_r do _fs[_j] = tostring(_r.frames[_j] or -1); _hs[_j] = tostring(_r.holds and _r.holds[_j] or 0) end
        _extra = string.format(", frames = { %s }, holds = { %s }", table.concat(_fs, ", "), table.concat(_hs, ", "))
      end
      _f:write(string.format("  %s = { %s%s },\n", _id, table.concat(_q, ", "), _extra))
    end
  end
  _f:write("}\n")
  _f:close()
  print("Trials: wrote ".._path)
end

-- solve_all: start the next parry trial whenever the last one is done
local function update_solve_all()
  if trial_mode ~= "off" then return end
  local _i = solve_all.next
  while solve_all.only and _i <= #trials_data.parry and not solve_all.only[trials_data.parry[_i].id] do _i = _i + 1 end
  if _i > #trials_data.parry then
    -- keep the solutions of the trials not solved this time
    for _id, _sol in pairs(solutions) do
      if solve_all.results[_id] == nil and _id:match("^parry_") then solve_all.results[_id] = _sol end
    end
    write_shipped_solutions(solve_all.results)
    os.remove(trials_dir.."/solve_all")
    solve_all = nil
    return
  end
  solve_all.next = _i + 1
  trials_settings.category = 1
  trials_settings.parry_number = _i
  trials_start(false, false)
end

local function update_solve(_input)
  local _s = solve
  -- what happened on the frame that just ran
  if _s.frame > 0 then
    local _f = _s.frame - 1
    local _failed = false
    if P1.has_just_parried then
      -- the press planned for this hit (each hit gets its own planned press)
      local _n, _d, _at = #_s.result + 1, "forward", -1
      for _pf, _e in pairs(_s.plan) do
        if _e.n == _n and _pf > _at then _d, _at = _e.d, _pf end
      end
      if _d == "forward" and (P1.pos_y or 0) > 0 then _d = "air" end
      table.insert(_s.result, _d)
      table.insert(_s.at, { _at, 0 })
    elseif P1.has_just_blocked then
      if _s.blocks_left > 0 then
        _s.blocks_left = _s.blocks_left - 1
        table.insert(_s.result, "block")
        local _n, _bt, _bu = #_s.result, -1, 0
        for _pf, _e in pairs(_s.plan) do
          if _e.n == _n and _e.d == "block" and _pf > _bt then _bt, _bu = _pf, _e.hold_until or _pf end
        end
        table.insert(_s.at, { _bt, _bu })
      else
        _failed = true
      end
    elseif P1.has_just_been_hit then
      _failed = true
    end
    if _failed then
      local _n = #_s.result + 1
      local _k = (_s.tries[_n] or 0) + 1
      _s.tries[_n] = _k
      -- a hit that lands while P1 still reels from an unparried one can't be parried either
      local _options = _s.blocks_left > 0 and block_then_parry_options or solve_options
      if _s.unparried_at and _f - _s.unparried_at < 60 then _k = #_options + 1 end
      local _opt = _options[_k]
      local _t = _opt and frames_back(_s, _f, _opt[1]) or -1
      local _snap = nil
      if _t >= 0 then
        local _sf = _t - _t % SOLVE_EVERY
        local _c = _s.snaps[(_sf / SOLVE_EVERY) % SOLVE_RING]
        if _c and _c.frame == _sf then _snap = _c end
      end
      if _snap then
        savestate.load(solve_ring[(_snap.frame / SOLVE_EVERY) % SOLVE_RING])
        _s.frame = _snap.frame
        _s.p2 = copy_cursor(_snap.p2)
        _s.blocks_left = _snap.blocks_left
        if _s.unparried_at and _s.unparried_at >= _snap.frame then _s.unparried_at = nil end
        while #_s.result > _snap.result_len do table.remove(_s.result) end
        while #_s.at > _snap.result_len do table.remove(_s.at) end
        for _pf, _e in pairs(_s.plan) do if _pf >= _t or _e.n >= _n then _s.plan[_pf] = nil end end
        _s.plan[_t] = { d = _opt[2], n = _n, hold_until = _opt[2] == "block" and _f + 2 or nil }
        _s.idle = 0
      else
        table.insert(_s.result, "?")   -- nothing parried it: take the hit and carry on
        table.insert(_s.at, { -1, 0 })
        _s.unparried_at = _f
      end
    end
  end

  -- done once the recording has ended and both players have settled
  if _s.ended and P1.is_idle and P2.is_idle then _s.idle = _s.idle + 1 else _s.idle = 0 end
  _s.steps = _s.steps + 1
  if _s.idle >= 40 or _s.frame > 4000 or _s.steps > SOLVE_MAX_STEPS then
    finish_solve()
    return
  end

  _s.frozen[_s.frame] = (P1.superfreeze_decount or 0) > 0 or (P2.superfreeze_decount or 0) > 0
  if solve_all then
    local _tf = io.open(string.format("%s/solve_trace_%s.txt", trials_dir, trial.id), _s.frame == 0 and _s.steps <= 1 and "w" or "a")
    if _tf then
      _tf:write(string.format("%d step=%d res=%d marker=%04X hits=%d blk=%s anim=%s sfz=%s plan=%s p1x=%s p2x=%s p2anim=%s vf=%s vd=%s\n", _s.frame, _s.steps, #_s.result,
        memory.readword(P1.base + 0x32E), memory.readword(P1.base + 0x33E), tostring(P1.blocking_id),
        tostring(P1.animation), tostring(P2.superfreeze_decount), tostring(_s.plan[_s.frame] and _s.plan[_s.frame].d),
        tostring(P1.pos_x), tostring(P2.pos_x), tostring(P2.animation),
        tostring(P1.parry_forward and P1.parry_forward.validity_time), tostring(P1.parry_down and P1.parry_down.validity_time)))
      _tf:close()
    end
  end
  -- remember this frame, then play it
  if _s.frame % SOLVE_EVERY == 0 then
    local _slot = (_s.frame / SOLVE_EVERY) % SOLVE_RING
    savestate.save(solve_ring[_slot])
    _s.snaps[_slot] = { frame = _s.frame, p2 = copy_cursor(_s.p2), blocks_left = _s.blocks_left, result_len = #_s.result }
  end
  make_input_empty(_input)
  _s.ended = not play_recording(_input, "P2", _s.p2)
  if P1.pos_x and P2.pos_x then _s.fwd = (P1.pos_x <= P2.pos_x) and "Right" or "Left" end
  local _back = (_s.fwd == "Right") and "Left" or "Right"
  local _act = _s.plan[_s.frame] and _s.plan[_s.frame].d
  for _pf, _e in pairs(_s.plan) do
    if _act == nil and _e.hold_until and _pf <= _s.frame and _s.frame <= _e.hold_until then _act = _e.d end
  end

  if _act == "forward" then
    _input["P1 ".._s.fwd] = true
  elseif _act == "down" then
    _input["P1 Down"] = true
  elseif _act == "block" then
    _input["P1 ".._back] = true
  end
  refill_meter(P2)
  _s.frame = _s.frame + 1
end

local menu_was_open_for_save = false

-- ---------------------------------------------------------------- handicap trials
-- A real fight against the game's CPU, set up as the 360 version does (its handicap table, see TRIALS.md):
-- P2 is handed to the CPU by clearing its "human" flag, the CPU difficulty is written into the
-- three copies the game reads during a match, and P1 starts the round with reduced life.
local HANDICAP = {
  p2_human = 0x02069107,                                  -- P2 player structure + 0x003: 1 human, 0 CPU
  difficulty = { 0x0206AC01, 0x0206AC31, 0x0206AC63 },    -- 0-7, as the service menu's 1-8
  p1_life = 0x02068C6C + 0x9F, p2_life = 0x02069104 + 0x9F,
  timer = 0x02011377,
}

local function handicap_life(_addr)
  local _v = memory.readbyte(_addr)
  if _v > 0xC0 then return 0 end   -- below zero after the last hit
  return _v
end

-- the match's own values before the trial changed them, written back by Stop Trial
local handicap_original = nil

restore_handicap = function()
  if handicap_original and is_in_match then
    memory.writebyte(HANDICAP.p2_human, handicap_original.p2_human)
    for _i, _a in ipairs(HANDICAP.difficulty) do memory.writebyte(_a, handicap_original.difficulty[_i]) end
  end
  handicap_original = nil
end

local function update_handicap(_input)
  attempt.frame = attempt.frame + 1
  -- the setup is written over the first frames of the round (the savestate holds a versus match)
  if attempt.frame <= 8 then
    if attempt.frame == 1 and handicap_original == nil then
      handicap_original = { p2_human = memory.readbyte(HANDICAP.p2_human), difficulty = {} }
      for _i, _a in ipairs(HANDICAP.difficulty) do handicap_original.difficulty[_i] = memory.readbyte(_a) end
    end
    memory.writebyte(HANDICAP.p2_human, 0)
    for _, _a in ipairs(HANDICAP.difficulty) do memory.writebyte(_a, trial.cpu_difficulty or 7) end
    memory.writebyte(HANDICAP.p1_life, trial.life or 160)
    return
  end
  local _p1, _p2 = handicap_life(HANDICAP.p1_life), handicap_life(HANDICAP.p2_life)
  attempt.p1_life, attempt.p2_life = _p1, _p2
  -- a knockout is a hit that takes life to zero; at "no life" (0, as the 360's Trial 5) any hit is one
  local _knocked_out = (trial.life or 160) == 0 and P1.has_just_been_hit or ((trial.life or 160) > 0 and _p1 == 0)
  if _p2 == 0 then
    finish_attempt()
  elseif _knocked_out then
    attempt.failed_reason = "You were knocked out"
    finish_attempt()
  elseif attempt.frame > 120 and memory.readbyte(HANDICAP.timer) == 0 then
    attempt.failed_reason = "Time over"
    finish_attempt()
  end
end

function trials_before_frame(_input)
  -- keep the Trials tab options (Marathon, Parry Helper, ...) saved when the menu closes
  if is_menu_open then
    menu_was_open_for_save = true
  elseif menu_was_open_for_save then
    menu_was_open_for_save = false
    save_trials_files()
  end

  trials_load()   -- reads the developer hooks below on the first frame
  if solve_all then update_solve_all() end
  if check_demos then
    if not check_demos.realtime then emu.speedmode("turbo") end
    -- the first demo waits 6 seconds after the script loads: P1's inputs are not taken right away
    check_demos.wait = (check_demos.wait or 360) - 1
    if trial_mode == "off" and check_demos.wait <= 0 then
      while check_demos.only and trials_data.combo[check_demos.next]
        and not check_demos.only[trials_data.combo[check_demos.next].id] do
        check_demos.next = check_demos.next + 1
      end
      local _t = trials_data.combo[check_demos.next]
      if check_demos.variants then
        local _v = check_demos.variants[check_demos.next]
        _t = nil
        if _v then
          for _, _c in ipairs(trials_data.combo) do if _c.id == _v.id then _t = _c end end
          if _t then
            check_demos.original = check_demos.original or {}
            check_demos.original[_t.id] = check_demos.original[_t.id] or _t.p1
            _t.p1 = _v.p1 or check_demos.original[_t.id]
            if _v.combo_leeway then _t.combo_leeway = _v.combo_leeway end
            if _v.corner then _t.corner = _v.corner end
            if _v.corner_gap then _t.corner_gap = _v.corner_gap end
            if _v.refill_until then _t.refill_until = _v.refill_until end
            check_demos.label = _v.id .. ":" .. (_v.name or check_demos.next)
            check_demos.trace = _v.trace
            check_demos.shots = _v.shots
          end
        end
      end
      if _t == nil then
        for _, _c in ipairs(trials_data.combo) do
          if check_demos.original and check_demos.original[_c.id] then _c.p1 = check_demos.original[_c.id] end
        end
        print(string.format("Trials: demo check done, see saved/trials/demo_check_%d.txt", check_demos.offset or 0))
        check_demos = nil
        emu.speedmode("normal")
      else
        check_demos.next = check_demos.next + 1
        open_trial = _t.id
      end
    end
  end
  if open_trial and trial_mode == "off" then
    local _id = open_trial
    open_trial = nil
    for _i, _t in ipairs(trials_data.parry) do
      if _t.id == _id then trials_settings.category = 1; trials_settings.parry_number = _i end
    end
    for _i, _t in ipairs(trials_data.handicap) do
      if _t.id == _id then trials_settings.category = 3; trials_settings.handicap_number = _i end
    end
    for _, _t in ipairs(trials_data.combo) do
      if _t.id == _id then
        trials_settings.category = 2; trials_settings.combo_number = _t.number
        for _ci, _k in ipairs(trials_character_keys) do if _k == _t.character then trials_settings.character = _ci end end
      end
    end
    print("Trials: opening " .. _id)
    marathon = nil
    trials_start(false, false)
  end
  if trial_mode == "off" then return end
  trial_timer = trial_timer + 1

  -- the training menu freezes the game; restart the attempt when it closes
  if is_menu_open then
    was_menu_open = true
    return
  end
  if was_menu_open then
    was_menu_open = false
    if trial_state ~= nil and (trial_mode == "demo" or trial_mode == "playing" or trial_mode == "settling" or trial_mode == "result") then
      start_attempt(trial_mode == "demo")
      return
    end
  end

  if P1.input and P1.input.pressed and P1.input.pressed.coin and trial_state ~= nil and trial_mode ~= "solve" then
    if marathon and marathon.finished then marathon = nil end
    start_attempt(false)
    return
  end

  if trial_mode == "select" or trial_mode == "wrong_chars" then
    if loading_setup then update_autoselect(_input) end
    if has_match_just_started then
      emu.speedmode("normal")
      loading_setup = false
      if characters_match() then
        -- the first frame with control is frame 0 of the recordings. The 360 version plays them
        -- invisibly up to the trial's start point (walking into position etc.), so do the same.
        local _k = FRAME0_OFFSET
        prepare = { frame = _k, p1 = make_cursor(trial.p1, math.max(_k, 0)), p2 = make_cursor(trial.p2, math.max(_k, 0)) }
        emu.speedmode("turbo")
        set_trial_mode("prepare")
      else
        set_trial_mode("wrong_chars")
      end
    end
    if trial_mode ~= "prepare" then return end
  end

  if trial_mode == "solve" then
    update_solve(_input)
    return
  end

  if trial_mode == "prepare" then
    make_input_empty(_input)
    if prepare.frame >= (trial.start_frame or 0) then
      emu.speedmode("normal")
      trial_state = savestate.create(savestate_path(trial))
      savestate.save(trial_state)
      print(string.format("Trials: saved the start of %s (frame %d of the recording)", trial.id, prepare.frame))
      begin_after_setup()
      return
    end
    refill_meter(P1)
    refill_meter(P2)
    if prepare.frame >= 0 then
      play_recording(_input, "P1", prepare.p1)
      play_recording(_input, "P2", prepare.p2)
    end
    prepare.frame = prepare.frame + 1
    return
  end

  if trial_mode == "result" then
    if trial_kind == "parry" then apply_recording_input(_input, "P2", 0) end
    if marathon and marathon.finished then return end
    if trial_timer >= result_frames then
      if marathon and attempt.passed then
        if select_next_trial() then
          save_trials_files()
          trials_start(false)
        else
          marathon.finished = true
        end
      else
        start_attempt(false)
      end
    end
    return
  end

  if trial_kind == "parry" then update_parry(_input)
  elseif trial_kind == "handicap" then update_handicap(_input)
  else update_combo(_input) end
end

-- ---------------------------------------------------------------- drawing
local function wrap(_text, _width)
  local _lines, _line = {}, ""
  for _word in string.gmatch(_text or "", "%S+") do
    if #_line + #_word + 1 > _width and #_line > 0 then
      table.insert(_lines, _line)
      _line = _word
    else
      _line = (#_line > 0) and (_line.." ".._word) or _word
    end
  end
  if #_line > 0 then table.insert(_lines, _line) end
  return _lines
end

local c_white, c_yellow, c_green, c_red, c_grey = 0xFFFFFFFF, 0xFFE040FF, 0x40FF40FF, 0xFF4040FF, 0xB0B0B0FF

-- Parry Helper: Juilin's parry gauge (src/draw.lua draw_parry_gauge_group, the same one the
-- Special Training > Parry display uses), but only for the parry you're inputting, placed above P1
-- the way that display's Follow Character option does.
local function draw_parry_helper()
  local _p = nil
  for _, _o in ipairs({ P1.parry_forward, P1.parry_down, P1.parry_air, P1.parry_antiair }) do
    if _o and (_p == nil or (_o.last_validity_start_frame or 0) > (_p.last_validity_start_frame or 0)) then _p = _o end
  end
  if _p == nil then return end
  local _scale = 4
  local _half_width = 23 * _scale * 0.5
  local _px = P1.pos_x - screen_x + emu.screenwidth() / 2
  local _py = emu.screenheight() - (P1.pos_y - screen_y) - ground_offset
  local _x = math.min(math.max(_px - _half_width, 4), emu.screenwidth() - (_half_width * 2.0 + 14))
  -- where the lowest (4th) gauge of the 4-gauge display sits: groups start at _py - 100 and
  -- each takes its height (21) plus a 6px margin
  local _y = _py - 100 + 3 * (21 + 6)
  draw_parry_gauge_group(_x, _y, _p, _scale)
end

-- Notation tokens as the training's input-display icons (9x9, facing right): numbers are
-- img_dir_small directions, strings are buttons or short text.
local TOKEN_ICONS = {
  [4] = { 1 }, [6] = { 2 }, [14] = { 4 }, [22] = { 6 }, [25] = { 8 },
  [20] = { 2, 3, 6 }, [19] = { 2, 1, 4 }, [10] = { 4, 1, 2, 3, 6 }, [9] = { 6, 3, 2, 1, 4 },
  [27] = { 6, 2, 3 }, [26] = { 4, 2, 1 }, [2] = { 4, "~", 6 }, [3] = { 2, "~", 8 },
  [16] = { "LP" }, [28] = { "MP" }, [12] = { "HP" }, [15] = { "LK" }, [29] = { "MK" }, [11] = { "HK" },
  [30] = { "LP", "MP", "HP" }, [35] = { "LK", "MK", "HK" },
}
local function button_image(_b)
  return ({ LP = img_LP_button_small, MP = img_MP_button_small, HP = img_HP_button_small,
            LK = img_LK_button_small, MK = img_MK_button_small, HK = img_HK_button_small })[_b]
end

-- draws one step's inputs from _x; returns the x after it
local function draw_step_icons(_x, _y, _tokens)
  for _, _t in ipairs(_tokens) do
    for _, _e in ipairs(TOKEN_ICONS[_t] or { NOTATION[_t] or ("?" .. _t) }) do
      if type(_e) == "number" then
        gui.image(_x, _y, img_dir_small[_e]); _x = _x + 9
      elseif button_image(_e) then
        gui.image(_x, _y, button_image(_e)); _x = _x + 9
      elseif _e == "+" then
        gui.text(_x + 2, _y + 2, "+", c_white); _x = _x + 9
      elseif _e ~= "" then
        gui.text(_x + 1, _y + 2, _e, c_white); _x = _x + #_e * 4 + 2
      end
    end
  end
  return _x
end

-- the combo's steps, one per line like the 360 checklist, in input icons: done green, wrong red, next yellow
local function draw_combo_steps(_x, _y)
  local _steps = notation_steps(trial.notation)
  local _ref = combo_refs[trial.id]
  local _attacks = 0
  for _, _s in ipairs(_steps) do if _s.attack then _attacks = _attacks + 1 end end
  -- steps tick off only when the demo's moves line up one-to-one with the attack steps
  local _done, _wrong, _total = 0, nil, 0
  if _ref and attempt and trial_mode ~= "demo" then _done, _wrong, _total = combo_progress(_ref.moves, attempt.moves) end
  -- which notation step each of the reference's moves belongs to (from the demo's presses);
  -- older references without it fall back to one move per step when the counts match
  local _steps_of = nil
  if _ref and _ref.move_steps and (_ref.aligned or _ref.presses == _attacks) then _steps_of = _ref.move_steps
  elseif _ref and _total == _attacks then
    _steps_of = {}
    for _i = 1, _total do _steps_of[_i] = _i end
  end
  local _track = _steps_of ~= nil
  -- a step is done once all of its moves are; a wrong move marks its step
  local _done_step, _wrong_step = 0, nil
  if _track then
    if _done > 0 then
      _done_step = _steps_of[_done] or 0
      if _steps_of[_done + 1] == _done_step then _done_step = _done_step - 1 end
    end
    if _wrong then _wrong_step = _steps_of[_wrong] end
    if attempt and attempt.passed then _done_step = _attacks end
  end
  if attempt and trial_mode == "demo" then      -- the demo ticks its moves off as it lands them
    _track, _done_step, _wrong_step = true, attempt.demo_done or 0, nil
  end
  gui.text(_x, _y, "COMBO", c_grey)
  _y = _y + 9
  local _k = 0
  local _next_shown = false
  for _, _s in ipairs(_steps) do
    local _state = nil
    if _s.attack then
      _k = _k + 1
      if _track then
        if _wrong_step == _k then _state = "wrong"
        elseif _k <= _done_step then _state = "done"
        elseif _k == _done_step + 1 and not _wrong_step and not _next_shown then _state = "next" end
      end
    elseif _track then
      -- a step with no button (Chun-Li 2's super jump "d u") has no hit of its own: it is done once the
      -- attack after it is, and next while the attack before it is the last one done
      if _k + 1 <= _done_step then _state = "done"
      elseif _k == _done_step and not _wrong_step and not _next_shown then _state = "next" end
    end
    if _state == "next" then _next_shown = true end
    -- measure the row first so the status box fits it
    local _lx = _x + 4
    if _s.link then _lx = _lx + #_s.link * 4 + 3 end
    local _width = 0
    for _, _t in ipairs(_s.tokens) do
      for _, _e in ipairs(TOKEN_ICONS[_t] or { NOTATION[_t] or ("?" .. _t) }) do
        _width = _width + ((type(_e) == "number" or button_image(_e) or _e == "+") and 9 or (_e == "" and 0 or #_e * 4 + 2))
      end
    end
    if _state == "done" then gui.box(_lx - 2, _y - 1, _lx + _width + 1, _y + 9, 0x40FF4060, 0x40FF40FF)
    elseif _state == "wrong" then gui.box(_lx - 2, _y - 1, _lx + _width + 1, _y + 9, 0xFF404060, 0xFF4040FF)
    elseif _state == "next" then gui.box(_lx - 2, _y - 1, _lx + _width + 1, _y + 9, 0x00000000, 0xFFFF40FF) end
    if _s.link then gui.text(_x + 4, _y + 2, _s.link, c_grey) end
    draw_step_icons(_lx, _y, _s.tokens)
    _y = _y + 11
  end
  return _y + 1
end

-- Show Inputs: the training script draws P1's input history at the right edge while this is true
function trials_shows_inputs()
  return trials_settings.show_inputs and trial_mode ~= "off" and trial_mode ~= "select" and trial_mode ~= "prepare"
    and trial_mode ~= "solve"
end

function trials_draw()
  if trial_mode == "off" or trial == nil then return end

  -- the 360 version sets a trial up invisibly; hide the character load, intro and the
  -- fast-forward to the start point behind a loading screen
  if (trial_mode == "select" and loading_setup) or trial_mode == "prepare" or trial_mode == "solve" then
    gui.box(0, 0, emu.screenwidth(), emu.screenheight(), 0x000000FF, 0x000000FF)
    local _title = trial_label(trial, trial_kind)
    gui.text(math.floor((emu.screenwidth() - #_title * 4) / 2), 100, _title, c_yellow)
    gui.text(math.floor(emu.screenwidth() / 2) - 30, 114, "Loading trial...", c_white)
    if trial_mode == "solve" and solve then
      local _w = string.format("Working out the solution: %d hits, frame %d", #solve.result, solve.frame)
      gui.text(math.floor((emu.screenwidth() - #_w * 4) / 2), 142, _w, c_white)
    end
    if marathon then
      local _m = string.format("MARATHON  %d of %d cleared", marathon.cleared, marathon.total)
      gui.text(math.floor((emu.screenwidth() - #_m * 4) / 2), 128, _m, c_green)
    end
    return
  end

  -- P1's input history (training script, Show Inputs) sits at the left edge: start right of it
  local _inputs_shown = trials_shows_inputs() or (training_settings and training_settings.display_p1_input_history)
  local _x, _y = _inputs_shown and 84 or 8, 40
  gui.text(_x, _y, string.format("TRIAL  %s", trial_label(trial, trial_kind)), c_yellow)
  _y = _y + 10
  if marathon then
    gui.text(_x, _y, string.format("MARATHON  %d of %d cleared   %d failed tries", marathon.cleared, marathon.total, marathon.fails), c_green)
    _y = _y + 10
  end
  for _, _l in ipairs(trials_settings.hide_description and {} or wrap(trial.description, 62)) do
    gui.text(_x, _y, _l, c_white)
    _y = _y + 9
  end
  local _solution = trial_kind == "parry" and trials_settings.show_solution and solutions[trial.id]
  if _solution and #_solution > 0 then
    _y = _y + 2
    gui.text(_x, _y + 2, "SOLUTION", c_grey)
    local _done = attempt and (attempt.parries + attempt.blocks) or 0
    local _icons = { forward = 6, air = 6, down = 2, block = 4 }
    local _ix = _x + 36
    for _i, _step in ipairs(_solution) do
      if _i <= _done then gui.box(_ix - 1, _y - 1, _ix + 11, _y + 11, 0x40FF4080, 0x40FF40FF) end
      if _icons[_step] then
        gui.image(_ix, _y, img_dir_big[_icons[_step]])
        if _step == "air" then gui.text(_ix, _y + 11, "air", c_grey) end
      else
        gui.text(_ix + 3, _y + 2, "?", c_red)
      end
      _ix = _ix + 13
    end
    _y = _y + (table.concat(_solution, " "):find("air") and 20 or 14)
  end
  if trial_kind == "combo" and trials_settings.show_combo and trial.notation and #trial.notation > 0 then
    _y = draw_combo_steps(_x, _y + 2)
  end
  _y = _y + 3

  if trial_mode == "prepare" then
    gui.text(_x, _y, "Setting up the trial...", c_yellow)
    return
  elseif trial_mode == "select" then
    if loading_setup then
      gui.text(_x, _y, auto_status, c_yellow)
    else
      gui.text(_x, _y, string.format("Pick P1: %s SA%d   then P2: %s SA%d", trial_display_names[trial.player], trial.player_sa or 1,
        trial_display_names[trial.dummy], trial.dummy_sa or 1), c_yellow)
    end
    return
  elseif trial_mode == "wrong_chars" then
    gui.text(_x, _y, string.format("Wrong setup: need P1 %s SA%d, P2 %s SA%d. Use Set Up Again in the Trials tab.",
      trial_display_names[trial.player], trial.player_sa or 1, trial_display_names[trial.dummy], trial.dummy_sa or 1), c_red)
    return
  end
  if attempt == nil then return end

  local _p = get_progress(trial.id)
  if trial_kind == "parry" then
    gui.text(_x, _y, string.format("Parries %d   Red %d   Blocks %d/%d   Cleared %d of %d tries",
      attempt.parries, attempt.red_parries, attempt.blocks, trial.allowed_blocks, _p.clears, _p.attempts), c_white)
  elseif trial_kind == "handicap" then
    local _life = trial.health_percent > 0 and string.format("%d%% life", trial.health_percent) or "no life"
    gui.text(_x, _y, string.format("You start with %s   CPU: %s   Cleared %d of %d tries", _life,
      (trial.cpu_difficulty or 7) >= 7 and "expert" or "hard", _p.clears, _p.attempts), c_white)
  else
    local _ref = combo_refs[trial.id]
    if trial_mode == "demo" then
      gui.text(_x, _y, "DEMO - watch the combo", c_yellow)
    else
      gui.text(_x, _y, string.format("Hits %d / %s   Cleared %d of %d tries", attempt.max_combo,
        _ref and tostring(_ref.hits) or "?", _p.clears, _p.attempts), c_white)
    end
  end
  _y = _y + 12
  if trial_mode == "result" then
    if marathon and marathon.finished then
      gui.text(_x, _y, string.format("MARATHON COMPLETE!  %d trials cleared with %d failed tries", marathon.cleared, marathon.fails), c_green)
      gui.text(_x, _y + 10, "Coin: play this trial again   Start: menu", c_grey)
    elseif attempt.passed then
      local _next_label = ""
      if marathon then
        local _i, _list = trials_position()
        if _list[_i + 1] then _next_label = "   Next up..." end
      end
      gui.text(_x, _y, "TRIAL COMPLETE!".._next_label, c_green)
    else
      gui.text(_x, _y, "FAILED: "..(attempt.failed_reason or ""), c_red)
    end
  end
  if trials_settings.parry_helper and trial_kind == "parry" and is_in_match
    and (trial_mode == "playing" or trial_mode == "settling" or trial_mode == "result") then
    draw_parry_helper()
  end
  gui.text(8, 214, "Coin: restart   Start: menu", c_grey)
end

-- ---------------------------------------------------------------- menu
function trials_menu_entries()
  trials_load()
  local function close_menu_and(_fn, _what)
    return function()
      is_menu_open = false
      menu_stack_clear()
      local _ok, _err = pcall(_fn)
      if not _ok then print("Trials error: "..tostring(_err)) end
    end
  end

  local _category = list_menu_item("Category", trials_settings, "category", trials_category_names)
  local _parry_number = integer_menu_item("Parry Trial", trials_settings, "parry_number", 1, math.max(1, #trials_data.parry), true, 1)
  _parry_number.is_disabled = function() return trials_settings.category ~= 1 end
  local _character = list_menu_item("Character", trials_settings, "character", trials_character_names)
  _character.is_disabled = function() return trials_settings.category ~= 2 end
  local _combo_number = integer_menu_item("Combo", trials_settings, "combo_number", 1, 5, true, 1)
  _combo_number.is_disabled = function() return trials_settings.category ~= 2 end
  local _handicap_number = integer_menu_item("Handicap Trial", trials_settings, "handicap_number", 1, math.max(1, #trials_data.handicap), true, 1)
  _handicap_number.is_disabled = function() return trials_settings.category ~= 3 end

  local _start = button_menu_item(function()
    local _t, _kind = trials_selected()
    if _t == nil then return "Start Trial" end
    local _p = get_progress(_t.id)
    return string.format("%s: %s%s", trials_settings.marathon and "Start Marathon" or "Start", trial_label(_t, _kind), (_p.clears > 0) and "  (cleared)" or "")
  end, close_menu_and(function() trials_start(false, true) end, "start trial"))
  _start.legend = function()
    local _t = trials_selected()
    return _t and (_t.description ~= "" and _t.description or _t.title) or ""
  end

  local _demo = button_menu_item("Watch Demo", close_menu_and(function() trials_start(true, true) end, "watch demo"))
  _demo.is_disabled = function() return trials_settings.category ~= 2 end
  _demo.legend = function() return "LP: Play the combo demo from the 360 version" end

  local _setup = button_menu_item("Set Up Again", close_menu_and(trials_setup_again, "set up again"))
  _setup.legend = function() return "LP: Pick the characters again and re-save the trial start" end

  local _stop = button_menu_item("Stop Trial", close_menu_and(trials_stop, "stop trial"))
  _stop.is_disabled = function() return not trials_is_active() end

  local _marathon = checkbox_menu_item("Marathon", trials_settings, "marathon")
  _marathon.legend = function() return "Yes: after clearing a trial, go straight to the next one in this category" end

  local _parry_helper = checkbox_menu_item("Parry Helper", trials_settings, "parry_helper")
  _parry_helper.legend = function() return "Yes: show the parry gauge for the parry you're inputting, above your character (parry trials only)" end

  local _show_solution = checkbox_menu_item("Show Solution", trials_settings, "show_solution", true)
  _show_solution.legend = function() return "Yes: show the parry inputs for each hit (forward, down, block) as arrows" end

  local _show_combo = checkbox_menu_item("Show Combo", trials_settings, "show_combo", true)
  _show_combo.legend = function() return "Yes: list the combo's moves like the 360 trial; they turn green as you land them" end

  local _show_inputs = checkbox_menu_item("Show Inputs", trials_settings, "show_inputs")
  _show_inputs.legend = function() return "Yes: show your input history (the training's input display) during trials" end

  local _demo_preview = checkbox_menu_item("Demo Preview", trials_settings, "demo_preview")
  _demo_preview.legend = function() return "Yes: play the demo each time you open a combo trial, before your first try" end

  local _hide_description = checkbox_menu_item("Hide Description", trials_settings, "hide_description")
  _hide_description.legend = function() return "Yes: don't show the trial's description on screen" end

  return { _category, _parry_number, _character, _combo_number, _handicap_number, _marathon, _parry_helper, _show_solution,
           _show_combo, _show_inputs, _demo_preview, _hide_description, _start, _demo, _setup, _stop }
end
