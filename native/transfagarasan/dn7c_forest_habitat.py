"""Reproducible species estimates inside mapped Southern Carpathian forest cover."""

import numpy as np


SPECIES = ("norway-spruce", "european-beech", "silver-birch", "aspen", "silver-fir")
HEIGHTS_M = np.array([31.0, 29.0, 22.0, 23.0, 32.0])


def species_at(points, altitude, rng, leaf_type=None):
    x, z = points.T
    stand = np.sin(x * 0.0031 + z * 0.0026) * 0.65 + np.sin(x * 0.0105 - z * 0.0040) * 0.35
    # Lower slopes are largely deciduous. Beech–fir mixtures grade into
    # spruce stands above the montane band. Pioneer trees remain sparse.
    broad = np.clip(np.interp(altitude, [350, 800, 1150, 1450, 1700, 1870],
                             [0.94, 0.86, 0.70, 0.38, 0.09, 0.02]) + stand * 0.13, 0.01, 0.98)
    if leaf_type is not None:
        broad = np.where(leaf_type == 1, 0.94, np.where(leaf_type == 2, 0.06, broad))
    deciduous = rng.random(len(points)) < broad
    choice = rng.random(len(points))
    kind = np.zeros(len(points), dtype=np.int32)
    pioneer = np.clip(0.054 + 0.045 * stand, 0.014, 0.12)
    kind[deciduous] = 1
    kind[deciduous & (choice < pioneer)] = 2
    kind[deciduous & (choice < pioneer * 0.35)] = 3
    fir = np.clip(np.interp(altitude, [350, 650, 950, 1250, 1510, 1720, 1850],
                            [0.02, 0.16, 0.65, 0.57, 0.24, 0.04, 0.0]) + stand * 0.12, 0.0, 0.76)
    kind[~deciduous & (choice < fir)] = 4
    return kind
