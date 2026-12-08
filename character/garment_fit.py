"""Fit garments against the refined body without editing its mesh or weights."""

import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree


def triangle_weights(point, triangle, vertices):
    a, b, c = (vertices[i] for i in triangle)
    ab, ac, local = b - a, c - a, point - a
    determinant = ab.length_squared * ac.length_squared - ab.dot(ac) ** 2
    if determinant < 1e-14:
        return np.array([1.0, 0.0, 0.0])
    v = (local.dot(ab) * ac.length_squared - local.dot(ac) * ab.dot(ac)) / determinant
    w = (local.dot(ac) * ab.length_squared - local.dot(ab) * ab.dot(ac)) / determinant
    return np.array([1.0 - v - w, v, w])


def cloth_normals(points, faces):
    normals = np.zeros_like(points)
    for face in faces:
        a = points[face[0]]
        normal = sum((np.cross(points[b] - a, points[c] - a)
                      for b, c in zip(face[1:-1], face[2:])), np.zeros(3))
        normals[face] += normal
    return normals / np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-10)


def contact(surface, point, normal, search):
    """Find the exterior along the textile normal, including in concave folds."""
    hit, surface_normal, index, _ = surface.ray_cast(point + normal * search, -normal, search * 1.65)
    if hit is not None and surface_normal.dot(normal) >= 0.24:
        return hit, surface_normal, index
    return None, None, None


def separate_shell(points, faces, colliders, clearance, reach, influenced=None):
    directions = cloth_normals(points, faces)
    # Sample the interiors of faces as well as vertices. A garment polygon can
    # cross the body even with all its corners outside.
    selected_faces = faces if influenced is None else [face for face in faces if influenced[face].any()]
    selected_vertices = range(len(points)) if influenced is None else np.flatnonzero(influenced)
    samples = [(face, np.full(len(face), 1 / len(face))) for face in selected_faces]
    samples += [([i], np.ones(1)) for i in selected_vertices]
    result = points.copy()
    for _ in range(3):
        corrections = np.zeros(len(points))
        for indices, weights in samples:
            normal = Vector(weights @ directions[indices]).normalized()
            point = Vector(weights @ result[indices])
            if normal.length_squared < 0.5:
                continue
            for surface in colliders:
                hit, _, _ = contact(surface, point, normal, reach)
                if hit is not None:
                    push = clearance + (hit - point).dot(normal)
                    corrections[indices] = np.maximum(corrections[indices], push)
        if np.max(corrections) < .0003:
            break
        result += directions * corrections[:, None]
    return result, directions


def garment_layers(points, faces):
    """Identify the top and the lower pieces of a two-part outfit."""
    roots = list(range(len(points)))

    def root(index):
        while roots[index] != index:
            roots[index] = roots[roots[index]]
            index = roots[index]
        return index

    for face in faces:
        first = root(face[0])
        for i in face[1:]:
            roots[root(i)] = first
    labels = np.array([root(i) for i in range(len(points))])
    top = labels[np.argmax(points[:, 1])]
    trousers = [face for face in faces if labels[face[0]] != top]
    return np.flatnonzero(labels == top), trousers


def clear_waist_overlap(points, shirt, trousers):
    """Place the shirt hem outside the separate upper rim of the trousers."""
    result = points.copy()
    seam_top = max(points[i, 2] for face in trousers for i in face)
    span = .075
    waist_faces = [face for face in trousers if any(points[i, 2] > seam_top - span for i in face)]
    lower_shell = BVHTree.FromPolygons(points.tolist(), waist_faces)
    for index in shirt:
        point = Vector(points[index])
        if not seam_top - span < point.z < seam_top + .025:
            continue
        outward = Vector((point.x, point.y + .008, 0.0)).normalized()
        hit, _, _, _ = lower_shell.ray_cast(point + outward * .065, -outward, .089)
        if hit is None:
            continue
        shift = float(np.clip((hit - point).dot(outward) + .008, 0.0, .027))
        result[index] += np.array(outward) * shift
    return result
