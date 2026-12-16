-- src/ui/menu.lua
-- menu definitions: all tab widget definitions and main_menu construction

-- Lua only expands the last call in a list, so several item groups are merged into one table first
function menu_concat_items(...)
  local _out = {}
  for _, _group in ipairs({ ... }) do
    for _, _item in ipairs(_group) do table.insert(_out, _item) end
  end
  return _out
end

function create_main_menu()

  -- ── popup menu ────────────────────────────────────────────
  save_file_name = ""
  save_recording_slot_popup = make_menu(71, 61, 312, 122, -- screen size 383,223
  {
    textfield_menu_item("File Name", _G, "save_file_name", ""),
    button_menu_item("Save", save_recording_slot_to_file),
    button_menu_item("Cancel", function() menu_stack_pop(save_recording_slot_popup) end),
  })

  load_file_list = {}
  load_file_index = 1
  load_recording_slot_popup = make_menu(71, 61, 312, 122, -- screen size 383,223
  {
    list_menu_item("File", _G, "load_file_index", load_file_list),
    button_menu_item("Load", load_recording_slot_from_file),
    button_menu_item("Cancel", function() menu_stack_pop(load_recording_slot_popup) end),
  })

  save_profile_name = ""
  save_profile_popup = make_menu(71, 61, 312, 122, -- screen size 383,223
  {
    -- max_length 28 instead of the default 16: the "PROFILE_" prefix plus the
    -- longest character name ("CHUNLI"/"MAKOTO", 6 chars) plus "_" already
    -- takes 15, which would leave almost no room for an actual purpose suffix
    -- at the default length. Still comfortably fits this popup's 241px width
    -- at 4px/char. Only this field is extended, not the shared textfield default.
    textfield_menu_item("Profile Name", _G, "save_profile_name", "", 28),
    button_menu_item("Save", save_profile_to_file),
    button_menu_item("Cancel", function() menu_stack_pop(save_profile_popup) end),
  })

  load_profile_file_list = {}
  load_profile_file_index = 1
  load_profile_popup = make_menu(71, 61, 312, 122, -- screen size 383,223
  {
    list_menu_item("File", _G, "load_profile_file_index", load_profile_file_list),
    button_menu_item("Load", load_profile_from_file),
    button_menu_item("Clear", clear_profile_file),
    button_menu_item("Cancel", function() menu_stack_pop(load_profile_popup) end),
  })


  -- ── widget definitions ────────────────────────────────────────
  life_refill_delay_item = integer_menu_item("Life Refill Delay", training_settings, "life_refill_delay", 1, 100, false, 20)
  life_refill_delay_item.is_disabled = function()
    return training_settings.life_mode ~= 2
  end
  life_refill_delay_item.indent = true

  p1_stun_reset_value_gauge_item = gauge_menu_item("P1 Stun Reset Value", training_settings, "p1_stun_reset_value", 64, 0xFF0000FF)
  p2_stun_reset_value_gauge_item = gauge_menu_item("P2 Stun Reset Value", training_settings, "p2_stun_reset_value", 64, 0xFF0000FF)
  p1_stun_reset_value_gauge_item.unit = 1
  p2_stun_reset_value_gauge_item.unit = 1
  stun_reset_delay_item = integer_menu_item("Stun Reset Delay", training_settings, "stun_reset_delay", 1, 100, false, 20)
  p1_stun_reset_value_gauge_item.is_disabled = function()
    return training_settings.stun_mode ~= 3
  end
  p2_stun_reset_value_gauge_item.is_disabled = p1_stun_reset_value_gauge_item.is_disabled
  stun_reset_delay_item.is_disabled = p1_stun_reset_value_gauge_item.is_disabled
  p1_stun_reset_value_gauge_item.indent = true
  p2_stun_reset_value_gauge_item.indent = true
  stun_reset_delay_item.indent = true

  p1_meter_gauge_item = gauge_menu_item("P1 Meter", training_settings, "p1_meter", 2, 0x0000FFFF)
  p2_meter_gauge_item = gauge_menu_item("P2 Meter", training_settings, "p2_meter", 2, 0x0000FFFF)
  meter_refill_delay_item = integer_menu_item("Meter Refill Delay", training_settings, "meter_refill_delay", 1, 100, false, 20)

  p1_meter_gauge_item.is_disabled = function()
    return training_settings.meter_mode ~= 2
  end
  p2_meter_gauge_item.is_disabled = p1_meter_gauge_item.is_disabled
  meter_refill_delay_item.is_disabled = p1_meter_gauge_item.is_disabled
  p1_meter_gauge_item.indent = true
  p2_meter_gauge_item.indent = true
  meter_refill_delay_item.indent = true

  auto_crop_start_item = checkbox_menu_item("Auto Crop First Frames", training_settings, "auto_crop_recording_start")
  auto_crop_end_item = checkbox_menu_item("Auto Crop Last Frames", training_settings, "auto_crop_recording_end")
  slot_weight_item = integer_menu_item("Weight", nil, "weight", 0, 100, false, 1)
  counter_attack_delay_item = integer_menu_item("Counter-attack delay", nil, "delay", -40, 40, false, 0)
  counter_attack_random_deviation_item = integer_menu_item("Counter-attack max random deviation", nil, "random_deviation", -600, 600, false, 0, 1)

  parry_forward_on_item = checkbox_menu_item("Forward Parry Helper", training_settings, "special_training_parry_forward_on")
  parry_forward_on_item.is_disabled = function() return not training_settings.special_training_parry_on end
  parry_forward_on_item.indent = true
  parry_down_on_item = checkbox_menu_item("Down Parry Helper", training_settings, "special_training_parry_down_on")
  parry_down_on_item.is_disabled = parry_forward_on_item.is_disabled
  parry_down_on_item.indent = true
  parry_air_on_item = checkbox_menu_item("Air Parry Helper", training_settings, "special_training_parry_air_on")
  parry_air_on_item.is_disabled = parry_forward_on_item.is_disabled
  parry_air_on_item.indent = true
  parry_antiair_on_item = checkbox_menu_item("Anti-Air Parry Helper", training_settings, "special_training_parry_antiair_on")
  parry_antiair_on_item.is_disabled = parry_forward_on_item.is_disabled
  parry_antiair_on_item.indent = true

  parry_rhythm_sa_on_item = checkbox_menu_item("Parry Rhythm - SA", training_settings, "display_parry_rhythm_sa")
  parry_rhythm_sa_on_item.is_disabled = parry_forward_on_item.is_disabled
  parry_rhythm_sa_on_item.indent = true

  -- Parry Rhythm - SA is mutually exclusive with the 4 Parry Helpers as a
  -- group (the helpers aren't exclusive with each other): whichever one was
  -- JUST toggled on turns the other side off. Each wrapper checks its OWN
  -- item's new value (self.object[self.property_name]) rather than the other
  -- side's current state, since that state is stale at the moment this runs
  -- (e.g. if Parry Rhythm - SA was already on and a helper just got turned
  -- on, display_parry_rhythm_sa is still true here — checking it first would
  -- wrongly re-disable the helper that was just turned on instead of
  -- disabling Parry Rhythm - SA).
  local function parry_rhythm_sa_disable_helpers()
    training_settings.special_training_parry_forward_on = false
    training_settings.special_training_parry_down_on = false
    training_settings.special_training_parry_air_on = false
    training_settings.special_training_parry_antiair_on = false
    training_settings.special_training_parry_follow_character = true
  end
  local parry_rhythm_sa_orig_left = parry_rhythm_sa_on_item.left
  local parry_rhythm_sa_orig_right = parry_rhythm_sa_on_item.right
  parry_rhythm_sa_on_item.left = function(self) parry_rhythm_sa_orig_left(self) if training_settings.display_parry_rhythm_sa then parry_rhythm_sa_disable_helpers() end end
  parry_rhythm_sa_on_item.right = function(self) parry_rhythm_sa_orig_right(self) if training_settings.display_parry_rhythm_sa then parry_rhythm_sa_disable_helpers() end end

  for _, _item in ipairs({ parry_forward_on_item, parry_down_on_item, parry_air_on_item, parry_antiair_on_item }) do
    local _orig_left = _item.left
    local _orig_right = _item.right
    _item.left = function(self) _orig_left(self) if self.object[self.property_name] then training_settings.display_parry_rhythm_sa = false end end
    _item.right = function(self) _orig_right(self) if self.object[self.property_name] then training_settings.display_parry_rhythm_sa = false end end
  end

  charge_overcharge_on_item = checkbox_menu_item("Overcharge", training_settings, "special_training_charge_overcharge_on")
  charge_overcharge_on_item.is_disabled = function() return not training_settings.special_training_charge_on end
  charge_overcharge_on_item.indent = true

  tech_throw_display_item = checkbox_menu_item("Tech Throw", training_settings, "display_tech_throw")

  jump_apex_master_item = checkbox_menu_item("Air Down K", training_settings, "display_jump_apex_on")

  jump_apex_gauge_item = checkbox_menu_item("Gauge", training_settings, "display_jump_apex_gauge")
  jump_apex_gauge_item.is_disabled = function() return not training_settings.display_jump_apex_on end
  jump_apex_gauge_item.indent = true

  jump_apex_line_item = checkbox_menu_item("Line", training_settings, "display_jump_apex_lines")
  jump_apex_line_item.is_disabled = function() return not training_settings.display_jump_apex_on end
  jump_apex_line_item.indent = true

  input_720_display_item = checkbox_menu_item("720 Input", training_settings, "display_720_input_detection")

  juggle_display_item = checkbox_menu_item("Juggle", training_settings, "display_juggle")

  -- Special Training: one Yes/No per feature instead of the old single-choice
  -- Mode (Peter, 2026-12-06), so several can be on at once
  parry_on_item = checkbox_menu_item("Parry", training_settings, "special_training_parry_on")
  charge_on_item = checkbox_menu_item("Charge", training_settings, "special_training_charge_on")
  hyakuretsu_on_item = checkbox_menu_item("Hyakuretsu Kyaku (Chun Li)", training_settings, "special_training_hyakuretsu_on")
  denjin_on_item = checkbox_menu_item("Denjin Hadoken (Ryu)", training_settings, "special_training_denjin_on")

  -- One Follow Character per gauge (Peter, 2026-12-06), each under its own
  -- feature and grayed out while that feature is off
  local function make_follow_item(_property_name, _feature_is_on)
    local _item = checkbox_menu_item("Follow Character", training_settings, _property_name)
    _item.indent = true
    _item.is_disabled = function() return not _feature_is_on() end
    return _item
  end
  parry_follow_item = make_follow_item("special_training_parry_follow_character", function() return training_settings.special_training_parry_on end)
  charge_follow_item = make_follow_item("special_training_charge_follow_character", function() return training_settings.special_training_charge_on end)
  hyakuretsu_follow_item = make_follow_item("special_training_hyakuretsu_follow_character", function() return training_settings.special_training_hyakuretsu_on end)
  denjin_follow_item = make_follow_item("special_training_denjin_follow_character", function() return training_settings.special_training_denjin_on end)
  tech_throw_follow_item = make_follow_item("special_training_tech_throw_follow_character", function() return training_settings.display_tech_throw end)
  input_720_follow_item = make_follow_item("special_training_720_follow_character", function() return training_settings.display_720_input_detection end)

  hits_before_red_parry_item = integer_menu_item("Hits before Red Parry", training_settings, "red_parry_hit_count", 1, 20, true)
  hits_before_red_parry_item.is_disabled = function()
    return training_settings.blocking_style ~= 4
  end
  hits_before_red_parry_item.indent = true

  blocking_mode_item = list_menu_item("Blocking Mode", training_settings, "blocking_mode", blocking_mode)
  blocking_mode_item.is_disabled = function()
    return training_settings.blocking_style ~= 2
  end
  blocking_mode_item.indent = true
  -- Combo Only (2) and Frame Trap (4) are not available with the defense engine: cycling skips them
  do
    local _base_left, _base_right = blocking_mode_item.left, blocking_mode_item.right
    local function _supported(_v) return _v == 1 or _v == 3 end
    function blocking_mode_item:left()
      _base_left(self)
      if not _supported(self.object[self.property_name]) then _base_left(self) end
    end
    function blocking_mode_item:right()
      _base_right(self)
      if not _supported(self.object[self.property_name]) then _base_right(self) end
    end
  end

  blocking_guard_type_item = list_menu_item("Guard Type", training_settings, "blocking_guard_type", blocking_guard_type)
  blocking_guard_type_item.is_disabled = function()
    -- Stand Only / Crouch Only are not available with the defense engine (2026-11-20)
    return true
  end
  blocking_guard_type_item.indent = true

  frame_trap_hit_count_item = integer_menu_item("Frame Trap Hits", training_settings, "frame_trap_hit_count", 1, 5, true)
  frame_trap_hit_count_item.is_disabled = function()
    -- must match blocking_mode_item's own is_disabled (blocking_style ~= 2) too, or this
    -- stays visible as an "orphan" once blocking_mode was left at 4 ("Frame Trap") from a
    -- previous Block-style session and the style gets switched away (2026-10-11 Peter)
    -- Frame Trap is not available with the defense engine (2026-11-20)
    return true
  end
  frame_trap_hit_count_item.indent = true

  frame_trap_after_mode_item = list_menu_item("After N Hits", training_settings, "frame_trap_after_mode", frame_trap_after_mode)
  frame_trap_after_mode_item.is_disabled = function()
    return true
  end
  frame_trap_after_mode_item.indent = true

  display_p2_input_history_item = checkbox_menu_item("Display P2 Input History", training_settings, "display_p2_input_history")

  change_characters_item = button_menu_item("Select Characters", start_character_select_sequence)
  change_characters_item.is_disabled = function()
    -- not implemented for 4rd strike yet
    return rom_name ~= "sfiii3nr1"
  end

  p1_distances_reference_point_item = list_menu_item("P1 Distance Reference Point", training_settings, "p1_distances_reference_point", distance_display_reference_point)
  p1_distances_reference_point_item.is_disabled = function()
    return not training_settings.display_distances
  end
  p1_distances_reference_point_item.indent = true

  p2_distances_reference_point_item = list_menu_item("P2 Distance Reference Point", training_settings, "p2_distances_reference_point", distance_display_reference_point)
  p2_distances_reference_point_item.is_disabled = function()
    return not training_settings.display_distances
  end
  p2_distances_reference_point_item.indent = true
  mid_distance_height_item = integer_menu_item("Mid Distance Height", training_settings, "mid_distance_height", 0, 200, false, 10)
  mid_distance_height_item.is_disabled = function()
    return not training_settings.display_distances
  end
  mid_distance_height_item.indent = true

  -- ── main menu construction ─────────────────────────────────────
  -- Recording "Slot": the frame count is drawn by the item itself, so it follows the row when the tab scrolls
  recording_slot_item = list_menu_item("Slot", training_settings, "current_recording_slot", recording_slots_names)
  do
    local _orig_draw = recording_slot_item.draw
    recording_slot_item.draw = function(self, _x, _y, _selected)
      _orig_draw(self, _x, _y, _selected)
      if not training_settings.recording_mission_mode then
        local _t = string.format("%d frames", #recording_slots[training_settings.current_recording_slot].inputs)
        gui.text(_x + 73, _y, _t, text_disabled_color, text_default_border_color)
      end
    end
  end

  -- stays usable while Match Recording Mode is on (Peter, 2026-12-01)
  fast_forward_intro_item = checkbox_menu_item("Speed Up Game Intro", training_settings, "fast_forward_intro")

  -- Match items (Recording tab)
  -- A Match recording captures a whole match (both players, every frame) into a slot and
  -- replays it later. Bookmark analysis and Pattern Replay are not part of this tab.
  recording_mission_mode_item = checkbox_menu_item("Match Recording Mode", training_settings, "recording_mission_mode")

  mission_record_slot_item = list_menu_item("Record Match in Slot", training_settings, "current_mission_slot", mission_slot_names)
  mission_record_slot_item.is_disabled = function()
    return not training_settings.recording_mission_mode
  end
  mission_record_slot_item.indent = true

  replay_raw_mission_gate_item = checkbox_menu_item("Replay Match for Slot", training_settings, "mission_replay_on")
  replay_raw_mission_gate_item.is_disabled = function()
    return training_settings.recording_mission_mode
  end

  replay_slot_item = list_menu_item("Match Slot", training_settings, "current_replay_mission_slot", mission_recording_slots_names)
  replay_slot_item.is_disabled = function()
    return training_settings.recording_mission_mode or not training_settings.mission_replay_on
  end
  replay_slot_item.indent = true

  -- disable Replay Mission / Play Side when no non-empty replay slot is selected
  local function no_replay_slot_selected()
    if training_settings.current_replay_mission_slot == 1 then return true end
    local _slot = mission_slots[training_settings.current_replay_mission_slot - 1]
    return _slot == nil or _slot.name == "none"
  end

  mission_play_side_item = list_menu_item("Play Side", training_settings, "mission_play_side", mission_play_side_names)
  mission_play_side_item.is_disabled = function()
    return training_settings.recording_mission_mode or not training_settings.mission_replay_on or no_replay_slot_selected() or mission_slot_has_fixed_side()
  end
  mission_play_side_item.indent = true

  mission_clear_slot_item = list_menu_item("Clear Match Slot", training_settings, "current_clear_mission_slot", mission_recording_slots_names)
  mission_clear_slot_item.last_frame_validated = 0
  mission_clear_slot_item.validate = function(self)
    if training_settings.current_clear_mission_slot ~= 1 then
      clear_mission_slot()
      training_settings.current_clear_mission_slot = 1
      self.last_frame_validated = frame_number
    end
  end
  mission_clear_slot_item.legend = function() return "LP: Validate | MP: Reset to default" end
  do
    local _orig_draw = mission_clear_slot_item.draw
    mission_clear_slot_item.draw = function(self, _x, _y, _selected)
      if _selected and self.last_frame_validated > 0 then
        if frame_number < self.last_frame_validated then self.last_frame_validated = 0 end
        if frame_number - self.last_frame_validated < 5 then
          gui.text(_x, _y, "< Clear Match Slot : "..mission_recording_slots_names[training_settings.current_clear_mission_slot].." >", 0xFFFF00FF, text_default_border_color)
          return
        end
      end
      _orig_draw(self, _x, _y, _selected)
    end
  end

  mission_clear_all_item = checkbox_menu_item("Clear All Match Slots", training_settings, "clear_all_raw_slots_on")
  mission_clear_all_item.validate = function(self)
    if training_settings.clear_all_raw_slots_on then
      clear_all_mission_slots()
    end
  end
  mission_clear_all_item.legend = function() return "LP: Clear All" end

  main_menu = make_multitab_menu(
    23, 15, 360, 195, -- screen size 383,223
    {
      {
        name = "Dummy",
        entries = {
          list_menu_item("Pose", training_settings, "pose", pose),
          list_menu_item("Blocking Style", training_settings, "blocking_style", blocking_style),
          blocking_mode_item,
          blocking_guard_type_item,
          frame_trap_hit_count_item,
          frame_trap_after_mode_item,
          hits_before_red_parry_item,
          checkbox_menu_item("Tech Throws", training_settings, "tech_throws_on"),
          list_menu_item("Counter-Attack Move", training_settings, "counter_attack_stick", stick_gesture_display),
          list_menu_item("Counter-Attack Action", training_settings, "counter_attack_button", button_gesture_display),
          checkbox_menu_item("Fast Wake Up", training_settings, "fast_wakeup_on"),
        }
      },
      {
        name = "Recording",
        entries = {
          auto_crop_start_item,
          auto_crop_end_item,
          list_menu_item("Replay Mode", training_settings, "replay_mode", slot_replay_mode),
          recording_slot_item,
          slot_weight_item,
          counter_attack_delay_item,
          counter_attack_random_deviation_item,
          (function()
            local _item = list_menu_item("Clear Slot", training_settings, "current_clear_recording_slot", recording_slots_names_with_none)
            _item.last_frame_validated = 0
            _item.validate = function(self)
              if training_settings.current_clear_recording_slot ~= 1 then
                clear_slot()
                self.last_frame_validated = frame_number
              end
            end
            _item.legend = function() return "LP: Validate" end
            local _orig_draw = _item.draw
            _item.draw = function(self, _x, _y, _selected)
              if _selected and self.last_frame_validated > 0 then
                if frame_number < self.last_frame_validated then self.last_frame_validated = 0 end
                if frame_number - self.last_frame_validated < 5 then
                  gui.text(_x, _y, "< Clear Slot : deleted >", 0xFFFF00FF, text_default_border_color)
                  return
                end
              end
              _orig_draw(self, _x, _y, _selected)
            end
            return _item
          end)(),
          (function()
            local _item = checkbox_menu_item("Clear All Slots", training_settings, "clear_all_recording_slots_on")
            _item.validate = function(self)
              if training_settings.clear_all_recording_slots_on then
                clear_all_slots()
              end
            end
            _item.legend = function() return "LP: Clear All" end
            return _item
          end)(),
          (function()
            local _item = checkbox_menu_item("Save Slot To File", training_settings, "save_slot_to_file_on")
            _item.validate = function(self)
              if training_settings.save_slot_to_file_on then
                open_save_popup()
              end
            end
            _item.legend = function() return "LP: Open" end
            return _item
          end)(),
          (function()
            local _item = checkbox_menu_item("Load Slot From File", training_settings, "load_slot_from_file_on")
            _item.validate = function(self)
              if training_settings.load_slot_from_file_on then
                open_load_popup()
              end
            end
            _item.legend = function() return "LP: Open" end
            return _item
          end)(),
          recording_mission_mode_item,
          mission_record_slot_item,
          replay_raw_mission_gate_item,
          replay_slot_item,
          mission_play_side_item,
          mission_clear_slot_item,
          mission_clear_all_item,
        }
      },
      {
        name = "Display",
        entries = {
          checkbox_menu_item("Display Controllers", training_settings, "display_input"),
          checkbox_menu_item("Display Gauges Numbers", training_settings, "display_gauges"),
          checkbox_menu_item("Display P1 Input History", training_settings, "display_p1_input_history"),
          display_p2_input_history_item,
          checkbox_menu_item("Display Damage Info", training_settings, "display_attack_data"),
          checkbox_menu_item("Display Frame Advantage", training_settings, "display_frame_advantage"),
          checkbox_menu_item("Display Frame Table", training_settings, "display_frame_table"),
          (function()
            local _item = checkbox_menu_item("Parry SA Only", training_settings, "frame_table_sa_only")
            _item.is_disabled = function() return not training_settings.display_frame_table end
            _item.indent = true
            return _item
          end)(),
          checkbox_menu_item("Display Hitboxes", training_settings, "display_hitboxes"),
          checkbox_menu_item("Display Distances", training_settings, "display_distances"),
          mid_distance_height_item,
          p1_distances_reference_point_item,
          p2_distances_reference_point_item,
        }
      },
      {
        name = "Rules",
        entries = {
          change_characters_item,
          checkbox_menu_item("Infinite Time", training_settings, "infinite_time"),
          list_menu_item("Life Refill Mode", training_settings, "life_mode", life_mode),
          life_refill_delay_item,
          list_menu_item("Stun Mode", training_settings, "stun_mode", stun_mode),
          p1_stun_reset_value_gauge_item,
          p2_stun_reset_value_gauge_item,
          stun_reset_delay_item,
          list_menu_item("Meter Refill Mode", training_settings, "meter_mode", meter_mode),
          p1_meter_gauge_item,
          p2_meter_gauge_item,
          meter_refill_delay_item,
          checkbox_menu_item("Infinite Super Art Time", training_settings, "infinite_sa_time"),
          integer_menu_item("Music Volume", training_settings, "music_volume", 0, 10, false, 10),
          fast_forward_intro_item,
          list_menu_item("Ping Delay", training_settings, "ping_delay", ping_delay_names),
          (function()
            local _item = button_menu_item("Save Profile", open_save_profile_popup)
            _item.legend = function() return "LP: Validate | Saves Dummy+Rules settings and this character's recording slots" end
            return _item
          end)(),
          (function()
            -- single entry point for the popup below, which already offers
            -- both Load and Clear on the same file list (2026-10-19 Peter:
            -- a separate top-level "Clear Profile" button opening the exact
            -- same popup was redundant once that popup had its own Clear)
            local _item = button_menu_item("Manage Profiles", open_load_profile_popup)
            _item.legend = function() return "LP: Validate | Load or clear the selected saved profile" end
            return _item
          end)(),
          (function()
            -- Yes/No is checkbox_menu_item's own default labels (no override
            -- needed); validate only runs on LP (not on toggling Yes/No with
            -- left/right), matching Clear All Slots/Raw Slots/Bookmark Slot's
            -- existing arm-then-execute split
            local _item = checkbox_menu_item("Clear All Profiles", training_settings, "clear_all_profiles_on")
            _item.validate = function(self)
              if training_settings.clear_all_profiles_on then
                clear_all_profiles()
              end
            end
            _item.legend = function() return "LP: Clear All" end
            return _item
          end)(),
        }
      },
      {
        name = "Special Training",
        entries = {
          unpack(menu_concat_items(
            { parry_on_item, parry_follow_item, parry_forward_on_item, parry_down_on_item, parry_air_on_item, parry_antiair_on_item, parry_rhythm_sa_on_item },
            { charge_on_item, charge_follow_item, charge_overcharge_on_item },
            { hyakuretsu_on_item, hyakuretsu_follow_item, denjin_on_item, denjin_follow_item, juggle_display_item, tech_throw_display_item, tech_throw_follow_item, input_720_display_item, input_720_follow_item },
            { jump_apex_master_item, jump_apex_gauge_item, jump_apex_line_item }
          )),
        }
      },
      -- optional tab: only when src/control/takeover.lua is there
      takeover_menu_entries and { name = "Takeover", entries = takeover_menu_entries() } or nil,
    },
    function ()
      save_training_data()
    end,
    function(_menu)
      -- Special Training tab: feature descriptions. All hide as soon as the
      -- cursor leaves the row they belong to (Peter, 2026-11-30
      -- CENTER-HELP-FOLLOWUP), same rule as every other explanation on this
      -- tab. Each one is keyed by its own toggle's item identity and shows
      -- only while that feature is on (the old single-choice Mode row is
      -- gone, Peter 2026-12-06).
      local _st_current_entry = not _menu.is_main_menu_selected and _menu.main_menu_selected_index == 5
        and _menu.content[_menu.main_menu_selected_index].entries[_menu.sub_menu_selected_index] or nil

      if _st_current_entry == parry_on_item and training_settings.special_training_parry_on then
        local _dx = _menu.left + 160
        local _dy = _menu.top + 23
        local _c = text_disabled_color
        local _b = text_default_border_color
        local _miss_c = 0xE70000FF
        local _success_c = 0x10FB00FF

        gui.text(_dx, _dy, "+N", _miss_c, _b)
        gui.text(_dx + get_text_width("+N"), _dy, ": Pressed N frames late, need to be faster", _c, _b)

        gui.text(_dx, _dy + 10, "-N", _miss_c, _b)
        gui.text(_dx + get_text_width("-N"), _dy + 10, ": Pressed N frames early, need to be slower", _c, _b)

        gui.text(_dx, _dy + 20, "Success ", _c, _b)
        gui.text(_dx + get_text_width("Success "), _dy + 20, "-#", _success_c, _b)
        gui.text(_dx + get_text_width("Success -#"), _dy + 20, ": frames into window", _c, _b)
        gui.text(_dx, _dy + 30, "(closer to 0 is better)", _c, _b)
      end

      -- Parry Rhythm - SA: split out from the Parry block above; it has its
      -- own Yes/No and its own explanatory content, keyed by its own item
      -- identity (the row is only usable while Parry is on, since its
      -- is_disabled already enforces that).
      if _st_current_entry == parry_rhythm_sa_on_item and training_settings.display_parry_rhythm_sa then
        local _dx = _menu.left + 160
        local _dy = _menu.top + 23
        local _c = text_disabled_color
        local _b = text_default_border_color
        local _miss_c = 0xE70000FF
        local _success_c = 0x10FB00FF

        gui.text(_dx, _dy, "Goal: 17F between two forward taps", _c, _b)

        gui.text(_dx, _dy + 10, "+N", _miss_c, _b)
        gui.text(_dx + get_text_width("+N"), _dy + 10, ": Gap N frames too long, be faster", _c, _b)

        gui.text(_dx, _dy + 20, "-N", _miss_c, _b)
        gui.text(_dx + get_text_width("-N"), _dy + 20, ": Gap N frames too short, be slower", _c, _b)

        gui.text(_dx, _dy + 30, "0", _success_c, _b)
        gui.text(_dx + get_text_width("0"), _dy + 30, ": Perfect", _c, _b)
      end

      -- Tech Throw and Juggle legends, moved back here from the Display tab
      if _st_current_entry == tech_throw_display_item and training_settings.display_tech_throw then
        local _dx = _menu.left + 160
        local _dy = _menu.top + 23
        gui.text(_dx, _dy,      "Green bar: 5F tech window (press LP+LK)", text_disabled_color, text_default_border_color)
        gui.text(_dx, _dy + 10, "Orange bar: fwd/down parry validity", text_disabled_color, text_default_border_color)
        gui.text(_dx, _dy + 20, "Parry active = can't tech throw", text_disabled_color, text_default_border_color)
      end

      if _st_current_entry == juggle_display_item and training_settings.display_juggle then
        local _dx = _menu.left + 160
        local _dy = _menu.top + 23
        gui.text(_dx, _dy,      "Gauge: remaining air hitstun", text_disabled_color, text_default_border_color)
        gui.text(_dx, _dy + 10, "Ticks: initial frames by juggle count", text_disabled_color, text_default_border_color)
        gui.text(_dx, _dy + 20, "1->121  2->101  3->81  4->61", text_disabled_color, text_default_border_color)
        gui.text(_dx, _dy + 30, "5->41   6->21   7->11  8->5", text_disabled_color, text_default_border_color)
        gui.text(_dx, _dy + 40, "9->2    10+->1", text_disabled_color, text_default_border_color)
      end

      -- Recording tab: explanations of the crop and counter-attack timing rows, drawn like the Special Training
      -- ones above (same corner, same colours, only while the cursor is on the row). Lines stay short, the free
      -- space to the right of the row labels is narrow.
      local _rec_entry = not _menu.is_main_menu_selected and _menu.main_menu_selected_index == 2
        and _menu.content[_menu.main_menu_selected_index].entries[_menu.sub_menu_selected_index] or nil
      local _rec_help = nil
      if _rec_entry == auto_crop_start_item then
        _rec_help = {
          "Removes the empty frames at the",
          "start when you stop recording,",
          "so the replay starts with your",
          "first input.",
        }
      elseif _rec_entry == auto_crop_end_item then
        _rec_help = {
          "Removes the frames after your",
          "character went back to idle for",
          "the last time. Nothing is removed",
          "if you pressed something after",
          "that point.",
        }
      elseif _rec_entry == counter_attack_delay_item then
        _rec_help = {
          "Moves the start of the replay in",
          "frames (60 = 1 second). Only for",
          "Counter-Attack Action: Recording.",
          "Negative: earlier. Positive: later.",
          "Each slot keeps its own value.",
        }
      elseif _rec_entry == counter_attack_random_deviation_item then
        _rec_help = {
          "Random shift added to the delay",
          "each time. Positive: 0 to N later.",
          "Negative: 0 to N earlier.",
          "0: no random shift.",
          "Each slot keeps its own value.",
        }
      end
      if _rec_help then
        for _i, _line in ipairs(_rec_help) do
          gui.text(_menu.left + 160, _menu.top + 23 + (_i - 1) * 10, _line, text_disabled_color, text_default_border_color)
        end
      end

      -- Dummy tab: Blocking Mode explanation in the right-side blank space,
      -- only while the Blocking Mode entry (index 3) is selected, on the
      -- menu's top help line (Peter, 2026-11-30 CENTER-HELP-FOLLOWUP: moved
      -- off its own row position to the same shared top line as every other
      -- audited explanation; the selected-row condition itself is unchanged)
      if not _menu.is_main_menu_selected and _menu.main_menu_selected_index == 1 and _menu.sub_menu_selected_index == 3 then
        local _dx = _menu.left + 160
        local _dy = _menu.top + 23
        local _c = text_disabled_color
        local _b = text_default_border_color
        gui.text(_dx, _dy,      "Always and Random only.", _c, _b)
        gui.text(_dx, _dy + 10, "Combo Only and Frame Trap are not", _c, _b)
        gui.text(_dx, _dy + 20, "available with the defense engine.", _c, _b)
      end

      -- Display tab: color legends in the right-side blank space, on the
      -- menu's top help line (Peter, 2026-11-30 CENTER-HELP: the Tech Throw
      -- legend sat too low anchored to its own row; all toggle-associated
      -- legends on this tab now share one fixed top-line position instead of
      -- each tracking its own row -- this is a FIXED SCREEN y, so it still
      -- lines up at the top of the visible rows even when the tab is
      -- scrolled), only while the corresponding entry is selected and its
      -- display is turned on
      if not _menu.is_main_menu_selected and _menu.main_menu_selected_index == 3 then
        local _legend_x = _menu.left + 160
        local _legend_y = _menu.top + 23
        if _menu.sub_menu_selected_index == 7 and training_settings.display_frame_table then
          -- shown only on the "Display Frame Table" row itself (8); 2026-11-30
          -- CENTER-HELP-FOLLOWUP: previously also showed on row 9 ("Parry SA
          -- Only"), an unrelated toggle that happened to sit directly below
          frame_table_legend_display(_legend_x, _legend_y)
        elseif _menu.sub_menu_selected_index == 9 and training_settings.display_hitboxes then
          hitbox_legend_display(_legend_x, _legend_y)
        end
      end
    end
  )

  -- post-processing: dynamic disable logic

  -- Entries that stay usable while Match Recording Mode is on: the Match entries of the
  -- Recording tab (they keep their own is_disabled rules) and Speed Up Game Intro.
  local _raw_mission_entries = {}
  for _, _e in ipairs({ recording_mission_mode_item, mission_record_slot_item, replay_raw_mission_gate_item,
                        replay_slot_item, mission_play_side_item,
                        mission_clear_slot_item, mission_clear_all_item, fast_forward_intro_item }) do
    _raw_mission_entries[_e] = true
  end

  local function _disable_while(_entry, _flag_fn)
    local _orig = _entry.is_disabled
    if _orig then
      _entry.is_disabled = function() return _flag_fn() or _orig() end
    else
      _entry.is_disabled = _flag_fn
    end
  end

  -- Gray out Dummy (1), Recording (2), Rules (4) and Special Training (5), except the
  -- entries above, while recording_mission_mode is ON
  for _, _tab_index in ipairs({1, 2, 4, 5}) do
    for _, _entry in ipairs(main_menu.content[_tab_index].entries) do
      if not _raw_mission_entries[_entry] then
        _disable_while(_entry, function() return training_settings.recording_mission_mode end)
      end
    end
  end

  -- Gray out Dummy (1) while mission_replay_on is ON
  for _, _entry in ipairs(main_menu.content[1].entries) do
    _disable_while(_entry, function() return training_settings.mission_replay_on end)
  end

  -- ── debug tab (added only when developer_mode is enabled) ────────────────────────
  debug_move_menu_item = map_menu_item("Debug Move", debug_settings, "debug_move", frame_data, nil)
  if developer_mode then
    local _debug_settings_menu = {
      name = "Debug",
      entries = {
        checkbox_menu_item("Show Predicted Hitboxes", debug_settings, "show_predicted_hitbox"),
        checkbox_menu_item("Record Frame Data", debug_settings, "record_framedata"),
        checkbox_menu_item("Record Idle Frame Data", debug_settings, "record_idle_framedata"),
        checkbox_menu_item("Record Wake-Up Data", debug_settings, "record_wakeupdata"),
        button_menu_item("Save Frame Data", save_frame_data),
        map_menu_item("Debug Character", debug_settings, "debug_character", _G, "frame_data"),
        debug_move_menu_item
      }
    }
    table.insert(main_menu.content, _debug_settings_menu)
  end

  return main_menu
end
