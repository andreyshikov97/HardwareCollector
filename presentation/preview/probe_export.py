import json, urllib.request, sys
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
token = call("user.login", {"username":"Admin","password":"zabbix"})
open("presentation/preview/token.txt","w").write(token)
# 1. export dashboard 2 to inspect schema
exp = call("configuration.export", {"options": {"dashboards": ["2"]}, "format": "json"}, token)
open("presentation/preview/dash_export_sample.json","w",encoding="utf-8").write(exp)
print("export len", len(exp), "head:", exp[:200].replace("\n"," "))
# 2. check template item tags
tpl = call("template.get", {"output":["templateid","host","name"], "filter":{"host":"HwCollector Hardware Metrics"}}, token)
print("tpl", tpl)
tid = tpl[0]["templateid"]
titems = call("item.get", {"output":["itemid","key_","tags"], "templateids":[tid], "limit":5}, token)
print("template items sample:", json.dumps(titems, ensure_ascii=False)[:600])
hitems = call("item.get", {"output":["itemid","key_","tags"], "hostids":["10834"], "search":{"key_":"hwmetrics.summary"}, "startSearch":True}, token)
print("host summary items:", json.dumps(hitems, ensure_ascii=False)[:800])
# 3. check widget types available via dashboard widget list? settings?
try:
    wtypes = call("dashboard.widget.get", {"output":"extend"}, token)
    print("widget.get:", wtypes)
except Exception as e:
    print("dashboard.widget.get err:", e)
