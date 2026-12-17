import json, urllib.request
SRV = "http://192.168.0.166/api_jsonrpc.php"
def call(method, params, token=None):
    body = json.dumps({"jsonrpc":"2.0","method":method,"params":params,"id":1}, ensure_ascii=False).encode("utf-8")
    req = urllib.request.Request(SRV, data=body, headers={"Content-Type":"application/json-rpc"})
    if token: req.add_header("Authorization", "Bearer " + token)
    with urllib.request.urlopen(req, timeout=60) as r:
        resp = json.loads(r.read().decode("utf-8"))
    if "error" in resp:
        raise RuntimeError(method + ": " + json.dumps(resp["error"], ensure_ascii=False))
    return resp["result"]
token = call("user.login", {"username":"Admin","password":"zabbix"})
host = call("host.get", {"output":"extend","hostids":["10834"],"selectGroups":"extend","selectTags":"extend","selectInterfaces":"extend"}, token)
open("presentation/preview/host_raw.json","w",encoding="utf-8").write(json.dumps(host, ensure_ascii=False, indent=1))
print(list(host[0].keys()))
