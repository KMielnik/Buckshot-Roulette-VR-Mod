"""Install the private offline quick picker. Never included in release ZIPs."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile

from retail import MOD, ROOT, automation_flags, build_release, install_copy, prepare_offline


def write_launcher(path, stage, flags):
    relative = stage.relative_to(path.parent)
    lines = [
        "@echo off",
        "setlocal",
        f'cd /d "%~dp0{relative}" || exit /b 1',
        'if not exist "mods\\Local-RetailQA.zip" exit /b 1',
        f'"Buckshot Roulette.exe" {flags}',
        "if errorlevel 1 (",
        "  echo Review did not start or closed unexpectedly.",
        "  echo Connect the headset for PC VR, or use the desktop launcher.",
        r"  echo See %APPDATA%\BuckshotVR-Private-Review-XR\logs\godot.log",
        "  pause",
        ")",
    ]
    content = ("\r\n".join(lines) + "\r\n").encode("ascii")
    path.with_suffix(".tmp").write_bytes(content)
    path.with_suffix(".tmp").replace(path)


def verify(stage, desktop=False, rendered=False):
    flags = (["--windowed", "--resolution", "960x540", "--rendering-method", "forward_plus"]
             if desktop or rendered else ["--headless"])
    result = subprocess.run(
        [str(stage / "Buckshot Roulette.exe"), *flags, *automation_flags(desktop or rendered), "--xr-mode", "default", "--fixed-fps", "90",
         "--quit-after", "24000", "--", "--buckshot-vr",
         "--review-desktop-smoke" if desktop else "--review-check"],
        cwd=stage, capture_output=True, timeout=270, creationflags=subprocess.CREATE_NO_WINDOW,
    )
    log = (result.stdout + result.stderr).decode("utf-8", errors="replace")
    if result.returncode or "REVIEW_QA failures=0" not in log or any(
        item in log for item in ("REVIEW_QA FAIL", "SCRIPT ERROR:", "SHADER ERROR:")
    ):
        for line in log.splitlines():
            if "REVIEW_QA" in line or "ERROR" in line:
                print(line)
        raise RuntimeError(f"Offline review validation failed, exit code {result.returncode}.")
    mode = "desktop" if desktop else ("Vulkan" if rendered else "offline")
    print(f"Verified the installed {mode} build, {log.count('REVIEW_QA PASS')} checks.")


def install(game, loader, desktop_test=False):
    if os.name != "nt":
        raise SystemExit("Installing the private review requires Windows.")
    root = Path(os.environ["LOCALAPPDATA"]) / "BuckshotRouletteVR-Review"
    if root.is_symlink() or root.resolve() != root.absolute():
        raise ValueError("Choose a local profile without a redirected review folder.")
    version = (ROOT / "VERSION").read_text().strip()
    with tempfile.TemporaryDirectory(prefix="BuckshotVR-build-") as scratch:
        scratch = Path(scratch)
        build_release(scratch / "dist")
        payload = (scratch / "dist" / f"{MOD}.zip").read_bytes()
        digest = hashlib.sha256(payload)
        digest.update((scratch / "dist/Buckshot-Roulette-VR.zip").read_bytes())
        for name in ("retail_review.gd", "review_table.gd", "review_card.gd", "review_desktop.gd",
                     "offline_steam.gd", "retail.py", "install_review.py"):
            digest.update((ROOT / "tests" / name).read_bytes())
        key = digest.hexdigest()
        destination = root / "builds" / key[:12]
        stage = destination / "versions" / version
        stamp = destination / "review.json"
        if not destination.exists():
            stage = install_copy(game, loader, scratch, destination)
            prepare_offline(stage, "review", review=True)
            stamp.write_text(json.dumps({"digest": key}), encoding="ascii")
        if not stamp.exists() or json.loads(stamp.read_text())["digest"] != key:
            raise RuntimeError("The offline installation is incomplete or belongs to another build.")
        if (stage / "mods" / f"{MOD}.zip").read_bytes() != payload:
            raise RuntimeError("The game and offline review mod payloads differ.")
    config = (stage / "override.cfg").read_text(encoding="utf-8")
    if ('config/custom_user_dir_name="BuckshotVR-Private-Review-XR"' not in config
            or 'GlobalSteam="*res://tests/offline_steam.gd"' not in config
            or not (stage / "mods/Local-RetailQA.zip").exists()):
        raise RuntimeError("Offline review isolation checks failed.")
    verify(stage)
    if desktop_test:
        verify(stage, rendered=True)
        verify(stage, desktop=True)
    write_launcher(root / "Start Quick Review.cmd", stage, "--xr-mode on -- --buckshot-vr")
    write_launcher(root / "Start Desktop Review.cmd", stage,
                   "--xr-mode default --rendering-method forward_plus --windowed --resolution 960x540 "
                   "--max-fps 120 -- --buckshot-vr --review-desktop")
    print(f"Quick Review ready in {root}")
    return stage


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("game_dir", type=Path)
    parser.add_argument("--loader-zip", type=Path)
    parser.add_argument("--desktop-test", action="store_true")
    args = parser.parse_args()
    install(args.game_dir, args.loader_zip, args.desktop_test)
