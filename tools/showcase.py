"""Edit private 16:9 retail gameplay takes with their original in-game stereo mix."""
import argparse
import csv
from pathlib import Path
import subprocess
import tempfile
import wave

import imageio_ffmpeg
import numpy as np

ROOT = Path(__file__).resolve().parents[1]
FPS, RATE = 30, 48000
# Source ranges are half-open. Keep the hallway continuous and play at
# native speed so the footfalls, actions, music and revival stay in sync.
CUT = [
    ("walk", 0, 266), ("dealer", 25, 76), ("keys", 1, 82),
    ("cuffs", 7, 57), ("impact", 21, 63), ("revive", 0, 50),
    ("player", 0, 31), ("player", 84, 138), ("pause", 0, 45),
    ("delivery", 23, 80), ("cash", 0, 78),
]
QUICK = [
    ("walk", 21, 64), ("walk", 95, 205), ("walk", 213, 252),
    ("keys", 46, 79), ("cuffs", 24, 53), ("impact", 41, 63),
    ("revive", 0, 24), ("player", 98, 134), ("pause", 4, 33),
    ("cash", 7, 68),
]


def read_audio(source, ffmpeg):
    raw = subprocess.check_output([
        ffmpeg, "-loglevel", "error", "-i", str(source / "session.avi"),
        "-map", "0:a:0", "-ac", "2", "-ar", str(RATE), "-f", "f32le", "-"])
    return np.frombuffer(raw, dtype="<f4").reshape(-1, 2)


def render(source, dest, cuts, index, audio, ffmpeg):
    frames, sound = [], []
    for name, first, stop in cuts:
        first_tick = index[name, first]
        for i in range(first, stop):
            if index[name, i] != first_tick + i - first:
                raise ValueError(f"Discontinuous take at {name} frame {i}")
            path = source / f"{name}-{i:03d}.jpg"
            if not path.exists():
                raise FileNotFoundError(path)
            frames.append(path)
        # Native Godot movie audio is rendered on the same fixed frame clock.
        count = (stop-first) * (RATE//FPS)
        start = first_tick * (RATE//FPS)
        piece = audio[start:start+count].copy()
        if len(piece) != count:
            raise ValueError(f"Truncated audio at {name}")
        # Scene resets after revival can leave the offline master muted.
        # Carry the recorded heartbeat into the next cut, then dip into
        # the lobby beat under the silent pause screen.
        if name == "player" and np.sqrt(np.mean(piece**2)) < .01:
            start = (index["revive", 0] + (38 if first == 0 else 65)) * (RATE//FPS)
            piece = audio[start:start+count].copy()
            if first > 0:
                tail = max(0, (115-first)*(RATE//FPS))
                bed = (index["impact", 59] * (RATE//FPS))
                piece[tail:] = audio[bed:bed+count-tail]
                # Continue the club beat behind the impact.
                room = index["walk", 163] * (RATE//FPS)
                piece += audio[room:room+count] * .33
        if name == "pause":
            start = (index["walk", 0]) * (RATE//FPS)
            piece = audio[start:start+count].copy() * .52
        fade = np.linspace(0, 1, RATE//60)[:, None]
        piece[:len(fade)] *= fade
        piece[-len(fade):] *= fade[::-1]
        sound.append(piece)
    mix = np.concatenate(sound)
    if np.max(np.abs(mix)) < .001:
        raise ValueError("The game mix is silent")
    tail = RATE//3
    mix[-tail:] *= np.linspace(1, 0, tail)[:, None]
    with tempfile.TemporaryDirectory() as temp:
        track = Path(temp) / "game.wav"
        with wave.open(str(track), "wb") as stream:
            stream.setparams((2, 2, RATE, 0, "NONE", "NONE"))
            stream.writeframes((np.clip(mix, -1, 1)*32766).astype("<i2").tobytes())
        cmd = [ffmpeg, "-loglevel", "error", "-y", "-f", "image2pipe", "-framerate", str(FPS),
               "-c:v", "mjpeg", "-i", "-", "-i", str(track), "-fps_mode", "passthrough",
               "-vf", f"eq=gamma=1.09,fade=t=out:s={len(frames)-7}:n=7",
               "-af", "loudnorm=I=-16:LRA=11:TP=-1.5", "-ar", str(RATE),
               "-c:v", "libx264", "-crf", "19", "-maxrate", "24M", "-bufsize", "36M", "-preset", "fast", "-pix_fmt", "yuv420p",
               "-movflags", "+faststart", "-c:a", "aac", "-b:a", "224k", str(dest)]
        with subprocess.Popen(cmd, stdin=subprocess.PIPE) as encoder:
            for path in frames:
                encoder.stdin.write(path.read_bytes())
            encoder.stdin.close()
            if encoder.wait():
                raise RuntimeError("Trailer encode failed")
    print(f"{dest}   {len(frames)/FPS:.1f}s")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    folder = args.destination.resolve()
    if any(p == ROOT or ROOT in p.parents for p in (args.source.resolve(), folder)):
        parser.error("Keep captures and finished videos outside the checkout.")
    folder.mkdir(exist_ok=True, parents=True)
    with (args.source / "frames.csv").open(newline="") as data:
        index = {(name, int(i)): int(tick) for name, i, tick in csv.reader(data)}
    ffmpeg = imageio_ffmpeg.get_ffmpeg_exe()
    audio = read_audio(args.source, ffmpeg)
    for name, cuts in [("Showcase", CUT), ("Teaser", QUICK)]:
        render(args.source, folder / f"Buckshot-VR-{name}-1080p.mp4", cuts, index, audio, ffmpeg)
