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
hostid = "10834"
host = call("host.get", {"output":"extend","hostids":[hostid],"selectTags":"extend","selectInterfaces":"extend"}, token)
groups = call("hostgroup.get", {"output":["groupid","name"],"hostids":[hostid]}, token)
items = call("item.get", {"output":["itemid","name","key_","value_type","units","lastvalue","prevvalue","lastclock","state","error","status","description","tags","templateid","flags"], "hostids":[hostid], "sortfield":"name"}, token)
triggers = call("trigger.get", {"output":["triggerid","description","priority","value","state","error","expression","opdata","tags"], "hostids":[hostid], "sortfield":"description"}, token)
json.dump({"host":host,"groups":groups,"items":items,"triggers":triggers}, open("presentation/preview/zbx_host_data.json","w",encoding="utf-8"), ensure_ascii=False, indent=1)
lines = []
lines.append("HOSTIDS: " + hostid + " | GROUPS: " + ", ".join("%s(%s)" % (g["name"], g["groupid"]) for g in groups))
lines.append("HOST TAGS: " + json.dumps(host[0].get("tags"), ensure_ascii=False))
lines.append("")
lines.append("== HW ITEMS (%d) ==" % len([i for i in items if i["key_"].startswith("hwmetrics.")]))
for it in items:
    if not it["key_"].startswith("hwmetrics."): continue
    lines.append("%-9s | %-48s | %-72s | vt=%s | u=%-6s | last=%s | lc=%s | st=%s | tags=%s" % (
        it["itemid"], it["name"][:48], it["key_"][:72], it["value_type"], it["units"], str(it["lastvalue"])[:24], it["lastclock"], it["state"], ",".join(t["tag"]+":"+t.get("value","") for t in it.get("tags", []))))
lines.append("")
lines.append("== NON-HW ITEMS (%d) ==" % len([i for i in items if not i["key_"].startswith("hwmetrics.")]))
for it in items:
    if it["key_"].startswith("hwmetrics."): continue
    lines.append("%-9s | %-40s | %s" % (it["itemid"], it["name"][:40], it["key_"][:60]))
lines.append("")
lines.append("== TRIGGERS (%d) ==" % len(triggers))
for t in triggers:
    lines.append("prio=%s val=%s st=%s | %s | tags=%s" % (t["priority"], t["value"], t["state"], t["description"], ",".join(x["tag"]+":"+x.get("value","") for x in t.get("tags", []))))
open("presentation/preview/zbx_host_data.txt","w",encoding="utf-8").write("\n".join(lines))
print("items", len(items), "hw", len([i for i in items if i["key_"].startswith("hwmetrics.")]), "triggers", len(triggers))
