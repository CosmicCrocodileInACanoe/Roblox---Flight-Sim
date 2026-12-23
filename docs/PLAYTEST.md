# Studio playtest checklist (Milestone 1)

Nothing below has been run yet. Tick each item in Studio, and write down what you saw when an
item fails. Turn on the debug panel with F3 for numbers (IAS, AoA, forces, gear loads).
When an item asks for numbers, record them; don't estimate.

Setup: build the place (`rojo build default.project.json -o build/OpenSkies.rbxlx`), open it,
and press Play. Watch the Output window throughout. Any red error is a fail.

## A. Engine-level checks (things the offline tests can't see)

These are the most likely places for first-run bugs, so check them first.

- [ ] Output shows `[World] built N parts (terrain …, scenery …)` within about 20 s and no
      errors. Write down N and the time.
- [ ] Terrain triangles meet without visible gaps or flipped faces (WedgePart orientation).
- [ ] Runway numbers, signs and gate labels read the right way round and aren't mirrored
      (SurfaceGui and Decal faces).
- [ ] PAPI lights show two white and two red on a 3° final, and turn all red when low.
- [ ] The windsock points downwind and droops in calm weather.
- [ ] The jet spawns on its wheels: no bounce, no sink into the ground, no spin.
- [ ] The character sits in the cockpit seat (`Seat:Sit`), and the character can't be knocked out of it.
- [ ] Network ownership: in a Server view during play, the aircraft is owned by the player
      (Studio: Model > Physics > "Show Network Owner").
- [ ] Control surfaces move the right way: W lowers the elevator trailing edge, D raises the
      right aileron, E moves the rudder right. Gear and flaps animate and end in the right
      place (Motor6D hinge signs).
- [ ] The engine fans spin when the engines run.
- [ ] HUD: the attitude indicator's horizon tilts the right way in a bank (CanvasGroup
      clipping), and speed, altitude, heading and vertical speed tapes all update.
- [ ] Menu: every dropdown works; the Fly button spawns an aircraft; M toggles the menu
      while parked and while flying.
- [ ] Voice callouts (text-to-speech, no IDs needed): dive at the ground with the gear up and
      hear "terrain" then "whoop whoop, pull up"; slow down until the stall and hear "stall";
      fly a normal approach with gear and landing flaps down and hear nothing. If Output shows
      `[Audio] text-to-speech isn't available`, note it: callouts then need recorded clip IDs.
- [ ] ATC chatter: in 3 minutes of flight you hear no more than 9 short transmissions, none
      longer than 15 s. Takeoff gives "eighty knots" and "rotate"; an approach counts down
      "one thousand" to "ten".
- [ ] Sound check: after spawning, Output shows `[Audio] N sounds loaded` (write down N and
      any slot it lists with no working ID). The engines get louder with throttle, and wind
      grows with speed.
- [ ] Alarms: Events menu (J) -> Engine fire rings the fire bell until you press 6, and
      the screen says how to silence it; Wing snaps starts the repeating master warning
      chime, 6 silences it, and a second failure starts it again; Bird strike or Lightning
      gives one caution chime; diving past Vmo starts the clacker; a 50 degree bank says
      "bank angle". Slowing towards the stall starts the stick shaker before the stall; the
      cricket and "stall, stall" join it once stalled. Engaging autoland (3) and moving the
      stick plays the disconnect wail (only once its sound is uploaded). Radio chatter has a
      controller and pilots in different voices.
- [ ] Callouts: an approach with gear or flaps out calls "twenty five hundred", "one
      thousand", "five hundred", "minimums" (200 ft), then "one hundred" to "ten". Landing
      with the gear down and the flaps up says "too low, flaps". Descending just after
      takeoff says "don't sink".
- [ ] Uploaded alarms (docs/ALARMS.md): after pasting the IDs, Output's `[Audio] N sounds
      loaded` line names none of the alarm slots, and the master warning and fire bell loop
      without a gap or click.
- [ ] Sound with every ID empty: no errors or `[Audio]` warnings in Output. With IDs filled
      in: the engine whine rises and falls with throttle, wind grows with speed, the gear horn
      sounds low with the gear up, touchdown thumps, cockpit view sounds muffled, and nothing
      keeps playing after Reset or returning to the menu.
- [ ] Reset (R) respawns cleanly, with no leftover aircraft and no error.
- [ ] Progress: with API services on, fly one landing, leave, rejoin; the Flights and Best
      Landing leaderstats are kept. With API services off, there's a warning and no error.

## B. The 12 mandatory playtests from the directive

1. **Full flight, no rails.** Spawn at an HBR gate. Start the engines, taxi to runway 09,
   take off, climb, turn, cruise to RDV, descend, flare, land, brake and park at a gate.
   Pass if nothing teleports, snaps or moves on rails.
2. **Novice takeoff and landing.** Someone new tries the README's "first flight" steps in
   Assisted mode and then lands from the "4 nm final" spawn. Record how many tries it took.
3. **Stall.** At 5,000 ft, idle the engines and hold full back stick in Simulation mode
   (T). Record the stall speed and angle of attack from the debug panel. Release the stick and add
   power: the aircraft recovers. In Assisted mode, stall protection should soften this.
4. **Flaps, gear, throttle, wind, mass.** Compare liftoff speed and roll with flaps 1 and
   flaps 3; feel the drag from the gear and speedbrake; take off in "Crosswind 15 kt"; and
   compare roll with fuel full and nearly empty. Record what you see.
5. **The fleet (16 aircraft).** For each aircraft in the menu:
   - It spawns on the runway sitting level on its wheels, with no parts floating or buried.
   - Glass looks like glass from outside (tinted, a little shiny), and from the cockpit view
     the windscreen or canopy is see-through but still faintly visible.
   - Jet engines: the intake and spinning fan face forward, the nozzle and cone face back.
     Propellers spin with the throttle.
   - Fighters, trainer and stunt plane: the canopy shows a pilot; fighters have a HUD glass.
   - Bumble: both wings, struts and wires are attached and move together when damaged.
   - Puffin: it floats on the sea, takes off from the water and lands back on it.
   - Hauler 4 and Arrowstar: all four engines spin and show smoke when failed.
6. **Damage.**
   - Land at under 300 fpm: no damage.
   - Land at about 800 fpm: gear is degraded but holds.
   - Land at over 1,200 fpm: gear fails or collapses.
   - Strike the left wingtip on the ground in a steep bank: only the left wing is damaged.
   - Fly nose-first into a building at speed (the "Crash test" spawn): much more damage, and
     the aircraft breaks up.
   - With a damaged wing (sandbox failure "Left wing damaged"): the aircraft still flies but
     needs right aileron.
   - **Breaking apart (default).** Fly nose-first into a building at speed: the nose crumples
     and bends, then the plane breaks up. Wings, engines and tail come off as debris that
     keeps moving and breaks again when it hits the ground.
   - Land at over 1,400 fpm: the gear tears off and the plane slides on its belly.
   - Clip a wingtip hard: the outer wing tears off and the rest of the wing stays on.
   - Set `GameConfig.crash.breakApart = false` and repeat: the plane should crumple,
     droop and stay in one piece.
   - **Bending.** Hit a wingtip hard on a hangar or the ground: the outer wing visibly bends up
     or down and stays bent. A second hit on the same wing bends it further, up to about 28°.
     A nose-first hit into a building shortens the nose (crush) rather than bending it.
     The ailerons should follow the bent wing; if they float in place, report it.
   - **Mesh dents (needs "Allow Mesh / Image APIs").** After a hard hit, look closely at the
     panel that got hit: it should bow inward around the impact rather than move as one
     block. Output must not show `[MeshSkins] off`. If it does, the API setting is off or
     EditableMesh failed; paste the message. Check a second player sees the dent too.
     If faces look inside-out (see-through from outside), report it: the triangle winding
     needs flipping.
   - **Crash feel.** Clip a wingtip on the ground at about 70 kt: sparks, a few shards, and the
     outer wing tears off while the inner wing stays on. The aircraft rolls toward that side.
   - Belly-scrape a building corner: the panels near the contact visibly dent inward and
     darken. Hitting the same spot again dents it a bit more, but it never caves in absurdly.
   - Watch a torn-off wing tumble: it carries on in the direction the aircraft was moving and
     splits again when it slams into the ground hard. A second player sees the same pieces.
   - Look for hitches: the dent re-weld should not jerk the aircraft. If it does, lower
     `GameConfig.crash.maxCrumplesPerSecond`.
7. **Debris.** Crash ten times in a row with the sandbox. Frame rate recovers; debris
   disappears after about 75 s; the debris part count never exceeds 80 (in Explorer,
   Workspace > Debris).
8. **Two cities, two airports, one route.** Fly from HBR to RDV. Both airports have a runway,
   taxiways, an apron, gates, a terminal and a tower, and both cities are visible on the way.
9. **No missing ground.** At top speed and low altitude, fly over the terrain, both airports
   and both cities. No holes or missing geometry. StreamingEnabled is off, so this should hold.
   Also fly across the seam about 18 km east or west of the map centre (x ±64,500) and
   check there are no cracks where the fine and coarse terrain meet.
   **View distance and map edge.** Climb to 3,000 m over HBR: the northern mountains, Ridgeview
   and Harbor City's skyline should all be visible. Fly out past any edge: the land should run
   down into a sea that reaches the horizon. Fly low over Harbor City and its suburbs: windows,
   houses and trees should appear within about 2.5 km and drop away as you leave or climb.
   Graphics quality in Roblox settings limits view distance, so test on a high setting too.
10. **Multiplayer.** Test > Clients and Servers > 2 players. Both fly at once. Each sees the
    other's aircraft move smoothly, with gear and flaps animated. Neither can apply damage to
    the other's aircraft. Grades and rewards appear only for the player who landed.
11. **Performance.** Using the MicroProfiler (Ctrl+F6) and the Developer Console's memory tab,
    record frame time and memory: parked at HBR, over Harbor City at low altitude, and right
    after a crash with debris. State the device you used.
12. **End to end.** Join, pick the aircraft and Airline mode from HBR to RDV, spawn, taxi,
    take off, fly, land, park at a gate, see the results screen, then pick the next flight
    from the menu.
13. **Minimap.** While flying, a round map sits top right under the Controls button and does
    not cover any HUD panel. Check: sea is blue and the coastline matches what you see out of
    the window; both cities are named; each airport shows a runway strip lined up with the
    real runway; your yellow plane points the way you fly; - and + zoom; the middle button
    switches "North up" / "Plane up" (in Plane up, whatever is ahead is at the top and the
    city names stay upright); N hides and shows the map. In Airline mode the destination has a
    gold ring and "Fly here!" tag, and a gold arrow sits on the rim when it is off the map. With
    two players, each sees the other as a blue plane with their name. Note whether the Output
    shows "[Minimap] could not draw the base map", and whether the map looks smooth
    (EditableImage) or blocky (Frame fallback).

14. **Stunts ring race.** Menu: Mode > "Stunts: Ring Race", FLY. You start in the air east of
    HBR runway 09 in the Zephyr R1, heading at a green START ring. Check: 12 orange neon rings
    with numbers are visible (high and low, none buried in the ground or in trees, none in
    the runway 27 approach); the next ring is green and outlined through hills, the one after
    yellow; the arrow at the screen edge points at the next ring and turns into a circle
    marker with a distance when it is on screen; the clock starts at START; a cheer shows
    for each ring; flying past a ring shows "MISSED! +3 s"; FINISH shows the results card
    with time, medal and best time; FLY AGAIN and R restart at the start; touching the ground
    shows "CRASHED!". With two players, both race at once and pass through each other.
    Note any Output errors from StuntsHud or MissionService.

15. **Mach 2 jet.** Fly the Arrowstar from HBR. Full throttle on the runway lights the
    afterburners (orange flames behind the engines, "AB" next to each engine). Climb above
    1,200 ft with the gear up and full throttle: the HUD shows the Mach number next to GS
    and it passes M2.00 within a few minutes. Right down low it should sit around Mach 1. With the
    gear down in the air the flames go out. Note anything that shakes, jitters or tears
    apart at that speed.

16. **Firefighting.** Fly the Rainmaker from HBR. Check: orange fire dots on the minimap and
    "WILDFIRE nn%" labels far away; flames, glow and a smoke column at a fire. Fly south to
    the sea, gear up, touch the hull down and skim at 50+ kt: white spray at the hull, the
    WATER bar says SCOOP and fills in about 12 s; the plane floats level and the wingtip
    floats only touch in a bank. Climb away loaded, fly low over a fire and hold L: a white
    curtain falls and the bar empties in about 3 s. A good hit shows "Direct hit! Fire at
    nn%"; about one more load puts it out (steam, "FIRE OUT", a message to everyone), and a
    new fire appears elsewhere about a minute later. Also land it on a runway on its wheels.
    Note any Output errors from FireService or FlightController.
17. **Realistic surfaces.** In Studio, check Lighting.Technology shows Future and
    MaterialService.Use2022Materials is ticked. Fly low over the map. Check: grass, fields,
    forest and rock show texture and patchy colour (no flat single-colour areas); steep
    faces read as rock; beaches have darker wet sand at the water. On each runway, dark tyre
    smears near both touchdown zones sit under the white markings with no flicker. Houses
    show plaster walls with tile or shingle roofs; some city blocks are brick. On an
    aircraft, tyres look like rubber, grey wing leading edges look like bare metal, and the
    paint has a soft sheen that catches the sun. Note the frame rate before and after if a
    low-end device struggles (Future lighting costs a little more).

## Failures and weather events (J, or the red Events button top right)

In free flight at a few thousand feet in the Meridian 200, open the menu and try each
button. Watch for: Engine fire shows flames on that engine and its N1 drops; Engine
falls off drops the engine away as debris (other players see it too); Wing snaps tears
the outer wing off and rolls you toward it; Tail damage breaks part of the fin or
tailplane; Gear collapse folds one leg (land on it). Tornado: a grey funnel appears ahead
and drifts across your path; fly near it and the aircraft gets pushed, lifted and spun,
and "You're in the tornado's winds!" shows; inside the core parts get dented and torn
off. Lightning: a bolt and a white flash; often an engine flames out, and I relights it.
Bird strike: a flock flies into the nose a second or two later. Strong winds: you drift
sideways and sink in the downburst halfway through. Clear weather removes them; R resets.
Note any Output errors from HazardController, HazardPanel or FlightController.

Systems failures (the menu is wider now, with three columns of failures). At cruise in the
Meridian 200, try each one, pressing Y (Fix all) between them, and check that the AIRFRAME
panel lists it in orange: All engines out stops every engine and I relights them;
Compressor stall makes the thrust and N1 swing, the HUD says ENGINE SURGE, and pulling the
throttle under 40% for 3 s clears it; Reverser opens yaws hard toward one engine until you
throttle back; Throttle stuck keeps N1 put when you move the throttle; Trim runaway shows
TRIM creeping to +/-1.00 and the nose follows; Spoilers deploy shows SPDBRK 100%; Split
flaps then F rolls the aircraft; Wing icing stalls earlier; Bad airspeed freezes the speed
tape, then climb and it reads high; Cabin pressure at 15,000 ft shows CABIN ALTITUDE, and
after ~40 s HYPOXIA and the screen darkens until you descend; Autopilot fails disconnects
autoland (3) and refuses to re-engage; Brake failure (after landing) shows BRAKES FAILED
and B does nothing; Steering failure on the ground stops the nose wheel turning.

17. **Rudder and Free mode.** In the Meridian 200 at cruise in Easy mode, hold Q for 4 s:
    the nose swings left and keeps going left (a slight bank into it is fine), with no
    back-and-forth wobble. Let go: the nose eases back in about a second and the wings
    level. Press T until the HUD says FREE. Roll hard right and let go: the aircraft
    rolls faster than in Easy and stays at the bank you left it; keep rolling and it goes all the way round, and it holds inverted,
    turning without you having to pull. Pull up and let go: the nose stays where you left
    it. Flaps, gear, throttle and brakes behave exactly as in Easy. Then right-drag the
    camera to look sideways, let go and wait: after 10 s it drifts back behind the aircraft
    (also in the cockpit view).

18. **Craters and Fix all.** Fly the Meridian 200 into open ground at speed. There is a
    fireball (nothing is thrown about by it) and a crater: dark pit, earth rim, smoke. A
    second player sees the same crater. Crash into the sea: splash, no crater. Press Y (or
    the green Fix all button): the aircraft is whole again where it lies (stood up on its
    wheels if it was on its side), the debris is gone, and there is no respawn: no camera
    jump, no menu. In flight, use the Events menu to snap a wing and set an engine on fire,
    then press Y: the wing is back, the fire is out, the engine runs, and you keep flying
    at the same speed, height, throttle and camera view. Any mission keeps going.
    Pressing Y again within 2 s does nothing. Ditch a Puffin or the Meridian in the sea and
    press Y: it comes back on the surface, not on the seabed. Start Strong winds, press Y:
    the wind keeps blowing after the fix.

19. **Reset (R).** Fly off from a runway, press R in the air: you are back at the start,
    seated, and the aircraft moves when you add throttle (it must not stay frozen). Crash,
    press R: same. Fly out over the sea and dive until "Aircraft lost": press R and you get
    a new aircraft (before, R did nothing then).

19. **Arrowstar at Mach 2.** Take the Arrowstar up past 20,000 ft at full throttle, gear
    up. The HUD passes M2.00 and the aircraft is never reset for "impossible speed". After
    take-off, raise the gear (G) and look underneath in the chase view (right-drag): the
    main legs fold up between the engine pairs, not into them.

17. **Autoland.** In a few aircraft (Meadowlark 4, Meridian 200, Celestia 800, Arrowstar),
    fly 10 to 20 km from an airport at a few thousand feet and press 3. Check: the HUD says
    AUTOLAND and what it is doing, it lines up with a runway, gear and flaps come out, it
    flares, touches down gently on the centreline, brakes to a stop and says so. Try it from
    past the runway flying away too. Moving the stick hands control back.

18. **Rainmaker refills and fire distances.** Empty the tank on a fire, press 1: the WATER
    bar fills at once. Empty it again and press 2: it flies to the sea, lands on the hull
    (gear up), the bar fills, it takes off and climbs out and hands back. Each WILDFIRE label
    shows a distance under it that counts down as you fly toward it.

20. **Emergency services on land.** Crash the Meridian 200 into open ground near Harbor
    City. Check: the message says fire trucks, ambulances and police are coming; within
    about 10 s police cars, then fire trucks, then ambulances drive in (not through the
    wreck), park round it facing it with red/blue/white lights flashing, and the fire trucks
    spray water onto it. In the chase view you see them drive in from the far side of
    the wreck, not from behind the camera. A second player sees them too. Wait five
    minutes: they are all still there, lights flashing, and the fire trucks give the wreck
    a short spray every 45 s or so. Press R (or Y): they disappear.
    Evacuation, in the same crash: about 3 s after the call the exits open on both sides
    (two doors and an over-wing exit each side on the Meridian), each with a dark doorway,
    the door swung out and a yellow slide that grows out to the ground. People slide down
    one after another, walk to the back of the ambulances and wait there, then get in
    (4 per trip). A loaded ambulance drives off, the HUD says "Ambulance away to hospital
    with N (X of 180 taken)", and it comes back about half a minute later for more. At the
    end: "Everyone is out: all 180 taken to hospital." Check that nobody slides down into
    the ground or floats in the air, and say if a slide ends up on the wrong side when the
    wreck lies on its side or upside down. Try a Sprite crash too: one person climbs out.

21. **Crash into the sea.** Dive the Meridian into the sea off Harbor City. Check: the wreck
    floats (it does not drop to the seabed at once), the HUD says SINKING with a countdown,
    boats sail out and two helicopters circle overhead, and by 60 s the wreck is under the
    water. Press Y while it is sinking, and again after it is gone: it comes back whole on the
    surface each time. Press R: new aircraft, crews gone.

22. **Ditching.** Land the Meridian 200 (or Kestrel 72, or Meadowlark 4) gently on the sea.
    Check: "Ditched!" message; about 4 s later orange life rafts appear beside the fuselage;
    rescue boats and a ferry arrive; each raft moves to a boat and the HUD counts rescued
    passengers until "all rescued"; the aircraft is half under at about 20 s and gone at
    60 s; then the boats sail away. Do the same in the Puffin and the Rainmaker: they float,
    no message, no boats.

23. **Water start.** Pick the Puffin, then the Rainmaker: Start at already shows "On the
    water" (the default), and the runways are still there if you cycle it. Check: you start floating level on the sea (not under it, not in the air),
    engines running; full throttle takes off. Landplanes don't get this option.

24. **Debris stays until Fix all.** Crash the Meridian 200 hard on open ground so it
    breaks up. Wait two minutes: the pieces are still there. Press R: you get a new
    aircraft and the old wreck and pieces are still lying there (nobody is sitting in
    them). Crash again, then press Y: your new aircraft is fixed and all your debris and
    old wrecks are gone. A second player's debris is not touched.

25. **Fire and explosions.** In the Meridian 200, Easy mode:
    - Clip a wingtip on the ground at speed: the outer wing tears off.
    - Belly-land hard at about 150 kt: parts break off and catch fire, with flames, black
      smoke and a glow, and the fire stays on the pieces.
    - Dive into open ground: the plane breaks apart, burns and explodes, and leaves a crater.
    - Hit the ground at a gentle angle but fast enough to wreck it: it burns without
      exploding.
    - A normal landing, even a firm one at about 600 fpm, still breaks nothing.
    - Press Y: the fires are gone with the damage.

26. **People on foot.** Spawn at a Harbor City gate and look out at the terminal: ground
    crew in orange or yellow vests walk the apron edge, and from the landside (where you
    spawn on foot) travellers walk the plaza, some pulling suitcases. Fly low (under about
    250 m) over Harbor City and any town: people walk the sidewalks and cross the streets,
    sometimes stopping. Climb above about 250 m: they disappear. Taxi quickly toward the
    crew: they run away. Check the frame rate does not drop near them (`Shift+F5`).

27. **New towns.** On the home landmass there are now 13 places: Ashford (a mid-size city south-east
    with towers), Fairfield, Riverton, Millbrook, Oakdale, Sunvale, Stonebridge and Cedar
    Falls as well as the old ones. Fly to a few: each sits on flat ground with houses round
    it, every town has a water tower, and country roads run out to them from the highway.
    No town sits on an approach path.

28. **Dents, holes and shattering.** In the Meridian 200, Normal mode:
    - Clip a wingtip on a building at low speed (about 100 kt, gentle angle): dents and a
      hole or two with torn edges bent inward, a few small panels fly off, and the wing
      stays on. Look through a hole: you can see into or through the wing.
    - Belly-land hard at about 150 kt: the wings and tail stay on, dented and holed; engines
      may shear off.
    - Dive into open ground at 250 kt or more: the plane breaks into many small pieces (not
      a few big ones). The cockpit stays whole. Frame rate recovers after a few seconds.
    - Repeat the dive several times without Fix all: old pieces go first and the server
      stays smooth (`GameConfig.debris` caps).
    - Press Y: holes, fragments and chunks are all gone.
    - Look closely at the pieces from the 250 kt dive: wing pieces are torn triangular
      skin with green/grey ribs and a spar showing between top and bottom skins, body
      pieces are curved plates with a broken frame and stringers sticking out, and the
      nose is curved plates, not a smooth blob. Nothing is a plain block or cylinder the
      size of the original part. Bits of skin are scattered around the main pieces.
    - Tear an outer wing off at about 200 kt (a tip into a hill): both the torn-off piece
      and the stub left on the plane have a ragged edge, and the plane still flies the same
      way as before this change with the stub (the new pieces carry no mass).
    - Check the frame rate in the seconds after a full-speed dive in the Colossus 6 and
      report it, with and without other players nearby.

29. **Throttle at 0% (Arrowstar).** Pick the Arrowstar, Easy mode, and fly level at about
    250 kt. Pull the throttle to 0%: the HUD says THR 0%, the engines drop to idle and the
    aircraft slows down. Only when it gets close to the stall does Easy mode add power,
    and then the HUD shows the real setting with AUTO after it (for example THR  45%  AUTO).
    The speed floor never lights the afterburners. On the runway at 0% with the brakes off,
    the Arrowstar (and the other airliners) stays put instead of creeping forward.

30. **New aircraft.** Pick each of Skylark 90, Horizon 350 and Colossus 6 and check that
    it looks right on the runway (engines, gear and tail sitting on or under the right
    surfaces, nothing floating), takes off, flies and lands. Colossus 6: six engines show
    as two columns of three bars on the ENGINES panel; it is offered runway starts only
    (its wing is too wide for the gate stands). Damage it and check the damage list
    names its engines Engine 1 to Engine 6.

31. **World regions.** In the menu, step through **Airport**: there are 22 (item 33 covers
    the 15 newest), and each
    region airport shows its region in brackets with a description in the tip line. For
    each of Sunreach (desert), Edelweiss Valley (mountains), Coral Cay (tropical), Lumina
    Bay (mega-city hub) and Frostholm (Arctic), start on a runway and check:
    - The land around the airport is there when the flight starts (each region is built
      the first time someone picks it or flies near it; see item 33).
    - The ground looks right for the region: sand and red mesas, meadows and pines under
      snowy rock, white beaches with turquoise shallows and palms, green hills behind a
      tall skyline, snow and dark rock with icebergs in the fjord.
    - The sky tint changes as you fly in, and the HUD says "Welcome to ...".
    - Take off and land again on both runway ends: nothing pokes through the runway, and
      the approaches (including the valley approach at Edelweiss) clear the terrain.
    - The minimap shows the region and its town.
    - Look for jitter on the ground at Sunreach and Frostholm, the two airports furthest
      from the world's centre (just over 40 km). Report any shaking.

32. **More weather and hazards.** In the menu, step through **Weather**: 16 weathers,
    then Random (changes) and Rotating (cycles). Start on a runway and check:
    - Light rain, Heavy rain, Thunderstorm, Hurricane: rain streaks fall around you on the
      ground and stream past in flight (at 250 kt too); the sky darkens. In the
      Thunderstorm, bolts hit the ground near you every minute or so, and now and then
      one hits the aircraft.
    - Snow and Blizzard: flakes drift with the wind, the picture turns cold blue, and in
      the Blizzard "Ice is building on the wings" shows within a few minutes of flying.
    - Hailstorm: white stones fall and small dents appear; nothing falls off.
    - Sandstorm: brown blowing sand, an orange tint, and below 1,500 m an engine
      eventually loses power ("Sand in the ...").
    - Thick fog: you can barely see the runway from the threshold.
    - Climb above about 3,000 m in any of them: the rain or snow stops.
    - Rotating: the HUD says "The weather is changing: ..." every 3 minutes and the change
      blends in over about 30 s. The Events panel (J) shows "Rotating weather: ..., changes
      in m:ss". Random does the same at 2-5 minute intervals with a random pick.
    Then try the new buttons in the Events menu (J) in the Meridian 200 at a few thousand
    feet: Wind shear (a dark rain shaft ahead; flying under it you balloon, then sink hard,
    and WINDSHEAR shows), Hailstorm, Severe turbulence (strong shaking and bumps for 30 s),
    Volcanic ash (fly into the brown cloud: the engines lose power, then flame out; leave
    the cloud and relight with I), Dust storm and Waterspout (try it over the sea and over
    land). Clear weather ends them all. Watch for frame-rate drops with heavy rain at
    high speed, and note any Output errors from WeatherController or HazardController.

33. **Fifteen more regions, built on demand.** In the menu, step through **Airport**: there
    are now 22. Then:
    - Pick a far one you haven't visited on this server (for example Whitepan Salt
      Flats) and start on a runway. Check: a message says the region is being built, and
      the flight starts a few seconds later with the land, airport, town and trees there.
      Note how many seconds it took.
    - From Harbor City, fly toward Calarocca (south across the sea, about 30 km).
      Watch the horizon: the island should already be there by the time you can make it
      out through the haze. Report if land pops in close up.
    - At each new region you get to, check the ground looks right for its theme: red
      canyons and buttes (Redstone), a port city skyline (Port Meridian), olive hills and a
      big rock (Calarocca), green fields and cliffs (Emerald Isles), little islands round a
      turquoise lagoon (Azure Atoll), pine forest and lakes (Loonwater), white ice with
      black peaks (Polaris), giant peaks around a high valley field (Summit Shelf), green
      limestone towers (Jadepeak), white salt ringed by brown mountains (Whitepan), golden
      grass with acacias and a snowy mountain (Kalara), red earth and a big red rock
      (Redheart), jungle and muddy channels (Verdant Delta), black lava and a steaming
      volcano (Emberfell), and wheat fields with silos (Goldfield).
    - Take off and land on both ends at Summit Shelf (high and walled in) and Calarocca
      (the rock beside the runway): the approaches should clear the terrain.
    - Look for jitter at the far ring (Kalara, Whitepan, Jadepeak and Redheart, 75 to 85 km
      out). Report any shaking, and compare it with Sunreach.
    - Press F9 and check the server log has one "[World] built ..." line per region you
      visited, and none for regions nobody went near.

34. **Fifteen more aircraft.** Step through the aircraft in the menu: there are 35. For
    each new one (Sunglider, Wren 172, Redline, Hoverhawk V1, Starlance F4, Gyrfalcon F2,
    Stormcrest I25, Wraith S5, Heron TR, Nightstreak R3, Whitecrest XB, Comet XR, Crosswind
    X9, Hushdart X, Sonicjet 55) spawn on a runway and check it looks right (wheels on the
    ground, nothing floating or poking through, propellers and fans spinning, control surfaces
    moving), then take off, fly a circuit and land. Things to look at in particular:
    - Sunglider: the 72 m wing does not clip the runway edge lights badly or fall through
      the ground; it flies at about 60 kt and gusts rock it but don't flip it.
    - Crosswind X9: the wings sweep forward (tips ahead of the roots).
    - Hushdart X: the engine sits on top of the body; the long nose blocks the view ahead
      in the cockpit camera (that's intended).
    - Comet XR: the four rocket bells glow and the flame grows with the throttle; full
      throttle burns the fuel in a few minutes.
    - Whitecrest XB: six exhaust flames at full throttle.

35. **VTOL (Hoverhawk V1 and Heron TR).** On a runway, start the engines, press 5 three
    times: the nozzles (Hoverhawk) or the rotors (Heron) swing down and the HUD shows
    `NOZZLES 90` or `ROTORS 90` and `HOVER`. Push the throttle above the middle: it lifts
    straight up. Lever in the middle: it holds height with no drift. Stick forward: it
    creeps forward and stops when you let go. A/D or Q/E turn it on the spot. Lever below
    the middle: it comes down gently and settles on its wheels. Then fly away: climb to
    about 100 ft, press 4 (two thirds), let it speed up past 100 kt, press 4 again, gear up,
    press 4 a last time: it flies like a normal plane. Slow down and press 5 in steps to
    come back to a hover. The on-screen buttons (U) show HOVER THRUST DOWN / UP for these
    two. In any other aircraft, 4 and 5 just show a message.

36. **Top speeds.** Nightstreak R3: climb to about 11 km, full throttle: it passes Mach 3.
    Comet XR the same. The server must not reset either of them for "impossible speed".
    At full throttle right down low (1,000 ft) they stay below about Mach 1.5 and stay
    steady. Watch the frame rate and that the ground streams in fast enough at Mach 3.

37. **Helicopters: rotors and take-off.** Pick the Dragonfly H1 on a runway. Press I: the
    main rotor and the tail rotor start turning slowly and speed up over a few seconds (check
    the tail rotor spins about the sideways axis, the main rotor about the vertical one, and
    nothing wobbles or flies off). HUD: `ROTOR` climbs to 100%. Push the throttle above the
    middle: it lifts straight up, level. Put the throttle back to the middle: it holds the height.
38. **Helicopters: flying.** Hold W: the nose tilts down about 20 degrees and it speeds up to
    roughly its cruise speed without losing height. Let go: it levels. Hold S: nose up, it
    slows down; let go when slow and it stops and holds the spot. A / D at speed: it banks and
    turns. Q / E in the hover: turns on the spot. Throttle below the middle: it comes straight
    down and touches down gently with no damage.
39. **Helicopters: all ten.** Repeat 37 for each one and look at it from outside: the Whirlwind
    X10's two stacked rotors turn opposite ways and its pusher prop spins; the Packhorse C9's
    front and rear rotors turn opposite ways; the Titan T8's seven blades; skids sit flat on
    the ground on the skid types (Dragonfly, Wasp, Kingfisher, Lifeline, Mule).
40. **Helicopters: emergencies.** Hover the Wasp H2 at about 1,000 ft. Events (J): "All engines
    out". It should come down at about 2,000 fpm (not fall), the rotor stays above about 80%,
    and near the ground it pulls up and lands hard but in one piece. Then "Wing snaps" on a
    helicopter: TAIL ROTOR LOST, and it spins. With the Kingfisher H3 (two engines), "Engine
    fire" on one: it keeps hovering.
41. **Helicopters: autoland.** Fly the Mule U7 at speed, press 3: it slows down, stops, comes
    straight down and sets the parking brake. Move the stick during it: you get control back.

42. **Sky darkens with altitude.** In daylight (menu time of day: noon), take a fast jet
    (Sonicjet 55 or Nightstreak R3) and climb steadily, looking up and ahead from outside.
    Below about 8,000 ft the sky looks as before. At about 36,000 ft it should be a clearly
    deeper blue, darkest overhead, with a lighter blue band at the horizon. By 60,000 to
    65,000 ft it should be nearly black overhead with stars, the sun still bright with a glow
    around it, and the ground below sharper (less haze). Check: no visible seams or flicker
    between the dark panels while turning the camera fast; nothing dark covers the ground; at
    night nothing changes (the normal night sky and its stars); coming back down, the sky
    lightens again. Also check the frame rate doesn't drop up high.

43. **Rocket workshop.** Menu → ROCKETS. Click each ready-made rocket at the top: the
    preview spins, the stack fills in, and the numbers below say it can reach space (and,
    except the Space Hopper, orbit). Select a part, click a colour: it changes in the preview.
    Add a Large tank (huge) under the pod of the Space Hopper: "Too heavy to lift off" and
    LAUNCH refuses. BACK returns to the menu.
44. **Launch.** Pick Orbiter, LAUNCH!: you appear on the pad at the space center island
    (south coast, east of Harbor City) beside a red service tower, seen from the side. Your
    character is hidden. Space must not make you jump out. Press Space: flames and smoke
    under the engine, the rumble, liftoff. Hold D briefly: the rocket leans toward the right
    of the screen and holds that lean when you let go.
45. **Staging and space.** Keep going: when the first stage runs dry press Space: the stage
    falls away (visible as debris) and the upper engine lights with a bigger, paler flame.
    Above 12 km the screen blinks and you see the planet below with continents and clouds, a
    black starry sky and the sun. "YOU REACHED SPACE!" at 30 km. Check the planet looks round
    and is not cut off, and the rocket isn't inside it.
46. **Autopilot to orbit and home.** Relaunch (R), press 1 and wait: "ORBIT!" after about
    3 minutes. The orbit map shows a closed loop. Press . a few times: time speeds up and the
    planet turns under you. Press 2: it turns round, burns, falls back, glows with re-entry
    heat, drops the spent stage, opens the parachute, and you land in the sea near the island.
    Touching down shows no message and no panel: the HUD's WHERE reads "at sea" and the
    RELAUNCH (R) and WORKSHOP (M) buttons on the right both work.
47. **Crash and other players.** Launch the Speedy Probe (no parachute) and let it fall back:
    explosion and a "FLIGHT OVER" panel (it never says "crashed"); FLY AGAIN and WORKSHOP on
    the panel both work. With a second player: both rockets stand side by side on the pad,
    each sees the other's flames and parachute. Fly a plane after a rocket (menu → FLY): the
    rocket goes away and the plane works normally.
48. **Land and take off again.** In the workshop build parachute (large), pod, small tank,
    Climber 130 engine and fins. Launch, press Space, and after about 3 seconds press X
    (engine off) and P (parachute). It floats down and touches down with no message. Hold
    Shift (or press Z): it lifts off again from where it landed, and the parachute can be
    armed again with P for the next landing. Burn the tank dry and land again: now the
    engine can't lift it, and it just stays put.

## Hangar (build and paint your own plane)

1. Menu → **HANGAR**. The shed appears, lit, with a white trainer on the floor; the menu is
   gone, the character doesn't wander off. Right-drag turns the view, the wheel zooms, the
   camera never leaves the shed.
2. Parts tab: click each nose, body, wing, tail, engine and gear option. The plane on the
   floor rebuilds within a moment each time and nothing floats loose. Body length + / −,
   wing size and tail size change it visibly. Engine counts that don't apply are greyed.
3. The yellow (centre of mass) and blue (centre of lift) balls sit on the plane. With
   Auto-balance on, the blue one stays a little behind the yellow one. Press Position + / −:
   Auto-balance turns off, the balance bar moves and the text warns when tail-heavy.
4. Paint tab: click the left wing on the plane: it gets a yellow outline and "Left wing" is
   picked. Click red: only the left wing turns red (control surfaces a shade darker). Try an
   engine, the fin, the stripe and the tail logo. "Paint the whole plane" works.
5. Start from → each of the 21 designs loads and looks right: the Seaplane has two
   floats, the Biplane two stacked wings and a two-seat canopy, the Electric an H-tail and
   forward-swept wings, the Six-engine giant three engines under each wing. With the Biplane,
   only "Low wing" can be picked.
6. Type a name, press **SAVE**: "Saved ...". Press BACK: the menu shows your plane first in
   the aircraft list, with its card (name, "Built in the hangar").
7. **FLY IT!** with the Trainer: the menu opens with it picked. FLY: it spawns on the runway in
   your colours, takes off around the take-off speed the hangar showed, flies and lands.
   Repeat with the Airliner and the Jet fighter. Fly the Seaplane onto the sea, take off from
   the water again, then land it on a runway with the wheels down (G). The Electric is
   near silent and its fuel never goes down.
8. Open the HANGAR while flying: the flight ends, you respawn at the terminal and the
   hangar opens with your saved design.
9. Two players: player B sees player A's custom plane in A's colours; crash it: it breaks
   apart like any other aircraft.
10. Rejoin (published place with API access): your design comes back in the hangar and the
    menu.
11. Materials: pick the Wings group, then Steel: the wings turn shiny metal, the weight
    goes up and Airframe strength changes. "Build the whole plane from this material" with
    Carbon fibre: the plane gets lighter and looks woven; paint a part, then "Bare material"
    brings the material look back. Crash a carbon plane and a steel one at the same speed:
    the carbon one shatters into more pieces, the steel one dents and holds together longer.
12. Engines: fly the Warbird (radial rumble), the Open-rotor liner (propfan), the Pulse
    racer (a buzzing pulsejet) and the Ramjet dart: the ramjet is weak on the runway, the
    HUD shows RAM, and past Mach 1 it pulls hard with a roar and a flame.
13. Add-ons: tick each one. Tip tanks and winglets can't both be on; the Biplane can't have
    either. The belly tank and tip tanks are drawn, canards sit near the nose and make
    the nose lift sooner on take-off, and X opens the airbrakes.
14. Rocket workshop: pick a part, then Stainless steel: the part shines and the row says
    "(Stainless steel)", the mass goes up. Build with the adapter tank, the aerospike, four
    side boosters, the big solid booster and big fins: each draws right, the four boosters
    sit evenly round the rocket and drop off together.

## Realistic models and the new jumbo planes

1. Spawn the Meridian 200, Celestia 800 and Wren 172 and walk round them (or use the
   outside camera): antennas on top and underneath, probes by the nose, static wicks on the
   trailing edges, white strobes on the wingtips flashing twice about once a second, gear
   legs with oleo struts and torque links. Nothing floats off the skin or pokes through it.
2. Spawn the Zenith 990: two huge engines, wingtips with a fold line. It takes off within
   the runway and needs lots of rudder with an engine failed (Events menu).
3. Spawn the Leviathan 8: eight propellers all spin, it starts on the water (no gate
   choices); take off from the water, land on a runway, then land on the sea again.
4. Spawn the Twinspan 6: two fuselages, the cockpit view is in the right-hand one, both
   tails move with the controls, both sets of gear retract (G). It starts on a runway.
   Crash it into the sea: the evacuation slides and rafts appear beside the hulls, not
   between them or inside the wing. Press C through the views: the wing camera looks out
   of the left hull's side, and the tail and belly cameras sit on the right (crew) hull.
   At a gate, the airstairs and bus go to the left hull's outer door; / at altitude jumps
   out of that door, clear of both hulls.
5. Crashes: clip a wingtip on a building at moderate speed: only the tip comes off. Hit
   much harder: the whole outer wing goes. A nose-first crash can knock the nose cone off
   while the cockpit stays in one piece. A fast crash breaks the plane into more, smaller
   chunks than before.
6. Rockets: build the Heavy Lifter in the workshop: tanks show ring frames and a cable
   strip, engines show a turbopump beside the bell, the capsule has RCS thrusters and a
   hatch. Stage it: every detail leaves with its own stage.

## Boarding, ejecting and camera views

1. **Boarding at a gate.** Menu → Meridian 200 at a gate → FLY. The front left door is open
   with airstairs against it, a white and blue bus is parked off the left side, and people
   walk from it, climb the stairs and vanish into the door. The HUD says "Boarding: 179
   passengers..." and counts up every 10 s, then "Boarding complete: all 179 on board".
   Nothing in it can be bumped into, and the aircraft doesn't move or take damage.
2. **Boarding cut short.** Start again, and as soon as people are walking, release the
   parking brake (P) and taxi: within a couple of metres everything vanishes and the HUD says
   "Doors closed early: N of 179". Repeat on a runway start, and with the Wren (one or two
   people climb in, no stairs) and a fighter (no boarding at all).
3. **Camera views.** In flight press C seven times: Chase, Cockpit, Wing view, Tail camera,
   Belly camera, Tower, Free camera, and back to Chase; the HUD names each. Wing: the left
   wing out to its tip from beside the fuselage. Tail: from above the fin looking forward
   along the roof. Belly: the ground going by, the gear coming down when you press G. None of
   them is inside a part (nothing should vanish or look hollow). Free: right-drag all the way
   round and underneath; turn the aircraft and the view stays put; the wheel zooms far out.
   Check a big jet, a fighter, a helicopter and a hangar plane.
4. **/ does not open the chat while flying** (the chat key moves to ' in flight and back to /
   on foot). If it does, report it: that's the one thing here that depends on Roblox's chat.
5. **Eject from a fighter.** Starlance F4 in the air at about 3,000 m, press /. The canopy
   flies off, you shoot up on a grey seat, then fall face-down. The altimeter at the top
   counts down and does NOT open anything by itself (it turns amber at 900 m, flashing red at
   350 m). Press Space: the orange and white canopy opens from the middle out, the seat drops away and you hang
   upright. W A S D steers. Press C: the view swaps to your aircraft, which flies straight for
   a few seconds, then banks into a spiral and crashes (fire trucks come). C again: back to
   you. Land: "You landed safely!", you can walk, M and R work.
6. **Jump out of an airliner.** Celestia 800 at cruise, press /. You appear outside the front
   left door, the aircraft doesn't hit you, you free-fall, and the parachute stays packed
   until you press / or Space. Try once without opening it: you hit the ground, the message
   says you didn't open it, and you respawn at the terminal.
   The airliner flies on and crashes within a couple of minutes.
7. **Helicopter and the ground.** Hover a Mule U7 at 100 m, press / and straight away press
   Space: out of the door, the parachute opens after about a second and a half, the helicopter falls and crashes. Parked at
   a gate in any aircraft, press /: you climb out next to it (no parachute) and it stays
   parked.
8. **Back to flying.** While still under the canopy press R: you're back in a fresh aircraft,
   no parachute left on your back, the flight controls work. Eject over the sea: you splash
   down and swim.
9. **Slides after a crash.** Belly-land an airliner hard on grass so it slides a long way and
   breaks up (or press J → Wing snaps near the ground). The slides don't come out until the
   wreck has stopped; then they come out of the doors (not behind the aircraft) and the
   passengers slide down them. A door on a broken-off nose or tail stays shut.
10. **Boarding after a restart.** Meridian 200 at a gate → FLY, let boarding finish, take off,
    climb to a few thousand feet at speed and press R. Back at the gate, the bus and stairs
    are there again and people walk across and board ("Boarding: 179 passengers..."), not
    "Doors closed early: 0 of 179". Repeat by crashing first and pressing R, and by opening
    the menu (M) and pressing RESPAWN, on a runway start as well as a gate. Boarding sets
    the parking brake; the doors only close once you release it (P) and taxi.
11. **Parked means parked.** Every ground start (gate or runway, FLY, R, M → RESPAWN):
    the PARK BRAKE button is lit red and the aircraft does not move at all, even with the
    engines at idle, on any aircraft. Full throttle with the brake on still holds it.
    Press P: it rolls. Set P again while rolling slowly: it stops dead. Each time: the aircraft sits still on the tarmac
    (no hopping or jolting), and the panel's throttle and ENGINES buttons match what the
    engines are really doing from the first second.

## Skydiving (the SKYDIVE button)

1. **Getting on.** Menu → 🪂 SKYDIVE. You're sitting in the cabin of a Kestrel 72, the panel
   at the top says what the pilot is doing ("Boarding: take-off in 20 s", "Climbing...") with
   a red light, and the camera follows you. Press it again from the air, mid-flight in your own
   plane, and under a parachute: each time you end up on a plane, and nothing of your old
   flight is left (no HUD, no flight keys).
2. **Smooth ride.** The plane rolls down the runway, lifts off, climbs and banks round the
   pattern without jerking or stuttering (watch from inside and from a friend's view if you
   can). The engines drone. Space does nothing; / does not open the chat (the chat key is ' ).
3. **Green light.** At 3,000 m on the straight run over the runway, the light by the door and
   the panel turn green: "GREEN LIGHT: jump now!". Press / or J: you're outside the front left
   door, falling, the plane flies on. The parachute does NOT open until you press / or Space.
   C watches the plane fly away and land.
4. **Too low / on the ground.** Just after take-off, / says "Too low to jump!". Rolling on
   the runway: "Wait until the plane stops". Parked (boarding or back after landing): / climbs
   out next to the door, on the ground.
5. **The Board prompt.** Walk up to a parked plane's front left door while it's boarding: the
   "Board" prompt appears and sits you inside. It disappears when the plane taxis.
6. **Several players.** Up to 10 per plane; when one is full the button puts you on another.
7. **Back to flying.** On the plane, press M → FLY: you get your own aircraft as usual, and
   you're not thrown out of the skydive plane into the sky.

## Realistic cockpit alerts

1. **Pull up.** Dive at the ground from 3,000 ft with the gear up: "whoop whoop, PULL UP" in
   the American male voice, repeating with no gap. Upload `gpws_whoop.ogg` (docs/ALARMS.md)
   for the new whoop.
2. **Windshear.** Menu → hazards → Wind shear, fly the approach through the microburst below
   1,500 ft: "Windshear. Windshear. Windshear." (after the two-tone siren once
   `windshear_siren.ogg` is uploaded). It must not go off in ordinary gusty wind.
3. **Overspeed.** Dive past the red line: the clacker, plus "Overspeed. Overspeed." every few
   seconds until you slow down.
4. **Caution terrain.** Fly level at 1,000 ft toward a mountain, gear up: "Caution, terrain"
   first, then "Terrain. Terrain.", then "Pull up".

## Airlines, detail and riding as a passenger

1. **Airline.** Menu → Airline: step through a few and FLY a Meridian 200. The colours change
   and the airline's name is on both sides, right way round, above or below the windows. A
   fighter shows "No airline flies this one".
2. **Detail.** Walk the free camera around a parked jet: panel lines, doors, wipers, antennas,
   gear struts. Nothing floats or flickers. Fly away in the tower view: the tiny parts vanish
   only when too far off to notice.
3. **Frame rate.** Shift+F5 (Stats) with a big jet at a busy airport, against the last version.
4. **Passenger.** Menu → You are: A passenger → FLY. You sit in the cabin by a window and see
   the wing. Everyone boards, then the captain takes off without you touching anything, and
   lands and stops at the destination.
5. **Events as a passenger.** In the air press J: fail an engine, then all of them. The captain
   carries on, then glides. Y fixes the plane and the captain flies on.
6. **7 takes the controls**, in the air: the plane keeps its throttle and you fly it. 7 again
   hands it back. The on-screen buttons come and go with it.
7. **The seat.** C steps round to "Passenger seat". The cabin moves with the plane without
   shaking, the hull does not show through it, and leaving the view puts the hull back.
8. **Small aircraft.** Same in a Wren 172 (the seat next to the pilot) and a helicopter.

## C. Report back

For each failing item, note the item number, what you did, what happened, the Output text,
and a screenshot if it's visual. That's enough for me to fix it.
