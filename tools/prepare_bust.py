#!/usr/bin/env python3
"""
Prepares the bundled bust (SlouchAlert/Resources/Models/Bust.mesh).

Source: "Male Body" by Alexander Antipov, CC BY 4.0
        https://sketchfab.com/3d-models/male-body-15a422001834483c9750ce6117d59cc1
        (download the glTF/GLB from Sketchfab; a free account is needed). The
        bundled mesh comes from a smoothed (subdivided) export of that model.

Steps: weld vertices, cut the body at mid-thigh (the app only shows the head and
shoulders; the chest continues behind the blurred control panel), move the
origin to the neck pivot, scale to app units, write a compact binary mesh.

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
CUT_Y = 0.70                            # metres: mid-thigh, well below the panel
PIVOT = np.array([0.0, 1.62, -0.02])    # metres: upper neck, where the head turns
SCALE = 5.0                             # app units per metre (head is ~1.2 units tall)


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    scene = trimesh.load(sys.argv[1])
    m = scene.to_geometry() if hasattr(scene, "to_geometry") else scene
    m = trimesh.Trimesh(np.asarray(m.vertices) / 100.0, m.faces, process=False)
    m.merge_vertices(merge_tex=True, merge_norm=True)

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
