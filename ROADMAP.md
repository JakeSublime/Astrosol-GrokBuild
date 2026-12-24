# Astrosol roadmap

Features that are not in the game yet. `Astrosol_Design_Diagram.drawio` is the full picture of the game, including what already plays. This file is only the destination still ahead.

## Arrival

### Escape pod
A new game starts as the pod door opens and pushes the player out. Grox boots on a damaged backup core with survival protocols only. Both start with broken memory.

### Pod supplies
The emergency ration and water come from the pod and get used. Suit diagnostics and an emergency repair follow.

### Memory fragments
New materials, first-time damage, research, and set experiences surface corrupted memories. Grox tries to reconstruct them. Upgrading Grox makes fragments easier to notice and read. Full recovery stays optional.

## World

### Locked sun and stars
The local sun and the starfield are separate objects. They rotate around the world at the same rate, so each star keeps its place relative to the sun.

### Slower gas giant
The gas giant rotates slower than that shared turn. Sometimes it is up with the sun. Sometimes only one of them is up.

### Sky phases
Super day: sun and gas giant both up. Light, warmth, and radiation from both.
Middle: only one is up. That body lights the surface and supplies the warmth and radiation.
Super night: both down. The starfield is the sky. No body light, warmth, or radiation.

### Sun arc
The sun stays lower in its arc over the sky, so craters always keep dark, shaded spots. The gas giant's angle may need the same pass so an eclipse can still happen.

### Ice in shade
Ice sits in the dark areas of craters. Only craters at or above a set size hold ice. A smaller crater does not shade enough to keep ice frozen.

### Radiation events
Rare environmental events spike radiation above the normal sun and gas-giant rates, then fade.

### Airborne dust
The local star's radiation and static lift dust into the air. While the gas giant is up and the star is not, the air is almost clear. At night there is no airborne dust.

### Dust cover
Dust clings to the suit while you are exposed. A faint coat shows on the visor. It is not a bar. The same depth measure that knows when you are fully underground slows the buildup as you go deeper. Fully underground, it stops.

### Dust and integrity
Cover does not harm the suit until it passes 50%. Above 50% integrity falls very slowly. Above 75% the loss is severe. Above 90% the dust rips the suit quickly. Fully underground, dust does not touch integrity.

### Destatic
Spending suit energy knocks the charge off and the dust falls away.

### Cleaning room
A placed block clears the suit more thoroughly than the personal destatic.

### Deep column
The solid column goes to about 2000 blocks. A large part of the game is the deep mine. Specific things wait far down.

### Biomes
The moon is divided into biomes.

### Deep anomalies
Deeper ground holds better materials. Below the current ore bands: voids, crystal formations, geothermal features, and materials that exist only at extreme depth. Some radioactive deposits are extreme enough that they need research before they become an RTG.

### Surface anomalies
Rare finds on an otherwise empty surface. They are not buildings.

### Layers
The playable column is a compressed 2 km, about 2000 blocks. Real lunar crust is much thicker. Regolith is 0–5. Breccia is 5–250, basalt 250–500, dark basalt 500–750, gabbro 750–1000, norite 1000–1250, pyroxenite 1250–1500, peridotite 1500–1750, and hot peridotite 1750–2000. Bedrock is the unmineable floor, 3 blocks. Host rock is building stone. A layer is not itself the resource. Useful material comes from separate ore pockets inside that rock. Breccia is impact-welded broken rock. Anorthosite is not a host rock. Aluminum comes from anorthite ore in basalt.

### Layer materials
Layer 1: cristobalite, common. Native iron, fairly common. Native copper, somewhat scarce.
Layer 2: anorthite, somewhat common. Troilite, somewhat scarce.
Layer 3: ilmenite, somewhat scarce.
Layer 4: taenite, uncommon. Chromite, uncommon. Thorite, scarce. Lithium brine from here down.
Layer 5: merrillite, scarce.
Layer 6: olivine, uncommon. Diamond, fairly rare. Zircon, fairly rare. Diamond replaced the old crystal ore.
Layer 7: wolframite, rare. The Moon has no common tungsten ore, so the Earth name stays.
Layer 8: no ore yet. Strange alien layer. Contents still open.

### Ore faces
Each ore pocket keeps the look of the host rock, with the ore showing in that rock.

### Meteorites
Ice sits in the dark areas of craters. From the chosen crater size upward, half the impact sites hold a meteor. The meteor is a sphere about 25% of the crater width, half buried. 97% are graphite. 3% are native gold. Graphite exists only in meteors. Crater sizes, smallest to largest: micro, small, medium, large, huge, wide, basin. The cutoff is still open: small, or medium.

### Lithium brine
Lithium is not a mined crystal. Brine starts in gabbro, not dark basalt, sits in caves that have the greenery, and gets more common as that greenery gets thicker. Exact rates are not set.

## Creatures and entities

### Deep life
The surface through layer 2 stays empty of this life. Dark basalt has some fungus, moss, or algae in pockets and caves. Gabbro has denser growth, almost every open pocket, and a very low chance of small insects. Norite always has growth, a higher chance of small insects, and a low chance of small biters. Pyroxenite has lots of the earlier life and a very low chance of large biters. Peridotite has the same life and a high chance of biters. Hot peridotite is the hellish reward layer. Some voids hold their own thin gas. Far enough down, there can be liquid. Nothing in this implies a built civilization.

## Companion

### Early robot
Early on, a robot can travel with you.

### Later insect
Later, the companion can be an insect.

## Player and suit

### Modular plates
External plates have their own integrity and set how well the suit takes hits. Plates are swapped, crafted, and repaired.

### Suit modules
Internal slots hold life support, shielding, thrusters, inventory, and tools. Modules wear down and are repaired or replaced.

### Insulation and shielding
Installed modules give the suit real thermal insulation and radiation resistance.

### Hydrogen thrusters
Two readings: hydrogen left, and burn time. A burn lasts about two or three seconds. Letting go recharges the burn slowly. These are short hops, not sustained flight. A higher suit tier lengthens the burn.

### Sprint cost
Sprinting spends more oxygen, food, and water. It kicks dust up behind you and adds a little extra dust to the suit, including at night.

### Suit and helmet
The player wears the suit and the helmet. Shadows fall across them. The camera looks out through the visor.

### Health kits
Health kits restore health.

### Temperature control
The suit has cooling and heating modes. Each uses electricity to cool or heat the suit. Temperature control can be toggled on and off.

## Grox

### Steady presence
Grox stays with you, so the moon feels less empty.

### Running commentary
Grox comments on long mining, nearby materials and structures, and threats. Some of those comments are obvious. Grox also speaks unprompted.

### Voice
Grox is heard, not only printed. Player voice is possible later.

### Material study
A newly found material sends Grox to study its makeup.

### Grox upgrades
Raising Grox's processing improves how sharply it notices, how well it reads memory fragments, and how useful its suggestions are.

### Waypoints
There is no minimap. From the wrist, set a waypoint and Grox remembers it. Choose one to return to, and a small arrow guides you there.

## Inventory and resources

### Material energy
Mined blocks become type-specific energy in the backpack. That energy converts back only into the same material or its refined forms. It has no physical bulk, which is why the pack can hold so much.

### Backpack mass
The backpack uses mass. There is no limit on how many of one block or item you can hold, and no need for separate stacks of the same block. The pack is full when the mass in use reaches its limit. The most entries the backpack can hold is still open. A limit on recharge-type items may come later. That is not decided. A different suit, or a suit upgrade, can raise the mass limit.

### Volatile uses
Ice and other volatiles expand from oxygen and water into coolant, chemical feedstock, and propellant.

## Tiers

Gear, tools, the suit, machines, crafters, and compute cards share one ladder.

### Survival
Level 0. This is the crash-landing kit. The survival crafter is the one built into the suit.

### Basic
Level 1. The basic crafter is the first machine you place. It is the crafting bench of this game, and it is its own machine.

### Intermediate
Level 2.

### Advanced
Level 3.

### Ultimate
Level 4.

## Crafting

### Food production
Food grows past emergency rations, from simple production up to crops.

### Fabrication chains
Recipes extend from raw ore through components and finished parts to higher tiers.

### Sodium
Sodium is refined from basalt or regolith sand. It is the first battery metal. Lithium comes later, from the deep brine.

### Rare earths
Rare earths are one resource, the family that includes neodymium. They come from merrillite. Neodymium is the laser metal refined from that resource.

### Steel
Steel is iron and carbon. Chromium hardens gear. Nickel toughens it. Hardened steel is steel, chromium, and nickel.

### Plutonium
Plutonium is refined from uranium. It is never mined.

## Game tick

### Timed tick
An internal tick runs on game time. It is not tied to the frame rate. Electricity, machines, crop growth, and slow buildup such as water or dust on machines advance on that tick.

## Power

### Cable grids
Cables connect machines. Tiers set capacity and range. Several grids can run at once, each with its own charge from empty to full.

### Generators
Solar works in daylight only. Thorium is the milder first nuclear step. Uranium is the stronger later step. Plutonium is refined from uranium and is never mined. Each gets an RTG and can feed a reactor. Later generators follow.

### Power storage
Batteries, then capacitors and supercapacitors, hold charge on the same empty-to-full scale.

### Grid readout
Selecting a grid shows generation, load, storage, and cable status.

### What power feeds
Research, automation, and base machines need power.

## Research

### Compute farms
Compute cards sit in farms and use the same five levels as the other gear. A higher level finishes work faster and draws more power.

### Research ideas
Finding a new block, or crafting a new item, can give Grox an idea.

### Sending Grox
If the compute is there, you can send Grox to work that idea. One project runs at a time.

### Unlock list
Each idea carries a list of recipes, processes, and capabilities it can teach.

### Chance draws
While the research runs, draws land across the work, spaced fairly evenly. Each draw picks one remaining entry from that list at random.

### Conclusion
When the research ends, every entry on the list has been learned.

## Building and automation

### Stations
Placed shelters, storage, and fabrication machines take over work the suit panel cannot do. Sealed rooms can hold atmosphere.

### Conveyors
Ducts move materials from raw to component to finished part to the next tier.

### Elevators
Vertical travel is industrial lifts, not flight boots.

### Automation
Machines run those chains on their own. They share the compute pool with research. The single research focus stays the default.

## Threats and defense

### Defenses
Weapons, turrets, barriers, and suit armor are researched and built for the deeper opposition.

## Content

### Mod folders
A mod is a folder dropped in. It can add voxels, items, tools, and crafting recipes. Each piece is its own folder. Generation and crafting read those folders along with the built-in content.

### Content classes
Voxels are one class. Items are one class. Tools and equipment are one class. A new piece is an instance of that class. Built-in content and mods use the same classes.

## Session

### Saves
One rolling autosave, about every 5 to 10 minutes, plus as many manual saves as you want. A save keeps the player, inventory, suit configuration, research progress, and explored chunks. Continue and Load read it.

### Death
If you die, you reload. There is no respawn. The story is how you survive, not how you died. Death does not drop the backpack and does not reset stats.

### Settings
Display, audio, and controls from the main menu. Some balance values can be changed here too.

## UI

### Splash
A splash screen comes before the main menu.

### Readouts
Grox keeps a dialogue log. The pack can show its energy list. Research status stays on a readout. Suit vitals move to the arm device.

### Pressure gauge
A pressure gauge reads out on the HUD or the arm device.

## Progression

### Gates
Depth, power, compute, and research decide what opens next.

### Early
Last the first day and night, seal the suit, get ice, oxygen, and power, and finish the first research node.

### Mid
Grow power and compute, refine materials, automate, dig deeper, and handle threats.

### Late
Extreme depths, the ultimate compute level, and advanced fabrication. Full memory recovery stays optional.

### Leave
Around 1000 to 1200 blocks down, in a column about 2000 deep, you have the resources and technology to leave the moon. Leaving ends the game.

### Stay
You can stay instead. The crash came from an anomaly, and going deeper is how you learn what it was. Leaving and staying each have their own cost.

## Technical

### Native modules
Heavy generation and simulation can move into C++ modules. The world keeps streaming in chunks.

### Farther view
The surface is drawn farther than the current view.

## Helmet and visor

### Framing
A soft helmet edge darkens the corners and the top. The center stays clear.

### Glass
The visor is clear glass with faint fixed scratches and smudges that catch the light. At some angles the sun glints and flares on it.

### Shade
The shade flips down over the glass, cuts glare, plays a short mechanical sound, and moves with a short animation. The tint can shift color slightly while it is down.

### Cracks
Below 50% suit integrity a crack shows on the visor. Below 20% the glass is badly broken and oxygen starts leaking, seen and heard.

## Suit audio

### Breathing
Helmet breathing is close-mic. It is slow and calm at rest, faster and labored under exertion or low oxygen, and strained when oxygen is very low.

### Suit presence
A quick head turn rubs fabric. Life support hums faintly. The interface clicks now and then.

### Body
Thirst brings a dry mouth. Hunger growls. Low health grunts.

### Radiation tone
A strange noise grows as radiation rises.

### Leak
Below 20% suit integrity, the oxygen leak hisses.

## Suit state

### Edge lights
A soft light runs along the inside edge of the helmet. Past about half power, it dims as power falls.

### Visor ice
Low power, or a falling temperature, forms ice on the inside of the visor.

### Felt, not barred
Oxygen and power are read from the suit's sights and sounds. The permanent stat bars go away.

## World feel

### Step dust
Walking and jumping kick small puffs that hang in the low gravity.

### Harsh sun
The sun and the landscape are brighter during the day. Sunlit ground is bright and shadows are nearly black. The visor is what cuts that glare.

### Suit camera
The camera looks out through the helmet visor. Moving has a light low-gravity bob. A fast look or jump lags a little, so the camera feels attached to the suit.

## Arm device

### Readout
A button raises a device on the arm. It shows oxygen, radiation, health, power, and the rest. No permanent stat HUD.

### Heart line
A wave on that device. Healthy is green and large. As health falls it shifts yellow, then orange, then red, beats faster, and shrinks. A percentage is shown.

### Radiation view
Near the damage threshold the view shifts yellow and wavers.

### Wrist alarms
When a resource runs low, or a harmful stat runs high, the arm device sounds an alarm.

### Alert levels
Minor, then major, then critical, as that stat gets worse.

## Look

### Item textures
Equipment, tools, and other items are high quality.

### Galaxies
The galaxies in the sky are much smaller. There are more of them, small enough that a hard look shows a galaxy where a star seemed to be.

### Milky Way
A streak of the galaxy runs across the sky, so the moon reads as sitting inside a galaxy.
