"""Generate bounded geologic detail on a regional projected grid in metres."""

import numpy as np
import rasterio
from rasterio.features import rasterize
from rasterio.transform import from_origin
from rasterio.warp import reproject, Resampling
from scipy.ndimage import distance_transform_edt, map_coordinates


def _smoothstep(a, b, values):
    t = np.clip((values - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def _lattice(x, y, seed):
    with np.errstate(over="ignore"):
        hashed = x.astype(np.uint32) * np.uint32(0x9E3779B1)
        hashed = hashed ^ (y.astype(np.uint32) * np.uint32(0x85EBCA77)) ^ np.uint32(seed)
        hashed = (hashed ^ (hashed >> 16)) * np.uint32(0x7FEB352D)
        hashed = (hashed ^ (hashed >> 15)) * np.uint32(0x846CA68B)
    return ((hashed ^ (hashed >> 16)) >> 8).astype(np.float32) * (2.0 / 16777216.0) - 1.0


def _noise(x, y, metres, seed):
    x, y = x / metres, y / metres
    i, j = np.floor(x).astype(np.int32), np.floor(y).astype(np.int32)
    u, v = _smoothstep(0.0, 1.0, x - i), _smoothstep(0.0, 1.0, y - j)
    u, v = u.astype(np.float32), v.astype(np.float32)
    a = _lattice(i, j, seed) * (1.0 - u) + _lattice(i + 1, j, seed) * u
    b = _lattice(i, j + 1, seed) * (1.0 - u) + _lattice(i + 1, j + 1, seed) * u
    return a * (1.0 - v) + b * v


def _relief(x, y, step, seed):
    warp_x = x + 36.0 * _noise(x, y, 250.0, seed + 17)
    warp_y = y + 36.0 * _noise(x, y, 310.0, seed + 43)
    field = np.zeros(np.broadcast_shapes(x.shape, y.shape), dtype=np.float32)
    for wavelength, height, salt in ((151.0, 0.64, 71), (73.0, 0.32, 127), (35.0, 0.14, 199)):
        if wavelength >= 3.0 * step:
            field += height * _noise(warp_x, warp_y, wavelength, seed + salt)
    return field


def _directions(values):
    return (values[:, :-1], values[:, 1:]), (values[:-1, :], values[1:, :])


def _edge_flows(surface):
    return tuple(left - right for left, right in _directions(surface))


def _divergence(flows, target):
    for flow, (left, right) in zip(flows, _directions(target)):
        left -= flow
        right += flow


def _erode(initial, step, iterations):
    ground = initial.copy()
    water = np.zeros_like(ground)
    silt = np.zeros_like(ground)
    bedrock = initial - 1.8
    max_deposit = initial + 1.8
    talus = step * np.tan(np.deg2rad(34.0))
    for iteration in range(iterations):
        # A slope above the angle of repose transfers loose material downhill.
        slopes = _edge_flows(ground)
        creep = tuple(np.sign(d) * np.clip((np.abs(d) - talus) * 0.028, 0.0, 0.075) for d in slopes)
        _divergence(creep, ground)
        water += 0.012

        slopes = _edge_flows(ground + water)
        outgoing = np.zeros_like(ground)
        for drop, (left, right) in zip(slopes, _directions(outgoing)):
            left += np.maximum(drop, 0.0)
            right += np.maximum(-drop, 0.0)
        rate = 0.52 * water / np.maximum(outgoing, 1e-5)
        # Transfer suspended sediment in the same proportion as the water.
        flow = tuple(drop * np.where(drop > 0.0, left, right)
                     for drop, (left, right) in zip(slopes, _directions(rate)))
        concentration = silt / np.maximum(water, 1e-5)
        sediment = tuple(current * np.where(current > 0.0, left, right)
                         for current, (left, right) in zip(flow, _directions(concentration)))
        _divergence(flow, water)
        _divergence(sediment, silt)
        capacity = np.minimum(outgoing / step, 2.0) * water * 0.24
        change = np.clip((silt - capacity) * 0.34, -0.035, 0.035)
        change = np.clip(change, bedrock - ground, max_deposit - ground)
        change = np.minimum(change, silt)
        ground += change
        silt -= change
        water *= 0.90
        if (iteration + 1) % max(1, iterations // 6) == 0 or iteration + 1 == iterations:
            print(f"Erosion: {iteration + 1}/{iterations}", flush=True)
    return ground - initial


class RefinedTerrain:
    def __init__(self, base, anchors, routes, protected_water, *, step, iterations, seed, margin,
                 source_distance, crs, cover=None):
        # One world-space lattice covers the requested footprint. It is not
        # restarted for each render tile or each resolution level.
        lo = np.floor((anchors.min(axis=0) - margin) / step) * step
        hi = np.ceil((anchors.max(axis=0) + margin) / step) * step
        dimensions = np.rint((hi - lo) / step).astype(int) + 1
        width, height = dimensions
        self.origin = np.array([lo[0], hi[1]])
        self.step = step
        self.base = base
        self.source_distance = source_distance
        self.crs = crs
        self.transform = from_origin(lo[0] - step * 0.5, hi[1] + step * 0.5, step, step)
        if width * height > 32_000_000:
            raise ValueError(f"Terrain grid {width} x {height} is too large. Increase the offline sample spacing.")
        east = lo[0] + np.arange(width) * step
        north = hi[1] - np.arange(height) * step
        field = np.empty((height, width), dtype=np.float32)
        for row in range(0, height, max(1, 65000 // width)):
            stop = min(height, row + max(1, 65000 // width))
            x, y = np.meshgrid(east, north[row:stop])
            field[row:stop] = base(np.column_stack((x.ravel(), y.ravel()))).reshape(x.shape)

        print(f"Offline terrain {width} x {height} at {step:g} m, {iterations} erosion steps", flush=True)
        slope_y, slope_x = np.gradient(field, step)
        slope = np.hypot(slope_x, slope_y)
        curvature = np.gradient(slope_x, step, axis=1) + np.gradient(slope_y, step, axis=0)
        del slope_x, slope_y
        # A slope can carry fine structure even if its total height range is low.
        # Prefer existing breaks of slope and keep flat ground nearly unchanged.
        substrate = _smoothstep(0.10, 0.70, slope)
        structure = _smoothstep(0.002, 0.026, np.abs(curvature))
        terrain_weight = substrate * (0.25 + 0.75 * structure)
        if cover:
            classes = np.zeros(field.shape, dtype=np.uint8)
            with rasterio.open(cover) as image:
                reproject(rasterio.band(image, 1), classes, dst_transform=self.transform, dst_crs=crs,
                          resampling=Resampling.nearest, dst_nodata=0)
            # Optical land-cover classes are constraints, never elevation observations.
            terrain_weight[np.isin(classes, [40, 50, 70, 80, 90, 95])] = 0.0
            terrain_weight[classes == 10] *= 0.36
        static_detail = _relief(east[None, :], north[:, None], step, seed)
        static_detail *= terrain_weight
        flow_detail = _erode(field + static_detail, step, iterations)
        relief = static_detail + flow_detail * terrain_weight
        corridor = (({"type": "LineString", "coordinates": route.xy.tolist()}, 1) for route in routes)
        road = rasterize(corridor, out_shape=field.shape, transform=self.transform, all_touched=True, dtype=np.uint8)
        road_distance = (distance_transform_edt(road == 0) * step).astype(np.float32)
        influence = _smoothstep(21.0, 58.0, road_distance)
        self.locked = road_distance < 16.0
        del road_distance
        if protected_water:
            shore = rasterize(((polygon, 1) for polygon in protected_water),
                              out_shape=field.shape, transform=self.transform, all_touched=True, dtype=np.uint8)
            if np.any(shore):
                influence *= _smoothstep(step, max(60.0, step * 3.0), distance_transform_edt(shore == 0) * step)
                self.locked |= shore != 0
        x_border = np.minimum(east - lo[0], hi[0] - east)
        y_border = np.minimum(north - lo[1], hi[1] - north)
        influence *= _smoothstep(step * 2.0, margin * 0.50, np.minimum(y_border[:, None], x_border[None, :]))
        relief *= influence.astype(np.float32)
        np.clip(relief, -2.4, 2.4, out=relief)
        # Bilinear residuals stay inside their local height bounds at masked edges.
        self.delta = relief
        self.stats = {"grid_size": [int(width), int(height)], "step_m": step,
                      "erosion_steps": iterations, "seed": seed,
                      "residual_bound_m": 2.4, "surface_cover": bool(cover)}

    def _sample_detail(self, coordinates):
        east = (coordinates[:, 0] - self.origin[0]) / self.step
        south = (self.origin[1] - coordinates[:, 1]) / self.step
        delta = map_coordinates(self.delta, [south, east], order=1, prefilter=False, mode="constant")
        locked = map_coordinates(self.locked, [south, east], order=0, prefilter=False, mode="constant")
        source_distance = self.source_distance(coordinates)
        delta *= _smoothstep(1e-6, 0.48, source_distance)
        delta[locked] = 0.0
        return delta, source_distance, locked

    def __call__(self, coordinates):
        delta, _, _ = self._sample_detail(coordinates)
        return self.base(coordinates) + delta

    def export_provenance(self, output):
        height, width = self.delta.shape
        minimum, maximum = 0.0, 0.0
        with rasterio.open(output, "w", driver="GTiff", width=width, height=height, count=4,
                           dtype="float32", crs=self.crs, transform=self.transform,
                           tiled=True, compress="deflate", predictor=3) as target:
            target.descriptions = ("source_interpolated_elevation_m", "inferred_offset_m",
                                   "distance_to_nearest_source_center_in_pixels", "protected_location")
            for _, window in target.block_windows(1):
                east = self.origin[0] + np.arange(window.col_off, window.col_off + window.width) * self.step
                north = self.origin[1] - np.arange(window.row_off, window.row_off + window.height) * self.step
                x, y = np.meshgrid(east, north)
                xy = np.column_stack((x.ravel(), y.ravel()))
                delta, distance, protected = self._sample_detail(xy)
                minimum, maximum = min(minimum, float(delta.min())), max(maximum, float(delta.max()))
                for band, values in enumerate((self.base(xy), delta, distance, protected), 1):
                    target.write(values.astype(np.float32).reshape(x.shape), band, window=window)
        self.stats.update(minimum_offset_m=minimum, maximum_offset_m=maximum)
