// Shared by the QML panel and the source-level regression test. Units: mm, degrees.
function normals() {
    return ["+X", "+Y", "+Z", "-X", "-Y", "-Z"]
}

function defaults() {
    return {normal: "+Z", rotation: 0, datum: null, dx: 0, dy: 0, dz: 0, gauge: true}
}

function decimal(value, label, limit) {
    var input = typeof value === "string" ? value.trim() : ""
    if (typeof value !== "number" && !/^[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?$/.test(input))
        throw new Error(label + "须填写数字，小数点用 .")
    var n = Number(value)
    if (!isFinite(n) || Math.abs(n) > limit)
        throw new Error(label + "须在 ±" + limit + " 范围内")
    return n
}

function prepare(raw) {
    try {
        if (normals().indexOf(raw.normal) < 0) throw new Error("请选择 STEP 朝上轴")
        if (typeof raw.gauge !== "boolean") throw new Error("请确认球规选项")
        var values = defaults()
        if (raw.mount !== undefined) {
            if (raw.mount !== "xm-disc" && raw.mount !== "xm-rails") throw new Error("请核对机型和安装面")
            values.mount = raw.mount
        }
        values.normal = raw.normal
        values.rotation = decimal(raw.rotation, "绕 Z 角度", 36000)
        if (raw.datum !== null) {
            if (!Array.isArray(raw.datum) || raw.datum.length !== 3)
                throw new Error("源基准点需要 X、Y、Z 三个坐标")
            values.datum = [decimal(raw.datum[0], "基准 X", 100000),
                            decimal(raw.datum[1], "基准 Y", 100000),
                            decimal(raw.datum[2], "基准 Z", 100000)]
        }
        values.dx = decimal(raw.dx, "台面 X 偏移", 100000)
        values.dy = decimal(raw.dy, "台面 Y 偏移", 100000)
        values.dz = decimal(raw.dz, "台面 Z 偏移", 100000)
        if (raw.layers && raw.layers.length) {
            if (!Array.isArray(raw.layers) || raw.layers.length>64) throw new Error("最多支持 64 个导入件")
            var known=["table","vise"]
            values.layers=raw.layers.map(function(p){
                if (!p || !/^[a-zA-Z0-9_]{1,47}$/.test(p.id) || !/^[0-9a-f]{64}$/.test(p.key)
                    || known.indexOf(p.id)>=0 || known.indexOf(p.on)<0)throw new Error("装配层连接无效，请重选支承面")
                known.push(p.id)
                var a={id:p.id,key:p.key,on:p.on,label:String(p.label||"元件").slice(0,120),origin:!!p.origin,normal:p.normal||"+Z"}
                for (var k of ["x","y","z","rx","ry","rz"]) {
                    a[k]=Math.round(decimal(p[k],"元件偏移",k.length===1?1200:36000)*1000)/1000
                }
                if(p.motion && typeof p.motion==="object") a.motion=JSON.parse(JSON.stringify(p.motion))
                return a
            })
        }
        if (raw.seat != null) {
            if(!raw.seat.owner || !Number.isInteger(raw.seat.face) || raw.seat.face<0)
                throw new Error("夹持基准面记录无效，请重新选面")
            values.seat=JSON.parse(JSON.stringify(raw.seat))
        }
        if (raw.contacts != null) {
            if (!Array.isArray(raw.contacts) || ![2,3].includes(raw.contacts.length) ||
                raw.contacts.some(f=>!f || !f.owner || !Number.isInteger(f.face) || f.face<0))
                throw new Error("夹持接触面记录无效，请重新选面")
            // Persist mesh references only. Rust resolves the assembled distance.
            values.contacts=raw.contacts.map(f=>({owner:JSON.parse(JSON.stringify(f.owner)),face:f.face}))
        }
        if (raw.blank != null) {
            var b = raw.blank
            if (["center","fixture","manual"].indexOf(b.mode)<0 || typeof b.round!=="boolean")
                throw new Error("毛坯类型无效")
            var stock = {mode:b.mode,round:b.round}
            for (var k of ["w","d","h","support","x","y"]) {
                var v = decimal(b[k],"毛坯参数",k==="support"?150:(k==="x"||k==="y")?80:500)
                if ((k==="support" && v<0) || (["w","d","h"].indexOf(k)>=0 && v<=0))
                    throw new Error("请核对毛坯尺寸和支承高度")
                stock[k] = Math.round(v*1000)/1000
                if (["w","d","h"].indexOf(k)>=0 && stock[k]<=0) throw new Error("毛坯尺寸过小")
            }
            if(b.stockRefBottomZ != null) {
                if(values.seat)throw new Error("请仅保留点选面或手动底座偏移")
                stock.stockRefBottomZ=Math.round(decimal(b.stockRefBottomZ,"底面相对底座顶面",1500)*1000)/1000
                // The base is measured from exported f32 vertices. Keep sub-micron
                // rounding here so the exported relative offset stays exact.
                stock.support=Math.round(Number(b.support)*1000000)/1000000
            }
            if(typeof b.included==="boolean")stock.included=b.included
            values.blank=stock
        }
        return {value: values, text: JSON.stringify(values), error: ""}
    } catch (e) {
        return {value: null, text: "", error: String(e.message)}
    }
}
