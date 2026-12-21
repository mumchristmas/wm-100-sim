"""Isolated regression, including a real second process and abrupt host termination."""
import os,sys,subprocess,shutil,tempfile,hashlib,json,time
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parent))
from abi import Bridge,labenv,TEST_APP
root=Path(__file__).resolve().parents[1]
work=Path(os.environ.get('CARGO_TARGET_DIR',root/'target')).absolute()
b=work/'lab/release'
orig=Path(os.environ['WM100_HUB_DIR']).resolve()
sub='resource/MachineModel/WaterCooling'
folder='WaterCooling-1.3.1-399e33d9c585'
pins=json.loads((root/'pins.json').read_bytes())
factory=pins['standard']['files']
soft={**factory,**pins['test']}
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def snapshot(path):return {k:sha(path/k) for k in factory}
def file_times(path):return {k:(path/k).stat().st_mtime_ns for k in factory}
def run(t):
    checks=[]
    def ok(text):
        print('PASS',text,flush=True);checks.append(text)
    labenv(t)
    app=t/TEST_APP
    deck=app/sub
    v=app/'WM100FX'/folder
    local=t/'Local/WM100-HubBackups/WaterCooling/1.3.1'/('WM100FX_'+folder)
    bak=local/'Original'
    journal=v/'active.txt'
    bin=t/'插件 临时加载'/'workbench.bin'
    bin.mkdir(parents=True)
    helper=bin/'WM100FX-Guard.exe'
    dll=bin/'wm_fixture_designer.dll'
    shutil.copyfile(b/dll.name,dll)
    os.environ['WM100_LAB_DLL']=str(dll)
    for p in [dll,b/helper.name]:assert b'WM100_TEST_HOME' in p.read_bytes()
    (t/'isolated-only.test').touch()
    assert snapshot(orig/sub)==factory
    for k in [*pins['standard']['binaries'],*(sub+'/'+k for k in factory)]:
        (app/k).parent.mkdir(parents=True,exist_ok=True)
        shutil.copyfile(orig/k,app/k)
    ui=Bridge(dll)
    modules=[ui.lib._handle]
    def clean():
        assert snapshot(deck)==factory and not journal.exists()
    t0=ui.enable()
    assert not ui.notices
    ui.smoke()
    ui.do(phase='first')
    clean()
    assert snapshot(bak)==factory and not v.exists() and not helper.exists()
    assert not any((deck/n).samefile(bak/n) for n in factory)
    ok('activation successful before onboarding, in-process backup without helper')
    stamp=file_times(bak)
    ui.do('h35','error');ui.do('check','first')
    clean();ok('missing helper does not prevent use')
    shutil.copyfile(b/helper.name,helper)
    for flag in ['CANCEL','NOADMIN','BUSY','FAIL']:
        k='WM100_TEST_'+flag;os.environ[k]='1'
        ui.do('h35','error');del os.environ[k]
        clean();ui.do('check','first');ok('nonfatal '+flag)
    ui.do('h35','h35')
    assert journal.exists() and snapshot(deck)==soft and snapshot(v/'Original')==factory
    initial_protected=file_times(v/'Original')
    ui.disable();clean()
    ok('H35 confirmed before use, disable restores')
    ui.enable();ui.do(phase='h35');assert snapshot(deck)==soft
    ui.close();clean();ok('persistent re-enable and destroy restore')
    ui=Bridge(dll);modules.append(ui.lib._handle);ui.enable();ui.do(phase='h35')
    ui.do('factory','factory');clean()
    ui.disable();ui.enable();ui.do(phase='factory')
    ok('panel returns to factory, persisted after restart')
    for name,path in [('backup',bak/'fixture/base.stl'),('protected',v/'Original/fixture/base.stl'),('version',app/'CModule3DView.dll'),('unknown config',deck/'config/Config3D.ini')]:
        old=path.read_bytes()
        ui.disable()
        path.write_bytes(old+b'?')
        ui.enable();ui.do(phase='error');ui.smoke()
        assert path.read_bytes()==old+b'?'
        path.write_bytes(old)
        ui.do('check','factory')
        ok(name+' mismatch keeps panel active and refuses overwrite')
    t1=file_times(bak);t2=file_times(v/'Original')
    helper.write_bytes(helper.read_bytes()+b'!')
    ui.do('h35','error');clean();shutil.copyfile(b/helper.name,helper)
    ui.do('check','factory');ok('modified helper refused before execution')
    os.environ['WM100_TEST_CRASH']='1'
    ui.do('h35','error');del os.environ['WM100_TEST_CRASH']
    assert journal.exists() and sum(sha(deck/k)!=factory[k] for k in factory)==3
    ui.do('factory','factory');clean();ok('partial crash recovered inside plugin')
    ui.do('h35','h35');ui.disable();clean()
    command=[sys.executable,'-I','-B','-X','utf8',str(Path(__file__).resolve()),'crash']
    assert subprocess.run(command,capture_output=True,timeout=40).returncode==71
    for _ in range(200):
        if not journal.exists():break
        time.sleep(.04)
    clean();ok('abrupt host termination restored by Rust guard')
    ui.enable();ui.do(phase='h35');ui.do('factory','factory');ui.disable()
    assert snapshot(bak)==snapshot(v/'Original')==factory
    assert file_times(bak)==t1 and file_times(v/'Original')==t2
    ok('no backup replacement across repeated switches')
    # Simulate migrations from versions 1.4.0 / 1.4.1 with a saved H35 choice.
    (v/'selection.txt').write_bytes(b'WM100FX_h35\n')
    saved=t/'old-local';local.rename(saved)
    local.parent.mkdir(parents=True,exist_ok=True)
    local.write_bytes(b'occupied')
    ui.enable();ui.do(phase='error');ui.smoke();clean()
    assert local.read_bytes()==b'occupied';local.unlink()
    ui.do('check','first');clean();ui.disable()
    assert snapshot(bak)==factory and file_times(v/'Original')==t2
    ok('unwritable destination is retryable, 1.4.1 selection requires new confirmation')
    (local/'verified.txt').unlink()
    (bak/'fixture/base.stl').unlink()
    ui.enable();ui.do(phase='first');assert snapshot(bak)==factory
    ui.disable();ui.close();clean()
    ok('resumes partial backup')
    import _ctypes
    for handle in modules:_ctypes.FreeLibrary(handle)
    assert snapshot(orig/sub)==factory
    report=dict(tests=checks,passed=len(checks),activation_ms=round(t0,3),real_uac=False,host='isolated ABI harness with Rust DLL and guard')
    (work/'regression.json').write_text(json.dumps(report,indent=2),encoding='utf8')
    print('PASS lifecycle',len(checks),round(t0,3))
if __name__=='__main__':
    if len(sys.argv)>1:
        client=Bridge(Path(os.environ['WM100_LAB_DLL']))
        client.enable();client.do(phase='h35')
        os._exit(71)
    with tempfile.TemporaryDirectory(prefix='rust-test-',dir=work) as tmp:run(Path(tmp))
