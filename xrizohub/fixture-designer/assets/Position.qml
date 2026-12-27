import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs as Dialogs
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts
import "Placement.js" as Placement

Item {
    id: bench
    property var host
    property bool nativeMode:false
    property string openJawsFor:""
    required property var controller
    property bool loadingFile: false
    property var imported:null
    property var pending:null
    property bool invalid:false
    property bool exploded:false
    readonly property bool designing:controller.tab===2
    readonly property var kit:controller.card(kind)
    readonly property bool xm:!!pose && !!pose.mount
    readonly property string mountName:!xm?"C 转盘":pose.mount==="xm-rails"?"硬轨面":"圆盘面"
    readonly property string planeName:xm?mountName:"台面"
    readonly property string mountIssue:xm && frame && frame.mountIssue || ""
    readonly property real deckRadius:xm?75.5:78
    readonly property bool bare:!pieces.length && (kind==="table" || kind==="vise")
    readonly property bool hasStock:!bare && !!pose.blank && pose.blank.included!==false
    readonly property bool notSolid:!!frame && frame.closed===false
    readonly property bool canSave:ready && !!frame && !invalid && !loadingFile && !over && !settingJaws && !selectingSeat && !seatFault && (!(seatBound || nativeMode && pose.contacts) || (!dirtyFrame && !inFlight))
    readonly property bool settingJaws:jawPanel.opened
    property bool selectingSeat:false
    property bool selectingContact:false
    property var contactPicks:[]
    readonly property var contactOptions:nativeMode && frame && frame.contactOptions || null
    readonly property int contactCount:contactOptions ? contactOptions.count : 0
    readonly property bool contactFault:nativeMode && !!pose.contacts && !!frame && !!frame.contactError
    readonly property real contactWidth:nativeMode && pose.contacts && frame && Number.isFinite(frame.contactSize) ? frame.contactSize : 0
    readonly property string contactStep:"校验夹持面  "+(contactPicks.length+1)+" / "+contactCount
    readonly property string contactLabel:contactCount===3?"内切直径":"原始净距"
    function faceCamera(angle) {
        yaw=angle;pitch=38;viewId=-1
        schedule(false)
    }
    property bool manualSeat:false
    property var previousView:null
    property string seatProblem:""
    property int hoverSeq:0
    property int chooseSeq:0
    property var candidateSeat:null
    property string seatTip:""
    readonly property bool relativeSeat:nativeMode && Number.isFinite(blank.stockRefBottomZ)
    readonly property bool seatBound:!!pose.seat || relativeSeat
    readonly property bool seatFault:seatBound && !!seatProblem
    readonly property bool hasBaseTop:nativeMode && !!frame && Number.isFinite(frame.baseTop)
    readonly property real seatValue:{
        if(nativeMode && Number.isFinite(blank.stockRefBottomZ))return blank.stockRefBottomZ
        const z=Number.isFinite(blank.support)?blank.support:0
        return nativeMode && frame && Number.isFinite(frame.baseTop)?z-frame.baseTop:z
    }
    readonly property real stockTop:blank.support+blank.h
    function mm(v){return String(Math.round(v*1000)/1000)}
    function seatName(ref){
        if(!ref || !ref.owner)return ""
        if(!ref.owner.layer)return kit?kit.title:title
        const part=pieces.find(p=>p.id===ref.owner.layer)
        return part?displayLabel(part):"已移除的元件"
    }
    function resetTools(){
        if(toolScroll && toolScroll.contentItem)toolScroll.contentItem.contentY=0
    }
    function startSeat(contact){
        if(!ready || bare || !frame || loadingFile || settingJaws)return
        if(contact && (!contactOptions || dirtyFrame || inFlight))return
        selectingContact=!!contact;contactPicks=[]
        previousView={exploded:exploded,yaw:yaw,pitch:pitch,zoom:zoom,id:viewId}
        exploded=false
        seatTip="";note="";chooseSeq=0;hoverSeq=0;candidateSeat=null;manualSeat=false
        if(placing && !stock3d || pitch<8){yaw=121;pitch=48;viewId=-1;zoom=1}
        if(selectingContact){zoom=Math.max(1.65,zoom);faceCamera(contactOptions.yaw)}
        selectingSeat=true;resetTools();seatMouse.forceActiveFocus();schedule(false)
    }
    function endSeat(accept){
        selectingSeat=false;chooseSeq=0;hoverSeq=0;candidateSeat=null;seatTip="";hoverDelay.stop()
        if((!accept || selectingContact) && previousView){
            exploded=previousView.exploded;yaw=previousView.yaw;pitch=previousView.pitch
            zoom=previousView.zoom;viewId=previousView.id
        }
        previousView=null
        const wasContact=selectingContact
        selectingContact=false;contactPicks=[]
        if(accept && !wasContact && placing && !over){stock3d=true;pitch=Math.max(18,pitch)}
        if(accept && !wasContact)zoom=Math.min(1,zoom)
        resetTools();schedule(false)
    }
    function pickSeat(x,y,confirm){
        if(!selectingSeat || chooseSeq || !frame || !frame.selectSeat || inFlight || dirtyFrame || frame.fast)return
        const u=x/surface.width,v=y/surface.height
        if(u<0||v<0||u>=1||v>=1)return
        if(confirm)chooseSeq=seq+1
        else hoverSeq=seq+1
        request("pick",{view:frame.seq,stockSeat:true,highlight:selectingContact && !confirm,x:u,y:v})
    }
    function receiveSeat(m){
        const commit=m.seq===chooseSeq
        if(commit)chooseSeq=0
        if(!selectingSeat || (!commit && m.seq!==hoverSeq) || !frame)return
        if(m.error && commit && selectingContact){seatTip=m.error;return}
        if(m.error || m.view!==frame.seq || dirtyFrame || inFlight){
            if(commit)seatTip="视图已更新，请重新点选。"
            return
        }
        if(selectingContact){
            candidateSeat=m.contact?m:null
            if(!commit)return
            if(!m.contact){seatTip="请点绿色内侧面，每个活动爪选一个。";return}
            const next=contactPicks.concat([m.contact])
            if(Number.isFinite(m.contactSize) && next.length===contactCount){
                const title=contactLabel+" "+mm(m.contactSize)+" mm"
                endSeat(true)
                change({contacts:next},false)
                notify(title+"，仅用于本机校验。")
            }else if(Number.isFinite(m.nextYaw) && next.length<contactCount){
                seatTip="";contactPicks=next;faceCamera(m.nextYaw)
            }
            return
        }
        candidateSeat=m.seat?m:null
        if(!commit)return
        if(!m.seat){seatTip="请选择绿色的水平承托面，不能选择侧壁或球规。";return}
        const b=Object.assign({},blank,{support:m.height,included:true,stockRefBottomZ:null})
        seatProblem="";endSeat(true)
        change({seat:m.seat,blank:b},false)
        schedule(false)
    }
    function inputSupport(n,relative){
        let offset=null
        if(relative){
            if(!hasBaseTop || inFlight || dirtyFrame){notify("请等固定底座更新后再输入。");return}
            offset=Math.round(n*1000)/1000
            n=Math.round((frame.baseTop+offset)*1000000)/1000000
        }
        if(!Number.isFinite(n)||n<0||n>150){notify("毛坯底面应在"+planeName+"上方 0 至 150 mm。");return}
        change({seat:null,blank:Object.assign({},blank,{support:n,stockRefBottomZ:offset})},false)
        manualSeat=false;seatProblem="";schedule(false)
    }
    onSettingJawsChanged:if(started)Qt.callLater(resetTools)
    readonly property string title:xm && bare?"XM-100 · "+mountName:selectedPiece?displayLabel(selectedPiece):pieces.length && picked==="table"?"组合夹具 · "+pieces.length+" 件":kit?kit.title:kind==="thin"?"小方钳口 · 30 mm":kind==="h35"?"H35 示例":"夹具"
    property var importQueue:[]
    property string picked:"table"
    property bool details:false
    readonly property var pieces:pose.layers||[]
    readonly property bool factoryVise:!!kit && kind!=="table"
    readonly property bool jaws:factoryVise && kind!=="vise"
    readonly property bool editingVise:factoryVise && picked==="vise"
    readonly property var selectedPiece:pieces.find(p=>p.id===picked)||null
    readonly property var selectedInfo:partInfo(picked)
    readonly property bool manipulating:!selectingSeat && !settingJaws && designing && !!selectedPiece && !!selectedInfo
    readonly property var paints:["#00897e","#c77123","#6668bd","#749e23","#2784aa","#b55679"]
    function partInfo(id){return frame && frame.layers?frame.layers.find(p=>p.id===id)||null:null}
    function displayLabel(item){
        if(!item)return ""
        const a=controller.assets.find(x=>x.key===item.key)
        return String((a?a.label:item.label)||"元件").replace(/\.(step|stp|stl)$/i,"")
    }
    function selectPart(id){
        picked=id;details=false
    }
    function uniqueId(){
        let i=1
        while(pieces.some(p=>p.id==="p"+i))i++
        return "p"+i
    }
    function part(file,parent){
        return {id:uniqueId(),label:file.label,key:file.key,on:parent,x:0,y:0,z:0,rx:0,ry:0,rz:0,normal:"+Z",origin:false}
    }
    function addPart(file){
        if(pieces.length>=64){issue="每套方案最多添加 64 个导入件。";return}
        if(!kit){issue="请从裸转盘或官方虎钳开始。";return}
        const item=part(file,selectedPiece?picked:editingVise?"vise":"table")
        const patch={layers:pieces.concat([item])}
        if(!jaws && !pieces.length && !hasStock)
            patch.blank={mode:"fixture",round:false,w:50,d:50,h:35,support:21,x:0,y:0,included:false}
        change(patch,false)
        selectPart(item.id)
        if(exploded)exploded=false
    }
    function duplicatePart(){
        if(!selectedPiece || pieces.length>=64)return
        const p=Object.assign({},selectedPiece,{id:uniqueId()})
        p.x+=Math.round((selectedInfo?selectedInfo.size[0]+4:28)*1000)/1000
        change({layers:pieces.concat([p])},false);selectPart(p.id)
    }
    function patchPart(id,patch,dragging){
        if(!pieces.some(p=>p.id===id))return
        const list=pieces.map(p=>p.id===id?Object.assign({},p,patch):p)
        const updated={layers:list}
        // Freeze an automatic assembly datum while moving one child.
        if(!pose.datum && frame)updated.datum=frame.datum
        change(updated,!!dragging)
    }
    function detach(p){
        const info=partInfo(p.id)
        return Object.assign({},p,{on:"table",x:info?info.center[0]:0,y:info?info.center[1]:0,
            z:info?info.bottom:0,rz:info?info.yaw:p.rz,origin:false})
    }
    function removePart(id){
        // Keep each detached child in place when its direct support disappears.
        const list=pieces.filter(p=>p.id!==id).map(p=>p.on===id?detach(p):p)
        const patch={layers:list}
        if(pose.seat && pose.seat.owner.layer===id){
            patch.seat=null
            patch.blank=Object.assign({},blank,{included:false})
        }
        if(pose.contacts && pose.contacts.some(f=>f.owner.layer===id))patch.contacts=null
        change(patch,false)
        if(patch.contacts===null)notify("所属元件已移除，夹持面校验已清除。")
        else if(patch.blank)notify("已移除基准面所属元件，请重新选面放入毛坯。")
        if(id===picked)selectPart(list.length?list[list.length-1].id:factoryVise?"vise":"table")
        if(!list.length && !jaws)mode=0
    }
    function supports(id){
        let excluded=[id]
        for(let a of pieces)if(excluded.indexOf(a.on)>=0)excluded.push(a.id)
        let list=[{id:"table",title:mountName}]
        if(factoryVise)list.push({id:"vise",title:"官方虎钳"})
        for(let i=0;i<pieces.length;++i)if(excluded.indexOf(pieces[i].id)<0)
            list.push({id:pieces[i].id,title:(i+1)+" · "+displayLabel(pieces[i])})
        return list
    }
    function restOn(id,target){
        if(!supports(id).some(p=>p.id===target)){notify("请拖到转盘或其他支承件上。");return}
        let list=pieces.map(p=>p.id===id?Object.assign({},p,{on:target,origin:false,x:0,y:0,z:0}):p)
        let result=[],known=["table","vise"]
        while(list.length){
            const i=list.findIndex(p=>known.indexOf(p.on)>=0)
            if(i<0){notify("不能将底件放在它自己的上层。");return}
            result.push(list[i]);known.push(list[i].id);list.splice(i,1)
        }
        change({layers:result},false);selectPart(id)
    }
    function placeStock(){
        if(!hasStock){
            const top=selectedInfo?selectedInfo.top:frame?frame.bounds[1][2]:21
            editStock({included:true,support:seatBound?blank.support:jaws?kit.z:Math.max(0,Math.min(150,Math.round(top*1000)/1000))},false)
        }else editStock({included:false},false)
    }
    function clearAll(){
        snapshot();resetPreview();kind="table";pose=initial(pose.mount);selectPart("table")
        mode=0;faces=[];issue="";exploded=false;camera(0)
    }
    function loadPath(url){loadPaths([url])}
    function loadPaths(urls) {
        if(loadingFile || !urls || !urls.length)return
        importQueue=Array.from(urls).map(u=>String(u))
        if(importQueue.length+pieces.length>64){importQueue=[];issue="每套方案最多添加 64 个导入件。";return}
        nextFile()
    }
    function nextFile(){
        const path=importQueue[0]
        importQueue=importQueue.slice(1)
        issue="";note="";pending=null;loadingFile=true
        request("import",{path:path})
    }
    function addAsset(a){
        if(!a || loadingFile)return
        pending=null;importQueue=[];loadingFile=true;issue="";note=""
        request("open",{key:a.key,legacy:!!a.legacy})
    }
    function pickFile(){filePicker.open()}
    function openPlan(p) {
        if(loadingFile)return
        if(p.model==="step"){
            pending=p;loadingFile=true;issue="";note=""
            request("open",{key:p.key,legacy:!!p.legacy})
        }else{
            controller.editing=p
            selectKit(p.model,p.config)
        }
    }
    function importReply(m) {
        loadingFile=!!m.busy
        if(m.error){issue=m.error;loadingFile=false;pending=null;importQueue=[];return}
        if(loadingFile || !m.file)return
        imported=m.file
        const item=pending;pending=null
        if(item){
            // Upgrade a legacy single STEP in memory; no disk write until Save.
            controller.editing=item
            const c=Object.assign({},item.config)
            const p=part(imported,"table")
            if(c.datum){p.origin=true;c.datum=[c.datum[0],c.datum[1],c.datum[2]-21]}
            else{p.normal=c.normal;p.rz=c.rotation;c.normal="+Z";c.rotation=0;c.datum=[0,0,-21]}
            c.layers=[p]
            if(!c.blank)c.blank={mode:"center",round:false,w:50,d:50,h:35,support:20.99,x:0,y:0,included:false}
            selectKit("table",c)
        }else addPart(imported)
        if(importQueue.length)nextFile()
        else controller.refresh()
    }
    Timer {
        interval:180; running:bench.loadingFile; repeat:true
        onTriggered:bench.request("poll",{})
    }
    Dialogs.FileDialog {
        id:filePicker
        fileMode:Dialogs.FileDialog.OpenFiles
        title:"添加 STEP 或 STL 装配层"
        nameFilters:["夹具模型 (*.step *.stp *.STEP *.STP *.stl *.STL)","所有文件 (*)"]
        onAccepted:bench.loadPaths(selectedFiles)
    }
    DropArea {
        enabled:bench.designing && !bench.loadingFile && !bench.selectingSeat && !bench.settingJaws
        anchors.fill:parent
        z:50
        onDropped:function(drop){ if(drop.hasUrls && drop.urls.length>0){bench.loadPaths(drop.urls);drop.acceptProposedAction()} }
        Rectangle {
            visible:parent.containsDrag
            anchors.fill:parent
            color:"#e6f8f2";opacity:.95
            border.color:bench.teal;radius:12
            Caption { anchors.centerIn:parent;text:"松开以导入 STEP / STL";font.pixelSize:18;color:bench.teal }
        }
    }
    // Stock motion is shared. Only the legacy mount updates the G54 origin.
    readonly property bool placing: !designing && mode===4 && !selectingSeat
    property bool stock3d: false
    readonly property bool showStockSolid: hasStock && !over && !selectingSeat &&
        (settingJaws ? jawPanel.showBlank : placing ? stock3d : designing || nativeMode)
    property bool magnet: true
    property real stockZoom: 1.03
    readonly property var neutral: ({mode:kind==="step"?"center":"fixture",x:0,y:0,round:kit?kit.round:false,w:jaws?kit.span:kind==="step" || pieces.length?50:30,d:kit && kit.round?kit.span:50,h:kind==="h35"||kind==="case35"?20:35,support:kit?kit.z:kind==="h35"?56:20.99,included:!bare})
    readonly property var blank: pose.blank || neutral
    readonly property real ox: blank.mode==="fixture" && frame ? frame.delta[0] : blank.mode==="manual" ? blank.x : 0
    readonly property real oy: blank.mode==="fixture" && frame ? frame.delta[1] : blank.mode==="manual" ? blank.y : 0
    readonly property real rx: frame ? frame.residual[0] : 0
    readonly property real ry: frame ? frame.residual[1] : 0
    readonly property real wx: (frame ? frame.wcs[0] : 0)+ox
    readonly property real wy: (frame ? frame.wcs[1] : 0)+oy
    readonly property bool over: Math.pow(rx+ox,2)+Math.pow(ry+oy,2)>deckRadius*deckRadius || wx < -147 || wx > 9 || wy < (xm?-194:-191) || wy > 9
    readonly property string stockSize: (blank.round?"圆坯   Ø"+blank.w:"方坯   "+blank.w+" × "+blank.d)+" × "+blank.h+" mm"
    readonly property var fit: nativeMode && hasStock && !settingJaws && !selectingSeat && !over && !invalid && frame && frame.fit || null
    function fitMm(v){return (Math.round((Math.abs(v)+1e-9)*100)/100).toFixed(2)+" mm"}
    function fitAlert(result){
        if(!result)return ""
        if(result.stepChange>=.02)return "料底接近台阶边缘"
        if(!Number.isFinite(result.opening))return "请核对料底高度"
        if(result.minGap<=-.01)return "投影重叠，请复核"
        if(result.minGap>=.01)return "有间隙，请复核"
        return ""
    }
    function fitWarning(result){return !!fitAlert(result)}
    function checkMismatch(size,result){
        return Number.isFinite(size) && !!result && Math.abs(size+2*result.delta-result.target)>=.01
    }
    function checkMessage(size,result){
        if(!Number.isFinite(size))return ""
        if(!result)return "初始面间距 "+fitMm(size)+"，仅供本机校验。"
        const projected=size+2*result.delta
        if(projected<=0)return "所选面预测交叉，请复核分组。"
        const diff=projected-result.target
        const label=(result.groupCount===3?"所选面预估内切直径 ":"所选面预估净距 ")+fitMm(projected)
        const span=result.groupCount===3?"料径":"料宽"
        return label+(Math.abs(diff)<.01?"，与"+span+"相符。":"，比"+span+(diff>0?"大 ":"小 ")+fitMm(diff)+"。")
    }
    function fitNotice(result,layers){
        if(!result)return "初始装配 · 暂无建坯预估"
        const lines=[]
        if(result.paired){
            const s=(layers||[]).findIndex(p=>p.id===result.slide)+1
            const j=(layers||[]).findIndex(p=>p.id===result.insert)+1
            lines.push(s && j?"第 "+s+" 层滑块带动第 "+j+" 层硬爪":"滑块与硬爪同侧联动")
        }
        const gaps=result.sideGaps||[]
        if(Number.isFinite(result.opening) && result.opening>=0)
            lines.push((result.groupCount===3?"Hub 预估内切直径 ":"Hub 预估净距 ")+fitMm(result.opening))
        else if(gaps.some(v=>v===null))lines.push("建坯预估 · 有卡爪未覆盖毛坯高度")
        else lines.push("建坯预估 · 无法确定净距")
        const gap=result.minGap
        if(Number.isFinite(gap)){
            const both=result.groupCount===2 && gaps.length===2 &&
                gaps.every(v=>Number.isFinite(v) && v<0) && Math.abs(gaps[0]-gaps[1])<.01
            if(Math.abs(gap)<.005){
                if(!result.fromBottom)lines.push("与毛坯的投影间隙约 0 mm")
            }
            else if(both)lines.push("每侧投影重叠约 "+fitMm(gap))
            else lines.push((gap<0?"与毛坯投影最大重叠约 ":"与毛坯投影最小间隙约 ")+fitMm(gap))
        }
        if(result.stepChange>=.02)lines.push("料底接近台阶边缘，开度可能跳变 "+fitMm(result.stepChange))
        return lines.join("\n")
    }
    readonly property string stockNotice:hasStock?fitNotice(fit,pieces):"初始装配 · 未放入毛坯"
    readonly property string stockWcs: "X  "+(nativeMode?ox:wx).toFixed(3)+"     Y  "+(nativeMode?oy:wy).toFixed(3)
    readonly property var resolved: Object.assign({},blank,{x:ox,y:oy})
    function editStock(fields,drag) {
        const b=Object.assign({},blank,fields)
        if(b.round)b.d=b.w
        change({blank:b},drag)
    }
    function moveStock(x,y,drag) {
        if(!drag && (Math.abs(x)>80 || Math.abs(y)>80)) {notify("毛坯中心超出台面，请减小偏移。");return}
        if(drag && stock3d && (Math.pow(x+rx,2)+Math.pow(y+ry,2)>deckRadius*deckRadius || frame.wcs[0]+x>9 || frame.wcs[0]+x< -147 || frame.wcs[1]+y>9 || frame.wcs[1]+y<(xm?-194:-191))) return
        editStock({mode:"manual",x:Math.max(-80, Math.min(80,x)),y:Math.max(-80,Math.min(80,y))},drag)
        if(over && stock3d)viewStock(false)
    }
    function locateStock(i,drag) {
        editStock({mode:i===1?"fixture":"center",x:0,y:0},drag)
    }
    function startStock() {
        stock3d=false; stockZoom=1.03; mode=4
        if(ready && !hasStock)placeStock()
        schedule(false)
    }
    function viewStock(three) {
        stock3d=three
        if(three) { yaw=122; pitch=40; viewId=-1; zoom=1 }
        schedule(false)
    }
    function zoomStock(f) {
        if(stock3d){zoomBy(f);return}
        stockZoom=Math.max(.52,Math.min(3.5,stockZoom*f));schedule(true)
    }
    property real available: 600
    readonly property bool narrow: width < 700
    readonly property int cardHeight:narrow?0:Math.max(300,Math.floor(available
        -(commands.visible?commands.implicitHeight+body.spacing:0)
        -(libraryBar.visible?libraryBar.implicitHeight+body.spacing:0)
        -feedback.implicitHeight-body.spacing))
    implicitHeight: body.implicitHeight
    readonly property color ink: "#192f3b"
    readonly property color muted: "#566e7e"
    readonly property color teal: "#006f67"
    readonly property color line: "#d8e2e7"
    readonly property var axesColor: ["#d54743","#108459","#2373c1"]
    property string kind: "small"
    property int mode: 0
    property bool ready: false
    property var pose: initial()
    property var history: []
    property var future: []
    property var frame: null
    property var faces: []
    property string issue: ""
    property string note: ""
    property string lastSaved: ""
    readonly property bool saved: lastSaved === JSON.stringify(pose)
    readonly property bool hit: frame && frame.collision ? true : false
    readonly property real clearance: frame ? frame.bounds[0][2] : 0
    readonly property string align: pose.datum === null ? "auto" :
        (JSON.stringify(pose.datum) === (kind==="step"?"[0,0,0]":"[0,0,-21]") && pose.normal === "+Z" ? "mount" : "user")
    property bool customEditor: false
    property real step: 1
    property real yaw: 34
    property real pitch: 33
    property real zoom: 1
    property int viewId: 0
    property int seq: 0
    property int lastFrame: 0
    property bool fast:false
    property bool dirtyFrame:false
    property int inFlight:0
    property int lastSwitch:0
    property int presented:0
    function resetPreview() {
        lastSwitch=seq
        inFlight=0;dirtyFrame=false;redraw.stop();settle.stop()
        pictureA.pending=null;pictureB.pending=null
    }
    function finishPreview(){
        inFlight=0
        if(dirtyFrame && !redraw.running && visible) redraw.start()
    }
    // Two textures. Keep the last image and its hit-test data paired until the
    // replacement has decoded. Discard responses for an older model.
    function showFrame(image){
        const m=image.pending
        if(!m || m.seq!==inFlight || m.seq<=lastSwitch || m.model!==kind)return
        if(image.status===Image.Error){image.pending=null;issue="预览图片加载失败，请重试";finishPreview();return}
        if(image.status!==Image.Ready)return
        image.pending=null
        if(invalid)issue=""
        invalid=false;lastFrame=m.seq
        if(!dirtyFrame && !m.selectSeat && !m.jawDraft && !selectingSeat && !settingJaws){
            seatProblem=m.seatError||""
            if(seatBound && m.seatHeight!=null && !seatProblem && Math.abs(blank.support-m.seatHeight)>.00001){
                // A bound face can move with its parent. Update its derived Z in
                // the same history step, leaving all XY and thickness fields intact.
                pose=Object.assign({},pose,{blank:Object.assign({},blank,{support:m.seatHeight})})
            }
        }
        frame=m;surface.front=image;presented++
        finishPreview()
        if(openJawsFor && !dirtyFrame){
            const id=openJawsFor
            openJawsFor=""
            if(nativeMode && visible && controller.editing && controller.editing.id===id && !settingJaws)
                jawPanel.begin()
        }
        if(selectingSeat && m.selectSeat && !m.fast && seatMouse.containsMouse && !seatMouse.pressed)
            hoverDelay.restart()
    }
    property bool started: false

    function initial(mount) {
        const p={ normal:"+Z", rotation:0, datum:kind==="step"?null:[0,0,-21], dx:0, dy:0, dz:0, gauge:true }
        if(mount)p.mount=mount
        return p
    }
    function chooseMount(value) {
        if((!controller.xmReady && value) || value===(pose.mount || "") || selectingSeat || settingJaws || loadingFile)return
        // Change only the support frame. Omitting the key restores an exact WM configuration.
        change({mount:value || undefined},false)
    }
    function notify(t) { note=t; statusTimer.restart() }
    function signText(n) { return (n>0 ? "+" : "") + String(Math.round(n*1000)/1000) }
    function request(name, data) {
        if(data.key===undefined)data.key=kind==="step" && imported ? imported.key : ""
        if (!host) { issue="未连接到夹具插件"; return }
        data.model=kind
        data.seq=++seq
        host.invokeCommand("placement."+name,JSON.stringify(data))
    }
    function selectKit(key,cfg,mount) {
        openJawsFor=""
        if(selectingSeat)endSeat(false)
        seatProblem="";manualSeat=false;resetTools()
        if(jawPanel.opened)jawPanel.closeEditor(false)
        resetPreview()
        ready=false;issue="";note="";frame=null;invalid=false;faces=[];customEditor=false
        history=[];future=[];lastSaved="";kind=key
        const result=cfg?Placement.prepare(JSON.parse(JSON.stringify(cfg))):null
        if(result && !result.value){issue=result.error;return}
        pose=result?result.value:initial(mount)
        selectPart(pieces.length?pieces[pieces.length-1].id:factoryVise?"vise":"table")
        if(!pose.blank && !bare)pose=Object.assign({},pose,{blank:neutral})
        if(cfg && controller.editing)lastSaved=JSON.stringify(pose)
        stock3d=false;stockZoom=1.03
        mode=!bare && hasStock && controller.editing?4:0
        ready=true;exploded=false;camera(0)
    }
    function swap(key){
        if(loadingFile)return
        if(kind===key){selectPart(factoryVise?"vise":"table");return}
        if(!kit){controller.editing=null;selectKit(key,null,pose.mount);return}
        snapshot()
        const b=blank
        resetPreview()
        const list=pieces.map(p=>key==="table" && p.on==="vise"?detach(p):p)
        kind=key;faces=[];issue="";invalid=false
        const keep=jaws && b.included!==false && b.round===kit.round && b.w>=kit.min && b.w<=kit.max
        let next=keep?Object.assign({},b,{support:relativeSeat?b.support:kit.z}):jaws?neutral:list.length?b:undefined
        pose=Object.assign({},pose,{blank:next,layers:list})
        if(pose.contacts && (pose.contacts.some(f=>!f.owner.layer) || jaws)){
            const fresh=Object.assign({},pose);delete fresh.contacts;pose=fresh
            notify("已更换钳口，夹持面校验已清除。")
        }
        if(pose.seat && (!pose.seat.owner.layer || !next)){
            const fresh=Object.assign({},pose);delete fresh.seat;pose=fresh
            notify("已更换钳口，请核对夹持基准面。")
        }
        selectPart(factoryVise?"vise":"table")
        if(bare)mode=0
        camera(0)
    }
    function receive(m) {
        if(["placement.import","placement.poll","placement.open"].indexOf(m.topic)>=0){importReply(m);return}
        if (m.model!==kind)return
        if(m.topic==="placement.pick"){
            if(selectingSeat)receiveSeat(m)
            else if(settingJaws)jawPanel.hitReply(m)
            else gizmo.pickedReply(m)
            return
        }
        if(m.topic==="placement.preview"){
            if(m.seq!==inFlight || m.seq<=lastFrame || m.seq<=lastSwitch)return
            if(m.error){issue=m.error;invalid=true;lastFrame=m.seq;finishPreview();return}
            const image=surface.front===pictureA?pictureB:pictureA
            image.pending=m
            image.source=m.png
            showFrame(image)
        }else if(m.error)issue=m.error
        else if(m.topic==="placement.faces")faces=m.views
    }
    function copy() {
        output.selectAll(); output.copy(); output.deselect()
        notify("已复制定位配置")
    }
    function snapshot() {
        const state={kind:kind,pose:pose,picked:picked}
        if (!history.length || JSON.stringify(history[history.length-1])!==JSON.stringify(state))
            history=history.slice(-39).concat([state])
        future=[]
    }
    function change(fields,dragging) {
        const v=Object.assign({},pose,fields)
        const result=Placement.prepare(v)
        if (!result.value) { notify(result.error); return }
        if (result.text===JSON.stringify(pose)) return
        if (!dragging) snapshot()
        const shape=fields.blank && (fields.blank.w!==blank.w || fields.blank.d!==blank.d || fields.blank.h!==blank.h || fields.blank.round!==blank.round)
        pose=result.value;issue="";note="";controller.problem=""
        if(shape)faces=[]
        if(nativeMode || invalid || shape || !placing || stock3d || !fields.blank) schedule(!!dragging)
    }
    function restore(state){
        if(kind!==state.kind)resetPreview()
        kind=state.kind;pose=state.pose;selectPart(state.picked);faces=[];customEditor=false;issue=""
        if(!hasStock)mode=0
        if(placing && over)stock3d=false
        schedule(false)
    }
    function undo(){
        if(!history.length)return
        future=future.concat([{kind:kind,pose:pose,picked:picked}])
        restore(history[history.length-1]);history=history.slice(0,-1)
    }
    function redo(){
        if(!future.length)return
        history=history.concat([{kind:kind,pose:pose,picked:picked}])
        restore(future[future.length-1]);future=future.slice(0,-1)
    }
    function resetPose() {
        customEditor=false
        if(placing){editStock(seatBound?Object.assign({},neutral,{support:blank.support}):neutral,false); stockZoom=1.03; viewStock(false);return}
        change(initial())
        camera(0)
    }
    function spin(value,drag) {
        const n=Math.round(value*1000)/1000
        change({rotation:n>180 || n< -180 ? ((n%360)+540)%360-180 : n},drag)
    }
    function moveAxis(i,n,drag) {
        let obj={}
        obj[["dx","dy","dz"][i]]=Math.round(n*1000)/1000
        change(obj,drag)
    }
    function chooseFace(i) {
        customEditor=false
        change({normal:["+Z","-Z","+X","-X","+Y","-Y"][i],datum:i===0 && kind!=="step" ? [0,0,-21] : null})
    }
    function camera(i) {
        viewId=i; yaw=[121,0,0,90][i]; pitch=[34,90,0,0][i]; zoom=1; schedule(false)
    }
    function zoomBy(z) {
        zoom=Math.min(3.5,Math.max(.38,zoom*z)); schedule(true)
    }
    function schedule(moving) {
        if (!visible || !ready) return
        if(selectingSeat){candidateSeat=null;hoverSeq=0}
        fast=moving;dirtyFrame=true
        if (moving && !orbit.pressed && !gizmo.dragging) settle.restart()
        else settle.stop()
        if (!inFlight && !redraw.running) redraw.start()
    }
    function open() {
        if (!visible || !started) return
        if (!ready && !loadingFile && !issue) selectKit(kind)
        else schedule(false)
    }
    onDesigningChanged: if(started) {if(selectingSeat)endSeat(false);if(jawPanel.opened)jawPanel.closeEditor(false);manualSeat=false;resetTools();if(designing)camera(0);else schedule(false)}
    onExplodedChanged: if(started)schedule(false)
    Component.onCompleted: { started=true; Qt.callLater(open) }
    onVisibleChanged: {if(started && !visible && selectingSeat)endSeat(false);if(started && !visible && jawPanel.opened)jawPanel.closeEditor(false);Qt.callLater(open)}
    onModeChanged: {
        if(started){manualSeat=false;resetTools()}
        schedule(false)
        if (mode===2 && !faces.length && ready) request("faces",{config:pose})
        customEditor=false
    }
    Timer { id: statusTimer; interval: 2200; onTriggered: bench.note="" }
    Timer { id:settle;interval:150;onTriggered:if(bench.fast)bench.schedule(false) }
    Timer {
        id: redraw
        interval: 16
        onTriggered: {
            if (bench.visible && bench.ready && bench.host && !bench.inFlight && bench.dirtyFrame && surface.width>0 && surface.height>0){
                bench.inFlight=bench.seq+1
                bench.dirtyFrame=false
                bench.request("preview",{ config:bench.settingJaws?jawPanel.preview():bench.pose,motionEditor:bench.settingJaws,
                    yaw:bench.placing && !bench.stock3d?90:bench.yaw,
                    pitch:bench.placing && !bench.stock3d?90:bench.pitch,
                    topStock:bench.placing && !bench.stock3d,
                    selectSeat:bench.selectingSeat,selectContact:bench.selectingContact,
                    pickedContacts:bench.contactPicks,
                    solidStock:bench.showStockSolid?bench.resolved:null,
                    designing:bench.designing,exploded:bench.designing && bench.exploded,
                    holdHeight:gizmo.dragging?gizmo.holdHeight:null,
                    zoom:bench.placing && !bench.stock3d?bench.stockZoom:bench.zoom, width:Math.round(surface.width),height:Math.round(surface.height),fast:bench.fast })
            }
        }
    }
    TextEdit { id:output; objectName:"output";visible:false;text:JSON.stringify(bench.pose);readOnly:true }


    component FrameImage:Image{
        property var pending:null
        anchors.fill:parent
        cache:false;smooth:true;asynchronous:false
        fillMode:Image.Stretch
        visible:!!bench.frame && surface.front===this
        onStatusChanged:if(pending)bench.showFrame(this)
    }
    component Caption: Text {
        font.pixelSize: 13
        color: bench.muted
        textFormat: Text.PlainText
        verticalAlignment: Text.AlignVCenter
    }
    component Pill: Basic.Button {
        id: btn
        property bool active: false
        property bool solid: false
        property bool flatStyle: false
        property int size: 14
        hoverEnabled: true
        implicitHeight: 36
        implicitWidth: Math.max(32,words.implicitWidth+22)
        opacity: enabled ? 1 : 0.43
        padding: 2
        contentItem: Text {
            id:words
            text: btn.text
            font.pixelSize:btn.size
            font.weight: btn.active || btn.solid ? Font.DemiBold : Font.Medium
            color: btn.solid ? "white" : btn.active ? bench.teal : bench.ink
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
        background: Rectangle {
            radius: 7
            color: btn.solid ? (btn.down ? "#075f56" : "#08796c") : btn.active ? "#dcf4ed" :
                   btn.hovered || btn.down ? "#e7eff2" : btn.flatStyle ? "transparent" : "#ffffff"
            border.color: btn.active ? "#90d1c1" : btn.flatStyle || btn.solid ? "transparent" : bench.line
        }
    }
    component NumberBox: Basic.TextField {
        id: field
        required property real value
        property bool big: false
        signal picked(real next)
        text: String(Math.round(value*1000)/1000)
        selectByMouse:true
        implicitWidth: big ? 94 : 65
        implicitHeight: big ? 40 : 34
        font.pixelSize: big ? 21 : 15
        font.weight:Font.DemiBold
        color:bench.ink
        horizontalAlignment:TextInput.AlignHCenter
        verticalAlignment:TextInput.AlignVCenter
        inputMethodHints:Qt.ImhFormattedNumbersOnly
        background: Rectangle{
            radius:7
            color:"#fff"
            border.width:field.activeFocus?2:1
            border.color:field.activeFocus?bench.teal:bench.line
        }
        onActiveFocusChanged: if(activeFocus)selectAll()
        onEditingFinished: {
            const t=text.trim()
            if (/^[+-]?(\d+\.?\d*|\.\d+)$/.test(t) && isFinite(Number(t))) picked(Number(t))
            else bench.notify("请输入数字")
            text=Qt.binding(function(){return String(Math.round(field.value*1000)/1000)})
        }
    }
    component Rule: Rectangle { Layout.fillWidth:true; implicitHeight:1; color:"#e4ebef" }
    component SeatControls: ColumnLayout{
        id:strip
        required property string prefix
        Layout.fillWidth:true
        spacing:5
        RowLayout{
            Layout.fillWidth:true;spacing:5
            Pill{
                objectName:strip.prefix+"PickSeat";size:13;implicitHeight:34
                enabled:!!bench.frame && !bench.loadingFile && !bench.invalid
                Layout.fillWidth:true;Layout.minimumWidth:140
                text:bench.seatFault?"重选底面基准":bench.pose.seat?"底面 Z "+bench.mm(bench.blank.support)+"  ·  重选":bench.nativeMode?"点选毛坯底面基准":"点选夹持基准面"
                active:true;onClicked:bench.startSeat()
            }
            Pill{
                visible:bench.hasStock
                objectName:strip.prefix+"ManualSeat";size:12;implicitHeight:32
                text:bench.manualSeat?"收起":"手动";active:bench.manualSeat
                onClicked:bench.manualSeat=!bench.manualSeat
            }
        }
        RowLayout{
            Layout.fillWidth:true;visible:bench.manualSeat && bench.hasStock
            Caption{Layout.fillWidth:true;wrapMode:Text.Wrap;text:bench.hasBaseTop || bench.relativeSeat?"底面相对底座顶面":"底面距"+bench.planeName;color:bench.ink}
            NumberBox{
                objectName:strip.prefix==="stock"?"mountHeight":"designHeight"
                value:bench.seatValue;implicitWidth:83
                enabled:!bench.relativeSeat || bench.hasBaseTop
                onPicked:function(n){if(bench.mm(n)!==bench.mm(bench.seatValue))bench.inputSupport(n,bench.hasBaseTop)}
            }
            Caption{text:"mm"}
            Pill{
                size:12;implicitHeight:29;text:"解绑";visible:bench.seatBound
                onClicked:bench.inputSupport(bench.blank.support)
            }
        }
        Caption{
            objectName:strip.prefix+"SeatSummary";Layout.fillWidth:true
            visible:bench.hasStock && (!bench.manualSeat || bench.hasBaseTop)
            font.pixelSize:12;color:bench.seatFault?"#a34116":bench.pose.seat?bench.teal:bench.muted
            wrapMode:Text.Wrap
            text:bench.seatFault?bench.seatProblem:bench.hasBaseTop && bench.manualSeat?
                "正值向上，负值向下。底面 Z "+bench.mm(bench.blank.support)+" mm":
                (bench.hasBaseTop?"相对底座顶面 "+(bench.seatValue>0.0005?"+":"")+bench.mm(bench.seatValue):bench.pose.seat?"底面随基准":"底面 Z "+bench.mm(bench.blank.support))+"   ·   顶面 Z "+bench.mm(bench.stockTop)+" mm"
        }
    }
    component VectorGrip: Item {
        id: arm
        required property int dir
        property bool draggable: false
        property point start
        property real before: 0
        property real ux:0
        property real uy:0
        readonly property var delta: bench.frame ? bench.frame.axes[dir] : [0,0]
        readonly property real dx: delta[0]
        readonly property real dy: delta[1]
        readonly property real len: Math.sqrt(dx*dx+dy*dy)
        readonly property real size: draggable ? 77 : 27
        readonly property real angle: Math.atan2(dy,dx)*180/Math.PI
        visible: len>.11
        Rectangle {
            height:arm.draggable?4:2
            width:arm.size
            y:-height/2
            rotation:arm.angle
            transformOrigin: Item.Left
            color:bench.axesColor[arm.dir]
            radius:2
        }
        Rectangle{
            id: tip
            x:arm.size*arm.dx/Math.max(.001,arm.len)-width/2
            y:arm.size*arm.dy/Math.max(.001,arm.len)-height/2
            width:arm.draggable?30:17;height:width;radius:width/2
            color:arm.draggable?bench.axesColor[arm.dir]:"#f1f5f8"
            border.width:arm.draggable?2:0
            border.color:"white"
            Caption{
                anchors.centerIn:parent;text:"XYZ"[arm.dir]
                font.pixelSize:arm.draggable?14:12;font.bold:true
                color:arm.draggable ? "white" : bench.axesColor[arm.dir]
            }
            MouseArea{
                objectName:"dragAxis"+arm.dir
                anchors.fill:parent;anchors.margins:-4
                enabled:arm.draggable
                cursorShape:Qt.SizeAllCursor
                preventStealing:true
                onPressed:function(m) {
                    bench.snapshot()
                    arm.before=[bench.pose.dx,bench.pose.dy,bench.pose.dz][arm.dir]
                    arm.start=mapToItem(surface,m.x,m.y)
                    arm.ux=arm.dx;arm.uy=arm.dy
                }
                onPositionChanged:function(m) {
                    if (!pressed) return
                    const p=mapToItem(surface,m.x,m.y)
                    const d=((p.x-arm.start.x)*arm.ux+(p.y-arm.start.y)*arm.uy)/(arm.ux*arm.ux+arm.uy*arm.uy)
                    bench.moveAxis(arm.dir,arm.before+Math.round(d/bench.step)*bench.step,true)
                }
                onReleased:bench.schedule(false)
            }
        }
    }
    ColumnLayout {
        id:body
        readonly property var editor:bench
        width:parent.width
        spacing:bench.narrow ? 8 : 12
        RowLayout{
            id:commands
            visible:!bench.settingJaws && !bench.selectingSeat
            Layout.fillWidth:true;spacing:bench.width<400?4:8
            Pill{
                objectName:"importStep";visible:bench.designing
                text:bench.loadingFile?"导入中…":bench.width<410?"STEP / STL":"＋ 导入 STEP / STL"
                size:13;active:true;enabled:!bench.loadingFile;onClicked:filePicker.open()
            }
            Pill{
                objectName:"explode";visible:bench.designing
                text:bench.exploded?"合拢":"分解";active:bench.exploded;size:13
                enabled:bench.kind!=="table" || bench.pieces.length>0;onClicked:bench.exploded=!bench.exploded
            }
            Pill{
                objectName:"adjust";visible:!bench.designing
                text:bench.width<420?"夹具":"调整夹具";active:!bench.placing;size:13
                onClicked:{bench.mode=0;bench.camera(0)}
            }
            Pill{
                objectName:"placeStock";visible:!bench.designing
                text:bench.width<420?"毛坯":"摆放毛坯";active:bench.placing;size:13;enabled:!bench.bare
                onClicked:bench.startStock()
            }
            Caption{
                Layout.fillWidth:true;elide:Text.ElideRight;font.pixelSize:12
                text:bench.width<580?"":bench.designing?"支持多选或拖入多个模型":bench.placing?(bench.nativeMode?"拖动毛坯或输入 X、Y 偏移":"移动蓝色毛坯，G54 同步更新"):"选择旋转、移动、翻面或基准"
            }
            Pill{objectName:"undo";text:"撤销";enabled:bench.history.length>0;size:13;implicitWidth:48;onClicked:bench.undo()}
            Pill{objectName:"redo";text:"重做";enabled:bench.future.length>0;size:13;implicitWidth:48;onClicked:bench.redo()}
            Pill{objectName:"reset";visible:!bench.designing && bench.width>=360;text:"复位";size:13;onClicked:bench.resetPose()}
        }
        Pill{
            id:libraryBar
            visible:!bench.selectingSeat && !bench.settingJaws && bench.designing && bench.controller.assets.length>0
            objectName:"originals";size:13;Layout.fillWidth:true;implicitHeight:34
            text:"本机元件库  ("+bench.controller.assets.length+")     ·     载入与管理"
            enabled:!bench.loadingFile
            onClicked:bench.controller.openLibrary()
        }
        GridLayout {
            columns:bench.narrow ? 1 : 2
            columnSpacing:16;rowSpacing:bench.narrow?8:12
            Layout.fillWidth:true
            Rectangle{
                id:stage;objectName:"assemblyViewport"
                Layout.fillWidth:true
                Layout.minimumWidth:220
                Layout.preferredHeight:bench.narrow?Math.round(Math.max(255,Math.min(462,bench.width*.81+62,bench.available*.57))):bench.cardHeight
                Layout.alignment:Qt.AlignTop
                color:"#f1f5f8"
                radius:14
                border.color:bench.hit || bench.mountIssue?"#d75232":"#e1e9ed"
                border.width:bench.hit || bench.mountIssue?2:1
                RowLayout{
                    id:bar
                    anchors{top:parent.top;left:parent.left;right:parent.right;margins:13}
                    spacing:4
                    Caption{
                        text:bench.selectingContact?bench.contactStep:bench.selectingSeat?(bench.nativeMode?"选择毛坯底面基准":"选择夹持基准面"):bench.title;Layout.fillWidth:true;elide:Text.ElideMiddle
                        color:bench.ink;font.weight:Font.DemiBold;font.pixelSize:14
                    }
                    Caption{
                        objectName:"gaugeWarning";visible:bench.hit && !bench.selectingSeat && stage.width>365
                        text:stage.width>370?"与校准球规干涉 · 请移开夹具":"球规干涉"
                        color:"#ad2f1d";font.pixelSize:13;font.weight:Font.DemiBold
                    }
                    Pill{
                        objectName:"openJaws";visible:!!bench.pieces.length && !bench.settingJaws && !bench.selectingSeat
                        text:jawPanel.buttonText;active:true;size:13;implicitHeight:30
                        enabled:!!bench.frame && !bench.loadingFile && !bench.invalid
                        onClicked:jawPanel.begin()
                    }
                    Caption{
                        visible:!bench.selectingSeat && !bench.hit && (!bench.pieces.length || bench.settingJaws)
                        text:bench.nativeMode && bench.settingJaws?"初始装配":bench.designing?(bench.exploded?"分解视图":bench.nativeMode && bench.fit?"建坯预估":"装配视图"):
                             bench.placing?(bench.stock3d?"立体装配":bench.nativeMode?"毛坯位置预览":"仿真 XY 平面"):"台面坐标"
                        font.pixelSize:12
                    }
                    Pill{
                        objectName:"cancelSeat";visible:bench.selectingSeat;text:"取消选面";implicitHeight:30;size:13
                        onClicked:bench.endSeat(false)
                    }
                }
                Item {
                    id:surface
                    objectName:"surface"
                    anchors{top:bar.bottom;bottom:views.top;left:parent.left;right:parent.right;leftMargin:2;rightMargin:2;topMargin:3;bottomMargin:4}
                    clip:true
                    onWidthChanged:bench.schedule(false)
                    onHeightChanged:bench.schedule(false)
                    property var front:null
                    FrameImage{id:pictureA;objectName:"pictureA"}
                    FrameImage{id:pictureB;objectName:"pictureB"}
                    Caption{
                        anchors.centerIn:parent
                        visible:!bench.frame
                        text:bench.issue || "正在载入装配…"
                    }
                    MouseArea{
                        anchors.fill:parent
                        id:orbit
                        acceptedButtons:Qt.LeftButton|Qt.RightButton|Qt.MiddleButton
                        enabled:!bench.selectingSeat && (!bench.placing || bench.stock3d)
                        preventStealing:true
                        cursorShape:pressed?Qt.ClosedHandCursor:Qt.OpenHandCursor
                        onPressed:function(m){gizmo.press(m)}
                        onPositionChanged:function(m){if(pressed)gizmo.move(Qt.point(m.x,m.y),m.modifiers)}
                        onReleased:function(m){gizmo.release(Qt.point(m.x,m.y),m.modifiers)}
                        onCanceled:gizmo.cancel()
                        onDoubleClicked:bench.placing?bench.viewStock(true):bench.camera(0)
                        onWheel:function(w) { bench.zoomBy(w.angleDelta.y>0?1.12:1/1.12);w.accepted=true }
                    }
                    Rectangle{
                        visible:bench.hit && (bench.designing || bench.placing)
                        width:bench.frame?Math.max(22,8*bench.frame.scale+10):22;height:width;radius:width/2
                        x:bench.frame?bench.frame.gauge[0]-radius:0;y:bench.frame?bench.frame.gauge[1]-radius:0
                        color:"#44fe4726";border.color:"#d43119";border.width:3
                        Rectangle{anchors.fill:parent;anchors.margins:3;border.color:"white";border.width:1;radius:width/2;color:"transparent"}
                    }
                    Handles{id:gizmo;anchors.fill:parent;bench:body.editor;visible:!bench.settingJaws && !bench.selectingSeat}
                    Item{
                        x:45;y:parent.height-42
                        visible:!bench.selectingSeat && !bench.designing && !bench.placing && surface.width>320 && bench.mode!==1
                        Repeater{model:3;delegate:VectorGrip{required property int index;dir:index}}
                    }
                    Item{
                        id:marker
                        visible:!bench.selectingSeat && !bench.designing && !!bench.frame && (bench.mode===1 || bench.mode===3)
                        x:bench.frame?bench.frame.point[0]:0
                        y:bench.frame?bench.frame.point[1]:0
                        Rectangle{width:14;height:14;x:-7;y:-7;radius:7;color:"#006f67";border.width:3;border.color:"white"}
                        Repeater { model:3; delegate:VectorGrip{required property int index;dir:index;draggable:true;visible:bench.mode===1 && len>.16} }
                        Rectangle {
                            visible:!bench.designing && bench.mode===3
                            x:11;y:-14;width:71;height:27;radius:6;color:"#005f57"
                            Caption{anchors.centerIn:parent;text:"定位基准";color:"white";font.pixelSize:12}
                        }
                    }
                    Item {
                        id:callout
                        x:bench.frame ? bench.frame.gauge[0] : -50
                        y:bench.frame ? bench.frame.gauge[1] : -50
                        readonly property bool atRight: x>surface.width/2
                        visible:!bench.selectingSeat && !bench.designing && !bench.placing && bench.frame!==null && x>0 && x<surface.width && y>0 && y<surface.height && (bench.viewId===0 || bench.viewId===1 || bench.hit)
                        readonly property color accent: bench.hit?"#bf3b25":"#aa6913"
                        Rectangle{
                            x:-4;y:-4;width:8;height:8;radius:4;color:callout.accent;border.color:"white";border.width:1
                        }
                        Rectangle{
                            height:1.6
                            transformOrigin:Item.Left
                            property real vx:bubble.x+bubble.width/2
                            property real vy:bubble.y+bubble.height/2
                            width:Math.sqrt(vx*vx+vy*vy)
                            rotation:Math.atan2(vy,vx)*180/Math.PI
                            color:callout.accent
                        }
                        Rectangle{
                            id:bubble
                            width:tag.implicitWidth+18;height:27;radius:7
                            color:bench.hit?"#fff0e9":"#fffaf0"
                            border.color:bench.hit?"#f09276":"#e5bd79"
                            x:callout.atRight ? surface.width-width-callout.x-13 : 13-callout.x
                            y:callout.y<88? Math.min(52,surface.height-callout.y-30) : -Math.min(102,callout.y-12)
                            Caption{ id:tag;anchors.centerIn:parent; font.pixelSize:12;font.weight:Font.DemiBold
                                text:bench.hit?"球规干涉":surface.width>425?"球规 · 固定":"球规"; color:callout.accent }
                        }
                    }
                    // Inverse orthographic projection in the simulation XY plane.
                    // Drag in the stationary viewport, so pickup away from center never jumps.
                    Item {
                        id:board
                        anchors.fill:parent
                        visible:bench.placing && !!p && (bench.stock3d?p.solidStock:p.topStock)
                        readonly property var p:bench.frame
                        readonly property real kx:p?width/p.viewSize[0]:1
                        readonly property real ky:p?height/p.viewSize[1]:1
                        readonly property real ax:p?p.axes[1][0]*kx:1
                        readonly property real ay:p?p.axes[1][1]*ky:0
                        readonly property real bx:p?-p.axes[0][0]*kx:0
                        readonly property real by:p?-p.axes[0][1]*ky:-1
                        readonly property real zx:p?p.axes[2][0]*kx:0
                        readonly property real zy:p?p.axes[2][1]*ky:0
                        readonly property real det:ax*by-ay*bx
                        readonly property real ux:(p?p.origin[0]*kx:0)+ax*bench.rx+bx*bench.ry
                        readonly property real uy:(p?p.origin[1]*ky:0)+ay*bench.rx+by*bench.ry
                        readonly property real px:ux+ax*bench.ox+bx*bench.oy
                        readonly property real py:uy+ay*bench.ox+by*bench.oy
                        readonly property real tx:px+zx*(bench.blank.support+bench.blank.h)
                        readonly property real ty:py+zy*(bench.blank.support+bench.blank.h)
                        readonly property real hw:bench.blank.w/2
                        readonly property real hd:bench.blank.round?hw:bench.blank.d/2
                        function local(mx,my) {return [(by*mx-bx*my)/det,(ax*my-ay*mx)/det]}
                        function inside(mx,my){
                            if (Math.abs(det)<.001) return false
                            const a=local(mx-tx,my-ty), b=local(zx,zy)
                            if(bench.blank.round) {
                                const u=-(a[0]*b[0]+a[1]*b[1])/Math.max(.000001,b[0]*b[0]+b[1]*b[1])
                                const t=Math.max(0,Math.min(bench.blank.h,u))
                                return Math.pow(a[0]+b[0]*t,2)+Math.pow(a[1]+b[1]*t,2)<=hw*hw
                            }
                            let l=0, r=bench.blank.h
                            for(let j=0;j<2;j++){
                                const h=j?hd:hw
                                if(Math.abs(b[j])<.00001){if(Math.abs(a[j])>h)return false;continue}
                                const near=(-h-a[j])/b[j],far=(h-a[j])/b[j]
                                l=Math.max(l,Math.min(near,far));r=Math.min(r,Math.max(near,far))
                            }
                            return r>=l
                        }
                        Item{
                            anchors.fill:parent;visible:!bench.stock3d
                            Rectangle{x:0;y:board.uy;width:parent.width;height:1;color:"#63315562"}
                            Rectangle{y:0;x:board.ux;width:1;height:parent.height;color:"#63315562"}
                            Caption{x:parent.width-width-12;y:board.uy+3;text:"+X";font.bold:true;color:bench.axesColor[0]}
                            Caption{x:board.ux+6;y:3;text:"+Y";font.bold:true;color:bench.axesColor[1]}
                            Rectangle{
                                id:piece
                                objectName:"stockBody"
                                x:board.px-width/2;y:board.py-height/2
                                width:board.hw*2*board.ax;height:-board.hd*2*board.by
                                radius:bench.blank.round?width/2:2
                                color:bench.over?"#cad75337":grip.dragging?"#ac2282e8":"#cb2179d5"
                                border.width:2;border.color:bench.over?"#9d2918":"#095199"
                                Rectangle{anchors.fill:parent;anchors.margins:3;radius:parent.radius;color:"transparent";border.color:"#8fffffff"}
                                Caption{
                                    anchors.horizontalCenter:parent.horizontalCenter;anchors.bottom:parent.bottom;anchors.bottomMargin:9
                                    text:grip.dragging?"移动中":"拖动毛坯";visible:parent.width>90 && parent.height>92
                                    color:"white";font.pixelSize:12;font.weight:Font.DemiBold
                                }
                            }
                            Rectangle{
                                visible:board.p && bench.blank.mode!=="fixture"
                                x:(board.p?board.p.point[0]*board.kx:0)-6
                                y:(board.p?board.p.point[1]*board.ky:0)-6
                                width:12;height:12;rotation:45;radius:2
                                color:"white";border.color:"#05544b";border.width:2
                            }
                        }
                        Item{
                            objectName:"stockCenter"
                            x:board.tx;y:board.ty
                            Rectangle{x:-10;y:-10;width:20;height:20;radius:10;color:"#145dae";border.width:2;border.color:"white"}
                            Rectangle{x:-6;y:-1;width:12;height:2;color:"white"}
                            Rectangle{x:-1;y:-6;height:12;width:2;color:"white"}
                            Rectangle{
                                width:46;height:21;radius:5;x:-23;y:-36;color:bench.over?"#b23319":"#0c4484"
                                Caption{anchors.centerIn:parent;text:bench.nativeMode?"料心":"G54";color:"white";font.pixelSize:12;font.bold:true}
                            }
                        }
                        MouseArea{
                            id:grip
                            objectName:"stockMap"
                            anchors.fill:parent;hoverEnabled:true;preventStealing:true
                            property bool dragging:false
                            property real startX;property real startY;property real originalX;property real originalY
                            property var original:null
                            property bool changed:false
                            cursorShape:dragging?Qt.ClosedHandCursor:board.inside(mouseX,mouseY)?Qt.OpenHandCursor:bench.stock3d?Qt.SizeAllCursor:Qt.ArrowCursor
                            onPressed:function(m){
                                if(!board.inside(m.x,m.y)){m.accepted=false;return}
                                forceActiveFocus();startX=m.x;startY=m.y;originalX=bench.ox;originalY=bench.oy
                                original=bench.pose;changed=false;dragging=true
                            }
                            function update(m){
                                if(!dragging || (!changed && Math.abs(m.x-startX)+Math.abs(m.y-startY)<2))return
                                if(!changed){bench.snapshot();changed=true}
                                const d=board.local(m.x-startX,m.y-startY)
                                const x=originalX+d[0],y=originalY+d[1],p=board.p
                                const useSnap=bench.magnet && !(m.modifiers & Qt.AltModifier)
                                const threshold=7/Math.max(.1,p.scale*board.kx)
                                const toRef=Math.pow(x-p.delta[0],2)+Math.pow(y-p.delta[1],2)
                                const toOrigin=x*x+y*y
                                if(useSnap && Math.min(toRef,toOrigin)<=threshold*threshold)bench.locateStock(toRef<toOrigin?1:0,true)
                                else {
                                    const grid=m.modifiers & Qt.ControlModifier ? 1:10
                                    bench.moveStock(Math.round(x*grid)/grid,Math.round(y*grid)/grid,true)
                                }
                            }
                            onPositionChanged:function(m){if(pressed)update(m)}
                            onReleased:function(m){
                                update(m);dragging=false
                                if(bench.stock3d)bench.schedule(false)
                            }
                            onCanceled:{if(changed && dragging){bench.pose=original;bench.schedule(false)}dragging=false}
                            onWheel:function(w){if(!dragging)bench.zoomStock(w.angleDelta.y>0?1.12:1/1.12);w.accepted=true}
                            Keys.onPressed:function(e){
                                if(dragging)return
                                const d=(e.modifiers & Qt.ShiftModifier)?1:0.1
                                const dx=e.key===Qt.Key_Left?-d:e.key===Qt.Key_Right?d:0
                                const dy=e.key===Qt.Key_Up?d:e.key===Qt.Key_Down?-d:0
                                if(dx||dy){bench.moveStock(bench.ox+dx,bench.oy+dy,false);e.accepted=true}
                            }
                        }
                    }
                    MouseArea{
                        id:seatMouse;objectName:"seatSurface"
                        visible:bench.selectingSeat;anchors.fill:parent;hoverEnabled:true;preventStealing:true
                        acceptedButtons:Qt.LeftButton|Qt.MiddleButton|Qt.RightButton
                        cursorShape:spinning?Qt.ClosedHandCursor:bench.candidateSeat?Qt.PointingHandCursor:Qt.CrossCursor
                        property bool spinning:false
                        property point start
                        property real az
                        property real tilt
                        Keys.onEscapePressed:bench.endSeat(false)
                        Timer{
                            id:hoverDelay;interval:28
                            onTriggered:if(bench.selectingSeat && !seatMouse.pressed && seatMouse.containsMouse)
                                bench.pickSeat(seatMouse.mouseX,seatMouse.mouseY,false)
                        }
                        onPressed:m=>{
                            hoverDelay.stop();start=Qt.point(m.x,m.y)
                            az=bench.yaw;tilt=bench.pitch;spinning=false
                        }
                        onPositionChanged:m=>{
                            if(!pressed){if(!hoverDelay.running)hoverDelay.start();return}
                            const dx=m.x-start.x,dy=m.y-start.y
                            if(!spinning && Math.abs(dx)+Math.abs(dy)<4)return
                            spinning=true;bench.candidateSeat=null;bench.seatTip=""
                            bench.viewId=-1;bench.yaw=az-dx*.58;bench.pitch=Math.min(90,Math.max(8,tilt+dy*.48))
                            bench.schedule(true)
                        }
                        onReleased:m=>{
                            if(spinning){spinning=false;bench.schedule(false);return}
                            if(m.button===Qt.LeftButton)bench.pickSeat(m.x,m.y,true)
                        }
                        onCanceled:{spinning=false;bench.schedule(false)}
                        onExited:bench.candidateSeat=null
                        onWheel:w=>{bench.candidateSeat=null;bench.zoomBy(w.angleDelta.y>0?1.12:1/1.12);w.accepted=true}
                        Image{
                            objectName:"contactHighlight";anchors.fill:parent;cache:false
                            visible:bench.selectingContact && !seatMouse.spinning && !bench.inFlight && !bench.dirtyFrame
                            source:visible && bench.candidateSeat && bench.candidateSeat.highlight || ""
                        }
                        Rectangle{
                            visible:!!bench.candidateSeat && !seatMouse.spinning && !bench.inFlight
                            x:Math.min(parent.width-width-5,Math.max(5,seatMouse.mouseX+14))
                            y:seatMouse.mouseY>45?seatMouse.mouseY-height-10:seatMouse.mouseY+16
                            height:29;width:tip.implicitWidth+20;radius:8;color:"#005f54"
                            Caption{id:tip;anchors.centerIn:parent;color:"white";font.weight:Font.DemiBold
                                text:!bench.candidateSeat?"":bench.selectingContact?
                                    (Number.isFinite(bench.candidateSeat.contactSize)?bench.contactLabel+" "+bench.mm(bench.candidateSeat.contactSize)+" mm":"点选第 "+(bench.contactPicks.length+1)+" 面"):
                                    "Z "+bench.mm(bench.candidateSeat.height)+" mm"}
                        }
                    }
                    Row {
                        anchors.right:parent.right;anchors.rightMargin:12;anchors.bottom:parent.bottom;anchors.bottomMargin:6
                        spacing:5
                        Pill{objectName:"zoomOut";text:"−";size:18;implicitWidth:31;implicitHeight:31;onClicked:bench.placing?bench.zoomStock(1/1.18):bench.zoomBy(1/1.18)}
                        Pill{objectName:"zoomIn";text:"+";size:18;implicitWidth:31;implicitHeight:31;onClicked:bench.placing?bench.zoomStock(1.18):bench.zoomBy(1.18)}
                    }
                }
                RowLayout{
                    id:views
                    anchors{bottom:parent.bottom;left:parent.left;right:parent.right;margins:13}
                    spacing:3
                    Repeater{
                        model:bench.selectingContact?["立体","换侧"]:bench.selectingSeat?["立体","俯视"]:bench.placing?["俯视摆放","立体检查"]:["立体","俯视","正视","右视"]
                        delegate:Pill{
                            required property int index
                            required property string modelData
                            objectName:"view"+index
                            enabled:!bench.placing || index===0 || !bench.over
                            text:modelData;size:13
                            implicitWidth:bench.placing?80:Math.min(54,(stage.width-42)/4)
                            implicitHeight:32
                            active:bench.placing?(index===1)===bench.stock3d:bench.viewId===index;flatStyle:!active
                            onClicked:{
                                if(bench.selectingContact && index===1)bench.faceCamera((bench.yaw+(bench.contactCount===3?120:180))%360)
                                else if(bench.placing)bench.viewStock(index===1)
                                else bench.camera(index)
                            }
                        }
                    }
                    Item{ Layout.fillWidth:true }
                    Caption{
                        text:bench.selectingContact?"点绿色内侧面":bench.selectingSeat?"点绿色面放置毛坯":
                            bench.settingJaws?(bench.nativeMode && jawPanel.measuring?"选面确定开合方向":jawPanel.assigning?"点选实体分组":bench.nativeMode?"拖动空白处旋转视图":"拖动箭头调节开度"):
                            bench.manipulating?"拖零件移动 · 拖空白转视角":bench.placing?(stage.width>490?"拖动蓝色毛坯 · 方向键微调":"拖动蓝色毛坯"):bench.mode===1?"拖动彩色轴移动夹具":stage.width>475?"拖动转动视角 · 滚轮缩放":"拖动转动视角"
                        font.pixelSize:12;visible:stage.width>(bench.selectingSeat?255:425)
                    }
                }
            }


            Rectangle{
                id:tools;objectName:"toolPanel"
                readonly property real naturalHeight:(bench.selectingSeat?seatHelp.implicitHeight:bench.settingJaws?jawPanel.implicitHeight:fields.implicitHeight)+(bench.narrow?22:32)
                Layout.preferredWidth:bench.narrow ? bench.width : (bench.width>1000?336:302)
                Layout.fillWidth:bench.narrow;Layout.alignment:Qt.AlignTop
                Layout.preferredHeight:bench.narrow?naturalHeight:bench.cardHeight
                color:"#ffffff";radius:14;border.color:bench.line
                Basic.ScrollView{
                  id:toolScroll;objectName:"toolScroll"
                  anchors.fill:parent;clip:true;contentWidth:availableWidth
                  contentHeight:tools.naturalHeight
                  ScrollBar.horizontal.policy:ScrollBar.AlwaysOff
                  ScrollBar.vertical.policy:!bench.narrow && tools.naturalHeight>availableHeight+1?ScrollBar.AlwaysOn:ScrollBar.AlwaysOff
                  Item{
                    width:toolScroll.availableWidth;height:Math.max(toolScroll.availableHeight,tools.naturalHeight)
                ColumnLayout{
                    id:seatHelp;visible:bench.selectingSeat;spacing:11
                    anchors{left:parent.left;right:parent.right;top:parent.top;margins:bench.narrow?11:16}
                    readonly property bool hovered:!!bench.candidateSeat
                    readonly property real planeHeight:hovered && !bench.selectingContact?bench.candidateSeat.height:bench.blank.support
                    Caption{Layout.fillWidth:true;text:bench.selectingContact?"校验夹持面":bench.nativeMode?"毛坯底面基准":"夹持基准面";font.pixelSize:17;font.weight:Font.DemiBold;color:bench.ink}
                    Caption{Layout.fillWidth:true;wrapMode:Text.Wrap
                        text:bench.seatTip || (bench.selectingContact?
                            (bench.contactPicks.length?"已转到下一爪。点同一台阶的绿色内侧面。":"点选初始装配上的绿色内侧面。仅核对建坯后面间距，不改变开度。"):
                            (bench.nativeMode && bench.controller.release133?"点选绿色承托面。毛坯底面随之定位，平口双爪按新高度重新预估。":"点击绿色水平面，让毛坯底面与它等高。X、Y 保持不变。"))
                        color:bench.seatTip?"#a34215":bench.muted}
                    Rectangle{
                        visible:!bench.selectingContact
                        Layout.fillWidth:true;implicitHeight:180;color:"#f3f8fa";radius:9
                        readonly property int level:Math.max(68,Math.round(45+80*bench.blank.h/Math.max(1,seatHelp.planeHeight+bench.blank.h)))
                        Rectangle{x:12;y:parent.level;width:Math.round(parent.width*.42);height:148-y;radius:3;color:"#abc0cb"}
                        Rectangle{x:21;y:34;width:Math.round(parent.width*.42)-18;height:parent.level-y;radius:3;color:"#4394e2"}
                        Rectangle{x:8;y:parent.level;width:Math.round(parent.width*.47);height:3;color:bench.teal}
                        Rectangle{x:8;y:148;width:parent.width-16;height:4;color:"#738fa1";radius:2}
                        Caption{x:Math.round(parent.width*.52);y:11;text:"顶面 Z "+bench.mm(seatHelp.planeHeight+bench.blank.h);color:bench.muted;font.pixelSize:12}
                        Caption{x:Math.round(parent.width*.52);y:Math.round(parent.level/2)+4;text:"料高 "+bench.mm(bench.blank.h)+" mm";color:"#1660a1";font.weight:Font.DemiBold}
                        Caption{x:Math.round(parent.width*.52);y:parent.level-8;text:"基准 Z "+bench.mm(seatHelp.planeHeight);font.weight:Font.DemiBold;color:bench.teal}
                        Caption{x:Math.round(parent.width*.52);y:154;text:bench.mountName+"  Z 0";font.pixelSize:12}
                    }
                    RowLayout{
                        visible:bench.selectingContact;Layout.fillWidth:true
                        Repeater{
                            model:bench.selectingContact?bench.contactCount:0
                            delegate:Rectangle{
                                required property int index
                                readonly property bool picked:index<bench.contactPicks.length
                                Layout.fillWidth:true;implicitHeight:38;radius:7
                                color:picked?"#fff0d1":index===bench.contactPicks.length?"#dcf5ef":"#f1f5f8"
                                Caption{anchors.centerIn:parent;text:parent.picked?"已选":"第 "+(parent.index+1)+" 面";color:parent.picked?"#8c5104":bench.teal}
                            }
                        }
                    }
                    Caption{
                        visible:bench.selectingContact;Layout.fillWidth:true;wrapMode:Text.Wrap;font.weight:Font.DemiBold;color:bench.teal
                        text:bench.selectingContact && bench.candidateSeat && Number.isFinite(bench.candidateSeat.contactSize)?
                            bench.contactLabel+" "+bench.mm(bench.candidateSeat.contactSize)+" mm":""
                    }
                    Caption{
                        Layout.fillWidth:true;elide:Text.ElideMiddle;font.pixelSize:13
                        text:seatHelp.hovered?bench.seatName(bench.selectingContact?bench.candidateSeat.contact:bench.candidateSeat.seat):"拖动旋转视图，滚轮放大查找台阶。"
                        color:seatHelp.hovered?bench.teal:bench.muted
                    }
                    Pill{
                        visible:bench.selectingContact && bench.contactPicks.length>0;Layout.fillWidth:true
                        text:"从第一面重选";onClicked:{bench.contactPicks=[];bench.seatTip="";bench.faceCamera(bench.contactOptions.yaw)}
                    }
                }
                JawControl{
                    id:jawPanel;objectName:"jawPanel"
                    anchors{left:parent.left;right:parent.right;top:parent.top;margins:bench.narrow?11:16}
                    editor:bench;viewport:surface
                }
                ColumnLayout{
                    id:fields
                    visible:!bench.settingJaws && !bench.selectingSeat
                    anchors.fill:parent;anchors.margins:bench.narrow ? 11 : 16
                    spacing:bench.narrow ? 6 : 13
                    ColumnLayout{
                        id:builder
                        visible:bench.designing
                        Layout.fillWidth:true;Layout.fillHeight:true
                        spacing:8
                        RowLayout{
                            Layout.fillWidth:true
                            Caption{text:"装配层";font.pixelSize:17;font.weight:Font.DemiBold;color:bench.ink}
                            Item{Layout.fillWidth:true}
                            Pill{
                                objectName:"layerImport";text:"＋ 导入 STEP";active:true;implicitHeight:30;implicitWidth:91;size:12
                                enabled:!bench.loadingFile;onClicked:bench.pickFile()
                            }
                            Pill{objectName:"clearStack";text:"清至转盘";size:12;implicitHeight:28;flatStyle:true;enabled:bench.pieces.length>0 || bench.factoryVise;onClicked:bench.clearAll()}
                        }
                        RowLayout{
                            visible:!bench.bare;Layout.fillWidth:true
                            Caption{Layout.fillWidth:true;elide:Text.ElideRight;text:(bench.nativeMode?"参考":"")+(bench.hasStock?bench.stockSize:"毛坯");color:"#225a8f";font.weight:Font.DemiBold}
                            Pill{objectName:"layer0";text:bench.hasStock?"移除毛坯":"＋ 放入毛坯";size:12;implicitHeight:27;onClicked:bench.placeStock()}
                        }
                        Caption{
                            objectName:"designStockNotice";visible:bench.nativeMode && !bench.bare
                            Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:13;color:bench.fitWarning(bench.fit)?"#a33c13":"#285a80"
                            text:bench.stockNotice
                        }
                        SeatControls{prefix:"design";visible:!bench.bare}
                        RowLayout{
                            Layout.fillWidth:true;spacing:5
                            visible:bench.nativeMode && (!!bench.contactOptions || !!bench.pose.contacts)
                            Pill{
                                objectName:"designPickContact";Layout.fillWidth:true;size:13;implicitHeight:34
                                enabled:!!bench.contactOptions && !bench.inFlight && !bench.dirtyFrame && !bench.loadingFile
                                text:bench.contactFault?"重新校验夹持面":bench.contactWidth?"重选校验面":"校验夹持面（可选）"
                                onClicked:bench.startSeat(true)
                            }
                            Pill{
                                objectName:"clearContact";visible:!!bench.pose.contacts;size:12;implicitHeight:32
                                text:"清除";onClicked:bench.change({contacts:null},false)
                            }
                        }
                        Caption{
                            objectName:"contactStatus";Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:12
                            color:bench.contactFault || bench.checkMismatch(bench.contactWidth,bench.fit)?"#98410d":bench.muted
                            visible:bench.nativeMode && !!bench.pose.contacts
                            text:bench.contactFault?"校验面已失效，保存时会清除。":bench.checkMessage(bench.frame && bench.frame.contactSize,bench.fit)
                        }
                        ListView{
                            id:rows
                            visible:count>0;Layout.fillWidth:true
                            Layout.preferredHeight:Math.min(3,count)*40
                            clip:true;boundsBehavior:Flickable.StopAtBounds
                            model:bench.pieces.length
                            currentIndex:bench.selectedPiece?count-1-bench.pieces.findIndex(p=>p.id===bench.picked):-1
                            onCurrentIndexChanged:if(currentIndex>=0 && currentIndex<count)positionViewAtIndex(currentIndex,ListView.Contain)
                            Basic.ScrollBar.vertical:Basic.ScrollBar{policy:ScrollBar.AsNeeded}
                            delegate:Item{
                                id:record
                                required property int index
                                readonly property int pos:bench.pieces.length-index-1
                                readonly property var part:bench.pieces[pos]||({})
                                readonly property bool active:part.id===bench.picked
                                height:40;width:rows.width-(rows.count>3?9:0)
                                Rectangle{
                                    anchors.fill:parent;anchors.bottomMargin:4;radius:7
                                    color:gizmo.action==="stack" && gizmo.target===record.part.id?"#baecda":record.active?"#e5f6f0":"#f5f8fa";border.color:record.active?bench.teal:bench.line
                                    Rectangle{
                                        x:6;y:6;width:24;height:24;radius:6;color:bench.paints[Math.max(record.pos,0)%bench.paints.length]
                                        Caption{anchors.centerIn:parent;text:String(record.pos+1);color:"white";font.bold:true}
                                    }
                                    Caption{x:37;height:parent.height;width:parent.width-90;text:bench.displayLabel(record.part);elide:Text.ElideMiddle;color:bench.ink;font.weight:Font.DemiBold}
                                    MouseArea{
                                        objectName:"part"+record.pos;anchors.fill:parent;anchors.rightMargin:50;cursorShape:Qt.PointingHandCursor
                                        onClicked:bench.selectPart(record.part.id)
                                    }
                                    Pill{objectName:"removePart"+record.pos;anchors.right:parent.right;anchors.verticalCenter:parent.verticalCenter;implicitWidth:50;implicitHeight:30;size:12;flatStyle:true;text:"移除";onClicked:bench.removePart(record.part.id)}
                                }
                            }
                        }
                        Repeater{
                            model:[
                                {title:bench.hasStock?bench.stockSize:"毛坯",on:false,show:false},
                                {title:bench.jaws?bench.kit.title:"",on:bench.jaws,show:bench.jaws},
                                {title:bench.factoryVise?"官方虎钳底座":"添加官方虎钳底座",on:bench.factoryVise,show:!!bench.kit},
                                {title:"C 转盘  +  校准球规",on:true,show:!bench.controller.xmReady && !bench.xm}]
                            delegate:Rectangle{
                                id:layer
                                required property var modelData
                                required property int index
                                Layout.fillWidth:true;visible:modelData.show
                                Layout.leftMargin:index===1?6:0;Layout.rightMargin:Layout.leftMargin
                                implicitHeight:34;radius:6
                                color:gizmo.action==="stack" && gizmo.target===(index===3?"table":"vise")?"#baecda":index===3?"#ebf1f5":bench.editingVise?"#e6f6f2":"#f8fafc"
                                border.color:bench.editingVise && index===2?bench.teal:bench.line
                                Rectangle{x:0;width:5;height:parent.height;radius:3;color:layer.index===1?"#b66e24":layer.index===2?"#299c89":"#577186"}
                                Caption{x:13;anchors.verticalCenter:parent.verticalCenter;width:parent.width-66;elide:Text.ElideMiddle;text:layer.modelData.title;color:bench.ink;font.weight:Font.DemiBold}
                                MouseArea{
                                    objectName:"selectLayer"+layer.index;anchors.fill:parent;anchors.rightMargin:50
                                    cursorShape:Qt.PointingHandCursor
                                    onClicked:if(layer.index===3)bench.selectPart("table");else if(bench.factoryVise)bench.selectPart("vise");else bench.swap("vise")
                                }
                                Pill{
                                    objectName:"layer"+layer.index
                                    anchors.right:parent.right;anchors.verticalCenter:parent.verticalCenter;anchors.rightMargin:4
                                    implicitHeight:26;implicitWidth:45;flatStyle:true;size:12
                                    text:layer.index===3?"固定":layer.modelData.on?"移除":"添加"
                                    enabled:layer.index!==3
                                    onClicked:bench.swap(layer.index===1 || !layer.modelData.on?"vise":"table")
                                }
                            }
                        }
                        MountChoice{
                            visible:bench.controller.xmReady || bench.xm;prefix:"mount";mount:bench.pose.mount || ""
                            Layout.fillWidth:true
                            highlighted:gizmo.action==="stack" && gizmo.target==="table"
                            enabled:!bench.loadingFile
                            onTablePicked:bench.selectPart("table")
                            onChosen:function(value){bench.chooseMount(value)}
                        }
                        ColumnLayout{
                            visible:!!bench.selectedPiece
                            Layout.fillWidth:true;spacing:7
                            RowLayout{
                                Caption{text:"放在";font.weight:Font.DemiBold;color:bench.ink}
                                Basic.ComboBox{
                                    id:onto;objectName:"supportLayer";Layout.fillWidth:true;Layout.minimumWidth:80;implicitHeight:32
                                    font.pixelSize:12;textRole:"title"
                                    model:bench.selectedPiece?bench.supports(bench.picked):[]
                                    currentIndex:bench.selectedPiece?model.findIndex(p=>p.id===bench.selectedPiece.on):-1
                                    onActivated:function(i){bench.restOn(bench.picked,model[i].id)}
                                }
                                Pill{objectName:"duplicate";text:"复制";size:12;implicitHeight:32;onClicked:bench.duplicatePart()}
                            }
                            Caption{Layout.fillWidth:true;wrapMode:Text.Wrap;color:bench.ink;text:"拖零件平移，拖蓝色 Z 升降。拖紫环旋转，拖「叠放」到另一件上。";font.pixelSize:12}
                            RowLayout{
                                Layout.fillWidth:true;spacing:3
                                Caption{text:"旋转轴";font.pixelSize:12}
                                Repeater{
                                    model:["X","Y","Z"]
                                    delegate:Pill{
                                        required property string modelData
                                        objectName:"rotate"+modelData
                                        text:modelData;size:12;implicitWidth:29;implicitHeight:29
                                        active:gizmo.spinAxis==="r"+modelData.toLowerCase()
                                        onClicked:gizmo.spinAxis="r"+modelData.toLowerCase()
                                    }
                                }
                                Item{Layout.fillWidth:true}
                                Pill{objectName:"fine";text:bench.details?"收起":"精调";implicitHeight:29;size:12;active:bench.details;onClicked:bench.details=!bench.details}
                            }
                            Caption{
                                Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:12
                                text:bench.selectedPiece?"X  "+bench.selectedPiece.x+"    Y  "+bench.selectedPiece.y+"    Z  "+bench.selectedPiece.z+" mm     "+bench.selectedPiece[gizmo.spinAxis]+"°":""
                            }
                            GridLayout{
                                Layout.fillWidth:true;visible:bench.details;columns:3;columnSpacing:5;rowSpacing:4
                                Repeater{
                                    model:["x","y","z","rx","ry","rz"]
                                    delegate:ColumnLayout{
                                        id:manual;required property string modelData
                                        Layout.fillWidth:true;spacing:2
                                        Caption{text:manual.modelData.toUpperCase()+(manual.modelData.length===1?"  mm":"  °");font.pixelSize:11}
                                        NumberBox{
                                            objectName:"partField"+manual.modelData
                                            Layout.fillWidth:true;implicitWidth:51
                                            value:bench.selectedPiece?bench.selectedPiece[manual.modelData]:0
                                            onPicked:function(n){let p={};p[manual.modelData]=n;bench.patchPart(bench.picked,p,false)}
                                        }
                                    }
                                }
                            }
                            RowLayout{
                                Layout.fillWidth:true;visible:bench.details
                                Pill{objectName:"origin";text:"保留 STEP 原点";active:!!bench.selectedPiece && !!bench.selectedPiece.origin;size:12;implicitHeight:29
                                    onClicked:bench.patchPart(bench.picked,{origin:!bench.selectedPiece.origin,x:0,y:0,z:0},false)}
                                Pill{objectName:"resetPiece";Layout.fillWidth:true;text:"复位";size:12;implicitHeight:29
                                    onClicked:bench.patchPart(bench.picked,{origin:false,x:0,y:0,z:0,rx:0,ry:0,rz:0,normal:"+Z"},false)}
                            }
                        }
                        RowLayout{
                            visible:bench.editingVise
                            Layout.fillWidth:true
                            Caption{text:"选择钳口";font.weight:Font.DemiBold;color:bench.ink}
                            Item{Layout.fillWidth:true}
                            Caption{font.pixelSize:12;text:bench.jaws?(bench.kit.round?"直径 ":"跨度 ")+bench.kit.min+" – "+bench.kit.max+" mm":""}
                        }
                        GridLayout{
                            visible:bench.editingVise
                            Layout.fillWidth:true;columns:2;rowSpacing:5;columnSpacing:5
                            Repeater{
                                model:bench.controller.cards.slice(0,6)
                                delegate:Pill{
                                    required property var modelData
                                    required property int index
                                    objectName:"jaw"+index
                                    Layout.fillWidth:true;implicitWidth:100;implicitHeight:32;size:13
                                    text:index===5?"H35 · 示例":modelData.title
                                    active:modelData.id===bench.kind
                                    onClicked:bench.swap(modelData.id)
                                }
                            }
                        }
                        Caption{
                            visible:bench.editingVise && bench.kind==="case35";Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:12;color:"#994f18"
                            text:"示例软爪，端部收窄一半，夹持面加高至 35 mm。"
                        }
                        RowLayout{
                            visible:bench.hasStock && (!bench.selectedPiece || !!bench.pose.seat);Layout.fillWidth:true
                            Repeater{
                                model:3
                                delegate:ColumnLayout{
                                    id:sizeField
                                    required property int index
                                    Layout.fillWidth:true;visible:index!==1 || !bench.blank.round;spacing:3
                                    Caption{text:[bench.blank.round?"直径":"宽 X","深 Y","高 Z"][sizeField.index]+"  mm";font.pixelSize:12}
                                    NumberBox{
                                        objectName:"size"+sizeField.index
                                        Layout.fillWidth:true;implicitWidth:57
                                        value:[bench.blank.w,bench.blank.d,bench.blank.h][sizeField.index]
                                        onPicked:function(n){let f={};f[["w","d","h"][sizeField.index]]=n;bench.editStock(f,false)}
                                    }
                                }
                            }
                        }
                        Caption{
                            Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:12
                            text:bench.selectedInfo?"元件底面 "+bench.selectedInfo.bottom.toFixed(1)+" mm     ·     顶面 "+bench.selectedInfo.top.toFixed(1)+" mm":bench.kind==="table"?(bench.xm?(bench.bare?"点选圆盘面或硬轨面可换基准，再拖入 STEP。":"以"+bench.mountName+"为安装基准。"):"可拖入多个 STEP 文件，或添加官方虎钳底座。"):bench.kind==="vise"?"选中官方虎钳底座后可配置钳口。":!bench.nativeMode && bench.jaws && bench.frame && !bench.invalid?"单侧行程  "+bench.frame.travel.toFixed(2)+" mm":"可在装配定位里调整基准和毛坯。"
                        }
                        Item{Layout.fillHeight:true;implicitHeight:1}
                        Pill{
                            objectName:"goPosition";Layout.fillWidth:true;solid:true;text:"装配定位  →";enabled:!bench.bare && !bench.invalid
                            onClicked:{bench.startStock();bench.controller.go(1)}
                        }
                    }

                    MountChoice{
                        visible:(bench.controller.xmReady || bench.xm) && !bench.designing && !bench.placing
                        prefix:"position";mount:bench.pose.mount || ""
                        Layout.fillWidth:true
                        enabled:!bench.loadingFile
                        onChosen:function(value){bench.chooseMount(value)}
                    }
                    RowLayout {
                        visible:!bench.designing && !bench.placing
                        Layout.fillWidth:true
                        spacing:3
                        Repeater {
                            model:["旋转","移动","翻面","基准"]
                            delegate:Pill{
                                required property int index
                                required property string modelData
                                objectName:"mode"+index
                                text:modelData;active:bench.mode===index
                                flatStyle:!active
                                Layout.fillWidth:true
                                implicitWidth:45
                                onClicked:bench.mode=index
                            }
                        }
                    }
                    Rule{visible:!bench.designing && !bench.placing}
                    ColumnLayout {
                        id:stockTools
                        visible:bench.placing
                        Layout.fillWidth:true;Layout.fillHeight:true
                        spacing:bench.narrow?6:9
                        RowLayout{
                            Layout.fillWidth:true
                            Caption{text:bench.nativeMode?"参考毛坯":"摆放毛坯";font.pixelSize:17;font.weight:Font.DemiBold;color:bench.ink}
                            Item{Layout.fillWidth:true}
                            Pill{objectName:"cube";enabled:!bench.jaws || !bench.kit.round;text:"方坯";active:!bench.blank.round;implicitHeight:32;onClicked:bench.editStock({round:false},false)}
                            Pill{objectName:"round";enabled:!bench.jaws || bench.kit.round;text:"圆坯";active:bench.blank.round;implicitHeight:32;onClicked:bench.editStock({round:true},false)}
                        }
                        Caption{
                            objectName:"positionStockNotice";text:bench.nativeMode?bench.stockNotice:"拖动蓝色毛坯，G54 跟随顶面中心。"
                            color:bench.fitWarning(bench.fit)?"#a33c13":bench.muted
                            font.pixelSize:13;wrapMode:Text.Wrap;Layout.fillWidth:true
                        }
                        RowLayout {
                            Layout.fillWidth:true;spacing:7
                            Repeater{
                                model:3
                                delegate:ColumnLayout{
                                    required property int index
                                    id:measure
                                    Layout.fillWidth:true
                                    visible:index!==1 || !bench.blank.round
                                    spacing:4
                                    readonly property string dim:["w","d","h"][index]
                                    Caption{text:[bench.blank.round?"直径":"宽 X","深 Y","高 Z"][measure.index];font.pixelSize:12}
                                    NumberBox{
                                        objectName:"blank"+measure.index
                                        Layout.fillWidth:true
                                        value:bench.blank[measure.dim]
                                        onPicked:function(n){let patch={};patch[measure.dim]=n;bench.editStock(patch,false)}
                                    }
                                }
                            }
                            Caption{text:"mm";Layout.alignment:Qt.AlignBottom;Layout.bottomMargin:9}
                        }
                        SeatControls{prefix:"stock"}
                        Item{Layout.fillHeight:true}
                        Rule{}
                        RowLayout{
                            Layout.fillWidth:true
                            Caption{text:bench.nativeMode?"毛坯偏移  ·  mm":"偏移量  ·  mm";color:bench.ink;font.weight:Font.DemiBold}
                            Item{Layout.fillWidth:true}
                            Pill{objectName:"magnet";text:bench.magnet?"吸附  开":"吸附  关";active:bench.magnet;size:12;implicitHeight:27;onClicked:bench.magnet=!bench.magnet}
                        }
                        RowLayout{
                            Layout.fillWidth:true;spacing:9
                            Caption{text:"X";font.bold:true;color:bench.axesColor[0]}
                            NumberBox{objectName:"stockX";Layout.fillWidth:true;value:bench.ox;onPicked:function(n){bench.moveStock(n,bench.oy,false)}}
                            Caption{text:"Y";font.bold:true;color:bench.axesColor[1]}
                            NumberBox{objectName:"stockY";Layout.fillWidth:true;value:bench.oy;onPicked:function(n){bench.moveStock(bench.ox,n,false)}}
                        }
                        RowLayout{
                            Layout.fillWidth:true;spacing:6
                            Pill{text:"原厂居中";objectName:"stockMode0";active:bench.blank.mode==="center";Layout.fillWidth:true;onClicked:bench.locateStock(0,false)}
                            Pill{text:"对齐夹具基准";objectName:"stockMode1";active:bench.blank.mode==="fixture";Layout.fillWidth:true;onClicked:bench.locateStock(1,false)}
                        }
                        Item{Layout.fillHeight:true}
                        Rectangle{
                            Layout.fillWidth:true;implicitHeight:58;radius:8;color:bench.over?"#fff0e8":"#eaf3ff"
                            Column{
                                anchors.verticalCenter:parent.verticalCenter;x:11;width:parent.width-22;spacing:3
                                Caption{text:bench.nativeMode?"毛坯偏移    ·    相对原厂中心 (mm)":"仿真 G54    ·    A 0°  /  C 0°";font.pixelSize:12}
                                Caption{
                                    objectName:"liveWcs";width:parent.width;wrapMode:Text.Wrap
                                    font.pixelSize:width<240?12:15;font.weight:Font.DemiBold;color:bench.over?"#b03d16":"#155497"
                                    text:bench.over?"中心超出台面或坐标范围":bench.stockWcs
                                }
                            }
                        }
                        Caption{
                            Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:12
                            text:bench.nativeMode?"只移动毛坯，仿真 G54 XY 不跟随。":bench.blank.mode==="manual"?"偏心不改变钳口中心，请核对夹持面和刀路。":"重启后请在 Hub 按相同尺寸建坯。"
                            color:bench.nativeMode || bench.blank.mode==="manual"?"#995319":bench.muted
                        }
                    }
                    ColumnLayout {
                        visible:!bench.designing && bench.mode===0
                        spacing:bench.narrow?6:12
                        Layout.fillHeight:true;Layout.fillWidth:true
                        Caption{
                            visible:!bench.narrow; text:"绕 Z 轴旋转夹具";font.pixelSize:17;font.weight:Font.DemiBold;color:bench.ink
                            Layout.alignment:Qt.AlignHCenter
                        }
                        Item {
                            Layout.fillWidth:true
                            Layout.fillHeight:true
                            Layout.minimumHeight:bench.narrow ? 108 : 146
                            Layout.preferredHeight:bench.narrow?111:176
                            Rectangle{
                                id:dial
                                anchors.centerIn:parent
                                width:Math.min(222,parent.width-30,parent.height-14);height:width;radius:width/2
                                color:"#f5faf9";border.width:2;border.color:"#d3e4e1"
                                Repeater{
                                    model:48
                                    delegate:Item{
                                        required property int index
                                        anchors.centerIn:parent
                                        rotation:index*7.5
                                        Rectangle{
                                            width:index%12===0?3:1.5;height:index%12===0?13:index%3===0?9:5
                                            x:-width/2;y:-dial.width/2+5
                                            color:index%12===0?"#62918b":"#b5c9c8"
                                            radius:1
                                        }
                                    }
                                }
                                Item{
                                    anchors.centerIn:parent
                                    rotation:-bench.pose.rotation
                                    Rectangle{ x:-2;y:-dial.width/2+4;width:4;height:dial.width*.18;color:bench.teal;radius:2 }
                                    Rectangle{
                                        x:-10;y:-dial.width/2-10;width:20;height:20;radius:10
                                        color:bench.teal;border.width:3;border.color:"#fff"
                                    }
                                }
                                Column{
                                    anchors.centerIn:parent
                                    Caption{
                                        anchors.horizontalCenter:parent.horizontalCenter
                                        text:bench.signText(bench.pose.rotation)+"°";font.pixelSize:dial.width>155?30:22;font.bold:true;color:bench.teal
                                    }
                                    Caption{
                                        anchors.horizontalCenter:parent.horizontalCenter
                                        visible:dial.width>85
                                        text:bench.narrow?"绕 Z 轴":"拖动圆环";font.pixelSize:12
                                    }
                                }
                                MouseArea {
                                    objectName:"angleDial"
                                    anchors.fill:parent;anchors.margins:-8
                                    cursorShape:pressed?Qt.ClosedHandCursor:Qt.PointingHandCursor
                                    preventStealing:true
                                    function pick(m) {
                                        const x=m.x-width/2,y=m.y-height/2
                                        if(Math.sqrt(x*x+y*y)<dial.width*.27)return
                                        bench.spin(Math.round(Math.atan2(-x,-y)*180/Math.PI),true)
                                    }
                                    onPressed:function(m){bench.snapshot();pick(m)}
                                    onPositionChanged:function(m){if(pressed)pick(m)}
                                    onReleased:bench.schedule(false)
                                }
                            }
                        }
                        RowLayout{
                            Layout.fillWidth:true;spacing:6
                            Pill{objectName:"plus90";text:"左转 90°";size:14;Layout.fillWidth:true;onClicked:bench.spin(bench.pose.rotation+90,false);Accessible.name:"逆时针转 90 度"}
                            Pill{objectName:"zeroAngle";text:"归零";Layout.fillWidth:true;onClicked:bench.spin(0,false)}
                            Pill{objectName:"minus90";text:"右转 90°";size:14;Layout.fillWidth:true;onClicked:bench.spin(bench.pose.rotation-90,false);Accessible.name:"顺时针转 90 度"}
                        }
                        RowLayout {
                            Layout.fillWidth:true
                            Caption{text:"精确角度"}
                            Item{ Layout.fillWidth:true }
                            Pill{ text:"−";size:18;implicitWidth:34; onClicked:bench.spin(bench.pose.rotation-1,false) }
                            NumberBox{
                                objectName:"angle"
                                value:bench.pose.rotation
                                Accessible.name:"角度"
                                onPicked:function(n){bench.change({rotation:n})}
                            }
                            Caption{text:"°";font.pixelSize:18;color:bench.ink}
                            Pill{ text:"+";size:18;implicitWidth:34;onClicked:bench.spin(bench.pose.rotation+1,false)}
                        }
                    }
                    ColumnLayout {
                        visible:!bench.designing && bench.mode===1
                        Layout.fillWidth:true;Layout.fillHeight:true
                        spacing:bench.narrow?6:11
                        Caption{text:"沿台面坐标轴移动";font.pixelSize:17;font.weight:Font.DemiBold;color:bench.ink}
                        Caption{text:"拖动图中的彩色圆点，或按步长微调。";font.pixelSize:12;wrapMode:Text.Wrap;Layout.fillWidth:true}
                        RowLayout{
                            Layout.fillWidth:true;spacing:6
                            Caption{text:"步长"}
                            Repeater{
                                model:[0.1,1,5]
                                delegate:Pill{
                                    required property real modelData
                                    required property int index
                                    objectName:"step"+index
                                    text:String(modelData);active:bench.step===modelData
                                    implicitWidth:36;implicitHeight:32;Layout.fillWidth:true
                                    onClicked:bench.step=modelData
                                }
                            }
                            Caption{text:"mm"}
                        }
                        Item{Layout.fillHeight:true}
                        Repeater{
                            model:3
                            delegate:RowLayout{
                                id:offset
                                required property int index
                                readonly property real value:[bench.pose.dx,bench.pose.dy,bench.pose.dz][index]
                                spacing:7
                                Layout.fillWidth:true
                                Rectangle{
                                    width:26;height:26;radius:13;color:bench.axesColor[offset.index]
                                    Caption{anchors.centerIn:parent;text:"XYZ"[offset.index];font.bold:true;color:"white"}
                                }
                                Caption{text:["左右","前后","高度"][offset.index];visible:tools.width>275}
                                Item{ Layout.fillWidth:true }
                                Pill{
                                    objectName:"subtract"+offset.index
                                    text:"−";size:18;implicitWidth:34
                                    onClicked:bench.moveAxis(offset.index,offset.value-bench.step,false)
                                }
                                NumberBox{
                                    objectName:["dx","dy","dz"][offset.index]
                                    Accessible.name:"XYZ"[offset.index]+" 偏移 mm"
                                    value:offset.value
                                    onPicked:function(n){bench.moveAxis(offset.index,n,false)}
                                }
                                Pill{
                                    objectName:"add"+offset.index
                                    text:"+";size:18;implicitWidth:34
                                    onClicked:bench.moveAxis(offset.index,offset.value+bench.step,false)
                                }
                            }
                        }
                        Item{Layout.fillHeight:true}
                        RowLayout{
                            Layout.fillWidth:true
                            Pill{objectName:"center";text:"水平归中";Layout.fillWidth:true;onClicked:bench.change({dx:0,dy:0})}
                            Pill{objectName:"ground";text:bench.xm?"落到"+bench.mountName:"落到台面";Layout.fillWidth:true;onClicked:bench.moveAxis(2,bench.pose.dz-bench.clearance,false)}
                        }
                    }
                    ColumnLayout {
                        visible:!bench.designing && bench.mode===2
                        Layout.fillWidth:true;Layout.fillHeight:true
                        spacing:9
                        Caption{text:"选择夹具朝上的一面";font.pixelSize:17;font.weight:Font.DemiBold;color:bench.ink}
                        Caption{text:bench.kind==="step"?"选好朝向后，底面自动对齐转盘。":"正放对齐安装中心，其余按底面居中。";font.pixelSize:12;wrapMode:Text.Wrap;Layout.fillWidth:true}
                        GridLayout{
                            columns:2;rowSpacing:6;columnSpacing:7
                            Layout.fillWidth:true;Layout.fillHeight:true
                            Repeater {
                                model:6
                                delegate:Rectangle {
                                    id:preview
                                    required property int index
                                    readonly property string code:["+Z","-Z","+X","-X","+Y","-Y"][index]
                                    readonly property bool chosen:bench.pose.normal===code
                                    Layout.fillWidth:true;Layout.fillHeight:true
                                    Layout.minimumHeight:78
                                    Layout.preferredHeight:95
                                    color:"white";radius:8
                                    border.color:chosen?bench.teal:bench.line;border.width:chosen?2:1
                                    Image {
                                        source:bench.faces.length===6 ? bench.faces[preview.index] : ""
                                        anchors{top:parent.top;bottom:faceName.top;left:parent.left;right:parent.right;margins:4}
                                        fillMode:Image.PreserveAspectFit;cache:false
                                    }
                                    Caption {
                                        id:faceName
                                        anchors{horizontalCenter:parent.horizontalCenter;bottom:parent.bottom;bottomMargin:5}
                                        text:["正放","倒置","右侧","左侧","后侧","前侧"][preview.index]+"  "+preview.code
                                        color:preview.chosen?bench.teal:bench.muted
                                        font.weight:preview.chosen?Font.Bold:Font.Normal
                                    }
                                    MouseArea {
                                        objectName:"face"+preview.index
                                        anchors.fill:parent;cursorShape:Qt.PointingHandCursor
                                        onClicked:bench.chooseFace(preview.index)
                                    }
                                }
                            }
                        }
                    }


                    ColumnLayout {
                        visible:!bench.designing && bench.mode===3
                        Layout.fillWidth:true; Layout.fillHeight:true;spacing:bench.narrow?6:9
                        Caption{text:"用哪个点对齐转盘？";font.pixelSize:17;font.weight:Font.DemiBold;color:bench.ink}
                        Repeater {
                            model:[bench.kind==="step"?"模型原点":"安装中心","底面中心","指定基准点"]
                            delegate:Rectangle{
                                id:anchor
                                required property int index
                                required property string modelData
                                readonly property bool chosen:bench.customEditor?index===2:bench.align===["mount","auto","user"][index]
                                Layout.fillWidth:true
                                implicitHeight:bench.narrow?50:60
                                color:chosen?"#eef9f5":"white";radius:8;border.color:chosen?"#61bda9":bench.line
                                RowLayout{
                                    anchors.fill:parent;anchors.margins:10;spacing:11
                                    Rectangle{
                                        width:16;height:16;radius:8
                                        color:"white";border.width:anchor.chosen?5:1;border.color:anchor.chosen?bench.teal:"#bacad0"
                                    }
                                    ColumnLayout{
                                        Layout.fillWidth:true
                                        spacing:3
                                        Caption{text:anchor.modelData;font.weight:Font.DemiBold;color:bench.ink;font.pixelSize:14}
                                        Caption{
                                            text:[bench.kind==="step"?"正放，使用原始 STEP 的零点":"正放，按虎钳安装孔对齐","按当前朝向的外形范围居中","输入原始 STEP 中的点坐标"][anchor.index]
                                            font.pixelSize:12
                                        }
                                    }
                                }
                                MouseArea{
                                    objectName:"base"+anchor.index
                                    anchors.fill:parent;cursorShape:Qt.PointingHandCursor
                                    onClicked:{
                                        bench.customEditor=anchor.index===2
                                        if(anchor.index===0)bench.change({normal:"+Z",datum:bench.kind==="step"?[0,0,0]:[0,0,-21]})
                                        else if(anchor.index===1)bench.change({datum:null})
                                        else if(bench.frame)bench.change({datum:bench.frame.datum.map(function(n){return Math.round(n*1000)/1000})})
                                    }
                                }
                            }
                        }
                        RowLayout{
                            Layout.fillWidth:true
                            Repeater{
                                model:3
                                delegate:ColumnLayout{
                                    id:dim
                                    required property int index
                                    Layout.fillWidth:true
                                    Caption{text:"XYZ"[dim.index]+"  mm";color:bench.axesColor[dim.index];font.weight:Font.DemiBold}
                                    NumberBox{
                                        objectName:["sx","sy","sz"][dim.index]
                                        readOnly:!bench.customEditor && bench.align!=="user"
                                        color:readOnly?bench.muted:bench.ink
                                        Layout.fillWidth:true
                                        value:bench.pose.datum?bench.pose.datum[dim.index]:bench.frame?bench.frame.datum[dim.index]:0
                                        onPicked:function(n){
                                            let d=bench.pose.datum.slice();d[dim.index]=n;bench.change({datum:d})
                                        }
                                    }
                                }
                            }
                        }
                        Item{Layout.fillHeight:true}
                    }
                    Rule{visible:!bench.designing && !bench.placing}
                    RowLayout{
                        visible:!bench.designing && !bench.placing
                        Layout.fillWidth:true
                        Caption{
                            text:Math.abs(bench.clearance)<.001?"底面与"+bench.planeName+"等高":
                                (bench.clearance<0?"低于":"高出")+bench.planeName+" "+Math.abs(bench.clearance).toFixed(2)+" mm"
                            color:Math.abs(bench.clearance)<.001?bench.teal:"#9c4818"
                            font.weight:Font.DemiBold
                            wrapMode:Text.Wrap
                            Layout.fillWidth:true
                        }
                        Pill{objectName:"copy";size:13;text:"复制配置";implicitHeight:32;onClicked:bench.copy()}
                    }
                }
                  }
                }
            }
        }
        Rectangle {
            id:feedback
            Layout.fillWidth:true
            implicitHeight:Math.max(42,feedbackText.implicitHeight+20)
            readonly property bool warning:!!bench.mountIssue || bench.contactFault || bench.seatFault || bench.over || bench.notSolid || bench.controller.phase==="error" || bench.hit || bench.issue!=="" || bench.clearance<-.001 ||
                (!bench.designing && !bench.placing && bench.fitWarning(bench.fit))
            color:warning?"#fff1e9":"#f4f8f9";radius:9
            RowLayout {
                id:feedbackText
                anchors.verticalCenter: parent.verticalCenter
                x:14;width:parent.width-28;spacing:8
                Rectangle {width:8;height:8;radius:4;color:feedback.warning?"#da6624":"#168878"}
                Caption{
                    Layout.fillWidth:true
                    wrapMode:Text.Wrap
                    font.pixelSize:13
                    color:feedback.warning?"#9e3d12":bench.muted
                    text:bench.issue || (bench.selectingSeat?"选面时暂时隐藏毛坯，按 Esc 取消。":bench.contactFault?"侧面校验已失效，可重选或直接保存。":bench.seatFault?bench.seatProblem:bench.over?"毛坯中心越界，请调整位置或选择原厂居中。":bench.notSolid?"模型有开放边，仅供预览。请导入封闭实体。":
                        bench.hit?"夹具与固定球规相交，请移动或旋转夹具。":
                        bench.mountIssue?bench.mountIssue:
                        bench.xm && bench.bare?"绿色为安装面。点击另一平面可切换。":
                        Math.abs(bench.clearance)>.001?"底面未贴合，请在「移动」中选择「落到"+bench.planeName+"」。":
                        bench.nativeMode && bench.settingJaws?"按初始装配分组，拖动可旋转视图。":
                        bench.designing?(bench.nativeMode?(bench.exploded?"分解只改变视图。":"保存后可在「夹具方案」查看同步结果。"):"分解只改变视图。保存方案后可在「夹具方案」里切换。"):
                        bench.nativeMode && bench.placing && bench.stock3d?"拖动蓝色毛坯调整位置，拖动空白处旋转视图。":
                        bench.nativeMode && !bench.placing && !bench.bare?bench.stockNotice:
                        bench.placing?(bench.blank.mode==="fixture"?"已对齐夹具基准。按住 Alt 拖动可临时关闭吸附。":"白菱形为夹具基准，十字线交点为原厂中心。"):"校准球规固定在 C 转盘上。")
                }
                Pill{
                    visible:!bench.settingJaws && !bench.selectingSeat && (bench.hit || !!bench.mountIssue || bench.clearance<-.001)
                    text:"撤销";enabled:bench.history.length>0;onClicked:bench.undo();implicitHeight:29;size:13
                }
                Caption{
                    visible:bench.width>=740 && !bench.designing && !bench.selectingSeat && !(bench.nativeMode && bench.settingJaws)
                    text:bench.placing?bench.stockSize:"X  "+bench.signText(bench.pose.dx)+"      Y  "+bench.signText(bench.pose.dy)+"      Z  "+bench.signText(bench.pose.dz)+"   mm     |     "+bench.pose.normal+" 朝上     "+bench.signText(bench.pose.rotation)+"°"
                    color:bench.ink;font.weight:Font.Medium
                }
            }
        }
    }
}
