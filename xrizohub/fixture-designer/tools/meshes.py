"""Generate the renderer input and the two pinned legacy H35 meshes. No Hub files needed."""
import json
import struct
from hashlib import sha256
from pathlib import Path

import numpy as np
from OCP.BRepAdaptor import BRepAdaptor_Surface
from OCP.BRepAlgoAPI import BRepAlgoAPI_Common
from OCP.BRepGProp import BRepGProp
from OCP.GProp import GProp_GProps
from OCP.GeomAbs import GeomAbs_Plane, GeomAbs_Sphere
from OCP.BRep import BRep_Tool
from OCP.BRepAlgoAPI import BRepAlgoAPI_Fuse
from OCP.BRepMesh import BRepMesh_IncrementalMesh
from OCP.TopAbs import TopAbs_FACE, TopAbs_REVERSED
from OCP.TopLoc import TopLoc_Location
from OCP.TopoDS import TopoDS

from .geometry import parts, read


def triangles(solid, linear, angular):
    if not BRepMesh_IncrementalMesh(solid, linear, False, angular, False).IsDone():
        raise ValueError("Tessellation failed")
    chunks = []
    for face in parts(solid, TopAbs_FACE):
        loc = TopLoc_Location()
        mesh = BRep_Tool.Triangulation_s(TopoDS.Face_s(face), loc)
        if mesh is None:
            raise ValueError("Missing face triangulation")
        if not mesh.NbTriangles():
            continue
        tr = loc.Transformation()
        xyz = np.asarray([mesh.Node(i + 1).Transformed(tr).Coord() for i in range(mesh.NbNodes())])
        ids = np.asarray([mesh.Triangle(i + 1).Get() for i in range(mesh.NbTriangles())]) - 1
        if face.Orientation() == TopAbs_REVERSED:
            ids = ids[:, [1, 0, 2]]
        chunks.append(xyz[ids])
    return np.vstack(chunks)


def normals(t):
    return np.cross(t[:, 1] - t[:, 0], t[:, 2] - t[:, 0])


def gauge_center(table, gauge):
    """Return the reference sphere only after verifying the two bearing faces."""
    def area(face):
        p = GProp_GProps()
        BRepGProp.SurfaceProperties_s(face, p)
        return p.Mass()

    def bearing(solid, nominal):
        found = []
        for item in parts(solid, TopAbs_FACE):
            face = TopoDS.Face_s(item)
            surface = BRepAdaptor_Surface(face)
            if surface.GetType() == GeomAbs_Plane and abs(area(face) - nominal) < 0.001:
                found.append(face)
        if len(found) != 1:
            raise ValueError("Cannot identify the WM-100 bearing face")
        return found[0]

    # Minimum solid distance can be zero from contact with just one slot wall.
    deck = bearing(table, 17190.926)
    foot = bearing(gauge, 256.991149)
    common = BRepAlgoAPI_Common(deck, foot)
    if not common.IsDone() or abs(area(common.Shape()) - 249.867963) > 0.001:
        raise ValueError("The gauge shoulder must sit flat on the C table")
    balls = []
    for item in parts(gauge, TopAbs_FACE):
        surface = BRepAdaptor_Surface(TopoDS.Face_s(item))
        if surface.GetType() == GeomAbs_Sphere:
            ball = surface.Sphere()
            balls.append([*ball.Location().Coord(), ball.Radius()])
    if len(balls) != 1 or not np.allclose(balls[0], [57.2, 17.95, 16.1, 4.0], rtol=0, atol=1.e-6):
        raise ValueError("Expected a centred WM-100 gauge in the C-table frame")
    return np.round(balls[0][:3], 8).tolist()


def preview(out, data):
    # Group and material IDs are consumed by src/preview.rs and src/stack.rs.
    vise = [2, 3, 4, 5, 6, 5, 6]
    models = [
        (0, "C_Table", [0]), (1, "Gauge", [1]),
        (2, "H35_Vise_30", vise), (3, "Thin_Vise_30", vise),
        (20, "vise", [2, 3, 5, 5, 4]),
        (21, "flat_small", [6]), (22, "flat_large", [6]), (23, "round", [6]),
        (24, "insert", [8]), (25, "h35", [9]),
    ]
    center = gauge_center(read(data["C_Table"])[0], read(data["Gauge"])[0])
    buf = bytearray(struct.pack("<3f", *center))
    for idx, key, roles in models:
        for solid, role in zip(read(data[key]), roles, strict=True):
            t = triangles(solid, 0.03, 0.18).round(7).astype("<f4").astype(float)
            t = t[np.linalg.norm(normals(t), axis=1) > 0]
            xyz, ids = np.unique(t.reshape(-1, 3).astype("<f4"), axis=0, return_inverse=True)
            buf += struct.pack("<IIII", idx, role, len(xyz), len(t))
            buf += xyz.tobytes() + ids.astype("<u4").tobytes()
    if sha256(buf).hexdigest() != "878341516dcbcf9ba8371f6594fb05be5e49e377d65cf7ba64e0ad4304980805":
        raise ValueError("Unexpected preview geometry. Check the STEP masters and CAD dependencies.")
    (out / "assembly.bin").write_bytes(buf)


def h35(out, data):
    """Legacy H35 activation checks a byte-level match for both display and collision."""
    pins = json.loads((Path(__file__).resolve().parents[1] / "pins.json").read_bytes())["test"]
    right_slide = read(data["vise"])[2]
    jaw, = read(data["h35"])
    fuse = BRepAlgoAPI_Fuse(right_slide, jaw)
    if not fuse.IsDone():
        raise ValueError("H35 union failed")
    fuse.SimplifyResult(True, True)
    moving, = parts(fuse.Shape())
    t = triangles(moving, 0.015, 0.15).round(6)
    t = t[np.linalg.norm(normals(t), axis=1) > 1e-9]
    z = t[:, :, 2]
    for plane, delta in [(-6., 0.0005), (-14., -0.0005)]:
        z[np.isclose(z, plane, rtol=0, atol=1e-7)] += delta
    header = b"WM100FX H35   from STEP   for XrizoHub WaterCooling simulation only".ljust(80)
    # Preserve the measured centre spacing before rounding to the STL grid.
    travel = (95.487823 - 63.497822) / 2 + 4. - 6.8
    for side, sign in [("l", -1), ("r", 1)]:
        xyz = t[:, :, [1, 0, 2]] * [sign, -sign, 1]
        xyz += [sign * travel - 79.5, -90.5, -176.091568]
        xyz = xyz.round(6).astype("<f4").astype(float)
        n = normals(xyz)
        records = np.zeros(len(t), dtype=[("n", "<3f"), ("v", "<f4", (3, 3)), ("attr", "<u2")])
        records["n"] = n / np.linalg.norm(n, axis=1)[:, None]
        records["v"] = xyz
        raw = header + struct.pack("<I", len(t)) + records.tobytes()
        for layer in ("CNCSim_fixture", "collision_model"):
            if sha256(raw).hexdigest() != pins[f"{layer}/cube_small_{side}.stl"]:
                raise ValueError(f"H35 {side} mismatch for {layer}")
        (out / f"h35-{side}.stl").write_bytes(raw)
