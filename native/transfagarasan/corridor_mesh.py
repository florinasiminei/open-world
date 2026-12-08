"""Write metre-scale roads, collidable terrain, distant scenery, and tunnel shells."""

from collections import defaultdict
from dataclasses import dataclass
from pathlib import Path

import numpy as np
from scipy.interpolate import CubicHermiteSpline, PchipInterpolator
from scipy.spatial import cKDTree

from corridor_defects import road_patches


TILE_NEIGHBORS = ((-1, 0), (1, 0), (0, -1), (0, 1))
BALEA_CASCADA_RANGE_M = (125_500.0, 132_300.0)
BALEA_NORTH_RANGE_M = (116_300.0, 122_750.0)
TUNNEL_SIDE_M = 0.72
PORTAL_SPREAD_M = 0.85
PORTAL_CROWN_M = 0.88
ARCH_ANGLES = np.linspace(np.pi, 0.0, 9)


@dataclass
class RoadStrip:
    xy: np.ndarray
    elevation: np.ndarray
    station: np.ndarray
    width: np.ndarray | float
    bridge: np.ndarray
    tunnel: np.ndarray
    gallery: np.ndarray | None = None
    crossfall: np.ndarray | None = None

    def __post_init__(self):
        self.xy = np.asarray(self.xy, dtype=np.float64)
        self.elevation = np.asarray(self.elevation, dtype=np.float64)
        self.station = np.asarray(self.station, dtype=np.float64)
        self.width = np.broadcast_to(np.asarray(self.width, dtype=np.float64), self.station.shape)
        self.bridge = np.asarray(self.bridge, dtype=bool)
        self.tunnel = np.asarray(self.tunnel, dtype=bool)
        count = self.station.size
        self.gallery = np.zeros(count, dtype=bool) if self.gallery is None else np.asarray(self.gallery, dtype=bool)
        if self.crossfall is not None:
            self.crossfall = np.asarray(self.crossfall, dtype=np.float64)
            if self.crossfall.shape != (count, 2) or not np.isfinite(self.crossfall).all():
                raise ValueError("Invalid left/right crossfall profile")
        if (count < 2 or self.xy.shape != (count, 2) or self.elevation.shape != (count,)
                or self.bridge.shape != (count,) or self.tunnel.shape != (count,) or self.gallery.shape != (count,)
                or not np.isfinite(self.xy).all() or not np.isfinite(self.elevation).all()
                or not np.isfinite(self.station).all() or not np.isfinite(self.width).all()
                or np.any(np.diff(self.station) <= 0.0) or np.any(self.width <= 0.0)
                or np.any(np.linalg.norm(np.diff(self.xy, axis=0), axis=1) < 0.001)):
            raise ValueError("Invalid corridor road strip")

    def crossfall_at(self, station):
        if self.crossfall is None:
            return None
        return np.column_stack([np.interp(station, self.station, slope) for slope in self.crossfall.T])


def _patch_normals(points):
    return np.cross(np.gradient(points, axis=1), np.gradient(points, axis=0))


def _split_terrain_triangle(order, edge_vertices, base):
    if not edge_vertices:
        return (order,)
    faces = [order]
    for i, a in enumerate(order):
        b = order[(i + 1) % 3]
        line = edge_vertices.get((min(a, b) - base, max(a, b) - base))
        if line is None:
            continue
        edge = (a, *(base + v for v in (line if a < b else reversed(line))), b)
        for index, face in enumerate(faces):
            if a in face and b in face:
                tip = next(vertex for vertex in face if vertex != a and vertex != b)
                faces[index:index + 1] = [(first, second, tip) for first, second in zip(edge, edge[1:])]
                break
    return faces


def _edge_subdivisions(cell, heights):
    x, y = cell
    segments = len(heights[cell]) - 1
    return tuple(max(1, (len(heights.get((x + dx, y + dy), ())) - 1) // segments)
                 for dx, dy in TILE_NEIGHBORS)


class ObjWriter:
    def __init__(self, path):
        self.out = path.open("w", encoding="ascii", newline="\n", buffering=1 << 20)
        self.out.write("# OpenGlobe corridor, metres, +X east, +Y up, +Z south\n")
        self.vertices = 0
        self.uv_count = 0
        self.triangles = 0

    def __enter__(self):
        return self

    def __exit__(self, *_):
        self.out.close()

    def patch(self, points, *, uv=None, keep=None, up=True, invert=False, normals=None, subdivisions=None):
        rows, columns, _ = points.shape
        if min(rows, columns) < 2:
            return
        if uv is not None and uv.shape != (rows, columns, 2):
            raise ValueError(f"OBJ UV grid {uv.shape} does not match mesh grid {(rows, columns)}")
        normals = _patch_normals(points) if normals is None else normals.copy()
        # Terrain and decks face up. The tunnel uses the winding of the loft.
        flip = ((np.median(normals[..., 1]) < 0.0) if up else False) != invert
        if flip:
            normals = -normals
        flat = points.reshape(-1, 3)
        normal_flat = normals.reshape(-1, 3)
        edge_vertices = {}
        if subdivisions:
            if uv is not None:
                raise ValueError("Shared terrain edges expect world-space materials")
            # Insert the same edge samples on both sides of resolution boundaries.
            # Each original triangle is split in its own plane, preserving collision heights.
            ids = np.arange(rows * columns).reshape(rows, columns)
            outer = (ids[:, 0], ids[:, -1], ids[0, :], ids[-1, :])
            extra, extra_normals = [], []
            for border, divisions in zip(outer, subdivisions):
                for a, b in zip(border[:-1], border[1:]):
                    if divisions <= 1:
                        continue
                    weights = np.arange(1, divisions, dtype=float)[:, None] / divisions
                    first = len(flat) + len(extra)
                    extra.extend((1 - weights) * flat[a] + weights * flat[b])
                    extra_normals.extend((1 - weights) * normal_flat[a] + weights * normal_flat[b])
                    edge_vertices[a, b] = tuple(range(first, first + divisions - 1))
            if extra:
                flat = np.concatenate((flat, extra))
                normal_flat = np.concatenate((normal_flat, extra_normals))
        normal_flat /= np.maximum(1e-12, np.linalg.norm(normal_flat, axis=1, keepdims=True))
        base = self.vertices + 1
        self.out.writelines(f"v {x:.4f} {y:.4f} {z:.4f}\n" for x, y, z in flat)
        self.out.writelines(f"vn {x:.6f} {y:.6f} {z:.6f}\n" for x, y, z in normal_flat)
        if uv is not None:
            self.out.writelines(f"vt {u:.5f} {v:.5f}\n" for u, v in uv.reshape(-1, 2))
        for row in range(rows - 1):
            for col in range(columns - 1):
                if keep is not None and not keep[row, col]:
                    continue
                a = base + row * columns + col
                b, c, d = a + 1, a + columns, a + columns + 1
                for indices in ((a, b, c), (b, d, c)):
                    order = indices[::-1] if flip else indices
                    for face in _split_terrain_triangle(order, edge_vertices, base):
                        if uv is None:
                            self.out.write("f " + " ".join(f"{i}//{i}" for i in face) + "\n")
                        else:
                            self.out.write("f " + " ".join(f"{i}/{self.uv_count + i - base + 1}/{i}" for i in face) + "\n")
                        self.triangles += 1
        self.vertices += len(flat)
        if uv is not None:
            self.uv_count += len(flat)

    def clipped_patches(self, polygons, origin, flip):
        indices = {}
        vertices, normals, faces = [], [], []
        for polygon in polygons:
            face = []
            for point in polygon:
                key = tuple(np.round(point, 5))
                if key not in indices:
                    indices[key] = self.vertices + len(vertices) + 1
                    vertices.append(point[:3])
                    normals.append(point[3:])
                index = indices[key]
                if index not in face:
                    face.append(index)
            for i in range(1, len(face) - 1):
                triangle = (face[0], face[i], face[i + 1])
                faces.append(triangle[::-1] if flip else triangle)
        if not faces:
            return
        positions = np.asarray(vertices)
        self.out.writelines(f"v {x:.4f} {y:.4f} {z:.4f}\n"
                            for x, y, z in _world(positions[:, :2], positions[:, 2], origin))
        directions = np.asarray(normals)
        directions /= np.maximum(1e-12, np.linalg.norm(directions, axis=1, keepdims=True))
        self.out.writelines(f"vn {x:.6f} {y:.6f} {z:.6f}\n" for x, y, z in directions)
        self.out.writelines("f " + " ".join(f"{i}//{i}" for i in face) + "\n" for face in faces)
        self.vertices += len(vertices)
        self.triangles += len(faces)


def _world(xy, height, origin):
    return np.stack((xy[..., 0] - origin[0], height - origin[2], origin[1] - xy[..., 1]), axis=-1)


def _side(xy, station=None):
    tangent = np.gradient(xy, axis=0) if station is None else np.gradient(xy, station, axis=0)
    tangent /= np.maximum(1e-12, np.linalg.norm(tangent, axis=1, keepdims=True))
    return tangent[:, ::-1] * [1.0, -1.0]


def refine_road(route, focus_span):
    """Refine the open-road render and contact strip without changing saved chainage."""
    stations = route.station
    a, b = focus_span
    eligible = (stations[:-1] >= a) & (stations[1:] <= b)
    structures = np.r_[stations[route.tunnel | route.bridge], stations[[0, -1]]]
    distance, _ = cKDTree(structures[:, None]).query(((stations[:-1] + stations[1:]) * 0.5)[:, None])
    eligible &= distance > 9.0
    intervals = np.flatnonzero(eligible & (np.diff(stations) > 0.90))
    count = np.ceil(np.diff(stations)[intervals] / 0.76).astype(int)
    inserted = np.concatenate([np.linspace(stations[i], stations[i + 1], n + 1)[1:-1]
                               for i, n in zip(intervals, count)]) if len(intervals) else np.empty(0)
    if not len(inserted):
        return route
    refined = np.sort(np.r_[stations, inserted])
    xy = np.column_stack([np.interp(refined, stations, axis) for axis in route.xy.T])
    new = np.searchsorted(refined, inserted)
    tangent = np.gradient(route.xy, stations, axis=0)
    spline = CubicHermiteSpline(stations, route.xy, tangent)
    move = spline(inserted) - xy[new]
    distance = np.linalg.norm(move, axis=1)
    xy[new] += move * (0.32 / np.maximum(0.32, distance))[:, None]
    height = np.interp(refined, stations, route.elevation)
    height[new] = PchipInterpolator(stations, route.elevation)(inserted)
    parent = np.searchsorted(stations, refined, side="right") - 1
    return RoadStrip(xy, height, refined, np.interp(refined, stations, route.width),
                     route.bridge[parent], route.tunnel[parent], route.gallery[parent], route.crossfall_at(refined))


def _cross_section(offset, width, crossfall):
    if crossfall is None:
        return 0.075 * (1.0 - 2.0 * np.abs(offset) / width[:, None])
    return 0.075 + offset * np.where(offset < 0.0, crossfall[:, :1], crossfall[:, 1:])


def _road_ribbon(center, elevation, side, offset, width, origin, rise=0.0, crossfall=None):
    xy = center[:, None, :] + offset[:, :, None] * side[:, None, :]
    crown = _cross_section(offset, width, crossfall)
    return _world(xy, elevation[:, None] + crown + rise, origin)


def _clip_branch_end(points, uv, trunk, origin):
    # Trim penetrating junction geometry at the trunk edge so both meshes
    # contribute one driving surface. Preserve shallow merges and short arms.
    center = points.shape[1] // 2
    branch_station = np.abs(uv[:, center, 1] - uv[0, center, 1])
    reach = np.searchsorted(branch_station, 20.0, side="right")
    if branch_station[-1] < 28.0 or reach < 3:
        return points, uv
    anchor = origin[:2] + [points[0, center, 0], -points[0, center, 2]]
    start = trunk.xy[:-1]
    delta = np.diff(trunk.xy, axis=0)
    lengths_sq = np.einsum("ij,ij->i", delta, delta)
    fractions = np.clip(np.einsum("ij,ij->i", anchor - start, delta) / lengths_sq, 0.0, 1.0)
    projections = start + fractions[:, None] * delta
    distances = np.linalg.norm(projections - anchor, axis=1)
    main = int(np.argmin(distances))
    if (distances[main] > 1.25 or not 1 <= main < len(delta) - 1 or trunk.bridge[main] or trunk.tunnel[main]):
        return points, uv
    trunk_t = fractions[main]
    trunk_station = float((1 - trunk_t) * trunk.station[main] + trunk_t * trunk.station[main + 1])
    trunk_height = np.interp(trunk_station, trunk.station, trunk.elevation) - origin[2]
    if abs(points[0, center, 1] - trunk_height) > 0.5:
        return points, uv
    tangent = delta[main] / np.sqrt(lengths_sq[main])
    across = tangent[::-1] * [1.0, -1.0]
    branch = points[:reach, :, (0, 2)] * [1.0, -1.0] + origin[:2]
    relative = branch - projections[main]
    separation = relative @ across
    direction = np.sign(separation[-1, center] - separation[0, center])
    edge = np.interp(trunk_station, trunk.station, trunk.width) * 0.5
    gap = separation * direction - edge
    if abs(separation[-1, center] - separation[0, center]) < 4.0 or np.any(gap[0] > 0.15):
        return points, uv
    # Every width column must leave the trunk on the selected side.
    if np.any(np.max(gap, axis=0) < 0.0):
        return points, uv
    leaving = np.argmax(gap >= 0.0, axis=0)
    cap, cap_uv = points[0].copy(), uv[0].copy()
    for column, row in enumerate(leaving):
        if row > 0:
            t = -gap[row - 1, column] / (gap[row, column] - gap[row - 1, column])
            cap[column] = (1 - t) * points[row - 1, column] + t * points[row, column]
            cap_uv[column] = (1 - t) * uv[row - 1, column] + t * uv[row, column]
        position_xy = origin[:2] + [cap[column, 0], -cap[column, 2]]
        projected = trunk_station + (position_xy - projections[main]) @ tangent
        cap[column, 1] = np.interp(projected, trunk.station, trunk.elevation) - origin[2]
        if trunk.crossfall is not None:
            half_width = 0.5 * np.interp(projected, trunk.station, trunk.width)
            slope = np.interp(projected, trunk.station, trunk.crossfall[:, int(direction > 0)])
            cap[column, 1] += 0.075 + direction * half_width * slope
    after = int(leaving.max()) + 1
    # Retain the next complete road row and keep the original UV phase.
    return np.concatenate((cap[None], points[after:])), np.concatenate((cap_uv[None], uv[after:]))


def _group_runs(flags):
    edges = np.flatnonzero(np.diff(np.r_[False, flags, False]))
    return [(int(a), int(b)) for a, b in zip(edges[::2], edges[1::2])]


def _tunnel_limits(route):
    sections = _group_runs(route.tunnel & ~route.gallery) + _group_runs(route.gallery)
    for start, stop in sorted(sections):
        # The metadata may change at either side of an edge. Extend the loft
        # one sample over each portal so no uncovered seam remains above the deck.
        yield max(0, start - 1), min(len(route.xy), stop + 1)


def _gallery_uphill(route, side, start, stop, sample_heights):
    axis = route.xy[start:stop]
    normal = side[start:stop]
    difference = sample_heights(axis + normal * 12.0) - sample_heights(axis - normal * 12.0)
    return 1.0 if np.median(difference) >= 0.0 else -1.0


def _write_snow_gallery(writer, route, side, start, stop, origin, uphill):
    """Keep the avalanche shelter open to the valley, with a solid wall into the slope."""
    section = slice(start, stop)
    half = route.width[section] * 0.5 + TUNNEL_SIDE_M
    uphill_edge = uphill * half
    valley_edge = -uphill * (half + 0.40)
    offsets = np.column_stack((uphill_edge, uphill_edge, valley_edge, valley_edge, uphill_edge))
    levels = route.elevation[section, None] + np.array([-0.22, 5.28, 5.15, 5.71, 5.84])
    xy = route.xy[section, None, :] + side[section, None, :] * offsets[..., None]
    writer.patch(_world(xy, levels, origin), up=False, invert=uphill < 0.0)
    stations = route.station[section]
    length = stations[-1] - stations[0]
    count = max(2, int(np.ceil(length / 5.8)) + 1)
    for at in np.linspace(stations[0] + 0.40, stations[-1] - 0.40, count):
        axis = np.array([np.interp(at, stations, values) for values in route.xy[section].T])
        cross = np.array([np.interp(at, stations, values) for values in side[section].T])
        along = np.array([cross[1], -cross[0]])
        edge = np.interp(at, stations, valley_edge)
        plan = axis + cross * edge + np.array([-1.0, 1.0, 1.0, -1.0, -1.0])[:, None] * cross * 0.25
        plan += np.array([-1.0, -1.0, 1.0, 1.0, -1.0])[:, None] * along * 0.31
        grade = np.interp(at, stations, route.elevation[section])
        columns = np.broadcast_to(plan, (2, 5, 2))
        heights = np.broadcast_to(np.array([grade - 0.35, grade + 5.25])[:, None], (2, 5))
        # Encode local face position and height for painted hazard stripes.
        around = np.array([0.0, 0.50, 1.12, 1.62, 2.24])
        uv = np.stack(np.meshgrid(around, np.array([2.0, 7.60])), axis=-1)
        for face in range(4):
            writer.patch(_world(columns[:, face:face + 2], heights[:, face:face + 2], origin),
                         uv=uv[:, face:face + 2], up=False, invert=False)
    # Tie the roof into the visible column heads with a continuous edge beam.
    beam = np.column_stack((valley_edge - uphill * 0.24, valley_edge + uphill * 0.48,
                            valley_edge + uphill * 0.48))
    beam_h = route.elevation[section, None] + np.array([4.90, 4.93, 5.20])
    beam_xy = route.xy[section, None, :] + side[section, None, :] * beam[..., None]
    writer.patch(_world(beam_xy, beam_h, origin), up=False, invert=uphill < 0.0)


def _write_gallery_backfill(writer, route, side, start, stop, origin, tiles, tile_size, uphill):
    section = slice(start, stop)
    bank = np.array([0.0, 4.0, 9.0, 17.0, 28.0])
    offsets = uphill * (route.width[section, None] * 0.5 + TUNNEL_SIDE_M + bank)
    xy = route.xy[section, None, :] + side[section, None, :] * offsets[..., None]
    grade = _terrain_under(xy.reshape(-1, 2), tiles, tile_size, include_excavated=True).reshape(offsets.shape)
    slab = route.elevation[section, None] + 5.83
    grade = np.where(np.isfinite(grade), grade, route.elevation[section, None])
    height = grade + np.maximum(0.0, slab - grade) * (1.0 - bank / bank[-1]) ** 2
    height[:, 0] = slab[:, 0]
    height[:, -1] -= 0.12
    writer.patch(_world(xy, height, origin))


def _write_tunnel(writer, route, side_vectors, start, stop, origin):
    xy = route.xy[start:stop]
    if len(xy) < 2:
        return
    half_span = route.width[start:stop] * 0.5 + TUNNEL_SIDE_M
    horizontal = np.r_[-1.0, np.cos(ARCH_ANGLES), 1.0]
    vertical = np.r_[-0.22, 2.75 + 2.55 * np.sin(ARCH_ANGLES), -0.22]
    side_vectors = side_vectors[start:stop]
    points = xy[:, None, :] + side_vectors[:, None, :] * (half_span[:, None] * horizontal[None, :])[:, :, None]
    height = route.elevation[start:stop, None] + vertical[None, :]
    # Left-to-right loft forms inward-facing walls and ceiling.
    writer.patch(_world(points, height, origin), up=False, invert=True)
    for i, neighbor in ((0, 1), (-1, -2)):
        outward = xy[i] - xy[neighbor]
        outward /= np.linalg.norm(outward)
        side = side_vectors[i]
        collar_xy = points[i] + PORTAL_SPREAD_M * horizontal[:, None] * side
        # A continuous face around the opening and a return into the slope.
        collar_h = height[i] + PORTAL_CROWN_M * np.maximum(np.sin(np.r_[0.0, ARCH_ANGLES, 0.0]), 0.0)
        front = _world(collar_xy, collar_h, origin)
        edge = _world(points[i], height[i], origin)
        rear = _world(collar_xy - 1.8 * outward, collar_h, origin)
        writer.patch(np.stack((edge, front)), up=False, invert=i == 0)
        writer.patch(np.stack((front, rear)), up=False, invert=i == 0)


def write_tunnel_mesh(path, routes, sample_heights, origin):
    """Export structure shells separately so a winding fix does not require rebaking the road."""
    spans = []
    with ObjWriter(path) as output:
        for index, route in enumerate(routes):
            side = _side(route.xy, route.station)
            for start, stop in _tunnel_limits(route):
                gallery = bool(route.gallery[start:stop].any())
                if gallery:
                    uphill = _gallery_uphill(route, side, start, stop, sample_heights)
                    _write_snow_gallery(output, route, side, start, stop, origin, uphill)
                else:
                    _write_tunnel(output, route, side, start, stop, origin)
                item = {"route_index": index, "start_m": float(route.station[start]),
                        "end_m": float(route.station[stop - 1]),
                        "kind": "avalanche_gallery" if gallery else "tunnel"}
                if gallery:
                    item["uphill_side"] = uphill
                spans.append(item)
    if output.triangles == 0:
        path.unlink()
    return output.triangles, spans


def _write_tunnel_shoulders(writer, route, side, start, stop, origin):
    """Continue the asphalt from the lane edge through the lining foot."""
    first, last = max(0, start - 1), min(len(route.xy), stop + 1)
    span = slice(first, last)
    extension = np.full(last - first, TUNNEL_SIDE_M + 0.04)
    if first < start:
        extension[0] = 0.002
    if last > stop:
        extension[-1] = 0.002
    half = 0.5 * route.width[span]
    for edges in (np.column_stack((-half - extension, -half)), np.column_stack((half, half + extension))):
        section_grades = None if route.crossfall is None else route.crossfall[span]
        ribbon = _road_ribbon(route.xy[span], route.elevation[span], side[span], edges, route.width[span], origin,
                              crossfall=section_grades)
        uv = np.stack((3.5 + edges, np.broadcast_to(route.station[span, None], edges.shape)), axis=-1)
        writer.patch(ribbon, uv=uv)


def _clip_portal_polygon(polygon, plane, constant):
    """Keep the half-space at or above the plane, carrying normals through."""
    if len(polygon) < 3:
        return []
    distances = [p[0] * plane[0] + p[1] * plane[1] + p[2] * plane[2] - constant for p in polygon]
    if min(distances) >= -1e-8:
        return polygon
    if max(distances) <= 1e-8:
        return []
    pieces = []
    before = polygon[-1]
    d0 = distances[-1]
    for after, d1 in zip(polygon, distances):
        if (d0 < 0.0) != (d1 < 0.0):
            pieces.append(before + (after - before) * (d0 / (d0 - d1)))
        if d1 >= 0.0:
            pieces.append(after)
        before, d0 = after, d1
    return pieces


def _clip_portal_to_cell(face, x, y, spacing, heights, retained):
    polygon = face
    for plane, limit in (((1, 0, 0), x), ((-1, 0, 0), -x - spacing),
                         ((0, 1, 0), y), ((0, -1, 0), -y - spacing)):
        polygon = _clip_portal_polygon(polygon, plane, limit)
    if len(polygon) < 3:
        return
    if not retained:
        yield polygon
        return
    a, b, c, d = heights
    diagonal = x + y + spacing
    for side, base_x, base_y, high, sx, sy in (
        (-1, x, y, a, (b - a) / spacing, (c - a) / spacing),
        (1, x + spacing, y + spacing, d, (d - c) / spacing, (d - b) / spacing),
    ):
        half = _clip_portal_polygon(polygon, (side, side, 0), side * diagonal)
        # A visible cover needs at least 18 cm clearance above the existing
        # terrain. The base terrain fills the area where the cover tapers in.
        height_cut = high - sx * base_x - sy * base_y + 0.18
        exposed = _clip_portal_polygon(half, (-sx, -sy, 1), height_cut)
        if len(exposed) >= 3:
            yield exposed


def _write_exposed_portal_patch(writer, locations, surface, origin, tiles, tile_size):
    world = _world(locations, surface, origin)
    normals = _patch_normals(world)
    flip = np.median(normals[..., 1]) < 0.0
    if flip:
        normals = -normals
    samples = np.concatenate((locations, surface[..., None], normals), axis=-1)

    def fragments():
        rows, cols = surface.shape
        for row in range(rows - 1):
            for col in range(cols - 1):
                a, b = samples[row, col:col + 2]
                c, d = samples[row + 1, col:col + 2]
                for face in ([a, b, c], [b, d, c]):
                    low = np.min(face, axis=0)[:2]
                    high = np.max(face, axis=0)[:2]
                    tile_low, tile_high = np.floor(np.stack((low, high)) / tile_size).astype(int)
                    for ix in range(tile_low[0], tile_high[0] + 1):
                        for iy in range(tile_low[1], tile_high[1] + 1):
                            base = np.array([ix, iy]) * tile_size
                            tile = tiles.get((ix, iy))
                            if tile is None:
                                yield from _clip_portal_to_cell(face, *base, tile_size, (), False)
                                continue
                            _, height, mask = tile
                            count = len(height) - 1
                            step = tile_size / count
                            begin, end = np.clip(np.floor((np.stack((low, high)) - base) / step),
                                                 0, count - 1).astype(int)
                            for x in range(begin[0], end[0] + 1):
                                for y in range(begin[1], end[1] + 1):
                                    cell = base + np.array([x, y]) * step
                                    corners = height[y:y + 2, x:x + 2].reshape(-1)
                                    yield from _clip_portal_to_cell(face, *cell, step, corners,
                                                                    mask is None or mask[y, x])

    writer.clipped_patches(fragments(), origin, flip)


def _write_tunnel_cover(writer, route, side, start, stop, origin, tiles, tile_size):
    """Join the portal arch to the terrain above the excavation."""
    station = route.station[start:stop]
    if len(station) < 2:
        return
    portal_distance = np.minimum(station - station[0], station[-1] - station)
    portal_weight = np.clip(1.0 - portal_distance / 7.0, 0.0, 1.0)
    span = route.width[start:stop] * 0.5 + TUNNEL_SIDE_M
    # Stay just outside the lining. At each end these vertices coincide with the collar.
    half = span + np.maximum(0.10, PORTAL_SPREAD_M * portal_weight)
    arch_x = half[:, None] * np.cos(ARCH_ANGLES)[None, :]
    wing = np.array([2.2, 3.8, 6.2, 9.0, 12.5, 17.0, 22.0, 28.0])
    offsets = np.concatenate((-half[:, None] - wing[None, ::-1],
                              arch_x, half[:, None] + wing[None, :]), axis=1)
    points = route.xy[start:stop, None, :] + side[start:stop, None, :] * offsets[..., None]
    grade = _terrain_under(points.reshape(-1, 2), tiles, tile_size, include_excavated=True).reshape(offsets.shape)
    arch = route.elevation[start:stop, None] + 2.75 + (
        2.55 + np.maximum(0.22, PORTAL_CROWN_M * portal_weight))[:, None] * np.sin(ARCH_ANGLES)
    core = slice(len(wing), len(wing) + len(ARCH_ANGLES))
    elevation = np.maximum(grade[:, core] - 0.20, arch)
    elevation[[0, -1]] = arch[[0, -1]]
    springline = route.elevation[start:stop, None] + 2.75
    wing_join = (1.0 - np.clip(wing / wing[-1], 0.0, 1.0)) ** 2
    left = grade[:, :len(wing)]
    right = grade[:, -len(wing):]
    left = left + np.maximum(0.0, springline - left) * wing_join[None, ::-1]
    right = right + np.maximum(0.0, springline - right) * wing_join[None, :]
    surface = np.concatenate((left, elevation, right), axis=1)
    surface[:, [0, -1]] -= 0.14
    # If a wing reaches the package boundary, keep the rest of the cap valid.
    surface = np.where(np.isfinite(surface), surface, springline - 2.75)
    _write_exposed_portal_patch(writer, points, surface, origin, tiles, tile_size)
    for end, direction in ((0, -1.0), (-1, 1.0)):
        approach = station[end] + direction * np.array([0.0, 0.75, 1.6, 2.8, 4.2, 6.0])
        approach = np.clip(approach, route.station[0], route.station[-1])
        if np.unique(approach).size < 2:
            continue
        approach = np.unique(approach) if direction > 0 else np.unique(approach)[::-1]
        center = np.column_stack([np.interp(approach, route.station, axis) for axis in route.xy.T])
        cross = np.column_stack([np.interp(approach, route.station, axis) for axis in side.T])
        road = np.interp(approach, route.station, route.elevation)
        edge = np.interp(approach, route.station, route.width) * 0.5 + TUNNEL_SIDE_M
        progress = np.abs(approach - station[end]) / abs(approach[-1] - station[end])
        envelope = 1.0 - progress**2 * (3.0 - 2.0 * progress)
        for sign, wing_slice in ((-1.0, slice(0, core.start + 1)), (1.0, slice(core.stop - 1, None))):
            margin = np.abs(offsets[end, wing_slice])[None, :]
            lateral = np.maximum(margin, edge[:, None] + 0.06)
            locations = center[:, None, :] + cross[:, None, :] * (sign * lateral[..., None])
            locations[0] = points[end, wing_slice]
            floor = _terrain_under(locations.reshape(-1, 2), tiles, tile_size,
                                   include_excavated=True).reshape(lateral.shape)
            floor = np.where(np.isfinite(floor), floor, road[:, None] - 0.80)
            crown = surface[end, wing_slice]
            ramp = floor - 0.16 + envelope[:, None] * (crown - floor[0] + 0.16)
            _write_exposed_portal_patch(writer, locations, ramp, origin, tiles, tile_size)
            inner = -1 if sign < 0 else 0
            foot = np.minimum(floor[:, inner] - 0.25, road - 0.72)
            return_wall = np.stack((_world(locations[:, inner], foot, origin),
                                    _world(locations[:, inner], ramp[:, inner], origin)), axis=1)
            inward = np.array([-sign * cross[0, 0], 0.0, sign * cross[0, 1]])
            invert = np.dot(_patch_normals(return_wall).mean(axis=(0, 1)), inward) < 0.0
            writer.patch(return_wall, up=False, invert=invert)


def _interpolated_ribbon(route, side, stations, lateral, origin, thickness):
    center = np.column_stack([np.interp(stations, route.station, axis) for axis in route.xy.T])
    elevation = np.interp(stations, route.station, route.elevation)
    width = np.interp(stations, route.station, route.width)
    normals = np.column_stack([np.interp(stations, route.station, axis) for axis in side.T])
    offset = np.repeat(lateral[:, None], 2, axis=1) + [-thickness * 0.5, thickness * 0.5]
    return _road_ribbon(center, elevation, normals, offset, width, origin, rise=0.014,
                        crossfall=route.crossfall_at(stations))


def _straight_dash(route, stations, origin):
    center = np.column_stack([np.interp(stations, route.station, axis) for axis in route.xy.T])
    fraction = (stations - stations[0]) / (stations[-1] - stations[0])
    direction = center[-1] - center[0]
    chord = center[0] + fraction[:, None] * direction
    cross = direction[::-1] * [1.0, -1.0] / max(0.01, np.linalg.norm(direction))
    points = chord[:, None, :] + cross[None, None, :] * np.array([-0.055, 0.055])[None, :, None]
    deck = np.interp(stations, route.station, route.elevation)
    width = np.interp(stations, route.station, route.width)
    relative = points - center[:, None, :]
    lateral = np.linalg.norm(relative, axis=-1) if route.crossfall is None else relative @ cross
    height = deck[:, None] + _cross_section(lateral, width, route.crossfall_at(stations)) + 0.014
    return _world(points, height, origin)


def _strip_stations(station, start, end):
    first = np.searchsorted(station, start, side="right")
    last = np.searchsorted(station, end, side="left")
    return np.r_[start, station[first:last], end]


def _write_markings(writer, route, side, origin, first=False):
    # Material geometry is separate from the wheel collider. The OSM export
    # supplies widths; painted widths and dash cadence are visualization defaults.
    start, end = route.station[[0, -1]]
    junction_pad = 0.0 if first else 14.0
    for a in np.arange(start + junction_pad, end - junction_pad, 11.0):
        b = min(a + 4.1, end - junction_pad)
        if b - a < 0.5:
            continue
        values = _strip_stations(route.station, a, b)
        if np.interp((a + b) * 0.5, route.station, route.width) < 5.2:
            continue
        writer.patch(_straight_dash(route, values, origin))
    for i, j in _group_runs(route.width >= 6.5):
        lo = max(route.station[i], start + junction_pad)
        hi = min(route.station[j - 1], end - junction_pad)
        if hi - lo < 5.0:
            continue
        for at in np.arange(lo, hi, 280.0):
            stop = min(at + 280.0, hi)
            if stop - at < 0.2:
                continue
            sample = _strip_stations(route.station, at, stop)
            margin = np.interp(sample, route.station, route.width) * 0.5 - 0.22
            for sign in (-1.0, 1.0):
                writer.patch(_interpolated_ribbon(route, side, sample, sign * margin, origin, 0.095))


def _cells(xy, size):
    return np.floor(xy / size).astype(np.int64)


def _group_samples(samples, size):
    buckets = defaultdict(list)
    for i, cell in enumerate(_cells(samples[:, :2], size)):
        buckets[tuple(cell)].append(i)
    return {key: samples[indices] for key, indices in buckets.items()}


def _select_cells(routes, tile_size, radius, portals):
    tile_level = {}
    reach = int(np.ceil(radius / tile_size)) + 1
    neighbors = np.array([(x, y) for x in range(-reach, reach + 1) for y in range(-reach, reach + 1)])
    for route in routes:
        probes = np.r_[np.arange(route.station[0], route.station[-1], 40.0), route.station[-1]]
        points = np.column_stack([np.interp(probes, route.station, axis) for axis in route.xy.T])
        for point, base in zip(points, _cells(points, tile_size)):
            candidates = base + neighbors
            mins = candidates * tile_size
            distance = np.linalg.norm(np.maximum(0.0, np.maximum(mins - point, point - mins - tile_size)), axis=1)
            for candidate, separation in zip(candidates[distance <= radius], distance[distance <= radius]):
                key = tuple(candidate)
                level = 1 if separation < 130.0 else 2 if separation < 560.0 else 4
                tile_level[key] = min(tile_level.get(key, 4), level)
    for points in portals:
        for point in points[:, :2]:
            for key in _cells(np.array([point + [x, y] for x in (-18.0, 18.0) for y in (-18.0, 18.0)]), tile_size):
                tile_level[tuple(key)] = 0.25
    return tile_level


def _nearest(points, samples):
    distances = np.full(len(points), np.inf)
    indices = np.zeros(len(points), dtype=np.int64)
    if not len(samples):
        return distances, indices
    # Only one sparse tile neighborhood hits this search, with a bound on
    # each temporary matrix even near a dense switchback or junction.
    stride = max(32, min(256, 200_000 // len(samples)))
    for begin in range(0, len(points), stride):
        section = slice(begin, begin + stride)
        delta = points[section, None, :] - samples[None, :, :2]
        distance_sq = np.einsum("ijk,ijk->ij", delta, delta)
        nearest = np.argmin(distance_sq, axis=1)
        distances[section] = np.sqrt(distance_sq[np.arange(len(nearest)), nearest])
        indices[section] = nearest
    return distances, indices


def _area_samples(samples, cell, grid_size, padding):
    lo = np.asarray(cell) * grid_size - padding
    hi = lo + grid_size + 2 * padding
    start, stop = _cells(np.array([lo, hi]), grid_size)
    groups = [samples[(x, y)] for x in range(start[0], stop[0] + 1) for y in range(start[1], stop[1] + 1)
              if (x, y) in samples]
    if not groups:
        return np.empty((0, 5))
    values = np.concatenate(groups)
    return values[np.all((values[:, :2] >= lo) & (values[:, :2] <= hi), axis=1)]


def _tile_terrain(cell, tile_size, count, sample_heights, road_samples, portal_samples):
    spacing = tile_size / count
    x = cell[0] * tile_size + np.arange(count + 1) * spacing
    y = cell[1] * tile_size + np.arange(count + 1) * spacing
    east, north = np.meshgrid(x, y)
    xy = np.stack((east, north), axis=-1)
    height = np.asarray(sample_heights(xy.reshape(-1, 2)), dtype=np.float64).reshape(east.shape)
    if not np.isfinite(height).all():
        raise ValueError(f"DEM missing or invalid at corridor tile {cell}")
    local_road = _area_samples(road_samples, cell, tile_size, 65.0)
    if len(local_road):
        distance, match = _nearest(xy.reshape(-1, 2), local_road)
        nearest = local_road[match].reshape(*east.shape, local_road.shape[1])
        distance = distance.reshape(east.shape)
        mountain = nearest[..., 5]
        shoulder = nearest[..., 3] * 0.5 + spacing * (0.83 - 0.33 * mountain)
        grade_distance = 27.0 - 15.0 * mountain
        coverage = np.clip((shoulder + grade_distance - distance) / grade_distance, 0.0, 1.0)
        coverage = np.where(nearest[..., 4] > 0.0, 0.0, coverage)
        blend = coverage * coverage * (3.0 - 2.0 * coverage)
        height += blend * (nearest[..., 2] - 0.43 - height)
    keep = None
    local_portals = _area_samples(portal_samples, cell, tile_size, 17.0)
    if len(local_portals):
        centers = (xy[:-1, :-1] + xy[1:, 1:]) * 0.5
        ground = 0.25 * (height[:-1, :-1] + height[1:, :-1] + height[:-1, 1:] + height[1:, 1:])
        distance, match = _nearest(centers.reshape(-1, 2), local_portals)
        nearest = local_portals[match]
        relative = ground.ravel() - nearest[:, 2]
        portal_hole = (distance < nearest[:, 3] * 0.5 + 1.0 + spacing * 0.45) & (relative > -0.75) & (relative < 5.85)
        keep = ~portal_hole.reshape(ground.shape)
    return xy, height, keep


def _match_edge(height, neighbor, axis, sign):
    edge = 0 if sign < 0 else -1
    other_edge = -1 if sign < 0 else 0
    source = neighbor[:, other_edge] if axis == 0 else neighbor[other_edge, :]
    target = height[:, edge] if axis == 0 else height[edge, :]
    target[:] = np.interp(np.linspace(0.0, 1.0, len(target)), np.linspace(0.0, 1.0, len(source)), source)


def _stitch(height, neighbor, axis, sign):
    if neighbor is not None and neighbor.shape[axis] < height.shape[axis]:
        _match_edge(height, neighbor, axis, sign)


def _landscape_tiles(near_tiles, tile_size, radius, sample_heights):
    near_cells = np.array(list(near_tiles))
    reach = int(np.ceil(radius / tile_size))
    left, bottom = near_cells.min(axis=0) - reach
    right, top = near_cells.max(axis=0) + reach
    columns, rows = np.meshgrid(np.arange(left, right + 1), np.arange(bottom, top + 1))
    candidates = np.column_stack((columns.ravel(), rows.ravel()))
    distances, _ = cKDTree(near_cells).query(candidates)
    outer = (distances > 0.0) & (distances <= radius / tile_size)
    outer_cells = candidates[outer]
    center_elevation = sample_heights((outer_cells + 0.5) * tile_size)

    # Give the first ring at least the resolution of every adjoining terrain edge.
    # The existing collision tiles are the seam authority and remain unmodified.
    boundary = []
    by_resolution = defaultdict(list)
    for (x, y), distance, elevation in zip(outer_cells, distances[outer], center_elevation):
        neighbors = [near_tiles[(x + dx, y + dy)][1] for dx, dy in TILE_NEIGHBORS
                     if (x + dx, y + dy) in near_tiles]
        # Retain mountain ridges and cirques between the corridor and skyline.
        quads = 8 if elevation >= 1550.0 and distance * tile_size <= 3840.0 else 4
        if distance * tile_size > 3840.0 and elevation < 1550.0:
            quads = 2
        if neighbors:
            quads = max(quads, max(len(height) - 1 for height in neighbors))
            boundary.append((x, y))
        by_resolution[quads].append((x, y))

    tiles = {}
    for quads, keys in by_resolution.items():
        offsets = np.linspace(0.0, tile_size, quads + 1)
        local_grid = np.stack(np.meshgrid(offsets, offsets), axis=-1)
        coordinates = np.asarray(keys)[:, None, None, :] * tile_size + local_grid
        heights = sample_heights(coordinates.reshape(-1, 2)).reshape(coordinates.shape[:-1])
        if not np.isfinite(heights).all():
            raise ValueError("Invalid DEM elevations for the distant landscape")
        tiles.update(zip(keys, zip(coordinates, heights)))

    seam_corners = {}
    for (x, y), (_, height, _) in near_tiles.items():
        for a, b in ((0, 0), (0, 1), (1, 0), (1, 1)):
            seam_corners[x + a, y + b] = height[-b, -a]
    for x, y in boundary:
        _, height = tiles[(x, y)]
        for dx, dy in TILE_NEIGHBORS:
            neighbor = near_tiles.get((x + dx, y + dy))
            if neighbor is not None:
                _match_edge(height, neighbor[1], 0 if dx else 1, dx or dy)
    for (x, y), (_, height) in tiles.items():
        for a, b in ((0, 0), (0, 1), (1, 0), (1, 1)):
            if (x + a, y + b) in seam_corners:
                height[-b, -a] = seam_corners[x + a, y + b]
    for (x, y), (_, height) in tiles.items():
        for dx, dy in TILE_NEIGHBORS:
            neighbor = tiles.get((x + dx, y + dy))
            _stitch(height, None if neighbor is None else neighbor[1], 0 if dx else 1, dx or dy)
    return tiles


def _tighten_edge(first, second):
    # Both were already stitched before the clearance cut. Keep the lower
    # envelope so a seam repair never raises any of the constrained facets.
    coarse, fine = (first, second) if len(first) <= len(second) else (second, first)
    factor = (len(fine) - 1) // (len(coarse) - 1)
    coarse[:] = np.minimum(coarse, fine[::factor])
    samples = np.arange(len(fine)) / factor
    intrusion = np.interp(samples, np.arange(len(coarse)), coarse) - fine
    affected = intrusion > 1e-8
    left = np.minimum(samples[affected].astype(int), len(coarse) - 2)
    original = coarse.copy()
    np.minimum.at(coarse, left, original[left] - intrusion[affected])
    np.minimum.at(coarse, left + 1, original[left + 1] - intrusion[affected])
    fine[:] = np.interp(samples, np.arange(len(coarse)), coarse)


def _sync_terrain_tiles(tiles):
    for (x, y), (_, height, _) in tiles.items():
        for dx, dy in ((1, 0), (0, 1)):
            other = tiles.get((x + dx, y + dy))
            if other is not None:
                first = height[:, -1] if dx else height[-1, :]
                second = other[1][:, 0] if dx else other[1][0, :]
                _tighten_edge(first, second)
    corners = {}
    for (x, y), (_, height, _) in tiles.items():
        for a, b in ((0, 0), (0, 1), (1, 0), (1, 1)):
            index = (-b, -a)
            key = (x + a, y + b)
            corners[key] = min(corners.get(key, np.inf), height[index])
    for (x, y), (_, height, _) in tiles.items():
        for a, b in ((0, 0), (0, 1), (1, 0), (1, 1)):
            height[-b, -a] = corners[x + a, y + b]
    # Repair the fine edge after sharing the lowered corner vertices.
    for (x, y), (_, height, _) in tiles.items():
        for dx, dy in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            other = tiles.get((x + dx, y + dy))
            _stitch(height, None if other is None else other[1], 0 if dx else 1, dx or dy)


def _terrain_normals(heights, tile_size):
    """Share lighting slopes across stitched terrain edges at either resolution."""
    normals = {}
    corners = defaultdict(list)
    for (x, y), height in heights.items():
        spacing = tile_size / (len(height) - 1)
        north, east = np.gradient(height, spacing)
        normal = np.stack((-east, np.ones_like(height), north), axis=-1)
        normals[x, y] = normal
        for col, row in ((0, 0), (1, 0), (0, 1), (1, 1)):
            corners[x + col, y + row].append(normal[-row, -col].copy())
    corners = {cell: np.mean(samples, axis=0) for cell, samples in corners.items()}
    for (x, y), height in heights.items():
        normal = normals[x, y]
        for col, row in ((0, 0), (1, 0), (0, 1), (1, 1)):
            normal[-row, -col] = corners[x + col, y + row]
        for dx, dy in ((1, 0), (0, 1)):
            neighbor = heights.get((x + dx, y + dy))
            if neighbor is None:
                continue
            other_normal = normals[x + dx, y + dy]
            count = min(len(height), len(neighbor))
            spacing = tile_size / (count - 1)
            stride = (len(height) - 1) // (count - 1)
            other_stride = (len(neighbor) - 1) // (count - 1)
            if dx:
                edge, first, second = height[:, -1], height[:, -1 - stride], neighbor[:, other_stride]
                target, other_target = normal[:, -1], other_normal[:, 0]
            else:
                edge, first, second = height[-1, :], height[-1 - stride, :], neighbor[other_stride, :]
                target, other_target = normal[-1, :], other_normal[0, :]
            along = np.gradient(edge[::stride], spacing)
            across = (second[::other_stride] - first[::stride]) / (2.0 * spacing)
            east, north = (across, along) if dx else (along, across)
            shared = np.stack((-east, np.ones(count), north), axis=-1)
            shared[0] = corners[x + dx, y + dy]
            shared[-1] = corners[x + 1, y + 1]
            positions = np.arange(count)
            for output, factor in ((target, stride), (other_target, other_stride)):
                for axis in (0, 2):
                    output[:, axis] = np.interp(np.arange(len(output)) / factor, positions, shared[:, axis])
    return normals


def _deck_samples(routes, *, intermediate=False):
    values = []
    for route in routes:
        offsets = route.width[:, None] * np.linspace(-0.5, 0.5, 5)[None, :]
        xy = route.xy[:, None, :] + offsets[:, :, None] * _side(route.xy, route.station)[:, None, :]
        crown = _cross_section(offsets, route.width, route.crossfall)
        height = route.elevation[:, None] + crown
        covered = np.broadcast_to(route.tunnel[:, None], height.shape)
        rows = np.dstack((xy, height, covered))
        values.append(rows.reshape(-1, 4))
        if intermediate:
            for fraction in (0.25, 0.50, 0.75):
                middle = (1.0 - fraction) * rows[:-1] + fraction * rows[1:]
                middle[..., 3] = covered[:-1] | covered[1:]
                values.append(middle.reshape(-1, 4))
    return np.concatenate(values)


def _triangle_heights(cell, tile_size, height, samples):
    steps = height.shape[0] - 1
    units = (samples[:, :2] - np.array(cell) * tile_size) * (steps / tile_size)
    xy = np.clip(np.floor(units).astype(int), 0, steps - 1)
    x, y = xy.T
    u, v = np.clip(units - xy, 0.0, 1.0).T
    upper = u + v > 1.0
    a, b, c, d = height[y, x], height[y, x + 1], height[y + 1, x], height[y + 1, x + 1]
    elevation = np.where(upper, (1.0 - v) * b + (1.0 - u) * c + (u + v - 1.0) * d,
                         (1.0 - u - v) * a + u * b + v * c)
    return elevation, x, y, upper


def _terrain_under(points, tiles, tile_size, *, include_excavated=False):
    groups = defaultdict(list)
    for i, cell in enumerate(_cells(points, tile_size)):
        groups[tuple(cell)].append(i)
    surface = np.full(len(points), np.nan)
    for cell, indices in groups.items():
        tile = tiles.get(cell)
        if tile is None:
            continue
        _, height, keep = tile
        elevation, x, y, _ = _triangle_heights(cell, tile_size, height, points[indices])
        surface[indices] = elevation if keep is None or include_excavated else np.where(keep[y, x], elevation, np.nan)
    return surface


def _in_span(stations, span):
    if span is None:
        return np.zeros(stations.shape, dtype=bool)
    return (stations >= span[0]) & (stations <= span[1])


def _write_verges(writer, routes, tiles, tile_size, origin, focus_span, alpine_span):
    centers = np.concatenate([route.xy for route in routes])
    radii = 0.5 * np.concatenate([route.width for route in routes])
    stations = np.concatenate([route.station for route in routes])
    owners = np.repeat(np.arange(len(routes)), [len(route.xy) for route in routes])
    tree = cKDTree(centers)
    trunk = cKDTree(routes[0].xy)
    k = min(24, len(centers))
    cross = np.array([0.0, 0.30, 0.66, 1.0])
    blend = cross**2 * (3.0 - 2.0 * cross)
    length = 0.0
    for index, route in enumerate(routes):
        side = _side(route.xy, route.station)
        half = route.width * 0.5
        eligible = ~(route.bridge | route.tunnel)
        focus = _in_span(route.station, focus_span if index == 0 else None)
        alpine = _in_span(route.station, alpine_span if index == 0 else None)
        if index != 0:
            endpoint_gaps, _ = trunk.query(route.xy[[0, -1]])
            # Branches meeting the main route can be trimmed when exporting asphalt.
            # Give their verge tips the same junction clearance before tapering in.
            if endpoint_gaps[0] <= 2.0:
                eligible &= route.station - route.station[0] >= 24.0
            if endpoint_gaps[1] <= 2.0:
                eligible &= route.station[-1] - route.station >= 24.0
        for sign in (-1.0, 1.0):
            wave = 0.12 * np.sin(route.station * 0.075 + sign * 2.1) + 0.18 * np.sin(route.station * 0.018)
            width = np.clip(route.width * 0.27 + 0.30 + wave, 1.4, 2.6)
            edge = route.xy + half[:, None] * sign * side
            outer = route.xy + (half + width)[:, None] * sign * side
            # Hide the verge where another carriageway or a tight switchback enters it.
            clear = eligible.copy()
            for probe in (edge, 0.5 * (edge + outer), outer):
                gaps, near = tree.query(probe, k=k)
                distinct = (owners[near] != index) | (np.abs(stations[near] - route.station[:, None]) > 12.0)
                clear &= ~np.any(distinct & (gaps < radii[near] + 0.65), axis=1)
            ground_at_edge = _terrain_under(edge, tiles, tile_size)
            ground_at_outer = _terrain_under(outer, tiles, tile_size)
            edge_grade = route.elevation
            if route.crossfall is not None:
                edge_grade = route.elevation + 0.075 + sign * half * route.crossfall[:, int(sign > 0)]
            clear &= np.isfinite(ground_at_edge) & np.isfinite(ground_at_outer)
            clear &= np.abs(ground_at_outer - edge_grade) < np.where(focus, 3.2, 1.65)
            width_scale = np.zeros(len(clear))
            for a, b in _group_runs(clear):
                s = route.station[a:b]
                taper = np.clip(np.minimum(s - s[0], s[-1] - s) / 11.0, 0.0, 1.0)
                # Retain a small width at the tip to avoid degenerate triangles.
                width_scale[a:b] = 0.055 + 0.945 * taper**2 * (3.0 - 2.0 * taper)
            offsets = width[:, None] * width_scale[:, None] * cross
            xy = edge[:, None, :] + offsets[..., None] * sign * side[:, None, :]
            ground = _terrain_under(xy.reshape(-1, 2), tiles, tile_size).reshape(offsets.shape)
            clear &= np.isfinite(ground).all(axis=1)
            # Start at the asphalt crown edge, then follow the existing ground.
            # Both the profile and material approach bare earth at the fringe.
            lip = edge_grade - ground_at_edge - 0.003
            # Keep the outer triangles clear of the independently triangulated ground.
            heights = ground + lip[:, None] * (1.0 - blend) + 0.042 * blend
            uv = np.stack((np.broadcast_to(cross, offsets.shape),
                           np.broadcast_to(route.station[:, None], offsets.shape)), axis=-1)
            for a, b in _group_runs(clear):
                if b - a >= 2:
                    writer.patch(_world(xy[a:b], heights[a:b], origin), uv=uv[a:b])
                    length += route.station[b - 1] - route.station[a]
            # A narrow buried edge closes exposed road margins when the broader verge tapers out.
            inner = edge - sign * side * 0.020
            toe = edge + sign * side * 0.28
            toe_ground = _terrain_under(toe, tiles, tile_size)
            seal = focus & eligible & np.isfinite(toe_ground) & (toe_ground < edge_grade - 0.045)
            toe_height = np.minimum(toe_ground - 0.055, edge_grade - 0.22)
            for a, b in _group_runs(seal):
                if b - a < 2:
                    continue
                locations = np.stack((inner[a:b], toe[a:b]), axis=1)
                heights = np.column_stack((edge_grade[a:b] - 0.024, toe_height[a:b]))
                seal_uv = np.stack((np.broadcast_to([0.04, 0.78], heights.shape),
                                    np.broadcast_to(route.station[a:b, None], heights.shape)), axis=-1)
                writer.patch(_world(locations, heights, origin), uv=seal_uv)
            # Give an exposed alpine approach a continuous battered bank. End it
            # on the sampled terrain and keep open space under mapped bridge spans.
            if np.any(alpine):
                rise = np.where(np.isfinite(ground_at_outer), edge_grade - ground_at_outer, 0.0)
                bank_width = np.clip(rise * 1.55, 2.8, 8.0)
                bank_xy = edge[:, None, :] + sign * side[:, None, :] * bank_width[:, None, None] * cross[None, :, None]
                bank_ground = _terrain_under(bank_xy.reshape(-1, 2), tiles, tile_size).reshape(-1, len(cross))
                bank = alpine & eligible & np.isfinite(bank_ground).all(axis=1)
                # The existing narrow verge already supports sections where the road meets the hillside.
                bank &= ~clear & (edge_grade - bank_ground[:, 0] > 0.055)
                for probe in (bank_xy[:, 1], bank_xy[:, 2], bank_xy[:, 3]):
                    gaps, near = tree.query(probe, k=k)
                    distinct = (owners[near] != index) | (np.abs(stations[near] - route.station[:, None]) > 12.0)
                    bank &= ~np.any(distinct & (gaps < radii[near] + 0.65), axis=1)
                for a, b in _group_runs(bank):
                    if b - a < 2:
                        continue
                    profile = bank_ground[a:b]
                    drop = edge_grade[a:b] - profile[:, 0]
                    bank_height = profile + (drop[:, None] - 0.014) * (1.0 - blend) + 0.026 * blend
                    writer.patch(_world(bank_xy[a:b], bank_height, origin), uv=uv[a:b])
    return float(length)


def _guard_decks(tiles, roads, tile_size, *, only_tunnels=False):
    cuts, tunnel_cells = 0, 0
    peak = 0.0
    for cell, (_, height, keep) in tiles.items():
        samples = _area_samples(roads, cell, tile_size, 0.0)
        if not len(samples):
            continue
        elevation, x, y, upper = _triangle_heights(cell, tile_size, height, samples)
        relative = elevation - samples[:, 2]
        covered = samples[:, 3] != 0.0
        present = np.ones(len(x), bool) if keep is None else keep[y, x]
        intrusion = covered & present & (relative > -0.07) & (relative < 5.60)
        if np.any(intrusion):
            if keep is None:
                keep = np.ones((height.shape[0] - 1, height.shape[1] - 1), bool)
            before = np.count_nonzero(keep)
            keep[y[intrusion], x[intrusion]] = False
            tunnel_cells += int(before - np.count_nonzero(keep))
            tiles[cell] = tiles[cell][:2] + (keep,)
            present &= keep[y, x]
        if only_tunnels:
            continue
        road = present & ~covered
        need = road & (relative > -0.12)
        if not np.any(need):
            continue
        downward = relative[need] + 0.12
        cuts += len(downward)
        peak = max(peak, float(relative[need].max()))
        x, y, upper = x[need], y[need], upper[need]
        original = height.copy()
        for xx, yy in ((x + 1, y), (x, y + 1), (x + upper, y + upper)):
            np.minimum.at(height, (yy, xx), original[yy, xx] - downward)
    return cuts, peak, tunnel_cells


def _merge_road_samples(routes, exposed_deck_span=None, alpine_span=None):
    samples = []
    for i, route in enumerate(routes):
        separates_from_ground = route.bridge | route.tunnel
        if i == 0 and exposed_deck_span is not None:
            first, last = exposed_deck_span
            separates_from_ground |= (route.station >= first) & (route.station <= last)
        mountain = np.zeros(len(route.station))
        if i == 0 and alpine_span:
            first, last = alpine_span
            ramp = np.clip(np.minimum(route.station - first + 200.0, last + 200.0 - route.station) / 200.0, 0.0, 1.0)
            mountain = ramp**2 * (3.0 - 2.0 * ramp)
        samples.append(np.column_stack((route.xy, route.elevation, route.width, separates_from_ground, mountain)))
    return np.concatenate(samples)


def _portal_samples(routes):
    portals = []
    for route in routes:
        values = np.column_stack((route.xy, route.elevation, route.width, route.bridge))
        for start, stop in _tunnel_limits(route):
            station = route.station[start:stop]
            mask = (station - station[0] <= 19.0) | (station[-1] - station <= 19.0)
            portals.append(values[start:stop][mask])
    return portals


def _write_excavation(writer, cell, xy, height, keep, tunnel_decks, tile_size, origin):
    """Close the excavated footprint independently of the continuous mountain above it."""
    rows, cols = np.where(~keep)
    if not len(rows):
        return 0
    samples = _area_samples(tunnel_decks, cell, tile_size, 30.0)
    if not len(samples):
        raise ValueError(f"Tunnel excavation without a deck in tile {cell}")
    bed = height.copy()
    centers = (xy[rows, cols] + xy[rows + 1, cols + 1]) * 0.5
    _, nearest = _nearest(centers, samples)
    floor = samples[nearest, 2] - 0.85
    for dx, dy in ((0, 0), (1, 0), (0, 1), (1, 1)):
        np.minimum.at(bed, (rows + dy, cols + dx), floor)
    y0, y1 = rows.min(), rows.max() + 2
    x0, x1 = cols.min(), cols.max() + 2
    writer.patch(_world(xy[y0:y1, x0:x1], bed[y0:y1, x0:x1], origin),
                 keep=~keep[y0:y1 - 1, x0:x1 - 1])
    for (dy, dx), corners in (
        ((-1, 0), ((0, 1), (0, 0))), ((1, 0), ((1, 0), (1, 1))),
        ((0, -1), ((0, 0), (1, 0))), ((0, 1), ((1, 1), (0, 1))),
    ):
        adjacent_y, adjacent_x = rows + dy, cols + dx
        inside = ((adjacent_y >= 0) & (adjacent_y < keep.shape[0])
                  & (adjacent_x >= 0) & (adjacent_x < keep.shape[1]))
        for row, col, ny, nx in zip(rows[inside], cols[inside], adjacent_y[inside], adjacent_x[inside]):
            if not keep[ny, nx]:
                continue
            indices = tuple(np.asarray(corners).T + [[row], [col]])
            if np.max(height[indices] - bed[indices]) < 0.015:
                continue
            edge_xy = xy[indices]
            probes = edge_xy[0] + np.linspace(0.0, 1.0, 9)[:, None] * (edge_xy[1] - edge_xy[0])
            if _nearest(probes, samples)[0].min() < 1.65:
                # The lining closes this edge visually and provides the collision wall.
                continue
            top = _world(edge_xy, height[indices], origin)
            bottom = _world(edge_xy, bed[indices], origin)
            writer.patch(np.stack((top, bottom)), up=False, invert=True)
    return len(rows)


def write_corridor(output, routes, sample_heights, origin, *, terrain_step=30.0, tile_size=480.0,
                   radius=1100.0, landscape_radius=0.0, verges_enabled=False, potholes=(),
                   exposed_deck_span=None, sample_terrain=None, focus_span=None, alpine_span=None,
                   refine_curvature=False, terrain_focus=()):
    """Export separate collider-compatible meshes from `RoadStrip` and a DEM sampler."""
    output = Path(output)
    output.mkdir(parents=True, exist_ok=True)
    if not routes or terrain_step <= 0.0 or tile_size <= 0.0 or radius < 200.0:
        raise ValueError("Missing routes or invalid corridor terrain spacing")
    quads = round(tile_size / terrain_step)
    if quads < 4 or quads % 4:
        raise ValueError("tile_size / terrain_step must be a multiple of four")
    origin = np.asarray(origin, dtype=np.float64)
    terrain_height = sample_terrain or sample_heights
    damage_patches = []
    if potholes:
        main = routes[0]
        offsets = main.width[:, None] * np.linspace(-0.5, 0.5, 5)[None, :]
        base = _road_ribbon(main.xy, main.elevation, _side(main.xy, main.station), offsets, main.width, origin,
                            crossfall=main.crossfall)
        damage_patches = list(road_patches(main.station, main.width, base, potholes))
    portal_points = _portal_samples(routes)
    road_samples = _group_samples(_merge_road_samples(routes, exposed_deck_span, alpine_span), tile_size)
    portal_samples = _group_samples(np.concatenate(portal_points), tile_size) if portal_points else {}
    all_tunnel_points = [np.column_stack((route.xy[route.tunnel], route.elevation[route.tunnel]))
                         for route in routes if np.any(route.tunnel)]
    shallow = np.concatenate(all_tunnel_points) if all_tunnel_points else np.empty((0, 3))
    if len(shallow):
        separation = sample_heights(shallow[:, :2]) - shallow[:, 2]
        shallow = shallow[(separation >= -2.0) & (separation < 14.0)]
    levels = _select_cells(routes, tile_size, radius, [*portal_points, shallow])
    focus = _in_span(routes[0].station, focus_span)
    focus_cells = {tuple(cell) for cell in _cells(routes[0].xy[focus], tile_size)}
    for x, y in focus_cells:
        for dx, dy in ((0, 0), *TILE_NEIGHBORS):
            neighbor = (x + dx, y + dy)
            if neighbor in levels:
                levels[neighbor] = min(levels[neighbor], 0.5)
    north = _in_span(routes[0].station, alpine_span)
    north_cells = {tuple(cell) for cell in _cells(routes[0].xy[north], tile_size)}
    for x, y in north_cells:
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                neighbor = (x + dx, y + dy)
                if neighbor in levels:
                    levels[neighbor] = min(levels[neighbor], 0.25 if (dx, dy) == (0, 0) else 0.5)
    profile_tiles = set()
    for cell, level in levels.items():
        midpoint = (np.asarray(cell) + 0.5) * tile_size
        for center, radius_m in terrain_focus:
            distance = np.linalg.norm(midpoint - center)
            if distance <= radius_m + tile_size:
                refined = min(levels[cell], 0.25 if distance <= radius_m else 0.5)
                if refined < level:
                    profile_tiles.add(cell)
                    levels[cell] = refined
    steep_tiles = 0
    curvature_tiles = 0
    candidates = [cell for cell, level in levels.items() if level == 1.0]
    if candidates:
        probes = np.stack(np.meshgrid([0.20, 0.50, 0.80], [0.20, 0.50, 0.80]), axis=-1).reshape(9, 2)
        points = (np.asarray(candidates)[:, None, :] + probes) * tile_size
        samples = terrain_height(points.reshape(-1, 2)).reshape(-1, 3, 3)
        spans = np.ptp(samples, axis=(1, 2))
        # A low-range tile can still contain a narrow crest or a valley break.
        # Measure the midpoint error in both directions along three cross-sections.
        bending = np.maximum(np.max(np.abs(samples[:, 1, :] - (samples[:, 0, :] + samples[:, 2, :]) * 0.5), axis=1),
                             np.max(np.abs(samples[:, :, 1] - (samples[:, :, 0] + samples[:, :, 2]) * 0.5), axis=1))
        for cell, relief, midpoint_error in zip(candidates, spans, bending):
            if relief >= 150.0:
                levels[cell] = 0.5
                steep_tiles += 1
            elif refine_curvature and relief >= 55.0 and midpoint_error >= 24.0:
                levels[cell] = 0.5
                curvature_tiles += 1
    tiles = {cell: _tile_terrain(cell, tile_size, round(quads / level), terrain_height, road_samples, portal_samples)
             for cell, level in sorted(levels.items())}
    for (x, y), (_, height, _) in tiles.items():
        for dx, dy in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            other = tiles.get((x + dx, y + dy))
            _stitch(height, None if other is None else other[1], 0 if dx else 1, dx or dy)
    deck_samples = [_deck_samples(routes, intermediate=True)]
    for _, _, patch, _, delta, _ in damage_patches:
        depressed = patch[delta < -0.0005]
        deck_samples.append(np.column_stack((depressed[:, 0] + origin[0], origin[1] - depressed[:, 2],
                                             depressed[:, 1] + origin[2], np.zeros(len(depressed)))))
    all_decks = np.concatenate(deck_samples)
    decks = _group_samples(all_decks, tile_size)
    tunnel_decks = _group_samples(all_decks[all_decks[:, 3] != 0.0], tile_size)
    cut_count, max_intrusion, tunnel_cuts = _guard_decks(tiles, decks, tile_size)
    _sync_terrain_tiles(tiles)
    _, _, shallow_after_stitch = _guard_decks(tiles, decks, tile_size, only_tunnels=True)
    tunnel_cuts += shallow_after_stitch
    landscape = _landscape_tiles(tiles, tile_size, landscape_radius, terrain_height) if landscape_radius > 0.0 else {}
    heights = {cell: data[1] for cell, data in (*tiles.items(), *landscape.items())}
    seam_error = 0.0
    seam_count = 0
    if refine_curvature:
        for (x, y), height in heights.items():
            for dx, dy in ((1, 0), (0, 1)):
                other = heights.get((x + dx, y + dy))
                if other is None:
                    continue
                first = height[:, -1] if dx else height[-1, :]
                second = other[:, 0] if dx else other[0, :]
                positions = np.union1d(np.linspace(0.0, 1.0, len(first)), np.linspace(0.0, 1.0, len(second)))
                error = np.max(np.abs(np.interp(positions, np.linspace(0.0, 1.0, len(first)), first)
                                      - np.interp(positions, np.linspace(0.0, 1.0, len(second)), second)))
                seam_error = max(seam_error, float(error))
                seam_count += 1
    normals = _terrain_normals(heights, tile_size)
    restored_cells = 0
    portal_cover_triangles = 0
    with ObjWriter(output / "terrain.obj") as surface:
        for cell, (xy, height, keep) in tiles.items():
            surface.patch(_world(xy, height, origin), keep=keep, normals=normals[cell],
                          subdivisions=_edge_subdivisions(cell, heights))
            if keep is not None:
                restored_cells += _write_excavation(surface, cell, xy, height, keep, tunnel_decks, tile_size, origin)
        before = surface.triangles
        for route in routes:
            side = _side(route.xy, route.station)
            for start, stop in _tunnel_limits(route):
                if route.gallery[start:stop].any():
                    uphill = _gallery_uphill(route, side, start, stop, sample_heights)
                    _write_gallery_backfill(surface, route, side, start, stop, origin, tiles, tile_size, uphill)
                else:
                    _write_tunnel_cover(surface, route, side, start, stop, origin, tiles, tile_size)
        portal_cover_triangles = surface.triangles - before
    landscape_stats = {}
    if landscape:
        with ObjWriter(output / "landscape.obj") as backdrop:
            for cell, (xy, height) in landscape.items():
                backdrop.patch(_world(xy, height, origin), normals=normals[cell],
                               subdivisions=_edge_subdivisions(cell, heights))
        landscape_stats = {"landscape_tiles": len(landscape), "landscape_triangles": backdrop.triangles,
                           "landscape_radius_from_terrain_m": landscape_radius}
    verge_stats = {}
    if verges_enabled:
        with ObjWriter(output / "verges.obj") as shoulders:
            length = _write_verges(shoulders, routes, tiles, tile_size, origin, focus_span, alpine_span)
        verge_stats = {"verge_length_both_sides_m": length, "verge_triangles": shoulders.triangles}
    with ObjWriter(output / "road.obj") as road, ObjWriter(output / "markings.obj") as paint:
        for index, route in enumerate(routes):
            side = _side(route.xy, route.station)
            offsets = route.width[:, None] * np.linspace(-0.5, 0.5, 5)[None, :]
            points = _road_ribbon(route.xy, route.elevation, side, offsets, route.width, origin,
                                  crossfall=route.crossfall)
            uv = np.stack((3.5 + offsets, np.broadcast_to(route.station[:, None], offsets.shape)), axis=-1)
            if index != 0:
                if not (route.bridge[0] or route.tunnel[0]):
                    points, uv = _clip_branch_end(points, uv, routes[0], origin)
                if not (route.bridge[-1] or route.tunnel[-1]):
                    points, uv = _clip_branch_end(points[::-1], uv[::-1], routes[0], origin)
                    points, uv = points[::-1], uv[::-1]
            if index == 0 and damage_patches:
                # Preserve the road's normals at seams between the base strip and denser patches.
                road_normals = _patch_normals(points)
                road_normals /= np.maximum(1e-12, np.linalg.norm(road_normals, axis=-1, keepdims=True))
                start = 0
                for first, last, patch, patch_uv, _, _ in damage_patches:
                    end = first + 1
                    road.patch(points[start:end], uv=uv[start:end], normals=road_normals[start:end])
                    patch_normals = _patch_normals(patch)
                    for seam, source in ((0, first), (-1, last)):
                        for axis in range(3):
                            patch_normals[seam, :, axis] = np.interp(
                                patch_uv[seam, :, 0], uv[source, :, 0], road_normals[source, :, axis])
                    road.patch(patch, uv=patch_uv, normals=patch_normals)
                    start = last
                road.patch(points[start:], uv=uv[start:], normals=road_normals[start:])
            else:
                road.patch(points, uv=uv)
            _write_markings(paint, route, side, origin, first=index == 0)
            for start, stop in _tunnel_limits(route):
                _write_tunnel_shoulders(road, route, side, start, stop, origin)
    tunnel_triangles, tunnel_spans = write_tunnel_mesh(output / "tunnel.obj", routes, sample_heights, origin)
    if paint.triangles == 0:
        (output / "markings.obj").unlink()
    return {"terrain_tiles": len(tiles), "terrain_vertices": surface.vertices,
            "terrain_triangles": surface.triangles, "road_vertices": road.vertices,
            "road_triangles": road.triangles, "markings_triangles": paint.triangles,
            "tunnel_triangles": tunnel_triangles, "tunnel_spans": tunnel_spans,
            "deck_clearance_cut_samples": cut_count, "deck_before_clearance_max_intrusion_m": max_intrusion,
            "shallow_tunnel_cells_cut": tunnel_cuts, "excavation_floor_cells": restored_cells,
            "tunnel_cover_triangles": portal_cover_triangles,
            "pothole_patches": len(damage_patches), "balea_cascada_focus_tiles": len(focus_cells),
            "refined_steep_tiles": steep_tiles,
            "terrain_profile_focus_tiles": len(profile_tiles),
            "refined_curvature_tiles": curvature_tiles,
            "checked_terrain_seams": seam_count,
            "maximum_terrain_seam_error_m": seam_error if seam_count else None,
            **landscape_stats, **verge_stats}, [entry[-1] for entry in damage_patches]
