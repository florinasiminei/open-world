"""Reclassify the installed regional canopy without changing its surveyed roots or heights."""

import argparse
import json
import os
from pathlib import Path

import numpy as np

from dn7c_forest_habitat import SPECIES, species_at


def bake(directory):
    source = directory / "dn7c-canopy.bin"
    index = json.loads(source.with_suffix(".json").read_text(encoding="utf-8-sig"))
    count, width, size = (int(index[key]) for key in ("trees", "record_floats", "tile_m"))
    if index["version"] != 1 or width != 7 or source.stat().st_size != count * width * 4:
        raise ValueError("Unexpected DN7C canopy format")
    records = np.memmap(source, dtype="<f4", mode="r", shape=(count, width))
    origin = np.asarray(index["origin"], dtype=np.float64)
    labels = np.zeros(count, dtype=np.uint8)
    rng = np.random.default_rng(86417)
    for x, z, offset, length, *_ in index["tiles"]:
        span = slice(offset, offset + length)
        rows = records[span]
        points = rows[:, [0, 2]] + np.array([x, z]) * size
        labels[span] = species_at(points, rows[:, 1] + origin[2], rng)
    target = directory / "dn7c-canopy-habitats.bin"
    staged = target.with_suffix(".tmp")
    # Header ties sidecar offsets to this dataset's record count and CRS origin.
    with staged.open("wb") as stream:
        np.array([count], dtype="<u4").tofile(stream)
        origin.astype("<f8").tofile(stream)
        labels.tofile(stream)
    os.replace(staged, target)
    print(dict(zip(SPECIES, np.bincount(labels, minlength=len(SPECIES)).tolist())))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    bake(parser.parse_args().directory)
