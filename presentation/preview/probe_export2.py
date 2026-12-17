import json, urllib.request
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
exp = json.loads(call("configuration.export", {"options": {"dashboards": ["1","57","439","440"]}, "format": "json"}, token))
open("presentation/preview/dash_export_multi.json","w",encoding="utf-8").write(json.dumps(exp, ensure_ascii=False, indent=1))
for d in exp["zabbix_export"]["dashboards"]:
    print("=== DASH:", d["name"], "keys:", list(d.keys()))
    for pi, pg in enumerate(d.get("pages", [])):
        for w in pg.get("widgets", []):
            t = w["type"]
            if t in ("item","gauge","svggraph","problems","honeycomb","toptriggers","hostnavigator","itemnavigator","graph","map","clock","systeminfo","hostavail","plaintext","multiline"):
                fs = ["%s[%s]=%s" % (f["name"], f["type"], str(f.get("value"))[:60]) for f in w.get("fields", [])]
                print(" p%d %-12s %-34s | %s" % (pi, t, w.get("name","")[:34], " ; ".join(fs[:14])))
