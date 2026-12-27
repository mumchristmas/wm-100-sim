"""Windows ABI integration tests. No real Hub session, plugin library or machine IO."""
import _ctypes
import base64
import copy
import hashlib
import json
import math
import os
from pathlib import Path
import shutil
import struct
import tempfile
import time
import uuid
import xml.etree.ElementTree as ET
from zipfile import ZipFile

import numpy as np

from abi import Bridge, TEST_APP, labenv
from portable import ASSET, BUILD, DECK, ENGINE, ORIGIN, PINS, import_file, sha

NATIVE_DLL = BUILD / "native/lab/release/wm_fixture_designer.dll"
HOST_SHA = sha(ORIGIN / "XrizoHub.exe")
XM = HOST_SHA == PINS["native_134"]["binaries"]["XrizoHub.exe"]
RELEASE = XM or HOST_SHA == PINS["native_release"]["binaries"]["XrizoHub.exe"]


def lab(tmp):
    labenv(tmp)
    (tmp / "isolated-only.test").touch()
    hub = tmp / TEST_APP
    pins = PINS["native_preview"]
    binaries = PINS["native_134" if XM else "native_release"]["binaries"] if RELEASE else pins["binaries"]
    expected = {**binaries, **{(DECK / p).as_posix(): h for p, h in
                (PINS["standard"]["files"] | pins["separate_parts"]).items()}}
    assert len(expected) == 45
    if XM:
        expected.update({"resource/MachineModel/AirCooling/" + k: h for k, h in PINS["native_134"]["air"].items()})
        assert len(expected) == 50
    for name, h in expected.items():
        assert sha(ORIGIN / name) == h, name
        (hub / name).parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(ORIGIN / name, hub / name)
    sample = hub / "extension/sample/official_step_mesh-renamed.xrext"
    source = next((ORIGIN / "extension/sample").glob("official_step_mesh*.xrext"), None)
    if source:
        sample.parent.mkdir(parents=True)
        shutil.copyfile(source, sample)
    else:
        # The installed Hub may only have the verified plugin under redirected Documents.
        rel = Path("XrizoHub/Extensions/official_step_mesh-1.0.0/bin/win32-x64")
        origin = Path(os.environ.get("WM_DOCS", Path.home() / "Documents")) / rel
        cached = tmp / "Documents" / rel
        cached.mkdir(parents=True)
        for name, digest in ENGINE.items():
            assert sha(origin / name) == digest
            shutil.copyfile(origin / name, cached / name)
    shadow = tmp / "影子插件 A/临时加载/wm_fixture_native.dll"
    shadow.parent.mkdir(parents=True)
    assert b"WM100_TEST_HOME" in NATIVE_DLL.read_bytes()
    shutil.copyfile(NATIVE_DLL, shadow)
    return hub, shadow


def snapshot(directory):
    return {p.relative_to(directory): (sha(p), p.stat().st_mtime_ns)
            for p in directory.rglob("*") if p.is_file()}


def request(ui, op, **payload):
    topic = "placement." + op
    msg = ui.send(topic, json.dumps(payload, ensure_ascii=False))
    if op in ("savePlan", "renamePlan", "deletePlan", "native"):
        start = time.monotonic()
        while msg.get("busy"):
            assert time.monotonic() - start < 60
            time.sleep(0.02)
            msg = ui.send("placement.nativePoll")
        assert msg.get("topic") == topic, msg.get("topic")
    return msg


def invoke(ui, op, **payload):
    msg = request(ui, op, **payload)
    assert not msg.get("error"), (op, msg["error"])
    return msg


def identity(saved):
    return {k: saved[k] for k in ("id", "signature", "label")}


def export(ui, row, error=None):
    response = request(ui, "native", **identity(row))
    assert response["topic"] == "placement.native"
    if error:
        assert error in response.get("error", ""), (error, response.get("error"))
    else:
        assert "error" not in response, response.get("error")
    return response


def save(ui, model, cfg, label):
    return invoke(ui, "savePlan", model=model, config=cfg, label=label, key="")["saved"]


def pose(width=20, depth=30, support=8, round_stock=False):
    return dict(normal="+Z", rotation=0, dx=0, dy=0, dz=0, datum=[0, 0, -21],
                gauge=True, layers=[], blank=dict(mode="fixture", x=0, y=0, round=round_stock,
                w=width, d=width if round_stock else depth, h=35, included=True, support=support))


def read_mesh(data):
    n = struct.unpack_from("<I", data, 80)[0]
    assert n > 0 and len(data) == 84 + 50 * n
    mesh = np.frombuffer(data, offset=84, dtype="3f4,(3,3)f4,u2")["f1"]
    assert np.isfinite(mesh).all()
    return mesh


def order(raw):
    return np.sort(np.ascontiguousarray(raw).reshape(-1, 9).view("V36").reshape(-1))


def sim_coords(mesh, mount=None):
    out = mesh[:, :, [1, 0, 2]].copy()
    x, y, z = (79.9238, 89.9414, 187.34175 if mount == "xm-rails" else 202.34175) if mount else (79.5, 90.5, 197.09)
    out[:, :, 0] -= np.float32(x)
    out[:, :, 1] = -out[:, :, 1] - np.float32(y)
    out[:, :, 2] -= np.float32(z)
    return out


def validate(ui, row, result, count=2):
    mount = row["config"].get("mount")
    path = Path(result["path"])
    assert result["synced"] and path.parent == Path(os.environ["WM100_TEST_HOME"]) / "Documents/XrizoHub/Data/Fixture"
    assert path.name == result["file"] and path.name.startswith("WM100FX_") and path.suffix == ".xrfixture"
    assert result["jaws"] == count and sha(path) == result["sha256"]
    assert len(result["sideGaps"]) == count and len(result["uid"]) == 36
    assert uuid.UUID(result["uid"]).version == 8
    with ZipFile(path) as archive:
        assert archive.testzip() is None
        root = ET.fromstring(archive.read("fixture.xml"))
        assert root.tag == "fixture" and root.get("schemaVersion") == "2" and root.get("machineType") == ("1" if mount else "0")
        assert root.get("description") == ("XM-100" if mount else "WM-100") + " · 离线仿真"
        assert root.get("fixtureUid") == result["uid"] and root.get("pluginId") == "wm_fixture_native"
        assert root.get("displayName") == result["name"] and result["name"].startswith(("XM-100 · " if mount else "") + row["label"] + " · ")
        assert archive.read("preview.png") == base64.b64decode(result["image"].split(",", 1)[1])
        refs = root.findall(".//*[@sha256]")
        paths = {"fixture.xml", "preview.png", "config/fixture.json"}
        roles = ["base"] + [f"jaw_{i+1}" for i in range(count)]
        for role in roles:
            for kind, tag in (("visual", ""), ("collision", "_collision")):
                file = f"models/{role}{tag}.stl"
                paths.add(file)
                node = root.find(f"./models/model[@role='{role}'][@kind='{kind}']")
                assert node.get("path") == file
                assert len(read_mesh(archive.read(file))) == int(node.get("triangles"))
            assert archive.read(f"models/{role}.stl") == archive.read(f"models/{role}_collision.stl")
        assert len(archive.namelist()) == len(paths) == 1 + len(refs)
        assert paths == set(archive.namelist()) == {"fixture.xml", *(e.get("path") for e in refs)}
        for e in refs:
            assert hashlib.sha256(archive.read(e.get("path"))).hexdigest() == e.get("sha256")
        body = [read_mesh(archive.read(f"models/{role}.stl")) for role in roles]
        assert sum(map(len, body)) == result["triangles"]
        config = json.loads(archive.read("config/fixture.json"))
        assert config["name"] == result["name"] and config["fixtureType"] == count - 2
        assert config["machineType"] == int(bool(mount)) and config["railFiles"] == config["collisionRailFiles"] == []
        assert config["keepCalibrationSphere"] and config["stockPlacementAuto"] is False
        assert config["stockShape"] == int(row["config"]["blank"]["round"])
        assert config["stockHeight"] == row["config"]["blank"]["h"]
        assert config["baseFile"] == "base.stl" and config["collisionBaseFile"] == "base_collision.stl"
        assert config["jawFiles"] == [f"{key}.stl" for key in roles[1:]]
        assert config["collisionJawFiles"] == [f"{key}_collision.stl" for key in roles[1:]]
        assert config["collisionBaseSimplifyLevel"] == config["collisionJawSimplifyLevel"] == 0
        assert [layer["id"] for layer in config["layers"]] == roles
        for i, v in enumerate(config["layers"]):
            assert hashlib.sha256(archive.read("models/" + v["name"])).hexdigest() == v["asset"]
            if i:
                assert abs(np.linalg.norm(v["previewAxis"]) - 1) < 1e-5 and v["previewGap"] == 0
        bottom = [config[k] for k in ("stockCenterX", "stockCenterY", "stockBottomZ")]
        assert np.allclose(bottom, result["stockBottom"], atol=1e-6, rtol=0)
        assert config["previewDatum"] == "baseTop"
        base = body[0].astype(float).reshape(-1, 3)
        center = (base.min(0) + base.max(0)) / 2
        center[2] = base[:, 2].max()
        top = max(float(m[:, :, 2].max()) for m in body[1:])
        rel = [config[k] for k in ("stockRefCenterX", "stockRefCenterY", "stockRefBottomZ")]
        assert np.allclose(center + rel, bottom, atol=1.1e-6, rtol=0)
        assert abs(top + config["clampZOffset"] - bottom[2]) < 1.1e-6
    # Independent pre-existing CAD export. No extra sphere, table or stock triangles.
    path = invoke(ui, "export", model=row["model"], config=row["config"], key=row["key"])["path"]
    with ZipFile(path) as design:
        parts = [read_mesh(design.read(p)) for p in design.namelist() if p.startswith("WM100FX_part_")]
        if result.get("contactSize") is not None:
            assembly = json.loads(design.read("WM100FX_assembly.json"))
            assert assembly["config"]["contacts"] == row["config"]["contacts"]
            assert "jawBaseStockSize" not in assembly
            assert assembly["inspectionPlaneSpacingMm"] == result["contactSize"]
        stock = sim_coords(read_mesh(design.read("WM100FX_stock.stl")), mount).reshape(-1, 3)
        desired = (stock.min(0) + stock.max(0)) * 0.5
        desired[2] = stock[:, 2].min()
        assert np.allclose(desired, bottom, atol=0.00005, rtol=0)
        assert np.array_equal(order(sim_coords(np.concatenate(parts), mount)), order(np.concatenate(body)))
    return config, body


def boxes(tmp, radial=False):
    # Closed disconnected shells, deliberately change order between examples.
    shape = [((-35, -25, 0), (35, 25, 8)), ((-26, -15, 8), (-10, 15, 22)),
             ((10, -15, 8), (26, 15, 22))]
    if radial:
        shape = [((16, -3, 8), (26, 3, 22)), ((-13, -22, 8), (-8, -15, 22)),
                 shape[0], ((-13, 15, 8), (-8, 22, 22))]
    raw = bytearray(80) + struct.pack("<I", 12 * len(shape))
    for lo, hi in shape:
        pts = [tuple(hi[k] if i & (1 << k) else lo[k] for k in range(3)) for i in range(8)]
        for a, b, c, d in [(0, 2, 3, 1), (4, 5, 7, 6), (0, 1, 5, 4),
                            (2, 6, 7, 3), (0, 4, 6, 2), (1, 3, 7, 5)]:
            for i, j, k in [(a, b, c), (a, c, d)]:
                raw += struct.pack("<12fH", 0, 0, 0, *pts[i], *pts[j], *pts[k], 0)
    path = tmp / ("三爪 2.stl" if radial else "无分层 虎钳 1.stl")
    path.write_bytes(raw)
    return path


def add_layer(ui, tmp, radial=False):
    reply = import_file(ui, boxes(tmp, radial))
    assert "file" in reply, reply.get("error", list(reply))
    asset = reply["file"]
    cfg = pose(30 if radial else 20, round_stock=radial)
    item = dict(id="part1", on="table", x=0, y=0, z=0, rz=0, rx=0, ry=0,
                label=asset["label"], key=asset["key"], normal="+Z", origin=False)
    cfg["layers"].append(item)
    view = invoke(ui, "preview", model="table", config=cfg, width=480, height=380, designing=True)
    motion = view["layers"][0]["motion"]["preset"]
    if radial:
        motion.update(groups=[0, 1, -1, 2], angle=0, span=32, layout="radial", moves=[0, 0, 0])
    else:
        assert motion["groups"] == [-1, 0, 1]
    return cfg, motion


def suite(tmp):
    hub, dll = lab(tmp)
    pristine = snapshot(hub)
    local = tmp / "Local/WM100FX-Placement"
    ui = Bridge(dll, expected_id=b"wm_fixture_native")

    def feedback(row):
        return next(p["hub"] for p in invoke(ui, "catalog")["plans"] if p["id"] == row["id"])

    try:
        ui.enable()
        ui.smoke()
        status = ui.do(phase="native")
        assert status["release133"] == RELEASE and status["xmReady"] == XM
        assert status["nativeReady"] and not any(status[k] for k in ("backup", "mounted", "restartRequired"))
        for op in (b"placement.switch", b"placement.apply", b"fixture.factory", b"fixture.restart", b"fixture.h35"):
            assert ui.call("invoke", ui.obj, op, b'{"confirmed":true}') != 0
        demo = next(p for p in invoke(ui, "catalog")["plans"] if p.get("demo"))
        first = export(ui, demo)
        assert not first["gapHint"] and first["triangles"] > 1000
        validate(ui, demo, first)
        created = Path(first["path"]).stat().st_mtime_ns
        assert first == export(ui, demo)
        assert Path(first["path"]).stat().st_mtime_ns == created
        export(ui, dict(demo, signature="f" * 64), "变更")
        export(ui, dict(demo, label="过期名字"), "更名")
        print("PASS H35, reproducibility, stale signatures, stale names and disabled legacy commands", flush=True)

        cards = invoke(ui, "cards")["cards"][:6]
        for index, card in enumerate(cards):
            cfg = pose(card["span"], 50, card["z"], card["round"])
            row = save(ui, card["id"], cfg, '测试 <钳口> & "示例" / ' + card["title"])
            msg = export(ui, row)
            config, meshes = validate(ui, row, msg)
            assert config["jawBaseStockSize"] == card["span"]
            assert config["jawClampForm"] == int(card["round"])
            # Slides and any V inserts travel on the same side as the corresponding jaw.
            for side, sign in ((1, 1), (2, -1)):
                assert ((meshes[side].reshape(-1, 3)[:, 0] + 79.5) * sign).mean() > 0
            assert config["jawAxisAngleDeg"] == 0
        print("PASS all six jaw variants including V inserts, model hashes, PNG, names and triangle identity", flush=True)
        for key, height in (("h35", 56), ("thin", 21)):
            cfg = pose(30, 50, height)
            row = save(ui, key, cfg, "旧版示例 " + key)
            config, meshes = validate(ui, row, export(ui, row))
            for side, sign in ((1, 1), (2, -1)):
                assert ((meshes[side].reshape(-1, 3)[:, 0] + 79.5) * sign).mean() > 0
        print("PASS the two legacy 30 mm STEP masters and jaw orientation", flush=True)

        step = tmp / "独立 STEP #2.stp"
        shutil.copyfile(ASSET, step)
        assert import_file(ui, step)["file"]["closed"]
        assert {p.name: sha(p) for p in (local / "Engine-1.0.0-a238d65c").iterdir()} == ENGINE
        print("PASS actual STEP import via verified SDK package in relocated Unicode path", flush=True)

        cfg, motion = add_layer(ui, tmp)
        static = save(ui, "table", cfg, "静态夹具")
        export(ui, static, "卡爪分组")
        assert not feedback(static)["review"] and not feedback(static).get("jaws")
        cfg["layers"][0]["motion"] = motion
        # Both signs are initial projections, including small overlaps within tolerance.
        probe = copy.deepcopy(cfg)
        probe["blank"].update(w=20, d=20)
        for shift, word in ((0.25, "间隙"), (-0.25, "投影重叠"), (0.01, ""), (-0.01, "")):
            probe["layers"][0]["motion"].update(mode="sync", moves=[shift, shift])
            out = invoke(ui, "savePlan", model="table", config=probe, label=f"初始投影 {shift}", key="")
            ack = out["sync"]
            assert ack["synced"] and not ack["review"] and ack["jaws"] == 2
            assert np.allclose(ack["sideGaps"], [shift, shift], atol=0.001), ack["sideGaps"]
            hint = ack["gapHint"]
            assert feedback(out["saved"])["gapHint"] == hint
            if word:
                assert all(s in hint for s in ("初始侧面投影估算", word, "0.25 mm", "不能据此判断夹紧或碰撞"))
            else:
                assert not hint
        review = "此方案只写入各爪的初始位置，Hub 未确认会保留固定侧或独立动作。"
        probe["layers"][0]["motion"].update(mode="fixB", moves=[1, 0])
        out = invoke(ui, "savePlan", model="table", config=probe, label="固定 B", key="")
        assert out["sync"]["synced"] and out["sync"]["review"] == feedback(out["saved"])["review"] == review
        cfg["blank"].update(mode="manual", x=7, y=-4)
        cfg["rotation"] = 90
        motion.update(mode="fixA", moves=[0, 10])
        row = save(ui, "table", cfg, "单边模式")
        assert row["stockOffsetXY"] == [7, -4] and "g54" not in row
        # Reopening a pre-count receipt must not require a rewrite or guess a count.
        book = local / "HubSync" / (row["id"] + ".json")
        old = json.loads(book.read_bytes())
        assert old["current"].pop("jaws") == 2
        old["current"]["gapHint"] = "旧提示"
        book.write_text(json.dumps(old, ensure_ascii=False), encoding="utf-8")
        info = feedback(row)
        assert info["status"] == "synced" and info["review"] == review and not info.get("jaws")
        msg = export(ui, row)
        info = feedback(row)
        assert info["review"] == msg["review"] == review and info["jaws"] == 2
        assert info["gapHint"] == msg["gapHint"] and info["gapHint"] != "旧提示"
        config, mesh = validate(ui, row, msg)
        assert config["jawBaseStockSize"] == 20 and msg["gapHint"]
        assert np.allclose(msg["stockBottom"], [-72.427231, -94.65134, -189.09], atol=1e-5, rtol=0)
        assert [len(a) for a in mesh] == [12, 12, 12]
        assert config["jawAxisAngleDeg"] == 180
        assert abs(mesh[2][:, :, 0].max() - mesh[1][:, :, 0].max() - 46) < 0.001
        cfg["blank"].update(mode="center", x=0, y=0)
        centered = save(ui, "table", cfg, "单边模式")
        second = export(ui, centered)
        assert second["uid"] != msg["uid"] and second["file"] != msg["file"]
        assert np.allclose(np.subtract(msg["stockBottom"], second["stockBottom"]), [7, -4, 0])
        cfg["layers"].append(dict(copy.deepcopy(cfg["layers"][0]), id="part2", on="part1", rz=180))
        stacked = save(ui, "table", cfg, "合并同向滑块")
        _, combined = validate(ui, stacked, export(ui, stacked))
        assert feedback(stacked)["jaws"] == 2
        assert [len(a) for a in combined] == [24, 24, 24]
        cfg["layers"][1]["rz"] = 37
        incompatible = save(ui, "table", cfg, "方向不符")
        export(ui, incompatible, "方向不一致")
        info = feedback(incompatible)
        assert info["status"] == "local" and info["review"] == review and not info.get("jaws")
        cfg["layers"] = cfg["layers"][:1]
        cfg["layers"][0]["motion"].update(layout="z", moves=[0, 0])
        export(ui, save(ui, "table", cfg, "垂直方向"), "平行于台面")
        cfg["layers"][0]["motion"]["layout"] = "linear"
        cfg["dz"] = 3
        export(ui, save(ui, "table", cfg, "未落台面"), "对齐转盘")
        danger = pose(30, 50, 21)
        danger["rotation"] = 90
        export(ui, save(ui, "small", danger, "球规干涉"), "球规")
        print("PASS custom two-jaw setup, fixed side, stock XY, stacked/reversed layers, invalid axes and gauge", flush=True)

        cfg, motion = add_layer(ui, tmp, radial=True)
        cfg["layers"][0].update(motion=motion, rz=15)
        row = save(ui, "table", cfg, "三爪")
        result = export(ui, row)
        assert not result["review"] and not feedback(row)["review"]
        config, mesh = validate(ui, row, result, count=3)
        assert [len(a) for a in mesh] == [12, 12, 12, 12]
        assert abs(config["jawAxisAngleDeg"] - 285) < 1e-4
        assert np.allclose(config["layers"][1]["previewAxis"],
                           [math.sin(math.radians(15)), -math.cos(math.radians(15)), 0], atol=1e-5)
        assert result["gapHint"] and abs(result["sideGaps"][0] - 1) < 0.001
        assert len(result["sideGaps"]) == 3
        motion.update(mode="free", moves=[0, 0.5, 1])
        altered = save(ui, "table", cfg, "三爪")
        changed = export(ui, altered)
        info = feedback(altered)
        assert info["review"] == changed["review"] == review and info["jaws"] == 3
        _, mesh2 = validate(ui, altered, changed, count=3)
        assert result["uid"] != changed["uid"]
        for old, new, distance in zip(mesh, mesh2, [0, 0, 0.5, 1]):
            assert np.allclose(np.linalg.norm(new - old, axis=2), distance, atol=0.00005)
        print("PASS three-jaw, out-of-order fixed body, independent travel, side gaps and new revision", flush=True)

        plans = snapshot(local / "Plans")
        target = Path(changed["path"])
        target.write_bytes(b"external-file")
        export(ui, altered, "替换或修改")
        assert target.read_bytes() == b"external-file"
        assert snapshot(hub) == pristine
        for rel in ("CNCSim.dll", "resource/MachineModel/WaterCooling/collision_model/c_axis.stl"):
            p = hub / rel
            raw = p.read_bytes()
            stamp = p.stat()
            try:
                p.write_bytes(raw + b"!")
                export(ui, row, "不符")
                assert not ui.do("check", "error")["nativeReady"]
                assert "error" in ui.send("placement.native", json.dumps(identity(row)))
            finally:
                p.write_bytes(raw)
                os.utime(p, ns=(stamp.st_atime_ns, stamp.st_mtime_ns))
            assert ui.do("check", "native")["nativeReady"]
        pending = invoke(ui, "native", **identity(row))
        assert pending.get("busy") or pending.get("path")
        ui.disable()
        assert not ui.notices
        assert "error" in ui.send("placement.nativePoll")
        ui.enable()
        ui.do(phase="native")
        assert export(ui, row)["sha256"] == result["sha256"]
        assert snapshot(local / "Plans") == plans
        print("PASS file conflict, host mismatch, finish on disable/re-enable and unchanged plans", flush=True)
    finally:
        ui.disable()
        ui.close()
        _ctypes.FreeLibrary(ui.lib._handle)
    assert not list(tmp.rglob("WM100FX-Guard.exe"))
    assert not list(tmp.rglob("*.tmp"))
    assert not (tmp / "Local/WM100-HubBackups").exists() and not (hub / "WM100FX").exists()
    assert len(list((tmp / "Documents/XrizoHub/Data/Fixture").glob("*.xrfixture"))) >= 10
    assert not list(tmp.rglob("*.part"))
    assert not (local / "Exports/Hub").exists()
    assert snapshot(hub) == pristine
    print("PASS user library only, unchanged host, no backup, guard, manual import or restart", flush=True)


def check_native_fit(tmp):
    """Preview fitted jaws without committing the temporary stock or its jaw travel."""
    _, dll = lab(tmp)
    ui = Bridge(dll, expected_id=b"wm_fixture_native")

    def preview(cfg, **flags):
        stock = cfg["blank"] if cfg["blank"]["included"] else None
        return invoke(ui, "preview", model="table", config=cfg, solidStock=stock,
                      width=480, height=380, designing=True, **flags)

    def fitted(cfg, count, reference, target, opening, min_gap):
        frame = preview(cfg)
        fit = frame.get("fit")
        assert fit and fit["groupCount"] == count, fit
        expected = dict(reference=reference, target=target, delta=(target - reference) / 2,
                        opening=opening, minGap=min_gap)
        for key, value in expected.items():
            assert math.isclose(fit[key], value, abs_tol=0.002), (key, value, fit)
        return frame

    def contacts(cfg, points, want):
        refs = []
        yaw = preview(cfg)["contactOptions"]["yaw"]
        for i, xyz in enumerate(points):
            frame = preview(cfg, selectContact=True, pickedContacts=refs, seq=501+i,
                            yaw=yaw, pitch=38, zoom=1.65)
            assert frame["selectContact"] and not frame["solidStock"] and not frame["fit"]
            assert not invoke(ui, "pick", model="table", stockSeat=True, view=501+i,
                              x=0, y=0).get("contact")
            assert request(ui, "pick", model="table", stockSeat=True, view=500+i,
                           x=.5, y=.5).get("error")
            x, y = np.array(frame["origin"]) + np.array(xyz) @ np.array(frame["axes"])
            hit = invoke(ui, "pick", model="table", stockSeat=True, view=501+i,
                         x=x/480, y=y/380)
            assert hit.get("contact") and hit["side"] == i, (hit, xyz, x, y)
            refs.append(hit["contact"])
            yaw = hit.get("nextYaw")
        assert yaw is None and math.isclose(hit["contactSize"], want, abs_tol=.001), hit
        return refs

    def stepped_jaws(ramp=False):
        # Three closed shells. A 62 mm gripping gap widens to 68 mm at the top.
        facets = []

        def prism(profile, depth, caps, sign=1):
            n = len(profile)
            points = [(sign * x, y, z) for y in (-depth, depth) for x, z in profile]
            faces = list(caps) + [(c+n, b+n, a+n) for a, b, c in caps]
            for i in range(n):
                j = (i+1) % n
                faces.extend([(i, i+n, j+n), (i, j+n, j)])
            for a, b, c in faces:
                if sign < 0:
                    b, c = c, b
                facets.append(struct.pack("<12fH", 0, 0, 0, *points[a], *points[b], *points[c], 0))

        prism([(-48, 0), (48, 0), (48, 8), (-48, 8)], 30, [(0, 1, 2), (0, 2, 3)])
        for sign in (-1, 1):
            if ramp:
                prism([(8, 8), (46, 8), (46, 24), (16, 24)], 16, [(0, 1, 2), (0, 2, 3)], sign)
                continue
            prism([(31, 8), (46, 8), (46, 28), (34, 28), (34, 24), (31, 24)], 16,
                  [(0, 1, 4), (1, 2, 4), (2, 3, 4), (0, 4, 5)], sign)
        path = tmp / ("斜面.stl" if ramp else "62 mm 台阶钳口.stl")
        path.write_bytes(bytes(80) + struct.pack("<I", len(facets)) + b"".join(facets))
        asset = import_file(ui, path)["file"]
        cfg = pose(50, 50)
        layer = dict(id="step1", on="table", x=0, y=0, z=0, rz=0, rx=0, ry=0,
                     label=asset["label"], key=asset["key"], normal="+Z", origin=False)
        cfg["layers"].append(layer)
        preset = preview(cfg)["layers"][0]["motion"]["preset"]
        layer["motion"] = dict(preset, groups=[-1, 0, 1], span=62, angle=0,
                               layout="linear", mode="sync", moves=[0, 0])
        return cfg

    try:
        ui.enable()
        ui.do(phase="native")
        # Local X becomes simulation Y. The 3 mm starting shifts belong in the reference once.
        linear, motion = add_layer(ui, tmp)
        linear["layers"][0]["motion"] = dict(motion, moves=[3, 3])
        fitted(linear, 2, 26, 30, 30, 0)
        linear["rotation"] = 90
        fitted(linear, 2, 26, 20, 20, 0)
        radial, motion = add_layer(ui, tmp, radial=True)
        radial["layers"][0]["motion"] = motion
        for diameter in (30, 40, 30):
            radial["blank"].update(w=diameter, d=diameter)
            fitted(radial, 3, 32, diameter, diameter, 0)

        cfg = stepped_jaws()
        saved = invoke(ui, "savePlan", model="table", config=cfg, label="台阶爪初始姿态", key="")
        ack = saved["sync"]
        assert ack["synced"] and np.allclose(ack["sideGaps"], [6, 6], atol=0.002), ack.get("message")
        assert ack["fit"] == saved["saved"]["fit"]
        assert saved["saved"]["cardRevision"] == (4 if RELEASE else 5)
        assert ack["fit"]["fromBottom"] == RELEASE
        ref0, gap0 = (62, 0) if RELEASE else (68, -3)
        assert abs(ack["fit"]["opening"] - (50 + 2 * gap0)) < .002
        detail = invoke(ui, "inspect", model="table", config=cfg, width=560, height=344)
        assert detail["fit"] == ack["fit"]
        invoke(ui, "inspect", model="table", release=True)
        package = Path(ack["path"])
        with ZipFile(package) as archive:
            for group in (1, 2):
                mesh = read_mesh(archive.read(f"models/jaw_{group}.stl")).reshape(-1, 3)
                radius = np.abs(mesh[:, 1] + 90.5)
                assert np.isclose(radius.min(), 31)
                assert np.isclose(radius[mesh[:, 2] > -197.09 + 25].min(), 34)
        plans = tmp / "Local/WM100FX-Placement/Plans"
        before = snapshot(plans), snapshot(package.parent)
        initial = preview(cfg, motionEditor=True)
        assert not initial.get("fit")
        first = fitted(cfg, 2, ref0, 50, 50 + 2 * gap0, gap0)
        assert first["png"] != initial["png"]
        trial = copy.deepcopy(cfg)
        trial["blank"].update(h=75)
        fitted(trial, 2, ref0, 50, 50 + 2 * gap0, gap0)
        trial["blank"].update(w=80, d=80)
        fitted(trial, 2, ref0, 80, 80 + 2 * gap0, gap0)
        if RELEASE:
            # A stock exactly on the ledge still admits its STL vertices.
            # Above it, the first available land is the narrower upper jaw.
            trial["blank"].update(support=24)
            assert fitted(trial, 2, 62, 80, 86, 3)["fit"]["stepChange"] > 5.99
            trial["blank"].update(support=24.001)
            fitted(trial, 2, 68, 80, 80, 0)
            trial["blank"].update(support=30)
            assert preview(trial)["fit"] is None
        trial["blank"]["included"] = False
        assert not preview(trial).get("fit")
        for flags in (dict(selectSeat=True), dict(exploded=True)):
            assert not preview(cfg, **flags).get("fit")
        for _ in range(2):
            again = fitted(cfg, 2, ref0, 50, 50 + 2 * gap0, gap0)
            assert again["png"] == first["png"]
        assert preview(cfg, motionEditor=True)["png"] == initial["png"]
        assert (snapshot(plans), snapshot(package.parent)) == before
        assert export(ui, saved["saved"])["sha256"] == ack["sha256"]
        lower = contacts(cfg, [(-31, 0, 16), (31, 0, 16)], 62)
        upper = contacts(cfg, [(-34, 0, 26), (34, 0, 26)], 68)
        assert lower != upper
        for pick, ref in ((lower, 62), (upper, 68)):
            test = dict(cfg, contacts=pick)
            frame = preview(test)
            assert frame["contactSize"] == ref and not frame["contactError"]
            assert frame["fit"] == first["fit"]  # Inspection faces do not drive travel.
            row = save(ui, "table", test, "选定接触面")
            ack = export(ui, row)
            data, meshes = validate(ui, row, ack)
            assert row["contactSize"] == ack["contactSize"] == ref
            assert data["jawBaseStockSize"] == 50 and ack["baseStockSize"] == 50
            assert data["jawClampForm"] == 0 and data["jawFollowGain"] == 1
            assert np.allclose([data["stockRefBottomZ"], data["clampZOffset"]], [0, -20], atol=1e-5)
            with ZipFile(package) as original:
                for i in (1, 2):
                    assert np.array_equal(meshes[i], read_mesh(original.read(f"models/jaw_{i}.stl")))
        for ref in (-1.25, 0., 3.125):
            bound = copy.deepcopy(cfg)
            bound["blank"]["stockRefBottomZ"] = ref
            f = preview(bound)
            assert abs(f["baseTop"] - 8) < 1e-5 and abs(f["seatHeight"] - f["baseTop"] - ref) < 1e-6
            if ref:
                assert "error" in request(ui, "savePlan", model="table", config=bound, label="料底未刷新", key="")
            bound["blank"]["support"] = f["seatHeight"]
            row = save(ui, "table", bound, "相对底座顶面")
            data, _ = validate(ui, row, export(ui, row))
            assert data["stockRefBottomZ"] == ref, data["stockRefBottomZ"]
            bound["layers"][0]["z"] = 5
            assert abs(preview(bound)["seatHeight"] - f["seatHeight"] - 5) < 2e-5
            bound["blank"]["stockRefBottomZ"] = -30
            assert preview(bound)["seatError"]
        changed = copy.deepcopy(cfg)
        changed.update(contacts=lower[::-1], rotation=37)
        changed["layers"][0].update(x=1, y=-2, rz=12)
        changed["layers"][0]["motion"].update(moves=[1.5, 1.5])
        changed["blank"].update(w=60, d=60, h=75, support=12)
        assert math.isclose(preview(changed)["contactSize"], 65, abs_tol=.001)
        changed["rotation"] = 0
        if RELEASE:
            # With this angled 60 mm blank the fitted slide now hits the gauge.
            hit = invoke(ui, "savePlan", model="table", config=changed, key="", label="球规边界")
            assert not hit["sync"]["synced"] and "球规" in hit["sync"]["message"]
            changed["blank"].update(w=50, d=50)
        row = save(ui, "table", changed, "接触面跟随初始位置")
        ack = export(ui, row)
        assert math.isclose(ack["contactSize"], 65, abs_tol=.001) and ack["baseStockSize"] != 65
        data, _ = validate(ui, row, ack)
        assert np.allclose([data["stockRefBottomZ"], data["clampZOffset"]], [4, -16], atol=1e-5)
        for fault in ["owner", "mesh", "triangle", "repeated", "wrong_axis", "fixed", "partial"]:
            bad = copy.deepcopy(changed)
            faces = bad["contacts"]
            if fault == "owner":
                faces[0]["owner"]["layer"] = "missing"
            elif fault == "mesh":
                faces[0]["owner"]["mesh"] = "stale"
            elif fault == "triangle":
                faces[0]["face"] = 1_000_000
            elif fault == "repeated":
                faces[1] = faces[0]
            elif fault == "wrong_axis":
                bad["layers"][0]["motion"]["angle"] = 90
            elif fault == "fixed":
                faces[0]["face"] = 0
            else:
                faces.pop()
            assert preview(bad)["contactError"], fault
            saved_bad = save(ui, "table", bad, "已失效的可选校验")
            assert not saved_bad["config"].get("contacts") and not saved_bad["contactSize"], fault
        # Only local inspection metadata changes. Byte-for-byte identity of
        # the original Hub package includes the meshes, config and preview.
        same = invoke(ui, "savePlan", model="table", config=dict(cfg, contacts=upper),
                      key="", label=saved["saved"]["label"], update=saved["saved"]["id"],
                      prior=saved["saved"]["signature"])
        assert same["sync"]["sha256"] == saved["sync"]["sha256"]
        assert same["sync"]["fit"] == saved["sync"]["fit"]
        if RELEASE:
            # A sloping face at the stock bottom is not an STL vertex.
            # The host uses the upper samples even above a 3 mm stock.
            ramp = stepped_jaws(True)
            ramp["blank"].update(support=16, h=3)
            r = preview(ramp)["fit"]
            assert abs(r["reference"] - 32) < .001 and abs(r["delta"] - 9) < .001, r
            assert abs(r["opening"] - 42.01) < .002 and r["minGap"] < -3.99, r

        # Three radial flat lands. The incircle diameter is independent of translation.
        three, groups = add_layer(ui, tmp, radial=True)
        src = bytearray(boxes(tmp, radial=True).read_bytes())
        verts = np.frombuffer(src, offset=84, dtype="3f4,(3,3)f4,u2")["f1"]
        pts = []
        for slot, deg in [(0, 0), (1, -120), (3, 120)]:
            a = math.radians(deg)
            co, si = math.cos(a), math.sin(a)
            verts[slot*12:(slot+1)*12] = verts[:12] @ np.array([[co,si,0],[-si,co,0],[0,0,1]])
            pts.append((16*co, 16*si, 14))
        src_path = tmp / "三爪平面.stl"
        src_path.write_bytes(src)
        file = import_file(ui, src_path)["file"]
        three["layers"][0].update(key=file["key"], label=file["label"])
        groups["tag"] = preview(three)["layers"][0]["motion"]["preset"]["tag"]
        three["layers"][0]["motion"] = groups
        three["contacts"] = contacts(three, pts, 32)
        box = copy.deepcopy(three)
        box["blank"]["round"] = False
        assert "圆坯" in preview(box)["contactError"]
        row = save(ui, "table", three, "三爪接触面")
        ack = export(ui, row)
        assert abs(ack["contactSize"] - 32) < .001
        assert ack["baseStockSize"] == three["blank"]["w"]
        data, _ = validate(ui, row, ack, count=3)
        assert data["fixtureType"] == 1 and data["jawClampForm"] == 0
        print("PASS contact picker, two steps, model references, rotations, radial lands and all stock Z datums", flush=True)
        print("PASS projected jaw fit for linear, radial and stepped jaws, transient stock and unchanged initial meshes",
              flush=True)
    finally:
        ui.disable()
        ui.close()
        _ctypes.FreeLibrary(ui.lib._handle)


def check_long_paths():
    # The Python test host can itself be limited to MAX_PATH. Give its temporary
    # directory an explicit extended prefix for setup/cleanup only. The DLL sees
    # a normal absolute path, just as it would on an installation with long names.
    scratch = str(Path(tempfile.gettempdir()).resolve())
    if scratch[1:3] != ":\\":
        return
    prefix = "\\\\?\\"
    with tempfile.TemporaryDirectory(dir=prefix + scratch, prefix="wm-") as directory:
        root = Path(directory)
        tmp = root / ("多级目录 " + "Q" * max(1, 184 - len(directory)))
        tmp.mkdir()
        _, dll = lab(tmp)
        normal = Path(str(tmp).removeprefix(prefix))
        labenv(normal)
        ui = Bridge(dll, expected_id=b"wm_fixture_native")
        try:
            ui.enable()
            ui.do(phase="native")
            cfg, motion = add_layer(ui, normal)
            cfg["layers"][0]["motion"] = motion
            row = save(ui, "table", cfg, "导出多级目录下的单件夹具验证需要足够长的名称和路径")
            package = export(ui, row)
            files = list((tmp / "Local").rglob("*.stl"))
            assert files and all(len(str(f)) > 264 for f in files)
            assert len(package["path"]) > 260 and not package["path"].startswith(prefix)
            assert sha(Path(prefix + package["path"])) == package["sha256"]
            assert sum(r["id"] == row["id"] for r in invoke(ui, "catalog")["plans"]) == 1
            print("PASS long paths", len(package["path"]), "chars for package,",
                  max(len(str(f)) - 4 for f in files), "chars for STL", flush=True)
        finally:
            ui.disable()
            ui.close()
            _ctypes.FreeLibrary(ui.lib._handle)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="WM100-native-") as directory:
        suite(Path(directory))
    with tempfile.TemporaryDirectory(prefix="WM100-fit-") as directory:
        check_native_fit(Path(directory))
    check_long_paths()
