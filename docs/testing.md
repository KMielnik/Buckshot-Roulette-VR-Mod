# Testing

## Portable checks

Use Python 3.11+.

```sh
python tools/build.py
python -m unittest discover -s tests -p "test_*.py"
```

The package checks enforce exact membership, deterministic output, matching versions and checksums, document links and removal of private paths and abandoned feature references. On Windows, the installer tests use small original fixture files to exercise install/reinstall/update, settings preservation, retry after download failure, integrity checks, destination ownership and ZIP path traversal.

Run the independent input fixture with the official Godot 4.1.1 editor.

```powershell
python tests/fixture.py 'C:\Tools\Godot_v4.1.1-stable_win64_console.exe'
```

The wrapper requires a success marker and rejects script errors. The fixture verifies camera ownership, tracked poses, pointer direction, input rearming, GUI cancellation, turning, scaling, motion thresholds at different frame rates, and teardown. It uses original geometry and synthetic trackers.

## Local retail checks

These tests require Windows and the owner's unmodified Steam game. They create disposable copies outside the repository, disable Steam startup and use suite-specific QA profiles. The public installer and actual retail executable run during each suite. Test scenarios arrange local game state to reach the behavior under test.

```powershell
$game = 'D:\SteamLibrary\steamapps\common\Buckshot Roulette\Buckshot Roulette_windows'
python tests/retail.py $game --suite walk
python tests/retail.py $game --suite near
python tests/retail.py $game --suite pause
python tests/retail.py $game --suite ending
python tests/retail.py $game --suite dealer
python tests/retail.py $game --suite player
python tests/retail.py $game --suite feedback
python tests/retail.py $game --suite presentation
python tests/retail.py $game --suite heartbeat
python tests/retail.py $game --suite multiplayer
python tests/retail.py $game --suite heaven
python tests/retail.py $game --suite exit
python tests/retail.py $game --suite hands
python tests/retail.py $game --suite review
python tests/retail.py $game --suite journey --rendered
python tests/retail.py $game --suite stereo
```

Use `--loader-zip <archive>` with the pinned BRMLNeo download to avoid fetching it for each suite. Avoid concurrent runs of the same suite because each name owns one QA profile. Profiles use `%APPDATA%\BuckshotVR-QA-xr-<suite>`. They can be removed after testing.

`--rendered` runs Vulkan in an off-screen window. Unattended tests use the dummy audio driver to keep the computer quiet. The engine can still measure its own bus levels. Interactive desktop play and recording use their normal outputs. The multiplayer suite can save native-content and screen-placement images with `--capture-dir <folder>`; keep that folder outside the source repository. Its preview uses an ordinary camera, not a real headset. The suite creates a local player instance without joining a lobby, so it does not prove online multiplayer compatibility.

The hands suite checks selection and rearming with either hand, a full two-controller turn, movement after confirmation, release, cancellation, passing, timed item selection, placement and the original dispatcher. It checks both pack hands, partial dial turns, interrupted gestures, native inventory counts and restoration of every preview. It also checks the item card with hints enabled and disabled. Review checks the picker and scene resets. Journey drives Start, both doors, the waiver, the name KAMIL and the first table turn. Use a headset for the final stereo and comfort pass.

## Two-eye rendering without a headset

```powershell
$eyes = Join-Path $env:TEMP ("Buckshot-eyes-" + [guid]::NewGuid())
python tests/retail.py $game --suite stereo --capture-dir $eyes
python tests/retail.py $game --suite stereo --win first --capture-dir (Join-Path $eyes first)
python tests/retail.py $game --suite stereo --win repeat --capture-dir (Join-Path $eyes repeat)
```

This runs the installed game in an isolated offline copy. A test-only [XRInterfaceExtension](https://docs.godotengine.org/en/4.1/classes/class_xrinterfaceextension.html) supplies simulated head and hand poses, 64 mm eye spacing, two 640Ã—640 views and a 90Â° vertical field of view. Godot's Forward+ renderer draws both array layers. The test reads them with [RenderingDevice.texture_get_data](https://docs.godotengine.org/en/4.1/classes/class_renderingdevice.html#class-renderingdevice-method-texture-get-data), checks exposure and differences between eyes, and optionally writes paired PNGs. The real mod runs its normal update and physics callbacks. No driver, OpenXR runtime or Windows display setting is changed.

The two `--win` passes isolate the cash case, car, score and return to the real title. They set up the unlock marker only in the dedicated offline stereo profile. The first uses the comfort cut and waits for the unlock. The repeat uses the moving pan. Each holds Continue across the change, checks the old viewport has been released, opens VR Options, and starts another run through the first interactive door prompt. These are regression checks for a reported headset crash. The original crash was not reproduced in simulation.

The standard suite covers a grip, VR Options, pause and resume, blackout and revival, the pack gesture and smoke, the Dealer burst, the direct car preset, the full briefcase sequence, the payout margin, lobby centering and audio, simulated controller input to a lobby popup, and the native match menu with a local offline player. It also checks that haptic requests reach the XR interface. It cannot certify lens distortion, compositor latency, hand alignment, comfort, physical vibration or sound routed to a headset. Inspect each image pair alongside the test output. Keep all captures private and outside Git.

After a test run, check both the success marker and the process exit code. The Steam export can report a missing `mods-unpacked` directory during ZIP discovery and resource warnings at process shutdown. Those messages also occurred in 1.2.0. Treat a premature process exit, a script or shader error, an absent check or a stale scene as a separate failure, even if a previous run succeeded.

## Debug VR Mod

Players can use the [standalone debug installer](debug.md). The following instructions build the same scenarios from source.

This optional developer tool uses a separate offline game copy and save directory. It requires the owner's Steam game. The installer refuses a shared profile or a live Steam configuration. No staging code or review launcher ships in the player ZIP.

```powershell
python tests/install_review.py $game --desktop-test
```

Add `--loader-zip <archive>` for the pinned offline loader. The script validates the installed copy headlessly before changing its launchers. `--desktop-test` also renders the scenarios and exercises keyboard selection, next and replay. In `%LOCALAPPDATA%\BuckshotRouletteVR-Review` run **Start Debug VR Mod.cmd** for OpenXR or **Start Debug Desktop.cmd** without a headset. This tool uses `%APPDATA%\BuckshotVR-Private-Review-XR` and can be removed separately. Keep every generated game copy and capture outside the repository.

- Full and hints start enabled. The picker opens over a stocked table. Choose **Try an item** for any of the nine items, **Table moments** for decisions, cuffs, impacts or placement, and **Story scenes** for traversal, signing, endings, choices and the offline lobby. There are 24 stops including the stocked table.
- **Right-stick click** opens the picker. **X** advances and **Y** repeats the current stop. With an Index profile these are the two left face buttons. Release between presses. In the lobby the right stick centers the screen and left Menu returns to the picker. After Continue in **Car and score**, the actual title retains VR Options. Click the right stick there to return to the stocked table and picker.
- Desktop controls use the mouse to point, **F** to select, **G** to grip, **Tab** to use the left hand, **Z/X** for reach, **T** to roll and the arrow keys to look. **WASD** walks and **Q/E** turn. **R** opens the picker, **N/B** advance or replay, **P** pauses and **F10** exits.
- Confirm unused previews go back, accepted actions happen exactly once, and switching scenes during a native animation removes every mask, prompt and temporary change to lighting. Test changing between Full and Pointer while holding an item.
- Staged demonstrations can bypass progression in that private profile. Check full story progression separately in the untouched player build.

## Loading measurements

Use one rendered run at a time. `--cold` creates a fresh disposable user profile. It does not erase any existing driver or game cache. `--prepare` runs the shipping desktop graphics pass before the test.

```powershell
python tests/retail.py $game --suite loading --cold
python tests/retail.py $game --suite loading --cold --prepare
python tests/retail.py $game --suite loading --rendered
python tests/retail.py $game --suite lobby-load --cold --prepare
```

Example single runs on one RTX 4070 Ti, Windows, Steam 2.2.0.6, Forward+ at 960Ã—540 with stereo shader variants and simulated tracking. These are elapsed desktop frame gaps, with no OpenXR compositor or headset attached. The post-entry window starts after three entry frames and samples about 133 frames.

| Start into the bathroom | Worst pre-entry frame | Worst frame overall | Worst sampled post-entry frame |
|---|---:|---:|---:|
| Fresh profile | 903 ms | 903 ms | 10.9 ms |
| Fresh profile after graphics preparation | 53 ms | 394 ms | 9.3 ms |
| Previously used profile | 59 ms | 287 ms | 9.1 ms |

In the prepared run the scene resource became ready after 3.43 s. 392 of 392 sampled loading frames reflected changed simulated hand poses. This measures progress on frames the game produced. **Scene attachment still blocked a frame for 394 ms** under the cover. Graphics preparation takes extra time outside play, about 8â€“11 s on this PC. In a separate prepared story run, the slowest frame was 274 ms at the covered change, then 11.8 ms from the bathroom through the first turn. Another run without that preparation reached 1.48 s during Start. These individual samples do not predict headset frame rates. Timings depend on the driver, hardware, cache and background activity. Look for `[TableVR] frame gap` in a headset log and compare the same transition on both cold and warm runs.

## Desktop and capture

Run these commands from the checkout using the same `$game` as above. No headset, real lobby or changes to the Steam folder are required.

```powershell
python tests/retail.py $game --suite heaven
python tests/retail.py $game --suite exit
python tests/retail.py $game --suite desktop --smoke
python tests/retail.py $game --suite desktop
```

Use the mouse to point, F to click, G for grip, Z/X to retract or extend, WASD to walk, arrows to look, Q/E to turn, P for pause and F10 to exit. Smoke mode checks the live menu ray and current camera, then exits. The interactive test emulates the right hand. Scripted takes can drive both independently.

For a private preview choose a new empty directory outside the checkout. The capture uses Godot movie mode for the game mix and a separate 1920Ã—1080 camera for the frame sequence. Keep all output, including the session AVI, outside version control and release packages.

```powershell
python -m pip install imageio-ffmpeg numpy
$take = Join-Path $env:TEMP ("Buckshot-take-" + [guid]::NewGuid())
python tests/retail.py $game --suite showcase --capture-dir $take
python tools/showcase.py $take "$take/edits"
```

For insert shots, set the environment variable `BUCKSHOT_VR_FILM_ITEMS` to `1` for all three gestures or `pack` for the two-hand close-up. Use a fresh capture folder and unset the variable for the story recording.

The edit uses real game footage with scripted poses and staged moments. Audio comes from the same run. During silent scene resets the edit carries the heartbeat and music across cuts and reuses an in-game impact sound. To add a take, call `start` with a unique name in `tests/retail_showcase.gd`, use `await take(...)` per frame, verify the expected native state, then add a source range to `CUT` or `QUICK` in `tools/showcase.py`. The stop frame is exclusive. Review timing and framing after changing a take.

## Headset acceptance

1. Choose Full in VR Options on the title screen. Back out and check the new entry in Options and the left Menu shortcut. Use Start. Verify that the chosen play style carried through.
2. Move the head and each controller independently. Lose and restore runtime focus while holding a trigger. A fresh squeeze must be required.
3. Walk through both doors and enter the room. Verify the glide and seated reach. Ordinary item/shotgun camera sockets should keep the desk base steady.
4. Poke waiver keys with a closed grip and extended index. Resting on a key must produce one letter. Test pointer fallback.
5. Use an item, pick up the shotgun and select both targets across eligible turns. Test a blank and a live round.
6. Check readable dialogue, Dealer grading, hover/action haptics, hit effects, blackout and revival heartbeat. Live recoil must occur on the actual discharge; blanks, shell handling and item actions should feel distinct. Focus/tracking loss must cancel delayed pulses.
7. Let the dealer use cuffs. Head tracking must continue through restraint and release.
8. Follow the motor and tray through delivery. Touch the two visible case clasps with bare index gestures. Confirm the automatic lid, pan, car scale, stable seat, payout, physical leaning, fresh-trigger continuation and first-win unlock. Reach the real title, release the trigger, open VR Options and start another game. Repeat with an already unlocked save.
9. Open pause with left Menu, change volume, resume and return to the title. Check the runtime-specific fallback where applicable.
10. Open Multiplayer. Verify a fixed readable screen, native UI clicks and return to the immersive title. With a second player, test host and client roles, native free look, the non-pausing match menu, disconnect and a full match. Record these separately from the single-player result.
11. Recenter after leaning, change height and reach, then relaunch and verify persistence. Check one snap per neutral return. Test fades at entry, victory and final defeat.
12. Compare separate impact and interaction previews, including zero. Type with each hand, check direct waiver and dispenser use, then disable touch. Try both latches from your normal seated position.
13. Check the hall lighting, absence of floating white particles, text and optional pointer assistance. Check Retry and Exit with fresh triggers after the door transition.
14. In Full, grip from both sides, release before confirmation, exchange a can, use each gesture, choose a target and draw into a free square. Pause or drop tracking mid-preview. Restore and check no extra action occurred. Compare with Pointer.
15. Trigger one cuff rattle, keep the hands still, then return and tug again. Check both case latches together and separately. Verify timed countdown, pills and Double or Nothing with touch and pointer.
16. Start with head position offset, enter the lobby, listen for music and button sounds, then recenter with right-stick click. Check for an unobstructed image and toggle the glow. Return to title twice.
17. Compare a first transition with a subsequent start, inspect frame-gap logs and note whether hands are visible and responsive before and after the cover.
18. Point at two different items and partly squeeze one grip. Expect one native name, description and instruction for that hand. Change text size, switch to Pointer and check description-only mode.
19. In Full, test YOU with either hand leading, release the support grip, and move both controllers after confirmation. The choice should stay legible and the displayed prop stay steady until the native response. Verify hand tracking resumes afterward.
20. Draw one cigarette with the free grip. Release before use, then retry with the other hand. Check the lid, finger placement, ember, smoke and lighter cue. Twist the inverter with both wrists together, then twist just the dial. Check the detents, cancel, then complete a single use.

Record the headset, runtime and controller profile with results. Automated tests establish engine behavior. They do not certify comfort, stereo rendering or haptic strength on untested hardware.
