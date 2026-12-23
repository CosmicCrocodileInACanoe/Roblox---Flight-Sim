# Open Skies (working title): Roblox passenger flight simulator

Milestone 1 vertical slice: one original narrow-body twin jet (Meridian 200), a physics-driven
flight model, seven airports in six world regions (see "World regions"), cities and towns, component damage with detachment
and debris, a HUD, a menu, missions with landing grades, and reset.

Everything here is original. No code, models, textures, sounds or names came from FableFlight
or any other game (see `CREDITS.md`).

## Status in one paragraph

The project builds with Rojo, and every source file compiles with `luau-compile`. The
engine-independent logic has 2,089 automated tests, all passing: aero, engines, gear, damage,
grading, missions, audio mixing, airport geometry, terrain and offline 6-DOF flights for every aircraft (take-off, landing, stall, cruise, Easy and Free modes, rudder handling) through the same
`FlightModel` the game runs. **None of it has been run in Roblox Studio yet.** Anything that
touches the engine (parts, welds, Motor6Ds, network ownership, GUIs, cameras, DataStores,
collisions) is unverified until someone works through `docs/PLAYTEST.md` in Studio.
I couldn't type-check against the Roblox API either, because the typedefs download was blocked
in my build environment.

## Requirements

- Roblox Studio
- [Rojo](https://rojo.space) 7.4.x: the CLI plus the Studio plugin
- Optional: the [Luau CLI](https://github.com/luau-lang/luau/releases) (`luau`) for the offline tests

## Run it

Option A: open the prebuilt place.

```
rojo build default.project.json -o build/OpenSkies.rbxlx
```

Open `build/OpenSkies.rbxlx` in Studio and press Play. The server builds the world on start,
which takes a few seconds; the menu says so while it waits.

Option B: live sync while editing.

```
rojo serve default.project.json
```

In Studio, open an empty Baseplate, delete the Baseplate part, click Connect in the Rojo
plugin, then Play. Workspace and Lighting properties come from `default.project.json`.

For saving progress in Studio, publish the place and turn on
Game Settings → Security → "Enable Studio Access to API Services". Without it the game still
runs, but progress is not saved; `ProgressService` logs a warning and carries on.

## Offline tests

From the repo root:

```
sh tests/run.sh
```

Expected: `2203 passed, 0 failed`. These tests do not start Roblox. (`run.sh` embeds the builder source for the builder tests, then runs `luau tests/run.luau`; `sh tests/dev/parallel.sh` runs the same suites on every core at once.)

## Controls

| Key | Action |
| --- | --- |
| W / S | Pitch down / up |
| A / D | Roll left / right |
| Q / E | Rudder and nose-wheel steering (in the air: a steady yaw that eases back when released) |
| Shift / Ctrl | Throttle up / down |
| I | Start / stop engines |
| G | Landing gear |
| F / V | Flaps down / up |
| B | Wheel brakes (hold) |
| P | Parking brake |
| Z | Reverse thrust (hold, on the ground) |
| 3 | Autoland on / off (any aircraft) |
| 7 | Ride as a passenger (a captain flies) / take the controls back (see "Riding as a passenger") |
| L | Drop water (hold; Rainmaker water bomber only) |
| 6 | Silence the master warning / fire bell (like pushing the flashing light) |
| 1 | Refill the water tank right away (Rainmaker) |
| 2 | Auto refill: fly to the sea, scoop, take off and climb out (Rainmaker) |
| X | Speedbrake |
| [ / ] | Pitch trim (Simulation mode) |
| T | Cycle Easy (default) / Free / Assisted / Simulation |
| U | Show / hide the on-screen buttons (throttle lever, stick, gear, flaps, brakes...) |
| C | Camera: chase / cockpit / passenger seat / wing / tail / belly / tower / free (see "Camera views") |
| / | Eject (fighters) or jump out with a parachute (any aircraft; see "Ejecting and jumping out") |
| Right mouse drag, wheel | Look around (re-centres after 10 s), camera distance |
| H | Hide HUD |
| O | Background music on / off |
| N | Show / hide the minimap |
| J | Failures and weather events menu (also the red **Events** button, top right) |
| F3 | Debug panel |
| M | Menu (aircraft, airport, mode, route, start point, weather, time, failures; HANGAR to build your own plane) |
| R | Reset / respawn |

A typical first flight: spawn at an HBR runway threshold, press I and wait for the engines,
set flaps 2 (press F twice), hold Shift for full throttle, pull back gently at about 145 kt,
press G after a positive climb, then press V to bring the flaps up above 180 kt.

## Camera views

**C** steps through eight views, and the HUD names each one as you switch:

| View | Where it is |
| --- | --- |
| Chase | Behind the aircraft, following its heading with a little lag (the default) |
| Cockpit | The pilot's seat |
| Passenger seat | A window seat in the cabin, just behind the wing (light aircraft and helicopters: the seat next to the pilot) |
| Wing | Out of a left cabin window just behind the wing, looking along the wing to the tip |
| Tail | On top of the fin, looking forward along the roof to the nose |
| Belly | Under the fuselage, looking down and ahead at the ground going by (and the gear coming down) |
| Tower | The nearest airport's tower, zooming in as you fly away (a spotter ahead of you away from airports) |
| Free | Orbit anywhere round the aircraft with the right mouse, even from underneath. It doesn't turn with the aircraft, and the wheel zooms much further out |

Wing, tail and belly are bolted to the airframe, so they bank and shake with it. Right mouse
drag looks around in every view. They are placed from each aircraft's own shape, including
planes from the hangar and the helicopters (their "wing" view looks back along the cabin side).

## Airlines

The menu's **Airline** row picks who you fly for: twelve made-up airlines, or the aircraft's
own colours. The plane is painted in the airline's colours, with its name in big letters on
both sides and its emblem on the tail, and everyone on the server sees it. Fighters and
other single-canopy types keep their own paint, and planes from the hangar keep the paint you
gave them and only get the name. Add an airline in `src/shared/Airlines.luau`.

## Riding as a passenger

Set **You are** to *A passenger* in the menu, or press **7** during a flight. A captain flies
the whole trip (waits for boarding, takes off, crosses the hills, lands at the destination and
stops) while you sit in a window seat. The **Events** button (J), Fix all (Y), the cameras,
the map and jumping out (/) all still work, so you can break things and see how the captain
copes: with one engine out it keeps going, and with none it glides down. Press **7** again to
take the controls yourself. Passenger flights start on a runway, on the water or in the air
(never parked at a gate), and always have a destination. Ring races have no passengers.

The captain is `src/shared/Captain.luau` (pure and tested: every aircraft, take-off to
stopped, on several routes). The cabin around you is `src/shared/CabinLayout.luau`: plain
blocks that exist only on your screen, only while you look out of that seat.

## Passengers boarding

Every flight that starts on the ground at an airport (a gate or a runway) begins with the
passengers getting on, live, while you sit in the cockpit. The front left door opens with
airstairs against it, an apron bus parks off the left side, and the passengers walk over,
climb the stairs and go in. The HUD counts them ("Boarding: 96 of 179 passengers on
board..."), and it takes about half a minute whatever the size of the aircraft. Light
aircraft have no stairs: people just climb in. Watch it from the cockpit (look left with the
right mouse), or press C for the wing or chase view.

You don't have to wait: start taxiing whenever you like and the doors close on whoever is
still outside ("Doors closed early: 14 of 179 passengers made it on board"). Single-seaters,
Stunts races and flights that start in the air or on the water skip boarding.

## Ejecting and jumping out

Press **/** (or the red EJECT / JUMP OUT button) in any aircraft:

- **Fighters, jets and racers with a bubble canopy** eject: the canopy blows off, the seat
  fires you up and clear, then falls away when your parachute opens.
- **Everything else** (airliners, light aircraft, helicopters): you jump out of the front
  left door and fall clear.
- **On the ground** (lower than 6 m and slower than 20 m/s) there's no parachute: you climb
  out next to the aircraft.

The parachute **only opens when you press / or Space**: nothing opens it for you. You
free-fall at about 200 km/h, with an altimeter at the top of the screen that turns amber below
900 m and flashes red below 350 m. A full canopy needs about 100 m to slow you down; hit the
ground (or the sea) in free fall, or under a canopy you opened far too late, and you don't
walk away: you respawn at the terminal. Under the canopy you come down at about 5.5 m/s; steer with **W A S D**. Press
**C** to swap between watching yourself and watching your aircraft. When you land you're on
foot: walk around, or press **M** for the menu or **R** to fly again. Land in the sea and you
swim.

The empty aircraft keeps flying the way it was going for a few seconds, then the throttle
comes back, a wing drops and it winds down into a spiral until it hits the ground (and the
emergency services come as for any crash). From 1,500 m that takes about 25 to 40 seconds;
from cruising height a minute or two. On the ground it just stops with the brakes on. Fix all
doesn't work once you've left the aircraft (it would sit you back in it): press R.

## Skydiving

Press **🪂 SKYDIVE** at the top of the menu. You're put on a skydive plane (a Kestrel 72 flown
by a bot pilot) as a passenger: whichever plane will reach its green light soonest. Two fly
from Harbor City, half a circuit apart, and one from Ridgeview. You can also walk up to a
parked one and use the **Board** prompt by its front left door.

Each plane goes round the same circuit: about 30 s boarding near the start of the runway, the
take-off roll, a climb round a big racetrack pattern to 3,000 m (about 10,000 ft), then a
level jump run straight down the runway line with the **green light** on, then a fast descent,
a landing on the same runway, and back to board again. Board to green light takes about four
minutes; the whole circuit about eleven.

A panel shows what the pilot is doing, your height and the jump light. Press **/** or **J**
to jump whenever you like (green is the right moment: you land near the airport). You can't
jump below 150 m, and on the ground the same key climbs out once the plane has stopped. Space
does nothing in the cabin, so you can't fall off the seat by accident. After you jump it's
exactly like ejecting: free fall, **you** open the parachute with / or Space, steer with
W A S D, and C watches the plane fly on.

The skydive planes don't collide with anything, so player aircraft on the same runway pass
straight through them.

## Failures and weather events

Press **J**, or click the red **! Events** button in the top-right row, to open the
FAILURES & WEATHER menu. It works in every mode, at any time in flight. Hover a button to
see what it does.

Failures break things right now, through the same damage model as a crash, so torn-off
parts fall away as real debris and the aircraft flies differently:

| Button | What happens |
| --- | --- |
| Engine fire | One engine catches fire (flames and smoke), shuts down and can't be restarted |
| Engine falls off | One engine tears off its pylon: no thrust on that side, and lighter |
| Wing snaps | The outer part of one wing breaks away: a strong roll toward that side |
| Tail damage | Part of the fin or tailplane breaks off: weaker pitch and yaw |
| Controls jam | Ailerons, elevator or rudder stick where they are |
| Hydraulics | Gear and flaps stop moving |
| Fuel leak | Fuel drains fast |
| Gear collapse | One landing-gear leg folds |
| All engines out | Bad fuel flames out every engine; relight with **I** or glide to a runway |
| Compressor stall | One engine bangs and surges (thrust swings 30-100%). Hold the throttle under 40% for 3 s to clear it |
| Reverser opens | One thrust reverser deploys in flight: hard yaw and drag until you throttle back (jets and turboprops with reversers only) |
| Throttle stuck | Thrust stays where it is whatever the lever says. Use drag, or shut the engines down |
| Trim runaway | Pitch trim runs to full nose-up or nose-down over ~12 s. Hold it with the stick |
| Spoilers deploy | Speedbrakes come out and stay out: more drag, less lift |
| Split flaps | Flaps on one wing jam where they are; moving the flaps now rolls the aircraft |
| Wing icing | Less lift, more drag, stalls about 5° sooner |
| Bad airspeed | Blocked pitot tube: the speed readout freezes, then reads high in a climb and low in a descent, with false overspeed warnings. Fly pitch and power. The autopilot drops out |
| Cabin pressure | Above 10,000 ft for 40 s the pilot gets hypoxic: the screen darkens and stick inputs fade. Descend and it clears |
| Autopilot fails | Autoland and auto refill disconnect and won't engage |
| Brake failure | Wheel brakes and parking brake do nothing. Use reverse and a long runway |
| Steering failure | Nose-wheel steering stops; steer with rudder and differential thrust |
| Random failure | Any of the above that can still happen |

Active systems failures are listed in orange at the top of the AIRFRAME panel (bottom
right), and the HUD shows cautions for cabin altitude, engine surge and an unlocked reverser.

Weather and hazards:

| Button | What happens |
| --- | --- |
| Tornado | A funnel touches down about 1.3 km ahead and drifts across your path for 75 s. Its swirl (up to ~145 kt), inflow and updraft act on the flight model's wind; close to the core it spins the airframe and flying debris dents and breaks parts. Fly around it |
| Lightning | A bolt and a flash, a strike on a wing or the tail, and often an engine flameout (press **I** to relight) |
| Bird strike | A flock appears ahead and hits the nose; an engine swallows birds and loses power or fails |
| Strong winds | 45 s of 40-55 kt crosswind with gusts and turbulence, and a downburst halfway through |
| Wind shear | A microburst under a rain shaft 1.8 km down your track: a burst of headwind (you balloon up), up to 16 m/s of sink in the core, then a tailwind (you lose lift). The HUD shouts WINDSHEAR as you enter. Full power, pitch up |
| Hailstorm | 25 s of hail: stones rattle off the aircraft and leave small dents (now and then a big one). Nothing tears off |
| Severe turbulence | 30 s of violent clear-air bumps: up to 13 m/s up and down and 6 m/s sideways |
| Volcanic ash | A brown ash cloud ahead at your height. About 5 s inside and the engines lose power; about 11 s and they all flame out. Turn away, leave the cloud and relight with **I** |
| Dust storm | 40 s of 30-45 kt wind with brown-out visibility and an orange sky; sand gets into the engines and costs power |
| Waterspout | A smaller, weaker twister ahead (a dust devil if it lands on ground) |
| Clear weather | Ends every weather event (the menu's weather stays). Damage stays until you reset with **R** |

### Weather (menu)

The menu's **Weather** row now has 16 weathers plus two changing modes. Rain, snow, hail,
blowing sand and ash are drawn around the camera and stream past at any speed; fog,
cloud cover, a darker sky and a colour cast (cold blue in snow, orange in sand) come with
them. While you're airborne below about 3,000 m, some weathers set off their own events:

| Weather | Wind | What it brings |
| --- | --- | --- |
| Calm, Light breeze, Crosswind 15 kt, Gusty 20G30 | 0-20 kt | As before |
| Storm | 28 kt G14 | Rain and the odd lightning strike |
| Overcast | 8 kt | Grey, full cloud cover |
| Light rain | 8 kt | Drizzle |
| Heavy rain | 14 kt | Downpour, poor visibility |
| Thunderstorm | 24 kt G16 | Heavy rain, violent gusts, frequent lightning (about one strike in five hits you) |
| Thick fog | 2 kt | Near-zero visibility: fly the PAPI lights |
| Snow | 8 kt | Snowfall, occasional wing ice |
| Blizzard | 32 kt G12 | Driving snow, whiteout, frequent wing ice |
| Hailstorm | 18 kt G10 | Hail and hailstone dents |
| Freezing rain | 10 kt | Rain that ices the wings quickly |
| Sandstorm | 30 kt G12 | Brown-out, sand in the engines below 1,500 m |
| Hurricane | 60 kt G25 | Sheets of rain, huge gusts, some lightning |
| **Random (changes)** | | A random weather that changes to a different one every 2-5 minutes |
| **Rotating (cycles)** | | Steps through every weather in order, a new one every 3 minutes |

Changes blend in over 30 seconds, so the wind and fog never jump, and the HUD says what's
coming. The Events panel (J) shows the current weather and the time to the next change.

Resetting (R) gives you a fresh aircraft and clears every event. R works even after the
aircraft is gone (lost at sea, say). **Fix all** (Y, or the green button top right) repairs
the aircraft in place: torn-off parts go back on, dents, bends and failures disappear and
every part is back to 100%. You keep your position, speed, engines and controls, and the
flight, mission or race carries on. Only a wreck lying still on its side or roof is stood
back up on its wheels.

## World regions

Besides the home coast (Harbor City and Ridgeview) the world has five more landmasses
across the sea, each modelled on a different kind of place around the world, with its
own airport, town or city, terrain colours, trees and sky tint. Pick one under
**Airport** in the menu (the row says which region it is, and the tip under the menu
describes it), or fly there: they all share one world, and Airline mode has routes
between them.

| Airport | Region | What it's like |
| --- | --- | --- |
| HBR Harbor City International, RDV Ridgeview Regional | Harbor Coast (home) | Farmland, forests and mountains between a coastal city and a hill town |
| SUN Sunreach International | Sunreach Gulf (desert) | Golden dunes, red sandstone mesas, date palms and a 4,000 x 60 m runway beside a city of supertall towers |
| ALP Edelweiss Valley | Edelweiss Alps (mountains) | A field about 560 m up in a valley walled by snowy peaks; approaches come up the valley from the sea |
| CAY Coral Cay International | Coral Islands (tropical) | White beaches, turquoise lagoons, palm trees, a lighthouse and an old volcano |
| LUM Lumina Bay International | Lumina Bay (mega-city hub) | An airport on reclaimed land next to a huge, dense skyline with green hills behind |
| FRS Frostholm Fjord | Frostholm Fjords (Arctic) | Snowfields, glaciers and dark rock either side of a fjord, with icebergs in the water |

The names are made up; the places are only inspired by real kinds of airport. Flying into
a region tints the haze and light (warm dust in the desert, crisp blue air in the Alps and
the Arctic, grey city haze over Lumina Bay) and the HUD welcomes you by name. The minimap
shows every region in its own colours.

Distances from Harbor City: Coral Cay is about 17 km away, Lumina Bay about 35 km, the
Alps and Frostholm about 40 km and Sunreach about 55 km.

## Firefighting

Pick the **Rainmaker** water bomber. Four wildfires burn on wooded hills around the map at
once: look for the tall smoke, the orange "WILDFIRE" label (it shows from far away) and the
pulsing orange dots on the minimap.

1. **Scoop.** Fly to the sea (south of Harbor City), gear up, flaps 10 or 15, and touch the
   hull down on the water. Keep it skimming at 50 kt or more and the tank fills in about
   12 seconds (the HUD's WATER bar says SCOOP). Add power, the extra 6 tonnes make it
   heavy, and climb away.
2. **Drop.** Come in low (under about 150 ft is best) and slow over the fire and hold **L**
   (or the DROP WATER button). The tank empties in about 3 seconds. The water carries
   forward as it falls, so let go a little before the fire. Drops from high up mostly blow
   away as mist.
3. About one full load on target puts a fire out (it flares back up slowly if you leave
   it half done). Everyone gets a message when a fire goes out, and a new one starts
   somewhere else a minute or so later.

Parked at an airport, a hose refills the tank too, more slowly. In a hurry, press **1**
(or REFILL WATER) to fill it straight away, or press **2** (AUTO REFILL AT SEA) and the
autopilot flies to the nearest open sea, lands on the hull, scoops a full tank, takes off and
climbs to about 800 ft, then hands back to you. Each wildfire's label shows how far away it
is.

## Emergency services and sinking

After a crash the emergency services come within about 10 seconds, and everyone in the
server sees them. They start close by, on the side your camera is looking at, so you see
them arrive (helicopters hover low over the scene):

| What happened | Who comes | What happens to the aircraft |
| --- | --- | --- |
| Crash on land | Police cars, fire trucks and ambulances drive in from the nearest airport or town, park round the wreck with their lights flashing, and the fire trucks spray it | It stays where it is |
| Crash into the sea | Rescue boats sail out, two helicopters circle with searchlights | The wreck floats for about 8 s, then sinks: completely under by 60 s |
| A landplane puts down on the water in one piece | Rescue boats and a ferry; life rafts take the passengers across, and the HUD counts them ("Rescued 120 of 180 passengers"); a helicopter circles | Half under after 20 s, completely under after 60 s; the HUD counts down |

**Evacuation slides.** After a crash on land the emergency exits open, the slides inflate and
the passengers slide down and walk to the ambulances. The exits wait until the wreck has
stopped sliding and been still for 2 seconds (the call goes out while it's still moving), and
the doors and slides ride on the wreck if it shifts afterwards. A door that faces the sky or
the ground (a wreck on its side), is under the ground, or was on a part that broke off stays
shut; if no door can open, the passengers climb out through the gaps beside the wreck.

Seaplanes and amphibians (Puffin, Rainmaker) on the water in one piece are fine: nothing
sinks and nobody is called. Wrecked, they sink like anything else.

**Y (Fix all)** works while sinking or sunk: the aircraft comes back up, whole, floating on
the surface, and the crews go home. A landplane fixed out on the sea is still on the sea,
so after a moment it starts to sink again (and the boats come back): fly off or press R.
**R** respawns as usual and the crews go home.

**Debris stays.** Parts torn off in a crash, and the wreck of an aircraft that was
destroyed, stay where they fell: they don't time out, and pressing R or starting a new
flight leaves them there. Only **Fix all** clears your debris (or leaving the game). To keep
the server running smoothly there is a cap (60 pieces per player, 200 in all); past it the
oldest pieces go first.

Seaplanes and amphibians **start on the water by default** (one start per airport, on the
nearest open sea); their runways and gates are still in the menu's Start at row. You float there with the engines
running and the flaps set, ready to take off.

## Autoland

Press **3** (or the AUTOLAND button) in the air with the engines running, in any aircraft.
The autopilot picks the nearest runway end it can reach without a big turn, flies out and
turns in if it has to, follows a 3 degree glide path at the approach speed with the gear and
flaps out, flares, touches down, brakes and reverses to a stop and sets the parking brake.
It goes around and tries again if it isn't lined up close in. Move the stick (or press 3
again) to take over at any time. The HUD shows what it is doing.

## Hangar: build and paint your own plane

Press **HANGAR** in the menu (it ends a flight first if you are flying). You are in a big
shed with your plane on the floor. Right-drag (or the arrow buttons) turns the view, the
wheel zooms.

**Parts tab.** Snap on a nose (glass cabin, airliner flight deck, bubble canopy, two-seat
canopy or jet nose), a body (tiny, slim, medium, large, wide, jumbo or super jumbo, 1 to 12
sections long), a wing (straight, tapered, swept, forward swept, delta, biplane, glider,
elliptical, supercritical or ogee delta; 10 sizes; slide it along the body; low, middle or
high), a tail (classic, T-tail, cross tail, twin fins, H-tail or triple fins, 5 sizes),
engines (propeller, radial piston, turboprop, open-rotor propfan, turbofan, turbojet,
pulsejet, afterburning jet, ramjet, electric or rocket; small, medium or large; one, two,
four or six of them, jet twins on the wings or the tail) and fixed wheels, retractable
wheels or seaplane floats (wheels inside, so it lands on the sea or a runway). Each engine
type has its own sound, push at speed and fuel use: a ramjet is weak at take-off and comes
alive past Mach 1 (the HUD shows RAM), a pulsejet is cheap and thirsty, a propfan sips
fuel. An electric plane is silent, starts at once and never burns fuel; its battery sits in
the body.

**Materials.** Build the body, wings, tail and engines from aluminium, steel, titanium,
carbon fibre, fibreglass or wood (one material per group, or the whole plane at once).
Each changes the weight, how hard a hit the part takes before it breaks, how it dents or
shatters in a crash (carbon fibre and wood splinter, steel dents) and the look (bare metal
shines, carbon is woven) until you paint over it. The panel shows the airframe strength and
the g it can pull.

**Add-ons.** Winglets (less drag), tip tanks or a belly tank (more fuel), long-range tanks,
canards (an all-moving foreplane), strakes (a later stall) and airbrakes (press X).

**Paint tab.** Pick a part in the list, or click it on the plane, then a colour. Every
part has its own colour: nose section, middle body, tail cone, each wing, fin, tailplane,
each engine, the floats, plus the stripe and the tail logo.

**The numbers are real.** Weight and its centre add up from every part, lift comes from the
wing's size and shape, the tail is sized from the wing and its arm, thrust from the engines.
The right panel shows weight, push / weight, take-off, landing, cruise and top speeds and
the runway you need. The yellow ball is the centre of mass and the blue one the centre of
lift: keep the blue one a little behind the yellow one. **Auto-balance** (on by default)
slides the wing there for you whenever you change a part; move the wing by hand and it
turns off, so you can build a tail-heavy plane that flips if you want to. "Start from" loads
one of 21 starting designs (trainer, stunt plane, twin prop, jet fighter, business jet,
airliner, rocket plane, seaplane, biplane, electric, jet age, six-engine giant, warbird,
open-rotor liner, ramjet dart, canard racer, long-range twin, pulse racer, wooden biplane,
steel tank and super jumbo).

**SAVE** keeps the design (it comes back next time you play, with DataStore access on) and
puts it first in the menu's aircraft list. **FLY IT!** saves and opens the menu with your
plane picked: choose an airport and press FLY. Other players see your plane in your colours.

How it works: `src/shared/Hangar.luau` turns a design (a few choices and colours) into a
full aircraft config like the hand-made ones, so the builder draws it and the flight model
flies it with no special cases. The server (`HangarService`) checks every design that
arrives, registers it under `custom_<userId>_<n>` and passes the short design text to every
client as a player attribute; each client builds the same config from it
(`HangarSync`). The starting designs pass the fleet's take-off, landing, cruise and
stall checks (the rocket plane skips the automatic landing: its throttle is too touchy for
the test pilot; the ramjet dart skips the landing and slow cruise checks, as a ramjet has
little push at low speed), and random designs are checked to stay finite and build.

## Helicopters

Ten original, unbranded helicopters, at the end of the menu list (smallest to largest). They
take off and land straight up and down anywhere: a runway, a field, a car park, a roof.

| Helicopter | Type | Notes |
|---|---|---|
| Dragonfly H1 | Two-seat trainer | glass bubble cabin, two-blade rotor, skids; the easiest one to learn on |
| Wasp H2 | Light utility | five seats, one turbine, three blades, skids |
| Kingfisher H3 | Twin-engine light (police / TV news) | searchlight under the nose; flies on with one engine out |
| Lifeline M4 | Air ambulance | rescue hoist over the door, float bags on the skids |
| Whirlwind X10 | High-speed compound | two stacked rotors turning opposite ways (no tail rotor), ducted pusher prop; the fastest, about 230 kt |
| Ironwing A6 | Two-seat scout | pilots one behind the other, stub wings with fuel and searchlight pods (no weapons); the most agile |
| Mule U7 | Utility transport | twelve seats, cargo hook, big skids |
| Tidewatch S5 | Sea search and rescue | bright orange, hoist, searchlight, wheels |
| Packhorse C9 | Tandem-rotor transport | a rotor at each end, no tail rotor, carries 30 |
| Titan T8 | Heavy-lift crane | seven-blade rotor, tall wide-set wheels, cargo hook; the biggest |

How they fly (every mode except Simulation):

- **Throttle = collective.** The middle of the lever holds the height. Above the middle climbs,
  below it comes down, gently near the ground. To take off: start the engines (I), wait for
  the rotor to spin up, then push the throttle up past the middle. To land: pull it below the
  middle and it settles straight down.
- **Stick = cyclic.** It tilts the whole helicopter and the tilted rotor pulls it that way.
  W tilts the nose down and it speeds up; let go and it levels itself, and when it's slow it
  holds the spot. S pulls the nose up to slow down and stop. A / D bank it; at speed a bank
  turns it like a plane.
- **Q / E = tail rotor.** Turns on the spot in the hover.
- **3 (autoland)** slows it down, holds the spot and puts it down right where it is. No runway needed.
- Flaps, gear and the VTOL nozzle keys (4 / 5) do nothing on a helicopter.

In **Simulation** mode there is no help: the throttle is the raw collective, and the stick and
pedals are the raw cyclic and tail rotor, with only a little damping.

Helicopter emergencies (the physics is in `FlightModel.helicopterRotor`):

- **Engine failure:** the rotor keeps turning in the airflow (autorotation) and the helicopter
  comes down at about 10 m/s instead of falling. Near the ground the helper pulls the collective
  up (the flare) to cushion the touchdown with the rotor's stored energy. In Simulation mode
  you do that yourself: throttle down, then full throttle about 15 m up.
- **One engine of two out:** the other runs at its emergency rating and it keeps flying.
- **Tail rotor failure** (the "Wing snaps" event picks this on a helicopter, or a tail rotor
  torn off in a crash): the body spins against the main rotor. The HUD says TAIL ROTOR LOST.
  Lower the throttle and put it down, or keep some forward speed so the fin helps.
- **Main rotor torn off** (rotor tips hitting the ground or a building): no lift at all.

The HUD shows `ROTOR` speed (instead of flaps) and `COLL` (instead of `THR`).

## Rockets and spaceflight

Click the orange **ROCKETS** button at the top right of the menu to open the **rocket
workshop**. Build a rocket from parts, then press **LAUNCH!**: it is rolled out to the
launch pad on the space center island off the south coast (east of Harbor City), with you
inside.

**Building.** Pick a category on the left and click a part to add it under the part you
selected in the stack (right). Rockets are built from the top down: a parachute, a command
part, a decoupler, tanks and an engine, another decoupler, a bigger stage... Use ▲ ▼ to move
a part and ✕ to remove it, and the colour swatches to paint the selected part. Four ready-made
rockets are at the top (Space Hopper, Orbiter, Heavy Lifter, Speedy Probe). The panel under
the stack shows each stage's push (delta-v) and thrust-to-weight, whether the rocket can reach
space or orbit, and what's wrong with it ("too heavy to lift off", "no parachute"...).

| Category | Parts |
| --- | --- |
| Command (one per rocket, in the top stage) | Pod (1 seat), Capsule (3 seats), Probe core |
| Nose & chutes | Small and large nose cones, small and large parachutes |
| Fuel tanks | Four narrow (1, 2, 4, 6 t of fuel), four wide (8, 16, 32, 48 t), an adapter tank (narrow on top, wide below, 4 t) |
| Engines | Nudge 8 thruster, Void 60 vacuum engine, Climber 130, Thunder 450, Colossus 1300, Spike 200 aerospike, Atom 70 nuclear, Abyss 250 wide vacuum engine |
| Boosters | Solid booster and big solid booster (stacked), side boosters (a pair or four strapped to the part above) |
| Decouplers & fins | Small and large decouplers (split the rocket into stages), small and big fins |

**Materials.** Pick a part in the stack, then a material under the preview: aluminium,
stainless steel, titanium or carbon fibre. Steel and titanium are heavier but the part at
the bottom survives a harder touchdown; carbon fibre is light, so the rocket gets more push.
Steel and titanium shine, carbon fibre is woven.

**Flying.** Press **Space** (or STAGE) to light the bottom engines. Each press after that
drops the spent stage and lights the next; the last one arms the parachute. Side boosters drop
off by themselves when they burn out.

| Key | Action |
| --- | --- |
| Space | Stage (light / separate / arm parachute) |
| A / D (or the TILT buttons) | Lean back / lean over toward downrange (the right of the screen) |
| Shift / Ctrl (or THROTTLE + / −) | Throttle up / down; Z full, X cut |
| 1 | Autopilot to orbit: gravity turn, staging, coast, circularise |
| 2 | Come home: burn backwards, fall into the air base-first, parachute |
| F / G | Hold pointing forward (prograde) / backward (retrograde) |
| P | Arm the parachute (it opens by itself below 12 km once slow enough) |
| . / , | Time faster / normal (coasting in space, or under the parachute) |
| R / M | Fly the same rocket again / back to the workshop |
| Right mouse drag, wheel, C | Look around, zoom, reset the camera |
| H | Hide the rocket display |

**The planet.** Rockets fly round a small planet (600 km radius, normal gravity), so orbit
takes about 2.3 km/s instead of Earth's 7.8. Space starts at 30 km; the air ends at 35 km,
so an orbit needs its lowest point above that. A good first flight: Orbiter, press 1, sit
back. Above 12 km (or 25 km downrange) the game switches to a view from space: a model planet
with continents, ice caps and clouds below, black sky with stars, and the sun. The orbit map
(bottom left) draws your path round the planet. Coming back down far from home, you arrive in
the air a few km short of the island and usually splash down in the sea near it.

Code: `src/shared/Rocket.luau` (parts, design checks, physics, orbits; pure and tested),
`RocketPilot.luau` (autopilot), `RocketBuilder.luau` (the model, also for the workshop
preview), `src/server/RocketService.luau`, `World/LaunchSiteBuilder.luau`, and on the client
`RocketWorkshop`, `RocketController`, `RocketHud`, `RocketFx` (flames, chute, heat glow,
sound for every rocket) and `SpaceView`. Other players see your rocket, its flames and its
dropped stages.

## Stunts mode

Pick **Stunts: Ring Race** in the menu's Mode row. You start in the air over Harbor City's
runway 09 end in a tiny aerobatic racer, lined up with a course of 12 neon rings that sit
high and low over the open farmland just east of the airport (all inside a 1 km square).
Fly through them in order from START to FINISH:

- The clock starts at the START ring. The next ring glows green and shows through hills,
  the one after is yellow, and a big arrow (or a circle marker when it is on screen) points
  at the next ring with its distance.
- Missing a ring adds 3 seconds and moves you on to the next one. Touching the ground or
  breaking the plane ends the run.
- The results card shows your time, medal (gold under 0:36, silver under 0:45, bronze under
  1:00), rings hit and your best time (saved with your progress). FLY AGAIN or R restarts
  instantly; M opens the menu.
- Easy assist is tuned for racing in this mode: up to 70 degrees of bank and quicker pulls,
  so the tight turns are possible with the stick held over.
- Racers are ghosts to each other, since everyone starts at the same gate.

The course, race rules and medal times live in `src/shared/Stunts.luau`; the server times
the race (`MissionService`), and `client/StuntsHud.luau` draws it. The offline tests fly the
whole course with the Easy assist and check every ring clears the ground.

## Sound

All audio is set up in `src/shared/AudioConfig.luau`. Every slot ships with starter IDs from
the Creator Store, and a slot can list several candidates. When you start flying, the game
checks them and uses the first one that loads. Output then prints
`[Audio] N sounds loaded`, plus the name of any slot with no working ID. To change a sound,
paste another Creator Store audio ID (just the number) into that slot's `id`. An empty slot
stays silent and never errors.

- Engines: every plane has its own engine sound. There are nine types in
  `AudioConfig.profiles`: airliner turbofan, jumbo (deeper, more rumble), business jet
  (higher whine), fighter (turbojet roar), supersonic (roar, plus an `afterburner` layer
  while the afterburners are lit), turboprop (prop drone with a turbine hum), piston,
  vintage radial and stunt. `AudioConfig.aircraftPitch` gives planes of the same type
  their own pitch. Each layer's pitch and volume follow N1 and thrust. `engineStart`
  plays once when you start the engines.
- `wind` grows with airspeed, louder with gear down or speedbrake out; `runwayRoll` rumbles
  with ground speed while the wheels are down.
- `gearMotor`, `flapMotor` loop while they move; `gearLock` clunks when the gear locks.
- `touchdown` thump (louder on hard landings), `tyreSqueal` above 40 kt.
- `impactLight`, `impactHeavy` for hits and parts breaking off, `crash` when the aircraft is destroyed.
- `stickShaker` (the stall warning: a few degrees before the stall, and while stalled), `stallWarning` (the stall "cricket", once stalled), `gearWarning` (gear not down below 1,000 ft with low throttle or landing flaps).
- Voice callouts, like a real ground proximity warning system: `calloutPullUp` ("whoop whoop,
  pull up"), `calloutTerrain`, `calloutSinkRate`, `calloutDontSink`, `calloutTooLowGear`,
  `calloutTooLowTerrain`, `calloutTooLowFlaps`, `calloutBankAngle` and `calloutStall`. They
  repeat while the danger lasts. Terrain ahead is found by a ray along the flight path, and
  sink rate is checked against height. A normal approach with the gear and landing flaps down
  stays quiet. A callout slot without an id is spoken with Roblox text-to-speech
  (`AudioConfig.useTextToSpeech`). If that isn't available, it stays silent.
- Pilot callouts: "eighty knots" and "rotate" on the takeoff roll (the other pilot's voice),
  and radio-altitude callouts on approach in the GPWS voice (2500, 1000, 500, "minimums" at
  200, 100, 50, 40, 30, 20, 10).
- `cabinChime` through 10,000 ft, `cockpitAmbience` (avionics hum loop).
- Background ATC chatter, never constant. Exchanges are a call and a reply: some start
  with the controller, some with a pilot. Controllers and pilots use different
  text-to-speech voices, and each callsign keeps its own voice and pitch. After each
  exchange there are a random 5 to 35 s of quiet, and each exchange is cut off at 15 s.
  Most calls are other pilots calling ATC. Roblox limits text-to-speech to about 7 requests a minute, so new exchanges are
  generated slowly (warnings first) and reused. Recorded chatter clips in `atcChatter1..5`
  are mixed in.
- Background music: soft, upbeat tracks from Roblox's licensed music library
  (`AudioConfig.music`), shuffled at low volume. It ducks under warnings, callouts and ATC.
  Press O to turn it on or off.
- Cockpit alarms, like a real airliner (full list in `docs/ALARMS.md`): GPWS "whoop whoop,
  pull up" (the whoop is a siren sound, then a spoken "pull up"), the stick shaker and stall
  cricket, a fire bell while an engine burns, an overspeed clacker above Vmo, the
  autopilot disconnect wail, a master warning chime that repeats until you press **6** for a
  part failing or breaking off, and a single master caution chime for an engine out, jammed
  controls, hydraulics, a fuel leak, low fuel and damage. The Events menu failures and
  weather set these off. The GPWS voice plays through a thin cockpit-speaker filter.
- Original alarm sounds: `assets/audio/` has ten alarm sounds synthesised for this game
  (`tools/synth_alarms.py`). Upload them and paste the IDs into `AudioConfig.uploadedAlarms`
  to replace the Creator Store stand-ins; `docs/ALARMS.md` walks through it.

In the cockpit view, outside sounds are muffled by an equaliser and warnings are at full
volume. In the tower view, outside sounds fade with distance.

## Layout

```
default.project.json      Rojo tree, Workspace gravity (35.02 = 9.81 m/s^2 at 0.28 m/stud)
src/shared/               Pure Luau, used by the server, the client and the tests
  Units, MathUtil         scale (1 stud = 0.28 m), ISA atmosphere, heading helpers
  Aero, Engine, Gear      lift/drag per panel, spool and lapse, raycast spring-dampers
  FlightModel             6-DOF forces and torques for one aircraft (the core of the game)
  Assist                  Easy mode (self-levelling, pitch/bank limits, no stalls, speed floor, flare help,
                          tougher airframe), Free mode (roll/pitch rate commands, holds bank and pitch,
                          no bank or pitch limits, extra authority) and Assisted mode (auto-trim, turn coordination,
                          protections); Q/E yaw-rate control with a yaw damper in all three
  Damage                  component health, states, propagation, detachment, lost sections
  Crash                   crash feel: per-component profiles, dents, break points, debris breakup
  Grading, Mission        landing score, gate-to-gate mission state machine
  Airports, WorldGen      airport layouts, deterministic terrain height field
  Regions                 the world regions: themed landmasses, their airports, sky tints
  Selection               what the menu offers and the server accepts: aircraft, airport, starts, routes
  Stunts                  Stunts ring course, race rules (passes, misses, penalties, medals), race tune
  Wildfire                fire sites, where dropped water lands, how much reaches a fire
  Airlines                the made-up airlines: colours, name on the side, tail emblem
  Captain                 flies the whole trip while you ride as a passenger
  CabinLayout             the passenger's seat and the cabin blocks around it
  Autopilot               autoland and the water bomber's auto refill (writes the flight controls)
  GameConfig, AircraftRegistry, Aircraft/*  one data file per aircraft; Aircraft/Kit has shared helpers
  AudioConfig, AudioMix   every sound asset ID in one file; pure loop/one-shot mixing
src/server/               spawn, ownership, damage validation, debris, missions, saves, world build
src/client/               input, flight controller, cameras, HUD, menu, weather, effects, sound
tests/                    test runner, 6-DOF harness, Roblox mock, test suites
docs/PLAN.md              architecture, schemas, boundaries, decisions, risks, roadmap
docs/PLAYTEST.md          manual Studio checklist
```

## Crash physics

Roblox has no soft bodies, so crashes fake one in three layers (`src/shared/Crash.luau` holds
the maths, `src/server/CrashService.luau` applies it, the client adds local shards and sparks):

1. **Dents.** Hard contacts push nearby parts inward along the hit and twist them a little,
   scaled by impact speed, accumulating up to a cap. The server re-welds the moved parts, so
   everyone sees the crumpled shape.
2. **Break points.** Wings lose their outer section, stabilisers their tips and the fin its top
   before the whole component lets go. The aircraft keeps flying, lopsided.
3. **Debris breakup.** Torn pieces keep the aircraft's momentum (v + w x r) and split again
   across their longest axis on hard secondary hits, until their integrity runs out. Total
   pieces stay inside the existing debris caps.
4. **Debris settles near the crash.** The engine has no air drag and lets wreckage skate
   like plastic on ice, so the server looks after every loose piece ten times a second
   (`Crash.DEBRIS`): debris grips the ground and barely bounces, wreckage sliding on the
   ground grinds to a stop (harder the faster it goes, as it digs in) and stops rolling,
   air drag makes light skin panels flutter down while engines fly on, and nothing slides
   or bounces more than about 50 m from where it came off. Parts lost high in the air land
   wherever they fall and then stay near where they landed. The pilot's own wreck grinds
   to a stop the same way. Pieces scatter less when they shatter (`shatterPush` 4.5 m/s).

Adding an aircraft needs no crash code. Profiles come from each component's name
(Wing/Engine/Prop/Stab/Fin/Tail/Gear, anything else is fuselage) and break planes from
`geometry.wing/hstab/vstab`. Override any field per component:

```lua
LeftOuterEngine = { ..., crash = { maxDent = 0.5, secondaryBreakDv = 12 } },
UpperDeck = { ..., crash = { sections = { { id = "Hump", normal = { 0, 1, 0 }, offset = 4.5, lost = 0.3 } } } },
LeftWing = { ..., crash = { sections = false } }, -- no break point
```

Tunables shared by all aircraft are in `GameConfig.crash`.

### How strong planes are

`Crash.STRENGTH` (in `src/shared/Crash.luau`) sets this for every aircraft. Parts break at
60% of the destroy speed in their aircraft file and start getting hurt at 85% of its
threshold, and outer wings tear off at 80% of their usual speed. A single hit of 40 m/s or
more anywhere wrecks the whole airframe. Easy and Free modes keep their full help for
landings, but only about a third of that toughness counts in a crash.

- **Fire.** A hit of 15 m/s or more that breaks an engine, a wing or the body sets it on
  fire: flames, black smoke and an orange glow that stay on the piece if it breaks off
  (server side, so everyone sees them). Every wreck burns. There are at most 6 fires per
  aircraft and 40 in the game, and each dies down after 45 s (`GameConfig.crash.fire`).
- **Explosion.** A wreck at 28 m/s or more also explodes and leaves a crater. A softer
  wreck just burns.

### Breaking apart

`GameConfig.crash.breakApart = true` (the default). Parts dent and bend first. When a
component's health runs out it tears off as debris that keeps its momentum, taking its
children with it: a wing takes its engines and gear. A wrecked centre fuselage breaks the
plane into pieces. Outer wing sections and stabiliser tips can tear off before the whole
wing goes, and debris splits again on hard secondary hits.

**Break points** (where a component can lose a piece and stay on, from `Crash.deriveSections`):

- **Wing tip** (outer 18%: winglet and outer aileron). An ordinary tear at the tip takes just
  the tip; a much harder one (1.4 times the tear speed) takes the whole outer wing.
- **Outer wing** (outboard of about 55% of the span, kept clear of engines and gear). Losing
  it after the tip doesn't count the tip twice.
- **Stabiliser tips and fin top**, as before.
- **Nose cone** (radome) ahead of the cockpit, always at least a metre ahead of the pilot.
- **Tail cone** behind the tail surfaces, on aircraft with a separate rear fuselage.

**Slow vs fast crashes** (`Crash.STRENGTH.breakupDv` 22 m/s, `shatterDv` 34 m/s):

- **Slow** (a hit under 22 m/s, or scraping along the ground). Wings, tailplanes and body
  sections dent, bend and get holes but stay on, even when crushed to nothing. Engines and
  gear can still shear off, as their mounts are built to. A slow wreck stays in one piece.
- **Holes** (from about 8 to 10 m/s, per component `holeDv`). Small skin panels at the hit
  fly off as fragments, leaving a real gap, and a dark hole with a scorched ring and torn
  metal petals bent inward is fixed to the skin. Bigger hits make bigger holes, up to
  `maxHoleRadius`, and each component takes at most `maxHoles`.
- **Fast** (22 m/s or more). Parts tear off as before.
- **Shattering** (34 m/s or more). A part that comes off breaks into many small chunks
  instead of one: about 4 m pieces at 34 m/s, down to 2 m at twice that, at most
  `maxChunks` per component. The cockpit with the pilot stays in one piece.

Planes are built in smaller pieces for this: wing and tail skins are grids of panels (strips
about 3 m wide, split front and back on wide chords) and the fuselage barrel is a row of
rings about 3 m long.
Shattered components make more chunks than before (`maxChunks`: wings and fuselage 14,
tails 7, engines 6, gear 3).

**Model detail.** Every plane also gets real-looking small parts from the builder's detail
pass (`geometry.details = false` turns it off): antennas, pitot probes and angle-of-attack
vanes, static wicks on the trailing edges, double-flash white strobes on the wingtips, cargo
door outlines on big jets, wing-root landing lights and flap-track fairings, thrust-reverser
seams and cowl latches on turbofans, nozzle petals on afterburning jets, and oleo struts,
torque links and side braces on the landing gear. Helicopters get door rails, steps, tail
skids, a tail beacon, intake screens and chin lights. Rockets get ring frames and cable
raceways on tanks, turbopumps and feed lines on engines, gimbal rings on the nozzles, RCS
thrusters and a hatch on the capsule, separation bolts on decouplers, segment joints on solid
boosters, solar panels on the probe, and an ogive nose cone.
The tiniest parts (attribute `FineDetail`: panel lines, handles, wipers, rivets and the like)
have no collisions or shadows, are hidden beyond about 1,300 studs (`src/client/DetailLod.luau`)
and are left out of the crash physics, so they cost little. The tests cap every aircraft at
1,400 parts (120 more per engine past four).

Set `breakApart = false` to keep planes in one piece. A wrecked component then stays
attached and collapses instead: wings droop, gear folds and the fuselage sags. Parts come
off only in truly extreme hits, at `Damage.EXTREME_FACTOR` (2.2) times their destroy speed.

### Bending metal (soft-body look)

Two more layers on top, in `src/shared/SoftBody.luau`:

- **Beam bending** (server, everyone sees it). Wings, tailplanes, the fin and the nose and tail
  sections bend like a beam at a hinge just inboard of the hit. The angle builds up over a bend
  zone, so the structure curves instead of snapping. A hit along the beam, like a nose-first
  crash, crushes it like an accordion. Bending adds up to a cap per component, and easy mode
  needs harder hits. This works in every game with no special settings. Override it per
  component with `crash = { bend = { maxBendDeg = 10 } }`, or turn it off with
  `crash = { bend = false }`.
- **Mesh skins** (each client, uses EditableMesh). A dented part is swapped, on screen only,
  for a subdivided mesh of the same shape (box, wedge, cylinder or ellipsoid, 150 vertices).
  Vertices near the hit are pushed in, so panels bow and crease. EditableMesh doesn't
  replicate, so the server broadcasts each dent (`DentFx`) and every client deforms its own
  copy. Collisions still use the original parts. At most 6 skins live per client, and the
  oldest goes back to a plain part when a new one is needed.
  **Turn this on** in Studio under Game Settings > Security > "Allow Mesh / Image APIs". For
  the published game, use Creator Dashboard > Configure > Settings > "Enable Mesh / Image
  APIs". With it off, skins switch themselves off after one warning in the output, and part
  dents and bending carry on.

## Aircraft

Original, unbranded aircraft (the main ones below), smallest to largest (the menu shows them
in this order). All of them pass the same offline flight tests.

| Aircraft | Type | Notes |
|---|---|---|
| Bumble | Vintage biplane | two wings with struts and wires, open cockpit behind a small windscreen |
| Meadowlark 4 | Four-seat trainer | high wing with struts, fixed gear with wheel spats; the default and the gentlest |
| Sprite | Aerobatic stunt plane | rolls very fast; Easy mode still levels it when you let go |
| Ridgehopper | STOL bush plane | giant soft tyres, big flaps, takes off in about 200 m |
| Puffin | Floatplane (amphibian) | lands and takes off on the sea, wheels in the floats for runways |
| Breeze Twin | Light twin | two wing-mounted propellers |
| Silverline 8 | Business jet | engines on the rear fuselage, T-tail, winglets |
| Swiftlet J3 | Jet trainer | tandem two-seat canopy, side intakes |
| Vector X1 | Light fighter | chin intake, bubble canopy with HUD |
| Nightjar T2 | Twin-engine fighter | two canted fins, two nozzles |
| Kestrel 72 | Regional turboprop | |
| Rainmaker | Firefighting flying boat (amphibian) | boat hull, wingtip floats, wheels for runways; scoops 6 t of water from the sea and drops it on wildfires |
| Skylark 90 | Regional twinjet | about 96 seats; a lighter, quicker cousin of the Meridian and the easiest jet airliner |
| Meridian 200 | Narrow-body twin jet | |
| Hauler 4 | Cargo freighter | four turboprops, T-tail, upswept tail with a ramp |
| Horizon 350 | Wide-body twinjet | two giant engines, six-wheel bogies, raked wingtips; an engine failure needs a lot of rudder |
| Atlas 400 | Four-engine jumbo | upper-deck hump |
| Arrowstar | Supersonic-style airliner | delta wing, needle nose, four engines with afterburners (full throttle, gear up); passes Mach 2 above about 1,200 ft, held near Mach 1 right down low. The HUD shows the Mach number |
| Celestia 800 | Double-deck superjumbo | four engines, the biggest passenger jet in the game |
| Colossus 6 | Six-engine heavy-lift freighter | sized like the largest cargo planes ever flown: 87 m wing, 84 m body, six engines, twin tail fins, 28 main wheels. Too wide for the gate stands, so it always starts on a runway |
| Zenith 990 | Giant long-haul twinjet | the biggest twin: 73 m body, 72 m wing with folding tips, two turbofans as wide as a narrow-body's fuselage; an engine failure needs a big boot of rudder |
| Leviathan 8 | Eight-engine giant flying boat (amphibian) | boat hull with a planing step, 97 m high wing with eight turboprops, wingtip floats; lands and takes off on the sea or a runway. Too wide for the gates: starts on the water, or on a runway |
| Twinspan 6 | Twin-fuselage six-engine giant | two 28 m-apart hulls joined by a 117 m wing, the widest in the game; the crew sit in the right hull, each hull has its own tail and gear. Starts on a runway |

The ten helicopters are listed under "Helicopters" above.

Adding one is a data file in `src/shared/Aircraft/` plus a line in `AircraftRegistry`. A new
helicopter is a short spec passed to `HeliKit.make` (see `src/shared/Aircraft/HeliKit.luau`). The
builder reads everything from the config's `geometry` block (see the header of
`src/shared/AircraftBuilder.luau`), and `cfg.assist` can set per-aircraft Easy-mode limits.

## Known limits of this milestone

- Sound uses starter Creator Store IDs; any that fail to load stay silent and are named in Output (see Sound).
- Weather and time of day are chosen per player, so two players can see different wind.
- StreamingEnabled is off so terrain can't vanish under a fast aircraft. The server logs the
  world part count at start (`[World] built N parts`); terrain alone is up to about 15,000
  wedges. Check frame rate on low-end devices before adding more scenery.
- Visual models are blocky placeholders built from parts.
- The Roblox API calls are untyped and unverified in Studio (see `docs/PLAYTEST.md`).
