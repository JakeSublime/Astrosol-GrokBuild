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

### Radiation events
Rare environmental events spike radiation above the normal sun and gas-giant rates, then fade.

### Dust
Fine regolith and electrostatic charge settle on equipment. Solar output drops and unsealed gear misbehaves until the player mitigates it.

### Deep anomalies
Deeper ground holds better materials. Below the current ore bands: voids, crystal formations, geothermal features, and materials that exist only at extreme depth. Some radioactive deposits are extreme enough that they need research before they become an RTG.

### Surface anomalies
Rare finds on an otherwise empty surface. They are not buildings.

## Creatures and entities

### Deep life
Insects or other life appear deeper underground, or with rare anomalies. The surface stays empty. Nothing in this implies a built civilization.

## Player and suit

### Modular plates
External plates have their own integrity and set how well the suit takes hits. Plates are swapped, crafted, and repaired.

### Suit modules
Internal slots hold life support, shielding, thrusters, inventory, and tools. Modules wear down and are repaired or replaced.

### Insulation and shielding
Installed modules give the suit real thermal insulation and radiation resistance.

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

## Inventory and resources

### Material energy
Mined blocks become type-specific energy in the backpack. That energy converts back only into the same material or its refined forms. It has no physical bulk, which is why the pack can hold so much.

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

## Power

### Cable grids
Cables connect machines. Tiers set capacity and range. Several grids can run at once, each with its own charge from empty to full.

### Generators
Solar works in daylight only. RTGs are built from radioactive ore. Later generators follow.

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

## Session

### Saves
One rolling autosave, about every 5 to 10 minutes, plus as many manual saves as you want. A save keeps the player, inventory, suit configuration, research progress, and explored chunks. Continue and Load read it.

### Settings
Display, audio, and controls from the main menu.

## UI

### Splash
A splash screen comes before the main menu.

### Readouts
Grox keeps a dialogue log. The pack can show its energy list. Research status and the power readout sit with the other suit readouts.

## Progression

### Gates
Depth, power, compute, and research decide what opens next.

### Early
Last the first day and night, seal the suit, get ice, oxygen, and power, and finish the first research node.

### Mid
Grow power and compute, refine materials, automate, dig deeper, and handle threats.

### Late
Extreme depths, the ultimate compute level, and advanced fabrication. Full memory recovery stays optional.

## Technical

### Native modules
Heavy generation and simulation can move into C++ modules. The world keeps streaming in chunks.
