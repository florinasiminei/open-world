"""Compare the source interpolation and inferred relief from a regional bake."""

import argparse
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
import rasterio


def hillshade(height, spacing, low, high):
    down, east = np.gradient(height, spacing)
    normal_length = np.sqrt(1 + down * down + east * east)
    light = np.clip((0.71 - 0.52 * east + 0.47 * down) / normal_length, 0, 1)
    altitude = np.clip((height - low) / max(1.0, high - low), 0, 1)
    ground = np.array([75, 96, 64]) + altitude[..., None] * np.array([127, 105, 94])
    return Image.fromarray(np.uint8(np.clip(ground * (0.50 + 0.72 * light[..., None]), 0, 255)))


def audit(source, output):
    with rasterio.open(source) as dataset:
        base, delta, distance, protected = dataset.read()
        spacing = float(dataset.res[0])
    measured = distance <= 1e-6
    valid = np.isfinite(base) & np.isfinite(delta)
    if not valid.all() or np.any(delta[measured | (protected > 0)] != 0.0) or np.max(np.abs(delta)) > 2.400001:
        raise ValueError("Invalid refinement or an offset on a protected/source sample")
    # Show the same illumination, altitude scale and camera for both surfaces.
    low, high = np.percentile(base, [3, 97])
    before = hillshade(base, spacing, low, high)
    after = hillshade(base + delta, spacing, low, high)
    max_delta = float(np.max(np.abs(delta)))
    scaled = delta / max(0.01, max_delta)
    change = np.stack((np.maximum(scaled, 0), 0.22 * np.abs(scaled), np.maximum(-scaled, 0)), axis=-1)
    overlay = Image.fromarray(np.uint8((0.17 + change * 0.83) * 255))
    sheet = Image.new("RGB", (before.width * 3, before.height + 28), "#20272b")
    draw = ImageDraw.Draw(sheet)
    for column, (view, title) in enumerate(((before, "DEM interpolation"), (after, "Refined relief"),
                                           (overlay, f"Residual / +/-{max_delta:.2f} m"))):
        x = column * before.width
        sheet.paste(view, (x, 28))
        draw.text((x + 8, 8), title, fill="white")
    sheet.save(output)
    print(f"{base.shape[1]} x {base.shape[0]} at {spacing:g} m, "
          f"offset {delta.min():+.3f} to {delta.max():+.3f} m, "
          f"{np.count_nonzero(protected)} protected samples, {np.count_nonzero(measured)} source centres on grid")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("confidence", type=Path)
    parser.add_argument("image", type=Path)
    args = parser.parse_args()
    audit(args.confidence, args.image)
