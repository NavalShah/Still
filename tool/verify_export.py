"""Verify the numbered fixture produced by integration_test/native_export_test.dart."""

import argparse
import json
import subprocess


def verify(path: str) -> None:
    metadata = json.loads(subprocess.check_output([
        "ffprobe", "-v", "error", "-show_streams", "-show_format", "-of", "json", path,
    ]))
    streams = metadata["streams"]
    if len(streams) != 1 or streams[0]["codec_type"] != "video":
        raise ValueError("Expected exactly one video stream and zero audio streams.")
    video = streams[0]
    if (video["codec_name"], video["width"], video["height"]) != ("h264", 480, 640):
        raise ValueError("Expected portrait H.264 at 480 x 640.")
    if abs(float(metadata["format"]["duration"]) - 2.4) > 0.04:
        raise ValueError("Expected about 2.4 seconds.")
    if video["avg_frame_rate"] != "25/1":
        raise ValueError(f"Expected 25 fps, got {video['avg_frame_rate']}.")

    # Read only a horizontal strip containing the six high-contrast tiles.
    rgb = subprocess.check_output([
        "ffmpeg", "-v", "error", "-i", path, "-map", "0:v:0", "-an",
        "-vf", "crop=480:2:0:110", "-fps_mode", "passthrough",
        "-pix_fmt", "rgb24", "-f", "rawvideo", "pipe:1",
    ])
    stride = 480 * 2 * 3
    if len(rgb) != 60 * stride:
        raise ValueError(f"Expected 60 decoded frames, got {len(rgb) // stride}.")
    for frame in range(60):
        decoded = 0
        for bit in range(6):
            offset = frame * stride + (54 + bit * 72) * 3
            if min(rgb[offset : offset + 3]) > 180:
                decoded |= 1 << bit
        if decoded != frame:
            raise ValueError(f"Frame {frame} showed number {decoded}. Check order and orientation.")
    print("Verified 60 ordered, upright frames at 25 fps, 480 x 640, 2.4 s, silent H.264.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mp4", help="Path to stillwork-verification.mp4")
    verify(parser.parse_args().mp4)
