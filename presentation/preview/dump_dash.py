import json
d = json.load(open("presentation/preview/dashboards.json", encoding="utf-8"))
for dash in d:
    if dash["name"] == "Zabbix server health":
        open("presentation/preview/dash_sample.txt","w",encoding="utf-8").write(json.dumps(dash, ensure_ascii=False, indent=1))
        print("written")
        break
