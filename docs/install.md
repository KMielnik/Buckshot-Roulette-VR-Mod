# Install Buckshot Roulette VR

## Requirements

- Windows, an installed Steam copy of Buckshot Roulette **2.2.0.6**, and a Vulkan-capable PC VR setup.
- A working PC OpenXR runtime and two tracked controllers.
- Internet access during setup to fetch the pinned BRMLNeo loader.
- About 1 GB of free space per installed version.

Quest 3 with Virtual Desktop is the tested setup. Select the OpenXR runtime for your headset before starting the mod. Other headsets and connection methods need hardware testing.

## First installation

1. Extract every file from **Buckshot-Roulette-VR.zip** into a folder.
2. Close the game, then double-click **Install.cmd**.
3. The installer searches your Steam libraries. If selection is needed, choose `Buckshot Roulette.exe` under `Buckshot Roulette_windows`.
4. Optional but recommended on first use, run **Prepare VR graphics.cmd** in `%LOCALAPPDATA%\BuckshotRouletteVR`. Wait for the small window to close. The headset can stay disconnected.
5. Connect the headset to PC VR, wake both controllers, and use the **Buckshot Roulette VR** desktop shortcut.

Graphics preparation builds a shader cache on this PC. It does not start a match. Repeat after a graphics driver change or a cache reset if the first transition hitches. You can skip the step and play normally. A brief pause under the transition cover may remain when the game attaches a room.

The default installation is `%LOCALAPPDATA%\BuckshotRouletteVR`. Each release lives under `versions\<version>`. The installer copies your own game files there and downloads the hash-checked loader. It refuses an unsupported game executable. Use the main download from GitHub Releases when installing to play.

The **Start Buckshot VR.cmd** launcher in the installation folder starts the installed VR version. Steam's usual Play button starts the game in the Steam library.

## Saves

VR uses `%APPDATA%\BuckshotRouletteVR` for local saves and logs. Your first VR launch starts with its own profile. The normal release runs the game's Steam integration, including its normal achievement calls. Automated integration tests use a separate profile with Steam disabled.

The development builds used a different profile. Existing testers can close both copies and copy their `buckshotroulette_*.shell` files from their development profile into this release's save folder after backing up the destination. Use only saves from the same game version.

## Updates

Close the VR game. Extract the new release and run **Install.cmd** again.

The installer verifies the new version before switching the launcher. It carries forward world size and haptic strength and uses the same save profile. Earlier versions stay under `versions` so you can remove them after checking the update, or launch an earlier executable from its folder with the arguments below.

Reinstalling the same release verifies its files. If verification reports modified or damaged files, choose a fresh destination or remove that version folder after closing the game. Third-party mods and their configuration need separate compatibility testing.

## Settings

Choose **VR Options** on the main menu or inside the game's Options. **Left Menu** is a shortcut at the title. In single player use **Pause → Options**. Aim at the left or right half of a setting and click to decrease or increase it. Changes persist in the mod profile's `tablevr.cfg`. Volume lasts for this session.

| Page | Controls |
|---|---|
| Seat | Adjust eye height by up to 20 cm and distance by 15 cm. Positive Closer values move you toward the table. Reset seat restores both defaults. |
| Movement | Smooth turn at 30–180°/s (default 75°/s) or 15°, 30° or 45° steps. Release the stick between steps. Walk speed ranges from 50% to 125%. Comfort fade covers the change of seat, final defeat and victory pan. |
| Haptic feedback | Independent impacts and interaction levels from 0 to 100%. Impacts include kicks, shots, hits and revival beats. |
| Display | Resize text, toggle the pointer beam, table dust and the glow around the multiplayer screen. |
| Controls | Choose Pointer or Full. Toggle gesture hints, near touch and small-target assistance. Assistance is off by default. |

Look straight ahead and choose **Recenter now** from Pause to return to your chosen seat. The default seat is 2 cm lower and 3 cm farther back than in 1.1. The motor and case slide toward that seat together. With Near touch on, touch either metal clasp with an index finger or palm. Side grip and the right pointer also work. After the payout, press the right trigger at the prompt. The game fades, shows the unlock the first time and returns to the title. After final defeat use the door, then point and click Retry or Exit.

## Full interactions

Choose **VR Options → Play style → Full** on the title screen or **Left Menu → Play style → Full** in single player. You can switch back to **Pointer** at any time. Both styles keep the right trigger pointer, fingertip keys and case latches. **Near touch** controls direct contacts. The item card combines the game's localized description with a short instruction. Turn off **Gesture hints** to keep just the description when pointing.

1. Bring a hand near an available item, or point at it with that hand. Hold the **side grip** until the item arrives.
2. Follow the prompt below. For an easier seated reach, hold the item still for a moment, then press that hand's trigger to use it. A game target choice always requires a separate confirmation.
3. To cancel a preview, let go before the prompt completes. After the game accepts a choice, its own animation and rules take over.

| Item | Gesture |
|---|---|
| Beer | Raise the can toward your mouth and tip it. |
| Magnifying glass | Hold over the guide ring until the indicator fills. |
| Handsaw | Sweep through the guide ring and back. Either direction can start the gesture. |
| Handcuffs | Offer them across the table toward the marker. |
| Burner phone | Lift beside either ear and listen. |
| Inverter | Turn your wrist after lifting, or hold the body steady, grip the dial with the other hand and twist. Feel the clicks as it turns. |
| Cigarettes | Lift the pack as before, or flick the lid open and squeeze the other grip near the top to draw one. You can relax the pack hand. Lift the other hand toward your face or tap its trigger. Release before use to cancel. |
| Expired medicine | Turn the pack face down. |
| Adrenaline | Bring it near the opposite tracked wrist. Choose an available item before the countdown ends. |

- **Pass an item** by bringing your free hand close, squeezing that grip and releasing the first one. The pack uses the second grip to draw one. Adrenaline uses the second wrist for its own gesture.
- **Draw and place** by holding the dispenser grip and releasing over a free square. If you miss, select the square with the pointer. The game owns the draw.
- **Target choice** uses the game's two options. Wait for the intended label to settle, then confirm with a fresh trigger press. Release before confirming to cancel. Both one- and two-controller gestures work. The displayed pose stays with the confirmed selection until the game responds. Your head always tracks normally.
- **Cuffed hands** stay against the rail. A small tug replays the original rattle. Return to rest to reset it.
- **Cash case** opens when both clasps release. Touch them separately or together, or use the right pointer.
- **Bathroom pills and Double or Nothing** use the game's choices. Point at the panel or tap a choice with either index finger. Withdraw before pressing again.

Keep the controllers clear of your face and each other. The gestures register before contact. A quick way to recover from a tracking interruption is to release both grips and triggers, then try again.

## Advanced settings

Close the VR game and edit `versions\<version>\override.cfg` inside the installation folder.

```ini
[buckshot_vr]
world_size=0.88
haptic_strength=1.0
```

`world_size` supports **0.80–1.20**. Smaller numbers make the table and props appear smaller. Hand size stays physically consistent. `haptic_strength` supports **0.0–1.0**, with zero disabling vibration.

Session volume in the VR pause menu affects the current run. Other game settings are available from the original title menu. Smooth walking and turning are the release defaults.

## Multiplayer screen mode

Multiplayer opens on a screen centered on the initial head pose. **Click the right stick** to center it again. Use **Display → Screen glow** in single player to change the light around its edges. Point with the right hand and use the right trigger to click. In a match, left Menu opens the original player/disconnect menu without pausing the match. Hold right grip while moving the pointer for native free look. Index profiles use the same left-stick-click menu fallback as single player.

This mode is experimental. The local UI, audio mix and camera paths have automated checks. An online match with another player remains untested. Steam invites and clipboard lobby codes may require the desktop.

## Manual setup options

From PowerShell in the extracted release directory, specify the game's folder and an empty installation directory when automatic detection is unsuitable.

```powershell
.\Install.ps1 -GamePath 'D:\SteamLibrary\steamapps\common\Buckshot Roulette\Buckshot Roulette_windows' -Destination 'D:\VR Games\BuckshotRouletteVR'
```

`-NoShortcut` skips the desktop shortcut. `-LoaderArchive <zip>` uses an offline copy of the exact pinned loader archive. Its SHA-256 must match `release.json`. For a process-local script-policy override, use the included `Install.cmd` with the same arguments.

To launch a version manually, use its working directory and these arguments.

```text
"Buckshot Roulette.exe" --xr-mode on -- --buckshot-vr
```

## Uninstall

Close the VR game and remove the **Buckshot Roulette VR** desktop shortcut and `%LOCALAPPDATA%\BuckshotRouletteVR` installation directory. Keep `%APPDATA%\BuckshotRouletteVR` to preserve your VR saves, or remove it if you want to erase that profile.

## Troubleshooting

- **The installer rejects the game.** This release pins Steam 2.2.0.6 by executable and DLL hashes. Modified files, other store builds and later game updates need a separate audit. Verify Steam's game files and check the supported version.
- **The game opens on the monitor but VR stays blank.** Connect the headset to the active PC OpenXR runtime before launching, then fully close and relaunch the game. `XR_ERROR_FORM_FACTOR_UNAVAILABLE` means the runtime could not supply the headset at startup.
- **Left Menu opens the streaming overlay.** Virtual Desktop can present Index bindings. With that profile, click the left stick for the game's pause menu.
- **Position feels wrong.** Face forward before launch. Use your runtime's recenter function, then keep your head in the desired seated position while tracking resumes.
- **Download fails.** Check access to `codeload.github.com` and run the installer again. A failed download leaves the current launcher usable.

Logs are under `%APPDATA%\BuckshotRouletteVR\logs\godot.log`. Include `[TableVR]`, OpenXR and script-error lines in a bug report. [Repository and support](https://github.com/KMielnik/Buckshot-Roulette-VR-Mod).
