import json, collections
d = json.load(open("presentation/preview/dashboards.json", encoding="utf-8"))
seen = {}
legend_vals = collections.Counter()
for dash in d:
    for pg in dash.get("pages", []):
        for w in pg.get("widgets", []):
            t = w["type"]
            if t not in seen:
                seen[t] = {}
            for f in w.get("fields", []):
                seen[t].setdefault(f["name"], set()).add(f["type"])
            if t == "svggraph":
                for f in w.get("fields", []):
                    if f["name"] in ("legend","righty","show_problems","fill","lefty_min","lefty_max"):
                        legend_vals[(f["name"], f["value"])] += 1
for t, m in seen.items():
    print("==", t)
    for name, types in sorted(m.items()):
        if any(x in name for x in ["ds.", "thresholds."]) and name.count(".") > 1:
            continue
        print("  ", name, sorted(types))
print("svggraph option values:")
for k, v in sorted(legend_vals.items()):
    print("  ", k, v)
