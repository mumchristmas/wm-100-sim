import QtQuick

Item {
    id:tool
    required property var bench
    property string action:""
    property string held:""
    property point start
    property point current
    property point pivot
    property var axes:[]
    property var original:null
    property var originalPose:null
    property real initialYaw:0
    property real initialPitch:0
    property real initialAngle:0
    property real angleDelta:0
    property int pickRequest:0
    property int hoverRequest:0
    property string pickedMount:""
    property real holdHeight:0
    property string target:""
    readonly property string targetName:action==="stack" && target?((bench.supports(held).find(a=>a.id===target)||{}).title||""):""
    Timer{
        id:hoverPick;interval:55
        onTriggered:{
            if(tool.action!=="stack" || !tool.active || tool.hoverRequest)return
            tool.hoverRequest=tool.bench.seq+1
            tool.bench.request("pick",{view:tool.bench.frame.seq,x:tool.current.x/tool.width,y:tool.current.y/tool.height,exclude:tool.held})
        }
    }
    property string spinAxis:"rz"
    property bool changed:false
    property bool onVise:false
    readonly property bool dragging:action!=="" && action!=="orbit" && action!=="waiting"
    readonly property var info:bench.selectedInfo
    readonly property bool active:bench.manipulating && !!info
    readonly property real cx:active?info.pivot[0]:0
    readonly property real cy:active?info.pivot[1]:0
    readonly property real size:Math.min(width,height)<265?49:68
    readonly property var colors:["#df5141","#06835f","#1a6ad0"]
    readonly property real baseScale:bench.frame?bench.frame.scale:1
    function begin(op,p) {
        if(!active)return
        held=bench.picked;start=p;current=p;pivot=Qt.point(cx,cy)
        original=bench.selectedPiece;originalPose=bench.pose;axes=info.axes
        initialAngle=Math.atan2(p.y-cy,p.x-cx);angleDelta=0;changed=false
        target="";hoverRequest=0
        holdHeight=bench.frame.bounds[1][2]-bench.frame.bounds[0][2]
        action=op
    }
    function press(m) {
        initialYaw=bench.yaw;initialPitch=bench.pitch
        start=Qt.point(m.x,m.y);current=start;action="orbit";onVise=false;pickedMount=""
        if(!bench.designing || m.button!==Qt.LeftButton || !bench.frame || (!bench.xm && !bench.pieces.length && !bench.factoryVise))return
        action="waiting";pickRequest=bench.seq+1
        bench.request("pick",{view:bench.frame.seq,x:m.x/width,y:m.y/height})
    }
    function pickedReply(m){
        if(m.seq===hoverRequest){
            hoverRequest=0
            if(action==="stack")target=m.hit||""
            return
        }
        if(m.seq!==pickRequest)return
        if(action==="drop"){
            action=""
            if(!m.error && m.hit)bench.restOn(held,m.hit)
            else bench.notify("请拖到目标零件表面或 C 转盘上。")
            return
        }
        if(action!=="waiting" && action!=="click")return
        const click=action==="click"
        action=click?"":"orbit"
        if(m.error || !m.hit)return
        if(m.hit==="vise"){onVise=true;bench.selectPart("vise");return}
        if(m.hit==="table"){
            if(bench.xm && !bench.exploded && m.mount) {
                if(click)bench.chooseMount(m.mount)
                else pickedMount=m.mount
            }
            if(click)bench.selectPart("table")
            return
        }
        bench.selectPart(m.hit)
        if(!click){
            const p=current
            begin("xy",start)
            if(action==="xy")move(p,0)
        }
    }
    function move(p,mods){
        current=p
        const dx=p.x-start.x,dy=p.y-start.y
        if(action==="stack"){
            if(!hoverPick.running)hoverPick.start()
            return
        }
        if(action==="waiting" || action==="click" || action==="drop" || action==="")return
        if(Math.abs(dx)+Math.abs(dy)<2 && !changed)return
        if(action==="orbit"){
            pickedMount=""
            bench.viewId=-1
            bench.yaw=(initialYaw-dx*.58)%360
            bench.pitch=Math.min(90,Math.max(bench.placing?18:-85,initialPitch+dy*.48))
            bench.schedule(true);return
        }
        if(!original || held!==bench.picked)return
        if(!changed){bench.snapshot();changed=true}
        const fine=!!(mods&Qt.ShiftModifier)
        const factor=fine ? 0.15:1
        const unit=fine ? 0.01:(mods&Qt.ControlModifier)?1:.1
        function precise(v){return Math.round(v/unit)*unit}
        let patch={}
        if(action==="spin"){
            const a=Math.atan2(p.y-pivot.y,p.x-pivot.x)
            let d=a-initialAngle
            if(d>Math.PI)d-=Math.PI*2
            if(d< -Math.PI)d+=Math.PI*2
            initialAngle=a
            angleDelta-=d*180/Math.PI*factor
            const snap=fine ? 0.1:(mods&Qt.ControlModifier)?15:1
            patch[spinAxis]=Math.round((original[spinAxis]+angleDelta)/snap)*snap
        }else if(action==="xy"){
            const a=axes[0],b=axes[1],den=a[0]*b[1]-a[1]*b[0]
            if(Math.abs(den)>.025*baseScale*baseScale){
                patch.x=precise(original.x+(dx*b[1]-dy*b[0])*factor/den)
                patch.y=precise(original.y+(dy*a[0]-dx*a[1])*factor/den)
            }else{
                const s=Math.max(.001,baseScale*baseScale)
                patch.x=precise(original.x+dx*a[0]*factor/s)
                patch.y=precise(original.y+dx*b[0]*factor/s)
                patch.z=precise(original.z-dy*factor/Math.max(.01,baseScale))
            }
        }else{
            const a=axes[["x","y","z"].indexOf(action)]
            const norm=a[0]*a[0]+a[1]*a[1]
            const v=norm>.018*baseScale*baseScale?(dx*a[0]+dy*a[1])/norm:-dy/Math.max(.05,baseScale)
            patch[action]=precise(original[action]+factor*v)
        }
        bench.patchPart(held,patch,true)
    }
    function release(p,mods){
        const tap=Math.abs(p.x-start.x)+Math.abs(p.y-start.y)<3
        if(action==="waiting"){action=bench.xm && !tap?"":"click";return}
        if(action==="orbit" && tap && pickedMount)bench.chooseMount(pickedMount)
        pickedMount=""
        if(action==="stack"){
            action="drop";pickRequest=bench.seq+1
            bench.request("pick",{view:bench.frame.seq,x:p.x/width,y:p.y/height,exclude:held})
            return
        }
        if(action==="orbit" && Math.abs(p.x-start.x)+Math.abs(p.y-start.y)<2 && bench.designing && (bench.factoryVise || bench.pieces.length) && !onVise)bench.selectPart("table")
        if(changed && dragging)move(p,mods)
        changed=false;action="";original=null
        if(bench.fast)bench.schedule(false)
    }
    function cancel(){
        if(changed && dragging && originalPose)bench.pose=originalPose
        changed=false;action="";bench.schedule(false)
    }
    component Knob:Rectangle {
        id:knob
        required property string op
        required property string label
        required property color tint
        property real midX:tool.cx
        property real midY:tool.cy
        width:28;height:28;radius:14
        x:midX-width/2;y:midY-height/2
        color:grab.pressed?Qt.darker(tint,1.24):grab.containsMouse?Qt.lighter(tint,1.16):tint
        border.color:"white";border.width:2
        Text{
            anchors.centerIn:parent;text:knob.label;color:"white";font.weight:Font.DemiBold
            font.pixelSize:12
        }
        MouseArea{
            id:grab;objectName:"grip_"+knob.op
            anchors.fill:parent;anchors.margins:-2
            preventStealing:true;hoverEnabled:true
            cursorShape:pressed?Qt.ClosedHandCursor:Qt.OpenHandCursor
            onPressed:function(m){tool.begin(knob.op,mapToItem(tool,m.x,m.y))}
            onPositionChanged:function(m){if(pressed)tool.move(mapToItem(tool,m.x,m.y),m.modifiers)}
            onReleased:function(m){tool.release(mapToItem(tool,m.x,m.y),m.modifiers)}
            onCanceled:tool.cancel()
        }
    }
    Item{
        anchors.fill:parent;visible:tool.active
        Rectangle{
            id:circle
            x:tool.cx-width/2;y:tool.cy-height/2
            width:tool.size*1.6;height:width;radius:width/2
            color:"transparent";border.color:"#abffffff";border.width:4
            Rectangle{anchors.fill:parent;anchors.margins:1;radius:width/2;color:"transparent";border.color:"#784bb4";border.width:2}
            MouseArea{
                anchors.fill:parent;anchors.margins:-8;preventStealing:true
                onPressed:function(m){
                    if(Math.abs(Math.hypot(m.x-width/2,m.y-height/2)-circle.width/2)>8){m.accepted=false;return}
                    tool.begin("spin",mapToItem(tool,m.x,m.y))
                }
                onPositionChanged:function(m){if(pressed)tool.move(mapToItem(tool,m.x,m.y),m.modifiers)}
                onReleased:function(m){tool.release(mapToItem(tool,m.x,m.y),m.modifiers)}
                onCanceled:tool.cancel()
            }
        }
        Repeater{
            model:3
            delegate:Item{
                id:shaft
                required property int index
                readonly property var a:tool.active?tool.info.axes[index]:[0,0]
                readonly property real len:Math.hypot(a[0],a[1])
                readonly property real theta:len<.14*tool.baseScale?-Math.PI/2:Math.atan2(a[1],a[0])
                readonly property real reach:tool.size+(index===2?9:0)
                visible:index===2 || len>=.14*tool.baseScale
                Rectangle{
                    x:tool.cx;y:tool.cy-2;height:4;width:shaft.reach
                    transformOrigin:Item.Left;rotation:shaft.theta*180/Math.PI
                    color:tool.colors[shaft.index];radius:2
                }
                Knob{
                    op:["x","y","z"][shaft.index];label:op.toUpperCase();tint:tool.colors[shaft.index]
                    midX:tool.cx+shaft.reach*Math.cos(shaft.theta);midY:tool.cy+shaft.reach*Math.sin(shaft.theta)
                }
            }
        }
        Knob{op:"xy";label:"XY";tint:"#194760"}
        Knob{op:"spin";label:"转";tint:"#7443ae";midX:tool.cx+tool.size*.59;midY:tool.cy-tool.size*.54}
        Knob{op:"stack";label:"叠放";width:47;height:26;tint:"#075f58";midX:tool.cx;midY:tool.cy+tool.size+11}
        Rectangle{
            visible:tool.action==="stack";x:tool.cx;y:tool.cy-1;height:3
            width:Math.hypot(tool.current.x-tool.cx,tool.current.y-tool.cy)
            transformOrigin:Item.Left;rotation:Math.atan2(tool.current.y-tool.cy,tool.current.x-tool.cx)*180/Math.PI;color:"#056a5b"
        }
        Rectangle{
            visible:tool.action==="stack";x:tool.current.x-12;y:tool.current.y-12
            width:24;height:24;radius:12;color:tool.targetName?"#800c9075":"#552d435a";border.color:tool.targetName?"#066d61":"#3e566b";border.width:3
            Rectangle{
                visible:!!tool.targetName
                width:Math.min(tag.implicitWidth+20,tool.width*.72);height:28;radius:6;color:"#075f58"
                x:Math.max(6-parent.x,Math.min(12-width/2,tool.width-parent.x-width-6))
                y:parent.y<42?31:-34
                Text{
                    id:tag;text:"叠放到  "+tool.targetName;anchors.centerIn:parent;width:parent.width-16
                    font.pixelSize:12;color:"white";horizontalAlignment:Text.AlignHCenter;elide:Text.ElideMiddle
                }
            }
        }
        Rectangle{
            visible:tool.dragging
            x:6;y:6;radius:7;width:Math.min(parent.width-12,tip.implicitWidth+20);height:28;color:"#eb163445"
            Text{
                id:tip;anchors.centerIn:parent;color:"white";font.pixelSize:12;width:parent.width-16;elide:Text.ElideRight
                readonly property var p:tool.bench.selectedPiece
                text:!p?"":tool.action==="stack"?"松开后对中并落在支承面上":tool.action==="spin"?
                    tool.spinAxis.toUpperCase()+"    "+p[tool.spinAxis]+"°":
                    "X  "+p.x+"     Y  "+p.y+"     Z  "+p.z+"  mm"
            }
        }
    }
}
