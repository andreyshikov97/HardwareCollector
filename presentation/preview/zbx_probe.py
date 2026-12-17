import json, urllib.request
SRV = "http://192.168.0.166/api_jsonrpc.php"
def call(method, params, token=None):
    body = json.dumps({"jsonrpc":"2.0","method":method,"params":params,"id":1}, ensure_ascii=False).encode("utf-8")
    req = urllib.request.Request(SRV, data=body, headers={"Content-Type":"application/json-rpc"})
    if token:
        req.add_header("Authorization", "Bearer " + token)
    with urllib.request.urlopen(req, timeout=30) as r:
        resp = json.loads(r.read().decode("utf-8"))
    if "error" in resp:
        raise RuntimeError(method + ": " + json.dumps(resp["error"], ensure_ascii=False))
    return resp["result"]
token = call("user.login", {"username":"Admin","password":"zabbix"})
print("token ok", token[:8] + "...")
dash = call("dashboard.get", {"output":"extend","selectPages":"extend"}, token)
print("dashboards:", len(dash))
for d in dash[:10]:
    print(d.get("dashboardid"), d.get("name"), "pages:", len(d.get("pages", [])))
with open("presentation/preview/dashboards.json","w",encoding="utf-8") as f:
    json.dump(dash, f, ensure_ascii=False, indent=1)
host = call("host.get", {"output":["hostid","host","name"],"filter":{"host":"RABST02"}}, token)
print("host:", host)
open("presentation/preview/token.txt","w").write(token)
