"""Independent Windows C ABI host for testing the Rust cdylib, never shipped."""
import time,sys,os,ctypes as c,json
from pathlib import Path
import xml.etree.ElementTree as ET
P=c.c_void_p;U=c.c_uint32;S=c.c_char_p;I=c.c_int32
LOG=c.CFUNCTYPE(None,P,I,S);MSG=c.CFUNCTYPE(None,P,S,S);POST=c.CFUNCTYPE(None,P,S)
class Host(c.Structure):
    _fields_=[('size',U),('abi',U),('log',LOG),('show',MSG),('free',P),('post',POST),('rest',P*10)]
class Info(c.Structure):
    _fields_=[('size',U),('abi',U),('id',S),('name',S),('version',S),('rest',P*16)]
class Bridge:
    def __init__(self,dll,expected_id=b"wm_fixture_designer"):
        self.lib=c.CDLL(str(dll))
        self.messages=[];self.events=[];self.notices=[]
        self.table=Host(c.sizeof(Host),3,LOG(lambda _,a,b:self.events.append(b.decode())),MSG(lambda _,a,b:self.notices.append(b.decode())),None,POST(lambda _,a:self.messages.append(json.loads(a))))
        self.obj=P()
        assert c.sizeof(Host)==120 and self.call('abi_version')==3
        assert self.call('create',None,None,c.byref(self.obj))!=0
        assert self.call('create',c.byref(self.table),None,c.byref(self.obj))==0 and self.obj.value
        info=Info(c.sizeof(Info))
        manifest = "manifest-native.xml" if expected_id == b"wm_fixture_native" else "manifest.xml"
        metadata = ET.parse(Path(__file__).resolve().parents[1] / manifest)
        version = metadata.findtext("version").encode()
        assert self.call('get_info',self.obj,c.byref(info))==0 and info.abi==3 and info.version==version and info.id==expected_id
        if expected_id == b"wm_fixture_native":
            assert info.name == metadata.findtext("displayNameZh").encode("utf-8")
    def call(self,n,*args):
        return getattr(self.lib,'xrizo_plugin_'+n)(*args)
    def enable(self):
        t=time.perf_counter()
        assert self.call('activate',self.obj)==0 and self.call('activate',self.obj)==0
        return 1000*(time.perf_counter()-t)
    def send(self,cmd,payload='{}'):
        n=len(self.messages)
        assert self.call('invoke',self.obj,cmd.encode(),payload.encode())==0,cmd
        assert len(self.messages)==n+1
        return self.messages[-1]
    def do(self,cmd='status',phase=None,timeout=40):
        t=time.monotonic()
        m=self.send('fixture.'+cmd)
        while m['phase'] in ('starting','busy') and time.monotonic()-t<timeout:
            time.sleep(.025);m=self.send('fixture.status')
        if phase is not None:assert m['phase']==phase,(cmd,m)
        return m
    def disable(self):
        assert self.call('deactivate',self.obj)==0 and self.call('deactivate',self.obj)==0
    def close(self):
        assert self.call('destroy',self.obj)==0
    def smoke(self):
        assert self.call('invoke',self.obj,b'unknown',b'{}')!=0
        assert self.send('fixture.defaults')==dict(normal='+Z',rotation=0,datum=None,dx=0,dy=0,dz=0,gauge=True)
        assert self.call('on_ui_message',self.obj,b'{}')==0
TEST_APP = Path('模拟工作站 A') / '厂商程序 便携副本' / '工程软件'

def labenv(home,app=TEST_APP):
    buf=c.create_unicode_buffer(2048)
    c.windll.kernel32.GetModuleFileNameW(None,buf,len(buf))
    os.environ['WM100_TEST_HOME']=str(home)
    os.environ['WM100_TEST_HOST']=buf.value
    os.environ['WM100_TEST_HUB']=str(app)
