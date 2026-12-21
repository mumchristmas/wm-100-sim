"""Check the gauge mounting faces and transform at the reference poses (NumPy + OCP)."""
import hashlib
from io import BytesIO
import json
from pathlib import Path
import zipfile

import numpy as np
from OCP.BRepAdaptor import BRepAdaptor_Surface
from OCP.BRepAlgoAPI import BRepAlgoAPI_Common
from OCP.BRepGProp import BRepGProp
from OCP.GProp import GProp_GProps
from OCP.GeomAbs import GeomAbs_Plane, GeomAbs_Sphere
from OCP.IFSelect import IFSelect_RetDone
from OCP.STEPControl import STEPControl_Reader
from OCP.TopAbs import TopAbs_SOLID, TopAbs_FACE
from OCP.TopExp import TopExp_Explorer
from OCP.TopoDS import TopoDS

# OCP 8 renamed the face downcast used by OCP 7.
as_face = TopoDS.Face_s if hasattr(TopoDS, "Face_s") else TopoDS.Face
ROOT = Path(__file__).resolve().parents[1]


def read(name):
    return json.loads((ROOT / name).read_bytes())


def items(shape, kind):
    it = TopExp_Explorer(shape, kind)
    while it.More():
        yield it.Current()
        it.Next()


def measure(shape, volume=False):
    props = GProp_GProps()
    if volume:
        BRepGProp.VolumeProperties_s(shape, props)
    else:
        BRepGProp.SurfaceProperties_s(shape, props)
    return props.Mass()


def bearing(solid, expected):
    result = []
    for part in items(solid, TopAbs_FACE):
        face = as_face(part)
        if BRepAdaptor_Surface(face).GetType() == GeomAbs_Plane and abs(measure(face) - expected) < .001:
            result.append(face)
    face, = result
    return face


def check_step(file, count):
    reader = STEPControl_Reader()
    assert reader.ReadStream(file.name, BytesIO(file.read_bytes())) == IFSelect_RetDone
    assert reader.TransferRoots()
    shapes = list(items(reader.OneShape(), TopAbs_SOLID))
    assert len(shapes) == count
    # The independent assembly and the machine export have different solid order.
    disk, = [s for s in shapes if abs(measure(s, True) - 390478.437149) < .001]
    foot, = [s for s in shapes if abs(measure(s, True) - 3502.087572) < .001]
    contact = BRepAlgoAPI_Common(bearing(disk, 17190.926), bearing(foot, 256.991149))
    assert contact.IsDone() and abs(measure(contact.Shape()) - 249.867963) < .001
    overlap = BRepAlgoAPI_Common(disk, foot)
    assert overlap.IsDone() and abs(measure(overlap.Shape(), True)) < 1e-6
    surfaces = [BRepAdaptor_Surface(as_face(f)) for f in items(foot, TopAbs_FACE)]
    ball, = [s.Sphere() for s in surfaces if s.GetType() == GeomAbs_Sphere]
    assert abs(ball.Radius() - 4) < 1e-6
    return np.array(ball.Location().Coord())


def frame(x, z):
    return np.column_stack((x, np.cross(z, x), z))


def rotate(axis, degrees):
    x, y, z = axis["direction"]
    k = np.array([[0, -z, y], [z, 0, -x], [-y, x, 0]])
    a = np.deg2rad(degrees)
    return np.eye(3) + np.sin(a) * k + (1 - np.cos(a)) * (k @ k)


def check():
    assets = read("kit.json")["assets"]
    for item in assets.values():
        assert hashlib.sha256((ROOT / item["path"]).read_bytes()).hexdigest() == item["sha256"]
    with zipfile.ZipFile(ROOT / assets["machine_f3d"]["path"]) as z:
        assert z.getinfo("MachineAsset/Machines/simulation.mch").file_size > 0
    machine = read("cad/assembly.json")["machine"]
    assert machine["sha256"] == assets["machine_step"]["sha256"]
    assert "C轴-工作台:1+校准球规:1" in machine["groups"]["C"]["occurrences"]
    local = check_step(ROOT / assets["table_step"]["path"], 6)
    zero = check_step(ROOT / assets["machine_step"]["path"], 54)
    np.testing.assert_allclose(local, [57.2, 17.95, 16.1], rtol=0, atol=1e-6)
    kin = read("data/kinematics.json")
    axes = kin["axes"]
    mount = kin["mounts"]["table"]
    ref = read("data/reference-poses.json")
    np.testing.assert_allclose(
        mount["origin_mm"] + frame(mount["x_direction"], mount["z_direction"]) @ local,
        zero, rtol=0, atol=ref["tolerance"])
    poses = {}
    for case in ref["cases"]:
        drive = case["input"]["drive"]
        expected = case["expected"]
        ball = zero.copy()
        for name in ("C", "A"):
            axis = axes[name]
            pivot = np.array(axis["point_mm"])
            ball = pivot + rotate(axis, drive[name]) @ (ball - pivot)
        ball += np.array(axes["Y"]["direction"]) * drive["Y"]
        reference = expected["table_mm"] + frame(expected["table_x"], expected["table_z"]) @ local
        np.testing.assert_allclose(ball, reference, rtol=0, atol=ref["tolerance"])
        poses[case["name"]] = ball.round(9).tolist()
    return poses


if __name__ == "__main__":
    print(json.dumps(check(), indent=2))
