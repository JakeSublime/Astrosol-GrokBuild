# Astrosol slice notes

This slice is a first-person blocky-voxel moon. Terrain is cubic voxels (Voxel Tools blocky mesher). Smooth SDF / transvoxel terrain is not used.

## World

- Gravity is **2.2** m/s² downward (`physics/3d/default_gravity`). The player uses `get_gravity()`. Gravity is not a `balance.cfg` key.
- Jump impulse is **3.2** m/s (`balance.cfg` `[body] jump_velocity`). That is a hop of about 2.3 m, not enough to cause fall damage.
- Fall damage applies when downward speed on landing is above **9** m/s: **4** health per m/s over that threshold (`fall_speed_threshold`, `fall_damage_scale`). The spawn drop does not count. Landing is reported to `SurvivalStats.apply_impact`.
- One voxel is 1 meter. Depth is voxels below the local surface (0 = surface).
- Terrain meshes cast shadows. The sun and the gas giant are directional lights with shadows (about 100 m).
- Materials use flat albedo colors from `MaterialDB`. No textures in this slice.
- There are no saves. World, inventory, and suit state last for the session only.

## Time and sky

Sky numbers are in `balance.cfg` under `[sky]`. Edit the file and restart. There is no settings menu.

- A full solar day is **480 seconds** (`day_length`).
- The sun starts at **-6°** on the eastern horizon and rises (`sun_start_elevation`).
- The gas giant has its own period of **1200 seconds** on a tilted orbit (`giant_period`). At t=0 it is about **+10°** up and setting. It is not fixed overhead, and it can be up during day or night.
- Sun light energy is **1.1**, gas-giant light energy is **0.30**, ambient energy is **0.03**.
- Each body's light fades in across the horizon (zero by 8° below, full by 4° above). That light ramp is still in `sky_rig.gd`. Radiation uses a separate ramp, below.

## Player session

- **Esc** while the inventory is open only closes the inventory. **Esc** again pauses. Pause stops the whole tree. Survival, the sky, and the player stop ticking. The HUD stays active so Resume, Esc, or Quit to Menu still work.
- On death, **R** defers a load of `res://scenes/restart.tscn` and does not touch the viewport afterward. That scene clears pause and then loads `res://scenes/world.tscn`. It does not reload the running scene in place.
- Quit from the pause menu loads `res://scenes/main_menu.tscn`.

## Inventory

The backpack stores integer counts per material id. Mining one voxel adds **1** unit of that material. Placing consumes **1** unit of the selected hotbar material and restores that same id. The hotbar is an assignment of ids you already hold, not a second pile.

The hotbar starts **empty** (nine slots of id 0). Keys **1–9** select a slot. Scroll **down** moves the highlight right. Scroll **up** moves it left. Open the inventory with **Tab** and drag a material onto a slot to assign it. **Right-click** a slot to clear that shortcut. The count stays in the inventory list. Empty slots show no count. Using the last unit of a material clears it off the hotbar. Slots are squares from `scenes/ui/hotbar_slot.tscn`, with a faint 1–9 behind the icon.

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

Rates are in `balance.cfg` under `[radiation]` and `[temperature]`.

```
rads_per_sec = sun_gain * sun_rads
             + giant_gain * giant_rads
             + uraninite_spike
```

Defaults: `sun_rads` **7**, `giant_rads` **2.3**.

- `sun_gain` and `giant_gain` are 0 at or below the horizon, and rise with a smoothstep to 1 at **8°** above the horizon (`horizon_ramp_deg`).
- A voxel ray from the chest toward that body (64 m) that hits a solid voxel forces that body's gain to 0. That zeroes its rads and its heat. The other body is unchanged.
- Each uraninite block adds `uraninite_max_rads * (1 - distance / uraninite_max_distance)`. Distance is voxels from the chest cell, so 0 is full and the term is 0 at or past max distance (defaults **0.4** and **6**). Blocks add, then `uraninite_cap` (**2**) clamps the total. Uraninite is the only radioactive material.
- There is no always-on background rate.

**Dose** is the `radiation` stat (0–100), not the sky rate.

- Each second, dose gains `rads_per_sec * dose_gain_per_rad * (1 - suit_radiation_resistance)` and then loses `dose_recover_per_sec`.
- Defaults: gain **0.10** per rad, recover **0.20**, resistance **0**. Full sun (7 rad/s) adds **0.50** dose per second, so after 60 seconds the dose is **30**. Light damage at dose **50** takes about **100** seconds.
- Health damage from radiation starts only at dose **≥ 50** (1.5 per second through 80, then 8 per second).
- The HUD "Rads/s" bar is the rate (scale 0–12). The "Dose" bar is accumulated `radiation`.
- While health is dropping, the vitals panel names the causes for that tick: Cold, Heat, Radiation, Fall, Hunger, Thirst, Oxygen. The same names are in the survival snapshot as `damage_sources`.

**Exposure** is outside temperature in °C. **Core** is body temperature and starts at **37°C**.

- Exposure blends from **-80°C** in darkness (`night_c`) to **70°C** in full sun (`sunlit_c`), plus up to **12°C** from the gas giant (`giant_warmth`), using the same gains as radiation (shade included). A night spawn with the giant up is about **-68°C**.
- Climbing pulls exposure toward **-110°C** (`altitude_floor_c`) over 20 blocks above the surface. Being buried pulls it toward **5°C** (`underground_c`) over 6 blocks (`underground_depth`).
- Each second, core moves by `(exposure - core) * core_follow_rate * (1 - suit_thermal_insulation)`. It does not step a fixed 1°C. Default follow rate is **0.0002** and insulation is **0**. Held at exposure **-70°C**, core is still about **35.7°C** after 60 seconds. At **-80°C** it is about **35.6°C**. Cold damage starts below **35°C**, so a night spawn does not take cold damage in that first minute.
- Core damage is none from 35–39°C, light from 30–42°C outside that safe band, and heavy outside 30–42°C.
- Suit integrity is a backpack line, not a vitals bar. It wears down when the rate stays above 1 rad/s (`suit_integrity_loss_rate`, default 0.4), and a suit below 50% leaks extra oxygen.

## Project wiring

- Main scene: `res://scenes/main_menu.tscn`
- Autoloads: `MaterialDB` (`scripts/autoload/material_db.gd`), `GameEvents` (`scripts/autoload/game_events.gd`), `Balance` (`scripts/autoload/balance.gd`)
- Balance file: `res://balance.cfg` at the project root. Sections: `sky`, `radiation`, `temperature`, `body`.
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
