# Fightcade replay logger

Saves the inputs of a Fightcade replay while you watch it, and plays them back later in FBNeo
without Fightcade.

It's a standalone script, separate from the training script: load it on its own in the replay's FBNeo
window. It only reads the game, it never changes it.

## Saving a replay

1. Open the replay from Fightcade (View replay). Or, with the Fightcade app running, from PowerShell
   (the `.7,7100` at the end is needed; without it FBNeo starts with no game):
   `& "$HOME\Documents\Fightcade\emulator\fcade.exe" "fcade://stream/fbneo/sfiii3nr1/<replay id>.7,7100"`
   where `<replay id>` is the end of a `replay.fightcade.com/fbneo/sfiii3nr1/<replay id>` link.
2. In the replay's FBNeo window: **Game > Lua Scripting > New Lua Script Window**, Browse to
   `replay_logger.lua`, click **Run**. "REPLAY LOG" and a timer appear in the top left.
3. Let the replay play. Press **Alt+1** to stop (or just close FBNeo; everything logged so far is kept).

Logging starts from the moment you load the script, so load it at the start of the replay to get the
whole match. The replay plays at normal speed, so a match takes as long to log as to watch.

Each log is two files in `logs/`: `<game>_<date>_<time>.fs` (savestate at the first logged frame) and
`<game>_<date>_<time>.txt` (the inputs of every frame). The format is described at the top of
`replay_logger.lua`.

## Playing it back

1. Start FBNeo with the same game (for 3rd Strike, `sfiii3nr1`).
2. **Game > Lua Scripting > New Lua Script Window**, Browse to `replay_player.lua`, click **Run**.

It plays the most recent log. To play another one, write its name (without `.txt`) into
`logs/play.txt`. **Alt+1** restarts it. When it ends, both players are yours.

For 3rd Strike the log also stores a checksum of both players every second, and the player reports
if playback ever stops matching it ("DESYNC" on screen and a message in the Lua console).

## Taking over a logged replay

The **Takeover** tab of the training script in this repository can import a stretch of a log as a Match
Recording slot (**Import Replay Log**), so you can take over either side from any moment of the replay.
It reads the logs in this folder's `logs/`. See [docs/takeover.md](../docs/takeover.md#importing-a-whole-replay).
