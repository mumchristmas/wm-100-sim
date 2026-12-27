import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts

Rectangle {
    id:root
    implicitWidth:960;implicitHeight:720
    color:"#f4f7f9"
    readonly property var bridge: typeof xrizoBridge === "undefined" ? null : xrizoBridge
    readonly property color ink:"#152f40"
    readonly property color muted:"#567080"
    readonly property color teal:"#067669"
    readonly property color line:"#d7e3e8"
    readonly property int inset:width<470?10:width<800?16:24
    property string pluginVersion:""
    readonly property string collisionStatus:nativeMode?"仅供离线仿真":"夹具碰撞检测仍需实测验证"
    property string legacyBadge:""
    readonly property string demoWarning:(legacyBadge?legacyBadge+" · ":"")+collisionStatus+"。即使仿真未报警，也可能发生碰撞。请勿据此进行实际加工。"
    property int tab:0
    property string phase:"starting"
    property string detail:"正在核对 Hub 和夹具…"
    property string problem:""
    property bool backed:false
    property bool nativeMode:false
    property bool nativeReady:false
    property bool release133:false
    property bool xmReady:false
    function machineTitle(p) {
        if(p && p.config && p.config.mount) return p.config.mount==="xm-disc"?"XM-100 · 圆盘面":"XM-100 · 硬轨面"
        return "WM-100"
    }
    readonly property bool canUse:nativeMode?nativeReady:backed
    property var nativeResult:null
    property var exportPlan:null
    property string exporting:""
    property string syncNote:""
    property string pendingPose:""
    function showSync(m){
        if(!nativeMode || !m.sync)return
        syncNote=""
        if(m.sync.synced){
            const target=m.saved && m.saved.config.mount?"XM-100":"WM-100"
            syncNote="已写入 Hub 夹具库。请在「机床仿真」选 "+target+"，再点「更换夹具」选择「"+m.sync.name+"」。"
            const projected=m.sync.fit
            const gap=projected?(work.fitWarning(projected)?work.fitNotice(projected,(m.saved && m.saved.config && m.saved.config.layers) || []).split("\n").pop():""):m.sync.gapHint
            const note=[work.checkMismatch(m.sync.contactSize,projected)?contactMessage(m.sync):"",m.sync.review,gap].filter(Boolean).join(" ")
            if(note)problem=syncNote+"\n"+note
        }else{
            const prev=m.sync.state && m.sync.state.status==="older"
            problem=(prev?"已存本机，Hub 仍是上一版。":"已存本机，未同步。")+(m.sync.message||"请核对方案。")
        }
    }
    function contactMessage(data){
        if(!data || !Number.isFinite(data.contactSize))return ""
        return work.checkMessage(data.contactSize,data.fit)
    }
    function hubState(p){return nativeMode && p && p.hub ? p.hub.status : "local"}
    property bool mounted:false
    property bool restartRequired:false
    property bool restarting:false
    property string restartError:""
    function restartHub(){
        if(nativeMode || waiting || blocked || !restartRequired || !bridge)return
        restarting=true;restartError="";attempts=0
        send("fixture.restart",{active:active,confirmed:true})
    }
    readonly property string useLabel:restartRequired?"待重启":"使用中"
    readonly property bool waiting:restarting || phase==="starting" || phase==="busy"
    property string active:""
    property string planKey:""
    property string planSignature:""
    property var cards:[]
    property var assets:[]
    property var plans:[]
    readonly property var named:plans.filter(p=>!p.template)
    readonly property var presets:plans.filter(p=>!!p.template)
    property bool expanded:false
    property var editing:null
    property var candidate:null
    property string outputPath:""
    property string recent:""
    property bool writing:false
    property string fromPreset:""
    property bool createdPreset:false
    property string action:""
    property var pendingRecord:null
    function openLibrary(){if(!blocked){refresh();library.open()}}
    function manage(op,row) {
        if(blocked)return
        if(op==="deletePlan" && (isLive(row) || row.id===planKey)){
            problem="该方案正在使用，请先切换到其他方案或恢复原厂。";return
        }
        problem=""
        pendingRecord=JSON.parse(JSON.stringify(row))
        action=op
        if(library.opened)library.close()
        const renaming=op==="renameAsset" || op==="renamePlan"
        if(renaming)renameEdit.text=row.label
        recordDialog.open()
        if(renaming){renameEdit.forceActiveFocus();renameEdit.selectAll()}
    }
    function submitRecord(){
        if(writing || !pendingRecord)return
        const p=pendingRecord
        if(recordDialog.rename && !renameEdit.text.trim())return
        writing=true;syncNote=""
        recordDialog.close()
        send("placement."+action,{id:recordDialog.plan?p.id:p.key,confirmed:true,priorLabel:p.label,
            signature:p.signature,revision:p.revision,label:renameEdit.text.trim()})
    }
    property int skipped:0
    property int attempts:0
    readonly property bool factory:backed && !mounted && active==="factory"
    readonly property var live:plans.find(p=>isLive(p)) || null
    readonly property string now:waiting?"正在核对…":nativeMode?(nativeReady?(pluginVersion?"v"+pluginVersion:"就绪"):"仅预览"):!backed?"需检查":factory?"原厂方案":live?live.label:active==="h35"?"H35 示例":planKey?"已挂载的旧版本":"历史装配"
    readonly property bool blocked:work.loadingFile || writing || restarting
    function isLive(p){return mounted && ((planKey===p.id && planSignature===p.signature)||(!planKey && !!p.assembly && active===p.assembly))}
    function card(key){return cards.find(c=>c.id===key)||null}
    function photo(p){
        if(typeof p.thumb==="string" && /^data:image\/png;base64,iVBORw0KGgo[A-Za-z0-9+/]*={0,2}$/.test(p.thumb)) return p.thumb
        const c=card(p.model==="h35"?"case35":p.model==="thin"?"small":p.model)
        return c?c.image:""
    }
    function dimensions(p){
        const b=p.config.blank
        if(!b || b.included===false)return "尚未放置毛坯"
        return (nativeMode?"参考毛坯  ":"")+(b.round?"Ø"+b.w:b.w+" × "+b.d)+" × "+b.h+" mm"
    }
    function location(p){
        const b=p.config.blank
        if (!b || b.included===false) return "请先定位"
        if (b.mode==="fixture")return "随夹具  ·  X "+p.config.dx+"   Y "+p.config.dy
        if (b.mode==="manual")return "毛坯  ·  X "+b.x+"   Y "+b.y
        return "原厂中心"
    }
    function send(name,data){if(bridge)bridge.invokeCommand(name,JSON.stringify(data||{}))}
    function refresh(){send("placement.catalog")}
    function fixtureCommand(action){
        if(action!=="status"){phase="busy";attempts=0;problem="";detail=nativeMode?"正在核对 Hub 组件…":"正在校验备份与装配…"}
        send("fixture."+action)
    }
    function scrollStart(){page.contentItem.contentY=0}
    function go(i){
        if(blocked)return
        if(i===1 && tab===0 && !work.ready && (live || named.length)) work.openPlan(live || named[0])
        if(i===2 && !work.ready){createFrom({id:"table",title:""});return}
        tab=i
        if(i===0)refresh()
        if(i===1 || i===2)work.open()
        Qt.callLater(scrollStart)
    }
    function edit(entry,which){
        if(blocked)return
        problem="";syncNote=""
        work.openPlan(JSON.parse(JSON.stringify(entry)))
        tab=which
        Qt.callLater(scrollStart)
    }
    function design(key){
        if(blocked)return
        editing=null;problem="";tab=2
        work.selectKit(key, null, xmReady && work.xm?"xm-rails":"")
        Qt.callLater(scrollStart)
    }
    // Review older snapshots without modifying their saved label, config or signature.
    property var cardCache:({})
    property var reviewing:null
    readonly property int cardRevision: nativeMode?(release133?4:5):2
    function cacheKey(p){return cardRevision+"/"+p.id+"/"+p.signature}
    function needsReview(p) {
        return p && !p.legacy && !p.template && !p.demo && p.cardRevision!==cardRevision
                && (!!p.thumb || (!!p.config.blank && !!p.config.layers))
    }
    function withReview(p) {
        const review=cardCache[cacheKey(p)]
        return review && p.cardRevision!==cardRevision ? Object.assign({},p,review) : p
    }
    function checkNext(){
        if(reviewing || !bridge || waiting || blocked || tab!==0 || large.visible)return
        const p=named.find(q=>needsReview(q))
        if(!p)return
        reviewing=p
        send("placement.review",{model:p.model,key:p.key,config:p.config})
    }
    Timer{
        id:reviewPoll; interval:85
        onTriggered:if(root.reviewing)root.send("placement.review",{poll:true})
    }
    Timer{
        interval:160;repeat:true
        running:!!root.bridge && !root.reviewing && root.tab===0 && root.named.some(p=>root.needsReview(p))
        onTriggered:root.checkNext()
    }
    function receiveReview(m){
        if(!reviewing)return
        if(m.busy){reviewPoll.restart();return}
        const p=reviewing
        const r=m.review || {cardRevision:root.cardRevision,needsEdit:true,reason:"检查失败",issue:m.error || "请检查本机元件库"}
        cardCache[cacheKey(p)]=r
        if(large.visible && large.item && cacheKey(large.item)===cacheKey(p)){large.item=withReview(p);large.request()}
        reviewing=null
        plans=plans.map(q=>cacheKey(q)===cacheKey(p)?withReview(q):q)
        Qt.callLater(checkNext)
    }
    function needsWork(p){
        return !!p.needsEdit || !p.config.blank || p.config.blank.included===false || !!p.legacy
            || (["vise","table"].indexOf(p.model)>=0 && !(p.config.layers && p.config.layers.length))
    }
    function missingJaws(p){
        return nativeMode && ["table","vise","step"].indexOf(p.model)>=0 &&
            !(p.config.layers || []).some(l=>l.motion && l.motion.groups)
    }
    function statusText(p) {
        if(isLive(p))return useLabel
        if(needsReview(p))return "复核中…"
        if(nativeMode && hubState(p)==="older")return "Hub 仍是上一版"
        if(nativeMode && hubState(p)==="conflict")return "文件已变动"
        if(nativeMode && hubState(p)==="unavailable")return "待核对"
        if(needsWork(p))return p.reason || (!p.config.blank || p.config.blank.included===false?"缺少毛坯":"待装配")
        if(missingJaws(p))return "待分组"
        if(nativeMode){
            if(hubState(p)==="synced")return p.demo?"H35 · 已入库":"已写入夹具库"
            if(hubState(p)==="pending")return "同步未完成"
            if(hubState(p)==="missing")return "Hub 文件缺失"
            if(p.demo)return "H35 示例"
            return "仅本机"
        }
        return p.id===planKey?"有更新":p.demo?"H35 示例":p.id===recent?"已保存":"可载入"
    }
    function loadLabel(p){
        if(isLive(p))return useLabel
        if(needsReview(p))return "复核中"
        if(nativeMode){
            if(exporting===p.id)return "同步中…"
            if(p.template)return "先核对"
            if(needsWork(p))return "待完善"
            if(missingJaws(p))return "设卡爪"
            return hubState(p)==="synced"?"使用说明":hubState(p)==="local"?"同步至 Hub":"重试同步"
        }
        if(!needsWork(p))return p.id===planKey?"更新载入":"载入"
        return "载入"
    }
    function primaryAction(p){
        if(isLive(p)||needsReview(p)||blocked||waiting)return
        if(nativeMode && p.template){
            edit(p,1)
            problem="旧预设没有记录原始料宽。请核对尺寸并另存为本机方案。"
        }else if(needsWork(p))edit(p,["缺少毛坯","未贴合台面"].indexOf(p.reason)>=0?1:2)
        else if(missingJaws(p)){
            edit(p,2)
            problem="同步到 Hub 需要一个固定底座和两爪或三爪。请选中元件，点「卡爪分组」。固定件可点「导出配置」保存 ZIP。"
        }else ask(p)
    }
    function ask(entry){
        if(!nativeMode){candidate=entry;confirm.open();return}
        if(!entry || !nativeReady || blocked || waiting)return
        problem="";syncNote="";exportPlan=entry
        if(hubState(entry)==="synced"){
            nativeResult={name:entry.hub.name,blank:entry.config.blank,gapHint:entry.hub.gapHint,
                          jaws:entry.hub.jaws,review:entry.hub.review,fit:entry.fit,contactSize:entry.contactSize,
                          image:photo(entry)}
            nativeDone.open()
            return
        }
        syncNow()
    }
    function syncNow(){
        if(!exportPlan || blocked || !nativeReady)return
        writing=true;exporting=exportPlan.id
        send("placement.native",{id:exportPlan.id,signature:exportPlan.signature,label:exportPlan.label})
    }
    Timer{
        id:nativePoll;interval:70
        onTriggered:if(root.writing)root.send("placement.nativePoll")
    }
    function createFrom(card){
        if(blocked)return
        fromPreset=card.id
        nameEdit.text=card.title
        naming.open();nameEdit.forceActiveFocus();nameEdit.selectAll()
    }
    function askSave(){
        fromPreset=""
        nameEdit.text=editing?editing.label:work.title.replace(/\.(step|stp|stl)$/i,"")
        naming.open();nameEdit.forceActiveFocus();nameEdit.selectAll()
    }
    function save(update){
        const label=nameEdit.text.trim()
        if(!label||writing)return
        naming.close()
        createdPreset=fromPreset!==""
        if(createdPreset){design(fromPreset);fromPreset=""}
        writing=true;problem="";syncNote="";pendingPose=JSON.stringify(work.pose)
        work.request("savePlan",{config:work.pose,label:label,update:update?editing.id:null,
            prior:update?editing.signature:null,priorLabel:update?editing.label:null})
    }
    Timer{
        interval:root.waiting?320:4000
        running:root.visible && !!root.bridge && (root.waiting || root.mounted);repeat:true
        onTriggered:{
            if(root.waiting && ++root.attempts>100){root.restarting=false;root.phase="error";root.detail="未收到响应，请检查插件状态。"}
            else root.fixtureCommand("status")
        }
    }
    Component.onCompleted: Qt.callLater(function(){
        if(root.bridge){fixtureCommand("status");send("placement.cards");refresh()}
    })
    Connections{
        target:root.bridge
        function onMessageReceived(json){
            let m
            try{m=typeof json==="string"?JSON.parse(json):json}catch(_){return}
            if(!m)return
            if(m.busy && ["placement.native","placement.savePlan","placement.renamePlan","placement.deletePlan"].indexOf(m.topic)>=0){
                nativePoll.restart()
                return
            }
            if(m.topic==="wm100.fixture"){
                root.pluginVersion=m.version||""
                root.legacyBadge=m.legacyBadge||""
                root.xmReady=m.xmReady===true;root.release133=m.release133===true;root.nativeMode=m.native===true;root.nativeReady=m.nativeReady===true
                root.attempts=0;root.detail=m.message;root.mounted=!!m.mounted;root.backed=!!m.backup
                root.active=m.active||"";root.planKey=m.planKey||"";root.planSignature=m.planSignature||""
                root.restartRequired=!root.nativeMode && m.restartRequired===true
                root.restarting=m.restarting===true
                root.restartError=m.restartError||""
                root.phase=m.phase
            }else if(m.topic==="placement.cards"){
                if(m.error)root.problem=m.error
                else root.cards=m.cards
            }else if(m.topic==="placement.catalog"){
                if(m.error){root.problem=m.error;return}
                root.plans=m.plans.map(p=>root.withReview(p));root.assets=m.assets;root.skipped=m.skipped
                Qt.callLater(root.checkNext)
            }else if(m.topic==="placement.review"){
                root.receiveReview(m)
            }else if(m.topic==="placement.inspect"){
                large.receive(m)
            }else if(m.topic==="placement.renamePlan"){
                root.writing=false
                if(m.error){root.problem=m.error;root.refresh();return}
                if(root.editing && root.editing.id===m.id)
                    root.editing=Object.assign({},root.editing,{label:m.label})
                root.showSync(m)
                root.refresh()
            }else if(["placement.renameAsset","placement.deleteAsset","placement.deletePlan"].indexOf(m.topic)>=0){
                root.writing=false
                if(m.error){root.problem=m.error;root.refresh();return}
                if(m.topic==="placement.deletePlan"){
                    if(root.editing && root.editing.id===m.id){
                        root.editing=null;work.lastSaved=""
                        work.ready=false;work.resetPreview()
                    }
                    root.recent=""
                    if(root.nativeMode){
                        root.problem=m.message||""
                        root.syncNote=m.withdrawn?"已从 Hub 夹具库移除对应方案。正在使用的仿真请另选夹具。":""
                    }
                }else{
                    if(m.label && work.imported && work.imported.key===m.id)
                        work.imported=Object.assign({},work.imported,{label:m.label})
                    library.open()
                }
                root.refresh()
            }else if(m.topic==="placement.switch"){
                if(m.error){root.problem=m.error;root.fixtureCommand("status")}
            }else if(m.topic==="placement.savePlan"){
                root.writing=false
                if(m.error){root.problem=m.error;return}
                root.editing=m.saved;root.recent=m.saved.id;work.lastSaved=root.pendingPose;root.problem=""
                root.showSync(m)
                if(root.createdPreset){
                    root.createdPreset=false
                    if(m.saved.model==="table" && !m.saved.config.blank)root.problem=""
                    root.refresh()
                }else root.go(0)
            }else if(m.topic==="placement.native"){
                if(!root.exporting)return
                nativePoll.stop()
                root.exporting="";root.writing=false
                root.refresh()
                if(m.error){root.problem=m.error;return}
                root.nativeResult=m;nativeDone.open()
            }else if(m.topic==="placement.export"){
                if(m.error)root.problem=m.error
                else {root.outputPath=m.path;exported.open()}
            }else if(String(m.topic).indexOf("placement.")===0)work.receive(m)
        }
    }

    component LabelText: Text {
        textFormat:Text.PlainText;verticalAlignment:Text.AlignVCenter
        color:root.muted;font.pixelSize:13
    }
    component Heading: LabelText {
        font.pixelSize:17;font.weight:Font.DemiBold;color:root.ink
    }
    component Btn: Basic.Button {
        id:btn
        property bool primary:false
        property bool danger:false
        property bool link:false
        implicitHeight:35;implicitWidth:Math.max(40,txt.implicitWidth+(root.width<490?18:26))
        hoverEnabled:true;padding:2
        opacity:enabled?1:.46
        background:Rectangle{
            radius:8
            color:btn.danger && btn.primary?"#ba4231":btn.primary?(btn.down?"#084e47":btn.hovered?"#04665b":root.teal):btn.hovered?"#eaf6f3":btn.link?"transparent":"white"
            border.color:btn.primary||btn.link?"transparent":root.line
        }
        contentItem:LabelText{
            id:txt;text:btn.text;horizontalAlignment:Text.AlignHCenter;font.pixelSize:13
            font.weight:Font.DemiBold;color:btn.primary?"white":btn.danger?"#ae402c":btn.link?root.teal:root.ink
        }
    }
    component Tag:Rectangle{
        property alias text:tagText.text
        property bool quiet:false
        implicitWidth:tagText.implicitWidth+15;implicitHeight:23;radius:6;color:quiet?"#eef3f6":"#d9f4ea"
        LabelText{id:tagText;anchors.centerIn:parent;color:parent.quiet?root.muted:root.teal;font.weight:Font.DemiBold;font.pixelSize:12}
    }
    Rectangle{
        id:header;width:parent.width;color:"white"
        readonly property int navHeight:root.width<520?49:57
        readonly property bool stacked:root.width<(root.nativeMode?640:1000)
        height:navHeight+(stacked?demoNote.height+12:0)
        RowLayout{
            x:root.inset;width:parent.width-2*x;height:header.navHeight;spacing:root.width<500?0:10
            Heading{id:pluginTitle;visible:root.width>=780;text:root.nativeMode?"夹具设计器":root.waiting?"":"WM-100";font.pixelSize:16;Layout.rightMargin:16}
            Repeater{
                model:["夹具方案","装配定位","夹具设计/导入器"]
                delegate:Basic.AbstractButton{
                    id:nav
                    required property int index
                    required property string modelData
                    readonly property bool on:root.tab===index
                    objectName:["plansTab","positionTab","designTab"][index]
                    Layout.preferredWidth:caption.implicitWidth+(root.width<400?12:30)
                    Layout.fillWidth:root.width<600;Layout.fillHeight:true
                    hoverEnabled:true
                    contentItem:LabelText{
                        id:caption;text:nav.modelData
                        font.pixelSize:root.width<350?13:root.width<620?14:15
                        font.weight:nav.on?Font.Bold:Font.Medium
                        horizontalAlignment:Text.AlignHCenter;color:nav.on?root.teal:root.ink
                    }
                    background:Rectangle{
                        color:nav.hovered?"#f4faf9":"white"
                        Rectangle{visible:nav.on;anchors.bottom:parent.bottom;width:parent.width;height:3;radius:1.5;color:root.teal}
                    }
                    onClicked:root.go(index)
                }
            }
            Item{visible:root.width>=600;Layout.fillWidth:true}
            Item{ id:demoSlot;visible:!header.stacked;Layout.preferredWidth:demoNote.implicitWidth;Layout.rightMargin:6 }
            Rectangle{visible:root.width>=600;width:8;height:8;radius:4;color:root.restartRequired?"#c47519":root.canUse?"#1ba67e":"#d99643"}
            LabelText{visible:root.width>=600;text:root.now;Layout.minimumWidth:0;Layout.maximumWidth:Math.min(300,root.width*.25);elide:Text.ElideRight}
        }
        Row{
            id:demoNote;objectName:"demoNotice";spacing:7
            x:root.inset+(header.stacked?0:demoSlot.x)
            y:header.stacked?header.navHeight+6:Math.round((header.navHeight-height)/2)
            Rectangle{
                visible:root.legacyBadge!=="";width:badgeText.implicitWidth+14;height:23;radius:6;color:"#fff0d3"
                LabelText{id:badgeText;anchors.centerIn:parent;text:root.legacyBadge;font.pixelSize:12;font.weight:Font.DemiBold;color:"#864307"}
            }
            LabelText{
                height:23;text:root.collisionStatus;font.pixelSize:12;color:root.nativeMode?root.muted:"#884912"
            }
            HoverHandler{id:demoHover}
            Basic.ToolTip{
                visible:demoHover.hovered;delay:400
                text:root.demoWarning;width:Math.min(root.width-24,360)
            }
        }
        Rectangle{y:parent.height;height:1;width:parent.width;color:root.line}
    }
    component RestartNotice:Rectangle{
        id:notice
        required property string message
        property bool actionable:false
        Layout.fillWidth:true
        color:"#fff4dd";border.color:"#f1d29e";radius:8
        implicitHeight:Math.max(actionable?46:38,noticeText.implicitHeight+16)
        Rectangle{
            width:18;height:18;radius:9;x:11;anchors.verticalCenter:parent.verticalCenter;color:"#aa570c"
            LabelText{anchors.centerIn:parent;font.weight:Font.Bold;color:"white";text:"!"}
        }
        LabelText{
            id:noticeText;x:37;width:Math.max(1,notice.width-x-10-(notice.actionable?restartButton.width+8:0));anchors.verticalCenter:parent.verticalCenter
            text:notice.message;wrapMode:Text.Wrap;color:"#803f08";font.weight:Font.DemiBold
        }
        Btn{
            id:restartButton;objectName:notice.actionable?"restartHub":""
            visible:notice.actionable;primary:true;implicitHeight:32
            anchors.right:parent.right;anchors.rightMargin:8;anchors.verticalCenter:parent.verticalCenter
            text:root.restarting?"正在重启…":"立即重启 Hub"
            enabled:root.restartRequired && !root.waiting && !root.blocked
            Basic.ToolTip.visible:hovered && enabled
            Basic.ToolTip.delay:450
            Basic.ToolTip.text:"请先保存工作。Hub 将正常退出并重新打开。"
            onClicked:if(work.ready && !work.saved)restartConfirm.open();else root.restartHub()
        }
    }
    ColumnLayout{
        id:ribbon
        anchors.top:header.bottom;x:root.inset;width:parent.width-2*x
        spacing:6
        RestartNotice{
            id:restartBanner;objectName:"restartBanner"
            visible:root.restartRequired;Layout.topMargin:9;actionable:true
            message:root.restarting?"正在等待 Hub 正常退出…":
                (root.factory?"原厂夹具已恢复":"夹具方案已写入")+(width<410?"\n":"，")+"重启 Hub 后生效"+(width>680?"。重启后先加载程序，再重新建坯。":"")
        }
        LabelText{
            objectName:"restartError";Layout.fillWidth:true
            visible:root.restartRequired && text!=="";text:root.restartError
            color:"#a34016";wrapMode:Text.Wrap
        }
        RowLayout{
            visible:root.tab!==0
            Layout.fillWidth:true;Layout.topMargin:10
            spacing:root.width<500?5:10
            LabelText{visible:root.width>=610;text:root.tab===1?"定位方案":root.editing && work.saved?"已保存":"当前设计"}
            Basic.ComboBox{
                id:chooser
                objectName:"choosePlan"
                Layout.fillWidth:true;Layout.minimumWidth:64
                implicitHeight:36
                font.pixelSize:13
                model:root.plans;textRole:"label"
                currentIndex:root.editing?root.plans.findIndex(p=>p.id===root.editing.id):-1
                displayText:(root.editing?root.editing.label:work.title)+(work.saved?"":"  · 未保存")
                background:Rectangle{radius:8;color:"white";border.color:root.line}
                onActivated:function(i){root.edit(root.plans[i],root.tab)}
            }
            Btn{visible:root.tab===2;objectName:"export";text:root.nativeMode?"导出配置":"导出";enabled:work.canSave && !root.blocked;onClicked:work.request("export",{config:work.pose})}
            Btn{objectName:"savePlan";text:root.nativeMode && root.writing?"同步中…":root.width<415?"保存":"保存方案";primary:true;enabled:work.canSave && !root.blocked;onClicked:root.askSave()}
        }
        LabelText{
            objectName:"syncNotice"
            visible:text!=="";Layout.fillWidth:true;Layout.topMargin:5;wrapMode:Text.Wrap;color:status?root.teal:"#ac4216"
            readonly property bool status:root.nativeMode && !root.problem && (root.writing || (root.tab===0 && !!root.syncNote))
            text:root.problem || (root.nativeMode && root.writing?"正在保存并核对 Hub 夹具库…":
                  root.tab!==0 ? (work.issue || work.note) : root.syncNote)
        }
    }

    component PlanGrid:Grid{
        id:grid;objectName:root.expanded?"allTiles":"planGrid"
        required property var entries
        columns:Math.min(Math.max(1,entries.length),width<584?1:width<896?2:width<1480?3:width<1960?4:5)
        columnSpacing:12;rowSpacing:12;Layout.fillWidth:true
        Repeater{
            model:grid.entries
            delegate:Rectangle{
                id:tile;objectName:"tile"+index
                required property var modelData
                required property int index
                readonly property var entry:modelData
                readonly property bool current:root.isLive(entry)
                readonly property bool draft:root.needsWork(entry)
                readonly property bool pending:root.needsReview(entry)
                readonly property bool updated:!current && root.planKey===entry.id
                readonly property bool canRename:root.nativeMode && (entry.source==="本机方案" || !!entry.demo)
                readonly property bool compact:width<340
                width:Math.max(1,Math.floor((grid.width-grid.columnSpacing*(grid.columns-1))/grid.columns))
                height:thumb.height+141
                radius:13;color:"white";border.color:current?"#41ab98":thumbArea.containsMouse?"#82c6ba":root.line
                Rectangle{
                    id:thumb
                    x:9;y:9;width:tile.width-18
                    height:Math.round(Math.max(172,Math.min(width*.87,Math.max(186,
                        (page.availableHeight-oem.height-136)/Math.max(1,Math.ceil(grid.entries.length/grid.columns))-141))))
                    color:"#f1f5f8";radius:9;clip:true
                    Image{anchors.fill:parent;source:root.photo(tile.entry);fillMode:Image.PreserveAspectFit;cache:false;smooth:true;mipmap:true}
                    LabelText{visible:!root.photo(tile.entry);anchors.centerIn:parent;text:"STEP / STL";font.weight:Font.DemiBold}
                    Tag{
                        x:8;y:8;text:root.statusText(tile.entry)
                        quiet:tile.pending || (tile.draft && !tile.current) ||
                            (root.nativeMode && ["local","older","conflict","unavailable","pending","missing"].indexOf(root.hubState(tile.entry))>=0)
                        color:tile.pending?"#e3ebf1":quiet?(tile.draft||root.hubState(tile.entry)!=="local"?"#fff1dc":"#e7eef4"):"#d6f3e9"
                    }
                    Rectangle{
                        anchors.right:parent.right;anchors.top:parent.top;anchors.margins:8
                        height:28;width:66;radius:7;color:thumbArea.containsMouse?root.teal:"#faffffff"
                        border.color:thumbArea.containsMouse?root.teal:"#d1e1e6"
                        LabelText{anchors.centerIn:parent;text:"↗  放大";font.pixelSize:13;font.weight:Font.DemiBold;color:thumbArea.containsMouse?"white":root.ink}
                    }
                    MouseArea{
                        id:thumbArea;objectName:"enlarge"+tile.index
                        anchors.fill:parent;hoverEnabled:true;cursorShape:Qt.PointingHandCursor
                        onClicked:large.showPlan(tile.entry)
                    }
                }
                Heading{
                    x:14;y:thumb.height+19;width:parent.width-28-(tile.canRename?60:0);height:23
                    objectName:"planTitle"+tile.index
                    elide:Text.ElideMiddle;text:root.hubState(tile.entry)==="synced"?tile.entry.hub.name:tile.entry.label;font.pixelSize:16
                }
                Btn{
                    visible:tile.canRename;objectName:"renamePlan"+tile.index;text:"重命名";link:true
                    x:tile.width-width-8;y:thumb.height+16;width:59;height:29
                    enabled:!root.waiting && root.canUse && !root.blocked
                    onClicked:root.manage("renamePlan",tile.entry)
                }
                LabelText{
                    x:14;y:thumb.height+44;width:parent.width-28;height:20;elide:Text.ElideRight
                    text:(root.xmReady || tile.entry.config.mount?root.machineTitle(tile.entry)+"   ·   ":"")+root.dimensions(tile.entry)+(tile.entry.config.layers && tile.entry.config.layers.length?"   ·   "+tile.entry.config.layers.length+" 个元件":"")
                }
                LabelText{
                    x:14;y:thumb.height+65;width:parent.width-28;height:19;elide:Text.ElideRight;font.pixelSize:12
                    readonly property var forecast:root.nativeMode && tile.entry.fit || null
                    readonly property bool gap:root.hubState(tile.entry)==="synced" && (forecast?work.fitWarning(forecast):!!(tile.entry.hub.gapHint || tile.entry.hub.review))
                    text:tile.entry.issue || (forecast && Number.isFinite(forecast.opening)?(forecast.groupCount===3?"预估内切直径 ":"预估净距 ")+work.fitMm(forecast.opening)+(gap?"   ·   "+work.fitAlert(forecast):""):gap?"请在「使用说明」中复核爪位":root.location(tile.entry)+(tile.entry.config.blank && tile.entry.config.blank.included!==false?(tile.entry.config.seat?"   ·   基准面 Z ":"   ·   承托 ")+Number(Number(tile.entry.config.blank.support || 0).toFixed(3))+" mm":""))
                    color:tile.entry.issue || gap?"#9e481e":root.muted
                }
                RowLayout{
                    x:10;y:tile.height-46;width:tile.width-20;spacing:tile.compact?4:7
                    Btn{
                        visible:!!tile.entry.removable;objectName:"deletePlan"+tile.index;text:"删除";link:true;danger:true
                        enabled:!root.blocked && !root.waiting && root.canUse && !tile.current && !tile.updated
                        implicitWidth:42;onClicked:root.manage("deletePlan",tile.entry)
                    }
                    Btn{objectName:"design"+tile.index;Layout.fillWidth:true;Layout.minimumWidth:44;text:"设计";enabled:!tile.pending;onClicked:root.edit(tile.entry,2)}
                    Btn{objectName:"edit"+tile.index;Layout.fillWidth:true;Layout.minimumWidth:44;text:"定位";enabled:!tile.pending;onClicked:root.edit(tile.entry,1)}
                    Btn{
                        objectName:"switch"+tile.index;Layout.fillWidth:true;Layout.preferredWidth:tile.compact?73:102;Layout.minimumWidth:64
                        text:root.loadLabel(tile.entry)
                        primary:!tile.current && root.hubState(tile.entry)!=="synced";enabled:!tile.current && !tile.draft && !tile.pending && !root.blocked && root.canUse && !root.waiting
                        onClicked:root.primaryAction(tile.entry)
                    }
                }
            }
        }
    }

    Basic.ScrollView{
        id:page
        anchors.top:ribbon.bottom;anchors.bottom:parent.bottom;width:parent.width
        clip:true;contentWidth:availableWidth;contentHeight:form.implicitHeight+24
        ScrollBar.horizontal.policy:ScrollBar.AlwaysOff
        ColumnLayout{
            id:form;x:root.inset;y:12;width:Math.max(1,page.availableWidth-2*x)
            spacing:14
            ColumnLayout{
                Layout.fillWidth:true;visible:root.tab===0;spacing:14
                Rectangle{
                    id:oem;objectName:"factoryArea"
                    radius:14;border.color:root.factory?"#9ed4c6":root.line;color:"white"
                    Layout.fillWidth:true;implicitHeight:oemBody.implicitHeight+2*oemBody.x
                    ColumnLayout{
                        id:oemBody
                        x:oem.width<470?11:16;y:x;width:oem.width-2*x;spacing:10
                        RowLayout{
                            Layout.fillWidth:true;spacing:9
                            Heading{text:"原厂方案";font.pixelSize:18}
                            Tag{visible:root.factory;text:root.useLabel}
                            LabelText{visible:oem.width>=540;text:root.nativeMode?"选钳口新建方案，保存后自动同步":"随毛坯形状和尺寸自动选型"}
                            Item{Layout.fillWidth:true}
                            Btn{
                                objectName:"factoryButton"
                                visible:!root.nativeMode && !root.factory
                                enabled:!root.waiting;text:root.waiting?"正在检查…":"恢复原厂"
                                primary:true;onClicked:root.ask(null)
                            }
                        }
                        LabelText{
                            visible:oem.width<540;Layout.fillWidth:true
                            text:root.nativeMode?"选择钳口新建方案":"Hub 随毛坯形状和尺寸自动选型"
                        }
                        GridLayout{
                            id:oemGrid;Layout.fillWidth:true;columns:width<536?2:4;rowSpacing:8;columnSpacing:9
                            Repeater{
                                model:root.cards.slice(0,4)
                                delegate:Basic.AbstractButton{
                                    id:block
                                    required property var modelData
                                    required property int index
                                    objectName:"oem"+index;hoverEnabled:true
                                    Layout.fillWidth:true;Layout.preferredWidth:100;Layout.minimumWidth:0
                                    implicitHeight:oemGrid.columns===2?107:Math.max(104,Math.min(page.availableHeight*.245,oemGrid.width*.18,root.height-(root.restartRequired?618:565)))
                                    background:Rectangle{radius:10;color:"#f1f5f8";border.color:block.hovered?root.teal:"#e9eff2"}
                                    contentItem:Item{
                                        Image{anchors.fill:parent;anchors.bottomMargin:30;anchors.topMargin:1;source:block.modelData.image;fillMode:Image.PreserveAspectFit;cache:false}
                                        LabelText{
                                            anchors.bottom:parent.bottom;anchors.bottomMargin:9;anchors.horizontalCenter:parent.horizontalCenter
                                            text:block.hovered?"用此新建  ＋":block.modelData.title;font.pixelSize:14
                                            font.weight:Font.DemiBold;color:block.hovered?root.teal:root.ink
                                        }
                                    }
                                    onClicked:root.createFrom(modelData)
                                }
                            }
                        }
                        RowLayout{
                            Layout.fillWidth:true;spacing:8
                            Rectangle{width:7;height:7;radius:4;color:root.restartRequired?"#c47519":root.canUse?"#139c7d":"#db7825";Layout.alignment:Qt.AlignTop;Layout.topMargin:6}
                            LabelText{
                                Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:12
                                text:(root.mounted?root.now+"  ·  ":"")+root.detail
                                color:root.phase==="error"?"#9a4214":root.muted
                            }
                            Btn{objectName:"retry";visible:root.phase==="error";text:"重新检查";onClicked:root.fixtureCommand("check")}
                        }
                    }
                }
                RowLayout{
                    Layout.fillWidth:true;spacing:6
                    Heading{text:"我的方案"}
                    Tag{quiet:true;text:String(root.named.length)}
                    Item{Layout.fillWidth:true}
                    Btn{objectName:"refresh";visible:root.width>=430;link:true;text:"刷新";onClicked:{root.cardCache=({});root.refresh()}}
                    Btn{objectName:"newPlan";text:"＋ 新建设计";primary:true;onClicked:root.createFrom({id:"table",title:""})}
                }
                LabelText{
                    visible:root.named.every(p=>p.demo);Layout.fillWidth:true;wrapMode:Text.Wrap
                    text:root.xmReady?"同一方案可在「C 转盘」切换机型。XM-100 默认使用硬轨面。":"点任一原厂钳口可命名并新建方案。H35 是内置示例，可另存为自己的方案。"
                }
                PlanGrid{visible:root.named.length>0;entries:root.named}
                Btn{
                    visible:root.presets.length>0;link:true
                    text:(root.expanded?"收起旧库预设":"展开旧库预设")+"  ("+root.presets.length+")"
                    objectName:"presets";onClicked:root.expanded=!root.expanded
                }
                LabelText{visible:root.expanded && root.presets.length;Layout.fillWidth:true;wrapMode:Text.Wrap;text:"旧预设未记录毛坯，已填入参考尺寸。使用前请先核对。"}
                PlanGrid{visible:root.expanded && root.presets.length;entries:root.expanded?root.presets:[]}
                LabelText{visible:root.skipped>0;Layout.fillWidth:true;wrapMode:Text.Wrap;text:"有 "+root.skipped+" 个配置无法读取，已保留原文件。";color:"#a24915"}
            }
            Position{
                id:work;objectName:"work";enabled:!root.nativeMode || !root.writing;visible:root.tab!==0;Layout.fillWidth:true;Layout.minimumWidth:0
                controller:root;host:root.bridge;nativeMode:root.nativeMode;available:Math.max(0,page.availableHeight-24)
            }
        }
    }

    Basic.Popup{
        id:large;objectName:"previewDialog";parent:Overlay.overlay;anchors.centerIn:parent
        modal:true;focus:true;padding:root.width<500?10:16
        width:Math.max(230,root.width-(root.width<650?14:60))
        height:Math.max(240,root.height-(root.height<540?14:46))
        background:Rectangle{color:"white";radius:15;border.color:root.line}
        property var item:null
        property string frame:""
        property var front:null
        onFrameChanged:{
            if(!frame)return
            const next=front===firstFrame?secondFrame:firstFrame
            next.source=frame
            if(next.status===Image.Ready)front=next
        }
        property string error:""
        property bool withStock:true
        property bool panMode:false
        property real yaw:121
        property real pitch:32
        property real factor:1
        property real panX:0
        property real panY:0
        property int sequence:0
        property bool sending:false
        property bool queued:false
        readonly property bool narrow:width<560
        readonly property bool hasStock:!!item && !!item.config.blank && item.config.blank.included!==false
        function showPlan(p){
            item=p;frame=root.photo(p);error="";withStock=true;panMode=false
            open();reset()
        }
        function reset(){
            yaw=121;pitch=32;factor=1;panX=0;panY=0;request()
        }
        function zoom(f,x,y){
            const prev=factor
            factor=Math.min(6,Math.max(.4,prev*f))
            panX=x-(x-panX)*factor/prev;panY=y-(y-panY)*factor/prev
            if(factor<=1.01){panX=0;panY=0}
            request()
        }
        function request(){
            if(visible && item && !item.legacy){queued=true;if(!renderTick.running && !sending)renderTick.start()}
        }
        function render(){
            if(!visible || !item || sending)return
            queued=false;sending=true
            const s=Math.min(1,2160/bigCanvas.width,900/bigCanvas.height)
            root.send("placement.inspect",{model:item.model,key:item.key,config:item.config,seq:++sequence,
                width:Math.round(bigCanvas.width*s),height:Math.round(bigCanvas.height*s),
                yaw:yaw,pitch:pitch,zoom:factor,panX:panX,panY:panY,showBlank:withStock,
                fast:dragArea.pressed || settling.running})
        }
        function receive(m){
            if(!visible || m.released || m.seq!==sequence)return
            sending=false;error=m.error||""
            if(m.png)frame=m.png
            if(queued)request()
        }
        onClosed:{
            renderTick.stop();settling.stop();queued=false;sending=false;sequence++
            frame="";front=null;firstFrame.source="";secondFrame.source="";item=null;root.send("placement.inspect",{release:true})
        }
        Timer{id:renderTick;interval:17;onTriggered:large.render()}
        Timer{id:settling;interval:130;onTriggered:large.request()}
        contentItem:ColumnLayout{
            spacing:9
            RowLayout{
                Layout.fillWidth:true
                ColumnLayout{
                    Layout.fillWidth:true;Layout.minimumWidth:0;spacing:3
                    Heading{Layout.fillWidth:true;Layout.minimumWidth:0;elide:Text.ElideMiddle;text:large.item?large.item.label:""}
                    LabelText{Layout.fillWidth:true;Layout.minimumWidth:0;elide:Text.ElideRight;visible:large.height>404
                        text:large.item?root.dimensions(large.item)+"   ·   "+root.location(large.item):""}
                }
                Btn{visible:large.hasStock && !large.narrow;objectName:"toggleStock";text:large.withStock?"隐藏毛坯":"显示毛坯";onClicked:{large.withStock=!large.withStock;large.request()}}
                Btn{objectName:"closePreview";text:"关闭";onClicked:large.close()}
            }
            Rectangle{
                id:bigCanvas;objectName:"bigCanvas";Layout.fillWidth:true;Layout.fillHeight:true;Layout.minimumWidth:0;Layout.minimumHeight:74
                color:"#f1f5f8";radius:10;clip:true
                onWidthChanged:large.request()
                onHeightChanged:large.request()
                Image{
                    id:firstFrame;visible:large.front===firstFrame;anchors.fill:parent;cache:false
                    fillMode:Image.PreserveAspectFit;smooth:true;asynchronous:false
                    onStatusChanged:if(status===Image.Ready && large.visible)large.front=firstFrame
                }
                Image{
                    id:secondFrame;visible:large.front===secondFrame;anchors.fill:parent;cache:false
                    fillMode:Image.PreserveAspectFit;smooth:true;asynchronous:false
                    onStatusChanged:if(status===Image.Ready && large.visible)large.front=secondFrame
                }
                MouseArea{
                    id:dragArea;objectName:"previewCamera";anchors.fill:parent;acceptedButtons:Qt.LeftButton|Qt.RightButton
                    cursorShape:pressed?Qt.ClosedHandCursor:Qt.OpenHandCursor
                    property real lastX:0
                    property real lastY:0
                    property bool moving:false
                    onPressed:function(m){lastX=m.x;lastY=m.y;moving=large.panMode||m.button===Qt.RightButton}
                    onPositionChanged:function(m){
                        if(!pressed)return
                        const dx=m.x-lastX,dy=m.y-lastY
                        lastX=m.x;lastY=m.y
                        if(moving){large.panX=Math.max(-3,Math.min(3,large.panX+dx/width));large.panY=Math.max(-3,Math.min(3,large.panY+dy/height))}
                        else{large.yaw=(large.yaw+dx*.47)%360;large.pitch=Math.min(90,Math.max(-85,large.pitch+dy*.45))}
                        large.request()
                    }
                    onWheel:function(w){settling.restart();large.zoom(Math.pow(1.16,w.angleDelta.y/120),w.x/width-.5,w.y/height-.5);w.accepted=true}
                    onReleased:large.request()
                    onCanceled:large.request()
                    onDoubleClicked:large.reset()
                }
                LabelText{
                    anchors.left:parent.left;anchors.leftMargin:12;anchors.bottom:parent.bottom;anchors.bottomMargin:10
                    visible:parent.width>820;text:"拖动旋转   ·   右键平移   ·   滚轮缩放   ·   双击复位"
                }
                RowLayout{
                    spacing:5;anchors.right:parent.right;anchors.bottom:parent.bottom;anchors.margins:9
                    Btn{objectName:"previewPan";implicitWidth:54;text:large.panMode?"平移":"旋转";onClicked:large.panMode=!large.panMode}
                    Btn{implicitWidth:35;text:"−";onClicked:large.zoom(1/1.24,0,0)}
                    Btn{implicitWidth:62;text:Math.round(large.factor*100)+"%";onClicked:large.reset()}
                    Btn{objectName:"previewPlus";implicitWidth:35;text:"＋";onClicked:large.zoom(1.24,0,0)}
                    Btn{visible:parent.parent.width>=360;text:"复位";onClicked:large.reset()}
                }
            }
            LabelText{
                Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;maximumLineCount:2;elide:Text.ElideRight;color:"#a34821"
                text:large.error || (large.item && large.item.issue || "");visible:!!text
            }
            RowLayout{
                Layout.fillWidth:true;spacing:6
                Tag{visible:!large.narrow;text:large.item?root.statusText(large.item):""}
                Btn{visible:large.hasStock && large.narrow;implicitWidth:60;text:large.withStock?"隐藏坯":"显示坯";onClicked:{large.withStock=!large.withStock;large.request()}}
                Item{Layout.fillWidth:true;Layout.minimumWidth:0}
                Btn{text:"设计";implicitWidth:large.narrow?48:76;onClicked:{const p=large.item;large.close();root.edit(p,2)}}
                Btn{text:"定位";implicitWidth:large.narrow?48:76;onClicked:{const p=large.item;large.close();root.edit(p,1)}}
                Btn{
                    objectName:"previewLoad";text:large.item?root.loadLabel(large.item):"载入";primary:true
                    enabled:!!large.item && root.canUse && !root.isLive(large.item) && !root.needsReview(large.item) && !root.waiting && !large.error
                    onClicked:{const p=large.item;large.close();root.primaryAction(p)}
                }
            }
        }
    }

    component Sheet:Basic.Popup{
        id:sheet
        parent:Overlay.overlay;anchors.centerIn:parent
        modal:true;focus:true;width:Math.min(410,root.width-16);padding:root.width<410?13:20
        height:Math.min(root.height-16,contentItem.implicitHeight+padding*2)
        background:Rectangle{radius:15;color:"white";border.color:root.line}
    }
    Sheet{
        id:naming
        contentItem:ColumnLayout{
            spacing:12
            Heading{text:root.fromPreset==="table"?"新建夹具方案":root.fromPreset?"从原厂预设新建方案":"保存夹具方案"}
            Basic.TextField{
                id:nameEdit;objectName:"nameEdit";selectByMouse:true;maximumLength:64
                Layout.fillWidth:true;implicitHeight:39;font.pixelSize:15;padding:10;color:root.ink
                placeholderText:"方案名称"
                background:Rectangle{color:"white";border.color:root.teal;radius:8}
                onAccepted:if(root.fromPreset || !root.editing || root.editing.source!=="本机方案")root.save(false)
            }
            LabelText{
                Layout.fillWidth:true;wrapMode:Text.Wrap
                text:{
                    if(root.fromPreset){
                        if(root.xmReady)return "在装配层切换 WM-100 和 XM-100，工装和毛坯设置会保留。"
                        return root.fromPreset==="table"?"从固定的 C 转盘和球规开始搭建。":"创建后可按毛坯调整开口，原厂配置保持不变。"
                    }
                    if(work.mountIssue)return "将保存本机方案。"+work.mountIssue
                    if(work.bare || !work.hasStock || work.hit || work.notSolid || Math.abs(work.clearance)>.001)
                        return "将保留当前装配。方案卡片会列出需要处理的问题。"
                    if(!root.nativeMode)return "保留装配、夹具姿态和毛坯位置。保存后可在「夹具方案」里载入。"
                    const target=root.machineTitle({config:work.pose})
                    if(overwrite.visible && root.hubState(root.editing)==="synced" && root.editing.config.mount!==work.pose.mount)
                        return "更新后，Hub 库中的这副夹具会改用 "+target+"。如需保留两种装法，请另存。"
                    return "保存后按 "+target+" 同步到 Hub 夹具库。请在仿真中按参考尺寸建坯。"
                }
            }
            RowLayout{
                Layout.fillWidth:true;spacing:4
                Btn{text:"取消";link:true;onClicked:naming.close()}
                Item{Layout.fillWidth:true}
                Btn{objectName:"saveCopy";visible:overwrite.visible;text:"另存";enabled:nameEdit.text.trim()!=="";onClicked:root.save(false)}
                Btn{id:overwrite;objectName:"overwrite";visible:!root.fromPreset && !!root.editing && root.editing.source==="本机方案";primary:true;text:"更新方案";enabled:nameEdit.text.trim()!=="";onClicked:root.save(true)}
                Btn{objectName:"saveNew";visible:!overwrite.visible;text:root.fromPreset?"创建并设计":"保存";primary:true;enabled:nameEdit.text.trim()!=="";onClicked:root.save(false)}
            }
        }
    }
    Sheet{
        id:library
        width:Math.min(556,root.width-16)
        height:Math.min(root.height-16,Math.max(206,Math.min(540,root.assets.length*(width<464?87:57)+125)))
        contentItem:ColumnLayout{
            spacing:9
            RowLayout{
                Heading{text:"本机元件库"}
                Tag{text:String(root.assets.length);quiet:true}
                Item{Layout.fillWidth:true}
                Btn{objectName:"closeLibrary";text:"完成";onClicked:library.close()}
            }
            LabelText{
                visible:root.assets.length===0
                text:"导入的 STEP 或 STL 会保存在这里。"
                wrapMode:Text.Wrap;Layout.fillWidth:true
            }
            ListView{
                id:records;clip:true;Layout.fillHeight:true;Layout.fillWidth:true
                model:root.assets;boundsBehavior:Flickable.StopAtBounds
                Basic.ScrollBar.vertical:Basic.ScrollBar{policy:ScrollBar.AsNeeded}
                delegate:Item{
                    id:partRow
                    required property var modelData
                    required property int index
                    width:records.width
                    height:width<425?87:57
                    Rectangle{width:parent.width;height:1;color:root.line}
                    GridLayout{
                        x:0;width:parent.width-8;anchors.verticalCenter:parent.verticalCenter
                        columns:partRow.width<425?1:2;rowSpacing:4;columnSpacing:8
                        RowLayout{
                            Layout.fillWidth:true;spacing:7
                            Tag{text:String(partRow.modelData.type||"STEP").toUpperCase()}
                            LabelText{
                                Layout.fillWidth:true;Layout.minimumWidth:0;text:partRow.modelData.label
                                elide:Text.ElideMiddle;color:root.ink;font.weight:Font.DemiBold
                            }
                        }
                        RowLayout{
                            spacing:4
                            Btn{objectName:"useAsset"+partRow.index;text:"添加";primary:true;onClicked:{library.close();work.addAsset(partRow.modelData)}}
                            Btn{objectName:"renameAsset"+partRow.index;text:"重命名";onClicked:root.manage("renameAsset",partRow.modelData)}
                            Btn{objectName:"deleteAsset"+partRow.index;text:"删除";danger:true;link:true;onClicked:root.manage("deleteAsset",partRow.modelData)}
                        }
                    }
                }
            }
            Btn{objectName:"libraryImport";text:"＋ 导入 STEP / STL";link:true;onClicked:{library.close();work.pickFile()}}
        }
    }
    Sheet{
        id:recordDialog
        readonly property bool rename:root.action==="renameAsset" || root.action==="renamePlan"
        readonly property bool plan:root.action==="deletePlan" || root.action==="renamePlan"
        contentItem:ColumnLayout{
            spacing:12
            Heading{text:recordDialog.rename?(recordDialog.plan?"重命名方案":"重命名元件"):recordDialog.plan?"删除夹具方案":"从本机元件库删除"}
            LabelText{
                visible:!recordDialog.rename;Layout.fillWidth:true;elide:Text.ElideMiddle;color:root.ink
                text:root.pendingRecord?root.pendingRecord.label:""
                font.pixelSize:15;font.weight:Font.DemiBold
            }
            Basic.TextField{
                id:renameEdit;objectName:"renameEdit";visible:recordDialog.rename
                selectByMouse:true;maximumLength:64;Layout.fillWidth:true;implicitHeight:40;padding:9;font.pixelSize:15;color:root.ink
                background:Rectangle{color:"white";radius:8;border.color:root.teal}
                onAccepted:if(text.trim().length)root.submitRecord()
            }
            LabelText{
                Layout.fillWidth:true;wrapMode:Text.Wrap
                text:recordDialog.rename?(recordDialog.plan?"新名称会随可用方案同步至 Hub，其他方案保持不变。":"只修改元件库显示名称，原文件名保持不变。"):recordDialog.plan?
                    ((root.pendingRecord && root.pendingRecord.demo?"仅删除 H35 示例。保留钳口和另存的方案。":"删除本机共用方案。保留元件和其他方案。")+
                    (root.nativeMode && root.hubState(root.pendingRecord)!=="local"?"将一并移除本插件写入且未被改动的 Hub 夹具包。":"")):
                    ((root.pendingRecord && root.pendingRecord.uses>0)?root.pendingRecord.uses+" 套已存方案引用此元件。":"")+"删除库记录后，已存方案仍能载入。原文件和模型缓存会保留。"
            }
            RowLayout{
                Layout.fillWidth:true
                Btn{objectName:"cancelRecord";text:"取消";onClicked:{recordDialog.close();if(!recordDialog.plan)library.open()}}
                Item{Layout.fillWidth:true}
                Btn{objectName:"confirmRecord";text:recordDialog.rename?"保存名称":"确认删除";primary:true;danger:!recordDialog.rename
                    enabled:!root.writing && (!recordDialog.rename || renameEdit.text.trim().length>0)
                    onClicked:root.submitRecord()}
            }
        }
    }
    Sheet{
        id:restartConfirm
        contentItem:ColumnLayout{
            spacing:12
            Heading{text:"设计有未保存的修改"}
            LabelText{
                Layout.fillWidth:true;wrapMode:Text.Wrap
                text:"重启会丢失当前夹具设计的未保存修改。你可以先返回编辑，保存方案后再重启。"
            }
            RowLayout{
                Layout.fillWidth:true
                Btn{objectName:"cancelRestart";text:"返回编辑";onClicked:{restartConfirm.close();if(root.tab===0)root.go(2)}}
                Item{Layout.fillWidth:true}
                Btn{objectName:"discardRestart";text:"放弃修改并重启";primary:true;danger:true
                    onClicked:{restartConfirm.close();root.restartHub()}}
            }
        }
    }
    Sheet{
        id:confirm
        contentItem:ColumnLayout{
            spacing:12
            Heading{Layout.fillWidth:true;maximumLineCount:2;elide:Text.ElideRight;wrapMode:Text.Wrap;text:root.candidate?"切换到「"+root.candidate.label+"」":"恢复原厂方案"}
            RestartNotice{
                id:restartBefore;objectName:"restartBefore"
                message:root.candidate?"切换后需重启 Hub 才能生效":"恢复后需重启 Hub 才能生效"
            }
            LabelText{
                Layout.fillWidth:true;wrapMode:Text.Wrap;color:root.teal;font.weight:Font.DemiBold
                text:root.candidate?root.dimensions(root.candidate)+"   ·   底面 "+root.candidate.config.blank.support+" mm\n"+root.location(root.candidate):"恢复并核对 32 个原厂文件，保留所有已存方案。"
            }
            LabelText{
                visible:!!root.candidate && !!root.candidate.g54
                Layout.fillWidth:true;wrapMode:Text.Wrap;color:"#16599c";font.weight:Font.DemiBold
                text:visible?"仿真 G54    X "+root.candidate.g54[0].toFixed(3)+"    Y "+root.candidate.g54[1].toFixed(3):""
            }
            LabelText{
                Layout.fillWidth:true;wrapMode:Text.Wrap
                text:root.candidate?"显示模型和碰撞模型将同步更新，卡爪开度固定。重启后先加载程序，再按上述尺寸建坯，核对 G54 和刀路。":"重启后先加载程序，再重新建坯。"
            }
            LabelText{
                objectName:"switchCollisionNotice";visible:!!root.candidate
                Layout.fillWidth:true;wrapMode:Text.Wrap;color:"#933b0e";font.weight:Font.DemiBold
                text:root.demoWarning
            }
            LabelText{Layout.fillWidth:true;wrapMode:Text.Wrap;text:"仅限离线仿真。请先退出仿真并断开机床连接。";color:"#a24915"}
            RowLayout{
                Layout.fillWidth:true
                Btn{objectName:"cancelSwitch";text:"取消";onClicked:confirm.close()}
                Item{Layout.fillWidth:true}
                Btn{
                    id:confirmAction;objectName:"confirm";text:root.candidate?"确认切换":"确认恢复";primary:true;enabled:!root.waiting
                    onClicked:{
                        confirm.close();root.scrollStart();root.recent=""
                        if(!root.candidate){root.fixtureCommand("factory");return}
                        root.phase="busy";root.attempts=0;root.problem="";root.detail="正在切换装配并核对模型文件…"
                        root.send("placement.switch",{id:root.candidate.id,signature:root.candidate.signature,confirmed:true})
                    }
                }
            }
        }
    }
    Sheet{
        id:nativeDone;objectName:"nativeResult"
        width:Math.min(495,root.width-16)
        readonly property var data:root.nativeResult || ({})
        readonly property bool compact:width<385
        onAboutToShow:guide.contentItem.contentY=0
        contentItem:ColumnLayout{
            spacing:12
            RowLayout{
                Layout.fillWidth:true
                Heading{text:"已写入 Hub 夹具库";font.pixelSize:19}
                Item{Layout.fillWidth:true}
                LabelText{visible:!nativeDone.compact;text:"请在仿真中选择";font.pixelSize:12}
            }
            Basic.ScrollView{
                id:guide;Layout.fillWidth:true;Layout.fillHeight:true;Layout.minimumHeight:60
                Layout.preferredHeight:instructions.implicitHeight;implicitHeight:instructions.implicitHeight
                contentWidth:availableWidth;clip:true
                Basic.ScrollBar.horizontal.policy:Basic.ScrollBar.AlwaysOff
                ColumnLayout{
                    id:instructions;width:Math.max(10,guide.availableWidth-6);spacing:10
                    Rectangle{
                        Layout.fillWidth:true;implicitHeight:Math.max(86,info.implicitHeight+22)
                        radius:9;color:"#eff6f6"
                        Image{
                            id:sample;x:6;width:nativeDone.compact?68:115;height:parent.height-8;y:4
                            source:nativeDone.data.image || "";fillMode:Image.PreserveAspectFit;cache:false
                        }
                        Column{
                            id:info;x:sample.width+13;width:parent.width-x-10;spacing:4;anchors.verticalCenter:parent.verticalCenter
                            Heading{width:parent.width;wrapMode:Text.WrapAnywhere;maximumLineCount:2;elide:Text.ElideMiddle;font.pixelSize:15;text:nativeDone.data.name || ""}
                            LabelText{
                                objectName:"nativeStock";width:parent.width;wrapMode:Text.Wrap;color:root.teal;font.weight:Font.DemiBold
                                text:nativeDone.data.blank?(nativeDone.data.jaws===3?"三爪   ·   ":nativeDone.data.jaws===2?"双爪   ·   ":"")+root.dimensions({config:nativeDone.data}):""
                            }
                        }
                    }
                    LabelText{
                        Layout.fillWidth:true;wrapMode:Text.Wrap;color:root.ink;font.weight:Font.DemiBold
                        objectName:"nativeTarget";text:"机床仿真   →   "+(root.exportPlan && root.exportPlan.config.mount?"XM-100":"WM-100")+"   →   更换夹具   →   确定"
                    }
                    LabelText{
                        Layout.fillWidth:true;wrapMode:Text.Wrap;lineHeight:1.32
                        text:"写入夹具库不会切换当前仿真。先核对机型，再按名称和编号选择。已打开的清单需重新打开。"
                    }
                    LabelText{
                        Layout.fillWidth:true;wrapMode:Text.Wrap;lineHeight:1.24
                        objectName:"nativeStockNotice"
                        text:"切换会重置仿真。毛坯仅供装配检查，请在 Hub 加载程序后按参考尺寸建坯。"
                    }
                    LabelText{
                        objectName:"nativeGap";Layout.fillWidth:true;wrapMode:Text.Wrap;visible:!!text
                        text:nativeDone.data.fit?work.fitNotice(nativeDone.data.fit,(root.exportPlan && root.exportPlan.config.layers)||[]):nativeDone.data.gapHint || ""
                        color:nativeDone.data.fit && !work.fitWarning(nativeDone.data.fit)?root.teal:"#9b4413";font.weight:Font.DemiBold
                    }
                    LabelText{
                        objectName:"nativeCaution";Layout.fillWidth:true;wrapMode:Text.Wrap;lineHeight:1.24;color:"#91470c"
                        text:root.contactMessage(nativeDone.data)+(nativeDone.data.review || "建坯预估不能判定夹紧或碰撞。请在仿真中复核。")+" 毛坯偏移时 G54 XY 保持不变。"
                    }
                }
            }
            RowLayout{
                Layout.fillWidth:true;spacing:7
                Btn{objectName:"resyncNative";link:true;text:"重新同步";onClicked:{nativeDone.close();root.syncNow()}}
                Btn{
                    objectName:"nativeAdjust";link:true;text:"查看装配"
                    visible:!!(nativeDone.data.fit || nativeDone.data.gapHint || nativeDone.data.review) && !!root.exportPlan && (!work.ready || work.saved)
                        && (root.exportPlan.config.layers || []).some(p=>!!p.motion)
                    onClicked:{
                        nativeDone.close()
                        root.edit(root.exportPlan,1)
                    }
                }
                Item{Layout.fillWidth:true}
                Btn{objectName:"nativeClose";primary:true;text:"完成";onClicked:nativeDone.close()}
            }
        }
    }
    Sheet{
        id:exported
        contentItem:ColumnLayout{
            spacing:12
            Heading{text:root.nativeMode?"配置已导出":"已导出装配包"}
            LabelText{objectName:"exportCollisionNotice";Layout.fillWidth:true;wrapMode:Text.Wrap;color:"#933b0e";font.weight:Font.DemiBold;text:root.demoWarning}
            LabelText{Layout.fillWidth:true;wrapMode:Text.Wrap;text:(work.kit && work.kind!=="table"?"另含独立夹具 STEP。":"")+"原件、装配配置及定位后的 STL 已打包。毛坯单独存放。"}
            TextEdit{id:pathBox;Layout.fillWidth:true;readOnly:true;selectByMouse:true;wrapMode:TextEdit.WrapAnywhere;text:root.outputPath;color:root.ink;font.pixelSize:13}
            RowLayout{
                Btn{text:"复制路径";onClicked:{pathBox.selectAll();pathBox.copy()}}
                Item{Layout.fillWidth:true}
                Btn{text:"完成";objectName:"doneExport";primary:true;onClicked:exported.close()}
            }
        }
    }
}
