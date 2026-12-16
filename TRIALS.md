# Trials tab (3rd Strike Online Edition trials)

The Trials tab brings the Trial Mode of *Street Fighter III: 3rd Strike Online Edition*
(Xbox 360) to `sfiii3nr1` in FBNeo, inside `sf33rd_training.lua`.

| Category | Trials | How it works |
|---|---|---|
| Parry | 10 | The dummy plays the 360 trial recording; parry it. Trials 8 and 9 let you block the first hit (8 needs a red parry). |
| Combo | 95 (5 per character) | The 360 demo of the combo plays first, which also teaches the script the target hit count. Then do the combo yourself. |
| Handicap | 5 | A one-round fight against the game's CPU on hard or expert, starting with reduced life (75% down to none). Knock the CPU out to clear it. |

## Using it
1. Run `sf33rd_training.lua` as usual and start a match.
2. Open the menu (Start) and go to the **Trials** tab. Pick a category, trial (and character for combos), then **Start**.
3. The first time a trial is opened, the characters and Super Arts are picked automatically and the
   start of the round is saved to `saved/trials/`. After that the trial loads instantly.
4. Set **Marathon** to Yes to go straight to the next trial after each clear (Parry 1 to 10, every
   character's combos in order, or Handicap 1 to 5). A failed attempt retries the same trial; the bar at the top shows
   the run so far, and a summary appears at the end of the category.
5. **Parry Helper** shows Juilin's parry gauge for the parry you're inputting, above your character
   (off by default). **Show Solution** shows the parry inputs for each hit of a parry trial as arrows
   (forward, down, back = block), lighting up as you go (on by default). **Hide Description** hides the
   trial's description on screen (off by default).
   **Show Combo** lists a combo trial's moves the way the 360 version stores them (e.g. `d+MK`,
   `xx qcb+LK`, `, dp+HP`: "xx" = cancel, "," = link); moves turn green as you land them, a wrong one
   turns red (on by default). **Show Inputs** turns on the training's input history display during trials.
   **Demo Preview** plays the demo every time you open a combo trial (the first time always does).
   A combo has to use the demo's moves in the demo's order, not only reach its hit count.

   The solutions ship in `data/sfiii3nr1/parry_solutions.lua`, so nothing is worked out at run time.
   They were found by the solver in `src/control/trials.lua`: the trial is played with P1 parrying,
   rewinding whenever a hit connects to try forward, then down, at timings counted in frames the game
   actually ran (inputs are not read during a super freeze, so e.g. Dudley's Super 1 in Parry 6 has to
   be parried just before the flash). Allowed blocks are held only from a few frames before the hit.
   To regenerate the file, create an empty `saved/trials/solve_all` (or list trial ids in it, one per
   line) and load the script; it solves them behind the loading screen and rewrites the data file.
   A parry trial missing from that file is still solved the first time it is opened.
6. **Coin** restarts an attempt. **Watch Demo** replays a combo demo. **Set Up Again** redoes the character select.
   **Stop Trial** gives the game back to the normal training features.

Recordings are played frame for frame from the first frame of the round where players can move,
which is where the 360 recordings start, so the timing matches the original.
While a trial runs, the dummy features (pose, blocking, counter-attack, tech throws, fast wake-up), the
character swap and the life/meter rules are off. Coin belongs to the trial, so it doesn't start or play the
dummy recorder, and Replay Match is skipped.
Juilin's *Special Training > Parry* gauge is hidden during trials; turn on **Parry Helper** in the Trials tab
for a parry gauge during parry trials.

## Trial data
- `data/sfiii3nr1/trials_3soe.lua`: the trials' setups, demo recordings and combo notation. It holds no
  game text.
- `data/sfiii3nr1/trials_descriptions.lua`: the description shown for each trial, written for this script.
- `data/sfiii3nr1/trials_demo_fixes.lua`: FBNeo-only changes to a few demos (see below).

`trials_3soe.lua` was generated from the 360 game's `replays/` folder and a dump of its executable by
`convert_3soe_trials.py`. That converter, the dump tool and the replay format notes are kept outside this
repo, with the other development tools.

## How the 360 version starts a trial
From the trial code in the 360 executable (addresses are in the dumped `default.xex` image):

1. `0x822E99C0` loads `replays/<name>.replay` into the replay buffer (29768 bytes) and
   `<name>.replay.state` (a 16-bit entry number N) into the trial object.
2. Session start (`0x82378908`) applies each player's button config from the replay header and
   points both players' read pointers at entry 0 of their recordings.
3. Every game tick (`0x8234A018` -> `0x8234AA58` -> `0x82378E50`) the reader (`0x82379380`) loads
   the next entry when the current one has run out - moving the pointer past it right away - and
   outputs that entry's buttons, translated through the player's button config.
4. The trial loader (`0x822E9750`) runs game ticks until the active player's pointer reaches entry N,
   i.e. right after entry N-1 was loaded, then hands control to the player:
   **start frame = frames of entries 0..N-2, plus 1**. The dummy's recording keeps playing from there.

The Trials tab does the same: it loads the setup, plays the recordings from the first frame with
control up to that start frame, saves the trial start there, and continues playback from it.

## Opening a trial without the menu
Put a trial id (e.g. `combo_gouki_1`, `parry_9`) in a file `saved/trials/open_trial` and load the script:
it opens that trial straight away and removes the file.

## Combo trials start at the round start
On the 360, combo trials don't use the replay at all (both players' replay modes stay 0): the trial
starts from the round start with both players idle, and the recording is only the demo. So combo
trials have `start_frame = 0`; only parry trials fast-forward to the 360's handoff point.

## Handicap trials
Category **Handicap**: a real one-round fight against the game's own CPU, set up from the 360 version's
handicap table (5 entries in its executable: player, CPU, stage, difficulty, health level). On the arcade game:

- P2 is handed to the CPU by writing 0 to its "human" flag, byte +0x003 of P2's player structure
  (`0x02069107`). Found by comparing a 1-player arcade game with a 2-player versus match.
- The CPU difficulty is written into the three copies the game reads during a match, `0x0206AC01`,
  `0x0206AC31` and `0x0206AC63`, numbered 0-7 like the service menu's 1-8. The 360 uses 6 for "hard"
  and 7 for "expert".
- P1's life (out of 160) is set when the round starts: 75%, 50%, 25%, 12%, and 0 for Trial 5's "no
  life" (as on the 360: Akuma can fight, and the first hit taken knocks him out).
- Super Arts as on the 360: player I, CPU II. The round timer runs (the other trials freeze it).

Knock the CPU out to clear the trial; being knocked out or a time over fails it. Stop Trial (or switching
to a parry or combo trial) hands P2 back to the player and puts the difficulty back.

## FBNeo demo fixes
The 360 demos play as recorded, except the trials in `data/sfiii3nr1/trials_demo_fixes.lua`, which
replaces fields of a trial for FBNeo. Each was matched frame by frame to VesperArcade's 360 trial videos:

- **Alex 5**: Ken starts at the right wall (`corner`, `corner_gap`), down-back is held from the start for
  the charge, and the crouching HP is kara-cancelled 1 frame later into EX Slash Elbow, linked into
  Boomerang Raid (6 hits). The arcade crouching HP can't be cancelled later, and the recorded link misses.
- **Twelve 5**: the recording is unchanged; the meter refill stops before X.C.O.P.Y. (`refill_until`),
  because topping up the gauge while the copy is active ends it. 4 hits, as in the video.
- **Oro 5**: the last f+MP, HK come 5 frames earlier (the f+MP whiffs under Ryu at the recorded time).

Other fields a fix can set: `combo_leeway` (frames a hit may land after the game's combo counter drops
and still count as the same combo; unused for now) and `p1` (replacement inputs, same format as
`trials_3soe.lua`).

## Checking every demo
`saved/trials/check_demos` (first line a frame offset, usually `0`; optional trial ids, one per line; a
`realtime` line plays at normal speed instead of turbo) plays the combo demos and writes
`saved/trials/demo_check_<offset>.txt`. It starts 6 seconds after the script loads: P1's inputs are not
taken in the first frames. With `saved/trials/demo_variants.lua` (`return { { id =, name =, p1 =,
trace = {from, to}, shots = {from, to, step}, corner =, corner_gap =, combo_leeway =, refill_until = } }`)
it plays those variants instead and logs their presses, hits and a frame trace; `shots` saves the screen
to `saved/trials/shots/<frame>.gd`. The dev folder's `fbneo/demo_variants.py` and `fbneo/gd_sheet.py` build
variant files and contact sheets.

## Checking solutions on the 360 version
`verify_360_parry.py` (kept with the dev tools, outside this repo) plays a parry trial's solution in the 360
version, frame-exact and in step with the dummy, to check it.

Checked 2026-12-15: parries 1–9 clear on the 360. Parry 10's parries all work; the 360 trial also wants
the punish combo afterwards, which the Trials tab doesn't check.
