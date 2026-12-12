# Buckshot Roulette VR

[![Two tracked hands turning the inverter dial. Watch the VR 2.0 trailer.](docs/media/trailer.jpg)](https://github.com/KMielnik/Buckshot-Roulette-VR-Mod/releases/download/v2.0.0/Buckshot-Roulette-VR-2.0-Trailer.mp4)

**[Download VR 2.0](https://github.com/KMielnik/Buckshot-Roulette-VR-Mod/releases/latest/download/Buckshot-Roulette-VR.zip)** &nbsp; / &nbsp; [Trailer · 36 seconds](https://github.com/KMielnik/Buckshot-Roulette-VR-Mod/releases/download/v2.0.0/Buckshot-Roulette-VR-2.0-Trailer.mp4) &nbsp; / &nbsp; [Gesture guide](docs/install.md#full-interactions) &nbsp; / &nbsp; [Debug VR Mod](#debug-vr-mod)

Walk through the club, sign the waiver with your fingertip and sit opposite the Dealer. Use the pointer for a relaxed run or switch to **Full** to handle all nine items. Feel the door kicks, cuffs and revival heartbeat through your controllers.

**Windows PC VR** · Steam game **2.2.0.6** · OpenXR · Two tracked controllers

Tested on Quest 3 over Virtual Desktop. Other OpenXR headsets are unverified. Single player is immersive. Multiplayer uses an experimental virtual screen. [Compatibility](docs/compatibility.md)

| Sign the waiver | Feel the cuffs lock | Release both clasps |
|:---:|:---:|:---:|
| ![Waiver keyboard](docs/media/waiver.jpg) | ![Wrist restraints](docs/media/cuffs.jpg) | ![Cash case](docs/media/case.jpg) |

## Install

1. Install Buckshot Roulette from Steam. Connect your headset to your PC VR runtime and wake both controllers.
2. Download **[Buckshot-Roulette-VR.zip](https://github.com/KMielnik/Buckshot-Roulette-VR-Mod/releases/latest/download/Buckshot-Roulette-VR.zip)** from the [latest release](https://github.com/KMielnik/Buckshot-Roulette-VR-Mod/releases/latest).
3. Extract the ZIP, then double-click **Install.cmd**. The installer finds Steam libraries, verifies the game, downloads the pinned BRMLNeo loader and prepares a separate VR installation. If asked, select the game's executable.
4. For a smoother first launch, run **Prepare VR graphics.cmd** once from the VR installation folder. The headset can stay disconnected for this step.
5. Start **Buckshot Roulette VR** from the desktop shortcut. Face forward as the game opens.

Setup uses the PowerShell included with Windows and needs internet access. Allow about 1 GB for each installed version. The installer creates a separate local save profile. [Install, update, settings and uninstall details](docs/install.md).

## Choose how to play

**Pointer** is the default. The right index ray and trigger cover the whole game. Poke the waiver keys or open the cash case by hand when you like.

Select **VR Options → Play style → Full** on the title screen, or switch with **Left Menu → Play style** in single player. Hold either side grip near an item or point at it and squeeze to bring it to your hand. One card shows the original description and a gesture hint. You can draw a cigarette with your free hand or turn the inverter dial with both controllers. Release early to put an unused item back. You can still use the right pointer. See the [gesture guide](docs/install.md#full-interactions) for all nine items, passing and placing.

## Debug VR Mod

**[Download the optional debug installer](https://github.com/KMielnik/Buckshot-Roulette-VR-Mod/releases/latest/download/Debug-VR-Mod.zip)** to try 24 scenes without playing through the opening rounds. Extract it and run **Install Debug VR Mod.cmd**. Choose the VR or desktop shortcut. This standalone download uses your installed game and a separate offline save profile.

Click the **right stick** for the scene picker, **X** for the next stop or **Y** to replay. On desktop use **R**, **N** and **B**. [Debug controls and removal](docs/debug.md)

The trailer uses in-game footage with staged scenes and scripted controller motion. The original music and sound effects come from Buckshot Roulette.

## Controls

| Action | Control |
|---|---|
| Point and interact | Aim the right index finger, then pull the **right trigger**. Use this for menus, items, shotgun pickup and self/Dealer selection. |
| Walk before reaching the table | **Left stick**. Move close to each door to kick it open. Walk farther into the room to glide to the desk. |
| Turn | **Right stick** for smooth turning or a 15°, 30° or 45° snap. At the table, look and lean physically. |
| Sign the waiver | Click with the pointer or poke a key with **either index finger**. You can hold the side grip while poking. Withdraw before pressing again. |
| Cash case | Touch either clasp with an index finger or palm. Grip and pointer also work. Open them separately or together. The lid opens automatically. |
| Final defeat | Aim at the door and pull the right trigger. After the transition, release and point at Retry or Exit, then pull again. |
| Continue after winning | Pull the **right trigger** at the score prompt. Release it and let the game return to the title. A first win shows the unlock first. |
| Pause | **Left Menu / Options** button. You can also **click the left stick** on Quest and Index. Point and click to resume, recenter, adjust VR settings, return to the title or quit. |

The original game decides when actions are allowed. While cuffed, move either wrist a little to hear and feel the restraint. Bring it back before trying again. The ending follows the case pan, then holds a steady seat and score panel in the car. Head tracking stays active throughout.

## Multiplayer

The original lobby and match appear on a virtual screen centered in front of you. **Click the right stick** to center it again. Aim and click with the right trigger. In a match, left Menu opens the native player/disconnect menu while play continues. Hold right grip and move the pointer for free look. The optional edge glow follows the picture.

**An online match with a second player has not been verified.** Steam invitations and clipboard lobby codes may need desktop interaction. See [multiplayer status](docs/multiplayer.md).

## Settings and support

Open **VR Options** on the title screen or **Pause → Options** in single player. Choose **Seat**, **Movement**, **Haptic feedback**, **Display** or **Controls**. Click the left or right half of a row to decrease or increase a value. **Recenter now** aligns the view to your current head position and resumes play. Comfort fade replaces the forced glide and pan with covered cuts. Smooth turn defaults to 75°/s and adjusts from 30°/s to 180°/s. You can also tune text, beam visibility, touch, hints and optional aim assistance.

Poke a keypad or CRT button with either index finger. Squeeze near the waiver, pill bottle or item dispenser to use it. The pointer remains available.

World size and master vibration strength can be adjusted in the installed version's `override.cfg`. The defaults are `world_size=0.88` and `haptic_strength=1.0`. The full game options are available from the title menu. [Settings](docs/install.md#settings).

For a bug report, include the mod version, game version, headset, controller profile, runtime and steps to reproduce. Attach the relevant part of the log after removing personal paths. Hardware reports from other headsets are welcome. [Report a bug](https://github.com/KMielnik/Buckshot-Roulette-VR-Mod/issues/new?template=bug_report.yml).

## Develop

Use Python 3.11+ to build the release.

```sh
python tools/build.py
python -m unittest discover -s tests -p "test_*.py"
```

[Run the offline interaction picker](docs/testing.md#debug-vr-mod), [check both eyes in Vulkan](docs/testing.md#two-eye-rendering-without-a-headset) or [play and record without a headset](docs/testing.md#desktop-and-capture) using a disposable offline copy and simulated tracking.

Edit `mods-unpacked/TableVR-Bootstrap/`, then rebuild. The Windows installer ZIP is written to `dist/`. The repository also includes a standalone Godot 4.1.1 input fixture and integration tests for an owner's local game copy. Start with [CONTRIBUTING.md](CONTRIBUTING.md), [architecture](docs/architecture.md) and [AGENTS.md](AGENTS.md).

## License and credits

[MIT](LICENSE) for the original mod code and documentation. Buckshot Roulette belongs to Mike Klubnika and its respective rights holders. BRMLNeo and Godot retain their own licenses. This community project is unofficial, unaffiliated and substantially AI-generated, with hands-on testing on Quest 3. [Notices and upstream credits](NOTICE.md).
