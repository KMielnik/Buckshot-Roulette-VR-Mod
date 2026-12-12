# Multiplayer status and next steps

Since 1.0.3, the mod has included an experimental fixed virtual screen for the existing multiplayer game. This prevents the previous black-screen transition, supports original UI clicks and projects controller input into the active player's native view. It is not an immersive multiplayer implementation.

## What was verified

The local Steam 2.2.0.6 scripts and runtime have a separate multiplayer scene family: lobby, buffer and main match. The old bootstrap only recognized the single-player menu and main scene, so it detached the XR rig on entering the lobby.

Multiplayer spawns a separate player instance with its own camera, interaction manager, inventory, permissions, death effects and UI. Input is routed through native requests and host verification. A single-player adapter cannot safely be attached to those objects without handling their lifecycle and permission gates.

The compatibility screen keeps those systems intact. Tests run on an offline disposable installation and cover the native lobby popup, scene transitions, local player camera selection, projected mouse ray, permission preservation, non-pausing match menu and return to the immersive title. Vulkan rendering checks inspect the captured native canvas. No public lobby is created by tests.

Earlier headset play confirmed the original screen worked but exposed centering and audio problems. The revised screen still needs a headset check. A real host/client match, reconnection, full-round progression, Steam overlay invites and multiplayer-specific item combinations remain unverified. Normal desktop players should not need this mod because it changes local presentation and input only; that compatibility remains an inference until a two-player test succeeds. It sends no tracked-hand data to other players.

## Controls

- Click the right stick to center the screen again. Set **Pause → Options → Display → Screen glow** during single player to change the light around it.
- Aim the right controller and pull its trigger to click the screen.
- Left Menu opens the native match player/disconnect menu. Index bindings can use left-stick click. Network simulation keeps running.
- Hold right grip and move the pointer for native free look when the game permits it.
- Steam overlay invitations and clipboard lobby IDs may need the desktop. No VR keyboard is supplied.

## Immersive implementation plan

1. Bind to the active local player after it spawns. Use the native seat socket for a stable XR anchor and track ownership changes, spectators and reconnects.
2. Feed a controller world ray into that player's native hover and interaction path. Preserve major permissions, branch permissions, turn ownership and host-validated requests. Never write inventory, damage or turn state from the adapter.
3. Present local HUD, item descriptions, opponent selection, jammer choices, death/revival and match results in stereo. Keep camera shake off the XR base. Map the native match menu without pausing the tree.
4. Observe local shot/item/revival events for haptics. Keep tracked hands cosmetic and local initially. Remote hand synchronization would be a separate protocol feature.
5. Test a modded host with an ordinary desktop client, then a modded client with an ordinary host. Cover all seat positions, player counts, denied actions, death/spectating, disconnects and a complete match before claiming immersive multiplayer support.

## Screen and audio checks in 1.2

The lobby and match use a fixed plane centered on the first valid head pose. The border samples screen colours and the old text below the picture is gone. The capture's 2D audio listener now uses the native UI resolution. The automated test measures non-silent lobby output and checks that the original listener returns. Windows audio device selection and streaming to a headset still need a real session.

Rapid exits previously caused a reproducible Windows access violation. The old capture viewport remained registered with the shared canvas. Detaching that world before freeing the viewport resolved the crash in repeated local Vulkan and headless tests, including exit through the lobby to the title. Keep this regression in the suite.
