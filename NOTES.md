# Astrosol slice notes

## Memory, five-minute saves, and the spawn ring

Chunk bytes stay in memory for the run. Voxel workers never call SQLite, and the main thread does not flush the map every frame. Every 300 seconds it writes pending chunks, about 4 a frame, then stops. Quit closes and deletes `temp/session.sqlite` without flushing the whole map first. Death leaves the file.

The viewer starts at 16 voxels, one ring. Input stays locked until the surface snap and the mesh blocks inside that distance are meshed. Then view distance grows by about 4 voxels a frame. Environment scans skip when the player has not moved a voxel, skip unloaded areas, and spread the uraninite cube at about 96 cells a frame. Group and node lookups are cached. The aim ray runs once a frame, and mining or placing skips when that span is not loaded.

Headless `res://scenes/world.tscn --quit-after 500` exited **0**.

## Terrain hitch and a 5 degree fade

The shadow shell samples one column about every 8 m and uses the highest surface in that cell, so moving no longer rebuilds thousands of boxes on the main thread. Chunk bytes live in memory. Voxel workers never call SQLite. The main thread writes two pending chunks a frame, and quit flushes the rest before the file is deleted. The sun and the gas giant fade in and out at 5 degrees. The block shader uses the same cutoff.

## Double-sided terrain and shadow shell

Terrain shadows are double-sided. A shadow-only shell follows the loaded box. Wall tops sit at `surface_height`, and a floor sits under bedrock. The shell is not drawn as a colored mesh.

Headless `res://scenes/world.tscn --quit-after 500` exited **0**.

## Quit, light floor, and ore pockets

Quit and quit-to-menu set a generator shutdown flag and leave after a few frames. They do not set viewer distance to 0, so Exit does not wait for chunks to finish. The view-edge air cap is gone, so bedrock stays solid. Directional light stays off until the body is 8 degrees up, then fades in over 4 seconds, and is already off again once it drops below 8. Ores are separate pockets: copper about 1 site in 4, silica 1 in 6, iron and the deeper ores about 1 in 7, and only a handful of blocks inside each site. The hand converter is at `(0.16, -0.07, -0.13)`. Helmet energy is 0.92. Instant mine waits 0.1 seconds between breaks.

The crafting page is two columns. Ingredient text shows on hover. The count has Min and Max, and a 0 becomes 1 only when a recipe first becomes affordable. F1 has Instant craft and a row for each stat: pause, type a value, refill, and empty. Freeze stats is gone. The clock is `HH:MM`, 06:00 at sunrise. Sand, ingot, and recharger icons were redrawn. Main-menu highlight follows the pointer.

## Light shell, ores, and mining cost

The hand converter sits closer to the corner at `(0.18, -0.08, -0.13)`. Sunrise lamps stay dark until 3 degrees above the local surface, then ease in over 4 seconds. The outer layer of a mesh block that lies outside the loaded view becomes air for meshing only, so the view edge has a face and a low sun does not shine into mined rooms through an unloaded neighbor. That air is not written to the session cache. Ore curve shoulders are 12 and peaks are 40. `mine_energy_scale` is 0.1. Freeze stats keeps suit energy where it is, including mining and crafting. The crafting page shows a 22px status line above the 52px queue.

## Dev menu, sunrise fade, and respawn

The aimed block face gets a thin outline. Sun and gas giant lamps stay dark until they are 2 degrees above the local surface on the way up, then ease to full over about 2 seconds. On the way down they ease off over about the last 2 seconds and are fully off at the surface line. F1 opens instant mine, freeze stats, and fly (Space up, Left Ctrl down). The inventory card stays a fixed size. The crafting page shows the craft status instead of suit integrity, with larger queue squares. Block icons use the terrain face texture. Death says "You died." and R respawns at the stored world spawn without deleting `temp/session.sqlite`. The bed loops `bed.ogg` and ducks to 0.12 underground. The matter converter loops while the mine button is held and blips on place. `damage.ogg` plays for falls and other non-DOT hits. `addons/` and `temp/` are ignored with no `.gitkeep`.

## Horizon, cache, and converter

Sun and gas giant lamps stay off when the disc is at or below the local surface. Side faces lose directional light from a lamp on or below the horizon. Generated chunks are cached in `temp/session.sqlite` and that file is deleted at the end of the run. The matter converter sits in the lower right, and the plasma beam runs from the muzzle to the crosshair. First-time chunk generation is still CPU; walking back reads the cache.

## Tools, textures, and leaving the world

Quit to menu, death reload, and main-menu Exit wait on `VoxelShutdown.prepare_and_wait` before leaving. The voxel terrain keeps processing while that drain finishes. Lamps turn on when elevation is above 0, and upward faces stay dark only while the light is still skimming. Each material is one seamless block texture with wrapped edges. A run starts with the survival suit and matter converter equipped, an empty hotbar with numbers under the slots, and consumables in the 24-slot backpack (right-click Use). Mining and placing need that equipped converter: hold for the block's seconds times the multiplier, spend those seconds times 0.01 suit energy once on break, and place for half that cost after a 0.1 s cooldown. Assigning a hotbar id clears it from the other slots. The craft queue is one icon per recipe on the status row, beside the status line. Oxygen and hydrogen share one picture.

## Craft queue, backpack, and field

Unpaid jobs that have not started are cancelled when the crafter tries to start them. A finished job that will not fit in the backpack waits at **0.0 s** with no energy drain, then deposits and continues. The crafter shows **8** queue icon slots.

The backpack grid is **24** stacks, each with an item picture. The starter kit is 1 oxygen, 1 water, 1 basic suit recharger, and 3 emergency rations. Using a ration restores **40** hunger. There is no ration recipe. Opening the inventory or the pause menu locks hotbar scroll and number keys.

`world_seed` **0** rolls a new seed once per launch, stores it on `Balance.world_seed`, and leaves `balance.cfg` at 0. Pause shows the seed. Ore bands in `balance.cfg` are curves: copper, iron, and silica shallow, bauxite mid, other ores on their previous bands. Lamps stay off until the disc is more than **2** degrees above the horizon. Suit integrity loses **5%** of other damage. Core is safe from **33** to **41**, and recovery toward **37** is **10** times faster until it lands on 37.

## Suit crafting

Tab opens the backpack. A button on that panel reads "Crafting →" and swaps the same panel to the suit crafter; "← Inventory" swaps back. Opening the panel starts on the backpack. E no longer processes ice.

Suit recipes, all tagged suit (other stations empty): 2 ice → 1 water (3s); 2 ice → 1 oxygen and 1 hydrogen (3s); 2 regolith → 1 regolith sand (5s); 2 basalt → 1 basalt sand (5s); 5 copper ore → 2 copper ingots (10s); 5 iron ore → 2 iron ingots (10s); 5 bauxite → 2 aluminum ingots (10s); 1 sand + 1 water → 1 electrolyte (3s, either sand); 2 copper ingots + 1 iron ingot + 1 electrolyte → 1 basic suit recharger (8s).

One job runs. Ingredients are taken when that job starts, not when queued. Missing inputs wait. A started job finishes. Craft drains 0.1 suit energy per second and stops at 0 without cancelling.

Hotbar left click uses one oxygen (+40 oxygen), one water (+40 thirst), or one basic suit recharger (+40 suit energy), capped at 100. Hydrogen has no use yet.

Hunger, thirst, oxygen, heat, cold, and radiation sickness do not damage suit integrity. Other health loss (falls) removes the same amount. Any radiation field above 0 wears the suit at 0.02/s.

Ground metal blocks are named Iron ore, Copper ore, Gold ore, Nickel ore. Bauxite, Ilmenite, and Uraninite keep their mineral names.

This slice is a first-person blocky-voxel moon. Terrain is cubic voxels (Voxel Tools blocky mesher). Smooth SDF / transvoxel terrain is not used.

Quit to menu unpauses, leaves the voxel terrain processing, stops new viewer loads (`automatic_loading_enabled` off when present, every VoxelViewer distance 0), waits three frames, then changes to the main menu. Disabling the terrain's process was the lockup. Sun and gas giant lamps are fully on or fully off. Above the camera horizon the lamp is at full Balance energy. At or below the horizon it is hidden and energy is 0. There is no 4 degree fade. Custom shadow settings are gone. The sun and the gas giant use Godot's own directional shadow. `shadow_enabled` matches the lamp: on above the horizon, off when the lamp is hidden. No split, bias, pancake, or degree gate. Terrain casts with the normal one-sided mode, not double-sided. A sun-facing cave floor may be lit. A shadows-only torso and two legs walk with the player on the default layer, so both lights cast them. No custom shadow bounds. The helmet lamp does not cast. The discs are drawn **2500 m** from the camera along the orbital ray, scaled so apparent size is unchanged (the sun matches the old 16 m disc at 480 m, and the giant matches `giant_radius` 120 at 400 m). The player camera far plane is back to Godot's **4000 m** default. That 40 km far plane was hiding the helmet spot from Forward+ light clusters. The helmet lamp is the **42** degree cone again, shadows off, and it does not use a light projector. Giant rads, warmth, and light energy are unchanged. Exposure rays are unchanged. At spawn the giant is still up, so a soft green fill remains until it sets. The window is windowed, bordered, resizable, and opens at 1600x900. The cursor is captured while playing, so Escape (which already frees the cursor) then dragging a window edge resizes it. HUD panels stay anchored to the edges.

## World

- Gravity is **5.0** m/s². The player applies `Balance.gravity` each airborne frame. `physics/3d/default_gravity` is the same 5.0 so the editor matches.
- Jump speed is **4.8** m/s (`[player] jump_speed`). Height is v²/(2g) ≈ **2.3 m**, the same hop as the old 3.2 m/s at 2.2 m/s². Hang time is about **1.9 s** instead of **2.9 s**. A hop still does not cause fall damage.
- Fall damage applies when downward speed on landing is above **9** m/s: **4** health per m/s over that threshold (`fall_speed_threshold`, `fall_damage_scale`). The spawn drop does not count. Landing is reported to `SurvivalStats.apply_impact`.
- One voxel is 1 meter. A flat column is **150** blocks (`column_depth`), from y=0 upward. Hills are about ±9. Craters lower the surface and cannot cut into bedrock.
- The bottom **6** blocks are flat bedrock (`MaterialDB.ID_BEDROCK`). It is not placeable. Mining it does nothing and adds nothing.
- Above bedrock, from the local surface down: regolith (3 blocks, ice still on deep crater floors), basalt, gabbro, then peridotite. Gabbro and peridotite carry the deeper ores so the extra depth is not empty rock.
- Craters overlap and cannot cut bedrock. Micro bowls pepper the surface (cell **8**, radius **2–4**, rarity **0.75**) on the smooth bowl. Small cells are **14** (radius **3–7**, rarity **0.90**). Medium cells are **32** with rarity **0.70** (radius **6–15**). Large (radius **12–25**, rarity **0.22**) and huge (radius **22–40**, rarity **0.08**) stay uncommon smooth bowls. Basins are rare (cell **360**, radius **90–150**, rarity **0.12**): a rim **10** blocks wide drops from 0 at the outer radius to full depth, and the interior is a flat floor at that depth. Depth is `max(radius * crater_depth_scale, crater_min_depth)` with scale **0.50** and minimum **2.5**.
- Chunk loading reads `chunk_sphere_radius` (**120**). This VoxelTerrain streams a box, not a sphere, so both axes are shrunk until a corner of that box stays inside the sphere (about **64** voxels with 16-voxel blocks). Looking up or down uses that same distance. A deep dig moves the box, so the far horizon unloads. The whole 150-block column is not kept loaded.
- **F** toggles a helmet spot light. It starts off. Color is near-white, energy **0.85**, useful reach about **10** blocks, hard cutoff **16**. The helmet lamp is the **42** degree cone again, shadows off, and it does not use a light projector.
- Custom shadow settings are gone. The sun and the gas giant use Godot's own directional shadow. `shadow_enabled` matches the lamp: on above the horizon, off when the lamp is hidden. No split, bias, pancake, or degree gate. Terrain casts with the normal one-sided mode, not double-sided. A sun-facing cave floor may be lit. A shadows-only torso and two legs walk with the player on the default layer, so both lights cast them. No custom shadow bounds. The helmet lamp does not cast. Fully sheltered ambient energy is **0** (`ambient_cave_energy`). Open sky still uses `ambient_energy` **0.03**.
- A shadows-only torso and two legs walk with the player on the default layer (`step_rate` **2.2**, `stride_deg` **28**), so both lights cast them. No custom shadow bounds. It is not a lit mesh. The helmet lamp does not cast.
- Suit energy does not regenerate. Placing a block spends `place_energy_cost` (**0.15**). The helmet lamp drains `helmet_energy_drain` (**0.02** per second) while it is on.
- Materials use flat albedo colors from `MaterialDB`. No textures in this slice.
- There are no saves. World, inventory, and suit state last for the session only.
- Sound is a looping bed plus short cues (jump, land, flashlight, mine, place). No music. The sky bed is generated in code. Open sky uses `bed_volume` **0.50**. Full shelter is silent (`bed_sheltered_volume` **0**) as `shelter_amount()` rises. Cue files are Kenney CC0 (impact and interface).

## Time and sky

Sky numbers are in `balance.cfg` under `[time]`. Edit the file and restart. There is no settings menu.

- A full solar day is **480 seconds** (`day_length`).
- The sun starts at **-6°** on the eastern horizon and rises (`sun_start_elevation`).
- The gas giant has its own period of **1200 seconds** on a tilted orbit (`giant_period`). Disc radius is **120** (`giant_radius`). The disc is a darker green (`giant_disc_color` Color(0.10, 0.28, 0.18)) and the lamp is Color(0.16, 0.34, 0.24) (`giant_light_color`). Light energy stays **0.30**, warmth stays **12**, and rads stay **2.3**. At t=0 it is about **+10°** up and setting. It is not fixed overhead, and it can be up during day or night.
- Sun light energy is **1.1**, gas-giant light energy is **0.30**, ambient energy is **0.03**.
- The star sky is a shader, so there is no panorama pole.
- Sun and gas giant lamps are fully on or fully off. Above the camera horizon the lamp is at full Balance energy. At or below the horizon it is hidden and energy is 0. There is no 4 degree fade. The discs are drawn **2500 m** from the camera along the orbital ray, scaled so apparent size is unchanged. Radiation uses a separate ramp, below.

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
