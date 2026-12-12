# Changelog

## 1.2.0 — local candidate

- Keep Pointer as the default. Add optional Full interactions for both hands, nine items, passing, drawing, placement, target choice and reversible previews.
- Add a cuff tug reminder, simultaneous case grips, stereo pill and Double or Nothing choices, timed prompts and more closely timed sound and controller feedback.
- Redesign the pause card with drawn arrows, gesture hints, volume, haptic previews and adjustable 30–180°/s smooth turning. Move the default seat 2 cm lower and 3 cm back.
- Center the multiplayer screen, support recentering and edge glow, restore the lobby audio mix and fix a rapid transition crash.
- Load room resources during transitions. Include optional desktop graphics preparation. Final scene attachment may still hitch.
- Fix a timing-dependent ending that could pin the view to the table. Keep the animated payout in frame. Add a two-eye Vulkan test for the full car transition and the multiplayer screen.
- Add a separate offline scenario picker and desktop controls to the test tools. The player ZIP excludes the test code.
- Pending physical Quest checks and an online two-player test.

## 1.1.0 — local candidate

- Save seat, turning, walk speed, comfort fades, text, touch and separate feedback settings. Add pause recenter and stereo Retry and Exit.
- Bring the cash case to the seated player. Enable both index fingers and optional palm actions, with pointer fallback.
- Add local hallway lighting, optional dust in the table light, a focus cue and optional small-target assistance.
- Add offline desktop controls and a private widescreen capture workflow for contributors.

## 1.0.3 — 2026-11-06

- Hold the winning car seat and payout panel steady while retaining physical head movement and the original case transition.
- Add live recoil, dry fire, shell ejection/loading/racking, distinct item-use cues and cuff release. Strengthen hit and door feedback with short trailing pulses; preserve revival heartbeat timing.
- Observe accepted native animation/audio events. Cancel delayed vibration on focus or tracking loss and discard stale beats.
- Add experimental multiplayer screen mode for the lobby, transition and match scenes, replacing the headset black screen. Preserve the native UI and networking; map the match menu and free look to controllers.
- Add regressions for the real delayed shooting routine, car stability, multiplayer UI/projection/menu routing and restoration. Multiplayer online play and the new feedback still need a physical headset pass.

## 1.0.2 — 2026-11-06

First public release, based on the Quest-tested development build.

- One Windows installer with Steam discovery, game/loader integrity checks, a separate VR installation and desktop shortcut.
- Tracked hands, right-hand pointer, walking, proximity door kicks and smooth turning.
- Stable table view, readable dialogue and item descriptions, restored Dealer grading, hit effects and revival heartbeat haptics.
- Keypad pokes with a closed grip, case latches and visual wrist restraints.
- Automatic case opening, original winning camera, car/payout HUD and first-win unlock message.
- In-game pause with Resume, session volume, Main Menu and Quit.
- Consolidated runtime, release allowlists, CI, contributor guidance and automated regression checks.
