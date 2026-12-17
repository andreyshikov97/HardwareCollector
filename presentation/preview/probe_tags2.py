import json, urllib.request, collections
SRV = "http://192.168.0.166/api_jsonrpc.php"
def call(method, params, token=None):
    body = json.dumps({"jsonrpc":"2.0","method":method,"params":params,"id":1}, ensure_ascii=False).encode("utf-8")
    req = urllib.request.Request(SRV, data=body, headers={"Content-Type":"application/json-rpc"})
    if token: req.add_header("Authorization", "Bearer " + token)
    with urllib.request.urlopen(req, timeout=90) as r:
        resp = json.loads(r.read().decode("utf-8"))
    if "error" in resp:
        raise RuntimeError(method + ": " + json.dumps(resp["error"], ensure_ascii=False))
    return resp["result"]
token = open("presentation/preview/token.txt").read()
items = call("item.get", {"output":["itemid","name","key_","value_type","units","lastvalue","state","status","templateid","flags"], "selectTags":"extend", "hostids":["10834"], "sortfield":"name"}, token)
comp = collections.Counter()
for it in items:
    if not it["key_"].startswith("hwmetrics."): continue
    tags = {t["tag"]: t.get("value","") for t in it.get("tags", [])}
    comp[tags.get("component","(none)")] += 1
print("hw items:", sum(comp.values()), "components:", dict(sorted(comp.items())))
# prototypes tags from template
titems = call("itemprototype.get", {"output":["itemid","key_","name"], "selectTags":"extend", "templateids":["10858"], "limit":100}, token)
pc = collections.Counter()
for it in titems:
    tags = {t["tag"]: t.get("value","") for t in it.get("tags", [])}
    pc[tags.get("component","(none)")] += 1
print("prototypes:", len(titems), "components:", dict(sorted(pc.items())))
