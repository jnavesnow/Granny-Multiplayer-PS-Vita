# Granny PSVita
A port of the mobile game Granny to the PSVita

# Changelog 1.2.0 (final version)
Enhancements;
 - Some texture optimization.
 - Fixed Granny teeth material.
 - Added proper gate and splash image.
 - Game became open-source

Bug fixes;
 - Fixed Granny being "stuck" (this was caused by a pole constantly dropping and thus continuously causing granny to lose track of the player)
 - Items now properly disappear when picking them up.
 - All main door locks function now.
 - Closet in spider room can now be opened.
 - Car is now closed.
 - Fuel can now be picked up.

# Gamejolt
Download: https://gamejolt.com/games/granny-psv/654317

# Co-op fork (Unity 2017.4)
This fork builds with Unity 2017.4.2f2 (PSP2) and adds online co-op through Photon PUN.
It installs as title ID GRMP00001, so it sits beside the original port.

## Photon AppID
Co-op needs a Photon Cloud AppID (free at photonengine.com; type "PUN").
Put the AppID alone in a text file named `appid.txt`:
- Vita: `ux0:data/GRMP00001/appid.txt`
- PC test build: `%USERPROFILE%\AppData\LocalLow\FreeDEV\Granny\appid.txt`, or `Builds/Win/Granny_Data/StreamingAssets/appid.txt`

## Playing co-op
1. On the main menu press Triangle (C on PC) or tap CO-OP.
2. One player picks "Host a game"; the others pick the room from the list.
3. The host picks "Start game". Everyone loads into the house with the host's difficulty and the same item layout.

Current state:
- Players see each other as pale blue figures with their name above (unlit, so they show in the dark).
- The host's game runs Granny's AI. She chases whichever player is nearest; when she catches
  someone on another console, that player gets the normal caught scene and wakes up for the next day.
- Doors, drawers, cupboards and other animated objects are shared (including doors Granny opens).
- Items: picking one up removes it for everyone; dropping one puts it in the same place for everyone.
- Locks and exit-door progress (planks, padlocks, counter) are shared. Placed parts (battery in its
  holder etc.) may only show on the console of the player who placed them.

`-coopdebug` logs every shared door/item/lock change; `-cooptestworld` (joiner) opens a door,
picks up an item and drops a hammer 12 s after loading.

PC test flags (Windows build): `-cooptesthost` / `-cooptestjoin` connect, host/join and start
automatically; `-cooptestahead` reports your position 2.5 m ahead so another window sees you;
`-cooptestcatch` (host) puts Granny beside the chased player after 25 s.

## Building
- Vita: `Tools/build_and_run.ps1` (builds, packages the VPK, installs and starts it in Vita3K).
- PC: `Unity.exe -batchmode -quit -projectPath <this folder> -buildTarget win64 -executeMethod AutoBuilder.BuildWindows`
- `Tools/convert_meshes_2017.py` converted the Unity 2018.2 mesh data to the 2017.4 layout (already applied).
