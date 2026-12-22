# Astrosol near roadmap

The next updates to write. `ROADMAP.md` is the long picture. `Astrosol_Design_Diagram.drawio` is the whole game. This file is only the work lined up now. The most critical work is first.

## Most critical

### Mipmaps
Voxel faces get mipmaps.

### Day brightness
Raise the brightness of the sun during the day, and raise the brightness of the landscape during the day. The sun visor on the helmet cuts that glare once it is in.

### Sun arc
Set the sun lower in its arc over the sky, so craters always keep dark, shaded spots. The gas giant's angle may need the same pass so an eclipse can still happen.

### Ice in shade
Reorganize ice so it sits in the dark areas of craters.

### Suit and helmet
Implement the suit and the helmet.

### Health kits
Implement health kits.

## Render distance

### Farther view
Raise how far the surface is drawn.

## Sky and ice

### Crater size
Only craters at or above a set size can hold ice. A smaller crater does not shade enough to keep ice frozen.

### Basin rarity
Reduce how often basins appear. The other larger impact sites become more common.

## Code passes

### Logging
Walk the code and log the events that matter. The logging already in place fills very large files very quickly. Cut that down so the files stay small and the logging stays cheap.

### Efficiency
Walk the code and tighten the work that costs frames.

### Chunk rendering
A separate pass on how chunks are drawn.

## Movement

### Hydrogen thrusters
Two readings: hydrogen left, and burn time. A burn lasts about two or three seconds. Letting go recharges the burn slowly. Short hops, not sustained flight. A higher suit tier lengthens the burn.

### Sprint
A sprint key. Shift is the key reserved for it.

## Suit view

### Visor camera
The camera looks out through the helmet visor.

## Suit

### Temperature control
Cooling and heating modes for the suit. Each uses electricity to cool or heat the suit. Temperature control can be toggled on and off.

## Content files

### Mod folder
At startup the game reads a folder of add-on content. A mod is a folder dropped in there. Inside it, folders such as voxels, items, and equipment. Each piece is its own folder.

### A voxel
A voxel folder, such as silver, carries the values the generator already uses: where it spawns and the other voxel variables. Generation pulls those in with the rest.

### An item
The mined and processed form lives beside that. For silver, the ingot's look, its crafting recipes, and what it is used for.

### Everything else
Voxels, items, tools, and crafting recipes, and the other content, can be added the same way. The game calls into that folder instead of a fixed list.

### Content classes
Voxels are one class. Items are one class. Tools and equipment are one class. A new piece is an instance of that class, including pieces that come from a mod.

## Balance files

### Player settings later
A settings file that lets the player change some of those values.

## Dev menu

### All stats
The F1 menu gets an All row. Pause all freezes every stat at once. Refill all fills every stat. Empty all empties every stat. The per-stat buttons stay.

## Spawn

### Ground snap
If spawn leaves the player high above the ground, place them on the ground before controls unlock, so they do not fall.
