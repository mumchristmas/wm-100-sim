"""Build plugin-only STEP assemblies and export templates from the shared CAD parts."""
import re
from io import BytesIO
from pathlib import Path

from OCP.BRepBuilderAPI import BRepBuilderAPI_Transform
from OCP.BRepCheck import BRepCheck_Analyzer
from OCP.IFSelect import IFSelect_RetDone
from OCP.Quantity import Quantity_Color, Quantity_TOC_sRGB
from OCP.STEPControl import STEPControl_AsIs, STEPControl_Reader, STEPControl_Writer
from OCP.STEPCAFControl import STEPCAFControl_Writer
from OCP.TCollection import TCollection_ExtendedString as Text
from OCP.TDataStd import TDataStd_Name
from OCP.TDocStd import TDocStd_Document
from OCP.TopAbs import TopAbs_SOLID
from OCP.TopExp import TopExp_Explorer
from OCP.TopLoc import TopLoc_Location
from OCP.XCAFDoc import XCAFDoc_ColorGen, XCAFDoc_DocumentTool
from OCP.gp import gp_Trsf

CAD = Path(__file__).resolve().parents[3] / "cad"
TABLE = CAD / "WM-100-Rotary-Table.step"
MASTERS = {
    "vise": CAD / "WM-100-Vise-Base.step",
    "flat_large": CAD / "jaws/WM-100-Flat-Large-R.step",
    "flat_small": CAD / "jaws/WM-100-Flat-Small-R.step",
    "round": CAD / "jaws/WM-100-V-Jaw-R.step",
    "insert": CAD / "jaws/WM-100-V-Insert-R.step",
    "h35": CAD / "jaws/WM-100-H35-R.step",
}
KITS = {
    "small": ("flat_small",), "large": ("flat_large",),
    "small_v": ("round", "insert"), "big_v": ("round",),
    "h35": ("h35",), "vise": (),
}


def parts(shape, kind=TopAbs_SOLID):
    it = TopExp_Explorer(shape, kind)
    while it.More():
        yield it.Current()
        it.Next()


def read(data):
    reader = STEPControl_Reader()
    if reader.ReadStream("model.step", BytesIO(data)) != IFSelect_RetDone or not reader.TransferRoots():
        raise ValueError("Cannot read STEP")
    solids = list(parts(reader.OneShape()))
    if not solids or not all(BRepCheck_Analyzer(s).IsValid() for s in solids):
        raise ValueError("Invalid STEP solid")
    return solids


def location(side=1, x=0., y=0., z=0.):
    # The left occurrence is a half-turn about the vise origin. Keep Z up.
    tr = gp_Trsf()
    tr.SetValues(side, 0, 0, x, 0, side, 0, y, 0, 0, 1, z)
    return TopLoc_Location(tr)


def name(label, text):
    TDataStd_Name.Set_s(label, Text(text))


class Assembly:
    def __init__(self, title):
        self.doc = TDocStd_Document(Text("BinXCAF"))
        self.shapes = XCAFDoc_DocumentTool.ShapeTool_s(self.doc.Main())
        self.colors = XCAFDoc_DocumentTool.ColorTool_s(self.doc.Main())
        self.root = self.group(title)

    def group(self, title):
        label = self.shapes.NewShape()
        name(label, title)
        return label

    def add(self, parent, title, solid, rgb, pose=TopLoc_Location()):
        # Bake the part's existing STEP placement into its definition exactly once.
        body = BRepBuilderAPI_Transform(solid.Located(TopLoc_Location()),
                                       solid.Location().Transformation(), True).Shape()
        label = self.shapes.AddShape(body, False)
        name(label, title)
        color = Quantity_Color(*(v / 255 for v in rgb), Quantity_TOC_sRGB)
        self.colors.SetColor(label, color, XCAFDoc_ColorGen)
        name(self.shapes.AddComponent(parent, label, pose), title)

    def writer(self):
        self.shapes.UpdateAssemblies()
        writer = STEPCAFControl_Writer()
        writer.SetNameMode(True)
        writer.SetColorMode(True)
        if not writer.Transfer(self.doc):
            raise RuntimeError("Cannot export STEP assembly")
        return writer


def stable_styles(text):
    """OCCT emits one style group per part in pointer order. Keep geometry IDs intact."""
    group = "MECHANICAL_DESIGN_GEOMETRIC_PRESENTATION_REPRESENTATION"
    start = re.search(rf"^#(\d+) = {group}", text, re.M)
    if not start:
        return text
    end = text.index("ENDSEC;", start.start())
    styles = text[start.start():end].replace("\n", "")
    colors, groups = [], {}
    for entity, value in re.findall(r"#(\d+) = (.*?);", styles):
        if value.startswith(group):
            # Each presentation references the geometric context of one solid.
            context = int(re.search(r",#(\d+)\)$", value)[1])
            if context in groups:
                raise ValueError("Unexpected shared presentation context")
            groups[context] = []
        if value.startswith("COLOUR_RGB("):
            colors.append((entity, value))
        else:
            groups[context].append((entity, value))
    # Several parts may use the same color. Allocate the shared definitions first.
    records = sorted(colors, key=lambda row: row[1])
    for context in sorted(groups):
        records.extend(groups[context])
    first = int(start[1])
    ids = {old: str(i) for i, (old, _) in enumerate(records, first)}
    if set(map(int, ids)) != set(range(first, first + styles.count(";"))):
        raise ValueError("Unexpected STEP style section")
    def remap(match):
        return "#" + ids.get(match[1], match[1])
    block = "".join(f"#{ids[old]} = {re.sub('#([0-9]+)', remap, value)};\n"
                    for old, value in records)
    return text[:start.start()] + block + text[end:]


def step_text(writer):
    stream = BytesIO()
    if writer.WriteStream(stream) != IFSelect_RetDone:
        raise RuntimeError("STEP write failed")
    text = stable_styles(stream.getvalue().decode("ascii").replace("\r", ""))
    return re.sub(r"'\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d'", "'2026-12-18T00:00:00'", text, count=1)


def reference(vise, jaw, high):
    """The two legacy presets use a 30 mm opening and a shared moving component."""
    rail, screw, right, _, center = vise
    asm = Assembly("WM100FX_H35_Vise_30" if high else "WM100-cube_small-30mm")
    body = asm.group("Vise-body")
    asm.add(body, "Rail", rail, (133, 154, 176))
    asm.add(body, "Lead-screw", screw, (197, 153, 91))
    asm.add(body, "Center-block", center, (113, 139, 161))
    name(asm.shapes.AddComponent(asm.root, body, location()), "Vise-body")
    moving = asm.group("Moving-jaw")
    asm.add(moving, "Slider", right, (156, 180, 201))
    asm.add(moving, "Jaw", jaw, (39, 123, 143) if high else (38, 112, 165))
    travel = 15. - (6.8 if high else 4.)
    for side, label in [(-1, "Moving-L"), (1, "Moving-R")]:
        pose = location(side, y=side * travel)
        name(asm.shapes.AddComponent(asm.root, moving, pose), label)
    return step_text(asm.writer())


def template(key, models):
    """Leave only base/left/right occurrence transforms for the Rust STEP exporter."""
    rail, screw, right, left, center = models["vise"]
    items = [("Rail", rail), ("LeadScrew", screw), ("Center", center),
             ("Slide_R", right), ("Slide_L", left)]
    for side, code in [(1, "R"), (-1, "L")]:
        for part in KITS[key]:
            items.append((part + "_" + code, models[part][0].Moved(location(side))))
    asm = Assembly("WM100FX_" + key)
    tags = []
    for i, (title, solid) in enumerate(items):
        slot = title[-1] if title.endswith(("_R", "_L")) else "B"
        tint = (116, 140, 164) if i < 5 else (230, 148, 45) if title.startswith("insert") else (26, 157, 144)
        tag = 311 + i
        asm.add(asm.root, "WM100FX_" + title, solid, tint, location(x=tag))
        tags.append((tag, slot))
    text = step_text(asm.writer())
    for tag, slot in tags:
        pattern = (rf"(#(\d+) = CARTESIAN_POINT\('',)\({tag}\.,0\.,0\.\)(\);)\n"
                   r"(#(\d+) = DIRECTION\('',)\(0\.,0\.,1\.\)(\);)\n"
                   r"(#(\d+) = DIRECTION\('',)\(1\.,0\.,-?0\.\)(\);)")
        m = re.search(pattern, text)
        if not m or f"AXIS2_PLACEMENT_3D('',#{m[2]},#{m[5]},#{m[8]})" not in text:
            raise ValueError(f"Unexpected STEP placement in {key}, tag {tag}")
        replacement = f"{m[1]}@{slot}@{m[3]}\n{m[4]}@Z@{m[6]}\n{m[7]}@X@{m[9]}"
        text = text[:m.start()] + replacement + text[m.end():]
    return text


def export_models(out):
    data = {key: path.read_bytes() for key, path in MASTERS.items()}
    models = {key: read(raw) for key, raw in data.items()}
    # The other four occurrences are M5 screws, excluded from the plugin preview.
    disk, gauge, *screws = read(TABLE.read_bytes())
    if len(screws) != 4:
        raise ValueError("Unexpected WM-100 rotary table assembly")
    for key, part in [("C_Table", disk), ("Gauge", gauge)]:
        writer = STEPControl_Writer()
        if writer.Transfer(part, STEPControl_AsIs) != IFSelect_RetDone:
            raise RuntimeError(f"Cannot export {key}")
        data[key] = step_text(writer).encode("ascii")
    for key, jaw in [("H35_Vise_30", "h35"), ("Thin_Vise_30", "flat_small")]:
        data[key] = reference(models["vise"], models[jaw][0], jaw == "h35").encode("ascii")
    for key, raw in data.items():
        (out / f"WM100FX_{key}.step").write_bytes(raw)
    for key in KITS:
        (out / f"WM100FX_{key}.tpl").write_bytes(template(key, models).encode("ascii"))
    return data
