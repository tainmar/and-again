#!/usr/bin/env python3
"""Turn an "& again" export into a timelapse video, with every face held in the same place.

The video has the shape of the photos and shows them whole. With --size, another shape is filled
instead, which cuts them.

    python3 make-video.py -o timelapse.mp4 --fps 12 --dates --music song.mp3

Works on the folder it was unpacked into, next to photos.json. An export in several zips must be
unpacked into one folder first. Needs ffmpeg and Pillow (`pip install pillow`); HEIC originals also
need `pip install pillow-heif`. Nothing is sent anywhere.
"""

import argparse
import json
import math
import os
import shutil
import subprocess
import sys
from collections import deque
from concurrent.futures import ThreadPoolExecutor
from datetime import date

try:
    from PIL import Image, ImageDraw, ImageFont, ImageOps
except ImportError:
    sys.exit("Pillow is missing. Run: pip install pillow")

try:
    import pillow_heif

    pillow_heif.register_heif_opener()
except ImportError:
    pillow_heif = None

# Enough pictures to choose the framing from.
SAMPLE = 60


def main():
    options = parse_options()
    if not shutil.which("ffmpeg"):
        sys.exit("ffmpeg is missing. Install it, then run this again.")

    try:
        with open(os.path.join(options.folder, "photos.json"), encoding="utf-8") as file:
            export = json.load(file)
    except FileNotFoundError:
        sys.exit(f"No photos.json in {options.folder}. Unpack the export there first.")
    listed = len(export["frames"])
    export["frames"] = [frame for frame in export["frames"] if os.path.isfile(os.path.join(options.folder, frame["file"]))]
    if len(export["frames"]) < listed:
        print(f"{listed - len(export['frames'])} of {listed} pictures are not here. Unpack every zip of the export into this folder.")

    written, skipped = write_video(export, options)
    for problem in skipped[:10]:
        print(f"Skipped {problem}")
    if len(skipped) > 10:
        print(f"...and {len(skipped) - 10} more.")
    if not written:
        sys.exit("No picture could be used, so there is no video.")
    print(f"{options.output}: {written} pictures, {written / options.fps:.1f} seconds.")


def parse_options():
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    here = os.path.dirname(os.path.abspath(__file__))
    parser.add_argument("folder", nargs="?", default=here, help="the unpacked export (default: where this script is)")
    parser.add_argument("-o", "--output", default="timelapse.mp4")
    parser.add_argument("--fps", type=float, default=12, help="pictures per second (default 12)")
    parser.add_argument("--size", type=size, help="WIDTHxHEIGHT, for example 1080x1920 (default: the photos' own shape)")
    parser.add_argument("--dates", action="store_true", help="show each picture's date")
    parser.add_argument("--music", help="an audio file, looped to the length of the video")
    parser.add_argument("--no-align", action="store_true", help="don't move faces")
    options = parser.parse_args()
    if not 0 < options.fps <= 60:
        parser.error("--fps must be between 0 and 60")
    if options.music and not os.path.isfile(options.music):
        parser.error(f"no such file: {options.music}")
    return options


def size(text):
    try:
        width, height = (int(part) for part in text.lower().split("x"))
    except ValueError:
        raise argparse.ArgumentTypeError("use WIDTHxHEIGHT, for example 1080x1920")
    if not (16 <= width <= 4320 and 16 <= height <= 4320):
        raise argparse.ArgumentTypeError("each side must be between 16 and 4320")
    # H.264 needs even sides.
    return width // 2 * 2, height // 2 * 2


def write_video(export, options):
    framing = choose_framing(export, options)
    width, height = framing["size"]
    command = ["ffmpeg", "-y", "-loglevel", "error"]
    command += ["-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{width}x{height}", "-r", str(options.fps), "-i", "-"]
    if options.music:
        command += ["-stream_loop", "-1", "-i", options.music, "-map", "0:v", "-map", "1:a", "-c:a", "aac", "-shortest"]
    # Finished under another name, so a run that stops halfway never leaves half a video.
    folder, name = os.path.split(options.output)
    unfinished = os.path.join(folder, f"unfinished-{name}")
    command += ["-c:v", "libx264", "-crf", "18", "-pix_fmt", "yuv420p", "-movflags", "+faststart", unfinished]
    ffmpeg = subprocess.Popen(command, stdin=subprocess.PIPE)

    written, skipped = 0, []
    try:
        for frame, picture in in_order(export, options, framing):
            if isinstance(picture, Exception):
                skipped.append(f"{frame['taken_on']}: {explain(frame, picture)}")
                continue
            ffmpeg.stdin.write(picture)
            written += 1
        ffmpeg.stdin.close()
    except BrokenPipeError:
        pass
    if ffmpeg.wait() != 0:
        sys.exit("ffmpeg could not write the video (see its message above).")
    if written:
        os.replace(unfinished, options.output)
    return written, skipped


def in_order(export, options, framing):
    """Draws several pictures at once, but yields them in playback order."""
    workers = min(8, (os.cpu_count() or 2) * 2)
    remaining = iter(export["frames"])
    with ThreadPoolExecutor(workers) as pool:
        window = deque()
        while True:
            while len(window) < workers * 2:
                frame = next(remaining, None)
                if frame is None:
                    break
                window.append((frame, pool.submit(draw, frame, framing, options)))
            if not window:
                return
            frame, job = window.popleft()
            yield frame, job.exception() or job.result()


def draw(frame, framing, options):
    picture = Image.open(os.path.join(options.folder, frame["file"]))
    picture = ImageOps.exif_transpose(picture).convert("RGB")
    a, b, tx, ty = placement(None if options.no_align else frame.get("alignment"), framing, picture.size)
    canvas = backdrop(picture, framing["size"])

    # Shrink by a whole factor first: resampling alone would shimmer from frame to frame.
    factor = max(1, int(1 / math.hypot(a, b)))
    if factor > 1:
        full = picture.size
        picture = picture.reduce(factor)
        a, b = a * full[0] / picture.width, b * full[0] / picture.width

    # Pillow wants the way back, from the video to the picture.
    scale = a * a + b * b
    back = (a / scale, b / scale, -(a * tx + b * ty) / scale, -b / scale, a / scale, (b * tx - a * ty) / scale)
    picture = picture.convert("RGBA").transform(framing["size"], Image.Transform.AFFINE, back, Image.Resampling.BICUBIC)
    canvas.paste(picture, mask=picture.getchannel("A"))
    if options.dates:
        caption(canvas, date.fromisoformat(frame["taken_on"]))
    return canvas.tobytes()


def backdrop(picture, size):
    """Where the picture doesn't reach, its own colours, blurred: a black edge would jump from day to day."""
    small = ImageOps.fit(picture, (24, max(1, round(24 * size[1] / size[0]))), Image.Resampling.BOX)
    return small.resize(size, Image.Resampling.BICUBIC)


def choose_framing(export, options):
    """The size of the video, and where the eyes go in it, chosen from the pictures themselves.

    The same rules as the app (Framing.swift); change them together.
    """
    frames = export["frames"]
    if len(frames) > SAMPLE:
        frames = [frames[index * len(frames) // SAMPLE] for index in range(SAMPLE)]
    shapes, reaches = [], []  # Of the pictures with a face, `reaches` has the shape and the reach.
    for frame in frames:
        try:
            with Image.open(os.path.join(options.folder, frame["file"])) as picture:
                width, height = picture.size
                if picture.getexif().get(0x0112, 1) >= 5:  # Stored lying on its side.
                    width, height = height, width
        except Exception:  # Reported when its turn comes to be drawn.
            continue
        shapes.append(width / height)
        alignment = frame.get("alignment")
        if alignment and is_plausible(alignment):
            # How far the picture reaches around the middle of the eyes, in eye distances.
            left, right = alignment["left_eye"], alignment["right_eye"]
            distance = math.hypot((right["x"] - left["x"]) * width, (right["y"] - left["y"]) * height)
            x, y = (left["x"] + right["x"]) / 2, (left["y"] + right["y"]) / 2
            sides = [side / distance for side in (x * width, (1 - x) * width, y * height, (1 - y) * height)]
            reaches.append((width / height, sides))

    own = min(max(value_at(0.5, shapes) if shapes else 0.75, 9 / 16), 16 / 9)
    if options.size:
        size = options.size
    else:
        size = (1080, round(540 / own) * 2) if own < 1 else (round(540 * own) * 2, 1080)
    fills = not is_close(size[0] / size[1], own)
    # A picture of another shape can't be whole next to the others at the same face size: it doesn't count.
    reaches = [sides for shape, sides in reaches if is_close(shape, own)] or [sides for _, sides in reaches]
    framing = {"size": size, "fills": fills, "eyes": None}
    if reaches:
        usual = [value_at(0.5, side) for side in zip(*reaches)]
        # Wide enough to show 9 pictures in 10 whole, but not for a few unusual ones to make the rest small.
        wide = [min(value_at(0.9, side), usual[index] * 1.25) for index, side in enumerate(zip(*reaches))]
        left, right, top, bottom = usual if fills else wide
        width, height = left + right, top + bottom
        spacing = (max if fills else min)(size[0] / width, size[1] / height)
        if fills:
            x, y = left / width * size[0], top / height * size[1]
        else:
            x, y = (size[0] + (left - right) * spacing) / 2, (size[1] + (top - bottom) * spacing) / 2
        framing["eyes"] = (x, y, spacing)
    return framing


def is_close(a, b):
    """Whether two shapes are the same, give or take the rounding of pixels."""
    return abs(a / b - 1) <= 0.02


def value_at(share, values):
    """The smallest value that at least this share of them doesn't exceed."""
    return sorted(values)[max(math.ceil(share * len(values)) - 1, 0)]


def placement(alignment, framing, picture):
    """Where the picture goes: x' = a·x − b·y + tx, y' = b·x + a·y + ty."""
    width, height = framing["size"]
    if framing["eyes"] and alignment and is_plausible(alignment):
        eyes_x, eyes_y, spacing = framing["eyes"]
        left, right = alignment["left_eye"], alignment["right_eye"]
        x, y = left["x"] * picture[0], left["y"] * picture[1]
        dx, dy = right["x"] * picture[0] - x, right["y"] * picture[1] - y
        a = spacing * dx / (dx * dx + dy * dy)
        b = -spacing * dy / (dx * dx + dy * dy)
        return a, b, eyes_x - spacing / 2 - (a * x - b * y), eyes_y - (b * x + a * y)

    scale = (max if framing["fills"] else min)(width / picture[0], height / picture[1])
    return scale, 0.0, (width - picture[0] * scale) / 2, (height - picture[1] * scale) / 2


def is_plausible(alignment):
    dx = alignment["right_eye"]["x"] - alignment["left_eye"]["x"]
    dy = alignment["right_eye"]["y"] - alignment["left_eye"]["y"]
    return alignment["confidence"] >= 0.3 and math.hypot(dx, dy) >= 0.02 and abs(math.atan2(dy, dx)) <= math.pi / 3


def caption(canvas, day):
    font = ImageFont.load_default(canvas.height // 32)
    middle, bottom = canvas.width // 2, canvas.height - canvas.height // 18
    ImageDraw.Draw(canvas).text(
        (middle, bottom), f"{day.day} {day:%b %Y}", font=font, anchor="mm", fill="white",
        stroke_width=max(1, canvas.height // 480), stroke_fill="black",
    )


def explain(frame, error):
    if frame["file"].lower().endswith((".heic", ".heif")) and pillow_heif is None:
        return "HEIC picture; run: pip install pillow-heif"
    return str(error) or type(error).__name__


if __name__ == "__main__":
    main()
