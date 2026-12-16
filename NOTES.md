# Astrosol slice notes

This slice is a first-person blocky-voxel moon. Terrain is cubic voxels (Voxel Tools blocky mesher). Smooth SDF / transvoxel terrain is not used.

## World

- Gravity is **5.0** m/s². The player applies `Balance.gravity` each airborne frame. `physics/3d/default_gravity` is the same 5.0 so the editor matches.
- Jump speed is **4.8** m/s (`[player] jump_speed`). Height is v²/(2g) ≈ **2.3 m**, the same hop as the old 3.2 m/s at 2.2 m/s². Hang time is about **1.9 s** instead of **2.9 s**. A hop still does not cause fall damage.
- Fall damage applies when downward speed on landing is above **9** m/s: **4** health per m/s over that threshold (`fall_speed_threshold`, `fall_damage_scale`). The spawn drop does not count. Landing is reported to `SurvivalStats.apply_impact`.
- One voxel is 1 meter. A flat column is **150** blocks (`column_depth`), from y=0 upward. Hills are about ±9. Craters lower the surface and cannot cut into bedrock.
- The bottom **6** blocks are flat bedrock (`MaterialDB.ID_BEDROCK`). It is not placeable. Mining it does nothing and adds nothing.
- Above bedrock, from the local surface down: regolith (3 blocks, ice still on deep crater floors), basalt, gabbro, then peridotite. Gabbro and peridotite carry the deeper ores so the extra depth is not empty rock.
- Craters overlap. Four tiers, center depth about **0.25 × radius**: small radius 3–7 (common), medium 6–15, large 12–25 (uncommon), huge 22–40 (rare). Larger tiers use wider cells.
- Chunk loading reads `chunk_sphere_radius` (**120**). This VoxelTerrain streams a box, not a sphere, so both axes are shrunk until a corner of that box stays inside the sphere (about **64** voxels with 16-voxel blocks). Looking up or down uses that same distance. A deep dig moves the box, so the far horizon unloads. The whole 150-block column is not kept loaded.
- **F** toggles a helmet spot light. It starts off. Color is near-white, energy **0.85**, useful reach about **10** blocks, hard cutoff **16**. The beam is wider than it is tall (`helmet_spot_angle` **42**, `helmet_beam_wide` **1.55**). The lamp's shadow map is on only so that oval cookie is sampled, and its shadow opacity is 0, so the lamp itself casts nothing. The body shadow is the sun and the gas giant.
- Terrain meshes cast **double-sided** shadows, so a ceiling blocks the sun. The sun and the gas giant use 4-split cascades, bias **0.02**, normal bias **0.12**, distance **140** m, pancake **48**.
- A shadow-only body walks with you (`step_rate` **2.2**, `stride_deg` **28**). It casts a shadow and is not a lit mesh.
- Suit energy does not regenerate. Placing a block spends `place_energy_cost` (**0.15**). The helmet lamp drains `helmet_energy_drain` (**0.02** per second) while it is on.
- Materials use flat albedo colors from `MaterialDB`. No textures in this slice.
- There are no saves. World, inventory, and suit state last for the session only.
- Sound is a looping bed plus short cues (jump, land, flashlight, mine, place). No music. Open sky uses `bed_volume` **0.42**. Full shelter ducks that to `bed_sheltered_volume` **0.05** by `shelter_amount()`. Cue files are Kenney CC0 (impact and interface). The bed is a generated noise loop in `assets/audio/bed.wav` and is meant to be replaced.

## Time and sky

Sky numbers are in `balance.cfg` under `[time]`. Edit the file and restart. There is no settings menu.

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

Depth is blocks below the local surface. Bedrock is the flat floor at y=0 and ignores these bands.

| Band | Depth (voxels) | Host | Deposits |
| --- | --- | --- | --- |
| Surface | 1–3 | Regolith | Ice on some deep crater floors |
| Shallow | 4–40 | Basalt | Iron, Bauxite, Silica |
| Middle | 41–90 | Gabbro | Copper, Nickel, Ilmenite, Crystal pockets |
| Deep | 91 until bedrock | Peridotite | Gold, Uraninite, Crystal pockets |
| Floor | y=0–5 | Bedrock | None. Cannot be mined or placed. |

## Radiation and heat

Sky exposure and nearby ore add. Shade is per body. Uraninite ignores the sky.

Rates are in `balance.cfg` under `[radiation]` and `[temperature]`. These temperatures are for a moon at about **0.8 AU**: sunlit air near **170°C**, night near **-160°C**.

```
rads_per_sec = sun_gain * sun_rads
             + giant_gain * giant_rads
             + uraninite_spike
```

Defaults: `sun_rads` **7**, `giant_rads` **2.3**.

- `sun_gain` and `giant_gain` are 0 at or below the horizon, and rise with a smoothstep to 1 at **8°** above the horizon (`horizon_ramp_deg`).
- If a voxel ray from the chest toward that body (64 m) is clear, the gain stays at that horizon factor. If it hits solid, a fan of `shade_rays` (**8**) rays out to `shade_radius` (**8**) blocks around that direction measures residual sky. Residual is **1** at or below hit fraction `shade_open` (**0.10**) and smoothsteps to **0** at `shade_full` (**0.55**). The same visibility scales that body's heat and rads. A pillar keeps most of the gain. A closed pocket keeps none. The other body is unchanged.
- Each uraninite block adds `uraninite_max_rads * (1 - distance / uraninite_max_distance)`. Distance is voxels from the chest cell, so 0 is full and the term is 0 at or past max distance (defaults **0.4** and **6**). Blocks add, then `uraninite_cap` (**2**) clamps the total. Uraninite is the only radioactive material.
- There is no always-on background rate.

**Dose** is the `radiation` stat (0–100), not the sky rate.

- Each second, dose gains `rads_per_sec * dose_gain_per_rad * (1 - suit_radiation_resistance)` and then loses `dose_recover_per_sec`.
- Defaults: gain **0.10** per rad, recover **0.20**, resistance **0**. Full sun (7 rad/s) adds **0.50** dose per second, so after 60 seconds the dose is **30**. Light damage at dose **50** takes about **100** seconds.
- Health damage from radiation starts only at dose **≥ 50** (1.5 per second through 80, then 8 per second).
- The HUD "Rads/s" bar is the rate (scale 0–12). The "Dose" bar is accumulated `radiation`.
- While health is dropping, the vitals panel names the causes for that tick: Cold, Heat, Radiation, Fall, Hunger, Thirst, Oxygen. The same names are in the survival snapshot as `damage_sources`.

**Exposure** is outside temperature in °C. **Core** is body temperature and starts at **37°C**.

- Exposure blends from **-160°C** in darkness (`night_c`) to **170°C** in full sun (`sunlit_c`), plus up to **12°C** from the gas giant (`giant_warmth`), using the same gains as radiation, including residual shade. A night spawn with the giant up and a clear ray is about **-148°C**.
- Standing below the original surface is not enough by itself. A fan of voxel rays (straight up plus a ring) measures sky cover, and a horizontal ring measures how open the space is. Open sky, including a wide quarry, stays at the surface temperature. A roofed shaft blends from that temperature toward **-20°C** (`underground_c`) with a smoothstep over about **20** blocks of overhead cover (`cover_blend_distance`). Walls beside you are not a roof.
- A tight shaft insulates even with open sky overhead. Depth is `surface_height(x, z)` minus the chest cell. Enclosure is `1 - openness`. Below `shaft_enclosure_start` (**0.35**) the shaft blend is 0, so a wide quarry stays at the surface temperature. At `shaft_enclosure_full` (**0.85**) a tight ring blends from the sky temperature toward **-20°C** across **12** blocks (`shaft_blend_distance`). The temperature cover is the stronger of the roof blend and the shaft blend (`shelter_amount`, 0 to 1). `altitude_m` is chest world Y in meters. `depth_m` is meters below the local surface, or 0 at or above it.
- Each second, core moves by `(exposure - core) * core_follow_rate * (1 - suit_thermal_insulation)`. Default follow rate is **0.0002** and insulation is **0**. At about **-148°C**, core slips under the **35°C** cold line a little before 60 seconds. The radiation dose math is unchanged: full sun still adds **0.50** dose per second, so dose is **30** after 60 seconds and light damage at **50** is still about **100** seconds.
- Core damage is none from 35–39°C, light from 30–42°C outside that safe band, and heavy outside 30–42°C.
- Suit integrity is a backpack line, not a vitals bar. It wears down when the rate stays above 1 rad/s (`suit_integrity_loss_rate`, default 0.4), and a suit below 50% leaks extra oxygen.

## Project wiring

- Main scene: `res://scenes/main_menu.tscn`
- Autoloads: `MaterialDB` (`scripts/autoload/material_db.gd`), `GameEvents` (`scripts/autoload/game_events.gd`), `Balance` (`scripts/autoload/balance.gd`), `SoundBoard` (`scripts/autoload/sound_board.gd`)
- Balance file: `res://balance.cfg` at the project root. Sections: `world`, `time`, `player`, `temperature`, `radiation`, `light`, `audio`. One comment line sits above each key.
- Renderer feature: Forward Plus, Godot **4.8**
- Actions: `move_forward` (W), `move_back` (S), `move_left` (A), `move_right` (D), `jump` (Space), `flashlight` (F), `mine` (left mouse), `place` (right mouse), `process_ice` (E), `toggle_inventory` (Tab), `slot_1` … `slot_9` (keys 1–9)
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
