import json, collections
d = json.load(open("presentation/preview/dashboards.json", encoding="utf-8"))
types = collections.Counter()
examples = {}
for dash in d:
    for pg in dash.get("pages", []):
        for w in pg.get("widgets", []):
            t = w["type"]
            types[t] += 1
            if t not in examples:
                examples[t] = w
for t, c in types.most_common():
    print(t, c)
print("----")
for t, w in examples.items():
    print("TYPE", t, "| fields:", ", ".join(f["name"] + "=" + str(f["value"])[:40] for f in w.get("fields", [])))
