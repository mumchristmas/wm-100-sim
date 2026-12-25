"""Exercise the native DLL against a disposable Documents tree, never the live hub."""
import _ctypes
import copy
import json
import os
from pathlib import Path
import shutil
import tempfile
from xml.etree import ElementTree as ET
from zipfile import ZipFile

from native_fixture import Bridge, export, invoke, lab, pose, request, sha, snapshot


def existing(row):
    return dict(id=row["id"], signature=row["signature"], priorLabel=row["label"])


def run(tmp):
    hub, dll = lab(tmp)
    db = tmp / "Documents/XrizoHub/Data/Fixture"
    local = tmp / "Local/WM100FX-Placement"
    receipts = local / "HubSync"
    db.mkdir(parents=True)
    foreign = db / "WM100FX_外部文件.xrfixture"
    foreign.write_bytes(b"other program owns this file")
    before = snapshot(hub)
    ui = Bridge(dll, expected_id=b"wm_fixture_native")

    def names():
        return {p.name for p in db.glob("*.xrfixture")}

    def get(row):
        return next(p for p in invoke(ui, "catalog")["plans"] if p["id"] == row["id"])

    def saved(label, cfg, row=None):
        replace = dict(update=row["id"], prior=row["signature"], priorLabel=row["label"]) if row else {}
        return invoke(ui, "savePlan", label=label, model="case35", key="", config=cfg, **replace)

    def applied(out):
        row, ack = out["saved"], out["sync"]
        assert ack["synced"], ack.get("message")
        file = Path(ack["path"])
        assert file.parent == db and file.name.startswith("WM100FX_")
        with ZipFile(file) as z:
            assert not z.testzip()
            doc = ET.fromstring(z.read("fixture.xml"))
            assert doc.get("displayName") == ack["name"] == json.loads(z.read("config/fixture.json"))["name"]
            assert doc.get("fixtureUid") == ack["uid"] and ack["name"].startswith(row["label"] + " · ")
            assert doc.get("pluginId") == "wm_fixture_native"
        assert sha(file) == ack["sha256"] and get(row)["hub"]["status"] == "synced"
        assert not list(db.glob("*.part"))
        return row, file

    def withdraw(row):
        return invoke(ui, "deletePlan", **existing(row), confirmed=True)

    def rename(row, label):
        return invoke(ui, "renamePlan", **existing(row), label=label)

    def receipt(row):
        return receipts / (row["id"] + ".json")

    try:
        ui.enable()
        ui.do(phase="native")
        demo = invoke(ui, "catalog")["plans"][0]
        assert demo["demo"] and demo["hub"]["status"] == "local" and names() == {foreign.name}
        # Saving an incomplete local design must not claim a slot in the library.
        blank = pose(30, 50, 56)
        draft = copy.deepcopy(blank)
        draft["blank"]["included"] = False
        a = saved("自有 试件", draft)
        assert not a["sync"]["synced"] and "毛坯" in a["sync"]["message"]
        assert names() == {foreign.name}
        a, p = applied(saved("自有 试件", blank, a["saved"]))
        copy1, copyfile = applied(saved(a["label"], blank))
        assert copy1["id"] != a["id"] and copyfile != p and len(names()) == 3
        assert get(copy1)["hub"]["name"] != get(a)["hub"]["name"]
        prior = snapshot(db)
        a, _ = applied(saved(a["label"], blank, a))
        assert snapshot(db) == prior
        ui.disable()
        ui.enable()
        ui.do(phase="native")
        assert get(a)["hub"]["status"] == "synced" and snapshot(db) == prior
        assert "error" in request(ui, "deletePlan", **existing(a), confirmed=False)
        renamed, q = applied(rename(a, "装配 Ⅱ — H35"))
        assert not p.exists() and len(names()) == 3 and renamed["id"] == a["id"]
        assert "error" in request(ui, "renamePlan", **existing(a), label="旧名覆盖")
        assert "error" in request(ui, "deletePlan", **existing(a), confirmed=True)
        assert "error" in request(ui, "savePlan", label=a["label"], model="case35", config=blank,
                                  update=a["id"], prior=a["signature"], priorLabel=a["label"])
        changes = copy.deepcopy(blank)
        changes["blank"]["h"] = 42
        newer, h = applied(saved("改名并更新", changes, renamed))
        assert not q.exists() and len(names()) == 3 and newer["id"] == a["id"]
        with ZipFile(h) as z:
            assert json.loads(z.read("config/fixture.json"))["stockHeight"] == 42
        assert "error" in request(ui, "deletePlan", **existing(renamed), confirmed=True)
        draft2 = saved("待完成", draft, newer)
        assert not draft2["sync"]["synced"] and get(draft2["saved"])["hub"]["status"] == "older"
        assert h.exists() and len(names()) == 3
        assert withdraw(draft2["saved"])["withdrawn"] and not h.exists()
        assert copyfile.exists() and withdraw(copy1)["withdrawn"] and not copyfile.exists()
        assert names() == {foreign.name}
        print("PASS automatic save, idempotency, same-name copies, rename, update, stale commands, drafts, delete", flush=True)

        # Only the file we created can be retired. Neither a matching prefix nor
        # even a byte-for-byte user replacement establishes plugin ownership.
        row, p = applied(saved("保护外部内容", blank))
        external = db / "自行导入.xrfixture"
        shutil.copyfile(p, external)
        user_hash = sha(external)
        replacement = db / "external.swap"
        shutil.copyfile(p, replacement)
        replacement.replace(p)
        assert get(row)["hub"]["status"] == "conflict"
        conflict = rename(row, "外部替换")
        assert not conflict["sync"]["synced"] and len(names()) == 3 and p.exists()
        refused = withdraw(conflict["saved"])
        assert refused["removed"] and not refused["withdrawn"] and "保留" in refused["message"]
        assert sha(p) == user_hash
        keep = snapshot(db)

        row, p = applied(saved("外部编辑", blank))
        modified = bytearray(p.read_bytes())
        modified[-1] ^= 1
        stamp = p.stat()
        p.write_bytes(modified)
        os.utime(p, ns=(stamp.st_atime_ns, stamp.st_mtime_ns))
        assert get(row)["hub"]["status"] == "conflict"
        out = saved("不覆盖", changes, row)
        assert not out["sync"]["synced"] and not withdraw(out["saved"])["withdrawn"]
        assert p.read_bytes() == modified
        for f, stamp in keep.items():
            assert snapshot(db)[f] == stamp

        row, p = applied(saved("取消授权", blank))
        receipt(row).unlink()
        assert get(row)["hub"]["status"] == "local"
        export(ui, row, "同名")
        assert not withdraw(row)["withdrawn"] and p.is_file()
        row, p = applied(saved("更换记录", blank))
        book = receipt(row)
        raw = book.read_bytes()
        changed = json.loads(raw)
        changed["current"]["file"] = "../" + external.name
        book.write_text(json.dumps(changed))
        assert get(row)["hub"]["status"] == "unavailable"
        assert "error" in request(ui, "deletePlan", **existing(row), confirmed=True)
        assert p.exists() and sha(external) == user_hash
        book.write_bytes(raw)
        assert withdraw(row)["withdrawn"]
        row, p = applied(saved("关联文件", blank))
        link = db / "外部引用.xrfixture"
        os.link(p, link)
        assert not withdraw(row)["withdrawn"] and sha(p) == sha(link)
        print("PASS unmanaged prefixes, manual imports, identical replacements, edited bytes, lost/corrupt receipts and hard links", flush=True)

        row, p = applied(saved("占用检查", blank))
        before_lock = snapshot(db)
        # Windows readers that don't share DELETE must block replacement.
        with p.open("rb"):
            changed = rename(row, "已在本机改名")
            assert not changed["sync"]["synced"] and snapshot(db) == before_lock
            assert "error" in request(ui, "deletePlan", **existing(changed["saved"]), confirmed=True)
        row = changed["saved"]
        assert get(row)["hub"]["status"] == "older"
        new = export(ui, row)
        assert not p.exists() and Path(new["path"]).exists()
        missing = Path(new["path"])
        for i in range(3):
            missing.unlink()
            assert get(row)["hub"]["status"] == "missing"
            assert export(ui, row)["synced"] and missing.exists()
            assert get(row)["hub"]["status"] == "synced"
            assert export(ui, row)["synced"]
        # Delete rollback when the local recycle directory cannot be created.
        recycled = local / "Trash"
        if recycled.exists():
            recycled.rename(local / "Recycle saved")
        recycled.write_bytes(b"local obstacle")
        try:
            assert "error" in request(ui, "deletePlan", **existing(row), confirmed=True)
            assert get(row)["hub"]["status"] == "synced" and missing.exists()
        finally:
            recycled.unlink()
        assert withdraw(row)["withdrawn"]
        print("PASS locked reader, local-only rename, retry, missing Hub package repair and failed-delete rollback", flush=True)

        # Reconstruct three interrupted commits using actual identities from the test disk.
        for point in ("staged", "published", "retired"):
            row, old = applied(saved("故障恢复", blank))
            book = receipt(row)
            oldrec = json.loads(book.read_bytes())["current"]
            parked = tmp / "previous.package"
            old.rename(parked)
            newer, new = applied(rename(row, "恢复到新版本"))
            state = json.loads(book.read_bytes())
            state["pending"], state["current"] = state["current"], oldrec
            if point != "retired":
                parked.rename(old)
            else:
                parked.unlink()
            if point == "staged":
                new.rename(new.with_suffix(".%x.part" % state["pending"]["stage"]))
            book.write_text(json.dumps(state))
            assert get(newer)["hub"]["status"] == "pending"
            assert export(ui, newer)["synced"]
            assert new.exists() and not old.exists() and not list(db.glob("*.part"))
            assert get(newer)["hub"]["status"] == "synced" and withdraw(newer)["withdrawn"]
        print("PASS interrupted publish at all three commit stages", flush=True)

        restored = snapshot(db)
        demo, p = applied(rename(demo, "重命名的 H35"))
        assert demo["demo"] and get(demo)["label"] == demo["label"]
        assert withdraw(demo)["withdrawn"] and snapshot(db) == restored
        assert all(r["id"] != demo["id"] for r in invoke(ui, "catalog")["plans"])
        assert foreign.read_bytes() == b"other program owns this file" and sha(external) == user_hash
        pending = ui.send("placement.savePlan", json.dumps(dict(model="case35", config=blank, key="", label="关窗保存")))
        assert pending.get("busy") or pending["sync"]["synced"]
        ui.disable()
        ui.enable()
        ui.do(phase="native")
        final = next(r for r in invoke(ui, "catalog")["plans"] if r["label"] == "关窗保存")
        assert get(final)["hub"]["status"] == "synced" and withdraw(final)["withdrawn"]
        assert snapshot(db) == restored and snapshot(hub) == before
        assert not list(db.glob("*.part")) and not list(receipts.glob("*.tmp"))
        print("PASS demo rename/removal, save on panel close, unaffected third parties and host", flush=True)
    finally:
        ui.disable()
        ui.close()
        _ctypes.FreeLibrary(ui.lib._handle)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="WM100-lib-") as folder:
        run(Path(folder))
