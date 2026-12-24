# Astrosol changelog

## The sunshade is a stronger gold and cuts more light

`VisorShade` keeps its scratches and shifts from a pale gold to a richer, darker gold. The pane alpha rises from 0.42 to 0.58, above the visor glass alpha of 0.18, so the lowered shade tints the view and lets less light through than the regular visor. The world stays readable through the shade. Code still does not paint a new tint. The finished suit is `assets/art/equipment/suit/suit_with_helmet_rig.glb`, with the eleven suit clips kept. No new per-frame work. The frame stays near 75 FPS.

## A confirmed plan no longer starts with a context summary

The executor no longer writes a short context summary before a confirmed plan starts building. The pre-build context rule file is gone. Older changelog sections stay as they were written. No new per-frame work. The frame stays near 75 FPS.

## Look down and up open to 5 degrees off absolute

Look down stops 5 degrees above straight down. Look up stops 5 degrees below straight up. On the 0-180 scale, straight down is 0 and straight up is 180, so the lowest look is 5 and the highest is 175. Mouse pitch and the hard-land ending pitch clamp to 85 degrees from horizontal. Neck nod stays. The camera still draws the helmet and both arms, not the chest or legs. No new per-frame work. The frame stays near 75 FPS.

## H waits until the visor clip finishes

H still toggles the sunshade. A second H does nothing until the current `visor_down` or `visor_up` clip time finishes. Key repeat does not start another slide. After the clip finishes, the next H starts the opposite slide from the start. The lock lasts for that full clip time. The visor one-shot idle flag does not release it. Shade fade stays on the player. No voxel sampling on the frame. The frame stays near 75 FPS.

## Helmet lag stays within 12 degrees of the look

The helmet mesh still follows the live look with a short soft lag of about a tenth of a second, then catches up when the mouse stops. After each lag step, helmet yaw and pitch stay within 12 degrees of that live look. A fast flick cannot swing the helmet far enough to show its back. Camera look stays locked to the mouse. Neck nod stays. Helmet lag stays on the player. No voxel sampling on the frame. The frame stays near 75 FPS.

## The matter converter aims from the hold pose

While the matter converter is held, aim starts from the `hold_tool` pose already on the skeleton that physics tick. `Shoulder.R` turns in yaw and pitch for the coarse aim, then `UpperArm.R` turns in yaw and pitch for the remainder, so the live muzzle points at the same crosshair point the beam already uses. The converter muzzle is local +X. `ToolSocket.R` holds the converter at identity. The hold-pose roll stays, so the glove and converter do not spin. Shoulder and upper-arm pose position and scale stay on the hold pose. The shoulder turn is clamped at 40 degrees. The upper-arm turn is clamped at 50 degrees. The aim reuses the physics-tick hit. There is no second aim ray. Aim pauses during `visor_down` and `visor_up`, and while the visor slide clip runs, so the shade-pull arm still plays. The hold-item pose stays. After the arm turns, the beam redraws from the live muzzle. The beam still starts at the live muzzle and ends on the crosshair. Arm aim stays on the player physics tick. No voxel sampling on the frame. The frame stays near 75 FPS.

## Dust stays off the visor

The air overlay still sits 0.50 m ahead of the camera, past the helmet and visor. `VisorGlass`, the light and heavy crack panes, and `VisorShade` stay see-through and write depth. The overlay now draws after those panes, and overlay depth test stays on, so visor pixels that already wrote nearer depth reject the haze. The haze no longer paints layer lines on the glass. Motes also draw after those panes. Opaque `HelmetRing` and `HelmetFloor` still occlude dust. The near-helmet dust skip stays 0.42 m. Dust density and mote counts stay. Godot 4.8 still rejects `return` in `fragment()`. The air shader keeps that `return` out. Visor depth and draw-order setup stays at load. Overlay placement still follows the camera on the sky update. No voxel sampling on the frame. The frame stays near 75 FPS.

## The helmet neck hole is a black light block

`HelmetFloor` is now a thick black disk across the neck hole, opaque on both sides. On the suit the collar rises through that hole, so the suit floor also carries a black cap over the collar. The cap stops short of the visor, so a forward look stays clear. Looking down from inside, the neck reads black and the suit collar stays hidden. Rays up through the neck hit that black layer. The finished suit is `assets/art/equipment/suit/suit_with_helmet_rig.glb`, with the eleven suit clips kept. No new per-frame work. The frame stays near 75 FPS.

## A hard land keeps the look where the clip ended

A damaging landing still plays `fall_damage`. During that clip the camera follows the visor, movement stays locked, and mouse look stays ignored. When the clip finishes, the ending camera yaw and pitch copy onto the player look, pitch stays inside the 75 degree limit, and the helmet lag snaps to that look. The view does not restore the pitch from before the fall. Look continues from the clip's last facing. Hard-land camera and the look adopt stay on the player. No voxel sampling on the frame. The frame stays near 75 FPS.

## Every sunshade toggle slides, and the glare cut fades with the clip

H still toggles the sunshade. Each toggle fires `visor_down` or `visor_up` and plays that clip from the start, so the shade and the pull arm run every time. The slide, the Visor bone, and the look-at-sun glare cut follow that clip time. The fade does not end just because the visor one-shot reports idle. The Visor bone snaps only after the clip time finishes. `VisorShade` stays unrendered while parked, and stays rendered from the start of `visor_down` through the end of `visor_up`. The glass keeps its golden tint from the art. Code does not paint that tint. Shade fade stays on the player. No voxel sampling on the frame. The frame stays near 75 FPS.

## Looking down shows the helmet and both arms

The camera draws the helmet and both arms. `SuitHard`, `SuitSoft`, `SuitMetal`, and `SuitRubber` stay as shadows only, so the full suit still casts the sun and gas-giant shadows. Camera-visible copies keep only triangles weighted to the shoulders, upper arms, forearms, and hands, with the same materials and skin. Helmet, visor, cracks, leak meshes, and held props stay on the camera. Neck nod stays. Pitch stays 75 degrees. The arm split runs once at suit load. No voxel sampling on the frame. The frame stays near 75 FPS.

## Dust stays behind the face shield

The air overlay sits 0.50 m ahead of the camera, past the helmet and visor, so the haze is outside the face shield. `VisorGlass`, the light and heavy crack panes, and `VisorShade` stay see-through and write depth, so dust and motes stay behind the glass. The world still shows through. The gold shade tint stays from the art. The overlay still draws before those panes. Opaque `HelmetRing` and `HelmetFloor` still occlude dust. The near-helmet dust skip stays 0.42 m. Dust density and mote counts stay. Godot 4.8 still rejects `return` in `fragment()`. The air shader keeps that `return` out. Visor depth setup stays at load. Overlay placement still follows the camera on the sky update. No voxel sampling on the frame. The frame stays near 75 FPS.

## The matter converter aims at the crosshair

While the matter converter is held, `Shoulder.R` and `UpperArm.R` turn so `ToolSocket.R` points at the same crosshair point the beam already uses. The aim reuses the physics-tick hit. There is no second aim ray. The shoulder turn is clamped so the arm stays readable. Aim pauses during `visor_down` and `visor_up`, so the shade-pull arm still plays. The hold-item pose stays. The beam still starts at the live muzzle and ends on the crosshair. Arm aim stays on the player physics tick. No voxel sampling on the frame. The frame stays near 75 FPS.

## The sunshade renders with the slide, and the glare cut fades

H still toggles the sunshade. `VisorShade` stays unrendered while it is parked up and out of view. The moment `visor_down` starts, the shade begins rendering and stays rendered while it is down. The moment `visor_up` starts, it keeps rendering through that slide, and rendering stops only when `visor_up` finishes. The glass keeps its golden tint from the art. Code does not paint that tint. The look-at-sun glare cut fades in and out with the slide instead of switching on the keypress. Shade fade stays on the player. No voxel sampling on the frame. The frame stays near 75 FPS.

## Fly loops float, and a hard land drops the look

Fly loops `float`. A jump plays `jump`, then `float` while airborne. A normal landing plays `land`. A damaging landing plays `fall_damage`. During `fall_damage` the camera follows the visor so the look drops toward the floor, and the player cannot move until that clip finishes. Hard-land camera and fly pose stay on the player. No voxel sampling on the frame. The frame stays near 75 FPS.

## Dust stays outside the visor

The air overlay depth-tests against opaque helmet geometry and draws before the see-through visor panes, so dust stays in the world and does not paint through the visor or helmet interior. Dust density and mote counts stay. Godot 4.8 still rejects `return` in `fragment()`. The air shader keeps that `return` out. No new per-frame work. The frame stays near 75 FPS.

## The matter converter fires a take beam and a place beam

The flat ribbon is a 3D blue beam built in code. Take pulses travel from the aimed voxel toward the muzzle. Place pulses travel from the muzzle toward the place cell. One place plays the place beam for 0.25 seconds. Holding place keeps that beam looping. Place stays instant. Place cooldown is 0.05 seconds. The beam still starts at the live muzzle. The face outline stays. Beam pose stays on the player physics tick. No second aim ray. The frame stays near 75 FPS.

## A faint red lamp lights the helmet interior

The upper-right `HelmetLight` stays. A second lamp sits at the camera inside the helmet. It stays on, very faint red, short range, and lights only the helmet interior meshes. It does not light terrain or the world outside the visor. It does not drain suit energy. The lamp mount stays on the player. No new per-frame work. The frame stays near 75 FPS.

## A confirmed plan starts with a context summary

Right before a confirmed plan starts building, the executor writes a short context summary: what the plan changes, what is already true, and what must stay untouched. The summary stays with the work so a later compact is less likely to land mid-slice. No new per-frame work. The frame stays near 75 FPS.

## The sunshade sits centered on the visor

The lowered sunshade now seats at 57 degrees, the angle that lands it on the glass. The earlier 58 degree seat left the shade low, with a larger gap at the top of the visor. `VisorShade` is 1 percent larger, so the lowered pane covers the visor rim. The shade still parks up out of the view. `visor_down` and `visor_up` keep the same hand motion. The eleven suit clips stay on the rig. No new per-frame work. The frame stays near 75 FPS.

## The sunshade carries a light gold tint

`VisorShade` is a light gold lens. The gold albedo stays. Alpha is 0.42, metallic is 0.06, and transmission is off, so the pane stays see-through and adds a light warm cast. Both faces stay drawn. The shade still parks up and comes down on `visor_down` and `visor_up`. The eleven suit clips stay on the rig. No new per-frame work. The frame stays near 75 FPS.

## The visor crack panes look through to the world

A new run starts at 50 percent suit integrity, so `CrackLight` is visible. That mesh is a full visor pane just in front of `VisorGlass`. The light and heavy crack panes are now see-through from inside the helmet: alpha blend, no depth write, both faces drawn, and a low pane alpha so the world shows through. The crack normal maps and per-pixel shading stay, so the light crack still reads at 50 percent and the heavy crack still reads below 20 percent. Sun and other lights still catch the glass, shade, and cracks. Crack visibility, leak meshes, and the ring and floor cull stay as they were. Crack material setup stays at load. Crack visibility stays on the player physics tick. No new per-frame work. The frame stays near 75 FPS.

## The helmet ring opens at the visor

`HelmetRing` had two flat cap faces just in front of the eye, left by the visor cut. Those faces sat on the ring and hid `VisorGlass` from inside the helmet. The caps are gone. The helmet frame stays. A look ray from `CameraSocket` now hits `VisorGlass` first. The eleven suit clips stay on the rig. No new per-frame work. The frame stays near 75 FPS.

## The visor looks out, and the helmet follows the mouse

The camera sits at `CameraSocket` and looks out through the visor. `VisorGlass` is see-through from inside the helmet: alpha blend, no depth write, and the imported normal map, roughness, and specular stay so lights still catch the glass. `HelmetRing` and `HelmetFloor` stay as the helmet frame. The black floor no longer fills a downward look from inside. A new run still starts at 50 percent integrity with the light crack. Mouse look stays locked to the view. The helmet mesh follows that look with a short soft lag of about a tenth of a second, then catches up when the mouse stops. Look down stops at 75 degrees. Look up stops at 75 degrees. Pitch nods the helmet from the neck instead of spinning it in place. The helmet lamp still starts off and toggles with F. It leaves the camera and sits on the upper right of the helmet, outside the shell, so the beam does not start inside the helmet. There is no lamp mesh. Energy stays 1.84. The cone stays 42 degrees. Shadows stay off. The voxel viewer stays on the player Head. Sun light energy, lamp energy, lamp cone, and landscape brightness stay. Camera follow runs on the render frame as well as the physics tick, because mouse yaw and pitch arrive between physics frames. Helmet lag, visor state, held props, and the lamp mount stay on the player. The frame does not sample voxels, generate, or rank chunks. The frame stays near 75 FPS.

## The voxel viewer stays on the old eye point

The camera sits on `CameraSocket`, about 0.16 m toward -Z from the old eye. The voxel viewer stayed on the camera, so VoxelTerrain put the viewer in the previous 32 m mesh cell. The +Z start-square meshes then waited on neighbor data that never loaded, and the loading bar stopped near three quarters. The viewer now rides on the player Head, which stays at the old eye point. The camera still looks through the visor. No new per-frame work. The frame stays near 75 FPS.

## The player wears the suit in the world

The first-person body is `suit_with_helmet_rig.glb`. The suit mesh casts the sun and gas-giant shadows. The camera sits at `CameraSocket` and looks through the visor. A placeable hotbar voxel, or an empty hotbar, keeps the matter converter on `ToolSocket.R`. Any other selected carried item uses the hold-item pose and shows that item's finished 3D model on `HandSocket.R`. H toggles the sunshade, which starts up and cuts look-at-sun glare while down. The survival suit keeps id 27 and uses `suit_item.png`. A new run starts at 50 percent suit integrity, so the light visor crack is visible from the start. Below 20 percent the heavy crack shows, the `oxygen_leak` clip and `gas-leak.ogg` loop, and oxygen drains at twice the normal rate. A suit repair kit restores 40 integrity, capped at 100. A new run starts with 3 kits. Nothing crafts it yet. A landing that deals fall damage plays `fall_damage`. Play controls and mouse sensitivity live in `settings/controls.cfg`. E is no longer a bind. Sun light energy and landscape brightness stay. Suit pose, camera follow, held prop, visor, cracks, and the leak stay on the player physics tick. Oxygen drain stays on the survival time tick. The frame stays near 75 FPS.

## Heavy visor crack vents a small oxygen leak

The suit-and-helmet rig has a looping `oxygen_leak` clip. The spray starts on the bash of `CrackHeavy` and follows the Head bone, so walk, jump, hold, and visor clips can keep playing under it. A short white jet leaves the outer pane. A light mist sits on the inner pane so the leak can still be noticed from the helmet camera. The leak meshes stay hidden by default and are marked to show with `CrackHeavy`. `CrackLight` stays dry. The ten earlier suit clips stay on the rig. Game scripts still do not show the crack or play this leak. No new per-frame work. The frame stays near 75 FPS.

## Suit repair kit parts stay on one root

Every mesh on `suit_repair_kit.glb` is parented to `SuitRepairKit`. The lid, handle, latches, bins, rails, feet, and REPAIR KIT mark move with that root. The picture and the model stay in `assets/art/items/rechargers/suit_repair_kit`. The 3D model is stored and is not set up in the game yet. No new per-frame work. The frame stays near 75 FPS.

## The suit repair kit is a red toolbox with a top handle

The suit repair kit picture and model live in `assets/art/items/rechargers/suit_repair_kit`. The picture is `suit_repair_kit_item.png`. The model is `suit_repair_kit.glb`. The kit is a red toolbox with a black lid, lid bins, front latches, side rails, and a top handle. The front reads REPAIR KIT. The 3D model is stored and is not set up in the game yet. No new per-frame work. The frame stays near 75 FPS.

## Finished suit assets keep the rig and the suit picture

The finished suit is `assets/art/equipment/suit/suit_with_helmet_rig.glb`. That rig already carries the helmet, the helmet interior, the sockets, and the suit clips. `suit_item.png` stays as the suit picture. The unrigged `suit.glb` and the standalone `helmet_interior.glb` stay in the temp suit and helmet folders for rebuilds. No new per-frame work. The frame stays near 75 FPS.

## A new run starts with 3 med kits that restore 40 health

A med kit is a carried consumable, used the same way as oxygen, water, a ration, or a recharger: hotbar left click, or right-click Use on the backpack. One use restores 40 health, capped at 100. A new run starts with 3 med kits. Nothing crafts it. The picture is `med_kit_item.png`. The 3D model stays stored and unset, the same as the other item models. Piece id is 29. No recipe. Oxygen, water, ration, and recharger amounts stay. No new per-frame work. The frame stays near 75 FPS.

## Large craters of radius 12 m can hold the ice sheet

A worker still samples each column once and caches the surface and the ice flag. The cheap shade cut still tests the +Z sheet during the crater walk with local values only. The column sample does not build a list of crater records. Ice is a one-block sheet that replaces the exposed crater surface in that ice region, including the wall face. It is not a cap sitting on regolith steps. The sheet covers the shaded floor band and climbs 25 percent of the wall height. Only a crater of radius 12 m or more can hold that sheet. A smaller crater than 12 m has no ice. Large, huge, and wide craters of radius 12 m or more keep that sheet on the +Z side, the same as basins. A column can take ice from any crater of radius 12 m or more that covers it. A non-basin floor band is at least 20 percent of that crater's floor radius, and never less than the measured shade width. A radius 22 m crater keeps about 4 m of floor ice. A radius 30 m crater keeps about 5 m. Basins keep the measured shade width from the basin floor radius. Measured bands interpolate from 1 m at r=12, 1 m at 18, 1 m at 20, 1.5 m at 22, 2.5 m at 30, 3.5 m at 40, 6.5 m at 70, and 13 m at basin 113. The +Z arc is 90 degrees, centered on +Z. Radius 12 m to 19 m uses a 60 degree arc. A rim top still fails the 4-block depth check. Shallow radius 12 m walls may fail that check. `ice_ring_m` stays in config and is unused for placement. If the ice test cannot run, the column gets no ice and a named line goes to temp/game.log. Generation does not ray-march the day. The sun path stays tilted 20 degrees. Ice is still chosen on a worker. The frame does not place ice or walk columns. No new per-frame work. The frame stays near 75 FPS.

## Craters of radius 18 m can hold the ice sheet

A worker still samples each column once and caches the surface and the ice flag. The cheap shade cut still tests the +Z sheet during the crater walk with local values only. The column sample does not build a list of crater records. Ice is a one-block sheet that replaces the exposed crater surface in that ice region, including the wall face. It is not a cap sitting on regolith steps. The sheet covers the shaded floor band and climbs 25 percent of the wall height. Only a crater of radius 18 m or more can hold that sheet. A smaller crater has no ice. Large, huge, and wide craters of radius 18 m or more keep that sheet on the +Z side, the same as basins. A column can take ice from any crater of radius 18 m or more that covers it. The floor band is the measured shade width, a radial thickness inward from the floor edge on the +Z arc. A radius 18 m or 19 m crater keeps a 1 m floor lip and a 30 degree +Z arc. Radius 20 m and up keep the measured band and a 45 degree arc. Measured bands interpolate from 1 m at r=18, 1 m at 20, 1.5 m at 22, 2.5 m at 30, 3.5 m at 40, 6.5 m at 70, and 13 m at basin 113. Basins measure that band from the basin floor radius. A rim top still fails the 4-block depth check. `ice_ring_m` stays in config and is unused for placement. If the ice test cannot run, the column gets no ice and a named line goes to temp/game.log. Generation does not ray-march the day. The sun path stays tilted 20 degrees. Ice is still chosen on a worker. The frame does not place ice or walk columns. No new per-frame work. The frame stays near 75 FPS.

## The matter converter sits slightly left, down, and closer to the player

The suit-and-helmet `hold_tool` clip keeps the same hand pose. From the player and the converter, the tool sits slightly left, down, and toward the player. `ToolSocket.R` stays the attach point at the pommel. The matter converter is only a check stand-in and is not on the rig. `hold_item` and the eight earlier clips stay. Game scripts still parent the converter to the camera. No new per-frame work. The frame stays near 75 FPS.

## The matter converter hold sits back against the fingers

The suit-and-helmet `hold_tool` clip keeps the g9 wrist. The glove sits to the right of the pistol grip. The grip sits against the fingers, and the tool sits back toward the palm, closer to the person. `ToolSocket.R` stays the attach point at the pommel. The matter converter is only a check stand-in and is not on the rig. `hold_item` and the eight earlier clips stay. Game scripts still parent the converter to the camera. No new per-frame work. The frame stays near 75 FPS.

## Ice is a one-block sheet on the exposed crater face, including the wall

A worker still samples each column once and caches the surface and the ice flag. The cheap shade cut now tests the +Z sheet during the crater walk with local values only. The column sample does not build a list of crater records. Ice is a one-block sheet that replaces the exposed crater surface in that ice region, including the wall face. It is not a cap sitting on regolith steps. The top voxel stays ice. On a wall step, ice also fills the exposed side down to the lower neighbor surface, so the wall face is ice. Floor columns whose neighbors sit at the same height still ice only the top voxel. The fill may read the four neighbor surfaces of an ice column, the same kind of neighbor read cliff faces already use. The sheet covers the shaded floor band and climbs 25 percent of the wall height. Only a crater of radius 20 m or more can hold that sheet. A smaller crater has no ice. Large, huge, and wide craters of radius 20 m or more keep that sheet on the +Z side, the same as basins. A column can take ice from any crater of radius 20 m or more that covers it. The floor band is the measured shade width, a radial thickness inward from the floor edge on the +Z arc. A radius 20 m crater keeps a 1 m floor lip. Measured bands interpolate from 1 m at r=20, 1.5 m at 22, 2.5 m at 30, 3.5 m at 40, 6.5 m at 70, and 13 m at basin 113. Basins measure that band from the basin floor radius. The arc is 45 degrees wide, centered on +Z. A radius 20 m lip uses a 30 degree arc. A rim top still fails the 4-block depth check. `ice_ring_m` stays in config and is unused for placement. If the ice test cannot run, the column gets no ice and a named line goes to temp/game.log. Generation does not ray-march the day. The sun path stays tilted 20 degrees. Ice is still chosen on a worker. The frame does not place ice or walk columns. No new per-frame work. The frame stays near 75 FPS.

## Crater ice uses the measured shade band and a wider +Z arc

A worker still samples each column once and caches the surface and the ice flag. The cheap shade cut now tests every crater of radius 20 m or more that covers the column. Ice is a one-block sheet that replaces the surface regolith on the shaded +Z side. The sheet covers the shaded floor band and climbs 25 percent of the wall height. Only a crater of radius 20 m or more can hold that sheet. A smaller crater has no ice. A smaller overlapping bowl no longer blocks that sheet. The floor band is the measured shade width, a radial thickness inward from the floor edge on the +Z arc. A radius 20 m crater keeps a 1 m floor lip. Measured bands interpolate from 1 m at r=20, 1.5 m at 22, 2.5 m at 30, 3.5 m at 40, 6.5 m at 70, and 13 m at basin 113. Basins measure that band from the basin floor radius. The arc is 45 degrees wide, centered on +Z. A radius 20 m lip uses a 30 degree arc. The wall surface voxel becomes ice on that same arc within 25 percent of that crater's wall height. The sheet stays one block thick, and the regolith under it stays. A rim top still fails the 4-block depth check. `ice_ring_m` stays in config and is unused for placement. If the ice test cannot run, the column gets no ice and a named line goes to temp/game.log. Generation does not ray-march the day. The sun path stays tilted 20 degrees. No new per-frame work. The frame stays near 75 FPS.

## The suit holds the matter converter in the right hand

The suit-and-helmet rig has a `hold_tool` clip. The right arm starts from the item-hold base and rises just enough that the helmet camera can see the tool. The wrist matches the g9 grip look. The glove sits to the right of the pistol grip, and the grip stays clear of the hand. The tool sits back toward the palm, closer to the person, and the muzzle points forward. `ToolSocket.R` is the attach point at the pommel. The matter converter is only a check stand-in and is not on the rig. `hold_item` and the eight earlier clips stay. Game scripts still parent the converter to the camera. No new per-frame work. The frame stays near 75 FPS.

## The sun path tilts 20 degrees, and crater ice is a shaded +Z sheet

The sun path is tilted 20 degrees toward +Z, so noon is 20 degrees off straight up. The sky rig still writes the sun direction on the existing sky update from `SUN_TILT_DEG`, now 20. `config/sky.cfg` `sun_tilt_deg` and `Balance.sun_tilt_deg` hold the same 20 so the generator can read it. The gas giant stays tilted 15 degrees. Eclipse cover, sun light energy 2.475, lamp fades, giant warmth, giant radiation, and sun radiation stay.

Ice no longer rings a crater floor. A worker still samples each column once and caches the surface and the ice flag. The cheap shade cut uses the crater that owns the column: the bowl with the largest positive drop at that xz. Ice is a one-block sheet that replaces the surface regolith on the shaded +Z side. The sheet covers the shaded floor band and climbs 25 percent of the wall height. Only a crater of radius 20 m or more can hold that sheet. A smaller crater has no ice. The floor band is a radial thickness inward from the floor edge on the +Z arc, 1 m less than the measured shade band, never past the shade. A radius 20 m crater keeps a 0.5 m floor lip. Measured bands interpolate from about 0.5 m at r=20, 1.5 m at 22, 2.5 m at 30, 3.5 m at 40, 6.5 m at 70, and 13 m at basin 113. Basins measure that band from the basin floor radius. The arc is 30 degrees wide, centered on +Z. A radius 20 m lip uses a 20 degree arc. The wall surface voxel becomes ice on that same arc within 25 percent of that crater's wall height. The sheet stays one block thick, and the regolith under it stays. A rim top still fails the 4-block depth check. Overlapping craters use the cheap cut on the owning crater. `ice_ring_m` stays in config and is unused for placement. If the ice test cannot run, the column gets no ice and a named line goes to temp/game.log. Generation does not ray-march the day. No new per-frame work. The frame stays near 75 FPS.

## Helmet crack states show from outside and from the eye

`CrackLight` and `CrackHeavy` stay hidden by default on the helmet and on the suit-and-helmet rig. Each crack mesh now has a pane just outside the visor glass and a matching pane just inside it, so a hairline crack and a heavy spider bash read from the outside view and from the helmet camera. Clean glass stays unmarked. The eight suit clips stay on the rig. Game scripts still do not show or hide these meshes. No new per-frame work. The frame stays near 75 FPS.

## The suit visor-up clip matches the visor-down pass

The suit-and-helmet `visor_up` clip now uses the same elbow-out reach as `visor_down`. The shade starts down. The right arm rises, the palm sets on the right of the lowered shade, and the hand and shade slide up together until the shade is parked above the glass. The hand pulls away with the elbow still out, then the arm returns to the ready stance. The shade stays up. The other suit clips stay on the rig. No new per-frame work. The frame stays near 75 FPS.

## The 3D view uses 2x MSAA

The project render setting `anti_aliasing/quality/msaa_3d` is 2x. Screen-space AA and TAA stay off. Face textures, mipmaps, anisotropic filtering, specular, wash, light-cancel, and sun boost stay. The directional shadow map stays 16384. No camera, shader, or environment script changes. The frame does not run an extra AA pass in script. The frame stays near 75 FPS.

## Face textures carry mipmaps and sample them with anisotropic filtering

Each voxel face image gets mipmaps once when the block library builds. After a painted png, a 1x1 stand-in, or a generated albedo is ready, `generate_mipmaps()` runs, then the ImageTexture is created and cached. Mips are not rebuilt later and are not touched on the frame. If `generate_mipmaps()` fails, the full-size texture stays and a named line goes to temp/game.log. Inventory block icons still read `face_texture().get_image()`, which returns the full-size face, so cubes stay sharp. Dust color averaging still loads `regolith.png` on its own. Item pictures stay as they are. Each painted voxel face still draws once. The face shader now samples the albedo texture with linear mipmap anisotropic filtering, so a nearby face stays full resolution and a farther face uses a coarser mip chosen by the GPU from screen size. Repeat wrapping and source-color sampling stay. If the combined face shader cannot load, the Lambert fallback uses the same mipmapped texture with linear mipmap anisotropic filtering. Specular stays off. Terrain wash, light-cancel, and sun boost keep the current look. There is no distance uniform, no 3 by 3 material swap, and no second terrain mesh. The frame does not sample voxels or rebuild textures. Mesh 32 m, view 256 m, spawn 16 m, ores, caves, and the 16-bit channel stay.

## Depth fills stop pulling sealed caves, cliff faces test only the rim, and the cover walk stops in open air above the surface

A worker fill still carves caves in the 3 by 3. A side opening is queued only from a surface block, a cliff-face block, or a block already marked as an opening. A plain depth fill does not queue a sideways neighbor, so a sealed cave outside the 3 by 3 stays unfilled. A surface or cliff opening still queues the neighbor, and that chain continues while the filled neighbor still opens, until the face is solid or the block leaves the view. A cave mouth or wall crack still closes. Floor openings stay on the downward path. Cliff-face blocks stay on every ring. The cliff test reads only the block's rim columns and only the neighbor outside that rim. Opening marks and cliff checks stay on the worker fill. If an opening cannot be queued, a named line goes to temp/game.log. Depth under a closed column stays 112 m down in the 3 by 3. Underground at shelter 1 stays the 112 m sphere. The frame does not rank, sample, or generate. Mesh 32 m, view 256 m, spawn 16 m, ores, caves, and the 16-bit channel stay. The shelter sample still runs when the player moves a full block. Cover still walks straight up and along the same fan through the air under a cave roof, then counts solids over `cover_blend_distance`. A solid beside the body is still a wall, not a roof. Once the chest has climbed from below the local generator surface, open air above that surface ends the walk and returns the solids counted so far, or 0 when no roof was hit, instead of continuing to the sky cap. A chest already at or above the surface still walks the air gap so a roof can be found. Roof, shaft, and pit blends stay. Night, sunlit, underground, cover distance, shaft distance, and enclosure thresholds stay. The frame does not walk voxels.

## Cave roofs count cover after the air gap, open pits cool by depth versus width, and wall openings and cliff faces stay closed

The shelter sample still runs when the player moves a full block. Cover walks straight up and along the same fan through the air under a cave roof, then counts solids over `cover_blend_distance`, and stops at the sky cap. Air under the roof no longer spends that distance. A solid beside the body is still a wall, not a roof. A thicker roof still eases toward **-20°C** over the same cover distance. A tight shaft still eases over `shaft_blend_distance`, and a wide chimney mouth still vents that shaft term. An open pit now eases toward underground cold from generator-surface depth compared with the width of the hole. Eight short wall probes reuse the existing horizontal ring directions and stop at the first wall or `pit_wall_reach`. Pit defaults: `pit_wall_reach` **24**, `pit_aspect_start` **0.5**, `pit_aspect_full` **3.5**, `pit_full_depth` **80**. Depth 0 stays at the surface, including a crater or basin floor. The stronger of the roof blend, the tight-shaft blend, and the pit blend wins. Night, sunlit, underground, cover distance, shaft distance, and enclosure thresholds stay. A tall crater or basin wall, a cliff, and a cave or crack that opens through a wall now generate on every ring inside the view. A cliff-face block is kept when it sits below its own column and a neighbor column's surface is at or below that block's top, so the exposed drop between those heights is filled. Closed rock under the lower surface stays unfilled outside the 3 by 3. After a fill, air on a side face below the surface queues the horizontal neighbor as an opening, the same way a floor opening queues the block below, until that face is solid or the block leaves the view. Sky blocks and a flat solid face do not pull neighbors. Waiting openings stay unfinished until the fill lands. Neighbor samples, ranking, and fills stay on workers. The frame does not rank, sample, or generate. Depth under a closed column stays 112 m down in the 3 by 3. Underground at shelter 1 stays the 112 m sphere. Mesh 32 m, view 256 m, spawn 16 m, ores, caves, and the ice ring stay.

## Content and config folders replace balance.cfg

Rates and piece values now live in `config` and `content`. The Balance autoload still exposes the same fields, and play values, ids 0 through 28, recipes, mine times, spawn curves, and the start loadout stay. `content/ids.cfg` freezes those numbers. A piece's stable name is `astrosol:` plus its folder. Pictures and audio stay under `assets`. Host-rock bands live in `config/world_generation.cfg`. Ore windows, salts, and spans live on each ore piece. The voxel type channel is 16-bit, so a stored 16 m block is 8192 bytes and holds the same ids. The blocky library is built through the highest voxel id. Files are read once at startup. `balance.cfg` is gone.

## Each 2 m air step integrates the sloping dust layer

The air march still steps 2 m at every distance. Each step reads ground height at both ends and treats the ground as a straight slope between them. An end outside the map or unloaded uses the other end's height. The 20 m layer, including the 1 m onset, is averaged over eight pieces of about 0.25 m inside that step, and the outer step length is applied once. Exposure and the live ramp mix stay one sample at the middle of the step. A sunlit crater shadow no longer draws diagonal sheets that slide as you walk. Density, motes, the 4 m air blur, grouped ramps, shadow map, and the 256 m draw stay. Dust stays air, not a coat. The frame stays near 75 FPS.

## The ice recipe row draws the tank pair at 32

The oxygen and hydrogen pair texture stays 64, with the tanks closer together, for the queue square. The craft row draws that pair at 32, the same height as the other recipe pictures, so Min, Max, and Craft stay with the other rows. Slot icons stay 64. The queue square stays 64. Recipes, craft times, inventory layout, dust, dump art, the suit picture, and the 3D item models stay.

## The ice recipe picture draws the two tanks closer and larger

The oxygen and hydrogen recipe picture is built from the drawn bottles in the two tank icons. Those bottles are scaled up on a 64 canvas and sit near the center with a small gap. That picture stays 64, and the craft row draws it at 64. Other recipe pictures stay 32. Backpack and hotbar icons for oxygen and hydrogen stay their own 64 pictures. The pair stays cached. Recipes, craft times, inventory layout, and the queue square stay.

## Carried items use the Blender inventory pictures

The finished 64 px pictures and `.glb` models for the eleven carried items now live under `assets/art/items`, grouped as ingots, rechargers, sands, and supplies. Dump copies stay where they were. Backpack, hotbar, craft rows, and queue squares load those pictures through the same cached icon path the converter already uses. Slot icons stay 64. Recipe pictures stay a nearest half-size copy at 32. Oxygen and hydrogen each have their own picture. The ice recipe that makes both builds a pair picture from those two icons, then stores the 32 copy. If a picture cannot load, the drawn fallback stays and a named line goes to temp/game.log. Block icons still use the world face texture. The suit picture stays as it is. The 3D item models are stored and are not set up yet. Inventory size, recipes, craft times, ores, caves, ice, lamps, and dust stay.

## Air dust blends the live ramp mix across neighboring cells

The air shader still reads the smooth air field once per march sample for height, loaded weight, and blurred target gains, and still reads the smooth ramp-air field once for previous sun and giant gain. For the live ramp, it now reads the four neighboring ramp-map cells around the sample, mixes each cell's previous gain toward the blurred target by that cell's group progress, then blends those four mixed gains with the same 2 m bilinear weights. A settled cell still uses the blurred target. A live cell still eases over the grouped clock. Nearby and far air use that same smooth mix. Group ids stay discrete for motes. The march stays the same at every dust distance: one 2 m integrated slice, grit, empty-sky jump, 1 m onset, 256 m draw, 1024 m view-from, density, and the 20 m fade. Walking does not slide a seam. The worker-blurred air field, the smooth ramp-air field, the 1.08 overlay, whole-view face ramps, mote counts, the nearby mote box, shadow map 16384, and blur 0.4 stay. Dust stays air, not a coat. The frame stays near 75 FPS.

## Air dust ramps across the whole view

The dust worker still writes the discrete height map and the ramp map, then blurs height, loaded weight, and target sun and giant gain into a smooth air map with the same 3 by 3 / about 4 m weights. After that blur, the worker writes a second smooth ramp-air map of previous sun and giant gain with those same weights. Unloaded neighbors add no dust. The frame pastes at most one finished map and installs the discrete maps, the air map, and the ramp-air map together. If that ramp-air map cannot be built, the last good maps stay and a named line goes to temp/game.log. The air shader reads the smooth air field once per march sample for height, loaded weight, and blurred target gains. Air dust ramps with the same grouped clocks across the whole dust view. Each march sample mixes previous gain from the smooth ramp-air field toward that blurred target by group progress, nearby and far. Far air no longer jumps to the blurred target while a face is still easing. Neighboring cells still blend. Group ids stay on the discrete ramp map. One 2 m integrated slice and one integrated 20 m layer weight run across the whole dust view, including steep looks. Empty-sky jump, grit, scatter, 1 m onset, 256 m draw, and 1024 m view-from stay. The overlay covers the view with a small margin and stays full resolution. Density, mote counts, the 2 m map, motes on the discrete cells, nearby faces that still ramp, shadow map 16384, and blur 0.4 stay. Dust stays air, not a coat. The frame stays near 75 FPS.

## Air dust reads a worker-blurred field and marches one slice

The dust worker still writes the discrete height map and the ramp map, then blurs height, loaded weight, and target sun and giant gain into a smooth air map with the same 3 by 3 / about 4 m weights. Height averages only loaded neighbors. Unloaded neighbors add no dust. The frame pastes at most one finished map and installs the discrete maps and the air map together. If that air map cannot be built, the last good maps stay and a named line goes to temp/game.log. The air shader reads that smooth field once per march sample. Nearby and far use that same field. Far and nearby settled exposure use the blurred target gains. Nearby live ramps still mix previous settled gain toward the blurred target by group progress. Height and loaded weight still come from the one air-map sample. Group ids stay on the discrete ramp map. One 2 m integrated slice and one integrated 20 m layer weight run across the whole dust view, including steep looks. Empty-sky jump, grit, scatter, 1 m onset, 256 m draw, and 1024 m view-from stay. The overlay covers the view with a small margin and stays full resolution. Density, mote counts, the 2 m map, motes on the discrete cells, shadow map 16384, and blur 0.4 stay. Dust stays air, not a coat.

## Walking dust uses one cloud again and kept chunks finish

Far air now blends the same 3 by 3 of map cells over about 4 m as nearby air, so walking does not slide a seam. Far samples still read dust_map only and use the stored face target. Nearby 3 by 3 of 16 m chunks still ramps per cell, with about 1 m slices while the ray is steep. Far shallow slices are 2 m and still integrate the 20 m fade. The nearby fade band still mixes far air with the nearby 3 by 3. Empty-sky jump, grit, scatter, 1 m onset, 256 m draw, and 1024 m view-from stay. Density, mote counts, the 2 m map, and the full-resolution overlay stay. Dust stays air, not a coat. A kept surface, sky, or hole block inside the current cylinder is written when the viewer requests it on a voxel thread. The gameplay thread still does not sample: it remembers the block and leaves ranking to workers. A waiting or in-flight key does not finish that request as empty air. If the fill cannot finish on that call, the key stays waiting or in flight and the later paste still lands on the placeholder. Ranking stays awake while any in-circle kept block is skipped, in flight, or waiting to paste. Far depth and none blocks do not mark that list idle. A worker skip fill enqueues the same sky bytes for paste and does not forget a requested block the engine still holds as empty. Paste, restore, epoch, and abort paths paste, restore the waiting record, or release in flight, so a later viewer request can fill the block again after leaving and returning. A kept in-circle surface or sky block left empty, forgotten, or stuck in flight writes one named line to temp/game.log. Cache restore, hole follow, nearest-column order, and worker-only sampling stay. Mesh size, view distance, cylinder cut, spawn, and LOD stay.

## Basin view draws each terrain face once and cheapens far dust

Each cube face now draws once. Lambert, daylight wash, light-cancel, and sun boost share one ShaderMaterial, so Godot does not redraw the mesh through wash, cancel, and boost next passes. The sky rig still writes the wash amount through set_terrain_wash. Specular stays off, the painted face textures stay, and ice and regolith keep the same sun boost. If the combined face shader cannot load, cubes fall back to Lambert and a named line goes to temp/game.log. Far air now blends the four neighboring map cells over about 4 m, reads dust_map only, and uses the stored face target. Nearby 3 by 3 of 16 m chunks still ramps per cell, with about 1 m slices while the ray is steep. Far shallow slices are 4 m and still integrate the 20 m fade. The nearby fade band mixes that cheap far blend with one nearby 3 by 3. Map size is read once per pixel. Empty-sky jump, grit, scatter, 1 m onset, 256 m draw, and 1024 m view-from stay. Density, mote counts, the 2 m map, the full-resolution overlay, shadow map 16384, and blur 0.4 stay. Dust stays air, not a coat.

## Walking no longer slides a nearby-to-far dust seam

Far air now blends the same 3 by 3 of map cells over about 4 m as nearby air, so walking does not slide four cardinal rings. Far samples still read dust_map only and use the stored face target. Nearby 3 by 3 of 16 m chunks still ramps per cell, with about 1 m slices while the ray is steep. Far slices stay 2 m and still integrate the 20 m fade. The same two-octave grit runs on both sides of the old seam. A short fade at the nearby edge covers leftover ramp and slice differences. Empty-sky jump, scatter, color lift, 1 m onset, 256 m draw, and 1024 m view-from stay. Density, mote counts, the 2 m map, and the full-resolution overlay stay. Dust stays air, not a coat.

## Airborne dust skips empty sky and stays visible from a high camera

The full-resolution air overlay still uses grit, scatter, color lift, the 20 m fade, and the 1 m onset. The march jumps empty sky, clips to the 256 m map, and no longer splits on 2 m planes. Nearby 3 by 3 of 16 m chunks still blend over about 4 m and still ramp per cell, with about 1 m slices while the ray is steep. Farther air uses one nearest cell and the stored face target, integrates the 20 m fade, and fades into the nearby blend over 4 m. Terrain hits use drawn depth. Empty sky and far hits may march up to 1024 m, so a high camera still sees the dust. The air shader does not clip dust from the camera height. Dust and motes follow the majority-lit top face, so a lit wall does not fill a shaded basin floor. The worker uses a heightfield horizon sweep long enough for a basin rim at a low sun, and rebuilds when a basin-scale shadow shifts about 1 m. If that bake is late, the last good map stays. Motes stay in the nearby 3 by 3 and sit on the local surface band when the camera flies up. Density, mote counts, the 2 m map, and the 256 m draw stay. Dust stays air, not a coat.

## Looking straight up no longer shows a 2 m dust grid

Each air march sample now uses slices capped near 1 m, so a straight-up ray samples the 20 m layer many times. MAX_STEPS is 512, enough for the 256 m view. Each sample blends a 3 by 3 of map cells over about 4 m. Ramp mix stays per cell, so group ids are not linearly filtered. Density is multiplied by the blended loaded weight. An unloaded cell adds no dust. Dust onset at the surface and at the top of the 20 m layer uses a short 1 m smooth fade, with no faint hard blend lines. Dust still falls to zero over 20 m. The haze stays world-locked, with no wind. Motes stay on the discrete face cells. Dust stays air, not a coat.

## Airborne dust blends neighboring map cells into a cloud

Each air march sample now reads the four neighboring 2 m map cells around world XZ. Ramp mix stays per cell, so group ids are not linearly filtered. Height, loaded weight, and mixed sun and giant gains blend with a smooth 2 m bilinear weight. A loaded lit cell may bleed about one meter into nearby air. An unloaded cell adds no dust. Height fade still runs from the blended surface up 20 m. The haze stays world-locked, with no wind. Motes stay on the discrete face cells. Dust stays air, not a coat.

## Dust ramp clocks stay across a lamp rebuild and catch up after a lag

The dust worker still writes the height map and the ramp map, with group ids 1-16. The frame pastes at most one finished map, writes live lamp fractions, and advances the few ramp clocks from world time. It does not flood-fill, compact, merge, sample voxels, or walk the map to regroup. If the worker is late, or grouping overflows 16, the last good map stays. An in-progress face ramp keeps its clock across a lamp rebuild and catches up if the time tick lagged. Only a new target change starts a new clock from the gain now on screen. Sun and giant gains ramp on their own channels. The shaders still use the stronger live lamp. Dust stays air, not a coat.

## Airborne dust follows majority-lit faces and ramps over 60 seconds

Dust and motes now come only from a voxel face when the majority of that face is shown to the sun or the gas giant. After that majority test passes, face radiation sets the severity. A shaded face still gives neither. Fog and motes use that same face result. A full rise or fall takes 60 seconds at a 60 minute day, and 10 seconds at the current 10 minute day. Newly lit or newly shaded faces ramp in grouped clocks. Nearby faces that start the same rise or fall close together share one group. After a group finishes, those faces sit settled until their target changes. Dust stays air, not a coat.

## HUD meter warn tint still follows the raw value

A skipped meter write left the warn tint on the previous snapshot when the shown integer stayed the same. Dose at 39.6 shows 40 without a warn, and dose at 40.1 still shows 40 and now tints. Health at 15.4 and 15.0 do the same. Bar value and readout text still skip when the shown integer did not change. Inventory, crafting, dust, streaming, and the other current features stay.

## Inventory cells reuse one scene and leftover script APIs are gone

Backpack, equipment, and craft-queue squares instance `inv_cell.tscn`. Inventory change paints those cells and does not rebuild the grid while they exist. Suit recipes are cached. Hover plus a number still assigns the hotbar shortcut. Session log lines go through one helper that opens `temp/game.log` with READ_WRITE and seek_end, or WRITE when the file is missing. Unused `bind_hotbar`, `Recipes.all`, and `MaterialDB.all_solid_ids` are gone. Grox reads uraninite and crystal from MaterialDB. Inventory, crafting, dust, streaming, and the other current features stay.

## Frame ticks skip unchanged writes and drop the HUD load overlay

Air and mote uniforms, overlay placement, the mote box, particle flags, fog fields, star lock, viewer distance, and HUD meters now skip when the value did not change. The HUD Loading world overlay is gone. LoadingBar stays the blank screen, bar, and visible mouse until the gate opens. The player asks is_area_meshed once per 32 m block each frame, and an unmeshed block still stops the move. Dust, motes, glare, bloom, wash, the helmet lamp, spawn 16 m, growth 4 voxels, 256 m view, mesh 32 m, inventory, and crafting stay.

## Terrain generation drops unused helpers and bakes ore curves

Unused surface helpers and unused cache restore APIs are gone. peek_type_bytes still returns a copied snapshot, and callers stay read-only. Ore curves are baked once into a depth table. 8-bit bedrock fills in one pass. Claim ranking keeps the same score order in one pass. Cave gather still looks past the block edge, and ore pockets still continue across chunk walls. Terrain, ores, caves, craters, ice ring, streaming, dust, and the other current features stay.

## Look-at-sun depth shader compiles without a fragment return

Looking toward the sun blacked the view again. Godot 4.8 rejected return in the look-at-sun depth shader fragment(), so the shader failed to compile. The shader keeps the 30-point skip with if/else and does not return from fragment(). Notes left in the glare script and GAME_RULES so a later pass does not put that return back.

## Frame work drops leftover passes and repeated lookups

Leftover LOD and unused probe state are gone. The unused face-coat shader is gone. Duplicate dust and sky writes are gone. Dug-shaft lowering reads the session cache. Repeated HUD, glare, bloom, and node lookups skip when nothing changed. Terrain wash, light-cancel, and sun boost stay as separate passes so the look does not change. Dust, motes, glare, bloom, and the other current features stay.

## Airborne dust reads stored lamp exposure

The dust map worker now stores the same live-lamp face exposure the air and mote shaders used to recompute. Those shaders read that stored exposure. Dust, the sky veil, motes, and the live lamp fade stay. Dust stays air, not a coat.

## Airborne dust is thinner and motes are denser

Airborne dust density is one third lower. Live mote counts are giant 240, sun 600, and both 800. Mote size stays the same. Dust stays air, not a coat.

## Airborne dust veils the sky and retargets over 5 seconds

Airborne dust now shows in front of the black sky and partly veils it, without fully hiding the sky, stars, sun, or giant. Any change from the current dust amount to a new target takes 5 seconds at the current 10 minute day. If the target changes while that pull is running, the 5 second pull resets from the current amount to the new target. Dust stays air, not a coat.

## Airborne dust fades in and out with the live lamps

The first dust height map is ready before the world clock starts, so the fade is visible from the start. Face exposure follows the live lamp fraction and fades in and out, instead of flipping fully on or off. A shaded face still gives neither. A full rise or fall still takes 5 seconds at the current 10 minute day. Dust stays air, not a coat.

## Airborne dust eases with sky radiation from first light

Dust and motes ease up and down with sky radiation from the first light. They no longer wait for a later exposure map and flip on after sunrise. A shaded face still gives neither. A full rise or fall still takes 5 seconds at the current 10 minute day. Dust stays air, not a coat.

## Airborne dust scales with sky radiation and scatters more light

Airborne dust is another 50 percent thicker and scatters more light, while the view stays readable. Giant-only sky radiation makes a light dust and mote effect. The look scales continuously with the eased sky amount, from light through medium and heavy toward blinding. Dust stays air, not a coat.

## Airborne dust reads stored voxels in generator order

The dust map reads stored voxels in the generator order, so dust and motes cover every chunk strip. A late map appears at the amount already eased. The first map can start before sunrise. A full rise or fall still takes 5 seconds at the current 10 minute day. Dust stays air, not a coat.

## Airborne dust covers every chunk row and motes are smaller

The dust map reads the session cache at the stored voxel block edge, so dust and motes cover every loaded chunk row. Dust is 25 percent thicker. Motes are 80 percent smaller. Live mote counts are giant 192, sun 480, and both 640. Dust stays air, not a coat.

## Airborne dust marches world cells and stays on sunlit tops

Airborne dust marches across world map cells instead of a per-ray lattice, so the haze has no rings or horizontal bands and stays locked to the world. The air map uses nearest samples. Map height stays on the sunlit exposed top, so dust and motes cover those tops. A quit or shutdown no longer logs a missing dust map. Dust stays air, not a coat.

## Airborne dust stays locked to the world

Airborne dust samples stay locked to the world, so walking or changing distance does not slide or pulse the haze. A farther look reads thicker only because the ray travels through more of that same dust. Nearby ground stays thinner because the path is shorter. Density is not raised with distance. Dust stays air, not a coat.

## Airborne dust map worker stays alive until the map is taken

Airborne dust keeps the map worker alive until the finished map is taken. A main-thread map run is refused so a later frame can retry. A missing cache, or a worker that returns without a map, writes a log line. Dust and motes still follow sky radiation on exposed faces. Dust stays air, not a coat.

## Airborne dust uses the session cache for loaded ground

The dust map treats a cell as loaded when the session cache has that 16 m surface block. The map rebuilds as the view grows by 16 m, as well as after a 16 m walk or a lamp change. Dust and motes still come only from faces the sky radiation is hitting. The air shader, mote shader, ease, 20 m ramp, 3 by 3 motes, and unpainted faces stay.

## Airborne dust follows sky radiation on exposed faces

Dust sits in the air above exposed voxel faces, including tops and walls. One eased amount follows sun sky radiation plus giant sky radiation. The amount uses lamp fraction and eclipse cover, and a full rise or fall takes 5 seconds at the current 10 minute day. A worker fills a snapped world map of local height and sky exposure out to 256 m. Dust is full at the exposed surface and gone 20 m above it. Motes stay in the nearby 3 by 3 of 16 m chunks, at 96, 240, and 320 for giant, sun, and both. The block faces stay unpainted. Sun light, giant light, sky pictures, wash, bloom, look-at-sun, and the helmet lamp stay.

## Sunlight and sunlit-ground bloom are another 50 percent stronger

Sun light energy is 2.475, so sunlight is another 50 percent stronger. The aura around sunlit faces is another 50 percent stronger. Daylight wash, ice and regolith sun boost, shadows, the giant lamp, look-at-sun aura, disc, corona, and frame glow stay.

## Sunlit ground is 50 percent brighter and the aura is stronger

Sun light energy is 1.65, so blocks hit by sunlight are 50 percent brighter. The aura around sunlit faces is 50 percent stronger. Daylight wash, ice and regolith sun boost, shadows, the giant lamp, look-at-sun aura, disc, corona, and frame glow stay.

## Sunlit ground gains a very faint aura around the lit faces

Daylight still washes sunlit ground, and those lit faces now spill a very faint aura around their edges. Shadows stay dark. The sky, stars, sun, corona, giant, and look-at-sun aura stay. Frame glow stays off.

## Daylight wash is moderately brighter, more washed out, with a subtle glow

Daylight still washes the sunlit landscape, now moderately brighter and more washed out, with a subtle glow on sunlit ground. Shadows stay dark. Sun lamp energy, the look-at-sun aura, disc, corona, and the giant stay as they were. Frame glow stays off so the sky, stars, sun, corona, and giant keep their own color.

## Look-at-sun glow follows the visible sun disc rim

The look-at-sun glow follows how many of 30 points around the rim of the sun disc the player can see. One visible point is about 3.3 percent. Thirty visible points is full glow. The glow hides when none of those points are visible. The aura stays at about two thirds of the previous peak, and the rest of the view stays readable. The sun disc, corona, lamp, heat, radiation, dust, and the gas giant stay as they were.

## Look-at-sun overlay compiles its depth shader again

The look-at-sun overlay compiles its depth shader again, so looking toward the sun no longer turns the view black. The glow still follows how many of 20 points from the top of the sun disc to the bottom the player can see. One visible point is 5 percent. Twenty visible points is full glow. The aura stays at about two thirds of the previous peak. The sun disc, corona, lamp, heat, radiation, dust, and the gas giant stay as they were.

## Look-at-sun glow follows the visible sun disc

The look-at-sun glow follows how many of 20 points from the top of the sun disc to the bottom the player can see. One visible point is 5 percent. Twenty visible points is full glow. The glow hides when none of those points are visible. The aura stays at about two thirds of the previous peak, and the rest of the view stays readable. The sun disc, corona, lamp, heat, radiation, dust, and the gas giant stay as they were.

## Looking at the sun glares around the disc

Looking at the risen sun still glares around the disc, and the rest of the view stays readable instead of washing to white. The aura stays at about two thirds of the previous peak. Disc brightness, disc size, corona, lamp energy, sunlit ground, and the terrain hide stay.

## Look-at-sun aura is about two thirds of its previous peak

Looking at the risen sun still glares. The look-at-sun aura is about two thirds of its previous peak. Sunlit regolith and ice stay blinding. The sun disc, corona, lamp energy, terrain light, and the terrain hide stay.

## Terrain hides the sun disc, corona, and aura

The sun disc, corona, and look-at-sun aura hide when terrain blocks the sun. The aura look, sun size, lamp energy, and terrain light stay.

## The world starts after the missing ground-wash shader was restored

The world starts after the missing ground-wash shader was restored. Daylight still washes sunlit ground: brighter, flatter color, and hard contrast, while shadows stay dark. LOD stays off.

## The solar day is recorded in minutes

The solar day is `day_length_minutes`, default 60, play value 10. The sun, starfield, and clock use that day. The gas giant orbit is 1.1 of that day: 11 minutes at the current 10 minute day, and 66 minutes at a 60 minute day.

## The world starts after the unused LOD script was removed

The unused LOD terrain script was already gone, and terrain setup still preloaded it, so the world could not start. That preload is gone. LOD stays off.

## Landscape grit and blinding sunlit ground

Dust sits on the landscape as grit: thin near the player, thicker with distance, gone 24 m above the surface. The sun at full gives amount 7, the giant at full gives 2.3, and both up add to 9.3. Each body raises its dust over three times that body's lamp span, and either body clears over the sun settle span after it hits 0 degrees. Sunlit regolith and ice are blinding.

## Dust fog, sun glare, and lamp exposure

Regolith dust hides the 256 m edge while a lamp is up. Looking at the risen sun is blinding, and daylight washes the surface. Heat and radiation follow the lamp direction and the lamp fraction. Direct light requires the body to be in that light, and nearby lit ground can still reflect a share.

## F12 saves screenshots in temp/screenshots

F12 saves screenshots in temp/screenshots/, still with the next unused number.

## Grox says the screenshot file name

After F12 saves a screenshot in the world, Grox says Screenshot saved as and the file name.

## F12 saves a screenshot

F12 saves the current view as a PNG in temp/. Each shot gets the next unused number, so an earlier screenshot is never overwritten.

## The sun disc meets the bright corona ring

The sun disc meets the bright corona ring, so the dark inner fringe no longer shows as a black ring.

## The sun is centered in the corona hole

The sun is centered in the corona hole. The outer corona fades out, and the drawn sun is about 5 percent larger.

## The bright corona ring shows around the sun

The corona card is large enough for the bright ring to show around the sun. Near-black on the gas giant is transparent so the sky shows through the rings.

## The corona and the gas giant use the alpha already in their pictures

The corona and the gas giant are drawn with the alpha already in their pictures, so the corona wisps stay and the giant specks stay nearly invisible.

## The corona is drawn as light, and spawn looks down the column

The corona is drawn as light so the wisps and the fade into black stay. The spawn hold now looks down the column so walk and jump can start when the ground under the feet is farther than 8 m.

## The star field compiles, and the sky edges soften

The sky shader used a return, which Godot rejects, so the star field never drew. That return is gone. The corona keeps its dim glow instead of a hard black cut. The gas giant fades the dark fringe and drops isolated edit specks. The pictures themselves were not edited.

## Sky pictures and the hand model read the files

They were waiting on a Godot import that never happened, so the sky stayed a flat night color, the sun and giant cards stayed hidden, and the hand kept the old boxes. They are now read from the pngs and the glb directly.

## Finished art replaces the generated pictures

Voxel faces, the star field, the sun, the gas giant, and the matter converter now use the finished files under assets/art. The converter lives in equipment, not items. Slot icons are 64 and recipe pictures stay 32.

## Small craters get a longer wall

Below 22 m the wall lengthens toward half the radius at 4 m, so a small crater is a slope instead of a sheer cut. From 22 m up, including huge and wide, the wall stays radius * (10 / 90). Basins stay on their 10 m rim.

## Craters drop like the basin

A wide tier sits between huge and basin, radius 40–70 m. Every crater except the basin now drops across a wall that is 10/90 of its radius, with a flat floor inside, instead of a wide shallow bowl. Basins still use their 10 m wall. Huge max stays 30 m, basin max stays 113 m, and the ice ring is unchanged.

## Surface reach is 16 chunks again

The surface half-extent is 16 chunks (256 m) again. The view grows by about 4 voxels a frame from the 16 m spawn distance. The 3 by 3 is 112 m down, and every other column is the surface block plus sky, with holes continuing until a floor. The loaded surface is still a cylinder, so corners of the square stay empty. Huge crater max stays 30 m, basin max stays 113 m, and crater-floor ice stays the 12 m ring.

## The next ring waits, and the rim block is kept

The view was reaching 304 m while nearer blocks were still being written, and a mesh block on the circle was thrown away because its 16 m index was one past the reach. The engine keeps that empty block and does not ask again, so walking to the edge showed nothing, or a few blocks off to the side. The next 32 m now waits until the current blocks are written, and a block the circle overlaps is kept.

## The circle matches the view again

Widening the circle past the box, then snapping it back at 304 m, left the outer ground empty until the player flew into it. The circle now matches the view distance again. The view still grows by one 32 m mesh block at a time.

## The view steps outward one mesh block at a time

The view was reaching 304 m about a second after the loading bar, so the rim was requested before the ground next to the player. Growing by 16 m then stopped halfway through a 32 m mesh block, which drew a plus and skipped every other block. After the start square, the view now stays on a 32 m boundary and grows by 32 m about twice a second.

## A requested surface block is written

The hold after the loading screen was leaving the next chunks empty, and a requested surface block is written again.

## A cylinder miss no longer holds farther columns

A cylinder miss was holding every farther column, and it no longer does.

## Column depth follows the reach rings

The surface reach is the one balance count of 19 chunks. The rings are 112 m, 48 m, 32 m, and one chunk. A hole closes only inside the 7 by 7. Outside that, a hole is the surface chunk plus one chunk. Nearer columns fill first.

## Surface cylinder, crater size, and ice rings

The surface half-extent was 16 chunks (256 m). It is now 19 chunks (304 m). On the surface the loaded world is a cylinder of that radius. The circle touches the middle of each face of the square, and the corners stay ungenerated. Huge crater radius max is 30 m. Basin radius max is 113 m. Ice on a crater floor is a ring: one block thick, within 12 m of the floor's outer edge, and the whole floor when the floor radius is 12 m or less.

The Godot editor was already open, so the headless world scene was not started.

## Directional shadow map is 16384

The directional shadow map is 16384. Both directional lights use a shadow blur of 0.4. Bias was not changed.

The Godot editor was already open, so the headless world scene was not started.

## Sun path, giant tilt, and lamp spans

The sun path is 8 degrees off vertical toward +Z, and the light follows that disc. The gas giant is tilted 15 degrees toward the same side. A cover shuts the sun lamp off. The sun fades from -4 to 4. The gas giant fades from -8 to 8. The shadow settings were not changed.

The Godot editor was already open, so the headless world scene was not started.

## Directional shadow map is 8192

The directional shadow map is 8192. Both directional lights use a shadow blur of 0.2. Bias was not changed.

A window has to watch the shadow. Headless cannot prove the picture. The Godot editor was already open, so the headless world scene was not started.

## Shadow normal bias is the engine default

Shadow normal bias is back on the engine default. Shadow blur stays 0.

A window has to watch the shadow. Headless cannot prove the picture. The Godot editor was already open, so the headless world scene was not started.

## Shadow normal bias is 0.1

Both directional lights set shadow normal bias to 0.1 when each light is built, so the vertical and horizontal shadow meet at the corner. The engine texel snap is unchanged.

A window has to watch the shadow. Headless cannot prove the picture. The Godot editor was already open, so the headless world scene was not started.

## Shadow aim is the live direction

The shadow aim is the live direction again. The length jump is the engine shadow-map fit, which this slice does not change.

A window has to watch the shadow. Headless cannot prove the picture. The Godot editor was already open, so the headless world scene was not started.

## Shadow aim steps by 0.1 degrees

The shadow aim steps by at most 0.1 degrees per frame. Blur and the other shadow knobs were not changed.

A window has to watch the shadow. Headless cannot prove the picture. The Godot editor was already open, so the headless world scene was not started.

## Directional shadow blur is 0

Both directional lights set shadow blur to 0 when each light is built. Splits, bias, pancake, map size, and the other shadow knobs were not changed.

A window has to watch the shadow. Headless cannot prove the picture. The Godot editor was already open, so the headless world scene was not started.

## Shadow aim follows the disc

The shadow aim follows the disc again. Shadow quality knobs were not changed.

A window has to watch the shadow. Headless cannot prove the picture. The Godot editor was already open, so the headless world scene was not started.

## Held shadow aim

Directional shadow knobs are back on the engine defaults. The aim used to cast each shadow is held so the edge does not crawl. The disc and the lamp energy still follow the real direction.

A window has to watch the shadow edge. The Godot editor was already open, so the headless world scene was not started.

## Horizon lamps and a hard shadow map

The sun and the gas giant follow -1 to 6 degrees. Shadows are one hard map. The helmet is brighter and longer.

## 32 m mesh blocks

The mesh block is 32 m, so a full view submits fewer draws. Spawn stays 16 m. The surface box stays 256 m across. A stale 16 m cache blob is refused. Shadows are unchanged. The 32 m size is set on the terrain before it enters the tree. Assigning it afterward rebuilt buffers the engine had already sized at 16 m and crashed.

A window must confirm the spawn distance, the box, and that shadows still reach the far corner.

Headless res://scenes/world.tscn --quit-after 500 exited 0 on its own. The log has no script error and no access violation.

## Readable session log

Slow frames and real failures go to temp/game.log in sentences. A slow frame starts with "Warning: low frame rate." and names the frames per second, the frame time, whether the body moved, whether the camera turned, whether each shadow was on, the view distance, the draw calls, and the triangles. A script time is named only when it took at least 1 millisecond. The file stays open for the session, so a later slow frame is not thrown away. Engine errors and warnings are written when they are raised. The old spike log was removed. New code writes a readable line when it fails or when something unexpected happens. The existing scripts are not swept for those lines in this pass.

Stand still again while the corner readout is in the 30s or 40s. temp/game.log has to gain a readable low-frame-rate warning for those frames.

Headless res://scenes/world.tscn --quit-after 500 exited 0 on its own. The log has no script error and no access violation.

## Frame spike lines stay on one frame

A line is written only when the frame already took longer than 15 ms. The samples stashed for that frame are the ones written: the camera turn is not cleared before the write, and the flush waits until the sky, the shadow shell, and the environment sim have recorded. The line also times the HUD, survival, sound, Grox, and crafting steps, and it records the draw-call count and the primitive count. Shadows, the view box, and streaming are unchanged. The old spike log was cleared.

A window must stand still and look in a circle again. A slow frame's line has to carry that turn, the script times, and the draw-call count from the same frame.

Headless res://scenes/world.tscn --quit-after 500 exited 0 on its own. The log has no script error and no access violation.

## Version label and frame-spike log

The version string lives at the top of balance.cfg, under [game], and starts at 0.0.1. A label at the bottom left shows it on every screen, including the menu. It is set once.

A frame that already took longer than 20 ms appends one line to temp/frame_spikes.log. The line times the terrain step, the shadow shell, the player mesh queries, the environment sim, and the sky, and it records whether a block was pasted, whether the shell mesh was installed, whether the autosave flushed, how far the body moved, how far the camera turned, and whether the sun and gas-giant shadows were on. Process and physics time from the engine are on the same line. Streaming, shadow quality, and the view box are unchanged.

A window must show v0.0.1 on the main menu and in play. After the world is up, stand still and look in a circle so a few slow frames land in that log.

Headless res://scenes/world.tscn --quit-after 500 exited 0 on its own. The log has no script error and no access violation.

## Unstick the New Game loading bar

The loading bar is the share of remembered probe blocks that are meshed. The first meshed block moves it above zero. Before that list exists it stays at zero, and it reaches one when the 5 by 5 gate opens. Opening the gate emits load_gate_ready once, after the world is marked ready. The HUD hides the overlay if that ready state is already true. An empty block list from the worker is cleared, and the walk starts again on the next frame.

A window must confirm New Game moves the loading bar and then leaves it, and that play starts on the 5 by 5.

The generator names the cave lookup and the column-block locks again, so the world script compiles.

Headless res://scenes/world.tscn --quit-after 500 exited 0 on its own. The log has no script error and no access violation.

## Faster solid chunks

A block outside the kept depth is left unfinished and is not stored. The fill runs when that column is kept: the surface and the air through the sky cap, the 3 by 3 within 112 m, a hole floor, or the underground sphere. The frame still pastes at most one block a worker already finished.

A window must confirm surface and basin floors, the 3 by 3 depth, hole floors, and that a cave and an ore clump crossing a chunk edge continue when that column becomes kept, including after leaving and coming back.

Headless res://scenes/world.tscn --quit-after 500 exited 0 on its own. The log has no script error and no access violation. It reports 4 leaked ObjectDB instances and 1 resource still in use at exit.

## Shadow shell on a worker

The shadow shell is rebuilt on a worker after the camera moves about 16 m. The frame only installs the finished mesh and does not sample the surface.

A window must confirm that flying across the ground no longer pauses about every two seconds.

Headless res://scenes/world.tscn --quit-after 500 exited 0 on its own. The log has no script error and no access violation. It reports 4 leaked ObjectDB instances and 1 resource still in use at exit.

## Sky-cap vertical and corner shadows

On the surface the vertical reach is the sky cap, so the surface block is generated however far below the body it sits. The 3 by 3 is still 112 m down. Once shelter_amount() is 1, generation is still only the 112 m sphere. Directional shadows reach the far corner of that surface box. Crossing a chunk no longer rescores the waiting list with crater walks.

A window must confirm a basin floor is solid from the rim, shadows cover the far chunks, and crossing a chunk does not hitch.

Headless res://scenes/world.tscn --quit-after 500 exited 0 on its own. The log has no script error and no access violation. It reports 4 leaked ObjectDB instances and 1 resource still in use at exit.

## Surface plane and the frame rule

On the surface the world is a flat plane out to 16 chunks (256 m). The 3 by 3 is 112 m down. An opening through the bottom of a block generates the block below until the hole has a floor. Every column out to 16 chunks has the surface block plus the air up through the sky cap. Once shelter_amount() is 1, generation is only a sphere of radius 112 m around the body. Until the gate opens, the screen is blank except a loading bar, the mouse cannot look, world time does not change, and survival stats do not tick. Directional shadows reach 256 m. A frame updates only what has to be true that frame: the player, where they are, and stats that change with time. Generation, noise, collision, ranking the chunk list, and any walk of the world stay on workers.

A window must confirm the bar, the clock and stats, the frame rate, nearest ground, hole floors, sky through the cap, the underground sphere, shadows, and that nothing draws past 16 chunks.

Headless res://scenes/world.tscn --quit-after 500 exited 0 on its own. The log has no script error and no access violation. It reports 4 leaked ObjectDB instances and 1 resource still in use at exit.

## MANUAL USER EDIT

Saved project to new branch, then rolled project back several version to remove LOD work. Rolled back to specifically “Vertical reach, ice sheets, and caves”. 

## Live ground, no far mesh

LOD is off. There is no far mesh. The viewer box is 288 m, which is 18 chunks of 16 m. Live depth below the body is 96 m in the 3 by 3, 48 m in the 5 by 5 ring and the 7 by 7 ring, 32 m in the 9 by 9 ring, and the top 16 m block from there out to 18 chunks. Past 18 chunks nothing is generated. Fills run nearest column first, from where the player is now. The top block of a column comes before the blocks under it.

A window must confirm you cannot fall through where the far mesh used to be, closer chunks fill before farther ones, the depth bands match, and no far mesh is drawn.

Headless `res://scenes/world.tscn --quit-after 500` exited 0 with no script error.

## Off the frame, live to the 7 by 7

The choice live, LOD, or neither does not run a terrain query on the frame the player's chunk changes. Showing or hiding the far mesh is not a per-frame scan. At most one column is asked whether its live mesh is up, and not on that chunk-change frame. When the player is moving away, the LOD for a trailing column is shown while the live mesh is still up. The live mesh goes away on a later frame. Standing still on a boundary does not keep both. One column, one draw.

The viewer box is 112 m. Live fill stays inside the 7 by 7 around the player, nearest the player first. A farther block waits. Past that 7 by 7, nothing live is generated, and the far mesh is the surface chunk only. Directional shadows reach 12 chunks. The far draw is 24 chunks.

A window must confirm the frame does not hitch when your chunk changes, walking away does not open a line of holes, stopping on a boundary does not show both, the ground under you fills before a far column, nothing past the 7 by 7 is a live column, shadows hold out to about 12 chunks, and the far mesh ends at 24 chunks.

Headless `res://scenes/world.tscn --quit-after 500` exited 0 with no script error.

## One switch per column

Each 16 m column is one of three things, and only one is drawn. It is live when that column is inside the viewer box and its surface mesh is up, LOD when it is not live and the cell is inside 32 chunks and a far mesh exists, or neither past 32 chunks or when no far mesh has been built yet. Leaving the viewer box shows the LOD that same frame. The LOD hides only once that same column's live mesh is up.

A window must confirm that walking away does not leave a line of empty chunks behind you, that stopping there still shows the LOD, and that walking into new ground does not hitch when the live mesh takes over.

Headless `res://scenes/world.tscn --quit-after 500` exited 0 with no script error.

## Five by five gate and the sky

The start gate is a square of 5 by 5 chunks, centered on the spawn chunk. The loading bar finishes when that square is on screen. Live depth below the body is a set of squares. The center 3 by 3 is 96 m down, the 5 by 5 ring is 48 m down, the 7 by 7 ring is 32 m down, and the 9 by 9 ring and the rest of the 96 m horizontal reach are one chunk (16 m) down. That taper is only downward. Whenever the body is on or near the surface, the sky above the ground is generated on every live ring and every LOD column, from the local surface up through the sky cap, even when those blocks are air. New LOD is generated only inside 12 chunks. Out to 32 chunks, ground that was already generated is built and shown. Ground that was never generated waits for the 12-chunk disk.

A window must confirm the loading bar ends on the 5 by 5 square, the ground is deep in the center 3 by 3 and shallower as the square grows, every live ring and every built LOD column has the air from the surface up through the sky cap, a cave under the top block has a floor, a live chunk is not covered by its LOD once the sample thread is idle, and already-generated ground shows as LOD out toward 32 chunks while ungenerated ground waits for the 12-chunk disk.

Headless `res://scenes/world.tscn --quit-after 500` exited 0 with no script error.

## Visible ground and one surface

A live block is ground you can see, or the block the body is in, plus the block above and below it. Solid rock below that, including the column down to bedrock, does not generate and is not saved as air. A LOD cell hides the same frame the real live surface mesh is ready, and shows the same frame that mesh is gone. An empty or skipped block is not that mesh. Past 48 chunks a LOD cell is dropped, and it is built again when the 12-chunk disk reaches it. The far top uses the same regolith and ice colors as the live cubes, read the same way, including the horizon-light pass those cubes already use.

A window must confirm the frame stays smooth while flying across new ground, the cut at the live edge is the surface and not a column to bedrock, a live chunk replaces its LOD on the frame it appears and the LOD returns on the frame it leaves with no doubled texture and no blank, and the far dust matches the near dust.

Headless `res://scenes/world.tscn --quit-after 500` exited 0 with no script error.

## Lit faces and one surface

A LOD face is wound so the stored normal is the front face, the same way a live cube is. The side the sun hits stays lit, and the side facing away stays dark. A LOD cell hides the same frame the live mesh under that 16 m cell is meshed, and shows again the same frame that mesh is gone. The two are never both drawn.

A window must confirm a sunlit LOD top is lit, the dark side of a step is the side facing away from the sun, and the LOD for a cell is gone the moment that live chunk is on screen.

Headless `res://scenes/world.tscn --quit-after 500` exited 0 with no script error.

## Nearest fill, seam wall, and far ice

The 12-chunk disk fills nearest first. A LOD cell shows again when the live mesh under it leaves. The edge between that cell and the live ground is a wall down to the live surface. An ice sheet on that far surface is ice colored, and the rest of the far top stays the regolith dust. A 16 m block reuses the crater and cave records already taken for it.

A window must confirm the disk fills beside you and returns when you walk back, a tall step against the live ground is closed, and ice on a far crater floor reads as ice.

Headless `res://scenes/world.tscn --quit-after 500` exited 0 with no script error.

## Surface generate disk

New LOD is generated only on the surface, inside a 12-chunk disk of the player. That disk is what spawn builds and what walking builds. It is not a filled volume. A cell already built stays visible out to 48 chunks, then hides and is kept. It is not rebuilt to fill that view. New cells are 1 m cubes. The surface is a closed double-sided sheet with a rim skirt, so the ground in front of you does not show through.

A window must confirm spawn and walking only build inside 12 chunks, older cells can still be seen toward 48, and the surface in front of you is solid.

Headless `res://scenes/world.tscn --quit-after 500` exited 0 with no script error.

## Blocky LOD

Until the 12-chunk start gate opens, the screen is blank except a loading bar. The mouse cannot look, survival stats do not tick, and world time does not change. From the live edge out to 24 chunks, LOD is 1 m cubes that cast directional shadows. From 24 to 48 chunks it is 2 m cubes that do not cast shadows. Nothing is drawn past 48 chunks. A LOD cell stays up until the live mesh under it exists, so the ground does not open a hole.

A window must confirm the blank bar, the paused look, stats, and world time, the 12-chunk gate, 1 m shadowed cubes out to 24 chunks, 2 m unshadowed cubes from 24 to 48, nothing past 48, and the hold until the live mesh exists.

Headless `res://scenes/world.tscn --quit-after 500` exited **0**. The log had no script error.

## Surface LOD

A loading screen says "Loading world" while a preload of 48 chunks is built once around spawn. After that, a 32-chunk sphere moves with the player and generates any missing surface from the seed. LOD inside those 32 chunks casts directional shadows. LOD outside that sphere does not. Already built LOD is drawn out to 96 chunks. Detail steps down across three sample bands: 4 m, 16 m, and 32 m. The directional light's shadow splits, bias, pancake, and map size stay on the engine defaults.

A window must confirm the loading line, a far horizon, coarser ground farther out, no underground rooms in the far mesh, shadows on the near LOD, and no directional shadows past 32 chunks.

Headless `res://scenes/world.tscn --quit-after 500` exited **0**.

## Blocky LOD

Until the 12-chunk start gate opens, the screen is blank except a loading bar. The mouse cannot look, survival stats do not tick, and world time does not change. From the live edge out to 24 chunks, LOD is 1 m cubes that cast directional shadows. From 24 to 48 chunks it is 2 m cubes that do not cast shadows. Nothing is drawn past 48 chunks. A LOD cell stays up until the live mesh under it exists, so the ground does not open a hole.

A window must confirm the blank bar, the paused look, stats, and world time, the 12-chunk gate, 1 m shadowed cubes out to 24 chunks, 2 m unshadowed cubes from 24 to 48, nothing past 48, and the hold until the live mesh exists.

Headless `res://scenes/world.tscn --quit-after 500` exited **0**. The log had no script error.

## Surface LOD

A loading screen says "Loading world" while a preload of 48 chunks is built once around spawn. After that, a 32-chunk sphere moves with the player and generates any missing surface from the seed. LOD inside those 32 chunks casts directional shadows. LOD outside that sphere does not. Already built LOD is drawn out to 96 chunks. Detail steps down across three sample bands: 4 m, 16 m, and 32 m. The directional light's shadow splits, bias, pancake, and map size stay on the engine defaults.

A window must confirm the loading line, a far horizon, coarser ground farther out, no underground rooms in the far mesh, shadows on the near LOD, and no directional shadows past 32 chunks.

Headless `res://scenes/world.tscn --quit-after 500` exited **0**.

## Vertical reach, ice sheets, and caves

A 16 m block is generated when its center is inside the horizontal view distance and within that same distance vertically. At full view that is about 96 m out, 96 m up, and 96 m down. Spawn still starts at 16 m in every direction and grows together. Corner blocks outside the horizontal circle stay ungenerated. A block outside the reach is not saved as air.

Ice is a flat sheet one block thick on part of a crater floor. Sheets use 8 m cells and rarity 0.45. A sheet does not cover the whole floor, and it is not scattered single columns.

Caves are tunnels, ravines, and caverns. Tunnels use cell 64, rarity 0.58, radius 1–4, length 14–96, and mouth chance 0.50. Ravines use cell 112, rarity 0.12, width 3–9, length 40–150, depth 10–85, and open chance 0.40. Caverns use cell 72, rarity 0.41, horizontal radius 4–16, vertical radius 3–12, and open chance 0.25. Some open at the surface. Some stay sealed. They can sit at any depth and can touch bedrock. They do not carve bedrock.

A window must confirm the vertical reach, the ice sheets, and that a tunnel, a ravine, and a cavern can be found, including one open to the surface and one that touches bedrock.

Headless `res://scenes/world.tscn --quit-after 500` exited **0**.

## Flatter ground and crater rims

Hills are about one meter and long, so the ground is a flatter plain. Large craters are more common (rarity 0.40). Huge craters use cell 120 and rarity 0.32. Basins use cell 280 and rarity 0.24 and stay the rarest tier. Small craters are a parabola. A raised rim is missing on the small ones and scales up to an 8 m hill around basins. Basins keep a flat floor.

A window must confirm the plain, the missing lip on small craters, and the rim on a large crater.

Headless `res://scenes/world.tscn --quit-after 500` exited **0**.

## Vertical band and an unmeshed stop

Blocks generate inside the horizontal view and a band 48 m above and 64 m below the player. Several fills can run at once. The frame still pastes at most one finished block. Sky and bedrock blocks skip the ore walk. The body stops at a chunk that is not meshed, including gravity and fly.

A window must confirm the ground appears sooner and that the body stops at an unmeshed edge.

Headless `res://scenes/world.tscn --quit-after 500` exited **0**.

## Chunk fills stay off the frame

A skipped block whose center has entered the view sphere is filled on a worker. The frame pastes at most one finished block, and only when that block is already waiting. If nothing is ready, the frame does no chunk work. A voxel request that finds a fill already running restores from memory or leaves the block as air. It does not wait.

Headless `res://scenes/world.tscn --quit-after 500` exited **0**. The log had no parse error.

## Sphere skip on the viewer box

The viewer box is unchanged. A block whose center is outside a sphere of the current view distance skips noise and is not saved. Those corners are not meshed. Spawn does not wait on them. When a skipped block's center enters the sphere, it is filled a few per frame and then saved. LOD is not in this pass. The octree on VoxelLodTerrain is the later replacement.

Headless `res://scenes/world.tscn --quit-after 500` exited **0**. The log had no parse error. A previous process still held `temp/session.sqlite`, so that file could not be deleted.

## Memory, five-minute saves, and the spawn ring

Chunk bytes stay in memory for the run. Voxel workers never call SQLite, and the main thread does not flush the map every frame. Every 300 seconds it writes pending chunks, about 4 a frame, then stops. Quit closes and deletes `temp/session.sqlite` without flushing the whole map first. Death leaves the file.

The viewer starts at 16 voxels, one ring. Input stays locked until the surface snap and the mesh blocks inside that distance are meshed. Then view distance grows by about 4 voxels a frame. Environment scans skip when the player has not moved a voxel, skip unloaded areas, and spread the uraninite cube at about 96 cells a frame. Group and node lookups are cached. The aim ray runs once a frame, and mining or placing skips when that span is not loaded.

Headless `res://scenes/world.tscn --quit-after 500` exited **0**.

## Terrain hitch and a 5 degree fade

The shadow shell samples one column about every 8 m and uses the highest surface in that cell, so moving no longer rebuilds thousands of boxes on the main thread. Chunk bytes live in memory. Voxel workers never call SQLite. The main thread writes two pending chunks a frame, and quit flushes the rest before the file is deleted. The sun and the gas giant fade in and out at 5 degrees. The block shader uses the same cutoff.

Headless `res://scenes/world.tscn --quit-after 500` exited **0**.

## Double-sided terrain and shadow shell

Terrain shadows are double-sided. A shadow-only shell follows the loaded view box, with wall tops at `surface_height` and a floor under bedrock. The shell is not a colored mesh.

Terrain shadows are double-sided. A shadow-only shell follows the loaded box. Wall tops sit at `surface_height`, and a floor sits under bedrock. The shell is not drawn as a colored mesh.

Headless `res://scenes/world.tscn --quit-after 500` exited **0**.

## Quit, light floor, and ore pockets

Quit and quit-to-menu set a generator shutdown flag and leave after a few frames. They do not set viewer distance to 0, so Exit does not wait for chunks to finish. The view-edge air cap is gone, so bedrock stays solid. Directional light stays off until the body is 8 degrees up, then fades in over 4 seconds, and is already off again once it drops below 8. Ores are separate pockets: copper about 1 site in 4, silica 1 in 6, iron and the deeper ores about 1 in 7, and only a handful of blocks inside each site. The hand converter is at `(0.16, -0.07, -0.13)`. Helmet energy is 0.92. Instant mine waits 0.1 seconds between breaks.

The crafting page is two columns. Ingredient text shows on hover. The count has Min and Max, and a 0 becomes 1 only when a recipe first becomes affordable. F1 has Instant craft and a row for each stat: pause, type a value, refill, and empty. Freeze stats is gone. The clock is `HH:MM`, 06:00 at sunrise. Sand, ingot, and recharger icons were redrawn. Main-menu highlight follows the pointer.

Headless `res://scenes/world.tscn --quit-after 500` exited **0**. Chunks already cached this run keep the old ore. A new launch uses the pockets.

## Light shell, ores, and mining cost

The hand converter sits closer to the corner at `(0.18, -0.08, -0.13)`. Sunrise lamps stay dark until 3 degrees above the local surface, then ease in over 4 seconds. The outer layer of a mesh block that lies outside the loaded view becomes air for meshing only, so the view edge has a face and a low sun does not shine into mined rooms through an unloaded neighbor. That air is not written to the session cache. Ore curve shoulders are 12 and peaks are 40. `mine_energy_scale` is 0.1. Freeze stats keeps suit energy where it is, including mining and crafting. The crafting page shows a 22px status line above the 52px queue.

Headless `res://scenes/world.tscn --quit-after 500` exited **0**. Chunks already in this run's session cache keep the old ore. A new launch uses the new rates.

## Dev menu, sunrise fade, and respawn

The aimed block face gets a thin outline. Sun and gas giant lamps stay dark until they are 2 degrees above the local surface on the way up, then ease to full over about 2 seconds. On the way down they ease off over about the last 2 seconds and are fully off at the surface line. F1 opens instant mine, freeze stats, and fly (Space up, Left Ctrl down). The inventory card stays a fixed size. The crafting page shows the craft status instead of suit integrity, with larger queue squares. Block icons use the terrain face texture. Death says "You died." and R respawns at the stored world spawn without deleting `temp/session.sqlite`. The bed loops `bed.ogg` and ducks to 0.12 underground. The matter converter loops while the mine button is held and blips on place. `damage.ogg` plays for falls and other non-DOT hits. `addons/` and `temp/` are ignored with no `.gitkeep`.

Headless `res://scenes/world.tscn --quit-after 500` exited **0**. The new ogg files were imported first. A leftover `temp/session.sqlite` could not be deleted on that pass, so that run did not open a fresh cache.

## Horizon, cache, and converter

Sun and gas giant lamps stay off when the disc is at or below the local surface. Side faces lose directional light from a lamp on or below the horizon. Generated chunks are cached in `temp/session.sqlite` and that file is deleted at the end of the run. The matter converter sits in the lower right, and the plasma beam runs from the muzzle to the crosshair. First-time chunk generation is still CPU; walking back reads the cache.

## Tools, textures, and leaving the world

Quit to menu, death reload, and main-menu Exit wait on `VoxelShutdown.prepare_and_wait` before leaving. The voxel terrain keeps processing while that drain finishes. Lamps turn on when elevation is above 0, and upward faces stay dark only while the light is still skimming. Each material is one seamless block texture with wrapped edges. A run starts with the survival suit and matter converter equipped, an empty hotbar with numbers under the slots, and consumables in the 24-slot backpack (right-click Use). Mining and placing need that equipped converter: hold for the block's seconds times the multiplier, spend those seconds times 0.01 suit energy once on break, and place for half that cost after a 0.1 s cooldown. Assigning a hotbar id clears it from the other slots. The craft queue is one icon per recipe on the status row, beside the status line. Oxygen and hydrogen share one picture.

Tested with Godot 4.8.stable.official (`C:\Users\Jacob\# Utilities\@@@LocalInstall\Godot\Godot_v4.8.exe`). `application/config/features` is `4.8` and Forward Plus. The voxel addon requires Godot 4.4.1 or newer.

## Craft queue, backpack, and field

Unpaid jobs that have not started are dropped when the crafter tries to start them. A finished job whose outputs will not fit stays at **0.0 s**, drains no suit energy, then deposits and continues once a stack fits. The craft panel shows **8** queue icon slots.

The backpack is **24** stacks in a grid of item pictures. A new run starts with 1 oxygen, 1 water, 1 basic suit recharger, and 3 emergency rations. A ration restores **40** hunger from the hotbar. Nothing crafts it. While the inventory or the pause menu is open, the wheel and the hotbar number keys do not change the selected slot.

`world_seed` **0** rolls once per launch onto `Balance.world_seed` and does not rewrite `balance.cfg`. Pause shows that seed. Ore chances are curves in `balance.cfg`: copper, iron, and silica stay shallow, bauxite stays mid, and the other ores keep their previous bands. Sun and gas-giant lamps stay off until the disc is more than **2** degrees up. Suit integrity loses **5%** of damage from hits other than hunger, thirst, oxygen, heat, cold, and radiation sickness. Core temperature is safe from **33** to **41**. While exposure is moving core toward **37**, follow is **10** times faster, and it stops on 37.

Unpaid jobs that have not started are cancelled when the crafter tries to start them. A finished job that will not fit in the backpack waits at **0.0 s** with no energy drain, then deposits and continues. The crafter shows **8** queue icon slots.

The backpack grid is **24** stacks, each with an item picture. The starter kit is 1 oxygen, 1 water, 1 basic suit recharger, and 3 emergency rations. Using a ration restores **40** hunger. There is no ration recipe. Opening the inventory or the pause menu locks hotbar scroll and number keys.

`world_seed` **0** rolls a new seed once per launch, stores it on `Balance.world_seed`, and leaves `balance.cfg` at 0. Pause shows the seed. Ore bands in `balance.cfg` are curves: copper, iron, and silica shallow, bauxite mid, other ores on their previous bands. Lamps stay off until the disc is more than **2** degrees above the horizon. Suit integrity loses **5%** of other damage. Core is safe from **33** to **41**, and recovery toward **37** is **10** times faster until it lands on 37.

Headless `res://scenes/world.tscn --quit-after 500` exited **0**.

## Suit crafting

Tab opens the backpack. A button on that panel reads "Crafting →" and swaps the same panel to the suit crafter; "← Inventory" swaps back. Opening the panel starts on the backpack. E no longer processes ice.

Suit recipes, all tagged suit (other stations empty): 2 ice → 1 water (3s); 2 ice → 1 oxygen and 1 hydrogen (3s); 2 regolith → 1 regolith sand (5s); 2 basalt → 1 basalt sand (5s); 5 copper ore → 2 copper ingots (10s); 5 iron ore → 2 iron ingots (10s); 5 bauxite → 2 aluminum ingots (10s); 1 sand + 1 water → 1 electrolyte (3s, either sand); 2 copper ingots + 1 iron ingot + 1 electrolyte → 1 basic suit recharger (8s).

One job runs. Ingredients are taken when that job starts, not when queued. Missing inputs wait. A started job finishes. Craft drains 0.1 suit energy per second and stops at 0 without cancelling. The craft status line is the crafter's own text (for example "Water  2.0 s"), refreshed while the page is open, without rebuilding the recipe rows.

Hotbar left click uses one oxygen (+40 oxygen), one water (+40 thirst), or one basic suit recharger (+40 suit energy), capped at 100. Hydrogen has no use yet.

Hunger, thirst, oxygen, heat, cold, and radiation sickness do not damage suit integrity. Other health loss (falls) removes the same amount. Any radiation field above 0 wears the suit at 0.02/s.

Ground metal blocks are named Iron ore, Copper ore, Gold ore, Nickel ore. Bauxite, Ilmenite, and Uraninite keep their mineral names.

This slice is a first-person blocky-voxel moon. Terrain is cubic voxels (Voxel Tools blocky mesher). Smooth SDF / transvoxel terrain is not used.

## Deeper moon, shelter, light, sound

Quit to menu unpauses, leaves the voxel terrain processing, stops new viewer loads (`automatic_loading_enabled` off when present, every VoxelViewer distance 0), waits three frames, then changes to the main menu. Disabling the terrain's process was the lockup.

Sun and gas giant lamps are fully on or fully off. Above the camera horizon the lamp is at full Balance energy. At or below the horizon it is hidden and energy is 0. There is no 4 degree fade. The discs are drawn **2500 m** from the camera along the orbital ray, scaled so apparent size is unchanged (the sun matches the old 16 m disc at 480 m, and the giant matches `giant_radius` 120 at 400 m). The player camera far plane is back to Godot's **4000 m** default. That 40 km far plane was hiding the helmet spot from Forward+ light clusters. The helmet lamp is the **42** degree cone again, shadows off, and it does not use a light projector. Giant rads, warmth, and light energy are unchanged. Exposure rays are unchanged.

Custom shadow settings are gone. The sun and the gas giant use Godot's own directional shadow. `shadow_enabled` matches the lamp: on above the horizon, off when the lamp is hidden. No split, bias, pancake, or degree gate. Terrain casts with the normal one-sided mode, not double-sided. A sun-facing cave floor may be lit. A shadows-only torso and two legs walk with the player on the default layer, so both lights cast them. No custom shadow bounds. The helmet lamp does not cast. Lamps are still fully on above the horizon and hidden at or below it. At spawn the giant is still up, so a soft green fill remains until it sets.

A midday basis guard uses Vector3.FORWARD when the sun is nearly straight up or down, so the light basis cannot collapse.

An FPS label sits at the top-left and reads Engine.get_frames_per_second().

The window is windowed, bordered, resizable, and opens at 1600x900. The cursor is captured while playing, so Escape (which already frees the cursor) then dragging a window edge resizes it. HUD panels stay anchored to the edges.

`balance.cfg` is now `world`, `time`, `player`, `temperature`, `radiation`, `light`, and `audio`, with a comment on every key. Gravity is **5.0** in that file and in project settings. The player applies `Balance.gravity` and jumps at **4.8** m/s (about 2.3 m, shorter hang time). Fall damage is still 9 m/s and scale 4.

The solid column is about **150** blocks. Layers are regolith, basalt, gabbro, peridotite, then a flat bedrock floor that mining cannot remove. Craters overlap and cannot reach bedrock. Micro bowls pepper the surface (cell **8**, radius **2–4**, rarity **0.75**) on the smooth bowl. Small cells are **14** (radius **3–7**, rarity **0.90**) and medium cells are **32** with rarity **0.70** (radius **6–15**). Large and huge stay uncommon smooth bowls. Rare basins (cell **360**, radius **90–150**, rarity **0.12**) drop across a **10**-block rim to a flat floor at full depth. Chunk requests use sphere radius **192**, clamped to a box whose corners stay inside that sphere.

Surface temperature is about **170°C** in sun and **-160°C** at night (0.8 AU), plus giant warmth. A clear ray to the sun or the gas giant keeps that body's full horizon gain for heat and rads. A blocked ray samples a short fan (`shade_rays` **8**, out to `shade_radius` **8** blocks). Residual stays full at or below hit fraction `shade_open` (**0.10**) and smoothsteps to 0 at `shade_full` (**0.55**). A pillar in the open keeps most of that body's heat and rads. A closed pocket keeps none. Uraninite is unchanged. Dose math is unchanged (sun 7 rad/s, gain 0.10, recover 0.20).

A roof still blends toward **-20°C** over about 20 blocks of cover. A tight shaft does too: depth is the generator surface minus the chest cell, and a tight ring (`shaft_enclosure_full` **0.85**) eases from the sky temperature to underground across **12** blocks (`shaft_blend_distance`). A wide quarry (enclosure below **0.35**) stays at the surface temperature. The stronger of the roof blend and the shaft blend wins. `shelter_amount()`, `altitude_m()`, and `depth_m()` expose that cover, chest height, and depth below the local surface.

Terrain casts with the normal one-sided mode, not double-sided. A sun-facing cave floor may be lit. Cave ambient energy is **0**. The helmet lamp is the **42** degree cone again, does not cast, and it does not use a light projector. A shadows-only torso and two legs walk with the player on the default layer (`step_rate` **2.2**, `stride_deg` **28**) and are not a lit mesh. No custom shadow bounds. Suit energy does not regenerate: placing spends **0.15**, and the helmet lamp drains **0.02** per second. Vitals show change arrows, and an altimeter reads altitude and depth.

**F** toggles a dim near-white helmet lamp (off by default, cutoff 16). The sky bed is generated in code. Open sky uses `bed_volume` (**0.50**) and full shelter is silent (`bed_sheltered_volume` **0**). Cues are still Kenney CC0 for jump, land, flashlight, mine, and place. No music.

The gas giant radius is **120**. The disc is a darker green, `Color(0.10, 0.28, 0.18)`, and the lamp is `Color(0.16, 0.34, 0.24)`. Light energy stays **0.30**, warmth stays **12**, and rads stay **2.3**. The star sky is a shader, so there is no panorama pole.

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

