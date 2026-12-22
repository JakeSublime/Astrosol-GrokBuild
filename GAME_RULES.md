# Game rules

This file is the current framework for Astrosol. It is the game as decided: what it is, how it must play, and the choices that stay in force. Edit a line in place when a decision changes. It is not a build log. `CHANGELOG.md` records what shipped. A slice adds one new section at the top of the changelog. Older changelog sections stay as they were written. When the changelog disagrees with this file, this file is the rule.

Rates and piece values live in `config` and `content` and are read through the Balance autoload. `balance.cfg` is gone. A piece's stable name is its key, such as `astrosol:copper_ore`, while the number comes from `content/ids.cfg`. The voxel type channel is 16-bit, so a voxel id may run through 65535. Hardcoded copies of those numbers are a mistake.

## What the game is

Astrosol is a first-person moon survival game in Godot 4.8, Forward Plus. The world is a blocky voxel moon from Zylann Voxel Tools. One voxel is one meter. Mesh blocks are 32 m. The player wears a survival suit, mines with a matter converter, crafts at the suit, and deals with hunger, thirst, oxygen, heat, cold, radiation, and suit integrity.

Godot for this project is `C:\Users\Jacob\# Utilities\@@@LocalInstall\Godot\Godot_v4.8.exe`. A script change is not done until this exits 0:

`Godot_v4.8.exe --headless --path <project> res://scenes/world.tscn --quit-after 500`

A window still has to confirm anything visual, audible, or about frame time. Headless does not prove those.

## How you play

WASD moves. The mouse looks. Space jumps. F toggles the helmet lamp, which starts off. Left mouse mines. Right mouse places the selected hotbar material. 1–9 select a hotbar slot. Scroll down moves the highlight right. Scroll up moves it left. Right-click a hotbar slot to clear that shortcut. Tab opens the backpack. Esc closes the inventory if it is open, and the next Esc pauses. R after death respawns. F12 saves a screenshot in temp/screenshots/, and each file gets the next unused number. After a screenshot saves in the world, Grox says Screenshot saved as and the file name. Pause shows the rolled world seed.

The window is windowed, bordered, and resizable, and opens at 1600 by 900. The cursor is captured while playing, so Esc, then dragging an edge, resizes it. HUD panels stay anchored to the edges. An FPS readout sits at the top left. The clock sits at the top right. A version string from `config/game.cfg` sits at the bottom left on every screen, including the menu.

There is no save yet. Continue, Load, and Settings on the main menu stay disabled. World, inventory, and suit state last for this session only. The future load that would read SQL does not exist yet.

Still out of scope until asked: power grids, research, conveyors, elevators, combat, voice, and music. Grox speaks text only. Smooth SDF terrain is not used. The mesher is blocky.

## Body, sky, and the helmet

The player casts a shadows-only torso and two legs on the default layer, so both directional lights hit them. They are not a lit mesh. Step rate is 2.2 and stride is 28 degrees.

The helmet lamp is a near-white 42 degree cone with shadows off, and it is not a projector. Energy is 1.84. The beam's hard reach is 40 m. The listed range is 25 m. It drains `helmet_energy_drain` (0.02 per second) while it is on. A 40 km camera far plane hid that spot from Forward Plus light clusters. The far plane stays at Godot's 4000 m default.

The solar day is `day_length_minutes`, default 60, play value 10. The sun, starfield, and clock use it. The sun starts at -6 degrees, rises in the east (+X), and sets in the west. The path is tilted 8 degrees toward +Z, so noon is 8 degrees off straight up. The gas giant orbit is 1.1 of that day, 11 minutes at the current day and 66 minutes at a 60 minute day, tilted 15 degrees toward that same +Z side. It starts near +10 degrees and setting, and can be up in the day or the night. When the giant disc covers the sun, the sun disc is behind the giant and the sun lamp goes dark. The giant lamp stays on its own fade. Disc radius is 120. The sun is `sun_surface.png` centered in the hole of `sun_corona.png`, turning with the starfield, the outer corona fades out, the drawn sun is about 5 percent larger, and the sun disc meets the bright corona ring, so the dark inner fringe does not show. The gas giant is `gas_giant_2.png` on its own slower orbit. The corona and the giant use the alpha already in their pictures. Near-black on the giant reads as transparent so the sky shows through the rings. The lamp is the lighter green from `config/sky.cfg`. Sun light energy is 2.475. Giant light energy is 0.30. Open ambient is 0.03. Cave ambient is 0. Giant warmth is 12, giant radiation is 2.3, and sun radiation is 7. Do not change those giant numbers unless asked.

Discs are drawn 2500 m from the camera along the orbital ray and scaled to keep their apparent size. The night sky is `starfield.png` wrapped 360 degrees and clamped vertically so it is not pinched. Each light aims along the same ray as its disc. A midday basis guard replaces the side axis only when that axis would collapse.

Airborne dust uses the averaged regolith face color. Dust and motes come only from a voxel face when the majority of that face is shown to the sun or the gas giant, including tops and walls. After that majority test passes, face radiation sets the severity. Face exposure follows the live lamp fraction. A face that loses the gas giant and gains the sun keeps dust from whichever lamp is still hitting it. A shaded face still gives neither. Fog and motes use that same face result. Air over a cell follows that cell's top face, so a lit wall does not fill a shaded basin floor. One world dust amount follows sky radiation on the surface: sun sky radiation plus giant sky radiation, using lamp fraction and eclipse cover. Today that is 7, 2.3, and 9.3. Giant-only sky radiation makes a light dust and mote effect. The target has a minimum of 0 and no hard maximum. The eased amount moves toward the target in a straight line. Full rise or fall takes 60 seconds at a 60 minute day. Live time stays `dust_adjust_seconds` times `day_length_minutes` / 60, so the current 10 minute day takes 10 seconds. If the target changes while that pull is running, the pull resets from the current amount to the new target. The world dust amount eases for the whole view, so far dust does not pop with sunrise or sunset. Air dust ramps with the same grouped clocks across the whole dust view. Nearby faces still ramp. Faces that start the same rise or fall close together share one group. After a group finishes, those faces sit settled until their target changes. An in-progress face ramp keeps its clock across a lamp rebuild and catches up if the time tick lagged. The air shader blends the live ramp mix across neighboring cells. Nearby and far air use that same smooth mix. The look scales continuously with the eased amount from light through medium and heavy toward blinding. Walking into shadow or underground does not clear world dust on exposed faces elsewhere. A snapped world map of local surface height covers loaded ground out to 256 m. The height map is ready before the world clock starts. Exposure follows the live lamps. The height-map worker fills that discrete map, stores the majority-lit face exposure, stores a smooth air field of height, loaded weight, and target face gain, and stores a smooth ramp-air field of previous sun and giant gain. The mote shader reads the discrete maps. Group ids stay discrete for motes. The air shader reads exposure from that smooth field once per step and reads ground height at both ends of the step. The shadow march reaches a basin rim at a low sun. The frame pastes at most one finished map. The frame does not sample voxels. Dust exists only in the 20 m layer above exposed ground, out to 256 m. At the exposed surface, dust is at the current eased amount. Over the next 20 m straight up, dust falls in an even ramp to zero. Dust onset at the surface and at the top of the 20 m layer is gradual, with no faint hard blend lines. Dust continues out to the 256 m view edge and can exist at the player's feet on exposed ground. The camera may fly above that layer and still see it. Dust draw distance stays 256 m. The distance the dust can be viewed from is 1024 m. The air shader does not clip dust from the camera height. The air overlay stays full resolution. Neighboring map cells still blend across the whole dust view. The outer step stays 2 m at every dust distance, so walking does not slide a seam, and each step integrates the sloping 20 m layer in fine pieces so a sunlit crater shadow does not draw diagonal sheets that slide as you walk. Nearby faces still ramp. Looking straight up still has no 2 m grid. The haze stays locked to the world. Dust stays world-locked. There is no wind. Walking or changing distance does not slide or pulse it. A farther look reads thicker only because the ray travels through more of that same dust. Nearby air stays thinner because there is less dust between the camera and the nearby ground. Density is not raised with distance. Dust density is one third lower. The haze scatters more light while the view stays readable. Dust is visible against the black sky and partly veils it. It does not fully hide the sky, stars, sun, or giant. Motes stay inside the nearby 3 by 3 of 16 m chunks. Motes stay on the discrete face cells. Motes stay on the ground when the camera flies up. Live mote count follows the eased amount: giant 240, sun 600, both 800, and the count keeps scaling if exposure goes above 9.3. Mote draw size is 80 percent smaller. The block faces stay unpainted. Dust stays air, not a coat. The frame stays near 75 FPS.

Looking at the risen sun still glares around the disc, and the rest of the view stays readable instead of washing to white. The aura stays at about two thirds of the previous peak. The look-at-sun glow follows how many of 30 points around the rim of the sun disc the player can see. One visible point is about 3.3 percent. Thirty visible points is full glow. The glow scales with those visible points, and hides when none are visible. Sunlit regolith and ice stay blinding. Daylight washes the surface moderately brighter and more washed out, with a subtle glow on sunlit ground. Sunlit ground keeps that wash and gains an aura around the lit faces. That sunlit-ground bloom is another 50% stronger. Shadows stay dark. The gas giant does not get this glare. The visor stays later. The sun disc and corona hide when terrain blocks the sun. Godot 4.8 rejects `return` in `fragment()`. That failed glare shader blacks the view when looking at the sun. The look-at-sun shader keeps that `return` out.

Block faces are the 256 pngs in `assets/art/voxels`, one image per face, not generated flecks. Specular is off, because glints exaggerated underground light leaks. Terrain wash, light-cancel, and sun boost keep the current look, and they may share one face draw. Air does not hide neighboring faces. Solid cubes do. The blocky mesher has occlusion on, so faces between two solid blocks are not in the mesh. Godot frustum-culls each 32 m mesh. There is no extra frustum pass.

## The frame

The frame tick is the most critical layer and keeps only what must be true this frame: the player, where they are, and stats that change with time. The time tick is second. It may fall behind, and it must catch up from where it left off. It does not stop and restart. The world and ambiance tick is loosest and may drop time so the frame stays high. Scripts stay off the frame unless the frame itself must update them. Generation, noise, collision, ranking the chunk list, and any walk of the world stay on workers. The frame does not wait on a worker, and a worker does not wait on the frame. The frame may publish the viewer position, writing the vertical extent from the sky-cap constant when the viewer is published, and paste at most one block that is already finished. A loading gate may ask is_area_meshed for a few remembered blocks. The frame stays near 75 FPS.

Repeated scene-tree searches, a second aim ray in the same frame, and environment samples of unloaded voxels do not belong on the hot path. Node lookups are cached. The aim ray is cast once per physics frame. The environment sim skips when the player has not moved a full block, skips voxels that are not loaded, and spreads the uraninite cube across frames. Balance rates for that sim stay as configured.

Code written from now on writes a readable line to `temp/game.log` when it fails or when something unexpected happens, so a later read can say what it was, where it was, and why. The line is named so a person can tell what was recorded. Ordinary success is not logged every frame. A later pass will add these lines to the scripts that already exist. This pass does not.

## World streaming

The voxel viewer requests a box. Mesh blocks are 32 m. The surface view is 256 m across. Depth is counted in 16 m columns from the player. The 3 by 3 is 112 m down. On the surface the loaded ground is a cylinder of the current view distance inside that 256 m reach. The circle touches the faces of the square and the corners stay empty. Vertical reach on the surface is the sky cap. Every column out to 256 m has the surface block plus the air up through the cap. A visible floor or wall opening still generates the neighbor until that face is closed, on every ring, and a sealed cave outside the 3 by 3 stays unfilled. A depth fill in the 3 by 3 does not pull the rest of a cave network across the view. A cliff face, where a taller column stands beside a lower neighbor, is generated on every ring for the blocks between the lower surface and the taller surface. Depth under a closed column stays 112 m down in the 3 by 3. Sky is generated on every ring. Underground at shelter 1 is still the 112 m sphere. Spawn stays 16 m. Once shelter_amount() is 1, generation is still only the 112 m sphere. That is when exposure has reached underground_c (-20 C). Fills run nearest column first, from where the player is now, and the top block of a column comes before the blocks under it. Unfinished depth under a column that already has its top block does not hold the next column's top block. A kept surface or sky block the cylinder includes is written when the viewer requests it and is not left as a finished empty chunk. A waiting or in-flight block does not turn that request into finished air. If that fill cannot finish on the request, the later paste still lands on the placeholder. The worker still prefers the closer stored step when it fills a block that is actually waiting. A block the cylinder is not generating does not hold the next column. The frame does not rank that list, sample, or generate. There is no far mesh. Directional shadows stay double-sided. The shadow distance still reaches the far corner of the 256 m box, so the lit rim stays in the map, and the light shell stays. Both directional lights use a shadow blur of 0.4. The directional shadow map is 16384. Splits, bias, and pancake stay on the engine defaults, so normal bias stays 2 and depth bias stays 0.1. The disc, the lamp energy, and the shadow aim all use the real direction every frame.

Play starts with the viewer at 16 voxels. Input stays locked until the player has snapped to the surface and the 32 m mesh blocks inside that view, and inside the view sphere, are meshed. The check uses `is_area_meshed`. It does not call `get_voxel` or a raycast. Those can generate on the thread that asks. Diagonal corners of the box are not part of the wait. After the start square, view distance grows by about 4 voxels a frame until the surface view is 256 m across and the vertical reach is the sky cap. The first frame stays at the spawn distance. The engine only asks for blocks inside the current view. The circle matches the view distance and does not extend past 16 chunks. A block whose closest 16 m chunk is past that reach is not generated.

The start gate is a square of start_square_chunks (5) in `config/world_generation.cfg`, centered on the spawn chunk. The loading bar finishes when that square is on screen. Distances stay in config. The column step is 16 m. Until the gate opens, the screen is blank except a loading bar, the mouse cannot look, world time does not change, and survival stats do not tick. The tree is not paused. Corners outside the horizontal circle stay ungenerated.

The sky cap is column depth, plus hill amplitude, plus the tallest crater rim, plus the 2 m margin. Blocks above that cap stay ungenerated.

The dictionary keeps every filled chunk for the run, so walking back does not run noise again. The viewer still unloads meshes and collisions that leave the box. The whole 150-block column is not kept loaded. A block left unfilled because it sits outside the kept depth is not stored. The normal fill runs when that column later lies inside the kept depth. A block that was filled is still never rebuilt from noise.

## Memory and the session file

The in-memory map is the world for the run. Workers copy bytes into it. They never call SQLite. The binding is not thread-safe.

There is no SELECT during play. `open_session` deletes a leftover `temp/session.sqlite` and starts empty. A missing memory key is a miss, not a disk read. A future load, which does not exist yet, is the only time SQL would be read back.

The main thread does not flush every frame. Every 300 seconds it writes chunks that are not on disk yet, about 4 a frame, then stops until the next five minutes.

Quit and quit-to-menu close and delete the temp database. They do not flush the whole map first, because that write is thrown away. Death does not discard the session, does not change scene, and does not roll a new world.

Quit sets `MoonGenerator.shutting_down`, waits 3 frames, and leaves. The generator returns immediately and writes nothing. Viewer distances stay as they are. Terrain processing stays on. `set_world_seed` clears the shutdown flag.

`temp/` and `addons/` stay gitignored. Do not add a `.gitkeep` in either. The `temp` folder itself stays. Temporary files created for a task are deleted after that task's check passes. `temp/session.sqlite` is the game cache, not an agent scratch file. Do not let several agents run Godot at once. That locks the session file.

## Terrain, ores, and light

The surface is the first empty voxel above the solid column. A flat column is about 150 blocks. Hills are about one meter and long, not a few meters of short bumps. Bedrock is the bottom 6 blocks, a flat floor, unmineable and unplaceable. Craters overlap and cannot cut bedrock. Terrain is not filled with air to seal light or to cap the edge of the view.

Above bedrock, from the local surface down: about 3 blocks of regolith, then basalt, gabbro, and peridotite. Ice on a crater floor is one block thick and hugs the bottom edge. A floor of 12 m radius or less is all ice. A larger floor keeps regolith in the middle. Regolith skin is ore-free. Micro, small, and medium bowls pepper the surface. Large and huge craters are common enough to meet on a walk. Wide craters are 40–70 m, between huge (max 30 m) and basin (min 90 m), less common than huge and more common than basins. Basins stay the rarest tier, but they are more common than they are now. The wall ratio radius * (10 / 90) holds from 22 m up: huge, wide, and anything larger that is not a basin. Below 22 m the wall lengthens in a straight blend toward half the radius at 4 m. It is still a straight drop onto a flat floor, not a parabola. Basins stay on their own 10 m rim. A raised rim is absent at radius 8 m and below, then grows with radius. The largest basins are ringed by a low hill, about 8 m. Basins keep a flat floor. Huge crater radius max is 30 m. Basin radius max is 113 m. Depth, cell size, rarity, and the rim curve stay in `config/world_generation.cfg`.

Caves are tunnels, ravines, and caverns. Each type has a cell, a rarity, and a range, the same way craters do. Some open at the surface. Some stay sealed. They can sit at any depth and can touch bedrock. They do not carve bedrock. Rates stay in `config/caves.cfg`.

Host-rock bands live in `config/world_generation.cfg`. Ore depth bands live on each ore piece. Iron, copper, and silica are shallow (about 4–40). Bauxite, nickel, and ilmenite are mid (about 40–90). Gold, uraninite, and crystal are deep (about 90–150). Each ore is its own pocket: site about 10 blocks, copper about 1 cell in 4, silica about 1 in 6, iron and the deeper ores about 1 in 7, each with its own salt, and period-3 noise must reach 0.82. A chunk already in this run's memory keeps the ore it was born with until a new launch.

Ground metals are named Iron ore, Copper ore, Gold ore, and Nickel ore. Bauxite, Ilmenite, and Uraninite keep their mineral names.

`world_seed` 0 rolls once onto `Balance.world_seed` and does not rewrite `config/game.cfg`.

The sun and the gas giant are directional lights. Discs are drawn about 2500 m from the camera. Heat and radiation follow the lamp direction and the lamp fraction. Direct light requires the body to be in that light. Nearby lit ground can still reflect a share. A cave mouth stays in that light.

The sun lamp stays dark at or below -4 degrees and is at full energy at or above 4 degrees. The gas giant lamp stays dark at or below -8 degrees and is at full energy at or above 8 degrees. Between those elevations the intensity is the fraction of that lamp's span, the same on the way up and the way down. Helmet spots are not directional and stay on. Lamp shadows are on while energy is above 0.

The block-face shader uses those same spans. The warm sun is cancelled on every face below sin(-4 degrees), and the upward skim ends at sin(4 degrees). A directional light with green above red uses the gas giant span: full cancel below sin(-8 degrees), and the upward skim ends at sin(8 degrees). Between the floor and full, only upward skim faces are cancelled. Spots stay excluded. Do not retune the star shader, giant light energy, giant warmth, or giant radiation unless asked.

Terrain shadows are double-sided so a ray leaving a mine hits the outer face from the back. A shadow-only shell sits inside the view box: walls about 4 m thick from y = 0 to the surface, a floor under bedrock, rebuilt after the camera moves about 16 m. The shadow shell is rebuilt on a worker after the camera moves about 16 m, and the frame only installs the finished mesh. Columns are about 8 m apart and use the highest of the corner and center surface samples so a dip cannot open a gap. The shell is not a colored mesh. Cull is disabled on it so both sides exist for the shadow ray. Light is sealed with those shadow faces. Both directional lights use a shadow blur of 0.4. The directional shadow map is 16384. Splits, bias, and pancake stay on the engine defaults, so normal bias stays 2 and depth bias stays 0.1. The disc, the lamp energy, and the shadow aim all use the real direction every frame.

Rock has to block the sun. Light still shining through underground blocks while the sun is setting is not confirmed fixed. Headless cannot prove it.

## Player

Gravity is 5, in `config/player.cfg` and in the project setting, and the player applies `Balance.gravity`. Jump speed is 4.8, about a 2.3 m hop. A hop does not cause fall damage. Landing faster than 9 m/s deals 4 health per extra m/s. The spawn drop does not count. The first surface snap stores `world_spawn` on the player. R respawns there: teleport, zero velocity, alive, health and oxygen restored to 100. Inventory and terrain stay. The death title is "You died." The Grox line stays as it is. The same world continues.

Fly is a dev tool. Space up, Left Ctrl down, about 8 m/s, gravity off. Shift is reserved for a later sprint.

If the chunk under the player, or the chunk one step along the move, is not meshed, that move stops. Gravity and fly do not carry the body into it.

The matter converter sits at `(0.16, -0.07, -0.13)`. The beam runs from the muzzle to the crosshair. The aimed block face gets a thin unshaded outline of that face only, hidden when look is locked.

Mining and placing need the converter. Mine time is block seconds times the tool multiplier. Energy on break is those seconds times `mine_energy_scale` (0.1). Place is instant, half that energy, then a 0.1 s cooldown. Basalt at 4 s costs 0.4. Bedrock is unmineable. Instant mine still spends energy, still needs the converter and backpack room, and waits 0.1 s between breaks.

If the aimed 6 m span is not loaded, mining and placing wait. They do not generate that chunk on the thread that asked. The outline hides for that frame. Mine progress stays where it was.

## Survival and the suit

Hunger, thirst, oxygen, heat, cold, and radiation sickness do not damage the suit. Falls and other non-sickness hits do, at 5% of the damage (`suit_integrity_damage_fraction`). Any radiation field above 0 wears the suit at 0.02 per second.

Core temperature is safe from 33 to 41, heavy outside 30 to 42. Recovery toward 37 is 10 times faster and stops on 37.

Suit energy powers the helmet and block edits. It does not recover on its own. Helmet light energy is 1.84. Helmet spots do not cast shadows.

Hunger, thirst, and oxygen drain at the rates in `config/player.cfg`. The HUD shows Rads/s separate from Dose, and Exposure separate from Core, plus change arrows and an altimeter for altitude and depth. While health is dropping, the vitals name the causes for that tick: Cold, Heat, Radiation, Fall, Hunger, Thirst, or Oxygen. Grox says the same word when that cause starts, and has one-time lines for the first mine, place, damaging fall, shade, and sunrise. Ice is refined in the crafter.

Heat and radiation numbers live in `config/temperature.cfg` and `config/radiation.cfg`. Suit insulation and radiation resistance are read from the survival suit piece. The moon is about 0.8 AU: sunlit exposure near 170°C, night near -160°C, plus up to 12°C from the gas giant. Heat and radiation follow the lamp direction and the lamp fraction. Direct light requires the body to be in that light. Nearby lit ground can still reflect a share. Nearby shaded ground drops that body to little or none. A closed pocket stays near zero. Roof cover is the solid thickness above the body, counted after the air gap up to the roof, over cover_blend_distance. A solid beside the body is still a wall, not a roof. A tight shaft still eases over the existing shaft distance. An open pit eases toward -20°C from depth compared with the width of the hole. A pit about 20 across can already be cooling by about 20 blocks down. Full underground cold for that size lands around 40 to 80 blocks down. A wider hole cools more slowly. A narrower hole cools sooner. At pit_full_depth (default 80) an open pit is fully underground. The stronger of the roof, the tight shaft, and the pit blend wins. Night, sunlit, underground, and cover-distance numbers stay as they are. The pit curve lives in `config/temperature.cfg`. Uraninite is the only radioactive ore. Each block adds a falloff out to 6 m, and the spike is capped. Dose climbs from the sky rate and recovers over time. Light radiation damage starts at dose 50 and heavy damage at 80. There is no always-on background radiation. Suit radiation resistance and thermal insulation stay at 0 until a real suit system changes them.

Core starts at 37. It follows exposure slowly (`core_follow_rate`). It is safe from 33 to 41 and heavy outside 30 to 42. Recovery toward 37 is 10 times faster and stops on 37.

There is no global freeze of every stat. Each of health, hunger, thirst, oxygen, suit energy, suit integrity, temperature, and radiation can be paused on its own. A paused stat does not change and does not kill. Paused suit energy lets a spend succeed without moving the number. Paused health ignores damage. Paused suit integrity ignores wear and hits. Paused hunger, thirst, and oxygen skip their drain. Paused temperature skips core drift. Paused radiation skips dose gain and recovery.

## Inventory and crafting

The backpack is 24 ordered slots. The hotbar is 9 unique shortcuts, not a second pile. Mining one voxel adds 1 of that material. Placing consumes 1 of the selected hotbar material and puts that id back. Using the last unit clears it off the hotbar. Empty slots show no count. Equipment is the suit, the tool, and 3 upgrades. A new run equips the survival suit and the matter converter. The hotbar starts empty. The backpack starts with 1 oxygen, 1 water, 1 basic suit recharger, and 3 emergency rations. A ration restores 40 hunger. Nothing crafts it. Hotbar use of oxygen, water, or the recharger restores 40 of that pool, capped at 100. Hydrogen has no use yet. Oxygen and hydrogen each have their own picture. Right-click Use on a backpack consumable spends one.

The inventory card is locked at 496 by 580. Cell size comes from that fixed size, not the live panel, so Use or a drag cannot grow it. While inventory or pause is open, the wheel does not change the hotbar and number keys do not select. Hover plus a number still assigns. Assigning a hotbar id clears it from the other slots.

Carried item pictures come from `assets/art/items`. Oxygen and hydrogen each have their own picture. The ice recipe that makes both uses a pair picture built from those two tank pictures. The tanks sit closer together, and the craft row draws that pair at 32 so the recipe buttons stay with the other rows. The queue square stays 64. Slot icons stay 64. Block icons for placeable voxels still use the world face texture. The suit picture stays as it is. The 3D item models are stored but not set up yet. Item ids sit above the voxel ids. The blocky library is built through the highest voxel id. An id in that range that is not a voxel gets an empty model. Air stays model 0. Items are not voxel models. Each stored 16 m block is 8192 bytes.

Tab opens the backpack. The crafting control swaps that same panel. The craft page does not show suit integrity. A 22 px status line sits above the queue and uses `status_text()` only, so the seconds are not printed twice. Queue squares are 52 px. Recipes are two columns. The ingredient line shows on hover. Min sets 0. Max sets the most that can be queued. The count moves from 0 to 1 only when the recipe first becomes affordable. A manual 0 while ingredients remain stays 0.

The queue holds 8 jobs. One job runs. Ingredients are taken when the job starts. A started job finishes. Unpaid jobs that have not started are dropped. A finished job that cannot fit pauses at 0.0 s, spends no energy, and deposits when a stack fits. Craft drains 0.1 suit energy per second and stops at 0 without cancelling the job. Instant craft sets the running job's time to 0 on the next tick. Ingredients are still consumed. A full backpack still pauses.

Suit recipes, and no other station: 2 ice to 1 water (3 s); 2 ice to 1 oxygen and 1 hydrogen (3 s); 2 regolith to 1 regolith sand (5 s); 2 basalt to 1 basalt sand (5 s); 5 copper ore to 2 copper ingots (10 s); 5 iron ore to 2 iron ingots (10 s); 5 bauxite to 2 aluminum ingots (10 s); 1 sand and 1 water to 1 electrolyte (3 s, either sand); 2 copper ingots, 1 iron ingot, and 1 electrolyte to 1 basic suit recharger (8 s). The craft button reads "Crafting →" and the way back reads "← Inventory". Opening the panel starts on the backpack.

## Dev menu, clock, and the main menu

F1 opens instant mine, instant craft, and fly, plus a row for each of the eight stats: a number field that applies on leave or Enter and is not overwritten while focused, Pause, Refill, and Empty. Temperature has no Empty. Refill sets the six bars to 100, temperature to 37, and radiation to 0. Empty sets the six bars to 0 and radiation to 100. Each stat pauses on its own row.

The clock reads the sky rig. It shows `HH:MM`, 06:00 at sunrise and 18:00 at sunset, over `day_length`. It hides if that method is missing.

Main-menu buttons do not grab focus. Highlight is hover only.

## Sound

Files live in `assets/audio`.

`bed.ogg` loops. Sheltered volume is 0.12. Open volume is 0.50. `matter-converter.ogg` loops while the mine button is held with the converter out, even if the ray hits nothing. Place plays a blip of about 0.1 s on a separate player. `damage.ogg` plays for falls and other hits that are not hunger, thirst, oxygen, heat, cold, or radiation. `mine.ogg` still plays on break. Jump and land stay.

Addon sounds stay in the addon folder.

## Dependencies and the repo

Voxel Tools is installed from the Zylann GDExtension into `addons/zylann.voxel/`. godot-sqlite 4.9 (SQLite 3.51.0, class `SQLite`) is documented in `DEPENDENCIES.md` and unzipped into `addons/godot-sqlite/`. Do not commit or push `addons/`. `*.import` stays gitignored.

`CHANGELOG.md` records what shipped. A slice adds one new section at the top of the changelog. Older changelog sections stay as they were written.

Commit only when asked. Do not push unless asked.

## How agent work is done

Split a task across as many agents as the work supports. A one-line change stays with one agent. Do not hold an agent back only because another agent also needs the same file.

Before launch, mark each file exclusive or shared, and tell every agent what the others are changing so it leaves that behavior alone. An exclusive file has one writer. A shared file is copied to `temp/agent-merge/<task>/base/` first. Each agent writes its proposed copy and a note under its own folder and does not write the real file.

One wirer is the only process that writes the shared files afterward. It applies every agent's diff. Where two diffs touch the same lines, it rewrites that region so both intents still hold. If they cannot both be true as written, it changes the wiring or sends the clash back to the agent that must rewrite, then merges again. It does not drop an intent and it does not stop with the clash unresolved.

After the merge, one check runs. For game scripts that is the headless world scene. When the check passes, delete the temporary files from that task. Leave `temp/` and `temp/agent-merge/`.

The planner reads this file and does not edit it. Before a plan is written, and again before a build edits code, read the frame rule and say whether the change puts any new work on the gameplay frame. If it does, the disclaimer names that work and why the frame cannot be correct without it. If it would scan the world, generate, or rank on the frame, the plan does not include it. The executor stops when a build would hitch in a way the plan did not allow. A plan may add, change, or remove rules when the user is changing the game. Every plan starts with a game-rules disclaimer. That block is the first thing in the plan, before the work. It says what will be added, changed, or removed, or it says that no game rule changes. There is no plan without that opening. The executor reads this file again, then edits it only as the confirmed plan's disclaimer describes. Write the current rule only. A line that no longer holds is deleted, not kept as history. If the build would conflict with this file in a way the plan did not disclose, stop and say so.
