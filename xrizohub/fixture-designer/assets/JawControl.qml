import QtQuick
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts

// Native editing assigns bodies and directions only. Keep existing poses intact.
ColumnLayout {
    id: jaw
    required property var editor
    required property var viewport
    property bool opened: false
    visible: opened
    readonly property bool nativeMode: editor.nativeMode===true
    readonly property bool legacyMoves: nativeMode && !!draft && draft.mode!=="sync"
    readonly property bool preserveLayout: nativeMode && !!draft && (legacyMoves || draft.moves.some(x=>x!==0))
    readonly property var plane: info && info.tableNormal || [0,0,1]
    readonly property bool canUseZ: !nativeMode || Math.abs(plane[2])<.0001
    readonly property bool canUseRadial: !nativeMode || Math.hypot(plane[0],plane[1])<.0001
    spacing: 10
    property string target: ""
    property var draft: null
    property bool assigning: false
    property bool showBlank: false
    property bool linked: false
    property int focusGroup: 0
    property int paint: 0
    property int previousMode: 0
    property bool oldSplit: false
    property string warning: ""
    property var firstFace: null
    property bool measuring: false
    property int requestId: -1
    readonly property var info: editor.partInfo(target)
    readonly property var spec: info && info.motion || ({})
    readonly property var current: editor.pieces.find(p=>p.id===target)||null
    readonly property var layers: editor.pieces.slice().reverse()
    readonly property var best: {
        const p=editor.selectedPiece
        if(editor.designing && p)return p
        return layers.find(a=>a.motion) || layers.find(a=>{
            const inf=editor.partInfo(a.id);return inf && inf.motion && inf.motion.preset
        }) || p || layers[0] || null
    }
    readonly property string buttonText: {
        if(nativeMode)return "卡爪分组"
        if(!best || !best.motion)return "卡爪开合"
        const a=best.motion
        return a.mode==="free"?"独立调爪":(a.layout==="radial"?"开度 Ø":"开度 ")+pretty(opening(a))+" mm"
    }
    readonly property bool radial: draft && draft.layout==="radial" || false
    readonly property bool free: draft && draft.mode==="free" || false
    readonly property int sideCount: radial?3:2
    readonly property var palette: ["#007f75","#b75c0c","#5857b3"]
    readonly property var companion: {
        if(!current || !draft || !spec.kind || draft.layout!=="linear" || draft.angle!==90)return null
        const candidates=layers.filter(p=>{
            const f=editor.partInfo(p.id)
            if(!f || !f.motion || p.normal!=="+Z" || current.normal!=="+Z" || p.rx || p.ry || current.rx || current.ry)return false
            if(p.motion && (p.motion.layout!=="linear" || p.motion.angle!==90))return false
            const upper=spec.kind==="insert"?current:p
            if(upper.x || upper.y || upper.rz || (nativeMode ? upper.origin : Math.abs(upper.z+10)>.02))return false
            if(nativeMode && !f.motion.preset)return false
            return (spec.kind==="insert" && current.on===p.id && f.motion.kind==="slide")
                || (spec.kind==="slide" && p.on===current.id && f.motion.kind==="insert")
        })
        return nativeMode && candidates.length!==1?null:candidates[0]||null
    }
    readonly property bool groupPair:nativeMode && !!companion && !companion.motion && !preserveLayout
    readonly property string applyText:{
        if(!nativeMode)return "应用开合"
        if(!groupPair)return "应用分组"
        const a=editor.pieces.findIndex(p=>p.id===target)+1
        const b=editor.pieces.findIndex(p=>p.id===companion.id)+1
        return "应用第 "+Math.min(a,b)+"、"+Math.max(a,b)+" 层分组"
    }
    readonly property real value: !draft?0:free?draft.moves[focusGroup]||0:opening(draft)
    readonly property string description: {
        if(!draft)return ""
        if(free)return radial?"相对导入位置":"净距 "+pretty(opening(draft))+" mm"
        if(radial)return "每爪 "+editor.signText(draft.moves[0])+" mm"
        const mid=(draft.moves[1]-draft.moves[0])/2
        return draft.mode==="sync"?"两侧等距 · 中点不动":("固定 "+(draft.mode==="fixA"?"A":"B")+" · 中点 "+editor.signText(mid)+" mm")
    }
    function pretty(v){return Number(v.toFixed(3)).toString()}
    function clone(v){return JSON.parse(JSON.stringify(v))}
    function opening(a){return a.span+a.moves[0]+a.moves[1]}
    function locked(i){return draft && ((draft.mode==="fixA" && i===0)||(draft.mode==="fixB" && i===1))}
    function check(){
        if(!draft)return ""
        for(let j=0;j<sideCount;++j)if(draft.groups.indexOf(j)<0)return "请在图中点选 "+("ABC"[j])+" 组的实体"
        if(nativeMode){
            const a=draft.angle*Math.PI/180
            if(radial?!canUseRadial:draft.layout==="z"?!canUseZ:Math.abs(plane[0]*Math.cos(a)+plane[1]*Math.sin(a))>=.0001)
                return "开合方向需平行于转盘。请调整分组方向或元件朝向。"
        }
        if(!nativeMode && spec.kind==="chuck" && radial && Math.min.apply(null,draft.moves)<.049999)return "原图爪尖有重叠，请先增大开度。"
        if(radial?draft.moves.some(x=>2*x+draft.span<-.00001):opening(draft)<-.00001)return "净距为负，请核对接触面。"
        return ""
    }
    function begin(){
        const part=best
        if(!part)return
        previousMode=editor.mode;oldSplit=editor.exploded
        editor.exploded=false;editor.mode=0
        opened=true;showBlank=false
        choose(part.id)
        editor.camera(0)
    }
    function choose(id){
        target=id;requestId=-1;focusGroup=0;paint=0;warning="";firstFace=null;measuring=false
        const p=editor.pieces.find(a=>a.id===id),f=editor.partInfo(id)
        const raw=p && p.motion || f && f.motion && f.motion.preset
        draft=raw?clone(raw):null
        linked=!nativeMode && !!companion && (!p.motion || p.motion.linked===companion.id)
        assigning=!!draft && (nativeMode || draft.groups.indexOf(0)<0)
        editor.schedule(false)
    }
    function closeEditor(commit){
        if(commit && (!draft || check()))return
        const cfg=commit?preview():null
        opened=false;assigning=false;requestId=-1;firstFace=null;measuring=false
        editor.mode=previousMode;editor.exploded=oldSplit
        if(commit){
            const previous=editor.pose
            editor.change(cfg,false);editor.selectPart(target)
            if(!nativeMode)editor.notify("开合已应用到当前设计，请保存方案。")
            else if(editor.pose!==previous)editor.notify("卡爪分组已更新，请保存方案。")
        }
        editor.schedule(false)
    }
    function removeMotion(){
        if(nativeMode && preserveLayout)return
        const other=companion
        const list=editor.pieces.map(p=>{
            if(nativeMode && p.id!==target)return p
            if(p.id!==target && !(p.motion && p.motion.linked===target) && !(linked && other && p.id===other.id))return p
            const copy=Object.assign({},p);delete copy.motion;return copy
        })
        closeEditor(false);editor.change({layers:list},false)
    }
    function preview(){
        if(!draft || !current)return editor.pose
        const m=clone(draft)
        if(nativeMode){
            // Only fill a missing factory-matched counterpart. Never copy
            // movement values between layers, adjust Z or replace a saved group.
            const layers=editor.pieces.map(p=>{
                if(p.id===target)return Object.assign({},p,{motion:m})
                if(groupPair && p.id===companion.id)
                    return Object.assign({},p,{motion:clone(editor.partInfo(p.id).motion.preset)})
                return p
            })
            return Object.assign({},editor.pose,{layers:layers})
        }
        const other=linked && companion
        if(other)m.linked=other.id
        else delete m.linked
        const out=editor.pieces.map(p=>{
            if(p.id===target)return Object.assign({},p,{motion:m})
            if(other && p.id===other.id){
                const alt=clone(p.motion || editor.partInfo(p.id).motion.preset)
                if(alt.layout!=="linear" || alt.angle!==90)return p
                alt.moves=m.moves.map(d=>d+(m.span-alt.span)/2)
                alt.mode=m.mode;alt.linked=target
                return Object.assign({},p,{motion:alt})
            }
            if(p.motion && p.motion.linked===target){
                const a=clone(p.motion);delete a.linked;return Object.assign({},p,{motion:a})
            }
            return p
        })
        return Object.assign({},editor.pose,{layers:out,datum:editor.pose.datum||editor.frame.datum})
    }
    function revise(p,fast){
        warning=""
        draft=Object.assign({},draft,p)
        editor.schedule(!!fast)
    }
    function mode(m){
        if(!draft || nativeMode)return
        const shifts=draft.moves.slice()
        if(m==="sync")shifts.fill(shifts.reduce((s,d)=>s+d,0)/shifts.length)
        if(m==="fixA")focusGroup=1
        if(m==="fixB")focusGroup=0
        revise({mode:m,moves:shifts},false)
    }
    function input(x,fast){
        if(!Number.isFinite(x)||!draft || nativeMode || Math.abs(value-x)<.000001)return
        if(spec.kind==="chuck" && radial && fast)x=Math.max(x,free ? 0.05 : 0.3)
        if(fast&&!free)x=Math.max(x,0)
        const a=draft, next=a.moves.slice()
        if(free)next[focusGroup]=x
        else if(a.mode==="sync")next.fill((x-a.span)/2)
        else {
            const fixed=a.mode==="fixA"?0:1
            next[1-fixed]=x-a.span-next[fixed]
        }
        if(next.some(v=>Math.abs(v)>1200) || (!free && x<0) || (!radial && next[0]+next[1]+a.span<-.00001)
            || (radial && next.some(v=>v*2+a.span<-.00001))){
            if(!fast)warning="请核对开度和位移。"
            return
        }
        revise({moves:next},fast)
    }
    function style(k){
        if(nativeMode && (k===draft.layout || (preserveLayout && (k==="radial")!==radial)))return
        measuring=false;paint=0;focusGroup=0
        const three=k==="radial"
        if(nativeMode && !three && !radial){revise({layout:k,angle:k==="linear"?90:0},false);return}
        const groups=draft.groups.map(a=>!three && a>1?-1:a)
        if(three && spec.kind==="chuck"){draft=clone(spec.preset);editor.schedule(false);return}
        revise({layout:k,groups:groups,mode:"sync",moves:three?[0,0,0]:[0,0],angle:three?180:k==="linear"?90:0},false)
    }
    function hitReply(m){
        if(requestId!==m.seq || !opened || !draft)return
        requestId=-1
        if(m.error || m.hit!==target || typeof m.body!=="number"){
            if(assigning)warning="请点选当前层的独立实体。"
            return
        }
        const i=m.body
        if(measuring){
            if(!firstFace){firstFace=m;warning="已选 A 面，请选对面的 B 面。";return}
            const a=firstFace,b=m
            firstFace=null
            const n=a.normal,other=b.normal
            if(!n || !other || a.body===b.body || n.reduce((s,v,k)=>s+v*other[k],0)>-.9999){
                warning="需要两个不同实体的相对平面，请重选。";return
            }
            const gap=n.reduce((s,v,k)=>s+v*(b.pointOnFace[k]-a.pointOnFace[k]),0)
            if(gap<-.001 || (Math.abs(n[2])>.001 && Math.abs(n[2])<.99999)){warning="请选沿局部 XY 或 Z 开合的相对平面。";return}
            const vertical=Math.abs(n[2])>.99999
            if(nativeMode && Math.abs(n.reduce((v,x,i)=>v+x*plane[i],0))>=.0001){
                warning="这两面对应的开合方向不平行于转盘，请重选。";return
            }
            const groups=draft.groups.slice()
            groups[a.body]=vertical && n[2]<0?1:0;groups[b.body]=1-groups[a.body]
            measuring=false
            const fields={groups:groups,layout:vertical?"z":"linear",angle:vertical?0:Math.atan2(n[1],n[0])*180/Math.PI}
            if(!nativeMode || !preserveLayout)fields.span=Math.max(0,gap)
            if(!nativeMode){fields.moves=[0,0];fields.mode="sync"}
            revise(fields,false)
            warning=nativeMode?"已确定分组和方向。应用分组后，可在设计器点选夹持接触面。":"已按所选平面标定原图净距，请试拖核对。"
        }else if(assigning){
            let g=draft.groups.slice()
            g[i]=g[i]===paint?-1:paint
            revise({groups:g},false)
        }else if(!nativeMode){
            const j=draft.groups[i]
            if(j>=0 && free)focusGroup=j
            if(j>=0 && !locked(j) && overlay.controls[j]){
                const axis=overlay.controls[j].dir
                if(axis[0]*axis[0]+axis[1]*axis[1]>.008){
                    overlay.axis=axis;overlay.before=value;overlay.slide=j
                }
            }
        }
    }
    component Note: Text{
        color:jaw.editor.muted;font.pixelSize:12;wrapMode:Text.Wrap;Layout.fillWidth:true
    }
    component Key: Basic.Button{
        id:key
        property bool chosen:false
        property bool primary:false
        property color accent:jaw.editor.teal
        font.pixelSize:13
        implicitHeight:34;implicitWidth:Math.max(31,words.implicitWidth+16)
        opacity:enabled?1:.5
        background:Rectangle{
            radius:7;color:key.primary?key.accent:key.chosen?"#e3f6f0":key.down?"#edf3f6":"white"
            border.color:key.primary||key.chosen?key.accent:"#d1dfe8"
        }
        contentItem:Text{
            id:words;text:key.text;color:key.primary?"#ffffff":key.chosen?key.accent:jaw.editor.ink;font:key.font
            horizontalAlignment:Text.AlignHCenter;verticalAlignment:Text.AlignVCenter;elide:Text.ElideRight
        }
    }
    component Decimal: Basic.TextField{
        id:field
        required property real number
        signal acceptedValue(real x)
        property bool prominent:false
        font.pixelSize:prominent?23:15;font.weight:Font.DemiBold
        text:jaw.pretty(number);horizontalAlignment:Text.AlignHCenter
        selectByMouse:true;implicitWidth:74;implicitHeight:prominent?44:34
        color:prominent?jaw.editor.teal:jaw.editor.ink
        inputMethodHints:Qt.ImhFormattedNumbersOnly
        background:Rectangle{radius:8;color:"white";border.color:field.activeFocus||field.prominent?jaw.editor.teal:"#cfdde5";border.width:field.activeFocus?2:1}
        onActiveFocusChanged:if(activeFocus){text=jaw.pretty(number);selectAll()}
        onTextEdited:{
            if(prominent && /^[+-]?(\d+\.?\d*|\.\d+)$/.test(text.trim())){
                const v=Number(text)
                if(Number.isFinite(v))jaw.input(v,true)
            }
        }
        onEditingFinished:{
            const value=Number(text.trim())
            if(text.trim() && Number.isFinite(value)){
                if(!jaw.nativeMode || text.trim()!==jaw.pretty(number))acceptedValue(value)
            }
            else jaw.warning="请输入有效数字。"
            text=Qt.binding(function(){return jaw.pretty(field.number)})
        }
    }
    RowLayout{
        Layout.fillWidth:true
        Note{text:jaw.nativeMode?"卡爪分组":"卡爪开合";color:editor.ink;font.weight:Font.DemiBold;font.pixelSize:17}
        Key{objectName:"cancelJaw";text:"取消";onClicked:jaw.closeEditor(false)}
    }
    Basic.ComboBox{
        id:chooser;objectName:"jawLayer";Layout.fillWidth:true;implicitHeight:35
        model:jaw.layers.map((a,i)=>(jaw.nativeMode?"第 "+(jaw.layers.length-i)+" 层 · ":"")+jaw.editor.displayLabel(a))
        currentIndex:jaw.layers.findIndex(a=>a.id===jaw.target)
        font.pixelSize:13
        onActivated:function(i){jaw.choose(jaw.layers[i].id)}
        background:Rectangle{color:"#f3f7f9";radius:8;border.color:"#cfdee6"}
    }
    Note{visible:!jaw.draft;text:jaw.spec.reason||"此层只能整体定位。请选择有独立活动件的层。";font.pixelSize:14}
    ColumnLayout{
        visible:!!jaw.draft;Layout.fillWidth:true;spacing:9
        RowLayout{
            visible:!jaw.nativeMode;Layout.fillWidth:true
            Note{font.pixelSize:15;font.weight:Font.DemiBold;color:editor.ink
                text:jaw.free?"爪 "+"ABC"[jaw.focusGroup]+" 位移":jaw.radial?"爪尖开度 Ø":"钳口净距"}
            Note{Layout.fillWidth:false;text:jaw.description;color:editor.teal}
        }
        RowLayout{
            visible:!jaw.nativeMode;Layout.fillWidth:true;spacing:5
            Key{objectName:"jawMinus";text:"−";implicitWidth:37;implicitHeight:42;font.pixelSize:20;onClicked:jaw.input(Number((jaw.value-.1).toFixed(5)),false)}
            Decimal{id:amount;objectName:"jawOpening";Layout.fillWidth:true;prominent:true;number:jaw.value;onAcceptedValue:x=>jaw.input(x,false)}
            Text{text:"mm";font.pixelSize:13;color:editor.muted}
            Key{objectName:"jawPlus";text:"+";implicitWidth:37;implicitHeight:42;font.pixelSize:20;onClicked:jaw.input(Number((jaw.value+.1).toFixed(5)),false)}
        }
        RowLayout{
            visible:!jaw.nativeMode;Layout.fillWidth:true;spacing:5
            Repeater{
                model:jaw.nativeMode?[]:jaw.radial?["sync","free"]:["sync","fixed","free"]
                delegate:Key{
                    required property string modelData
                    objectName:"jawMode_"+modelData
                    text:modelData==="sync"?(jaw.radial?"三爪同心":"自定心"):modelData==="fixed"?"固定一侧":"独立调节"
                    chosen:!!jaw.draft && (modelData==="fixed"?jaw.draft.mode.startsWith("fix"):modelData===jaw.draft.mode)
                    Layout.fillWidth:true
                    onClicked:jaw.mode(modelData==="fixed"?"fixA":modelData)
                }
            }
        }
        RowLayout{
            visible:!jaw.nativeMode && !!jaw.draft && jaw.draft.mode!=="sync";Layout.fillWidth:true
            Note{text:jaw.free?"调节":"固定端"}
            Repeater{
                model:jaw.sideCount
                delegate:Key{
                    required property int index
                    text:"ABC"[index]+" 爪";objectName:"jawSide"+index;Layout.fillWidth:true
                    accent:jaw.palette[index];chosen:jaw.free?jaw.focusGroup===index:!!jaw.locked(index)
                    onClicked:if(jaw.free)jaw.focusGroup=index;else jaw.mode(index?"fixB":"fixA")
                }
            }
        }
        Key{visible:!jaw.nativeMode && !!jaw.companion;Layout.fillWidth:true;objectName:"jawLinked"
            text:jaw.linked?"已联动  ·  硬爪与滑块":"联动硬爪与滑块";chosen:jaw.linked
            onClicked:{jaw.linked=!jaw.linked;editor.schedule(false)}}
        RowLayout{
            visible:!jaw.nativeMode;Layout.fillWidth:true
            Key{objectName:"assignJaw";text:jaw.assigning?"收起分组":"分组与标定";chosen:jaw.assigning;Layout.fillWidth:true
                onClicked:{
                    jaw.assigning=!jaw.assigning
                    jaw.measuring=false;jaw.firstFace=null;jaw.warning=""
                }}
            Key{visible:editor.hasStock;text:jaw.showBlank?"隐藏毛坯":"显示毛坯";chosen:jaw.showBlank;Layout.fillWidth:true
                onClicked:{jaw.showBlank=!jaw.showBlank;editor.schedule(false)}}
        }
        ColumnLayout{
            visible:jaw.assigning;Layout.fillWidth:true;spacing:7
            RowLayout{
                visible:!jaw.preserveLayout;Layout.fillWidth:true
                Key{Layout.fillWidth:true;text:"平行对开";chosen:!jaw.radial;onClicked:jaw.style("linear")}
                Key{visible:jaw.canUseRadial || jaw.radial;Layout.fillWidth:true;text:"三爪径向";chosen:jaw.radial;onClicked:jaw.style("radial")}
            }
            Note{text:"先选组，再点模型中的实体。重复点选可移出。"}
            RowLayout{
                Layout.fillWidth:true;spacing:4
                Repeater{
                    model:jaw.sideCount+1
                    delegate:Key{
                        required property int index
                        property int group:index-1
                        objectName:"assignTo"+index
                        Layout.fillWidth:true;implicitWidth:48
                        accent:index===0?"#506576":jaw.palette[group]
                        text:(index===0?(jaw.nativeMode?"底座":"固定"):"ABC"[group])+" · "+(jaw.draft?jaw.draft.groups.filter(x=>x===group).length:0)
                        primary:!jaw.measuring && jaw.paint===group
                        onClicked:{jaw.measuring=false;jaw.paint=group;jaw.firstFace=null;jaw.warning=""}
                    }
                }
            }
            RowLayout{
                visible:!jaw.nativeMode;Layout.fillWidth:true
                Note{text:"原图开度 mm"}
                Decimal{number:jaw.draft?jaw.draft.span:0;onAcceptedValue:x=>{if(x>=0 && x<=2400)jaw.revise({span:x},false)}}
                Key{visible:!jaw.radial;text:jaw.measuring?"取消选面":"量两面";chosen:jaw.measuring
                    onClicked:{jaw.measuring=!jaw.measuring;jaw.firstFace=null;jaw.warning=jaw.measuring?"依次点选相对的两个夹持平面。":""}}
            }
            RowLayout{
                Layout.fillWidth:true
                Note{text:jaw.radial?"A 爪外移方向 °":"B 爪外移方向 °"}
                Decimal{objectName:"jawDirection";visible:!jaw.draft || jaw.draft.layout!=="z";number:jaw.draft?jaw.draft.angle:0;onAcceptedValue:x=>{if(Math.abs(x)<=36000)jaw.revise({angle:x},false)}}
                Key{visible:jaw.nativeMode && !jaw.radial;text:jaw.measuring?"取消选面":"选面定向";chosen:jaw.measuring
                    onClicked:{jaw.measuring=!jaw.measuring;jaw.firstFace=null;jaw.warning=jaw.measuring?"依次点选相对的两个夹持平面。":""}}
                Key{visible:!jaw.radial && (jaw.canUseZ || (!!jaw.draft && jaw.draft.layout==="z"));text:jaw.draft && jaw.draft.layout==="z"?"改 XY":"沿 Z";onClicked:jaw.style(jaw.draft.layout==="z"?"linear":"z")}
            }
        }
        Note{visible:!jaw.nativeMode && !jaw.assigning && !jaw.warning && !jaw.check();text:jaw.spec.kind==="chuck"?"按爪尖内切圆计量 · 行程未标定":(jaw.spec.hint||"")+"  行程未标定。"}
        Note{visible:!!text;color:"#995010";text:jaw.warning || jaw.check()}
        RowLayout{
            Layout.fillWidth:true
            Key{visible:!jaw.preserveLayout && !!jaw.current && !!jaw.current.motion;text:jaw.nativeMode?"移除分组":"恢复原图";onClicked:jaw.removeMotion()}
            Key{objectName:"applyJaw";text:jaw.applyText;primary:true;Layout.fillWidth:true;implicitHeight:38
                enabled:!!jaw.draft && !jaw.check() && !editor.invalid && !editor.inFlight && (jaw.nativeMode || !editor.dirtyFrame)
                onClicked:jaw.closeEditor(true)}
        }
    }
    Item{
        id:overlay;parent:jaw.viewport;anchors.fill:parent;z:40
        visible:jaw.opened && !!jaw.draft && !!jaw.info
        readonly property var controls:!jaw.nativeMode && jaw.info && jaw.info.handles || []
        property point start
        property real before
        property var axis:[0,0]
        property real initialYaw
        property real initialPitch
        property bool orbiting:false
        property int slide:-1
        function moveAlong(p,mods){
            const a=axis
            const d=((p.x-start.x)*a[0]+(p.y-start.y)*a[1])/(a[0]*a[0]+a[1]*a[1])
            const scale=(mods&Qt.ShiftModifier) ? 0.1 : 1
            jaw.input(Number((before+d*(jaw.draft.mode==="sync"?2:1)*scale).toFixed(scale===1?1:2)),true)
        }
        readonly property var guide:!jaw.nativeMode && jaw.info && jaw.info.guide || []
        Canvas{
            id:ruler;anchors.fill:parent;visible:overlay.guide.length>1
            Connections{target:overlay;function onGuideChanged(){ruler.requestPaint()}}
            onVisibleChanged:if(visible)requestPaint()
            onPaint:{
                const ctx=getContext("2d"),p=overlay.guide
                ctx.reset()
                if(p.length<2)return
                ctx.lineCap="round";ctx.lineJoin="round"
                for(let j=0;j<2;++j){
                    ctx.strokeStyle=j===0?"white":"#005e52";ctx.lineWidth=j===0?4:1.8
                    ctx.beginPath();ctx.moveTo(p[0][0],p[0][1])
                    for(let i=1;i<p.length;++i)ctx.lineTo(p[i][0],p[i][1])
                    if(p.length===2){
                        const a=p[1][0]-p[0][0],b=p[1][1]-p[0][1],d=Math.max(.01,Math.sqrt(a*a+b*b))
                        for(let k=0;k<2;k++){
                            const x=p[k][0],y=p[k][1]
                            ctx.moveTo(x-b*6/d,y+a*6/d);ctx.lineTo(x+b*6/d,y-a*6/d)
                        }
                    }
                    ctx.stroke()
                }
            }
        }
        Key{
            id:measure;objectName:"jawMeasurement";z:2
            visible:overlay.guide.length>1 && !jaw.free && !jaw.assigning && overlay.width>210
            readonly property var p:overlay.guide
            readonly property real gx:p.length?(p[0][0]+p[Math.floor(p.length/2)][0])/2:0
            readonly property real gy:p.length?p.reduce((v,k)=>Math.min(v,k[1]),1e6):0
            text:(jaw.radial?"Ø ":"")+jaw.pretty(jaw.value)+" mm"
            x:Math.max(6,Math.min(overlay.width-width-6,gx-width/2))
            y:Math.max(5,Math.min(overlay.height-height-5,gy-height-7))
            implicitHeight:26;font.pixelSize:12;chosen:true
            onClicked:{amount.forceActiveFocus();amount.selectAll()}
        }
        MouseArea{
            anchors.fill:parent;acceptedButtons:Qt.LeftButton|Qt.MiddleButton|Qt.RightButton
            preventStealing:true
            cursorShape:jaw.assigning?Qt.CrossCursor:Qt.OpenHandCursor
            onPressed:m=>{
                overlay.start=Qt.point(m.x,m.y);overlay.initialYaw=editor.yaw;overlay.initialPitch=editor.pitch
                overlay.orbiting=false;overlay.slide=-1;jaw.requestId=-1
                if(!jaw.nativeMode && !jaw.assigning && m.button===Qt.LeftButton && editor.frame && !editor.inFlight){
                    jaw.requestId=editor.seq+1
                    editor.request("pick",{view:editor.frame.seq,x:m.x/width,y:m.y/height})
                }
            }
            onPositionChanged:m=>{
                if(!pressed)return
                const dx=m.x-overlay.start.x,dy=m.y-overlay.start.y
                if(!overlay.orbiting && Math.abs(dx)+Math.abs(dy)<4)return
                overlay.orbiting=true
                if(overlay.slide>=0){overlay.moveAlong(Qt.point(m.x,m.y),m.modifiers);return}
                jaw.requestId=-1;editor.viewId=-1
                editor.yaw=overlay.initialYaw-dx*.58;editor.pitch=Math.min(90,Math.max(-85,overlay.initialPitch+dy*.48));editor.schedule(true)
            }
            onReleased:m=>{
                if(overlay.orbiting){overlay.slide=-1;editor.schedule(false);return}
                if(!jaw.assigning){jaw.requestId=-1;overlay.slide=-1;return}
                if(!editor.frame || editor.inFlight)return
                jaw.requestId=editor.seq+1
                editor.request("pick",{view:editor.frame.seq,x:m.x/width,y:m.y/height})
            }
            onWheel:w=>{editor.zoomBy(w.angleDelta.y>0?1.12:1/1.12);w.accepted=true}
        }
        Repeater{
            model:overlay.controls.length
            delegate:Item{
                id:pad
                required property int index
                readonly property var guide:overlay.controls[index]||({at:[0,0],dir:[0,0]})
                readonly property bool frozen:!!jaw.locked(index)
                readonly property color ink:frozen?"#455c73":jaw.palette[index]||"#007f75"
                readonly property real dx:guide.dir[0]
                readonly property real dy:guide.dir[1]
                width:38;height:38;x:guide.at[0]-19;y:guide.at[1]-19
                visible:!!jaw.draft && !jaw.measuring && (dx*dx+dy*dy>.008 || mouse.pressed)
                Rectangle{
                    anchors.centerIn:parent;width:32;height:32;radius:16
                    color:mouse.pressed || jaw.free && jaw.focusGroup===pad.index?pad.ink:"#ffffff"
                    border.width:2;border.color:pad.ink
                    readonly property color fg:mouse.pressed || jaw.free && jaw.focusGroup===pad.index?"white":pad.ink
                    Text{anchors.centerIn:parent;text:"锁";visible:pad.frozen;font.pixelSize:14;font.bold:true;color:parent.fg}
                    Item{
                        id:arrow;visible:!pad.frozen;anchors.centerIn:parent;width:18;height:14
                        rotation:Math.atan2(pad.dy,pad.dx)*180/Math.PI
                        Rectangle{anchors.centerIn:parent;width:18;height:2;radius:1;color:arrow.parent.fg}
                        Repeater{ model:4
                            delegate:Rectangle{ required property int index
                                x:index<2?-1:11;y:index%2?8.5:3.5;rotation:index===0||index===3?-45:45
                                width:8;height:2;radius:1;color:arrow.parent.fg
                            }
                        }
                    }
                }
                Rectangle{visible:jaw.assigning||jaw.free;anchors.right:parent.right;anchors.bottom:parent.bottom
                    width:16;height:16;radius:8;color:pad.ink
                    Text{anchors.centerIn:parent;text:"ABC"[pad.index]||"";font.pixelSize:11;color:"white"}}
                MouseArea{
                    id:mouse;objectName:"jawHandle"+pad.index;anchors.fill:parent;preventStealing:true
                    cursorShape:pad.frozen?Qt.ArrowCursor:Qt.SizeAllCursor
                    onPressed:m=>{
                        if(pad.frozen)return
                        jaw.focusGroup=pad.index;overlay.start=mapToItem(overlay,m.x,m.y)
                        overlay.axis=[pad.dx,pad.dy];overlay.before=jaw.value
                    }
                    onPositionChanged:m=>{
                        if(!pressed||pad.frozen)return
                        overlay.moveAlong(mapToItem(overlay,m.x,m.y),m.modifiers)
                    }
                    onReleased:editor.schedule(false)
                    onCanceled:editor.schedule(false)
                }
            }
        }
    }
}
