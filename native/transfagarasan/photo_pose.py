"""Fit an OpenGlobe perspective camera to 2D–3D correspondences."""

import math

import cv2
import numpy as np
from scipy.optimize import least_squares


def intrinsics(size, focal):
    w, h = size
    return np.array([[focal, 0, w / 2], [0, focal, h / 2], [0, 0, 1]], dtype=float)


def estimate_pose(pairs, size, seed, max_shift, max_error):
    if len(pairs) < 10:
        return None
    size = np.asarray(size)
    xyz = np.asarray([pair["xyz"] for pair in pairs], dtype=float)
    pixels = np.asarray([pair["uv"] for pair in pairs], dtype=float) * size
    origin = np.asarray(seed["position"])
    points = xyz - origin
    if not np.isfinite(points).all() or not np.isfinite(pixels).all():
        return None
    # Reserve points across the image for independent validation.
    order = np.argsort(pixels[:, 0] + pixels[:, 1] * 0.17)
    test, train = order[2::4], np.delete(order, np.arange(2, len(order), 4))
    threshold = max_error * np.linalg.norm(size)
    trial = []
    for angle in sorted({seed["fov_deg"], 40, 54, 68}):
        focal = size[1] / (2 * math.tan(math.radians(angle / 2)))
        k = intrinsics(size, focal)
        try:
            solved, rotation, translation, inliers = cv2.solvePnPRansac(
                points[train], pixels[train], k, None, iterationsCount=200,
                reprojectionError=threshold, confidence=0.995, flags=cv2.SOLVEPNP_EPNP)
        except cv2.error:
            # Degenerate correspondences cannot establish a camera pose.
            continue
        if not solved or inliers is None or len(inliers) < 7:
            continue
        indices = train[inliers.ravel()]
        centered = points[indices] - points[indices].mean(axis=0)
        spread = np.linalg.svd(centered, compute_uv=False)
        if spread[-1] < max(0.08, spread[0] * 0.005):
            continue

        def residual(x):
            reprojected, _ = cv2.projectPoints(points[indices], x[:3], x[3:6],
                                                intrinsics(size, math.exp(x[6])), None)
            return (reprojected[:, 0] - pixels[indices]).ravel()

        initial = np.r_[rotation.ravel(), translation.ravel(), math.log(focal)]
        fit = least_squares(residual, initial, loss="soft_l1", f_scale=threshold * 0.5,
                            bounds=(np.r_[np.full(6, -np.inf), math.log(size[1] * 0.54)],
                                    np.r_[np.full(6, np.inf), math.log(size[1] * 2.26)]), max_nfev=70)
        matrix, _ = cv2.Rodrigues(fit.x[:3])
        translation = fit.x[3:6]
        center = origin - matrix.T @ translation
        shift = float(np.linalg.norm(center - origin))
        if shift > max_shift or np.dot(matrix[2], seed["forward"]) < 0.64:
            continue
        if (points[indices] @ matrix[2] + translation[2] <= 0).any():
            continue
        f = math.exp(fit.x[6])
        projected, _ = cv2.projectPoints(points, fit.x[:3], translation, intrinsics(size, f), None)
        errors = np.linalg.norm(projected[:, 0] - pixels, axis=1)
        good = errors <= threshold
        coverage = float(cv2.contourArea(cv2.convexHull((pixels[good] / size).astype(np.float32)))) if good.sum() >= 3 else 0
        if good[train].mean() < 0.64 or good[test].mean() < 0.67 or coverage < 0.04:
            continue
        median = float(np.median(errors[test]))
        distance = np.linalg.norm(xyz[good] - center, axis=1)
        trial.append((median, {
            "pose": {"position": center.tolist(), "forward": matrix[2].tolist(), "up": (-matrix[1]).tolist(),
                     "fov_deg": math.degrees(2 * math.atan(size[1] / (2 * f)))},
            "validation_median_px": median, "validation_points": len(test),
            "landmark_coverage": coverage, "inliers": int(good.sum()), "landmarks": len(pairs),
            "camera_shift_m": shift, "median_landmark_distance_m": float(np.median(distance)),
        }))
    return min(trial, key=lambda fit: fit[0])[1] if trial else None
