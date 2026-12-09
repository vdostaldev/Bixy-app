#!/usr/bin/env python3
"""
Prepares the bundled bust (SlouchAlert/Resources/Models/Bust.mesh).

Source: "Male Body" by Alexander Antipov, CC BY 4.0
        https://sketchfab.com/3d-models/male-body-15a422001834483c9750ce6117d59cc1
        (download the glTF/GLB from Sketchfab; a free account is needed). The
        bundled mesh comes from a smoothed (subdivided) export of that model.

Steps: weld vertices, lower the arms from the A-pose to hang by the sides
(rotated at the shoulder with a smooth blend so the deltoid bends), cut the
body at the hips (below the bottom of the screen; the chest continues behind
the blurred control panel), move the origin to the neck, scale to app units,
write a compact binary mesh.

Bust.mesh layout (little endian): "BST1", UInt32 vertex count, UInt32 index
count, Float32 xyz positions, Float32 xyz normals, UInt32 triangle indices.
Binary because the source is dense (~160k triangles): text OBJ would be
~11 MB and slow to parse at launch.
The app skins this mesh at the neck in code (HeadRig), so no rig is needed.

Requirements: numpy, trimesh, shapely, rtree
Usage: python3 tools/prepare_bust.py path/to/male-body.glb
"""
import os, sys
import numpy as np
import trimesh

OUT = os.path.join(os.path.dirname(__file__), "..", "SlouchAlert", "Resources", "Models", "Bust.mesh")

# Source units are centimetres, Y up, facing +Z.
CUT_Y = 0.88                            # metres: hips, below the bottom of the screen
PIVOT = np.array([0.0, 1.62, -0.02])    # metres: model origin (top of the neck)
SHOULDER = np.array([0.19, 1.40, -0.01])  # metres: right shoulder joint (mirrored for the left)
ARM_ANGLE = 36.0                        # degrees from vertical in the source A-pose
ARM_LOWER = 26.0                        # degrees to bring each arm down (leaves ~10 deg)


def smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def lower_arms(v):
    """Rotates each arm about its shoulder in the frontal plane. The weight
    rises along the arm and falls off towards the chest, so only the arm and
    the outer deltoid move."""
    v = v.copy()
    arm = np.radians(ARM_ANGLE)
    for side in (1, -1):
        joint = SHOULDER * np.array([side, 1, 1])
        along_dir = np.array([side * np.sin(arm), -np.cos(arm), 0])
        inward_dir = np.array([-side * np.cos(arm), -np.sin(arm), 0])
        p = v - joint
        w = smoothstep(-0.03, 0.09, p @ along_dir) * (1 - smoothstep(0.02, 0.09, p @ inward_dir))
        w *= v[:, 0] * side > 0.05
        a = -side * np.radians(ARM_LOWER) * w
        c, s = np.cos(a), np.sin(a)
        rotated = np.stack([p[:, 0] * c - p[:, 1] * s, p[:, 0] * s + p[:, 1] * c, p[:, 2]], 1) + joint
        v = np.where(w[:, None] > 0, rotated, v)
    return v
SCALE = 5.0                             # app units per metre (head is ~1.2 units tall)


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    scene = trimesh.load(sys.argv[1])
    m = scene.to_geometry() if hasattr(scene, "to_geometry") else scene
    m = trimesh.Trimesh(np.asarray(m.vertices) / 100.0, m.faces, process=False)
    m.merge_vertices(merge_tex=True, merge_norm=True)
    m.vertices = lower_arms(np.asarray(m.vertices))

    m = trimesh.intersections.slice_mesh_plane(m, plane_normal=[0, 1, 0], plane_origin=[0, CUT_Y, 0])
    m.merge_vertices(digits_vertex=6)  # weld the new edge vertices
    m.remove_unreferenced_vertices()

    m.vertices = (m.vertices - PIVOT) * SCALE
    v = np.asarray(m.vertices, dtype="<f4")
    n = np.asarray(m.vertex_normals, dtype="<f4")
    f = np.asarray(m.faces, dtype="<u4")
    with open(OUT, "wb") as fh:
        fh.write(b"BST1")
        fh.write(np.array([len(v), f.size], dtype="<u4").tobytes())
        fh.write(v.tobytes())
        fh.write(n.tobytes())
        fh.write(f.tobytes())
    print("vertices", len(v), "faces", len(f), "bounds", np.round(m.bounds, 3).tolist())


if __name__ == "__main__":
    main()
