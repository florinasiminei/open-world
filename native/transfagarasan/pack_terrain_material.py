"""Pack two sRGB albedo mip chains for the Bâlea Vulkan terrain shader."""
import argparse
from pathlib import Path
import struct

import numpy as np
from PIL import Image


def albedo_mips(path, size):
    with Image.open(path) as source:
        srgb = np.asarray(source.convert("RGB"), dtype=np.float32) / 255.0
    linear = np.where(srgb <= 0.04045, srgb / 12.92, ((srgb + 0.055) / 1.055) ** 2.4)
    if linear.shape[:2] != (size, size):
        linear = np.stack([
            np.asarray(Image.fromarray(linear[:, :, i]).resize((size, size), Image.Resampling.BOX))
            for i in range(3)
        ], axis=-1)

    while True:
        srgb = np.where(linear <= 0.0031308, linear * 12.92, 1.055 * linear ** (1.0 / 2.4) - 0.055)
        rgba = np.full((size, size, 4), 255, dtype=np.uint8)
        rgba[:, :, :3] = np.rint(np.clip(srgb, 0.0, 1.0) * 255).astype(np.uint8)
        yield rgba.tobytes()
        if size == 1:
            break
        size //= 2
        linear = linear.reshape(size, 2, size, 2, 3).mean(axis=(1, 3))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("soil", type=Path)
    parser.add_argument("rock", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--resolution", type=int, choices=(256, 512, 1024, 2048), default=1024)
    args = parser.parse_args()
    if args.output.resolve() in (args.soil.resolve(), args.rock.resolve()):
        parser.error("Choose an output path distinct from both source images")

    soil = list(albedo_mips(args.soil, args.resolution))
    rock = list(albedo_mips(args.rock, args.resolution))
    with args.output.open("wb") as target:
        target.write(struct.pack("<4sI", b"OGM1", args.resolution))
        target.writelines(soil)
        target.writelines(rock)


if __name__ == "__main__":
    main()
