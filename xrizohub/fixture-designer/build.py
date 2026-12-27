"""Build the Windows x64 XrizoHub package and its standalone source archive."""
import argparse
import hashlib
import os
from pathlib import Path
import subprocess
import sys
import tomllib
import xml.etree.ElementTree as ET
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

from OCP.Message import Message, Message_Gravity

from tools.geometry import MASTERS, TABLE, export_models
from tools.meshes import h35, preview

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
TARGET = Path(os.getenv("CARGO_TARGET_DIR", HERE / "target")).resolve()
PACKAGE = tomllib.loads((HERE / "Cargo.toml").read_text("utf-8"))["package"]
NAME = PACKAGE["name"]
# The two plugin IDs have independent release lines. Cargo tracks the native plugin.
LEGACY_VERSION = ET.parse(HERE / "manifest.xml").findtext("version")


def plugin_version(native):
    return PACKAGE["version"] if native else LEGACY_VERSION
UI = ("assets/main.qml", "assets/Handles.qml", "assets/Position.qml", "assets/Placement.js", "assets/JawControl.qml", "assets/MountChoice.qml")
GUARD = "WM100FX-Guard.exe"
LIB = NAME + ".dll"
NATIVE = "wm_fixture_native"


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def compile_pair(cad, isolated=False, *, native=False):
    host = subprocess.check_output(["rustc", "-vV"], text=True)
    gnu = "host: x86_64-pc-windows-gnu" in host
    if not gnu and "host: x86_64-pc-windows-msvc" not in host:
        raise RuntimeError("Use a Windows x64 Rust toolchain")

    target = TARGET / "native" if native else TARGET
    if isolated:
        target /= "lab"
    env = dict(os.environ, WM100FX_CAD=str(cad), WM100FX_VERSION=plugin_version(native))
    flags = []
    extra = []
    if gnu:
        flags = ["-C", "link-self-contained=yes", "-C", "linker=rust-lld.exe",
                 "-C", "linker-flavor=ld.lld", "-C", "target-feature=+crt-static",
                 "-C", "link-arg=--no-insert-timestamp"]
        extra = ["--", "-C", "link-arg=--entry=DllMainCRTStartup"]
    # Rust panic locations otherwise include the builder's local registry path.
    for folder, alias in [(Path.home(), "home"), (ROOT, "wm-100-sim"),
                          (Path(os.getenv("CARGO_HOME", Path.home() / ".cargo")), "cargo")]:
        flags.append(f"--remap-path-prefix={folder.resolve()}={alias}")
    env["CARGO_ENCODED_RUSTFLAGS"] = "\x1f".join(flags)
    args = ["--locked", "--release", "--target-dir", str(target)]
    features = (["isolated"] if isolated else []) + (["native-preview"] if native else [])
    if features:
        args += ["--features", ",".join(features)]
    bin_dir = target / "release"
    if not native:
        subprocess.run(["cargo", "build", *args, "--bin", "WM100FX-Guard"], cwd=HERE, env=env, check=True)
        env["WM100FX_GUARD_SHA"] = digest(bin_dir / GUARD)
    subprocess.run(["cargo", "rustc", *args, "--lib", *extra], cwd=HERE, env=env, check=True)
    if not native and env["WM100FX_GUARD_SHA"].encode() not in (bin_dir / LIB).read_bytes():
        raise RuntimeError("Plugin and guard are not paired")
    for path in ([bin_dir / LIB] if native else [bin_dir / GUARD, bin_dir / LIB]):
        raw = path.read_bytes()
        if (b"WM100_TEST_HOME" in raw) != isolated:
            raise RuntimeError(f"Unexpected test mode for {path.name}")
        if str(Path.home()).encode() in raw or str(Path.home()).encode("utf-16-le") in raw:
            raise RuntimeError(f"Found a local profile path in {path.name}")
    return bin_dir


def source_files(*, native=False):
    # Keep the relative cad/ and xrizohub/ layout in the independent source archive.
    files = [TABLE, *MASTERS.values()]
    for pattern in ("README.md", "NATIVE-PREVIEW.md", "build.py", "requirements.txt", "manifest.xml",
                    "manifest-native.xml", "pins.json",
                    "Cargo.toml", "Cargo.lock", *UI, "src/*.rs", "tools/*.py", "tests/*.py",
                    "vendor/xrizo-plugin-abi/Cargo.toml", "vendor/xrizo-plugin-abi/LICENSE",
                    "vendor/xrizo-plugin-abi/src/lib.rs"):
        matches = list(HERE.glob(pattern))
        if not matches:
            raise FileNotFoundError(pattern)
        files.extend(matches)
    label = "fixture-native-preview" if native else "fixture"
    prefix = f"wm100-{label}-{plugin_version(native)}"
    return {f"{prefix}/{p.relative_to(ROOT).as_posix()}": p for p in files}


def archive(path, files):
    temp = path.with_suffix(path.suffix + ".partial")
    with ZipFile(temp, "w") as z:
        for name in sorted(files, key=lambda n: (n != "manifest.xml", n)):
            # Use a fixed ZIP timestamp even when the checkout has new mtimes.
            z.writestr(ZipInfo(name), files[name].read_bytes(), ZIP_DEFLATED, compresslevel=9)
    with ZipFile(temp) as z:
        if z.testzip() is not None or set(z.namelist()) != set(files):
            raise ValueError(f"Archive check failed: {path.name}")
    temp.replace(path)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--test-hub", type=Path, metavar="DIR", nargs="?", const=Path("."),
                        help="Run isolated tests with the matching stock Hub directory")
    parser.add_argument("--native-preview", action="store_true",
                        help="Build the native fixture library package for XrizoHub 1.3.3 / 1.3.4")
    parser.add_argument("--test-panel", action="store_true",
                        help="Test packaged native QML offscreen (requires PySide6 and --test-hub)")
    parser.add_argument("--out", type=Path, help="Choose an output directory")
    args = parser.parse_args()
    native = args.native_preview
    if args.test_panel and not (native and args.test_hub):
        parser.error("--test-panel requires --native-preview and --test-hub")
    name = NATIVE if native else NAME
    label = "fixture-native-preview" if native else "fixture"
    version = plugin_version(native)
    out = (args.out or ROOT / "dist" / f"{label}-v{version}").resolve()
    if not __debug__:
        raise RuntimeError("Run Python with assertions enabled")
    manifest_path = HERE / ("manifest-native.xml" if native else "manifest.xml")
    manifest = ET.parse(manifest_path)
    if (manifest.findtext("name") != name or manifest.findtext("version") != version
            or manifest.findtext("runtime/library") != name + ".dll"):
        raise ValueError("Cargo.toml and manifest.xml disagree")
    for printer in Message.DefaultMessenger_s().Printers():
        printer.SetTraceLevel(Message_Gravity.Message_Warning)

    cad = TARGET / "cad"
    cad.mkdir(parents=True, exist_ok=True)
    models = export_models(cad)
    preview(cad, models)
    h35(cad, models)
    print("Verified preview and H35 display/collision meshes", flush=True)

    binaries = compile_pair(cad, native=native)
    if args.test_hub:
        compile_pair(cad, isolated=True, native=native)
        env = dict(os.environ, CARGO_TARGET_DIR=str(TARGET), WM100_HUB_DIR=str(args.test_hub.resolve()))
        tests = ("native_fixture.py", "native_sync.py", "native_xm.py") if native else ("lifecycle.py", "portable.py")
        for test in tests:
            subprocess.run([sys.executable, "-B", "tests/" + test], cwd=HERE, env=env, check=True)

    files = {rel: HERE / rel for rel in UI}
    files["manifest.xml"] = manifest_path
    for key in models:
        step = f"WM100FX_{key}.step"
        files["assets/examples/" + step] = cad / step
    files[f"bin/win32-x64/{name}.dll"] = binaries / LIB
    if not native:
        files["bin/win32-x64/" + GUARD] = binaries / GUARD

    installer = TARGET / f"{name}-win32-x64-{version}.xrext"
    source = TARGET / f"wm100-{label}-{version}-source.zip"
    archive(installer, files)
    subprocess.run([sys.executable, "-B", "tests/check_package.py", str(installer)],
                   cwd=HERE, env=dict(os.environ, CARGO_TARGET_DIR=str(TARGET)), check=True)
    if args.test_panel:
        subprocess.run([sys.executable, "-B", "tests/native_panel.py", str(installer)],
                       cwd=HERE, env=env, check=True)
    archive(source, source_files(native=native))

    out.mkdir(parents=True, exist_ok=True)
    sums = []
    for path in (installer, source):
        temp = out / (path.name + ".partial")
        temp.write_bytes(path.read_bytes())
        temp.replace(out / path.name)
        sums.append(f"{digest(path)}  {path.name}\n")
    (out / "SHA256SUMS.txt").write_bytes("".join(sums).encode("ascii"))
    print(out)
    print("".join(sums), end="")


if __name__ == "__main__":
    main()
