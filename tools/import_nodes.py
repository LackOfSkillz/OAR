"""tools/import_nodes.py -- herb and ore spawn points from Questie's Forever data (decision D10/D11).

Gary (2026-11-13): "pull the node map into our database". QuestieDB's Forever
objects already carry every herb and ore node with its spawn points per zone,
in Forever's own areas (Zephras Isle included), so no other source is needed.
Writes private/Outrider_Data_Nodes (public since D20, 2026-11-28; GPLv3,
QuestieDB's upstream rights stay with the Questie authors).

2026-11-29 (Gary: "more accurate node locations on the map"): the newest
saved Questie zip is used (version order), and the nodes Outrider recorded
on WoW Forever (SavedVariables ns.db.global.nodes, gathered or seen, read
only) are added as rows marked checked = true: real Forever spots. The
QuestieDB points stay verified = false.

Usage:  py tools/import_nodes.py [path\\to\\QuestieDB] [--out DIR] [--no-seen]
Deploy with tools/deploy.ps1 (it copies private/Outrider_Data_*).
Every point is community data, verified = false until Gary gathers there.
"""
import json, os, re, shutil, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import import_questie as q
import import_mobs as mobs

OUT = os.path.join(q.ROOT, "private", "Outrider_Data_Nodes")
HERBS = {"Peacebloom", "Silverleaf", "Earthroot", "Mageroyal", "Briarthorn", "Stranglekelp", "Bruiseweed",
         "Wild Steelbloom", "Kingsblood", "Liferoot", "Fadeleaf", "Goldthorn", "Khadgar's Whisker", "Firebloom",
         "Purple Lotus", "Sungrass", "Gromsblood", "Golden Sansam", "Dreamfoil", "Mountain Silversage",
         "Plaguebloom", "Icecap", "Black Lotus", "Grave Moss", "Wintersbite", "Arthas' Tears", "Blindweed",
         "Ghost Mushroom", "Marefoil", "Demonsage", "Death Lotus", "Frilled Lichen", "Rosecap", "Stranglevine"}


def kind_of(name):
    if name in HERBS:
        return "herb"
    if name.endswith(" Vein") or name.endswith(" Deposit"):
        return "ore"
    return None


# item names a node drops, recorded when the loot named the node
ORE_ITEM = {"Copper Ore": "Copper Vein", "Tin Ore": "Tin Vein", "Iron Ore": "Iron Deposit", "Silver Ore": "Silver Vein",
            "Gold Ore": "Gold Vein", "Mithril Ore": "Mithril Deposit", "Truesilver Ore": "Truesilver Deposit",
            "Thorium Ore": "Small Thorium Vein", "Dark Iron Ore": "Dark Iron Deposit"}


def recorded_nodes(cfg):
    """{(mapID, name, kind): [(x, y)]} from Outrider's saved node list (read only)"""
    sv = os.path.join(cfg.get("wtfAccountDir", ""), "SavedVariables", "Outrider.lua")
    if not os.path.exists(sv):
        print("no SavedVariables at", sv, "- no recorded nodes added")
        return {}
    text = open(sv, encoding="utf-8", errors="replace").read()
    out = {}
    for m in re.finditer(r"\{([^{}]*)\}", text):
        b = m.group(1)
        if '["firstSeen"]' not in b:
            continue
        k = re.search(r'\["kind"\] = "(herb|ore)"', b)
        mp, x, y = (re.search(r'\["%s"\] = ([-\d.e]+)' % f, b) for f in ("mapID", "x", "y"))
        name = re.search(r'\["name"\] = "([^"]*)"', b)
        if not (k and mp and x and y and name):
            continue
        nm = ORE_ITEM.get(name.group(1), name.group(1))
        out.setdefault((int(mp.group(1)), nm, k.group(1)), []).append((float(x.group(1)), float(y.group(1))))
    return out


def main():
    argv = sys.argv[1:]
    out_dir = OUT
    if "--out" in argv:
        i = argv.index("--out")
        out_dir = os.path.abspath(argv[i + 1])
        argv = argv[:i] + argv[i + 2:]
    args = [a for a in argv if not a.startswith("--")]
    cfg = json.load(open(os.path.join(q.ROOT, "tools", "local.json"), encoding="utf-8-sig"))
    qdb = mobs.find_questiedb(args, cfg)
    meta, get = q.read_meta(os.path.join(qdb, "QuestieDB_Forever.toc"))
    area_map = q.read_area_map(qdb)
    version = meta.get("X-BUILD-COMMIT", "?")
    oids = sorted({int(m.group(1)) for k in meta for m in [re.match(r"^X-Object-(\d+)-S$", k)] if m})
    by_map, total = {}, 0
    for oid in oids:
        row = q.cbor(get("X-Object-%d-S" % oid))
        if not isinstance(row, dict) or not row.get(1):
            continue
        name = row[1]
        kind = kind_of(name)
        raw = kind and get("X-Object-%d-4" % oid)
        if not raw:
            continue
        spawns = q.cbor(raw)
        for area, pts in (spawns.items() if isinstance(spawns, dict) else []):
            ui = area_map.get(area)
            if not ui:
                continue
            points = []
            for p in q.lua_array(pts):
                p = q.lua_array(p)
                if len(p) >= 2 and p[0] is not None and 0 <= p[0] <= 100 and 0 <= p[1] <= 100:
                    points.append((p[0] / 100.0, p[1] / 100.0))
            if points:
                entry = by_map.setdefault(ui, {}).setdefault((name, kind), [])
                entry.extend(points)
                total += len(points)
    checked, nchecked = {}, 0
    if "--no-seen" not in argv:
        for (ui, name, kind), pts in recorded_nodes(cfg).items():
            checked.setdefault(ui, {})[(name, kind)] = pts
            nchecked += len(pts)
    os.makedirs(out_dir, exist_ok=True)
    with open(os.path.join(out_dir, "Outrider_Data_Nodes.toc"), "w", encoding="utf-8", newline="\r\n") as f:
        f.write("## Interface: 16001\n## Title: Outrider Data: herb and ore nodes\n")
        f.write("## Notes: Herb and ore spawns from QuestieDB (GPLv3, upstream rights stay with the Questie authors) plus spots Outrider recorded in game.\n")
        f.write("## LoadOnDemand: 1\n## X-Source: QuestieDB %s\n\nData.lua\n" % version)
    with open(os.path.join(out_dir, "Data.lua"), "w", encoding="utf-8", newline="\n") as f:
        f.write("-- GENERATED by tools/import_nodes.py from QuestieDB %s and Outrider's recorded nodes.\n" % version)
        f.write("-- Source: QuestieDB (https://github.com/Questie/Questie), GPLv3 per its LICENSE.md; the\n")
        f.write("-- Questie authors keep their rights to it. Public under Outrider's GPLv3 (DECISIONS D20).\n")
        f.write("-- { name, kind (herb|ore), {x,y,x,y,...}[, checked] } per uiMapID; map fractions.\n")
        f.write("-- QuestieDB rows: verified = false. checked = true: spots Outrider recorded on WoW Forever.\n")
        f.write("Outrider_DataNodes = { source = %s, maps = {\n" % q.lua_str("QuestieDB " + version))
        for ui in sorted(set(by_map) | set(checked)):
            f.write("[%d]={\n" % ui)
            for (name, kind), pts in sorted(by_map.get(ui, {}).items()):
                f.write("{%s,%s,{%s}},\n" % (q.lua_str(name), q.lua_str(kind), ",".join("%.3f,%.3f" % p for p in pts)))
            for (name, kind), pts in sorted(checked.get(ui, {}).items()):
                f.write("{%s,%s,{%s},true},\n" % (q.lua_str(name), q.lua_str(kind), ",".join("%.3f,%.3f" % p for p in pts)))
            f.write("},\n")
        f.write("} }\n")
    print("recorded in game: %d spots" % nchecked)
    size = os.path.getsize(os.path.join(out_dir, "Data.lua"))
    print("node points %d on %d maps, Data.lua %d KB (Zephras Isle 2521: %d points)" % (
        total, len(by_map), size // 1024, sum(len(v) for v in by_map.get(2521, {}).values())))


if __name__ == "__main__":
    main()
