# Astrosol progress

Tested with Godot 4.8.stable.official (`C:\Users\Jacob\# Utilities\@@@LocalInstall\Godot\Godot_v4.8.exe`). The project feature list stays 4.4. The voxel addon requires Godot 4.4.1 or newer. No Godot 4.4 binary was installed on this machine.

## What works

New Game loads a blocky moon you can stand on. `scenes/world.tscn` builds a `VoxelTerrain` (group `voxel_terrain`) with `MoonGenerator`, a blocky mesher, and a 13-model library: id 0 is empty air (no collision, does not hide neighboring faces) and ids 1–12 are colored cubes from `MaterialDB.color_of`. Collisions are on. View distance is 64 voxels, capped at 80, so the first load stays small. A `VoxelViewer` is parented to the player camera.

The player snaps to the surface and waits there until ground collision exists, then stands on it. A headless run found them on the floor at about y=59.9 with zero vertical speed, feet in air, regolith directly below. Mining and placing through `VoxelTool` (the same calls the interactor uses) removed a voxel and restored it. A downward raycast returned `position` and `previous_position`. Processing ice (the inventory `E` path) consumed one ice and restored oxygen and thirst. Survival stats, sky radiation, temperature, and Grox's boot line all ran. The console was clean of script and runtime errors for that run and for a direct `res://scenes/world.tscn --quit-after 600` run.

## What is stubbed

- Main menu Continue, Load, and Settings are disabled. There are no saves. World, inventory, and suit state last for the session only.
- No power grid, research, conveyors, elevators, combat, or voice.
- Ice processing only adds oxygen and thirst. There is no water chemistry or other refining.
- Grox speaks text lines only.
- Terrain materials are flat albedo colors, not textures.

## Known issues

- The sun starts just below the horizon, so the surface begins near -40 C and health ticks down until the sun climbs or you get underground. Morning is not far off (a day is 480 seconds), and suit temperature lags the sky.
- View distance is intentionally short. Walking a long way streams new chunks; do not raise it until that stays smooth.
- Ore placement follows `moon_generator.gd`. It does not use the exact depth bands written in `NOTES.md`.
- Mouse look, WASD, and the click-to-mine path were not driven in a focused window. The headless check called the voxel tool and raycast directly. Esc, Tab, and the death overlay were not clicked through.

## Recommended next steps

1. Play a windowed session: walk, mine, place, process ice, and open the inventory.
2. Decide whether generator bands should match `NOTES.md`.
3. Add a real save only when you want Continue and Load to do something.
4. Leave power, research, and combat out until this loop still feels good with a longer view distance.

## How to run

1. Install Godot 4.4.1 or newer (this slice was run on 4.8 stable) and keep `addons/zylann.voxel` in the project.
2. Open the project and press Play, or press New Game on the main menu.
3. Controls: WASD move, mouse look, Space jump, left mouse mine, right mouse place, 1–9 hotbar, E process ice, Tab inventory, Esc release the mouse, R restart after death.
