# Takeover

Play back a recorded match and take over one side at any moment, while the other side keeps playing
exactly what was recorded. Retry from the same moment as often as you like.

> **Work in progress.** Taking over by pressing a button and **Save My Take** from the menu haven't been
> tested in FBNeo yet (only through the developer hooks below).

The recordings are Match Recording slots (see [Recording](recording.md#match-recording)): cut a segment
from any Fightcade replay with **Alt+5** and it can be taken over here.

## Step by Step

1. Record a segment of a Fightcade replay into a Match Recording slot (Alt+5 to start and stop).
2. Back in practice mode, open the menu (**Start**) and go to the **Takeover** tab.
3. Pick the **Slot** and the side you want to play in **You Play** (P1 or P2).
4. Optional: **Start From Frame** skips into the recording (60 frames = 1 second). **Take Over At Frame**
   hands you control at that frame; leave it at 0 to take over whenever you press anything.
5. **Start Takeover**. The recording plays; press any direction or button to take over your side.
6. **Coin** goes back to the moment you took over, with a second of the recording before it, so you can
   try the same situation again. Opening and closing the menu does the same.
7. **Stop Takeover** in the tab ends it.

## Saving Your Take

When you're happy with a try, open the menu and choose **Save My Take**. Your latest try is saved as a new
Match Recording slot (the slot in **Save Take To**, by default the first empty one): the recording up to
the moment you took over, then your inputs and the opponent's from there on, up to where you stopped or
the recording ended.

A saved take is a normal Match Recording slot, so you can:

- take it over again (in this tab) and improve on it, take after take;
- play it back with **Replay Match for Slot** in the Recording tab.

Saving into a slot that is already used replaces it; the legend says so.

While you are in control, the screen compares your life and your opponent's with the original match at
the same frame, so you can see whether you did better than the player in the replay.

## Option Reference

| Option | Description |
|--------|-------------|
| Slot | The Match Recording slot to play. |
| You Play | The side you take over (P1 or P2). The other side plays its recording. |
| Start From Frame | Where playback starts, in frames into the recording. |
| Take Over At Frame | 0: take over when you press anything. Otherwise: you are handed control at this frame. |
| Start Takeover | Plays the slot. |
| Stop Takeover | Ends the takeover. |
| Save Take To | The slot your take is saved to (default: the first empty slot). |
| Save My Take | Saves your latest try (see above). |

## Notes

- Training features that change the game are off during a takeover, so the match plays out as it was
  recorded: life and meter refill, Infinite Time, the dummy's pose, blocking, counter attacks, tech throws
  and fast wake-up, the character swap and the automatic character select. Coin belongs to the takeover,
  so it doesn't start or play the dummy recorder, and Replay Match is skipped.
- If playback ever leaves the recording (the players' positions differ from what was recorded while both
  sides still play it), a red line says from which frame.
- The Takeover tab lives in `src/control/takeover.lua` and is optional: without that file the script
  runs as before, without the tab.
- Developer hook: a file `saved/takeover_save` holding a slot number saves the current take there.
- Developer hook: a file `saved/takeover_open` holding `slot side start_frame take_at` (for example
  `1 1 0 600`) starts that takeover two seconds after the script loads, without the menu.
