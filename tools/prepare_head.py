#!/usr/bin/env python3
"""
Prepares the bundled head model (SlouchAlert/Resources/Models/Head.obj).

Source: "Male Head Bust" from mint.gg, released under CC0 1.0
        https://mint.gg/free-3d-models/male-head-bust

Steps: download the GLB, weld vertices, cut the bust with a clean horizontal
plane (removes the display stand), compute smooth normals, write a compact OBJ.
The app skins this mesh at the neck in code, so no rig is needed here.

Requirements: numpy, trimesh, shapely, rtree
Usage: python3 tools/prepare_head.py [already-downloaded.glb]
"""
import os, io, sys, urllib.request
import numpy as np
import trimesh

URL = "https://cdn.mint.gg/owned-artifacts/cf3b64cf990e500ec12d7c57ddfc3871960702542273f2bcdc7affbfe54a39bb"
OUT = os.path.join(os.path.dirname(__file__), "..", "SlouchAlert", "Resources", "Models", "Head.obj")

CUT_Y = -0.50


def main():
    if len(sys.argv) > 1:
        data = open(sys.argv[1], "rb").read()
    else:
        req = urllib.request.Request(URL, headers={"User-Agent": "Mozilla/5.0"})
        data = urllib.request.urlopen(req, timeout=60).read()
    scene = trimesh.load(io.BytesIO(data), file_type="glb")
    m = scene.to_geometry() if hasattr(scene, "to_geometry") else scene
    m = trimesh.Trimesh(m.vertices, m.faces, process=False)
    m.merge_vertices(merge_tex=True, merge_norm=True)

    # Clean straight cut through the chest, then drop the stand's rod.
    m = trimesh.intersections.slice_mesh_plane(m, plane_normal=[0, 1, 0], plane_origin=[0, CUT_Y, 0])
    # The slice adds unwelded vertices along the cut; weld them before keeping
    # the largest piece, or the edge triangles get dropped (jagged edge).
    m.merge_vertices(digits_vertex=5)
    c = m.triangles_center
    rod = (c[:, 1] < -0.40) & (np.abs(c[:, 0]) < 0.11) & (c[:, 2] < -0.12) & (c[:, 2] > -0.40)
    m.update_faces(~rod)
    m.remove_unreferenced_vertices()
    m = max(m.split(only_watertight=False), key=lambda p: len(p.faces))
    m.merge_vertices()

    v, n, f = m.vertices, m.vertex_normals, m.faces
    with open(OUT, "w") as fh:
        fh.write("# Male Head Bust (mint.gg, CC0 1.0) - processed by tools/prepare_head.py\n")
        for p in v:
            fh.write(f"v {p[0]:.5f} {p[1]:.5f} {p[2]:.5f}\n")
        for q in n:
            fh.write(f"vn {q[0]:.4f} {q[1]:.4f} {q[2]:.4f}\n")
        for t in f + 1:
            fh.write(f"f {t[0]}//{t[0]} {t[1]}//{t[1]} {t[2]}//{t[2]}\n")
    print("vertices", len(v), "faces", len(f), "bounds", np.round(m.bounds, 3).tolist())


if __name__ == "__main__":
    main()
