"""Bake hm08 regional roughness and a shared UV-space micro-normal atlas.

Usage: python character/bake_skin_surface.py <hm08-base.obj> <player-directory> [female-albedo.png] [male-albedo.png]
Requires numpy and Pillow. Coordinates below are in hm08 neutral model units.
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter


def region(points, center, radius):
    return np.exp(-np.square((points - center) / radius).sum(axis=1))


def cells(x, y, spacing, seed):
    """Jitter pigment and pores inside reproducible UV cells."""
    gx, gy = x // spacing, y // spacing
    phase = gx * 127.1 + gy * 311.7 + seed * 73.47
    hashes = [np.mod(np.sin(phase + offset) * 43758.5453, 1.) for offset in (0., 7.3, 13.1)]
    dx = x % spacing / spacing - (.27 + .46 * hashes[0])
    dy = y % spacing / spacing - (.27 + .46 * hashes[1])
    radius = .11 + .13 * hashes[2]
    return dx, dy, np.clip(1.0 - (dx * dx + dy * dy) / radius**2, 0., 1.), hashes[2]


def bake(base, directory, female_albedo=None, male_albedo=None):
    vertices, uvs, faces = [], [], []
    group = ""
    for row in base.read_text(encoding="utf-8-sig").splitlines():
        fields = row.split()
        if not fields:
            continue
        if fields[0] == "v":
            vertices.append(tuple(map(float, fields[1:4])))
        elif fields[0] == "vt":
            u, v = map(float, fields[1:3])
            uvs.append((round(1023 * u), round(1023 * (1 - v))))
        elif fields[0] == "g":
            group = fields[1]
        elif fields[0] == "f" and group == "body":
            faces.append([tuple(int(i) - 1 for i in word.split("/")[:2]) for word in fields[1:]])
    points = np.array(vertices)
    points[:, 0] = np.abs(points[:, 0])
    forehead = region(points, (0, 7.78, 1.28), (.56, .44, .48))
    nose = region(points, (0, 7.07, 1.56), (.21, .38, .41))
    lips = region(points, (0, 6.62, 1.49), (.26, .10, .19))
    lids = region(points, (.30, 7.32, 1.34), (.22, .13, .23))
    sternum = region(points, (.14, 4.65, 1.08), (.52, .87, .68))
    shoulder = region(points, (1.39, 5.38, .36), (.65, .66, .90))
    neck = region(points, (.28, 6.05, .75), (.58, .50, .60))
    elbow = region(points, (2.90, 3.80, .36), (.60, .85, .85))
    hand = region(points, (4.11, 2.45, .75), (.88, .98, .93))
    knee = region(points, (.83, -4.18, .67), (.74, .89, 1.10))
    shin = region(points, (.84, -5.95, .15), (.73, 1.24, .93))
    back = region(points, (.68, 3.82, -.37), (1.25, 1.52, .55))
    rough = (.90 - .20 * forehead - .24 * nose - .34 * lips - .17 * lids - .095 * sternum
             - .075 * neck + .060 * knee + .09 * elbow + .065 * hand - .045 * shin)
    strength = (.55 - .27 * lips - .23 * lids + .15 * shoulder - .16 * neck
                + .19 * knee + .22 * elbow + .15 * hand + .1 * back - .13 * shin)
    masks = Image.new("RGB", (1024, 1024), (245, 0, 140))
    painter = ImageDraw.Draw(masks)
    tint_map = Image.new("RGB", (1024, 1024), (255, 255, 255))
    mark_map = Image.new("L", (1024, 1024), 0)
    paint_tint = ImageDraw.Draw(tint_map)
    paint_mark = ImageDraw.Draw(mark_map)
    original = np.array(vertices)
    tint = np.stack((.009 * shoulder, .037 * shoulder + .02 * sternum,
                      .048 * shoulder + .031 * sternum + .016 * neck), axis=1)
    values = np.stack((rough, np.clip(forehead + .45 * elbow + .50 * knee + .48 * hand, 0, 1), strength), axis=1)
    optical = Image.new("RGB", masks.size, (126, 28, 55))
    optical_draw = ImageDraw.Draw(optical)
    ear = region(points, (.72, 7.08, .73), (.21, .53, .58))
    optics = np.stack((.48 + .27 * neck + .34 * ear + .18 * lips,
                       .10 + .75 * ear + .28 * lips + .18 * hand,
                       .20 + .61 * nose + .46 * forehead + .22 * shoulder), axis=1)
    for face in faces:
        ids, uv_ids = zip(*face)
        color = np.rint(values[list(ids)].mean(axis=0) * 255).clip(0, 255)
        painter.polygon([uvs[i] for i in uv_ids], fill=tuple(map(int, color)))
        optical_draw.polygon([uvs[i] for i in uv_ids],
            fill=tuple(map(int, np.rint(optics[list(ids)].mean(axis=0).clip(0, 1) * 255))))
        texcoords = np.array([uvs[i] for i in uv_ids])
        colors = (255 * (1.0 - tint[list(ids)].mean(axis=0))).round()
        paint_tint.polygon([tuple(p) for p in texcoords], fill=tuple(map(int, colors)))
        # Place two subtle pigment marks in UV space through the actual skin
        # triangles so the marks follow body deformation.
        for mark in ((-.58, 2.98, 1.12), (.24, 4.68, -.42)):
            xyz = original[list(ids)]
            center = np.array(mark)
            if np.linalg.norm(xyz.mean(axis=0) - center) > .27:
                continue
            for corner in range(1, len(ids) - 1):
                triangle = xyz[[0, corner, corner + 1]]
                basis = (triangle[1:] - triangle[0]).T
                weights, _, _, _ = np.linalg.lstsq(basis, center - triangle[0], rcond=None)
                projected = triangle[0] + basis @ weights
                if min(weights) < 0.0 or weights.sum() > 1.0 or np.linalg.norm(center - projected) > .17:
                    continue
                tex = texcoords[[0, corner, corner + 1]]
                x, y = tex[0] + weights @ (tex[1:] - tex[0])
                paint_mark.ellipse((x - 1.4, y - 1.26, x + 1.4, y + 1.26), fill=130)
    tint_array = np.asarray(tint_map.filter(ImageFilter.GaussianBlur(2.0)), dtype=np.float32)
    marks = np.asarray(mark_map.filter(ImageFilter.GaussianBlur(.46)), dtype=np.float32) / 255.0
    tint_array *= 1.0 - marks[:, :, None] * np.array([.78, .91, .98])
    optical = optical.filter(ImageFilter.GaussianBlur(2.0))
    optical.getchannel("R").save(directory / "hm08_skin_scatter.png")
    transmission = Image.new("RGBA", optical.size, (255, 255, 255, 255))
    transmission.putalpha(optical.getchannel("G"))
    transmission.save(directory / "hm08_skin_translucency.png")
    pigment_grid = np.random.default_rng(108).integers(48, 205, (48, 48), dtype=np.uint8)
    for source, output in [(female_albedo, "female_skin_albedo"), (male_albedo, "male_skin_albedo"),
                           (female_albedo, "torso_reference_albedo")]:
        if source is None:
            continue
        image = Image.open(source).convert("RGB")
        base_color = np.asarray(image, dtype=np.float32)
        patch = np.asarray(Image.fromarray(pigment_grid).resize(image.size, Image.Resampling.BICUBIC)) / 255.
        density = np.asarray(optical.getchannel("B").resize(image.size), dtype=np.float32) / 255.
        _, _, spot, chance = cells(np.arange(image.width)[None, :], np.arange(image.height)[:, None], 16, 5)
        flecks = spot**1.8 * (chance > .91) * density
        mottling = (patch - .5) * density
        multiplier = 1.0 + mottling[:, :, None] * [.04, -.055, -.081] - flecks[:, :, None] * [.15, .26, .32]
        if output == "torso_reference_albedo":
            tint_image = Image.fromarray(tint_array.astype("uint8")).resize(image.size, Image.Resampling.BICUBIC)
            multiplier *= np.asarray(tint_image) / 255.
        Image.fromarray((base_color * multiplier).round().clip(0, 255).astype("uint8")).save(directory / f"{output}.png")
    masks = masks.filter(ImageFilter.GaussianBlur(1.8))
    roughness = np.asarray(masks.getchannel("R"), dtype=np.float32)
    rng = np.random.default_rng(42)
    noise = rng.normal(128, 28, (256, 256)).clip(0, 255).astype("uint8")
    variation = np.asarray(Image.fromarray(noise).resize(masks.size, Image.Resampling.BICUBIC), dtype=np.float32)
    Image.fromarray((roughness + .20 * (variation - 128.)).clip(0, 255).astype("uint8")).save(
        directory / "hm08_skin_roughness.png")
    cheek, brow = [np.asarray(Image.open(directory / f"skin_{name}_measured.png").convert("RGB"),
                              dtype=np.float32) / 127.5 - 1 for name in ("cheek", "forehead")]
    size = 4096
    atlas = Image.new("RGB", (size, size))
    x = np.arange(size)[None, :]
    for top in range(0, size, 128):
        y = np.arange(top, top + 128)[:, None]
        mix = np.asarray(masks.resize((size, 128), Image.Resampling.BILINEAR,
                         box=(0, top / 4, 1024, (top + 128) / 4)), dtype=np.float32) / 255
        a = cheek[(y * 2 + 17) % cheek.shape[0], (x * 2 + 37) % cheek.shape[1]]
        b = brow[(y * 3 + 91) % brow.shape[0], (x * 3 + 151) % brow.shape[1]]
        factor = (.20 + .60 * mix[:, :, 1:2])
        normal = a * (1 - factor) + b * factor
        normal[:, :, :2] *= mix[:, :, 2:3]
        # A lower frequency layer breaks up repetition in the measured tiles.
        relief = cheek[(y + 139) % cheek.shape[0], (x + 71) % cheek.shape[1], :2]
        normal[:, :, :2] += relief * mix[:, :, 2:3] * .18
        dx, dy, pore, variation = cells(x, y, 7, 17)
        pore_strength = pore * (0.25 + .75 * variation) * mix[:, :, 2] * 1.6
        normal[:, :, 0] -= dx * pore_strength
        normal[:, :, 1] += dy * pore_strength
        normal /= np.maximum(np.linalg.norm(normal, axis=2, keepdims=True), 1e-5)
        atlas.paste(Image.fromarray(np.rint((normal + 1) * 127.5).clip(0, 255).astype("uint8")), (0, top))
    atlas.save(directory / "hm08_skin_normal.png")


if __name__ == "__main__":
    bake(Path(sys.argv[1]), Path(sys.argv[2]), *map(Path, sys.argv[3:]))
