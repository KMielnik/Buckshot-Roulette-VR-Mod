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

The wrapper requires a success marker and rejects script errors. The fixture verifies camera ownership, tracked poses, pointer direction, input rearming, GUI cancellation, turning, scaling and teardown. It uses original geometry and synthetic trackers.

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
```

Use `--loader-zip <archive>` with the pinned BRMLNeo download to avoid fetching it for each suite. Avoid concurrent runs of the same suite because each name owns one QA profile. Profiles use `%APPDATA%\BuckshotVR-QA-<suite>`. They can be removed after testing.

`--rendered` runs the Vulkan renderer in a desktop window. The multiplayer suite can save native-content and screen-placement images with `--capture-dir <folder>`; keep that folder outside the source repository. Its preview uses an ordinary camera, not a real headset. The suite creates a local player instance without joining a lobby, so it does not prove online multiplayer compatibility.

## Desktop and capture

Run these commands from the checkout using the same `$game` as above. No headset, real lobby or changes to the Steam folder are required.

```powershell
python tests/retail.py $game --suite heaven
python tests/retail.py $game --suite exit
python tests/retail.py $game --suite desktop --smoke
python tests/retail.py $game --suite desktop
```

Use the mouse to point, F to click, G for grip, Z/X to retract or extend, WASD to walk, arrows to look, Q/E to turn, P for pause and F10 to exit. Smoke mode checks the live menu ray and current camera, then exits. The interactive test emulates the right hand. Scripted takes can drive both independently.

For a private preview choose a new empty directory outside the checkout. The capture uses Godot movie mode for the game mix and a separate 1920×1080 camera for the frame sequence. Keep all output, including the session AVI, outside version control and release packages.

```powershell
python -m pip install imageio-ffmpeg numpy
$take = Join-Path $env:TEMP ("Buckshot-take-" + [guid]::NewGuid())
python tests/retail.py $game --suite showcase --capture-dir $take
python tools/showcase.py $take "$take/edits"
```

The edit uses real game footage with scripted poses and staged moments. Audio comes from the same run. During silent scene resets the edit carries the heartbeat and music across cuts and reuses an in-game impact sound. To add a take, call `start` with a unique name in `tests/retail_showcase.gd`, use `await take(...)` per frame, verify the expected native state, then add a source range to `CUT` or `QUICK` in `tools/showcase.py`. The stop frame is exclusive. Review timing and framing after changing a take.

## Headset acceptance

1. From a fresh installation, use Options, Back and Start through the right pointer.
2. Move the head and each controller independently. Lose and restore runtime focus while holding a trigger. A fresh squeeze must be required.
3. Walk through both doors and enter the room. Verify the glide and seated reach. Ordinary item/shotgun camera sockets should keep the desk base steady.
4. Poke waiver keys with a closed grip and extended index. Resting on a key must produce one letter. Test pointer fallback.
5. Use an item, pick up the shotgun and select both targets across eligible turns. Test a blank and a live round.
6. Check readable dialogue, Dealer grading, hover/action haptics, hit effects, blackout and revival heartbeat. Live recoil must occur on the actual discharge; blanks, shell handling and item actions should feel distinct. Focus/tracking loss must cancel delayed pulses.
7. Let the dealer use cuffs. Head tracking must continue through restraint and release.
8. Open the two case latches. Confirm the pan, car scale, fixed car seat and payout panel, free physical leaning, fresh-trigger continuation and first-win unlock text.
9. Open pause with left Menu, change volume, resume and return to the title. Check the runtime-specific fallback where applicable.
10. Open Multiplayer. Verify a fixed readable screen, native UI clicks and return to the immersive title. With a second player, test host and client roles, native free look, the non-pausing match menu, disconnect and a full match. Record these separately from the single-player result.

11. Recenter after leaning, change height and reach, then relaunch and verify persistence. Check one snap per neutral return. Test fades at entry, victory and final defeat.
12. Compare separate impact and interaction previews, including zero. Type with each hand, check direct waiver and dispenser use, then disable touch. Try both latches from your normal seated position.
13. Check the hall lighting, table dust, text and optional pointer assistance. Check Retry and Exit with fresh triggers after the door transition.

Record the headset, runtime and controller profile with results. Automated tests establish engine behavior. They do not certify comfort, stereo rendering or haptic strength on untested hardware.
