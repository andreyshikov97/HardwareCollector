import json, io
exp = json.load(open("presentation/preview/dash_export_multi.json", encoding="utf-8"))
out = io.StringIO()
seen = {}
for d in exp["zabbix_export"]["dashboards"]:
    for pg in d.get("pages", []):
        for w in pg.get("widgets", []):
            t = w["type"]
            if t not in seen:
                seen[t] = w
for t in sorted(seen):
    w = seen[t]
    out.write("==== TYPE %s ====\n" % t)
    ww = {k:v for k,v in w.items() if k != "fields"}
    out.write(json.dumps(ww, ensure_ascii=False, indent=1) + "\n")
    out.write("fields:\n")
    for f in w.get("fields", []):
        out.write("  %s [%s] = %s\n" % (f["name"], f["type"], json.dumps(f.get("value"), ensure_ascii=False)))
    out.write("\n")
# also list all distinct field names per type across all dashboards
out.write("\n==== FIELD NAMES PER TYPE (all) ====\n")
allf = {}
for d in exp["zabbix_export"]["dashboards"]:
    for pg in d.get("pages", []):
        for w in pg.get("widgets", []):
            s = allf.setdefault(w["type"], {})
            for f in w.get("fields", []):
                nm = f["name"]
                base = nm
                # collapse indexed names for readability
                import re
                base = re.sub(r"(\.\d+)+", ".N", nm)
                s.setdefault(base, set()).add(f["type"])
for t in sorted(allf):
    out.write("-- %s\n" % t)
    for nm, types in sorted(allf[t].items()):
        out.write("   %-28s %s\n" % (nm, ",".join(sorted(types))))
open("presentation/preview/widget_schema.txt","w",encoding="utf-8").write(out.getvalue())
print("written", len(out.getvalue()))
