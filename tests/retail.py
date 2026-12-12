"""Run a suite on a disposable, offline copy of the owner's installed game."""

import argparse
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import zipfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from build import MOD, build_release

SUITES = {
    "stereo": ("retail_stereo.gd", "STEREO_QA"),
    "journey": ("retail_journey.gd", "JOURNEY_QA"),
    "review": ("retail_review.gd", "REVIEW_QA"),
    "hands": ("retail_hands.gd", "HANDS_QA"),
    "lobby-load": ("retail_loading.gd", "LOAD_QA"),
    "loading": ("retail_loading.gd", "LOAD_QA"),
    "showcase": ("retail_showcase.gd", "SHOW_QA"),
    "desktop": ("retail_showcase.gd", "DESKTOP_QA"),
    "heaven": ("retail_heaven.gd", "HEAVEN_QA"),
    "exit": ("retail_heaven.gd", "HEAVEN_QA"),
    "walk": ("retail_walk.gd", "WALK_QA"),
    "dealer": ("retail_dealer.gd", "DEALER_QA"),
    "player": ("retail_player_impact.gd", "PLAYER_QA"),
    "feedback": ("retail_feedback.gd", "FEEDBACK_QA"),
    "presentation": ("retail_presentation.gd", "UI_QA"),
    "heartbeat": ("retail_heartbeat.gd", "HEART_QA"),
    "ending": ("retail_finale.gd", "FINALE_QA"),
    "pause": ("retail_pause.gd", "PAUSE_QA"),
    "near": ("retail_near.gd", "NEAR_QA"),
    "multiplayer": ("retail_screen.gd", "SCREEN_QA"),
}


def prepare_offline(stage, suite, *, review=False, cold_id=None, prepare=False):
    """Apply local-only overlays to a clean disposable installer output."""
    if review and suite != "review":
        raise ValueError("Only Debug VR Mod can use the private profile.")
    script = SUITES[suite][0]
    profile = "BuckshotVR-Private-Review-XR" if review else f"BuckshotVR-QA-xr-{suite}"
    if cold_id:
        if review or not cold_id.replace("_", "").isalnum():
            raise ValueError("Invalid disposable renderer profile.")
        profile = f"BuckshotVR-QA-cold-{cold_id}-{suite}"
    stage = stage.resolve()
    if not (stage / "mods" / f"{MOD}.zip").is_file() or (stage / "tests").exists():
        raise ValueError("A fresh mod install is required.")
    config = stage / "override.cfg"
    settings = config.read_text(encoding="utf-8").replace(
        'config/custom_user_dir_name="BuckshotRouletteVR"',
        f'config/custom_user_dir_name="{profile}"')
    # Use the same stereo shaders as the real launcher, without opening
    # a headset session in the desktop and automated tests.
    settings = settings.replace(
        '[autoload]', '[autoload]\nGlobalSteam="*res://tests/offline_steam.gd"')
    checks = (f'config/custom_user_dir_name="{profile}"', "offline_steam.gd",
              "shaders/enabled=true", "openxr/enabled=false")
    if not all(token in settings for token in checks):
        raise RuntimeError("The offline QA overrides could not be applied.")
    config.write_text(settings, encoding="utf-8")
    # Autoloads resolve before the mod loader mounts ZIPs. Run the
    # optional shader pass before installing any QA scene entry point.
    (stage / "tests").mkdir()
    (stage / "tests/offline_steam.gd").write_bytes((ROOT / "tests/offline_steam.gd").read_bytes())
    if prepare:
        prepare_graphics(stage)
    manifest = json.loads((ROOT / "mods-unpacked" / MOD / "manifest.json").read_text())
    manifest.update(namespace="Local", name="RetailQA", dependencies=[MOD])
    with zipfile.ZipFile(stage / "mods/Local-RetailQA.zip", "w") as probe:
        probe.writestr("mods-unpacked/Local-RetailQA/manifest.json", json.dumps(manifest))
        probe.write(ROOT / "tests" / script, "mods-unpacked/Local-RetailQA/mod_main.gd")
        if suite in ("hands", "review", "stereo", "desktop", "showcase"):
            probe.write(ROOT / "tests/review_table.gd", "mods-unpacked/Local-RetailQA/review_table.gd")
        if suite == "review":
            for name in ("review_card.gd", "review_desktop.gd"):
                probe.write(ROOT / "tests" / name, f"mods-unpacked/Local-RetailQA/{name}")
    return profile


def automation_flags(rendered):
    # Keep unattended QA runs off the play surface. Desktop Review and
    # interactive recording keep their normal launch options.
    return ["--position", "-16000,-16000", "--audio-driver", "Dummy"] if rendered else []


def prepare_graphics(stage):
    start = time.monotonic()
    proc = subprocess.run(
        [str(stage / "Buckshot Roulette.exe"), "--xr-mode", "default",
         "--rendering-method", "forward_plus", "--windowed", "--resolution", "512x256",
         "--max-fps", "60", *automation_flags(True), "--script", "res://prepare_graphics.gd"],
        cwd=stage, capture_output=True, timeout=180, creationflags=subprocess.CREATE_NO_WINDOW,
    )
    log = (proc.stdout + proc.stderr).decode("utf-8", errors="replace")
    if (proc.returncode or "[TableVR] desktop graphics preparation complete" not in log
            or "SCRIPT ERROR:" in log or "SHADER ERROR:" in log or "rig attached" in log):
        raise RuntimeError(f"Graphics preparation failed, exit code {proc.returncode}.\n{log[-1000:]}")
    print(f"Graphics ready in {time.monotonic() - start:.2f} s")


def install_copy(game, loader, scratch, destination):
    """Run the same installer as players, without altering a desktop shortcut."""
    release = scratch / "release"
    with zipfile.ZipFile(scratch / "dist/Buckshot-Roulette-VR.zip") as package:
        package.extractall(release)
    command = ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass",
               "-File", str(release / "Install.ps1"), "-GamePath", str(game),
               "-Destination", str(destination), "-NoShortcut"]
    if loader:
        command.extend(["-LoaderArchive", str(loader.resolve())])
    # Match Install.cmd's Windows PowerShell environment even when this
    # Python process was launched from PowerShell 7.
    environment = {key: value for key, value in os.environ.items() if key.upper() != "PSMODULEPATH"}
    installed = subprocess.run(command, capture_output=True, timeout=150, env=environment,
                               creationflags=subprocess.CREATE_NO_WINDOW)
    if installed.returncode:
        print(installed.stdout.decode(errors="replace"))
        print(installed.stderr.decode(errors="replace"))
        raise RuntimeError("Installer failed.")
    version = (ROOT / "VERSION").read_text().strip()
    return destination / "versions" / version


def run(game, loader, suite, rendered=False, capture_dir=None, smoke=False, renderer="forward_plus",
        cold=False, prepare=False, win=None):
    if os.name != "nt":
        raise SystemExit("Local retail testing requires Windows.")
    if cold and suite not in ("loading", "lobby-load", "journey", "hands", "multiplayer"):
        raise ValueError("Cold renderer profiles are for the performance suites.")
    if win and (suite != "stereo" or win not in ("first", "repeat")):
        raise ValueError("--win first/repeat requires --suite stereo.")
    if suite == "stereo" and renderer != "forward_plus":
        raise ValueError("The two-eye Vulkan suite requires Forward+.")
    if prepare and renderer != "forward_plus":
        raise ValueError("The graphics preparation pass uses Forward+.")
    marker = SUITES[suite][1]
    interactive = suite == "desktop"
    if smoke and not interactive:
        raise ValueError("--smoke requires --suite desktop.")
    if suite == "showcase" and not capture_dir:
        raise ValueError("Supply --capture-dir outside the checkout for the showcase.")
    rendered = rendered or cold or prepare or interactive or suite in ("showcase", "stereo")
    if capture_dir:
        capture_dir = capture_dir.resolve()
        if capture_dir == ROOT or ROOT in capture_dir.parents:
            raise ValueError("Keep retail screenshots outside the source repository.")
        capture_dir.mkdir(parents=True, exist_ok=True)
        if suite == "showcase" and any(capture_dir.iterdir()):
            raise ValueError("Choose an empty directory for a fresh recording.")
    with tempfile.TemporaryDirectory(prefix=f"BuckshotVR-{suite}-") as scratch:
        scratch = Path(scratch)
        build_release(scratch / "dist")
        stage = install_copy(game, loader, scratch, scratch / "installed")
        # A fresh user directory isolates renderer caches and leaves all
        # previous data untouched. No system cache is reset or removed.
        cold_id = scratch.name.rsplit("-", 1)[-1] if cold else None
        profile = prepare_offline(stage, suite, cold_id=cold_id, prepare=prepare)
        command = [str(stage / "Buckshot Roulette.exe"), "--xr-mode", "default"]
        if rendered:
            command.extend(["--rendering-method", renderer, "--windowed", "--resolution", "960x540"])
        else:
            command.append("--headless")
        if suite == "showcase":
            command.extend(["--position", "-16000,-16000"])
        elif not interactive or smoke:
            command.extend(automation_flags(rendered))
        if suite in ("loading", "lobby-load"):
            command.extend(["--max-fps", "90", "--disable-vsync"])
        elif suite == "heartbeat" or interactive:
            command.extend(["--max-fps", "120"])
        else:
            command.extend(["--fixed-fps", "30" if suite == "showcase" else "90"])
        if suite == "showcase":
            command.extend(["--write-movie", str(capture_dir / "session.avi"), "--disable-vsync"])
        longer = suite in ("hands", "review", "journey", "stereo")
        if not interactive:
            command.extend(["--quit-after", "24000" if longer else "9000"])
        timeout = 600 if suite == "showcase" else (480 if longer and rendered else 240 if longer else 130)
        proc = subprocess.run(
            command + ["--", "--buckshot-vr"], cwd=stage,
            capture_output=True, timeout=None if interactive and not smoke else timeout,
            creationflags=0 if interactive and not smoke else subprocess.CREATE_NO_WINDOW,
            env={**os.environ, "BUCKSHOT_VR_QA_WIN": win or "",
                 "BUCKSHOT_VR_QA_CAPTURE_DIR": str(capture_dir) if capture_dir else "",
                 "BUCKSHOT_VR_QA_SUITE": suite, "BUCKSHOT_VR_QA_SMOKE": "1" if smoke else ""},
        )
        log = (proc.stdout + proc.stderr).decode("utf-8", errors="replace")
        if capture_dir:
            (capture_dir / "retail.log").write_text(log.replace("\r\n", "\n"), encoding="utf-8")
        if interactive and not smoke and "DESKTOP_QA ready" in log and proc.returncode == 0:
            log += "\nDESKTOP_QA failures=0"
        for line in log.splitlines():
            if line.startswith((marker + " ", "SCRIPT ERROR:", "SHADER ERROR:")):
                print(line)
        passed = proc.returncode == 0 and marker + " failures=0" in log and "SCRIPT ERROR:" not in log and "SHADER ERROR:" not in log
        if not passed:
            print("FAIL game exit code", proc.returncode)
            trace = Path(os.environ["APPDATA"]) / profile / "screen-progress.txt"
            if suite == "multiplayer" and trace.exists():
                print(trace.read_text(encoding="utf-8"))
        if not passed and suite in ("hands", "review", "stereo"):
            step = Path(os.environ["APPDATA"]) / profile / "scene-step.txt"
            if step.exists():
                print("FAIL stage", step.read_text(encoding="utf-8").strip())
        if not passed and "SCRIPT ERROR:" in log:
            print(log[log.index("SCRIPT ERROR:"):][:800])
        if not passed and marker not in log:
            print(log[-4000:])
        return passed


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("game_dir", type=Path)
    parser.add_argument("--loader-zip", type=Path)
    parser.add_argument("--suite", choices=SUITES, default="walk")
    parser.add_argument("--rendered", action="store_true", help="Run Vulkan off screen for automated tests.")
    parser.add_argument("--win", choices=("first", "repeat"),
                        help="Test the car-to-title transition and another Start in the stereo suite.")
    parser.add_argument("--renderer", choices=("forward_plus", "mobile"), default="forward_plus",
                        help="Match the VR renderer by default. Mobile supports faster comparison runs.")
    parser.add_argument("--cold", action="store_true", help="Use a new private Vulkan cache for one timing run.")
    parser.add_argument("--prepare", action="store_true", help="Run the shipped graphics preparation before the suite.")
    parser.add_argument("--capture-dir", type=Path, help="Optional retail screenshots outside this repository.")
    parser.add_argument("--smoke", action="store_true", help="Check desktop tracking and quit automatically.")
    args = parser.parse_args()
    succeeded = run(args.game_dir, args.loader_zip, args.suite, args.rendered, args.capture_dir,
                    args.smoke, args.renderer, args.cold, args.prepare, args.win)
    sys.exit(0 if succeeded else 1)
