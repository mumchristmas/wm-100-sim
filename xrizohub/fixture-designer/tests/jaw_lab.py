"""Offline test workspace populated from unmodified local CAD and the shipping Hub."""
import os, sys, json, shutil, time, hashlib
from pathlib import Path
from abi import Bridge, labenv, TEST_APP
from portable import import_file, ORIGIN, DECK, PINS, BIN
HERE=Path(__file__).absolute().parents[1]
JOB=Path(os.environ['WM_MOTION'])
LAB=JOB/'fixture-sandbox'
def setup():
    LAB.mkdir(exist_ok=True)
    labenv(LAB)
    (LAB/'isolated-only.test').touch()
    hub=LAB/TEST_APP
    std=PINS['standard']
    for k in [*std['binaries'],*(DECK/f for f in std['files']),*[(p.relative_to(ORIGIN)) for p in (ORIGIN/'extension/sample').glob('official_step_mesh*.xrext')]]:
        src=ORIGIN/k
        p=hub/k
        p.parent.mkdir(exist_ok=True,parents=True)
        if not p.exists():shutil.copyfile(src,p)
    guard='WM100FX-Guard.exe'
    target=LAB/'Documents/XrizoHub/Extensions/wm_fixture_designer-1.12.1/bin/win32-x64'
    target.mkdir(exist_ok=True,parents=True)
    shutil.copyfile(BIN/guard,target/guard)
    dll=BIN/'wm_fixture_designer.dll'
    assert b'WM100_TEST_HOME' in dll.read_bytes()
    shutil.copyfile(dll,target/dll.name)
    ui=Bridge(target/dll.name)
    ui.enable()
    print('phase',ui.do()['phase'])
    return ui
if __name__=='__main__':
    ui=setup()
    try:
        for p in Path(os.environ['WM_ASSEMBLIES']).glob('*.step'):
            if not any(s in p.name for s in ('SZ','1015')):continue
            m=import_file(ui,p)
            print(p.name,m.get('file'),m.get('error'),flush=True)
    finally:
        ui.disable()
        ui.close()
