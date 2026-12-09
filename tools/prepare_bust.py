#!/usr/bin/env python3
"""
Prepares the bundled bust (SlouchAlert/Resources/Models/Bust.obj).

Source: "Male Body" by Alexander Antipov, CC BY 4.0
        https://sketchfab.com/3d-models/male-body-15a422001834483c9750ce6117d59cc1
        (download the glTF/GLB from Sketchfab; a free account is needed)

Steps: weld vertices, cut the body at mid-thigh (the app only shows the head and
shoulders; the chest continues behind the blurred control panel), move the
origin to the neck pivot, scale to app units, write a compact OBJ.
The app skins this mesh at the neck in code (HeadRig), so no rig is needed.

Requirements: numpy, trimesh, shapely, rtree
Usage: python3 tools/prepare_bust.py path/to/male_body.glb
"""
import os, sys
import numpy as np
import trimesh

OUT = os.path.join(os.path.dirname(__file__), "..", "SlouchAlert", "Resources", "Models", "Bust.obj")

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
    v, n, f = m.vertices, m.vertex_normals, m.faces
    with open(OUT, "w") as fh:
        fh.write("# Male Body by Alexander Antipov (CC BY 4.0) - processed by tools/prepare_bust.py\n")
        for p in v:
            fh.write(f"v {p[0]:.5f} {p[1]:.5f} {p[2]:.5f}\n")
        for q in n:
            fh.write(f"vn {q[0]:.4f} {q[1]:.4f} {q[2]:.4f}\n")
        for t in f + 1:
            fh.write(f"f {t[0]}//{t[0]} {t[1]}//{t[1]} {t[2]}//{t[2]}\n")
    print("vertices", len(v), "faces", len(f), "bounds", np.round(m.bounds, 3).tolist())


if __name__ == "__main__":
    main()
