"""Read back the release archive and exercise previews without activating the plugin."""
import base64
import hashlib
import json
import os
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
        for rel in ("manifest.xml", "assets/main.qml", "assets/Position.qml",
                    "assets/Placement.js", "assets/Handles.qml", "assets/JawControl.qml"):
            assert z.read(rel) == (ROOT / rel).read_bytes()
        for key, src in MASTERS.items():
            assert z.read(f"assets/examples/WM100FX_{key}.step") == src.read_bytes()
        for key, count in (("H35_Vise_30", 7), ("Thin_Vise_30", 7), ("C_Table", 1), ("Gauge", 1)):
            assert len(read(z.read(f"assets/examples/WM100FX_{key}.step"))) == count
        dll = Path(z.extract("bin/win32-x64/wm_fixture_designer.dll", temp))
        guard = z.read("bin/win32-x64/WM100FX-Guard.exe")
        raw = dll.read_bytes()
        manifest = ET.fromstring(z.read("manifest.xml"))
        for field, message in (("displayNameZh", "技术演示"), ("descriptionZh", "夹具碰撞检测仍需实测验证")):
            label = manifest.findtext(field)
            assert message in label and label.encode("utf-8") in raw
        assert "Technology Demo" in manifest.findtext("displayNameEn")
        assert "physical validation" in manifest.findtext("descriptionEn")
        assert b"WM100_TEST_HOME" not in raw and b"WM100_TEST_HOME" not in guard
        assert hashlib.sha256(guard).hexdigest().encode() in raw
        check_templates(raw)
        bridge = Bridge(dll)
        try:
            check_views(bridge)
        finally:
            bridge.close()
            import _ctypes
            _ctypes.FreeLibrary(bridge.lib._handle)
    print("PASS archive, demo notices, STEP masters, guard, ABI v3, eight presets and preview checks")


if __name__ == "__main__":
    check(Path(sys.argv[1]))
