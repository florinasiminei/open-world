"""Reconcile the downstream dam face with a smoothed reservoir DSM."""

import numpy as np
from scipy.spatial import cKDTree


def downstream_profile(sample, route, crest):
    start, stop = crest
    along = np.linspace(start, stop, 160)
    points = np.column_stack([np.interp(along, route.station, axis) for axis in route.xy.T])
    tangents = np.gradient(points, axis=0)
    normals = tangents[:, ::-1] * [1.0, -1.0]
    normals /= np.linalg.norm(normals, axis=1, keepdims=True)
    tree = cKDTree(points)
    lower, upper = points.min(axis=0) - 245.0, points.max(axis=0) + 35.0
    upper[0] += 210.0

    def refined(xy):
        heights = sample(xy)
        active = np.all((xy >= lower) & (xy <= upper), axis=1)
        if not active.any():
            return heights
        neighbors = tree.query(xy[active])[1]
        delta = xy[active] - points[neighbors]
        downstream = (delta * normals[neighbors]).sum(axis=1)
        off_center = abs(along[neighbors] - (start + stop) * 0.5)
        # The photo shows a confined, open throat below the concrete, with
        # both abutments buried. Blend an inferred profile into the DEM.
        center = np.clip((106.0 - off_center) / 73.0, 0.0, 1.0)
        center = center * center * (3.0 - 2.0 * center)
        from_dam = np.clip((downstream + 1.0) / 15.0, 0.0, 1.0)
        into_dem = np.clip((207.0 - downstream) / 65.0, 0.0, 1.0)
        weight = center * from_dam**2 * (3.0 - 2.0 * from_dam) * into_dem**2 * (3.0 - 2.0 * into_dem)
        target = 731.0 - 0.095 * np.clip(downstream - 20.0, 0.0, 140.0) + 0.0040 * off_center**2
        heights[active] -= weight * np.clip(heights[active] - target, 0.0, 55.0)
        return heights

    return refined
