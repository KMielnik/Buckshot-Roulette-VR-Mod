# Compatibility

## Tested setup

| Component | Verified configuration |
|---|---|
| Game | Steam Windows 2.2.0.6, build 16736575 |
| Engine supplied by the game | GodotSteam 4.1.1 |
| Headset and controllers | Meta Quest 3 and Quest controllers |
| Connection and runtime | Virtual Desktop / VirtualDesktopXR |
| Development GPU | NVIDIA RTX 4070 Ti |
| Loader | BRMLNeo at the revision pinned in compatibility.json |

Headset testing covered menu selection, walking, both door kicks, seated interaction, items, shotgun turns, cuffs, dialogue, impact effects and the restored Dealer shading. Automated tests cover additional camera, input and ending conditions. The release cleanup was checked with the original Godot fixture and the installed retail executable. It still needs reports from other physical headsets.

## Other headsets

The mod uses OpenXR controller actions supplied by the game's Godot 4.1.1 engine. It has no headset-vendor allowlist. The engine includes Touch, Index, Vive, Pico Neo3, Cosmos, Focus 3 and other interaction profiles. Matching profiles are a starting point for compatibility.

| Setup | Status |
|---|---|
| Quest 3 with Virtual Desktop | Tested |
| Quest with Meta Link / Air Link | OpenXR path available, untested |
| Index, Vive and other SteamVR OpenXR setups | Untested |
| Pico with a PC OpenXR connection | Untested |
| Standalone headset installation | Unsupported |
| Hand tracking without controllers | Unsupported |

Movement uses the profile's primary stick or trackpad. Grip actions require a squeeze input. Index profiles have a left-stick-click pause fallback because runtimes may capture the system button. Report the actual profile printed in the log when a control behaves differently.

## Scope and known limits

- Single-player menu, bathroom/club traversal and table gameplay are adapted. Multiplayer uses an experimental fixed virtual screen. The earlier screen worked in a Quest pass. The revised audio, centering and glow need headset verification. Online play with a second player remains unverified. [Multiplayer scope](multiplayer.md).
- Smooth movement and turning are the defaults. Snap turn and covered story cuts are optional. The ending normally follows the case pan and uses a steady VR seat in the car with live head tracking.
- Final defeat supports the door and Retry or Exit in VR. The ordinary death scene redirects to the main game automatically.
- The title options and readable gameplay text use the game's content. The added VR pause labels are English.
- Layouts and asset references are pinned to Steam 2.2.0.6. Later updates and modified game files are rejected by the installer.
- Other mods, other stores, localization combinations and every endless-mode edge case have not been exhaustively tested.

The 1.2.0 candidate was played through on Quest 3. The 1.2.1 revision changes two-hand selection, item gestures, case delivery, title settings, effects and the return from the car. Tests use the retail executable with simulated trackers. The reported post-win crash needs a repeat check on Quest. A successful desktop return cannot confirm a headset fix. New VR prompts are in English. A short frame hold can remain when the next scene attaches. See [loading measurements](testing.md#loading-measurements).

[Installation and troubleshooting](install.md) · [Testing details](testing.md)
