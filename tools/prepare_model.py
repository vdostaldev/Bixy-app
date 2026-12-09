"""Builds the app's 3D model files from a glTF bust with AirPods in the ears.

Input: a GLB in metres, y up, facing +z, with a mesh node named "Body" and the
earbuds as other nodes (their outer shell; internals are not used).

Output, in SlouchAlert/Resources/Models/:
  Bust.mesh       body, cut below the chest, with skin weights for three bones
  BudsWhite.mesh  earbud shells
  BudsDark.mesh   grilles and sensor windows
  BudsMetal.mesh  small metal parts

All positions are in model units: (p - PIVOT) * SCALE, so the head joint sits
near the origin. Format, little endian:
  "BST2", UInt32 vertexCount, UInt32 indexCount, UInt32 flags (1 = weights),
  Float32 positions[3n], Float32 normals[3n], (Float32 weights[3n]: torso,
  neck, head), UInt32 indices[m].

The neck weights put the bend where a real neck bends: the lower joint at the
base of the neck (C7) and the upper joint under the skull (atlas). Run with the
GLB path as the only argument; needs numpy and trimesh.
"""
import json
import struct
import sys
from pathlib import Path

import numpy as np
import trimesh

PIVOT = np.array([0.0, 1.52, 0.03])
SCALE = 5.0
CUT_Y = 0.95  # metres; everything below is off screen or blurred

# Joints in metres (mirrored in HeadScene.swift, in model units).
NECK_JOINT = np.array([0.0, 1.40, -0.025])
HEAD_JOINT = np.array([0.0, 1.515, 0.03])

OUT = Path(__file__).resolve().parent.parent / "SlouchAlert" / "Resources" / "Models"


def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)


def weights_for(v):
    """Per-vertex (torso, neck, head) weights, positions in metres."""
    x, y, z = np.abs(v[:, 0]), v[:, 1], v[:, 2]
    # The jaw line rises toward the back: chin (y 1.45, z 0.13) to the
    # angle of the jaw (y 1.49, z 0.03). Measuring along y + 0.4 z follows it.
    t_head = y + 0.4 * z
    head = smoothstep(1.468, 1.500, t_head)
    # Base of the neck: collarbones in front, trapezius behind.
    t_neck = y + 0.2 * z
    neck_reach = smoothstep(1.395, 1.445, t_neck)
    # Shoulders stay put: wide points below the jaw never follow.
    keep = smoothstep(0.065, 0.115, x) * (1 - smoothstep(1.43, 1.47, y))
    follows_neck = np.maximum(neck_reach * (1 - keep), head)
    head = np.minimum(head, follows_neck)
    return np.stack([1 - follows_neck, follows_neck - head, head], 1)


def write_mesh(path, v, n, f, w=None):
    v = ((v - PIVOT) * SCALE).astype("<f4")
    n = (n / np.linalg.norm(n, axis=1, keepdims=True)).astype("<f4")
    with open(path, "wb") as fh:
        fh.write(b"BST2")
        fh.write(struct.pack("<III", len(v), f.size, 1 if w is not None else 0))
        fh.write(v.tobytes())
        fh.write(n.tobytes())
        if w is not None:
            fh.write(w.astype("<f4").tobytes())
        fh.write(f.astype("<u4").tobytes())
    print(path.name, len(v), "vertices", len(f), "faces")


def main(glb):
    data = Path(glb).read_bytes()
    length = struct.unpack_from("<I", data, 12)[0]
    materials = json.loads(data[20:20 + length])["materials"]

    def material_group(name):
        idx = next((i for i, m in enumerate(materials) if m.get("name") == name), None)
        if idx is None:
            return "white"
        pbr = materials[idx].get("pbrMetallicRoughness", {})
        if "baseColorTexture" in pbr:
            return "dark"  # the textured parts are the dark mesh grilles
        c = (pbr.get("baseColorFactor") or [1, 1, 1])[:3]
        lum = float(np.mean(c))
        return "dark" if lum < 0.2 else "white" if lum > 0.8 else "metal"

    scene = trimesh.load(glb, force="scene")
    buds = {"white": [], "dark": [], "metal": []}
    body = None
    for node in scene.graph.nodes_geometry:
        transform, geom = scene.graph[node]
        mesh = scene.geometry[geom].copy()
        mesh.apply_transform(transform)
        if node == "Body":
            body = mesh
        else:
            name = getattr(getattr(mesh.visual, "material", None), "name", None)
            buds[material_group(name)].append(mesh)

    body.merge_vertices()
    body = body.slice_plane([0, CUT_Y, 0], [0, 1, 0])
    body.merge_vertices()
    body.remove_unreferenced_vertices()
    write_mesh(OUT / "Bust.mesh", body.vertices, body.vertex_normals, body.faces,
               weights_for(body.vertices))

    for group, meshes in buds.items():
        if not meshes:
            continue
        m = trimesh.util.concatenate(meshes)
        write_mesh(OUT / f"Buds{group.capitalize()}.mesh", m.vertices, m.vertex_normals, m.faces)

    print("neck joint", ((NECK_JOINT - PIVOT) * SCALE).round(4).tolist())
    print("head joint", ((HEAD_JOINT - PIVOT) * SCALE).round(4).tolist())


if __name__ == "__main__":
    main(sys.argv[1])
