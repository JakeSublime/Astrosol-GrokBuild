# Astrosol near roadmap

The next updates to write. `ROADMAP.md` is the long picture. `Astrosol_Design_Diagram.drawio` is the whole game. This file is only the work lined up now. The most critical work is first.

## Most critical

### Suit, helmet, and day brightness
Suit and helmet: implement the suit and the helmet. The helmet is what lets you see during the brighter day, so this comes first.
Day brightness: raise the brightness of the sun during the day, and raise the brightness of the landscape during the day. The sun visor on the helmet cuts that glare.

### Sun arc and ice in shade
Sun arc: set the sun lower in its arc over the sky, so craters always keep dark, shaded spots. The gas giant's angle may need the same pass so an eclipse can still happen.
Ice in shade: the lower sun is what makes those shaded spots, so ice can sit in the dark areas of craters.

### Visor camera
The camera looks out through the helmet visor.

### Mining beam
Fix the mining beam. The matter converter mines and places. The beam runs from the muzzle to the crosshair, and the aimed block face keeps its thin outline. The suit now holds the converter in the right hand. Game scripts still parent the converter to the camera.

### Content files
In `content`, each piece is a folder that holds `piece.cfg`, such as `voxels/crystal/piece.cfg`. Take those piece files out of the folders. Each content folder, such as voxels, holds the files themselves. Each file is named for the piece it was, such as `crystal`.

### Light bleed
Fix the light that bleeds a tiny bit onto the bottom edges of some blocks. It shows while the sun is below the horizon, on blocks that sit below the horizon.

### Helmet light shadows
Set shadows for the helmet light. The light is offset from the camera now.

## Render distance

### Farther view
Raise how far the surface is drawn.

## Sky and ice

### Sun bloom
Add bloom, or a similar glow, to the sun. When the sun is in complete view, that glow changes the brightness of the screen.

### Crater size
Only craters at or above a set size can hold ice. A smaller crater does not shade enough to keep ice frozen.

### Basin rarity
Reduce how often basins appear. The other larger impact sites become more common.

### Crater look
Adjust craters so they look more realistic, and reduce how much craters overlap.

### Ice spawning
Fix ice spawning. It is okay for now, and it is still not perfect.

## Code passes

### Logging
Walk the code and log the events that matter. The logging already in place fills very large files very quickly. Cut that down so the files stay small and the logging stays cheap.

### Efficiency
Walk the code and tighten the work that costs frames.

### Chunk rendering
A separate pass on how chunks are drawn.

### Terrain generation cap
After the loading bar finishes and the world has generated out around the player, cap terrain generation while the player moves. New ground should not spike the computer to full load and then drop, over and over.

## Movement

### Hydrogen thrusters
Two readings: hydrogen left, and burn time. A burn lasts about two or three seconds. Letting go recharges the burn slowly. Short hops, not sustained flight. A higher suit tier lengthens the burn.

### Sprint
A sprint key. Shift is the key reserved for it.

### Jump height
Adjust the jump so it rises to about two blocks and then stops. Clearing the second block lets you land on it and jump again at once. The hop currently goes to about two and a quarter blocks, so you wait through the rest of the rise and the fall before you can land and jump again.

## Suit

### Temperature control
Cooling and heating modes for the suit. Each uses electricity to cool or heat the suit. Temperature control can be toggled on and off.

## Content files

### Mod folder
At startup the game reads a folder of add-on content. A mod is a folder dropped in there. Inside it, folders such as voxels, items, and equipment. Each piece is its own folder.

## Balance files

### Player settings later
A settings file that lets the player change some of those values.

## Dev menu

### All stats
The F1 menu gets an All row. Pause all freezes every stat at once. Refill all fills every stat. Empty all empties every stat. The per-stat buttons stay.

## Spawn

### Ground snap
If spawn leaves the player high above the ground, place them on the ground before controls unlock, so they do not fall.

## Sound

### Audio crackle
Get to the bottom of the crackle in the audio. It shows up sometimes when the CPU is loaded hard, and especially when the ambience track resets and loops.
