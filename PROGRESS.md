# Astrosol progress

Tested with Godot 4.8.stable.official (`C:\Users\Jacob\# Utilities\@@@LocalInstall\Godot\Godot_v4.8.exe`). `application/config/features` is `4.8` and Forward Plus. The voxel addon requires Godot 4.4.1 or newer.

## Deeper moon, shelter, light, sound

`balance.cfg` is now `world`, `time`, `player`, `temperature`, `radiation`, `light`, and `audio`, with a comment on every key. Gravity is **5.0** in that file and in project settings. The player applies `Balance.gravity` and jumps at **4.8** m/s (about 2.3 m, shorter hang time). Fall damage is still 9 m/s and scale 4.

The solid column is about **150** blocks. Layers are regolith, basalt, gabbro, peridotite, then a flat bedrock floor that mining cannot remove. Craters come in four overlapping tiers and cannot reach bedrock. Chunk requests use sphere radius **120**, clamped to a box whose corners stay inside that sphere.

Surface temperature is about **170°C** in sun and **-160°C** at night (0.8 AU), plus giant warmth. A clear ray to the sun or the gas giant keeps that body's full horizon gain for heat and rads. A blocked ray samples a short fan (`shade_rays` **8**, out to `shade_radius` **8** blocks). Residual stays full at or below hit fraction `shade_open` (**0.10**) and smoothsteps to 0 at `shade_full` (**0.55**). A pillar in the open keeps most of that body's heat and rads. A closed pocket keeps none. Uraninite is unchanged. Dose math is unchanged (sun 7 rad/s, gain 0.10, recover 0.20).

A roof still blends toward **-20°C** over about 20 blocks of cover. A tight shaft does too: depth is the generator surface minus the chest cell, and a tight ring (`shaft_enclosure_full` **0.85**) eases from the sky temperature to underground across **12** blocks (`shaft_blend_distance`). A wide quarry (enclosure below **0.35**) stays at the surface temperature. The stronger of the roof blend and the shaft blend wins. `shelter_amount()`, `altitude_m()`, and `depth_m()` expose that cover, chest height, and depth below the local surface.

Terrain casts double-sided shadows, so a ceiling blocks the sun. Directional lights use 4-split cascades, bias **0.02**, normal bias **0.12**, distance **140**, and pancake **48**. The helmet beam is wider than it is tall (spot about **42°**, `helmet_beam_wide` **1.55**). A shadows-only body walks with the player (`step_rate` **2.2**, `stride_deg` **28**) and is not a lit mesh. Suit energy does not regenerate: placing spends **0.15**, and the helmet lamp drains **0.02** per second. Vitals show change arrows, and an altimeter reads altitude and depth.

**F** toggles a dim near-white helmet lamp (off by default, cutoff 16). The sky bed is louder in the open (`bed_volume` **0.42**) and ducks toward `bed_sheltered_volume` (**0.05**) as `shelter_amount()` rises. Cues are still Kenney CC0 for jump, land, flashlight, mine, and place. No music.

Headless `res://scenes/world.tscn --quit-after 500` exited **0** with a clean console. A direct check reported surface height **153** at the origin, bedrock on y=0–5, and mining bedrock refused.

## Earlier slice

Tested with the same Godot 4.8 binary. Gravity in that slice was 2.2.

## What changed

Balance, hotbar, and the restart crash:

- `balance.cfg` at the project root, loaded by the `Balance` autoload. Sky, radiation, temperature, and body knobs are read from it. Gravity stays **2.2** in project settings.
- Default core follow is `(exposure - core) * 0.0002` per second with suit insulation 0. A night spawn near -70°C stays above the 35°C cold line for at least 60 seconds (about 35.7°C). Full sun adds 0.50 dose per second, so dose is 30 after 60 seconds and reaches 50 in about 100 seconds.
- Uraninite falls off with distance: `0.4 * (1 - distance / 6)`, summed, then capped at 2.
- Hotbar slots are nine instances of `scenes/ui/hotbar_slot.tscn`: squares, faint 1–9, no zero counts. Right-click clears a shortcut. Scroll down moves the highlight right. Esc closes the inventory before it pauses.
- While health drops, the HUD lists Cold, Heat, Radiation, Fall, Hunger, Thirst, or Oxygen. Grox says the same word when that cause starts, plus one-time lines for the first mine, place, ice process, damaging fall, shade, and sunrise.
- Restart defers `res://scenes/restart.tscn` and does not call `set_input_as_handled` on the viewport.

## What changed earlier

Playtest fixes are integrated and were checked against each other. No missing methods, snapshot-key mismatches, HUD path errors, or restart-load failures showed up, and nothing in that pass needed a code change.

- Gravity is 2.2. Jump impulse is 3.2 m/s. Landing faster than 9 m/s calls `apply_impact` (4 health per extra m/s). Esc is handled by the HUD, not the player.
- The sun starts at -6° (rising). The gas giant starts near +10° (setting). Both lights cast shadows, and terrain meshes cast shadows.
- Radiation is a rate (`rads_per_sec`): up to 7 from the sun and 2.3 from the giant, ramped from the horizon to 8° elevation, plus a uraninite spike. A voxel ray hit toward a body zeroes that body's rads and heat.
- Dose (`radiation`) integrates `rads_per_sec * 0.35` each second and recovers 0.2 per second. Health damage from dose starts at 50. Core temperature eases toward exposure at about 1°C per second.
- The HUD has separate Rads/s and Dose bars, plus Exposure and Core readouts. Suit integrity is only on the inventory panel. Esc pauses the tree (survival, sky, and the player stop). Death then R loads `restart.tscn`, which loads `world.tscn`.
- The hotbar starts empty. 1–9 and the wheel select a slot. Tab, then drag a backpack row onto a slot, assigns it.

Headless check at t=0: sun elevation -6°, gas giant elevation +10°. Snapshot included `rads_per_sec`, `radiation`, `exposure_c`, and `core_c` (opening rate 2.3 from the giant, dose 0, exposure about -69°C, core 37°C). Hotbar ids were all 0. With the tree paused, survival could not process and the HUD still could. Loading `restart.tscn` from a running world came back to `World` with pause cleared.

## What works

New Game loads a blocky moon you can stand on. `scenes/world.tscn` builds a `VoxelTerrain` (group `voxel_terrain`) with `MoonGenerator`, a blocky mesher, and a 13-model library: id 0 is empty air (no collision, does not hide neighboring faces) and ids 1–12 are colored cubes from `MaterialDB.color_of`. Collisions are on. View distance is 64 voxels, capped at 80. A `VoxelViewer` is parented to the player camera.

The player snaps to the surface and waits there until ground collision exists. A headless `res://scenes/world.tscn --quit-after 500` finished with exit code 0 and no script errors.

## What is stubbed

- Main menu Continue, Load, and Settings are disabled. There are no saves. World, inventory, and suit state last for the session only.
- No power grid, research, conveyors, elevators, combat, or voice.
- Ice processing only adds oxygen and thirst. There is no water chemistry or other refining.
- Grox speaks text lines only.
- Terrain materials are flat albedo colors, not textures.

## How to playtest

1. Open the project in Godot 4.8 and press Play, or press New Game.
2. WASD move, mouse look, Space jump.
3. Left mouse mines the voxel you look at. Right mouse places the selected hotbar material.
4. The hotbar starts blank. Press Tab, drag regolith or ice from the list onto a slot, then use 1–9 or the wheel. Scroll down moves the highlight right. Right-click a slot to clear it. Empty slots show no count.
5. E processes one ice from the backpack (oxygen and thirst), whether or not that ice is on the hotbar.
6. Watch Rads/s versus Dose, and Exposure versus Core. Shade or a few blocks of cover should drop the body you blocked. Digging should pull exposure toward a milder underground temperature.
7. Esc closes the inventory if it is open. Esc again pauses. Needs and the sky should freeze until Resume or Esc. Quit to Menu returns to the title.
8. After death, R starts a fresh world. A normal jump should not hurt. A long drop (downward speed above 9 m/s) should.

## Known issues

- At spawn the sun is still below the horizon, so exposure starts near -69°C. Core starts at 37°C and follows the gap slowly (`core_follow_rate` 0.0002), so a night at about -70°C stays above cold damage for at least a minute. The sun still rises on a 480 second day, and full sun later pulls core the other way just as slowly.
- Dose damage is slow. The rate can read a few rads/s for a long time before dose reaches 50.
- A hop is only about 2.3 m, so fall damage needs a real drop, not a jump.
- View distance is intentionally short. Walking a long way streams new chunks; do not raise it until that stays smooth.
- Ore placement follows `moon_generator.gd` (regolith only a few blocks deep, then different vein cutoffs). It does not use the exact depth bands written in `NOTES.md`.
- Mouse look, WASD, and clicks were not driven in a focused window. Esc, Tab, drag-assign, and the death overlay were checked in code and by loading the restart scene, not by clicking them.

## Recommended next steps

1. Play a windowed session with the controls above, including pause and a death restart.
2. Decide whether generator bands should match `NOTES.md`.
3. Add a real save only when you want Continue and Load to do something.
4. Leave power, research, and combat out until this loop still feels good with a longer view distance.

## How to run

1. Install Godot 4.4.1 or newer (this slice was run on 4.8 stable) and keep `addons/zylann.voxel` in the project.
2. Open the project and press Play, or press New Game on the main menu.
3. Controls: WASD move, mouse look, Space jump, left mouse mine, right mouse place, 1–9 and wheel hotbar (scroll down moves right, right-click clears a slot), E process ice, Tab inventory (drag onto the hotbar), Esc closes inventory then pauses, R restart after death.
