-- Parry trial solutions, one entry per hit: forward / down / air / block (? = not found).
-- Worked out by the solver in src/control/trials.lua (saved/trials/solve_all).
return {
  parry_1 = { "forward", frames = { 435 }, holds = { 0 } },
  parry_2 = { "forward", "forward", frames = { 485, 502 }, holds = { 0, 0 } },
  parry_3 = { "forward", "forward", "forward", frames = { 206, 224, 242 }, holds = { 0, 0, 0 } },
  parry_4 = { "forward", "forward", "forward", "forward", frames = { 350, 368, 386, 404 }, holds = { 0, 0, 0, 0 } },
  parry_5 = { "forward", "forward", "forward", "forward", "forward", frames = { 472, 489, 506, 523, 540 }, holds = { 0, 0, 0, 0, 0 } },
  parry_6 = { "forward", "forward", "forward", "forward", "forward", "forward", frames = { 225, 292, 325, 342, 384, 401 }, holds = { 0, 0, 0, 0, 0, 0 } },
  parry_7 = { "forward", "forward", "forward", "forward", "forward", "forward", "forward", "forward", "forward", "forward", "forward", "forward", frames = { 405, 413, -1, 425, 433, 441, 449, 457, 465, 473, 481, 489 }, holds = { 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 } },
  parry_8 = { "block", "forward", frames = { 405, 418 }, holds = { 415, 0 } },
  parry_9 = { "block", "forward", "forward", "down", "forward", frames = { 330, 373, 401, 430, 463 }, holds = { 371, 0, 0, 0, 0 } },   -- verified on the 360 version (solved there with tools/verify_360_parry.py, timing from a 360 clear video)
  parry_10 = { "forward", "forward", "forward", "forward", "forward", "forward", "forward", "forward", "forward", "forward", "forward", "forward", "forward", "forward", "forward", frames = { 402, 471, 489, 507, 527, 545, 563, 594, 612, 630, 648, 668, 686, 704, 745 }, holds = { 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 } },
}
