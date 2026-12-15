# Astrosol slice notes

This slice is a first-person blocky-voxel moon. Terrain is cubic voxels (Voxel Tools blocky mesher). Smooth SDF / transvoxel terrain is not used.

## World

- Moon gravity is **1.62** m/s², applied as `3d/default_gravity = 1.62` and `3d/default_gravity_vector = Vector3(0, -1, 0)`.
- One voxel is 1 meter. Depth is voxels below the local surface (0 = surface).
- Materials use flat albedo colors from `MaterialDB`. No textures in this slice.
- There are no saves. World, inventory, and suit state last for the session only.

## Time and sky

- A full solar day is **480 seconds** (one revolution of the sun relative to the surface).
- The gas giant has its own period of **1200 seconds** on a tilted orbit. It rises and sets; it is not fixed overhead, and it can be up during day or night.

## Inventory

Inventory is integer energy per material id. Mining one voxel adds **1** unit of that material. Placing consumes **1** unit and restores the same material. Energy cannot be spent as a different material. Refining is not in this slice.

`process_ice` (E) is bound, but ice processing is a stub: no oxygen, water, or chemistry conversion yet. Ice is the only volatile (`MaterialDB.ID_ICE`).

## Ore depth bands

Host rock fills the band. Listed materials are the deposits that generate inside it. `AIR` (id 0) is empty space and is not an ore.

| Band | Depth (voxels) | Host | Deposits |
| --- | --- | --- | --- |
| Surface | 0–7 | Regolith | Ice, sparse |
| Shallow | 8–23 | Basalt | Silica, Copper |
| Mid | 24–47 | Basalt | Iron, Bauxite, Ilmenite |
| Deep | 48–79 | Basalt | Nickel, Gold |
| Extreme | 80+ | Basalt | Uraninite, Crystal (anomaly pockets) |

## Radiation

Sky exposure and nearby ore add. They are not mutually exclusive.

```
radiation = 0.02
          + sun_factor * 0.70
          + giant_factor * 0.25
          + uraninite_spike
```

- `0.02` is always-on background.
- `sun_factor` is 0 when the sun is at or below the horizon, and rises to 1 as the sun climbs, so the sun term is **up to 0.70** while the sun is above the horizon.
- `giant_factor` works the same way for the gas giant, so that term is **up to 0.25** while the gas giant is above the horizon.
- The sun and gas giant terms **add**.
- Nearby uraninite adds a local spike on top of that sum (on the surface near a deposit, or while mining it). The spike is not capped by the sky terms. Uraninite is the only radioactive material.

## Project wiring

- Main scene: `res://scenes/main_menu.tscn`
- Autoloads: `MaterialDB` (`scripts/autoload/material_db.gd`), `GameEvents` (`scripts/autoload/game_events.gd`)
- Renderer feature: Forward Plus, Godot 4.4
- Actions: `move_forward` (W), `move_back` (S), `move_left` (A), `move_right` (D), `jump` (Space), `mine` (left mouse), `place` (right mouse), `process_ice` (E), `toggle_inventory` (Tab), `slot_1` … `slot_9` (keys 1–9)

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
