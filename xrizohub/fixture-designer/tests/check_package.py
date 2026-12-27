"""Read back the release archive and exercise previews without activating the plugin."""
import base64
import hashlib
import json
import os
import re
from pathlib import Path
import sys
import tempfile
import xml.etree.ElementTree as ET
from zipfile import ZipFile

from abi import Bridge

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from tools.geometry import KITS, MASTERS, read


def check_templates(dll):
    folder = Path(os.environ.get("CARGO_TARGET_DIR", ROOT / "target")) / "cad"
    poses = {"B": "(0.,0.,21.)", "R": "(0.,12.,21.)", "L": "(0.,-12.,21.)",
             "Z": "(0.,0.,1.)", "X": "(1.,0.,0.)"}
    for name, pieces in KITS.items():
        raw = (folder / f"WM100FX_{name}.tpl").read_bytes()
        assert raw in dll
        for key, value in poses.items():
            raw = raw.replace(f"@{key}@".encode(), value.encode())
        assert len(read(raw)) == 5 + 2 * len(pieces)


def check_views(bridge):
    bridge.smoke()
    basic = dict(normal="+Z", rotation=0, datum=[0, 0, -21], dx=0, dy=0, dz=0, gauge=True)

    def preview(model, config, **extra):
        req = dict(model=model, config=config, width=402, height=319, **extra)
        result = bridge.send("placement.preview", json.dumps(req))
        assert result["topic"] == "placement.preview" and result["model"] == model
        return result

    first = dict(model="thin", config=basic, width=650, height=385)
    full = bridge.send("placement.inspect", json.dumps(first))["png"]
    zoom = bridge.send("placement.inspect", json.dumps(dict(first, zoom=1.7, pitch=23)))["png"]
    assert full.startswith("data:image/png;base64,") and full != zoom
    assert bridge.send("placement.inspect", '{"release":true}')["released"]
    cards = bridge.send("placement.cards")["cards"]
    assert [c["id"] for c in cards] == ["small", "large", "small_v", "big_v", "upper", "case35", "vise", "table"]
    for card in cards:
        cfg = basic.copy()
        if card["span"]:
            cfg["blank"] = dict(mode="fixture", x=0, y=0, w=card["span"], d=50, h=35,
                                round=card["round"], support=card["z"], included=True)
        view = preview(card["id"], cfg, solidStock=cfg.get("blank"))
        layers = preview(card["id"], cfg, exploded=True, solidStock=cfg.get("blank"))
        assert not view["collision"] and abs(view["bounds"][0][2]) < 0.001
        assert view["bounds"] == layers["bounds"] and view["ball"] == layers["ball"]
        assert base64.b64decode(view["png"].split(",", 1)[1]).startswith(b"\x89PNG")
        if card["span"]:
            assert view["span"] == card["span"] and view["png"] != layers["png"]
    for model in ("small", "small_v", "case35"):
        fast = preview(model, basic, fast=True)
        full = preview(model, basic, fast=False)
        for key in ("bounds", "delta", "wcs", "r", "t", "travel", "collision"):
            assert fast[key] == full[key]
    assert preview("small", dict(basic, rotation=90), fast=True)["collision"]
    assert not preview("small", basic, fast=True)["collision"]


def check(path):
    with tempfile.TemporaryDirectory() as temp, ZipFile(path) as z:
        assert z.testzip() is None
        manifest = ET.fromstring(z.read("manifest.xml"))
        name = manifest.findtext("name")
        native = name == "wm_fixture_native"
        assert native or name == "wm_fixture_designer"
        assert path.name == f"{name}-win32-x64-{manifest.findtext('version')}.xrext"
        assert manifest.findtext("runtime/library") == name + ".dll"
        assert manifest.findtext("pluginUid") == ("1483522092" if native else "1483522091")
        assert z.read("manifest.xml") == (ROOT / ("manifest-native.xml" if native else "manifest.xml")).read_bytes()
        assert len(z.namelist()) == len(set(z.namelist()))
        for rel in ("assets/main.qml", "assets/Position.qml",
                    "assets/Placement.js", "assets/Handles.qml", "assets/JawControl.qml", "assets/MountChoice.qml"):
            assert z.read(rel) == (ROOT / rel).read_bytes()
        for key, src in MASTERS.items():
            assert z.read(f"assets/examples/WM100FX_{key}.step") == src.read_bytes()
        for key, count in (("H35_Vise_30", 7), ("Thin_Vise_30", 7), ("C_Table", 1), ("Gauge", 1)):
            assert len(read(z.read(f"assets/examples/WM100FX_{key}.step"))) == count
        binary = "bin/win32-x64/" + name + ".dll"
        dll = Path(z.extract(binary, temp))
        guard_name = "bin/win32-x64/WM100FX-Guard.exe"
        assert {k for k in z.namelist() if k.startswith("bin/")} == ({binary} if native else {binary, guard_name})
        raw = dll.read_bytes()
        for field, message in (("displayNameZh", "夹具设计器" if native else "技术演示"), ("descriptionZh", "碰撞报警仅供离线核对" if native else "夹具碰撞检测仍需实测验证")):
            label = manifest.findtext(field)
            assert message in label and label.encode("utf-8") in raw
        if native:
            assert manifest.findtext("displayNameZh") == "夹具设计器"
            assert manifest.findtext("displayNameEn") == "Fixture Designer"
            for member in z.namelist():
                if member.endswith((".xml", ".qml", ".js", ".dll")):
                    payload = z.read(member)
                    assert "技术演示".encode() not in payload and b"technology demo" not in payload.lower(), member
        else:
            assert "Technology Demo" in manifest.findtext("displayNameEn")
        assert "physical validation" in manifest.findtext("descriptionEn")
        assert b"WM100_TEST_HOME" not in raw
        if native:
            # Marketplace checks cover both languages and the entire archive, including assets.
            for tag in ("name", "displayNameZh", "displayNameEn", "descriptionZh",
                        "descriptionEn", "author", "keywords"):
                assert not re.search(r"官方|official|xrizo|xhorse3d", manifest.findtext(tag), re.I), tag
            assert [m for m in z.namelist() if m.lower().endswith((".dll", ".so", ".dylib"))] == [binary]
            # The host UI reads both the manifest and UTF-8 text from the plugin DLL.
            for member in z.namelist():
                if member.endswith((".xml", ".qml", ".js", ".dll")):
                    data = z.read(member)
                    assert not re.search(rb"1\.3\.\d+-\d+|1\.3\.2\b", data), member
                    assert not any(word.encode() in data for word in ("研发版", "内部开发版")), member
            for value in ("Hub 1.3.3 正式版", "Hub 1.3.4 正式版", "XM-100", "WM-100"):
                assert value in manifest.findtext("descriptionZh")
            assert b"WM100FX-Guard.exe" not in raw and b"placement.nativePoll" in raw
            assert not any(k.lower().endswith((".exe", ".nc", ".xrfixture")) for k in z.namelist())
        else:
            guard = z.read(guard_name)
            assert b"WM100_TEST_HOME" not in guard and hashlib.sha256(guard).hexdigest().encode() in raw
        check_templates(raw)
        bridge = Bridge(dll, expected_id=name.encode())
        try:
            check_views(bridge)
            if native:
                # The actual shipping DLL must remain inactive under a non-Hub
                # host, even when isolated test variables happen to be present.
                bridge.enable()
                status = bridge.do(phase="error")
                assert status["native"] and not status["nativeReady"] and not status["backup"]
                assert "error" in bridge.send("placement.native")
                assert bridge.call("invoke", bridge.obj, b"fixture.restart", b"{}") != 0
                bridge.disable()
                assert not bridge.notices
        finally:
            bridge.close()
            import _ctypes
            _ctypes.FreeLibrary(bridge.lib._handle)
    print(f"PASS {name} archive, display name, simulation notice, STEP masters, runtime files, ABI v3 and eight presets")


if __name__ == "__main__":
    check(Path(sys.argv[1]))
