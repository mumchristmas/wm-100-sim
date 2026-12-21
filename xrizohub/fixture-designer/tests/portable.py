"""Exercise the isolated DLL from a non-default installation, with no live Hub access."""
import _ctypes
import hashlib
import json
import os
from pathlib import Path
import shutil
import tempfile
import time
from zipfile import ZipFile

from abi import Bridge, TEST_APP, labenv

ROOT = Path(__file__).resolve().parents[1]
BUILD = Path(os.environ["CARGO_TARGET_DIR"])
BIN = BUILD / "lab/release"
ORIGIN = Path(os.environ["WM100_HUB_DIR"])
PINS = json.loads((ROOT / "pins.json").read_bytes())
DECK = Path("resource/MachineModel/WaterCooling")
ENGINE = PINS["step_engine"]
ASSET = ROOT.parents[1] / "cad/jaws/WM-100-Flat-Large-R.step"


def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()


def import_file(ui, path):
    msg = ui.send("placement.import", json.dumps({"path": path.as_uri()}))
    start = time.monotonic()
    while msg.get("busy") and time.monotonic() - start < 75:
        time.sleep(0.03)
        msg = ui.send("placement.poll")
    assert not msg.get("busy"), msg
    return msg


def test(tmp):
    labenv(tmp)
    (tmp / "isolated-only.test").touch()
    hub = tmp / TEST_APP
    deck = hub / DECK
    bins = PINS["standard"]["binaries"]
    original = PINS["standard"]["files"]
    for name in [*bins, *(DECK / key for key in original)]:
        (hub / name).parent.mkdir(exist_ok=True, parents=True)
        shutil.copyfile(ORIGIN / name, hub / name)
    # Keep the loaded plugin and the app in unrelated directories. Shadow
    # copies also live outside the installation tree on the real host.
    shadow = tmp / "影子 插件目录" / "a1.b2"
    shadow.mkdir(parents=True)
    dll = shadow / "wm_fixture_designer.dll"
    for name in [dll.name, "WM100FX-Guard.exe"]:
        assert b"WM100_TEST_HOME" in (BIN / name).read_bytes()
        shutil.copyfile(BIN / name, shadow / name)
    step = tmp / "外部 夹具 #1.stp"
    shutil.copyfile(ASSET, step)
    cache = tmp / "Local/WM100FX-Placement/Engine-1.0.0-a238d65c"
    sample = hub / "extension/sample"
    sample.mkdir(parents=True)
    sample_pkg = sample / "official_step_mesh-renamed.xrext"
    ui = Bridge(dll)
    try:
        ui.enable()
        ui.do(phase="first")
        # Neither the current directory nor a different install is a source.
        fail = import_file(ui, step)
        assert "未找到官方 STEP" in fail["error"] and str(hub) in fail["error"], fail
        stl = deck / "CNCSim_fixture/cube_small_r.stl"
        assert import_file(ui, stl)["file"]["key"] == sha(stl)
        print("PASS missing converter identifies the running installation; STL still imports")
        sample_pkg.write_bytes(b"not a supported archive")
        err = import_file(ui, step)["error"]
        assert "版本不匹配" in err and sample_pkg.name in err, err
        sample_pkg.unlink()
        print("PASS unsupported package rejected without execution")
        sources = sorted((ORIGIN / "extension/sample").glob("official_step_mesh*.xrext"))
        if sources:
            pkg = sources[0]
            plugin = tmp / "Documents/XrizoHub/Extensions/official_step_mesh-1.0.0/bin/win32-x64"
            plugin.mkdir(parents=True)
            with ZipFile(pkg) as z:
                for name, pin in ENGINE.items():
                    file = plugin / name
                    file.write_bytes(z.read("bin/win32-x64/" + name))
                    assert sha(file) == pin
            worker = plugin / "stp_to_stl_worker.exe"
            data = worker.read_bytes()
            worker.write_bytes(data + b"!")
            assert "版本不匹配" in import_file(ui, step)["error"]
            # A damaged installation must not mask a valid host-local package.
            shutil.copyfile(pkg, sample_pkg)
            assert import_file(ui, step)["file"]["closed"]
            sample_pkg.unlink()
            cache.rename(tmp / "fallback cache")
            print("PASS verified sample used after mismatched installed worker")
            worker.write_bytes(data)
            m = import_file(ui, step)
            assert m["file"]["key"] == sha(step) and m["file"]["closed"], m
            assert {p.name: sha(p) for p in cache.iterdir()} == ENGINE
            print("PASS installed-only converter, all dependency hashes and real STEP import")
            plugin.rename(tmp / "removed plugin")
            assert import_file(ui, step)["file"]["closed"]
            damaged = cache / "stp_to_stl_worker.exe"
            damaged.write_bytes(data + b"?")
            assert "缓存校验失败" in import_file(ui, step)["error"]
            cache.rename(tmp / "invalid cache")
            shutil.copyfile(pkg, sample_pkg)
            assert import_file(ui, step)["file"]["closed"]
            print("PASS cached engine after move, rejected changed cache and imported from relative package")
        else:
            print("SKIP live converter cases (no official sample package in input)")
        ui.do("h35", "h35")
        assert all(sha(deck / n) == v for n, v in PINS["test"].items())
        ui.do("factory", "factory")
        assert all(sha(deck / n) == v for n, v in original.items())
        print("PASS shadow DLL found its own guard; all 32 files restored")
        ui.disable()
        # A legacy vault is discovered relative to the *matching* installation
        # only. Leave its existing backup untouched during recovery.
        old = Path("先前安装") / "Xhorse/XrizoHub"
        prior = tmp / old
        prior.parent.mkdir(parents=True)
        hub.rename(prior)
        old_vault = tmp / "先前安装/WM100FX"
        (prior / "WM100FX").rename(old_vault)
        labenv(tmp, old)
        before = {p: p.stat().st_mtime_ns for p in old_vault.glob("*/Original/*/*")}
        assert len(before) == 32
        ui.enable()
        ui.do(phase="factory")
        os.environ["WM100_TEST_CRASH"] = "1"
        try:
            ui.do("h35", "error")
        finally:
            del os.environ["WM100_TEST_CRASH"]
        assert len(list(old_vault.glob("*/active.txt"))) == 1
        ui.do("factory", "factory")
        assert not list(old_vault.glob("*/active.txt"))
        assert not (prior / "WM100FX").exists()
        assert all(sha(prior / DECK / n) == v for n, v in original.items())
        assert all(p.stat().st_mtime_ns == ns for p, ns in before.items())
        print("PASS legacy recovery after interrupted write, no backup overwritten")
    finally:
        ui.disable()
        ui.close()
        _ctypes.FreeLibrary(ui.lib._handle)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="装配 验证 ", dir=BUILD) as folder:
        test(Path(folder))
