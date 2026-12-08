"""Author a periodic DN7C surface mask in linear space.

R is fissure coverage, G is patching, and B is loose/chipped aggregate.
The shader combines this mask with the measured PBR asphalt maps.
"""

from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from scipy.ndimage import gaussian_filter

SIZE = 2048
rng = np.random.default_rng(53007)


def periodic_layers():
    layers = [Image.new("L", (SIZE, SIZE)) for _ in range(3)]
    return layers, [ImageDraw.Draw(layer) for layer in layers]


def periodic(draw, shape, points, **style):
    for dx in (-SIZE, 0, SIZE):
        for dy in (-SIZE, 0, SIZE):
            getattr(draw, shape)([(x + dx, y + dy) for x, y in points], **style)


def trace(draw, start, heading, count, scale, width):
    points = [np.asarray(start, dtype=float)]
    for _ in range(count):
        heading += rng.normal(0.0, 0.22)
        step = scale * rng.uniform(0.32, 1.15)
        points.append(points[-1] + np.array([np.cos(heading), np.sin(heading)]) * step)
    for i, (start_point, end_point) in enumerate(zip(points, points[1:])):
        thickness = max(1, round(width * (1.0 - 0.54 * i / count) * rng.uniform(0.58, 1.35)))
        periodic(draw, "line", (start_point, end_point), fill=int(rng.integers(134, 243)), width=thickness)
    return points


def main():
    layers, (fissures, patches, chips) = periodic_layers()
    for _ in range(24):
        start = rng.uniform(0.0, SIZE, 2)
        heading = rng.uniform(0.0, 2.0 * np.pi)
        main_path = trace(fissures, start, heading, int(rng.integers(5, 23)), rng.uniform(8.0, 25.0), rng.uniform(1.0, 5.3))
        if len(main_path) > 10:
            trace(fissures, main_path[len(main_path) // 2], heading + rng.uniform(0.9, 1.9), 8, 11.0, 2.1)
    for _ in range(11):
        center = rng.uniform(0, SIZE, 2)
        theta = np.linspace(0.0, 2 * np.pi, 16, endpoint=False)
        radius = rng.uniform(0.73, 1.17, theta.shape)
        points = center + np.column_stack((np.cos(theta), np.sin(theta))) * radius[:, None] * rng.uniform(27.0, 127.0, 2)
        periodic(patches, "polygon", points, fill=int(rng.integers(64, 194)))
        periodic(fissures, "line", np.vstack((points, points[:1])), fill=int(rng.integers(32, 107)), width=2)
        for _ in range(16):
            point = points[int(rng.integers(len(points)))] + rng.normal(0.0, 10.0, 2)
            radius = float(rng.uniform(1.0, 4.3))
            periodic(chips, "ellipse", (point - radius, point + radius), fill=int(rng.integers(74, 241)))
    channels = [np.asarray(layer, dtype=np.float32) for layer in layers]
    radii = [0.42, 2.6, 0.60]
    result = np.stack([gaussian_filter(channel, sigma, mode="wrap") for channel, sigma in zip(channels, radii)], -1)
    target = Path(__file__).with_name("materials") / "DN7C-Distress.png"
    Image.fromarray(np.rint(result).astype(np.uint8)).save(target, optimize=True)


if __name__ == "__main__":
    main()
