"""Hub 1.3.4. Uses disposable verified paths only, no Hub process or device IO."""
import _ctypes
import copy
import io
import json
import os
from pathlib import Path
import re
import tempfile
from zipfile import ZipFile

import numpy as np

from native_fixture import (Bridge, XM, add_layer, export, import_file, invoke, lab, pose,
                            read_mesh, request, sha, sim_coords, snapshot, validate)
from native_sync import existing


def make_step(path, bridge, width=64):
    """A real closed bridge with two feet, or a flat base on the rail tops."""
    from OCP.BRepPrimAPI import BRepPrimAPI_MakeBox
    from OCP.BRepAlgoAPI import BRepAlgoAPI_Cut
    from OCP.IFSelect import IFSelect_RetDone
    from OCP.STEPControl import STEPControl_AsIs, STEPControl_Writer
    from OCP.gp import gp_Pnt
    from OCP.Message import Message, Message_Gravity
    for printer in Message.DefaultMessenger_s().Printers():
        printer.SetTraceLevel(Message_Gravity.Message_Warning)

    def box(a, b):
        return BRepPrimAPI_MakeBox(gp_Pnt(*a), gp_Pnt(*b)).Shape()

    z = 24 if bridge else 8
    half = 44 if bridge else width / 2
    plate = box((-half, -35, 0), (half, 35, z))
    if bridge:
        plate = BRepAlgoAPI_Cut(plate, box((-35, -36, -1), (35, 36, 16))).Shape()
    writer = STEPControl_Writer()
    for shape in (plate, box((-26, -22, z), (-14, 22, z+16)), box((14, -22, z), (26, 22, z+16))):
        assert writer.Transfer(shape, STEPControl_AsIs) == IFSelect_RetDone
    stream = io.BytesIO()
    assert writer.WriteStream(stream) == IFSelect_RetDone
    data = re.sub(rb"'\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d'", b"'2026-12-26T00:00:00'", stream.getvalue(), count=1)
    path.write_bytes(data)
    return path


def plate_config(ui, tmp, bridge=False, width=64):
    tag = "圆面跨轨" if bridge else "硬轨平底"
    path = make_step(tmp / (tag + str(width) + ".step"), bridge, width)
    asset = import_file(ui, path)["file"]
    assert asset["closed"]
    config = pose(40, 32, 24 if bridge else 8)
    config["mount"] = "xm-disc" if bridge else "xm-rails"
    config["blank"]["h"] = 45
    item = dict(id="part1", on="table", x=0, y=0, z=0, rz=0, rx=0, ry=0,
                label=tag, key=asset["key"], normal="+Z", origin=False)
    config["layers"].append(item)
    view = preview(ui, config)
    preset = view["layers"][0]["motion"]["preset"]
    item["motion"] = dict(preset, groups=[-1, 0, 1], span=28, angle=0,
                          layout="linear", mode="sync", moves=[0, 0])
    return config


def preview(ui, config, **kwargs):
    return invoke(ui, "preview", model="table", config=config, solidStock=config.get("blank"),
                  designing=True, width=690, height=525, **kwargs)


def probe(ui, c, tag, error=None, jaws=2):
    result = invoke(ui, "savePlan", model="table", config=c, label=tag, key="")
    row, ack = result["saved"], result["sync"]
    assert row["config"]["mount"] == c["mount"]
    if error:
        assert not ack["synced"] and error in ack["message"], ack.get("message")
        return
    assert ack["synced"], ack.get("message")
    cfg, parts = validate(ui, row, ack, jaws)
    assert export(ui, row)["sha256"] == ack["sha256"]
    return row, ack, cfg, parts


def hit(ui, frame, point, seat=False):
    p = np.array(frame["origin"]) + np.dot(point, np.array(frame["axes"]))
    return invoke(ui, "pick", model="table", view=frame["seq"], stockSeat=seat,
                  x=p[0]/frame["viewSize"][0], y=p[1]/frame["viewSize"][1])


def check_mount(ui, root):
    c = pose()
    del c["blank"]
    first = None
    for i, mode in enumerate(["xm-disc", "xm-rails"]):
        c["mount"] = mode
        angled = preview(ui, c, yaw=43, pitch=32)
        if not i:
            disc_view = angled
        else:
            assert angled["scale"] == disc_view["scale"]
            np.testing.assert_allclose(angled["gauge"], disc_view["gauge"], rtol=0, atol=0.001)
            assert abs(disc_view["origin"][1] - angled["origin"][1] - angled["axes"][2][1]*(-15)) < .001
        f = preview(ui, c, yaw=0, pitch=90, seq=601+i)
        assert not f["mountIssue"] and not f["collision"]
        for x, y, target in [(-51, 0, "xm-disc"), (24, 5, "xm-rails"),
                             (-24, 10, "xm-rails"), (-24, 0, None), (24, 0, None), (0, 0, None), (55.32, 17.42, None)]:
            assert hit(ui, f, [x, y, 0]).get("mount") == target, (x, y, hit(ui, f, [x,y,0]))
        with ZipFile(invoke(ui, "export", model="table", config=c)["path"]) as z:
            assert not any(k.endswith(".step") for k in z.namelist())
            record = json.loads(z.read("WM100FX_assembly.json"))
            assert record["config"]["mount"] == mode and record["simulationOriginMm"][2] == -202.34175 + i*15
            solids = []
            for role, original in [("C_Table", "base"), ("Gauge", "calibration_sphere")]:
                mesh = read_mesh(z.read("WM100FX_" + role + ".stl"))
                ref = read_mesh((root / "resource/MachineModel/AirCooling/CNCSim_fixture" / (original + ".stl")).read_bytes())
                assert len(mesh) == len(ref)
                np.testing.assert_allclose(sim_coords(mesh, mode), ref, atol=1e-5, rtol=0)
                solids.append(mesh)
            if first is None:
                first = solids
            else:
                for before, after in zip(first, solids):
                    np.testing.assert_allclose(before, after + [0, 0, 15], atol=1e-5, rtol=0)
            assert len(read_mesh(z.read("WM100FX_assembly.stl"))) == sum(map(len,solids))
    assert "error" in request(ui, "preview", model="table", config=dict(c, mount="other"))
    assert "error" in request(ui, "preview", model="table", config=dict(c, mount=None))
    print("PASS real XM table and gauge, both selectable rails, disc, screw exclusions, exact 15 mm, stale/unknown profile", flush=True)


def shared_plan(ui, tmp):
    """Switch one plan between machines. An unsafe placement must keep the last good package."""
    flat = plate_config(ui, tmp)
    del flat["mount"]
    prior = None
    first = None
    active = None
    for mode in (None, "xm-rails", "xm-disc", "xm-rails", None):
        cfg = dict(flat, mount=mode) if mode else flat
        update = dict(update=prior["id"], prior=prior["signature"], priorLabel=prior["label"]) if prior else {}
        reply = invoke(ui, "savePlan", model="table", label="通用工装", key="", config=cfg, **update)
        row, msg = reply["saved"], reply["sync"]
        assert row["config"] == cfg and (not prior or row["id"] == prior["id"])
        assert sum(p["label"] == row["label"] for p in invoke(ui, "catalog")["plans"]) == 1
        prior = row
        if mode == "xm-disc":
            assert not msg["synced"] and msg["state"]["status"] == "older" and "固定硬轨" in msg["message"]
            assert sha(Path(active["path"])) == active["sha256"]
            assert "工装侵入" in preview(ui, cfg)["mountIssue"]
            continue
        config, pieces = validate(ui, row, msg)
        if first is None:
            first = msg, config, pieces
        elif mode:
            shift = [-0.4238, 0.5586, 9.74825]
            for wm, xm in zip(first[2], pieces):
                np.testing.assert_allclose(wm.astype(float) + shift, xm, atol=0.00003, rtol=0)
            for field in ("jawAxisAngleDeg", "jawBaseStockSize", "jawClampForm", "stockHeight"):
                assert config[field] == first[1][field]
        else:
            assert first[0]["sha256"] == msg["sha256"] and first[1] == config
        folder = Path(msg["path"]).parent
        assert list(folder.glob("*.xrfixture")) == [Path(msg["path"])]
        active = msg
    invoke(ui, "deletePlan", **existing(prior), confirmed=True)
    assert not list(folder.glob("*.xrfixture"))
    print("PASS one plan, one receipt, one file, safe rejected mount, WM return is byte-identical", flush=True)


def shared_kits(ui):
    variants = invoke(ui, "cards")["cards"][:6]
    variants += [dict(id="h35", z=56, round=False, span=30), dict(id="thin", z=21, round=False, span=30)]
    for spec in variants:
        c = dict(pose(spec["span"], 50, spec["z"], spec["round"]), mount="xm-rails")
        result = invoke(ui, "savePlan", model=spec["id"], label=spec["id"], key="", config=c)
        cfg, parts = validate(ui, result["saved"], result["sync"])
        assert cfg["jawClampForm"] == int(spec["round"])
        assert abs(float(parts[0][:, :, 2].min()) + 187.34175) < 0.00002
        assert abs(cfg["stockBottomZ"] - spec["z"] + 187.34175) < 0.00002
        invoke(ui, "deletePlan", **existing(result["saved"]), confirmed=True)
    print("PASS six shared kits and two legacy masters, XM rail support and native jaw meshes", flush=True)


def suite(tmp):
    root, dll = lab(tmp)
    pristine = snapshot(root)
    ui = Bridge(dll, expected_id=b"wm_fixture_native")
    try:
        ui.enable()
        assert ui.do(phase="native")["xmReady"] == XM
        if not XM:
            assert "error" in request(ui, "preview", model="table", config=dict(pose(), mount="xm-rails"))
            print("PASS WM-only host rejects XM instead of falling back")
            return
        check_mount(ui, root)
        shared_plan(ui, tmp)
        shared_kits(ui)
        for bridge in (False, True):
            c = plate_config(ui, tmp, bridge)
            mode = c["mount"]
            f = preview(ui, c)
            h, origin = (24, -202.34175) if bridge else (8, -187.34175)
            assert not f["mountIssue"] and not f["collision"] and abs(f["baseTop"]-h)<2e-5
            assert abs(f["fit"]["opening"]-32)<.001 and abs(f["fit"]["delta"]-2)<.001
            select = preview(ui, c, selectSeat=True, yaw=0, pitch=90, seq=800)
            picked = hit(ui, select, [0,0,h], True)
            assert picked["seat"], picked
            c["seat"] = picked["seat"]
            assert abs(preview(ui, c)["seatHeight"]-h)<1e-5
            row, ack, cfg, parts = probe(ui, c, "圆面桥板" if bridge else "硬轨底座")
            assert all(abs(cfg[k]-v)<0.001 for k, v in
                       [("stockBottomZ", origin+h), ("stockRefBottomZ", 0),
                        ("stockCenterX", -79.9238), ("stockCenterY", -89.9414)])
            assert abs(parts[0][:,:,2].min()-origin)<0.00002
            assert abs(parts[0][:,:,2].max()-origin-h)<0.00002
            assert abs(cfg["clampZOffset"]+16)<0.00002 and cfg["jawBaseStockSize"] == 32
            assert not row["needsEdit"] and all(abs(x) < .001 for x in f["fit"]["sideGaps"])
            rev = invoke(ui, "renamePlan", **existing(row), label="已改名 "+mode)
            assert rev["sync"]["synced"] and not Path(ack["path"]).exists()
            validate(ui, rev["saved"], rev["sync"])
            invoke(ui,"deletePlan", **existing(rev["saved"]), confirmed=True)
            assert not Path(rev["sync"]["path"]).exists()
            print("PASS", mode, "STEP import, live seat pick, jaw travel, mesh, collision pair, base, stock, receipt, rename, delete", flush=True)

        flat = plate_config(ui, tmp)
        bad = dict(flat, mount="xm-disc")
        probe(ui, bad, "跨硬轨", "固定硬轨")
        # Same disc plan, but only one corner crosses the rib after a rotation.
        bridge = plate_config(ui, tmp, True)
        high = dict(bridge, mount="xm-rails")
        probe(ui, high, "悬空桥板", "未接触硬轨面")
        assert "圆盘面" in preview(ui, high)["mountIssue"]
        probe(ui, dict(bridge, rotation=90), "翻转桥板", "固定硬轨")
        probe(ui, dict(bridge, dx=8), "偏位桥板", "固定硬轨")
        narrow = plate_config(ui, tmp, width=24)
        probe(ui, narrow, "硬轨之间", "未接触")
        assert "未接触" in preview(ui, narrow)["mountIssue"]
        low_stock = copy.deepcopy(bridge)
        low_stock["blank"]["support"] = 5
        probe(ui, low_stock, "毛坯过低", "毛坯侵入")
        probe(ui, dict(flat,dx=28), "球规干涉", "球规")
        test = copy.deepcopy(flat)
        test["blank"].update(mode="manual", x=5, y=-4, stockRefBottomZ=1.5, support=9.499999)
        _, _, cfg, _ = probe(ui, test, "偏心与承托")
        assert abs(cfg["stockRefBottomZ"]-1.5)<.00002
        assert abs(cfg["stockCenterX"]-(-79.4993123+5))<.00001
        assert abs(cfg["stockCenterY"]-(-89.99194931-4))<.00001
        print("PASS disc & rail interference, missing support, low stock, gauge, XY offsets, base-relative Z",flush=True)
        radial, motion = add_layer(ui, tmp, radial=True)
        radial["layers"][0]["motion"] = motion
        radial["mount"] = "xm-rails"
        row, ack, cfg, _ = probe(ui, radial, "三爪", jaws=3)
        assert cfg["fixtureType"] == cfg["stockShape"] == 1
        # A cached viewport can never override a failed on-disk check at publish time.
        path = root / "resource/MachineModel/AirCooling/CNCSim_fixture/base.stl"
        original, stat = path.read_bytes(), path.stat()
        try:
            path.write_bytes(original+b"!")
            export(ui, row, "XM-100")
            assert not ui.do("check", "native")["xmReady"]
            assert sha(Path(ack["path"])) == ack["sha256"]
            assert request(ui, "preview", model="table", config=radial).get("error")
            demo = next(p for p in invoke(ui, "catalog")["plans"] if p.get("demo"))
            assert export(ui, demo)["synced"]
        finally:
            path.write_bytes(original)
            os.utime(path, ns=(stat.st_atime_ns,stat.st_mtime_ns))
        assert ui.do("check", "native")["xmReady"]
        assert sha(Path(export(ui,row)["path"])) == ack["sha256"]
        print("PASS XM radial chuck, per-publish integrity, WM independent of invalid XM resources",flush=True)
    finally:
        ui.disable()
        ui.close()
        _ctypes.FreeLibrary(ui.lib._handle)
    assert snapshot(root) == pristine


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="xm-table-") as directory:
        suite(Path(directory))
