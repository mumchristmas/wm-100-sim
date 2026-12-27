"""Open the packaged QML with the isolated Rust build. Requires PySide6."""
import _ctypes
import json
import os
from pathlib import Path
import sys
import tempfile
import time
from zipfile import ZipFile
import xml.etree.ElementTree as ET

os.environ.update(QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software", QML_DISABLE_DISK_CACHE="1")

from PySide6.QtCore import QObject, QPoint, Qt, QUrl, Signal, Slot
from PySide6.QtGui import QFont, QFontDatabase, QGuiApplication
from PySide6.QtQml import QQmlExpression
from PySide6.QtQuick import QQuickView
from PySide6.QtTest import QTest

from native_fixture import Bridge, add_layer, lab, save, snapshot


class Adapter(QObject):
    messageReceived = Signal(str)

    def __init__(self, client):
        super().__init__()
        self.client = client
        self.calls = []

    @Slot(str)
    @Slot(str, str)
    def invokeCommand(self, command, payload="{}"):
        self.calls.append(command)
        reply = self.client.send(command, payload)
        self.messageReceived.emit(json.dumps(reply, ensure_ascii=False))


def exercise(ui, tmp, installer):
    cfg, motion = add_layer(ui, tmp)
    save(ui, "table", cfg, "无分组")
    cfg["layers"][0]["motion"] = motion
    cfg["blank"].update(w=16, d=16)
    save(ui, "table", cfg, "双爪工装")
    dest = tmp / "panel"
    with ZipFile(installer) as archive:
        version = ET.fromstring(archive.read("manifest.xml")).findtext("version")
        for name in ("main.qml", "Handles.qml", "Position.qml", "Placement.js", "JawControl.qml", "MountChoice.qml"):
            archive.extract("assets/" + name, dest)
    adapter = Adapter(ui)
    view = QQuickView()
    notes = []
    view.engine().warnings.connect(lambda warnings: notes.extend(m.toString() for m in warnings))
    view.rootContext().setContextProperty("xrizoBridge", adapter)
    view.setResizeMode(QQuickView.SizeRootObjectToView)
    view.setSource(QUrl.fromLocalFile(str(dest / "assets/main.qml")))
    assert view.status() == QQuickView.Ready, [e.toString() for e in view.errors()]
    panel = view.rootObject()

    def q(code):
        expr = QQmlExpression(view.engine().contextForObject(panel), panel, code)
        value, _ = expr.evaluate()
        assert not expr.hasError(), expr.error().toString()
        return value

    def wait(code="!work.inFlight && !work.dirtyFrame", timeout=10):
        start = time.monotonic()
        QTest.qWait(60)
        while not q(code):
            assert time.monotonic() - start < timeout, (code, q("root.problem"), notes[:4])
            QTest.qWait(40)

    def stock_notice(name):
        label = panel.findChild(QObject, name)
        assert label and label.property("visible"), name
        caption = label.property("text")
        if name == "nativeStockNotice":
            assert "毛坯仅供装配检查" in caption
        else:
            assert caption == q("work.stockNotice")
            assert ("预估" if q("!!work.fit") else "初始装配") in caption
        assert not label.property("truncated"), name

    def center(name):
        data = q("""(function f(b){
            if(b.objectName==='%s' && b.visible && b.enabled){
                var p=b.mapToItem(null,b.width/2,b.height/2)
                return Math.round(p.x)+","+Math.round(p.y)
            }
            for(var i=0;i<b.children.length;i++){var r=f(b.children[i]);if(r)return r}
            return ""
        })(root.parent)""" % name)
        assert data, (name, q("root.problem"))
        p = QPoint(*map(int, data.split(",")))
        assert 0 <= p.x() < view.width() and 0 <= p.y() < view.height(), (name, p)
        return p

    def click(name):
        QTest.mouseClick(view, Qt.LeftButton, Qt.NoModifier, center(name))
        QTest.qWait(80)

    def size(w, h):
        view.resize(w, h)
        QTest.qWait(140)
        assert q("demoNote.visible && demoNote.x >= 0 && demoNote.x+demoNote.width <= root.width")
        assert not q("badgeText.visible")
        assert q("pluginTitle.text") == "夹具设计器"

    try:
        view.resize(1110, 890)
        view.show()
        wait("root.nativeReady && root.named.length===3 && root.cards.length===8")
        assert q("root.canUse && !root.backed && !root.mounted && !root.restartRequired")
        assert q("pluginTitle.text") == "夹具设计器"
        assert not q("badgeText.visible") and "技术演示" not in q("root.demoWarning")
        assert q("root.now") == f"v{version}"
        assert q("root.collisionStatus") == "仅供离线仿真"
        demo = str(q("root.named.findIndex(p=>!!p.demo)"))
        dynamic = str(q('root.named.findIndex(p=>p.label==="双爪工装")'))
        fixed = str(q('root.named.findIndex(p=>p.label==="无分组")'))
        assert q(f'root.loadLabel(root.named[{fixed}])==="设卡爪"')
        assert q(f'root.loadLabel(root.named[{dynamic}])==="使用说明"')
        assert q(f'root.hubState(root.named[{dynamic}])==="synced"')
        assert q("!restartBanner.visible && !confirm.visible")
        click("switch" + dynamic)
        wait("nativeDone.opened && !root.blocked")
        assert q('root.nativeResult.gapHint.includes("2.00 mm") && !confirm.visible'), q("root.nativeResult.gapHint")
        assert q('root.nativeResult.name.includes("双爪工装")')
        assert q("root.nativeResult.jaws===2 && !root.nativeResult.review")
        assert "参考毛坯" in panel.findChild(QObject, "nativeStock").property("text")
        assert q(f'root.statusText(root.named[{dynamic}])==="已写入夹具库"')
        for w, h in ((320, 480), (365, 700), (640, 400), (940, 760), (1560, 910)):
            size(w, h)
            assert q("nativeDone.height<=root.height-15 && nativeDone.width<=root.width-15")
            assert q("guide.contentWidth<=guide.availableWidth+1 && guide.height>40")
            stock_notice("nativeStockNotice")
            assert center("resyncNative").x() < center("nativeClose").x()
        size(1110, 890)
        click("resyncNative")
        wait("nativeDone.opened && !root.blocked")
        assert Path(q("root.nativeResult.path")).is_file()
        click("nativeAdjust")
        wait("work.ready && work.fit && !work.inFlight && !work.dirtyFrame")
        assert abs(q("work.fit.opening") - 16) < 0.002
        click("openJaws")
        wait("work.settingJaws && !work.inFlight && !work.dirtyFrame")
        jaw = panel.findChild(QObject, "jawPanel")
        assert jaw.property("assigning") and not jaw.property("showBlank")
        assert not q("work.showStockSolid || !!work.fit")
        assert not jaw.property("canUseZ") and jaw.property("canUseRadial")
        assert not jaw.property("legacyMoves")
        for name in ("jawMode_sync", "jawMode_fixed", "jawMode_free", "jawSide0", "convertJaw",
                     "jawOpening", "jawLinked", "jawPlus", "jawHandle0", "jawMeasurement", "assignJaw"):
            button = panel.findChild(QObject, name)
            assert not button or not button.property("visible"), name
        assert q("work.pose.layers[0].motion.moves.every(x=>x===0)")
        click("cancelJaw")
        wait("!work.settingJaws && work.saved")
        click("designTab")
        wait("work.designing && !!work.contactOptions && !work.dirtyFrame && !work.inFlight")
        assert q("work.contactCount===2 && !work.pose.contacts")
        assert "可选" in panel.findChild(QObject, "designPickContact").property("text")
        assert q("work.checkMessage(62,{delta:-6,target:50,groupCount:2}).includes('与料宽相符')")
        assert q("work.checkMessage(68,{delta:-6,target:50,groupCount:2}).includes('比料宽大 6.00')")
        assert q("work.fitAlert({opening:54.81,stepChange:4.81}).includes('台阶边缘')")
        assert q("work.hasBaseTop && !work.relativeSeat")
        click("designManualSeat")
        click("designHeight")
        QTest.keyClick(view, Qt.Key_A, Qt.ControlModifier)
        for key in (Qt.Key_Minus, Qt.Key_1, Qt.Key_Period, Qt.Key_5, Qt.Key_Return):
            QTest.keyClick(view, key)
        wait("work.relativeSeat && !work.dirtyFrame && !work.inFlight")
        assert q("work.blank.stockRefBottomZ===-1.5 && Math.abs(work.blank.support-work.frame.baseTop+1.5)<.00001")
        click("undo")
        wait("work.saved && !work.relativeSeat && !work.inFlight && !work.dirtyFrame")

        def face_click(x):
            surface = panel.findChild(QObject, "seatSurface")
            left = surface.mapToScene(QPoint(0, 0))
            px, py = (q(f"work.frame.origin[{j}] + ({x})*work.frame.axes[0][{j}]"
                        f" + 14*work.frame.axes[2][{j}]") for j in range(2))
            pt = QPoint(round(left.x()+px), round(left.y()+py))
            QTest.mouseMove(view, pt, 35)
            QTest.qWait(100)
            assert q("!!work.candidateSeat && !!work.candidateSeat.contact")
            mask = panel.findChild(QObject, "contactHighlight")
            assert mask.isVisible() and mask.property("source").toString().startswith("data:image/png;base64,")
            if x > 0:
                assert q("Math.abs(work.candidateSeat.contactSize-20)<.001")
            QTest.mouseClick(view, Qt.LeftButton, Qt.NoModifier, pt)
            wait()

        click("designPickContact")
        wait()
        assert q("work.selectingContact && work.frame.selectContact && !work.frame.solidStock && !work.canSave")
        face_click(-10)
        assert q("work.contactPicks.length===1 && !work.pose.contacts")
        click("cancelSeat")
        wait()
        assert q("work.saved && !work.selectingSeat && !work.pose.contacts")
        click("designPickContact")
        wait()
        face_click(-10)
        face_click(10)
        assert q("work.pose.contacts.length===2 && work.canSave && Math.abs(work.contactWidth-20)<.001")
        assert q("work.blank.w===16 && work.pose.layers[0].motion.moves.every(x=>x===0)")
        click("clearContact")
        wait()
        assert q("!work.pose.contacts")
        click("undo")
        wait()
        assert q("work.pose.contacts.length===2 && !!work.contactWidth")
        click("undo")
        wait("work.saved && !work.inFlight && !work.dirtyFrame")
        assert "placement.savePlan" not in adapter.calls
        click("plansTab")
        wait("root.tab===0")
        old_id = q(f'root.named[{dynamic}].id')
        click("renamePlan" + dynamic)
        wait("recordDialog.opened")
        q('renameEdit.text="已更名·双爪"')
        click("confirmRecord")
        wait('!root.blocked && root.named.some(p=>p.label==="已更名·双爪" && root.hubState(p)==="synced")')
        assert q('root.named.find(p=>p.label==="已更名·双爪").id') == old_id
        assert "placement.renamePlan" in adapter.calls
        demo = str(q("root.named.findIndex(p=>!!p.demo)"))
        click("enlarge" + demo)
        wait("large.opened && !large.sending")
        click("previewLoad")
        wait("nativeDone.opened && !root.blocked")
        assert q("root.nativeResult.blank.support===56 && !root.nativeResult.gapHint")
        click("nativeClose")
        dynamic = str(q('root.named.findIndex(p=>p.label==="已更名·双爪")'))
        click("edit" + dynamic)
        wait()
        click("placeStock")
        wait()
        assert q("work.placing && work.nativeMode")
        stock_notice("positionStockNotice")
        p = center("stockCenter")
        QTest.mousePress(view, Qt.LeftButton, Qt.NoModifier, p)
        for i in range(1, 6):
            QTest.mouseMove(view, p + QPoint(7*i, 3*i), 25)
        QTest.mouseRelease(view, Qt.LeftButton, Qt.NoModifier, p + QPoint(35, 15))
        wait()
        assert q("work.blank.mode==='manual' && Math.abs(work.ox)>0.1 && work.stockWcs.includes(work.ox.toFixed(3))")
        click("stockMode0")
        wait()
        assert q("work.ox===0 && work.oy===0 && work.stockWcs.includes('0.000')")
        click("designTab")
        wait("work.designing && !!work.contactOptions && !work.dirtyFrame && !work.inFlight")
        click("designPickContact")
        wait()
        face_click(-10)
        face_click(10)
        click("savePlan")
        wait("naming.opened")
        q('nameEdit.text="已更新·双爪"')
        click("overwrite")
        wait('root.tab===0 && !root.blocked && root.named.some(p=>p.label==="已更新·双爪" && root.hubState(p)==="synced")')
        assert q('root.named.find(p=>p.label==="已更新·双爪").id') == old_id
        dynamic = str(q('root.named.findIndex(p=>p.label==="已更新·双爪")'))
        assert q(f"root.named[{dynamic}].config.contacts.length===2")
        assert q(f"root.named[{dynamic}].contactSize===20")
        click("switch" + dynamic)
        wait("nativeDone.opened && !root.blocked")
        assert "所选面预估净距" in panel.findChild(QObject, "nativeCaution").property("text")
        click("nativeClose")
        click("design" + dynamic)
        wait("work.designing && work.contactWidth===20 && !work.dirtyFrame && !work.inFlight")
        assert q("work.blank.w===16 && work.saved")
        click("plansTab")
        wait("root.tab===0 && !root.blocked")
        click("deletePlan" + dynamic)
        wait("recordDialog.opened")
        click("confirmRecord")
        wait('!root.blocked && root.named.length===2')
        assert not q('root.named.some(p=>p.label==="已更新·双爪")')
        assert len(list((tmp/"Documents/XrizoHub/Data/Fixture").glob("*.xrfixture"))) == 1
        fixed = str(q('root.named.findIndex(p=>p.label==="无分组")'))
        click("switch" + fixed)
        wait("root.tab===2")
        assert q('root.problem.includes("卡爪分组") && !nativeDone.visible')
        wait("work.ready && !work.dirtyFrame && !work.inFlight && work.hasStock")
        stock_notice("designStockNotice")
        export_button = panel.findChild(QObject, "export")
        assert export_button.property("text") == "导出配置"
        assert "导出配置" in q("root.problem")
        for w, h in ((320, 480), (414, 720), (1110, 890)):
            size(w, h)
            assert center("export").x() < center("savePlan").x()
        library = tmp / "Documents/XrizoHub/Data/Fixture"
        before_export = snapshot(library)
        click("export")
        wait("exported.opened && root.outputPath.length>0")
        path = Path(q("root.outputPath"))
        assert path.parent == tmp / "Local/WM100FX-Placement/Exports"
        with ZipFile(path) as exported:
            assert not exported.testzip()
            assert {"WM100FX_assembly.json", "WM100FX_assembly.stl", "WM100FX_stock.stl"} <= set(exported.namelist())
        click("doneExport")
        wait("!exported.visible")
        assert snapshot(library) == before_export
        # Existing asymmetric poses may still be saved and read without conversion.
        click("plansTab")
        wait("root.tab===0 && !root.blocked")
        motion.update(mode="fixA", moves=[0, 4])
        save(ui, "table", cfg, "保留固定端")
        q("root.refresh()")
        wait('root.named.some(p=>p.label==="保留固定端" && p.hub.review && p.hub.status==="synced")')
        prior = str(q('root.named.findIndex(p=>p.label==="保留固定端")'))
        click("switch" + prior)
        wait("nativeDone.opened")
        assert q('root.nativeResult.review.includes("固定侧")')
        click("nativeAdjust")
        wait("work.fit && !work.inFlight && !work.dirtyFrame")
        click("openJaws")
        wait("work.settingJaws && !work.inFlight && !work.dirtyFrame")
        assert jaw.property("legacyMoves") and jaw.property("assigning")
        assert not panel.findChild(QObject, "jawOpening").property("visible")
        click("cancelJaw")
        wait("work.saved && !work.settingJaws")
        assert q('work.pose.layers[0].motion.mode==="fixA" && work.pose.layers[0].motion.moves[1]===4')
        click("plansTab")
        wait("root.tab===0 && !root.blocked")
        radial, jaws = add_layer(ui, tmp, radial=True)
        radial["layers"][0].update(motion=jaws, rz=15)
        save(ui, "table", radial, "转角三爪")
        q("root.refresh()")
        wait('root.named.some(p=>p.label==="转角三爪" && p.hub.jaws===3)')
        three = str(q('root.named.findIndex(p=>p.label==="转角三爪")'))
        click("switch" + three)
        wait("nativeDone.opened")
        assert q("root.nativeResult.jaws===3")
        click("nativeAdjust")
        wait("work.fit && !work.inFlight && !work.dirtyFrame")
        assert abs(q("work.fit.opening") - 30) < 0.002
        click("openJaws")
        wait("work.settingJaws && !work.inFlight && !work.dirtyFrame")
        assert jaw.property("radial") and jaw.property("canUseRadial")
        click("jawDirection")
        QTest.keyClick(view, Qt.Key_A, Qt.ControlModifier)
        QTest.keyClick(view, Qt.Key_5)
        QTest.keyClick(view, Qt.Key_Return)
        wait()
        click("applyJaw")
        wait("!work.settingJaws && !work.saved")
        assert q("work.pose.layers[0].motion.angle===5 && work.pose.layers[0].motion.moves.every(x=>x===0)")
        assert not set(adapter.calls).intersection({"fixture.h35", "fixture.factory", "fixture.restart",
                                                    "placement.switch", "placement.apply"})
        assert "placement.native" in adapter.calls and "placement.nativePoll" in adapter.calls
        if q("root.xmReady"):
            def capture(tag):
                # Opt-in evidence from the isolated QML renderer only.
                folder = os.environ.get("WM_TEST_EVIDENCE")
                if folder:
                    assert view.grabWindow().save(str(Path(folder) / ("xm134-" + tag + ".png")))

            size(1170, 895)
            click("plansTab")
            wait("root.tab===0 && !root.blocked")
            click("newPlan")
            wait("naming.opened")
            from native_xm import plate_config
            rails = plate_config(ui, tmp)
            bridge = plate_config(ui, tmp, True)
            q('nameEdit.text="通用工装"')
            size(420, 720)
            capture("new")
            size(1170, 895)
            click("saveNew")
            wait("!work.xm && work.bare && !root.blocked && work.saved && !!work.frame && !work.inFlight && !work.dirtyFrame")
            assert center("mountWm").x() < center("mountXm").x()
            click("mountXm")
            wait()
            assert q('work.pose.mount==="xm-rails" && work.frame.ball[2]<1 && !work.factoryVise')
            assert center("mountRails").x() < center("mountDisc").x()
            for w, h in ((320, 480), (400, 720), (760, 530), (1170, 895)):
                size(w, h)
                wait()
                for name in ("mountWm", "mountXm", "mountRails", "mountDisc"):
                    assert q("""(function fits(o){
                        if(o.objectName==='%s' && o.visible){
                            const x=o.mapToItem(null,0,0).x
                            return o.width>=68 && x>=0 && x+o.width<=root.width+1
                        }
                        return Array.from(o.children).some(c=>fits(c))
                    })(root)""" % name), name
            click("mountDisc")
            wait()
            assert q('work.pose.mount==="xm-disc" && work.frame.ball[2]>15 && !work.factoryVise')
            capture("empty")
            click("mountRails")
            wait()
            assert q('work.pose.mount==="xm-rails" && work.frame.ball[2]<1 && !work.saved')
            q("work.undo()")
            wait()
            assert q("work.pose.mount==='xm-disc'")
            q("work.redo()")
            wait()
            assert q("work.pose.mount==='xm-rails'")
            q("work.camera(1)")
            wait()
            surface = panel.findChild(QObject, "surface")

            def face(x):
                left = surface.mapToScene(QPoint(0, 0))
                px, py = (q(f"work.frame.origin[{j}]+({x})*work.frame.axes[0][{j}]+10*work.frame.axes[1][{j}]") for j in range(2))
                QTest.mouseClick(view, Qt.LeftButton, Qt.NoModifier, QPoint(round(left.x()+px), round(left.y()+py)))
                wait()
            face(-51)
            assert q("work.pose.mount==='xm-disc'")
            face(24)
            assert q("work.pose.mount==='xm-rails'")
            q("work.camera(0)")
            wait()
            q("work.change(" + json.dumps(bridge) + ",false)")
            wait()
            assert q("work.pieces.length===1 && !work.mountIssue && Math.abs(work.fit.opening-32)<0.001")
            capture("bridge")
            q("work.change(" + json.dumps(rails) + ",false)")
            wait()
            assert q("work.pieces.length===1 && !work.mountIssue && work.hasStock && work.xm")
            capture("rails")
            q("work.camera(1)")
            wait()
            face(-51)
            assert q("work.pose.mount==='xm-disc' && work.mountIssue.includes('硬轨')")
            q("work.undo();work.camera(0)")
            wait()
            assert q("work.pose.mount==='xm-rails' && !work.mountIssue")
            rail_pose = q("JSON.stringify(work.pose)")
            click("mountWm")
            wait()
            assert q("!work.xm && Math.abs(work.fit.opening-32)<0.001 && work.pieces.length===1")
            assert json.loads(q("JSON.stringify(work.pose)")) == {k:v for k,v in json.loads(rail_pose).items() if k!="mount"}
            click("mountXm")
            wait()
            assert q("JSON.stringify(work.pose)") == rail_pose
            click("mountDisc")
            wait()
            assert q("work.mountIssue.includes('硬轨') && work.pieces.length===1")
            q("work.clearAll()")
            wait()
            assert q("work.bare && work.pose.mount==='xm-disc'")
            q("work.undo()")
            wait()
            click("mountRails")
            wait()
            click("savePlan")
            wait("naming.opened")
            click("overwrite")
            wait('root.tab===0 && !root.blocked && root.named.some(p=>p.label==="通用工装" && root.hubState(p)==="synced")')
            idx = str(q('root.named.findIndex(p=>p.label==="通用工装")'))
            assert q('root.syncNote.includes("XM-100") && root.syncNote.includes("更换夹具")')
            click("switch" + idx)
            wait("nativeDone.opened")
            assert "XM-100" in panel.findChild(QObject, "nativeTarget").property("text")
            click("nativeClose")
            wait("!nativeDone.visible")
            click("design" + idx)
            wait("work.designing && work.ready && !work.inFlight && !work.dirtyFrame")
            assert q("work.saved && work.xm && work.pose.mount==='xm-rails' && work.pieces.length===1")
            click("positionTab")
            wait("root.tab===1 && work.frame && !work.inFlight && !work.dirtyFrame")
            assert q("work.xm && work.frame.ball[2]<1")
            click("adjust")
            wait()
            click("positionWm")
            wait()
            assert q("!work.xm && work.pieces.length===1")
            click("positionXm")
            wait()
            assert q("work.xm && work.pose.mount==='xm-rails' && work.saved")
            click("plansTab")
            wait("root.tab===0 && !root.blocked")
            click("newPlan")
            wait("naming.opened")
            assert not q("!!nameEdit.text")
            q("naming.close();root.edit(root.named.find(p=>!!p.demo),2)")
            wait("work.designing && !work.xm && work.factoryVise && work.ready && !work.inFlight && !work.dirtyFrame")
            original = q("JSON.stringify(work.pose)")
            click("mountXm")
            wait()
            assert q("work.xm && work.factoryVise && work.jaws && !work.mountIssue")
            click("mountWm")
            wait()
            assert q("JSON.stringify(work.pose)") == original
            print("PASS XM QML: common plan, rail default, face picking, undo, redo, save, edit, position, shared kits & exact WM return")
        assert not notes, notes
        print("PASS packaged QML, plugin version, export ZIP without library changes, contact selection, cancel, undo, round-trip, 320–1560 px, auto-save, card rename, update, remove, manual sync, XY drag, initial jaw editor, legacy pose preservation and native-only actions")
    finally:
        view.close()
        view.setSource(QUrl())


def test(package):
    app = QGuiApplication([])
    font = QFontDatabase.addApplicationFont(str(Path(os.environ["WINDIR"]) / "Fonts/msyh.ttc"))
    if font >= 0:
        app.setFont(QFont(QFontDatabase.applicationFontFamilies(font)[0]))
    with tempfile.TemporaryDirectory(prefix="wmq-") as directory:
        tmp = Path(directory)
        hub, dll = lab(tmp)
        before = snapshot(hub)
        ui = Bridge(dll, expected_id=b"wm_fixture_native")
        try:
            ui.enable()
            ui.do(phase="native")
            exercise(ui, tmp, package)
        finally:
            ui.disable()
            ui.close()
            _ctypes.FreeLibrary(ui.lib._handle)
        assert snapshot(hub) == before


if __name__ == "__main__":
    test(Path(sys.argv[1]))
