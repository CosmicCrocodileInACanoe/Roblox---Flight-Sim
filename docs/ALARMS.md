# Cockpit alarms

The alarms work like a real airliner's aural alerts. This page says what each one means,
how to silence the ones you can, and how to switch on the original alarm sounds in
`assets/audio/`.

## What you hear, and when

| Sound | When | Can you silence it? |
| --- | --- | --- |
| Stick shaker (a loud rattle of the control column) | A few degrees before the stall, and while stalled. This is the stall warning, as on a real airliner | No: lower the nose and add power |
| Stall "cricket" + "Stall. Stall." | Once the wing has actually stalled | No |
| Master warning (repetitive chime) | A part fails or breaks off | Yes, press **6** (like pushing the flashing MASTER WARNING light). A new failure starts it again |
| Fire bell | An engine is on fire | Yes, press **6**. A new fire rings again |
| Master caution (single chime) | Engine out, jammed controls, hydraulics, fuel leak, low fuel, damage | Plays once |
| Overspeed clacker + "Overspeed. Overspeed." | Faster than the aircraft's maximum speed (Vmo) | No: slow down |
| Gear horn | Below 1,000 ft with the gear up and the throttle back or landing flaps set | No: put the gear down |
| Autopilot disconnect wail | Autoland or auto refill lets go (you took over, it failed, or it finished) | Plays once |
| Windshear siren + "Windshear. Windshear. Windshear." | Below 1,500 ft, flying into a shear that robs you of energy: a microburst's downdraft or a headwind that suddenly dies. Top priority, over everything else | No: full power, pitch up to the stick shaker, don't change flaps or gear |
| "Whoop whoop, pull up" | About to hit the ground: diving hard, or terrain straight ahead. Repeats with no pause | No |
| "Terrain. Terrain." | Terrain ahead on the flight path | No |
| "Caution, terrain." | High ground ahead, about 40 seconds away (the early alert) | No |
| "Sink rate." | Descending too fast for the height | No |
| "Don't sink." | Losing height while climbing out after takeoff | No |
| "Too low. Gear." / "Too low. Terrain." | Below 500 ft, descending, gear up (slow / fast) | No |
| "Too low. Flaps." | Below 245 ft, gear down but flaps fully up | No |
| "Bank angle. Bank angle." | Banked more than 35 degrees | No |
| "Twenty five hundred", "One thousand", "Five hundred", "Minimums", "One hundred", "Fifty" ... "Ten" | Radio altitude on approach (gear or flaps out, descending). "Minimums" is the 200 ft decision height | No |
| "Eighty knots", "Rotate" | The other pilot, on the takeoff roll | No |

The GPWS voice is the American male text-to-speech voice (like the real Boeing/Honeywell
warning computer), slightly low and quick, through a band-limited, slightly gritty
cockpit-speaker filter. For the British voice of the first sound build, set
`AudioConfig.gpwsVoice.voiceId = "1"` in `src/shared/AudioConfig.luau`.

The windshear warning uses the same F-factor a real reactive windshear computer does:
the rate the tailwind grows, divided by g, minus the vertical wind over the airspeed,
smoothed over about a second so a single gust never sets it off. It warns above 0.12.

## Switching on the original alarm sounds

`assets/audio/` holds eleven alarm sounds made for this game from scratch
(`tools/synth_alarms.py` generates them from sine waves and noise, so nothing is copied
from a recording). Roblox only plays audio that has been uploaded to Roblox, so they
need uploading once. Until then the game uses the Creator Store sounds it already had.

1. In Studio: **View → Asset Manager**, then the **Bulk Import** button. Select all eleven
   `.ogg` files in `assets/audio/`. (Or upload them one at a time at Creator Hub →
   Creations → Audio.)
2. When they finish (Roblox checks new audio first, which can take a few minutes), right-click
   each one in the Asset Manager → **Copy Asset ID**.
3. Paste each ID next to its file in `AudioConfig.uploadedAlarms`
   (`src/shared/AudioConfig.luau`), for example
   `masterWarning = { file = "master_warning_loop.ogg", id = "1234567890" },`
4. Play. Output prints `[Audio] N sounds loaded`; a pasted ID that doesn't load falls back
   to the old sound and is named in that line.

| File | Slot | Loops? |
| --- | --- | --- |
| master_warning_loop.ogg | masterWarning | yes |
| master_caution.ogg | masterCaution | no |
| fire_bell_loop.ogg | fireBell | yes |
| overspeed_clacker_loop.ogg | overspeedClacker | yes |
| stick_shaker_loop.ogg | stickShaker | yes |
| stall_cricket_loop.ogg | stallWarning | yes |
| gear_horn_loop.ogg | gearWarning | yes |
| gpws_whoop.ogg | gpwsWhoop | no (the "whoop whoop" before PULL UP; a Creator Store stand-in until uploaded) |
| windshear_siren.ogg | windshearSiren | no (before WINDSHEAR; silent until uploaded) |
| autopilot_disconnect.ogg | autopilotDisconnect | no (silent until uploaded) |
| cabin_chime.ogg | cabinChime | no |

To change a sound, edit its function in `tools/synth_alarms.py` and run
`python3 tools/synth_alarms.py` (needs numpy and ffmpeg), then upload the new file.
