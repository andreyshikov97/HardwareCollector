import json, collections
d = json.load(open("presentation/preview/zbx_host_data.json", encoding="utf-8"))
items = [i for i in d["items"] if i["key_"].startswith("hwmetrics.")]
tagsets = collections.Counter()
for i in items:
    tagsets[tuple(sorted((t["tag"], t.get("value","")) for t in i.get("tags", [])))] += 1
print("distinct tagsets:", len(tagsets))
for k,v in tagsets.most_common(12):
    print(v, k)
t = json.load(open("tools/template_source.json", encoding="utf-8"))
tpl = t["zabbix_export"]["templates"][0]
print("template keys:", list(tpl.keys()))
it = tpl["items"][0]
print("first item keys:", list(it.keys()), "tags:", it.get("tags"))
