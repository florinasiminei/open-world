"""Reconstruct a metric carriageway from an ordered, normalized geographic path."""

import numpy as np
from scipy.interpolate import CubicHermiteSpline


def sample_centerline(raw_xy, raw_station, station, max_offset_m=0.75):
    """Interpolate mapped vertices, limiting deviations from each mapped chord."""
    chord = np.column_stack([np.interp(station, raw_station, axis) for axis in raw_xy.T])
    tangents = np.gradient(raw_xy, raw_station, axis=0)
    spline = CubicHermiteSpline(raw_station, raw_xy, tangents)
    delta = spline(station) - chord
    # Smoothly bound the deviation on long, sparsely surveyed edges. The
    # correction has unit derivative at a node, preserving the shared tangent.
    scale_sq = np.einsum("ij,ij->i", delta, delta) / max_offset_m**2
    return chord + delta / np.sqrt(1.0 + scale_sq)[:, None]


def road_width(tags):
    """Read kerb-to-kerb metres from the normalized graph, including narrow arms."""
    try:
        width = float(tags["width_m"])
    except (ValueError, KeyError, TypeError):
        width = 0.0
    if np.isfinite(width) and width > 0.0:
        return width
    return 7.0 if tags.get("highway") in {"primary", "secondary", "trunk"} else 6.0


def road_crossfall(tags_at, width, station):
    """Signed dz/dright on each half. Unmapped sections use the crowned profile."""
    if not any("crossfall_right_percent" in tag for tag in tags_at):
        return None
    grades = np.array([float(tag.get("crossfall_right_percent", np.nan)) * 0.01 for tag in tags_at])
    if np.isinf(grades).any():
        raise ValueError("Non-finite road crossfall")
    crown = np.column_stack((0.15 / width, -0.15 / width))
    correction = np.where(np.isnan(grades[:, None]), 0.0, grades[:, None] - crown)
    # Smooth both shoulders over a physical distance independent of mesh density.
    result = crown.copy()
    for column in range(2):
        for offset, weight in ((-8.0, 0.1), (-4.0, 0.2), (0.0, 0.4), (4.0, 0.2), (8.0, 0.1)):
            result[:, column] += weight * np.interp(station + offset, station, correction[:, column])
    return result
