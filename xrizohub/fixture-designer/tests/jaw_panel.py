"""QML + actual isolated Rust DLL tests. Run jaw_lab.py to supply the CAD samples."""
import sys,os,zipfile,json,time
from pathlib import Path
os.environ.update(QT_QPA_PLATFORM='offscreen',QT_QUICK_BACKEND='software',QML_DISABLE_DISK_CACHE='1')
from PySide6.QtCore import QUrl,QObject,Slot,Signal,Qt,QPoint
from PySide6.QtGui import QGuiApplication,QFont,QFontDatabase
from PySide6.QtQuick import QQuickView
from PySide6.QtTest import QTest
from PySide6.QtQml import QQmlExpression
from jaw_lab import setup, JOB, HERE
app=QGuiApplication([])
font=QFontDatabase.addApplicationFont(str(Path(os.environ["WINDIR"])/"Fonts/msyh.ttc"))
if font>=0:app.setFont(QFont(QFontDatabase.applicationFontFamilies(font)[0]))
client=setup()
class Adapter(QObject):
    messageReceived=Signal(str)
    @Slot(str)
    @Slot(str,str)
    def invokeCommand(self,cmd,payload='{}'):
        msg=client.send(cmd,payload)
        if 'error' in msg: print(cmd,msg['error'])
        self.messageReceived.emit(json.dumps(msg,separators=(',',':'),ensure_ascii=False))
adapter=Adapter()
view=QQuickView()
notes=[]
view.engine().warnings.connect(lambda msgs:notes.extend(m.toString() for m in msgs))
view.rootContext().setContextProperty('xrizoBridge',adapter)
view.setResizeMode(QQuickView.SizeRootObjectToView)
base=HERE
if len(sys.argv)>1:
    base=JOB/'qml'
    with zipfile.ZipFile(sys.argv[1]) as z:z.extractall(base)
view.setSource(QUrl.fromLocalFile(str(base/'assets/main.qml')))
panel=view.rootObject()
def q(code):
    exp=QQmlExpression(view.engine().contextForObject(panel),panel,code)
    val,_=exp.evaluate()
    assert not exp.hasError(),exp.error().toString()
    return val
def loc(name):
    pos=q("""(function f(b){
        if(b.objectName==='%s'&&b.visible&&b.enabled){
            var p=b.mapToItem(null,b.width/2,b.height/2)
            return Math.round(p.x)+","+Math.round(p.y)
        }
        for(var i=0;i<b.children.length;i++){var r=f(b.children[i]);if(r)return r}
        return ""
    })(root.parent)"""%name)
    assert pos,(name,q("JSON.stringify([work.issue,work.inFlight,work.settingJaws,root.tab,work.dirtyFrame,work.invalid])"))
    return QPoint(*map(int,pos.split(',')))
def click(name):
    point=loc(name)
    assert 0<=point.x()<view.width() and 0<=point.y()<view.height(),(name,point)
    QTest.mouseClick(view,Qt.LeftButton,Qt.NoModifier,point)
    wait()
def wait():
    for i in range(45):
        QTest.qWait(35)
        if q("!work.inFlight && !work.dirtyFrame"):break
    QTest.qWait(60)
def snap(name,w=1060,h=870):
    view.resize(w,h);wait()
    assert view.grabWindow().save(str(JOB/(name+'.png')))
def enter(name,val):
    click(name)
    QTest.keyClick(view,Qt.Key_A,Qt.ControlModifier)
    for ch in str(val):QTest.keyClick(view,Qt.Key(ord(ch)))
    QTest.keyClick(view,Qt.Key_Return);wait()
def drag(name,x,y):
    p=loc(name)
    QTest.mousePress(view,Qt.LeftButton,Qt.NoModifier,p)
    for j in range(1,6):
        QTest.mouseMove(view,p+QPoint(round(j*x/5),round(j*y/5)),25);QTest.qWait(32)
    QTest.mouseRelease(view,Qt.LeftButton,Qt.NoModifier,p+QPoint(x,y));wait()
def cfg():return json.loads(q('JSON.stringify(work.pose)'))
def design(s):
    q('root.design("table")');wait()
    for key in s:
        q('work.addPart(root.assets.find(a=>a.key.startsWith("'+key+'")))');wait()
    if len(s)>1:q("work.patchPart(work.picked,{z:-10},false)");wait()
    assert not q('work.invalid')
try:
    assert view.status()==QQuickView.Ready,[e.toString() for e in view.errors()]
    view.resize(1060,870);view.show()
    for i in range(140):
        QTest.qWait(40)
        if panel.property("phase") not in ('busy','starting') and q('root.assets.length>=4'):break
    print(q("JSON.stringify([root.phase,root.assets.length,root.cards.length,root.blocked])"),flush=True)
    def check_notice():
        assert q("demoNote.visible && demoNote.x>=0 && demoNote.x+demoNote.width<=root.width")
        assert q("badgeText.text==='技术演示' && root.demoWarning.includes('夹具碰撞检测仍需实测验证')")
    for width in (320, 365, 1000, 1060):
        view.resize(width,870);wait()
        check_notice()
    q('root.ask({label:"离线演示",config:{blank:{included:true,mode:"center",w:30,d:50,h:24,support:31}}})')
    wait()
    assert 0<loc("switchCollisionNotice").y()<loc("confirm").y()<view.height()
    snap("demo-switch",365,710)
    assert 0<loc("switchCollisionNotice").y()<loc("confirm").y()<view.height()
    click("cancelSwitch")
    view.resize(1060,870);wait()
    print("PASS demo notice and pre-switch warning at desktop and narrow widths")
    design(['c8cb44'])
    check_notice()
    snap('native-first')
    click('openJaws')
    snap('native-jaw')
    enter('jawOpening',30);snap('native-30')
    click('applyJaw')
    assert abs(cfg()['layers'][0]['motion']['moves'][0]-14.9)<1e-5,cfg()
    click('openJaws')
    drag('jawHandle0',12,-14)
    click('applyJaw')
    assert abs(cfg()['layers'][0]['motion']['moves'][0]-14.9)>.01
    click('undo')
    assert abs(cfg()['layers'][0]['motion']['moves'][0]-14.9)<1e-5
    print('PASS SZ03 diameter, axis drag, single-step undo')
    q("root.go(1)");wait()
    click("openJaws")
    enter("jawOpening",36)
    click("cancelJaw")
    assert abs(cfg()['layers'][0]['motion']['moves'][0]-14.9)<1e-5
    design(['3d0bb','bac93'])
    click('openJaws')
    enter('jawOpening',24)
    click('jawMode_fixed')
    enter('jawOpening',34);snap('native-pair')
    click('applyJaw')
    ms=[e['motion'] for e in cfg()['layers']]
    assert abs(ms[0]['moves'][0]-11.99685)<1e-5 and abs(ms[0]['moves'][1]-21.99685)<1e-5 and ms[1]['moves']==[12,22],ms
    print('PASS two layers, self center and fixed A, midpoint +5')
    click('openJaws');click('jawMode_free');click('jawSide0')
    enter('jawOpening',14);click('assignJaw');snap('native-groups',1100,980)
    snap('native-narrow',365,910)
    view.resize(1060,920);wait();click('cancelJaw')
    assert cfg()['layers'][1]['motion']==ms[1]
    design(['4e3ff'])
    click('openJaws')
    snap('native-fixed')
    assert not panel.findChild(QObject,'jawPanel').property('draft')
    click('cancelJaw')
    assert not notes,notes[:4]
    print("PASS positioning and designer, cancel, static fallback, QML warnings",len(notes))
    # The supplied SZ03 mesh provides three support steps at known projected
    # positions in the 1180 by 900 offscreen layout.
    design(['c8cb44']);view.resize(1180,900);wait()
    click("designPickSeat")
    def mouse(p):
        QTest.mouseMove(view,p,25);wait()
        return json.loads(q("JSON.stringify(work.candidateSeat)"))
    def tap(p):
        QTest.mouseClick(view,Qt.LeftButton,Qt.NoModifier,p);wait()
    for p in [QPoint(357,590),QPoint(325,483),QPoint(155,579)]:
        assert mouse(p) is None
        tap(p)
        assert q("work.selectingSeat && !!work.seatTip") and not q("work.hasStock")
    click("cancelSeat");click("designPickSeat")
    for x,y,z in [(529,404,39.529),(429,351,54.729),(464,425,42.729),(445,388,48.729)]:
        p=QPoint(x,y);hit=mouse(p)
        assert hit and hit['height']==z,(p,hit)
    snap('picking',1180,900)
    tap(p)
    assert cfg()['blank']['support']==48.729 and cfg()['blank']['included'] and q("work.canSave")
    snap('picked',1180,900)
    print("PASS SZ03 body and three shelf levels, gauge, table, wall ignored")
    enter("size2",26)
    assert abs(q("work.stockTop")-74.729)<1e-6
    q('work.patchPart("p1",{z:5.125},false)');wait()
    assert cfg()["blank"]["support"]==53.854 and abs(q("work.stockTop")-79.854)<1e-6,cfg()
    click("undo");assert cfg()["blank"]["support"]==48.729
    click("redo");assert cfg()["blank"]["support"]==53.854
    q('work.patchPart("p1",{rx:30},false)');wait()
    assert q("work.seatFault && !work.canSave"),cfg()
    click("undo")
    click("layer0");assert not q("work.hasStock") and cfg()["seat"]
    click("layer0");assert q("work.hasStock && work.canSave") and cfg()["blank"]["support"]==53.854
    print("PASS thickness, layer movement, undo/redo, tilt protection, reinsert")
    click("goPosition")
    check_notice()
    q('work.moveStock(2.75,-3.125,false)');wait()
    click("stockPickSeat");assert q("work.selectingSeat && !work.frame.solidStock")
    drag("seatSurface",41,16)
    QTest.keyClick(view,Qt.Key_Escape);wait()
    assert q("!work.selectingSeat && work.placing && !work.stock3d")
    click("stockPickSeat")
    pt=loc("seatSurface")
    for dx in range(-90,111,10):
        p=pt+QPoint(dx,-77)
        if mouse(p):break
    assert q("!!work.candidateSeat")
    tap(p);b=cfg()['blank']
    assert b['x']==2.75 and b['y']==-3.125 and b['h']==26 and q("work.stock3d && work.frame.solidStock")
    snap("seat-position",1180,900)
    click("stockManualSeat");enter("mountHeight",23)
    assert not cfg().get("seat") and cfg()["blank"]["support"]==23
    click("undo");assert cfg().get("seat") and cfg()["blank"]==b
    print("PASS positioning, orbit + Esc, reselect, retain XY, manual Z")
    q('root.go(2)');wait()
    for w,h in [(1920,1080),(2446,1404),(3440,1800),(1060,820),(365,910)]:
        view.resize(w,h);wait()
        check_notice()
        fr=json.loads(q("JSON.stringify([work.available,work.cardHeight,work.frame.viewSize,work.frame.raster])"))
        print(w,h,fr)
        if w>=1000:
            assert fr[1]>=h-300
            assert abs(fr[2][0]/fr[2][1]-fr[3][0]/fr[3][1])<.005
        if w==2446:
            view.grabWindow().save(str(JOB/'seat-fullscreen.png'))
    assert not notes,notes[:4]
finally:
    print('QML warnings',len(notes),notes[:2])
    view.setSource(QUrl());view.close();client.disable();client.close()
