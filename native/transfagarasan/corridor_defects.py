"""Author sparse, measurable asphalt defects in the corridor road mesh."""

from dataclasses import dataclass, replace
from heapq import heappop, heappush

import numpy as np
from scipy.spatial import cKDTree


@dataclass(frozen=True)
class Pothole:
    station_m: float
    offset_m: float
    half_length_m: float
    half_width_m: float
    depth_m: float
    shape_seed: float
    east_m: float
    south_m: float
    settlement: bool = False
    floor_local_y: float = 0.0
    spill_local_y: float = 0.0


def repair_class(station):
    zone = int(station // 720.0)
    sample = (zone * zone * 37 + zone * 73 + 19) % 101
    return min(5, sample * 6 // 101)


def select_potholes(route, branches, waypoints, origin, *, excluded_spans=()):
    """Place stable, synthetic damage on open, ordinary sections of asphalt."""
    rng = np.random.default_rng(74128)
    stations = route.station
    branch_tree = cKDTree(np.concatenate([branch.xy for branch in branches])) if branches else None
    route_tree = cKDTree(route.xy)
    spaced = np.arange(125.0, stations[-1] - 100.0, 122.0)
    density = (0.0, 0.15, 0.29, 0.48, 0.75, 0.90)
    candidates = [(s, False) for s in spaced + rng.uniform(-39.0, 39.0, len(spaced))
                  if rng.random() < density[repair_class(s)]]
    sags = np.arange(240.0, stations[-1] - 150.0, 375.0)
    candidates = [(s, True) for s in sags + rng.uniform(-125.0, 125.0, len(sags))
                  if repair_class(s) >= 3] + candidates
    sizes = (
        ((0.60, 0.44, 0.066), (1.42, 0.67, 0.123)),
        ((0.18, 0.15, 0.016), (0.39, 0.30, 0.043)),
        ((0.68, 0.20, 0.023), (1.52, 0.37, 0.056)),
        ((0.43, 0.34, 0.042), (0.77, 0.54, 0.090)),
        ((0.33, 0.53, 0.026), (0.65, 0.76, 0.078)),
        ((0.75, 0.41, 0.026), (1.27, 0.63, 0.060)),
        ((0.32, 0.29, 0.062), (0.58, 0.48, 0.102)),
    )
    result = []
    for candidate, settlement in candidates:
        for search in (0.0, 15.0, -15.0, 30.0, -30.0, 45.0, 60.0, 85.0, -55.0):
            at = int(np.searchsorted(stations, candidate + search))
            if not 8 <= at < len(stations) - 8:
                continue
            station = float(stations[at])
            if repair_class(station) < (3 if settlement else 1) or any(lo <= station <= hi for lo, hi in excluded_spans):
                continue
            if any(abs(station - mark) < 24.0 for mark in waypoints) or any(
                    abs(station - other.station_m) < (34.0 if settlement or other.settlement else 22.0)
                    for other in result):
                continue
            lo, hi = max(0, at - 8), min(len(stations) - 1, at + 8)
            if np.any(route.bridge[lo:hi + 1] | route.tunnel[lo:hi + 1]) or route.width[at] < 5.3:
                continue
            if branch_tree is not None and branch_tree.query(route.xy[at])[0] < 18.0:
                continue
            neighbors = route_tree.query_ball_point(route.xy[at], 11.0)
            if np.any(np.abs(stations[neighbors] - station) > 18.0):
                continue
            before, after = route.xy[at] - route.xy[at - 2], route.xy[at + 2] - route.xy[at]
            if np.dot(before, after) < 0.985 * np.linalg.norm(before) * np.linalg.norm(after):
                continue
            grade = np.diff(route.elevation[at - 3:at + 4]) / np.diff(stations[at - 3:at + 4])
            if np.max(np.abs(grade)) > 0.105 or np.ptp(grade) > 0.052:
                continue

            if settlement:
                # Prefer shallow sags and flat approaches where a depressed surface can trap runoff.
                flank = route.elevation[[at - 3, at + 3]] - route.elevation[at]
                if np.min(flank) < -0.13 or np.max(np.abs(grade)) > 0.029:
                    continue
                length, width, depth = rng.uniform([2.35, 0.79, 0.045], [7.6, 1.43, 0.155])
            else:
                length, width, depth = rng.uniform(*sizes[int(rng.integers(len(sizes)))])
                # Keep the existing layout and concentrate the largest failures in worn asphalt.
                damage_rng = np.random.default_rng(90751 + round(station * 1000))
                condition = repair_class(station)
                severity = damage_rng.random()
                if condition == 5 and severity < 0.055 and np.max(np.abs(grade)) < 0.062:
                    length, width, depth = damage_rng.uniform([1.85, 0.80, 0.29], [2.70, 1.13, 0.39])
                elif condition >= 4 and severity < 0.22:
                    length, width, depth = damage_rng.uniform([1.26, 0.61, 0.11], [2.40, 1.08, 0.239])
            offset = float(rng.choice([-1.0, 1.0]) * rng.uniform(1.05, 1.78))
            offset = np.sign(offset) * min(abs(offset), route.width[at] * 0.5 - width * 1.34 - 0.30)
            tangent = before + after
            side = tangent[::-1] * [1.0, -1.0] / np.linalg.norm(tangent)
            east, north = route.xy[at] + side * offset - origin[:2]
            result.append(Pothole(station, float(offset), float(length), float(width), float(depth),
                                  float(rng.uniform(0.0, 2.0 * np.pi)), float(east), float(-north), settlement))
            break
    return sorted(result, key=lambda defect: defect.station_m)


def _smoothstep(a, b, values):
    t = np.clip((values - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def rebase_defect(defect, route, origin):
    at = int(np.clip(np.searchsorted(route.station, defect.station_m), 1, len(route.station) - 2))
    tangent = (route.xy[at + 1] - route.xy[at - 1])
    side = tangent[::-1] * [1.0, -1.0] / np.linalg.norm(tangent)
    center = np.array([np.interp(defect.station_m, route.station, axis) for axis in route.xy.T])
    east, north = center + side * defect.offset_m - origin[:2]
    return replace(defect, east_m=float(east), south_m=float(-north))


def displacement(defect, station, offset):
    """Depress the bowl and lift the irregular fractured lip by a few millimetres."""
    x = (offset - defect.offset_m) / defect.half_width_m
    y = (station - defect.station_m) / defect.half_length_m
    phase = defect.shape_seed
    pattern = int(phase * (2 / np.pi))
    if not defect.settlement and pattern == 2:
        x = x - 0.19 * y + 0.12 * np.sin(y * np.pi)
    angle = np.arctan2(y, x)
    spread = 0.66 + 0.52 * (0.5 + 0.5 * np.sin(phase * 2.37))
    outline = (1.0 + spread * (0.066 * np.cos(2.0 * angle + phase)
               + 0.048 * np.sin(3.0 * angle - 0.81 * phase) + 0.021 * np.cos(5.0 * angle + 2.03 * phase)))
    if not defect.settlement and pattern == 3:
        outline += 0.077 * np.cos(4.0 * angle - phase) + 0.035 * np.sin(7.0 * angle + phase)
    radius = np.hypot(x, y) / outline
    if defect.settlement:
        # A sag rolls back into the original asphalt with no fractured lip.
        return -defect.depth_m * (1.0 - _smoothstep(0.03, 1.12, radius))
    flat_floor = (0.13, 0.43, 0.25, 0.32)[pattern]
    bowl = 1.0 - _smoothstep(flat_floor, 1.0, radius)
    lip = _smoothstep(0.82, 0.96, radius) * (1.0 - _smoothstep(0.99, 1.15, radius))
    return -defect.depth_m * bowl + min(0.003, defect.depth_m * 0.035) * lip


def basin_levels(points, chainage, offset, defect):
    """Find the lowest overflow route from the depression over the actual road triangles."""
    heights = points[..., 1]
    radius = np.hypot((chainage - defect.station_m) / defect.half_length_m,
                      (offset - defect.offset_m) / defect.half_width_m)
    inside = radius < 0.48
    row, col = np.unravel_index(np.argmin(np.where(inside, heights, np.inf)), heights.shape)
    bottom = float(heights[row, col])
    levels = np.full_like(heights, np.inf)
    levels[row, col] = bottom
    pending = [(bottom, row, col)]
    while pending:
        level, row, col = heappop(pending)
        if level > levels[row, col]:
            continue
        if (row in (0, heights.shape[0] - 1) or col in (0, heights.shape[1] - 1)
                or radius[row, col] >= 1.27):
            return bottom, max(bottom, level - 0.002)
        for dr, dc in ((1, 0), (-1, 0), (0, -1), (0, 1), (-1, 1), (1, -1)):
            r, c = row + dr, col + dc
            height = max(level, heights[r, c])
            if height < levels[r, c]:
                levels[r, c] = height
                heappush(pending, (height, r, c))
    return bottom, bottom


def road_patches(stations, widths, base, defects):
    """Retessellate just the damaged intervals, keeping their boundaries on the original triangles."""
    base_fractions = np.linspace(-0.5, 0.5, base.shape[1])
    for defect in defects:
        span_s = defect.half_length_m * 1.44
        first = max(0, int(np.searchsorted(stations, defect.station_m - span_s)) - 1)
        last = min(len(stations) - 1, int(np.searchsorted(stations, defect.station_m + span_s)))
        large = defect.half_length_m >= 1.45 and defect.half_width_m >= 0.68
        step_along = 0.29 if defect.settlement else (0.15 if large else 0.11)
        step_across = 0.14 if defect.settlement else (0.10 if large else 0.075)
        authored = np.linspace(defect.station_m - span_s, defect.station_m + span_s,
                               max(14, int(np.ceil(span_s * 2.0 / step_along)) + 1))
        along = np.sort(np.r_[stations[first:last + 1], defect.station_m, authored])
        along = along[np.r_[True, np.diff(along) > 0.002]]

        center_width = np.interp(defect.station_m, stations, widths)
        span_u = defect.half_width_m * 1.45
        across = np.linspace(defect.offset_m - span_u, defect.offset_m + span_u,
                             max(12, int(np.ceil(span_u * 2.0 / step_across)) + 1)) / center_width
        fractions = np.sort(np.r_[base_fractions, np.clip(across, -0.5, 0.5), defect.offset_m / center_width])
        fractions = fractions[np.r_[True, np.diff(fractions) > 0.00015]]

        row = np.clip(np.searchsorted(stations, along, side="right") - 1, first, last - 1)
        column = np.clip(np.searchsorted(base_fractions, fractions, side="right") - 1, 0, len(base_fractions) - 2)
        v = ((along - stations[row]) / (stations[row + 1] - stations[row]))[:, None, None]
        u = ((fractions - base_fractions[column]) / np.diff(base_fractions)[column])[None, :, None]
        a = base[row[:, None], column]
        b = base[row[:, None], column + 1]
        c = base[(row + 1)[:, None], column]
        d = base[(row + 1)[:, None], column + 1]
        points = np.where(u + v <= 1.0, (1.0 - u - v) * a + u * b + v * c,
                          (1.0 - v) * b + (1.0 - u) * c + (u + v - 1.0) * d)
        offset = np.interp(along, stations, widths)[:, None] * fractions[None, :]
        chainage = np.broadcast_to(along[:, None], offset.shape)
        delta = displacement(defect, chainage, offset)
        # A patch can start at any base section. Shared rows and edges must retain the original shape.
        delta[[0, -1], :] = 0.0
        delta[:, [0, -1]] = 0.0
        points[..., 1] += delta
        uv = np.stack((3.5 + offset, chainage), axis=-1)
        bottom, spill = basin_levels(points, chainage, offset, defect)
        yield first, last, points, uv, delta, replace(defect, floor_local_y=bottom, spill_local_y=spill)
