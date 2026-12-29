"""Runs docs/make-video.py on pictures whose "eyes" are two coloured dots, then checks in the
finished video that the dots stay in one place and the pictures are whole. Needs ffmpeg and Pillow:

    python3 tests/make_video_test.py
"""

import json
import math
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from PIL import Image, ImageDraw

SCRIPT = Path(__file__).parent.parent / "docs" / "make-video.py"
GUIDES = {"center_x": 0.5, "eyes_y": 0.42, "mouth_y": 0.64, "visible": True}
RED, BLUE = (230, 20, 20), (20, 20, 230)


class MakeVideo(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name)

    def frame(self, index, left, right, picture=(1500, 2000), orientation=None, **alignment):
        """`left` and `right` are where the eyes are, as fractions of the upright picture."""
        image = Image.new("RGB", picture, (90, 140, 90))
        draw = ImageDraw.Draw(image)
        for (x, y), color in ((left, RED), (right, BLUE)):
            x, y, r = x * picture[0], y * picture[1], picture[0] * 0.02
            draw.ellipse((x - r, y - r, x + r, y + r), fill=color)
        exif = Image.Exif()
        if orientation:
            # A phone stores the sensor's picture and notes "turn it clockwise to look at it".
            image = image.transpose(Image.Transpose.ROTATE_90)
            exif[0x0112] = orientation
        file = f"photos/{index:05}_2025-03-{index:02}.jpg"
        (self.folder / "photos").mkdir(exist_ok=True)
        image.save(self.folder / file, quality=95, exif=exif)
        return {
            "file": file,
            "taken_on": f"2025-03-{index:02}",
            "alignment": {
                "left_eye": dict(zip("xy", left)),
                "right_eye": dict(zip("xy", right)),
                "confidence": 0.9,
                **alignment,
            },
        }

    def make(self, frames, *options, subject="person"):
        (self.folder / "photos.json").write_text(
            json.dumps({"track": {"name": "Me", "subject": subject, "guides": GUIDES}, "frames": frames})
        )
        video = self.folder / "video.mp4"
        run = subprocess.run(
            [sys.executable, SCRIPT, self.folder, "-o", video, *options],
            capture_output=True, text=True,
        )
        self.assertEqual(run.returncode, 0, run.stderr + run.stdout)
        shape = subprocess.run(
            ["ffprobe", "-loglevel", "error", "-select_streams", "v", "-show_entries", "stream=width,height", "-of", "csv=p=0", video],
            capture_output=True, check=True, text=True,
        ).stdout
        width, height = (int(side) for side in shape.strip().split(","))
        raw = subprocess.run(
            ["ffmpeg", "-loglevel", "error", "-i", video, "-f", "rawvideo", "-pix_fmt", "rgb24", "-"],
            capture_output=True, check=True,
        ).stdout
        length = width * height * 3
        return run.stdout, [Image.frombytes("RGB", (width, height), raw[i : i + length]) for i in range(0, len(raw), length)]

    def eyes(self, image):
        """The centre of the red dot and of the blue one."""
        found = []
        for near in (lambda r, g, b: r > 150 and b < 100, lambda r, g, b: b > 150 and r < 100):
            pixels = image.load()
            spots = [(x, y) for y in range(image.height) for x in range(image.width) if near(*pixels[x, y])]
            self.assertTrue(spots, "an eye is outside the frame")
            found.append(tuple(sum(axis) / len(spots) for axis in zip(*spots)))
        return found

    def assert_eyes_at(self, image, *places):
        """`places` are fractions of the video, like the eyes in `frame`."""
        for (x, y), place in zip(self.eyes(image), places):
            self.assertLess(math.hypot(x - place[0] * image.width, y - place[1] * image.height), 4)

    def test_a_picture_is_shown_whole_in_its_own_shape(self):
        for picture, size in (((1500, 2000), (1080, 1440)), ((2000, 1500), (1440, 1080)), ((900, 1600), (1080, 1920))):
            _, images = self.make([self.frame(1, (0.30, 0.35), (0.42, 0.35), picture=picture)])
            self.assertEqual(images[0].size, size)
            self.assert_eyes_at(images[0], (0.30, 0.35), (0.42, 0.35))

    def test_faces_stay_in_place(self):
        frames = [
            self.frame(1, (0.40, 0.40), (0.60, 0.40)),
            self.frame(2, (0.35, 0.45), (0.52, 0.42)),  # to the side, smaller and tilted
            self.frame(3, (0.42, 0.38), (0.64, 0.40), picture=(3000, 4000)),
            self.frame(4, (0.40, 0.42), (0.60, 0.42), picture=(900, 1200), orientation=6),
        ]
        _, images = self.make(frames, "--fps", "10")
        self.assertEqual([image.size for image in images], [(1080, 1440)] * 4)
        first = [(x / 1080, y / 1440) for x, y in self.eyes(images[0])]
        self.assertAlmostEqual(first[0][1], first[1][1], delta=0.003)
        for image in images[1:]:
            self.assert_eyes_at(image, *first)

    def test_a_landscape_picture_does_not_change_the_shape(self):
        frames = [self.frame(index, (0.4, 0.4), (0.6, 0.4)) for index in range(1, 4)]
        frames.append(self.frame(4, (0.45, 0.4), (0.55, 0.4), picture=(2000, 1500)))
        _, images = self.make(frames)
        self.assertEqual(images[3].size, (1080, 1440))
        for image in images:
            self.assert_eyes_at(image, (0.4, 0.4), (0.6, 0.4))

    def test_another_shape_is_filled(self):
        _, images = self.make([self.frame(1, (0.4, 0.4), (0.6, 0.4))], "--size", "540x960")
        self.assertEqual(images[0].size, (540, 960))
        # As high as the video, so 720 wide, of which 90 are cut on each side.
        self.assert_eyes_at(images[0], ((0.4 * 720 - 90) / 540, 0.4), ((0.6 * 720 - 90) / 540, 0.4))

    def test_a_doubtful_face_is_left_alone(self):
        doubtful = self.frame(2, (0.3, 0.6), (0.4, 0.6), confidence=0.1)
        _, images = self.make([self.frame(1, (0.4, 0.4), (0.6, 0.4)), doubtful])
        self.assert_eyes_at(images[1], (0.3, 0.6), (0.4, 0.6))

    def test_an_unreadable_picture_is_skipped_and_reported(self):
        broken = self.frame(2, (0.4, 0.4), (0.6, 0.4))
        (self.folder / broken["file"]).write_bytes(b"not a picture")
        output, images = self.make([self.frame(1, (0.4, 0.4), (0.6, 0.4)), broken], "--dates")
        self.assertEqual(len(images), 1)
        self.assertIn("Skipped 2025-03-02", output)

    def test_a_zip_left_packed_is_reported(self):
        frames = [self.frame(index, (0.4, 0.4), (0.6, 0.4)) for index in range(1, 4)]
        (self.folder / frames[1]["file"]).unlink()
        output, images = self.make(frames)
        self.assertEqual(len(images), 2)
        self.assertIn("1 of 3 pictures are not here", output)
        self.assertEqual([file.name for file in self.folder.glob("*.mp4")], ["video.mp4"])

    def test_it_works_from_the_unpacked_folder(self):
        self.make([self.frame(1, (0.4, 0.4), (0.6, 0.4))])
        script = shutil.copy(SCRIPT, self.folder)
        elsewhere = self.folder / "elsewhere"
        elsewhere.mkdir()
        run = subprocess.run([sys.executable, script, "--size", "90x120"], cwd=elsewhere, capture_output=True, text=True)
        self.assertEqual(run.returncode, 0, run.stderr + run.stdout)
        self.assertTrue((elsewhere / "timelapse.mp4").exists())

    def test_music_is_looped_to_the_length_of_the_video(self):
        song = self.folder / "song.wav"
        subprocess.run(["ffmpeg", "-loglevel", "error", "-f", "lavfi", "-i", "sine=duration=0.5", song], check=True)
        frames = [self.frame(index, (0.4, 0.4), (0.6, 0.4)) for index in range(1, 7)]
        self.make(frames, "--fps", "3", "--music", str(song))
        streams = json.loads(
            subprocess.run(
                ["ffprobe", "-loglevel", "error", "-show_streams", "-of", "json", self.folder / "video.mp4"],
                capture_output=True, check=True,
            ).stdout
        )["streams"]
        self.assertEqual({stream["codec_type"] for stream in streams}, {"video", "audio"})
        for stream in streams:
            self.assertAlmostEqual(float(stream["duration"]), 2, delta=0.4)


if __name__ == "__main__":
    unittest.main()
