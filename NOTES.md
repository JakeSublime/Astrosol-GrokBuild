# Astrosol slice notes

This slice is a first-person blocky-voxel moon. Terrain is cubic voxels (Voxel Tools blocky mesher). Smooth SDF / transvoxel terrain is not used.

## World

- Gravity is **2.2** m/s² downward (`physics/3d/default_gravity`). The player uses `get_gravity()`.
- Jump impulse is **3.2** m/s (`JUMP_VELOCITY`). That is a hop of about 2.3 m, not enough to cause fall damage.
- Fall damage applies when downward speed on landing is above **9** m/s: **4** health per m/s over that threshold. The spawn drop does not count. Landing is reported to `SurvivalStats.apply_impact`.
- One voxel is 1 meter. Depth is voxels below the local surface (0 = surface).
- Terrain meshes cast shadows. The sun and the gas giant are directional lights with shadows (about 100 m).
- Materials use flat albedo colors from `MaterialDB`. No textures in this slice.
- There are no saves. World, inventory, and suit state last for the session only.

## Time and sky

- A full solar day is **480 seconds**.
- The sun starts at **-6°** on the eastern horizon and rises.
- The gas giant has its own period of **1200 seconds** on a tilted orbit. At t=0 it is about **+10°** up and setting. It is not fixed overhead, and it can be up during day or night.
- Each body's light fades in across the horizon (zero by 8° below, full by 4° above). Radiation uses a separate ramp, below.

## Player session

- **Esc** pauses the whole tree. Survival, the sky, and the player stop ticking. The HUD stays active so Resume, Esc, or Quit to Menu still work.
- On death, **R** loads `res://scenes/restart.tscn`. That scene clears pause and then loads `res://scenes/world.tscn`. It does not reload the running scene in place.
- Quit from the pause menu loads `res://scenes/main_menu.tscn`.

## Inventory

The backpack stores integer counts per material id. Mining one voxel adds **1** unit of that material. Placing consumes **1** unit of the selected hotbar material and restores that same id. The hotbar is an assignment of ids you already hold, not a second pile.

The hotbar starts **empty** (nine slots of id 0). Keys **1–9** and the mouse wheel select a slot. Open the inventory with **Tab** and drag a material onto a slot to assign it. Using the last unit of a material clears it off the hotbar.

A new run still starts with 8 regolith and 2 ice in the backpack. They are not on the hotbar until you drag them.

**E** (`process_ice`) consumes one ice from the backpack and restores oxygen and thirst. There is no water chemistry or other refining. Ice is the only volatile (`MaterialDB.ID_ICE`).

## Ore depth bands

The table below is the intended band layout. The running generator in `moon_generator.gd` does not use these exact cutoffs. Host rock fills the band. Listed materials are the deposits that generate inside it. `AIR` (id 0) is empty space and is not an ore.

| Band | Depth (voxels) | Host | Deposits |
| --- | --- | --- | --- |
| Surface | 0–7 | Regolith | Ice, sparse |
| Shallow | 8–23 | Basalt | Silica, Copper |
| Mid | 24–47 | Basalt | Iron, Bauxite, Ilmenite |
| Deep | 48–79 | Basalt | Nickel, Gold |
| Extreme | 80+ | Basalt | Uraninite, Crystal (anomaly pockets) |

## Radiation and heat

Sky exposure and nearby ore add. Shade is per body. Uraninite ignores the sky.

```
rads_per_sec = sun_gain * 7.0
             + giant_gain * 2.3
             + uraninite_spike
```

- `sun_gain` and `giant_gain` are 0 at or below the horizon, and rise with a smoothstep to 1 at **8°** above the horizon.
- A voxel ray from the chest toward that body (64 m) that hits a solid voxel forces that body's gain to 0. That zeroes its rads and its heat. The other body is unchanged.
- Nearby uraninite adds up to **2.0** (0.4 per block inside a 6-block radius), on top of the sky terms. Uraninite is the only radioactive material.
- There is no always-on background rate.

**Dose** is the `radiation` stat (0–100), not the sky rate.

- Each second, dose gains `rads_per_sec * 0.35` and then loses **0.2**.
- Health damage from radiation starts only at dose **≥ 50** (1.5 per second through 80, then 8 per second).
- The HUD "Rads/s" bar is the rate (scale 0–12). The "Dose" bar is accumulated `radiation`.

**Exposure** is outside temperature in °C. **Core** is body temperature and starts at **37°C**.

- Exposure blends from **-80°C** in darkness to **70°C** in full sun, plus up to **12°C** from the gas giant, using the same gains as radiation (shade included).
- Climbing pulls exposure toward **-110°C** over 20 blocks above the surface. Being buried pulls it toward **5°C** over 6 blocks.
- Core moves toward exposure at about **1°C per second**.
- Core damage is none from 35–39°C, light from 30–42°C outside that safe band, and heavy outside 30–42°C.
- Suit integrity is a backpack line, not a vitals bar. It wears down when the rate stays above 1 rad/s, and a suit below 50% leaks extra oxygen.

## Project wiring

- Main scene: `res://scenes/main_menu.tscn`
- Autoloads: `MaterialDB` (`scripts/autoload/material_db.gd`), `GameEvents` (`scripts/autoload/game_events.gd`)
- Renderer feature: Forward Plus, Godot **4.8**
- Actions: `move_forward` (W), `move_back` (S), `move_left` (A), `move_right` (D), `jump` (Space), `mine` (left mouse), `place` (right mouse), `process_ice` (E), `toggle_inventory` (Tab), `slot_1` … `slot_9` (keys 1–9)
- Esc and R are read by the HUD. They are not InputMap actions.

## Out of scope

This slice does not include:

- Power grids
- Research
- Conveyors
- Elevators
- Voice
- Autosave
- Dust
- Combat
- Polished art
