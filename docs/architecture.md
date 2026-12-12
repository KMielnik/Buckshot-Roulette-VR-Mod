# Architecture

## Entry and ownership

BRMLNeo mounts `mods-unpacked/TableVR-Bootstrap/` and creates `mod_main.gd`. The adapter activates only with `--buckshot-vr` and the expected engine/game version. The desktop executable initializes OpenXR through `--xr-mode on`.

On a supported scene, the mod attaches an `XROrigin3D` with an `XRCamera3D` and independent `XRController3D` nodes for aim and grip. It calibrates the head once tracking is ready. Session focus, stopping and recenter events cancel pending input or reset the anchor.

The original game retains shell order, inventory, damage, turn decisions, animations and saving. The VR layer owns camera placement, input translation and stereo presentation.

## Modules

| Module | Responsibility |
|---|---|
| mod_main.gd / rig.tscn | Scene and OpenXR lifecycle, calibration, adapter ownership |
| view_station.gd / walk_area.gd | Walking within runtime room geometry, proximity kicks, desk glide and a stable table anchor |
| hand.gd / glove.gd / retail_hand.gd | Independent aim/grip poses, trigger rearming, runtime player meshes and index alignment |
| world_pointer.gd | First-hit physics query, retail hover and guarded interaction dispatch |
| near_input.gd | Swept index contacts on both hands, grip actions and small-target assistance |
| full_input.gd / held_prop.gd | Optional grip actions, reversible previews, passing and grid placement |
| gesture_rules.gd / gesture_guide.gd / gesture_handoff.gd | Motion tests in metres, prompts, and transfer back to authored animation |
| decision_pose.gd | Two-controller orientation and the bounded display pose after an accepted choice |
| pack_action.gd | Optional two-hand draw, fingertip pose, release and smoke timed from the native clip |
| print_panel.gd / item_card.gd / choice_card.gd | Shared fonts, single localized hover card and printed choice layouts |
| choice_panel.gd | Stereo choice surfaces bound to the original prompts and permission gates |
| room_loader.gd / first_frame.gd | Transition-time resource requests and small first-draw samples under cover |
| preferences.gd / comfort.gd | Bounded local preferences and a stereo transition cover |
| afterlife.gd | Door, level head anchor, translated native choices and fresh-trigger gate |
| table_air.gd | One local multimesh in the pool of table light with its own random generator |
| menu_panel.gd / pause_menu.gd / pause_card.gd | Stereo title, VR Options entry points and the shared settings panel |
| table_text.gd | Localized dealer dialogue and the timed item countdown |
| cuffs.gd | Visible wrists held against the retail rail through the cuff animation |
| dealer_impact.gd / player_impact.gd | Stereo hit effects, blackout, revival and heartbeat observation |
| haptics.gd / action_feedback.gd | Prioritized pulses and bounded patterns driven by native shot, shell and item events |
| screen_mode.gd | Multiplayer compatibility screen, native canvas, mouse projection and menu/free-look actions |
| menu_bullets.gd / retail_grade.gd | Continuous casing waterfall and stereo color grading |
| finale.gd | Case motor travel and lid, authored winning camera, car scale, native payout and unlock UI |

## Interaction contract

A trigger edge records the scene-owned pointer pose and its tracking-source revision. The physics tick performs a fresh ray query, supplies the result to the original camera interaction field and asks the original manager to resolve the branch. It rechecks tracking, cursor visibility and branch permission before calling `MainInteractionEvent`.

Fingertip and grip actions submit hits through that same dispatcher. A fingertip must leave a key before another poke. One path owns an input tick, so a poke and a simultaneous trigger cannot produce two letters. Two different hands may each open a different enabled clasp on the same tick. Direct contact tests the visible clasp first, with a swept fingertip or palm, then rechecks the actual game collider. A static hand after tracking recovery and a discontinuous movement cannot count as contact.

Pointer remains the default. In Full mode an eligible side-grip edge first checks nearby geometry, then tries the pointing ray. A held preview uses pooled mesh instances referencing the loaded scene. The original interaction body stays in place. Render masks are restored by instance ID, even when the game has already deleted the source. Controller poses refresh during rendering. Eligibility, contact, gesture progress and dispatch run on physics ticks.

A preview can return to the table, pass to another hand or commit once. Short dwell times and fresh edges distinguish intentional motion from jitter. The decision path rechecks the game's second collider after the initial action, then falls back to native pointer selection if it times out. A draw immediately invokes the native dispenser because the game chooses the item. Missing a free cell during placement restores standard square selection. The game owns every inventory change, turn and outcome.

The two-controller decision frame transports the previous orientation through the turn. Overlapping controllers hold the last stable orientation. The YOU label uses a seated reference independent of head pitch. A label must settle before a new trigger edge can confirm it. Capture the displayed pose at that edge and keep the selection stable through the native response, allowing up to 16 mm and 2° of visual movement. Only the glove meshes receive the temporary offset. Body and head tracking stay live. Release on an observed game cue, cancellation or bounded timeout.

A cigarette preview uses the installed carton, lid and loose mesh. A fresh second grip near the opened pack draws one to the gap between the index and middle fingers. Before use, releasing the drawing grip drops the preview. After acceptance, the native clip supplies time, audio and effects. The adapter temporarily masks duplicate props, places the glowing tip and a private copy of the smoke at the moving prop, and restores every mask on exit. For the inverter, measure the twist of the second hand relative to the first, reset after tracking jumps, and blend into the game dial at the angle the player reached. Both actions still support single-controller input.

The gesture design takes cues from [Meta's grab guidance](https://developers.meta.com/vr/design/grab_bp/) and the [interaction design in PrathamesR's mod](https://github.com/PrathamesR/buckshot-roulette-vr/blob/main/ARCHITECTURE.md). Contact-first selection, authored grip poses and distance pickup help seated play. This implementation keeps inventory changes and outcomes in the game's dispatcher.

The item guide reads the selected branch's own indicator, even when the other pointer is over a different item. Its one viewport redraws only when the localized caption, description, prompt or state changes. Pointer uses the same card with the gesture line omitted. The progress bar is separate geometry. Choice labels and hit areas share the same dimensions.

Focus loss, controller loss, pause and detach clear pending presses. Menu input is routed to the game's actual controls. An extra row under both the main and Options screens opens the same settings card used at the table. The title keeps running behind that panel. It cannot issue in-game pause actions. The pause panel captures input and saves/restores both tree pause state and `Engine.time_scale` because some retail timers process while the tree is paused.

## Camera and presentation

The intro derives walkable floors, door placement and kick timings from the installed scene. Entry into the room produces a short glide to a seat 2 cm below and 13 cm behind the original home socket. At the table, ordinary camera socket changes leave the VR base steady while physical head movement continues.

The case adapter gives the motor a scene-local animation library before delivery. Only the last position key of the delivery clip changes. Its original timing brings motor, tray, lid, cash and both collider branches to a target depth of 43 cm from the calibrated seat. Live detach restores the stock library, playback position and transform. The pan inherits the same offset until the car cut. Comfort mode keeps the seat still and covers that cut instead.

The cash-case pan normally takes camera ownership. The mod follows the authored transition, then reads the first position and rotation keys of the car clip as a fixed anchor for both the rig and the score panel. The animation name can change a frame before the camera moves. Sampling the live camera on that frame can leave the headset at the desk. The native looping shake continues only on the desktop camera. The car uses different geometry units, so the covered cut changes units per metre and the tracking/hand offsets by the measured 0.1335 ratio. The same case has consistent physical width before and after the cut.

Original score labels, the continue prompt and the first-win unlock label share a filtered canvas viewport. A glyph outline keeps the score readable over the car. The payout scales about its left edge so the first letters remain on the panel. Detach restores the original anchor and position. Once the return fade reaches black, the adapter retires the score canvas and releases its shared 2D world while the scene is still alive. The first-win message alone can temporarily reopen that viewport. A held Continue cannot press another button on the title. Both routes rely on the game's own scene change.

The Dealer burst uses two short-lived, depth-tested MultiMesh draws for irregular streaks and a fading cloud. They share the head position measured before recoil and a private visual seed. No screen-aligned splat or gameplay random number is required.

Screen overlays and player flashes use stereo-safe presentation. Dealer shading uses a one-dimensional lookup matching the enabled retail posterization settings. Hand meshes, materials, animations and text are read from the local game.

## Feedback

`action_feedback.gd` observes the local muzzle animation, player shell ejection and selected native sound players. It does not guess damage from a click. The original aiming clip can finish before the gun fires, so shooter ownership uses the assigned animation. A player hit owns both motors and suppresses simultaneous self-shot recoil.

Audio onsets are consumed while unfocused and must be recent. Recoil, impact, door, saw and other short patterns use real-time deadlines. Focus loss clears queued beats; missing tracking discards that hand's pending beats. Higher-priority feedback suppresses incidental ticks. The existing revival audio clock still supplies the heartbeat timing.

An uncommitted item uses the original pickup and return sounds at reduced gain on the game pickup bus. A successful return pulses the releasing hand at the end of the ease. Accepted actions use the game's own audio. Markers follow the animation clock where a sound starts well before its audible impact. The cuff reminder runs only the verified visual and audio clip after a 7.5 cm tracking-space excursion. Moving back within 3.5 cm rearms it. Seat adjustment cannot trigger the clip.

## Loading and first use

The transition hooks observe the title, retry and lobby start paths. The loader spends up to 780 ms starting small groups of up to ten direct dependencies. It drains those requests before requesting the full scene. It polls [Godot 4.1 threaded loading](https://docs.godotengine.org/en/4.1/tutorials/io/background_loading.html) and retains the result until the owning scene changes. The original game still switches scenes. If prefetch falls behind or fails, the original synchronous path remains available. Shutdown drains outstanding work.

The optional `installer/prepare_graphics.gd` runs as a desktop SceneTree with XR shader variants enabled. It loads scene resources without instantiating gameplay and draws representative materials. Godot writes its own local cache. No cache or game resources ship in the mod. This reduces compilation during play. Scene attachment and driver work can still interrupt tracking updates under the fade. See [measurements and limitations](testing.md#loading-measurements).

## Multiplayer presentation

`screen_mode.gd` shares the native 2D/3D worlds with a capture viewport and follows the currently selected native camera. The headset sees only the fixed screen and VR geometry on a separate render layer. The capture excludes that layer to avoid feedback. The original multiplayer mouse ray is suspended and replaced with the capture camera's projection; native hover resolution and interaction permissions remain in charge. Left Menu sends the game's own exit-menu action, without freezing network simulation.

The screen centers on the first tracked head pose and on right-stick click. The capture viewport owns the 2D listener while the screen is active. The original listener setting is restored on exit. A low-resolution border samples the latest capture and extends its edge colours. The installed lobby filter receives a small in-memory sampler compatibility change for stereo shaders. Leave the game file on disk unchanged.

The implementation uses the pinned [Godot 4.1 SubViewport](https://docs.godotengine.org/en/4.1/classes/class_subviewport.html) and [Camera3D](https://docs.godotengine.org/en/4.1/classes/class_camera3d.html) APIs. See [multiplayer limitations and the immersive adapter plan](multiplayer.md).

## Cleanup

A live session stop restores the desktop camera, root canvas mask, material and render layers, title layout, mouse polling, previous world scale and simulation clock. An outgoing scene calls the same cleanup through the last-added rig's exit signal, skipping GUI mutations that could enqueue a redraw for a departing Control. Release shared 2D worlds while each viewport is still in the tree so the next audio update sees only live listeners. Each adapter disconnects its observers and releases the resources it owns.

## Packaging

`tools/build.py` maintains exact runtime and installer allowlists and stable ZIP timestamps. The installer downloads the hash-pinned BRMLNeo archive, checks the owner's executable and DLL, prepares a new version directory and publishes the launcher after validation. Every version uses the same dedicated save profile.

The public ZIP contains the installer, optional graphics preparation script, release manifest, mod ZIP, install guide and notices. Developer fixtures, test setup code and the game remain outside that archive.
