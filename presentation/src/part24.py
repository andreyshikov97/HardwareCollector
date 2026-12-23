# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s42(d):
    s, top = d.content("04 · Эксплуатация", "Эксплуатация и диагностика",
                       "Ежедневный чек-лист занимает пять проверок, а при инциденте достаточно пройти цепочку от файла и службы "
                       "к агенту, Zabbix API и логу.")
    add_accent_card(s, 0.62, 1.78, 5.12, 3.28, accent=C["teal"], bar="top")
    add_text(s, 0.80, 1.90, 4.3, 0.24, "Ежедневный чек-лист", size=11.2, color=C["navy"], bold=True)
    checks = [
        ("Метаданные exe", "`hwcollector.exe` и `hwcollector-service.exe` → FileVersion 1.0.3.0"),
        ("Служба", r"`Get-Service HwCollector` → Running/Automatic; лог `logs\hwcollector-service.log`"),
        ("Снимки", r"`out\hw_state.json` ~13,0 КБ и `out\hw_inventory.json` ~11,4 КБ свежие; нет `src`, `*.ps1` и `hw_metrics.json`"),
        ("Строка здоровья", "`schema=2`, `version=1.0.3`, `summary.health_status=ok`, `collector.errors=[]`, `issues=[]`"),
        ("Агент", "`zabbix_agent2 -c zabbix_agent2.conf -t hwmetrics.state.get` и `-t hwmetrics.inventory.get` → JSON с `\"schema\":2` и своим mode"),
    ]
    for i, (title, text) in enumerate(checks):
        y = 2.22 + i * 0.54
        num_circle(s, 0.80, y + 0.02, 0.27, i + 1, fill=C["teal"], size=7.8)
        add_text(s, 1.16, y - 0.02, 1.25, 0.22, title, size=8.2, color=C["navy"], bold=True)
        add_text(s, 2.38, y - 0.03, 3.18, 0.50, text, size=7.3, color=C["slate"], line_spacing=0.97)
    add_code(s, 0.62, 5.20, 5.12, 1.64, [
        (r"$s = Get-Content out\hw_state.json -Raw -Encoding UTF8 | ConvertFrom-Json", "E2E8F0"),
        (r"$i = Get-Content out\hw_inventory.json -Raw -Encoding UTF8 | ConvertFrom-Json", "E2E8F0"),
        (r'"state=$($s.schema) $($s.collector.version) $($s.collector.mode)"', "7DD3FC"),
        (r'"inventory=$($i.schema) $($i.collector.version) $($i.collector.mode)"', "7DD3FC"),
        ("Get-Service HwCollector | Select Status,StartType", "E2E8F0"),
        (r"Get-Content logs\hwcollector-service.log -Tail 20", "E2E8F0"),
    ], size=8.0, title="ПРОВЕРКА ЗДОРОВЬЯ ОДНИМ БЛОКОМ", padding=0.13)
    cases = [
        ("Нет данных в Zabbix", C["red"],
         "Служба → оба файла → `zabbix_agent2 -c zabbix_agent2.conf -t hwmetrics.state.get` и `-t hwmetrics.inventory.get` → интерфейс хоста IP:10050, привязка шаблонов, `Server=`, firewall → `zabbix_agent2.log` и `hwcollector-service.log`. Проверить, что в `hwmetrics.conf` два ключа, а не старый `hwmetrics.get`."),
        ("Master есть, dependent пустые", C["amber"],
         "Latest data → Item → ошибка preprocessing: JSONPath не совпадает с JSON, `null` в numeric, нужен `STR_REPLACE 'null'→'0'` и `CUSTOM_VALUE=0`; для текста — `STR_REPLACE 'null'→''`. Проверить, что master `history=0` — это норма, смотреть `collected_at`."),
        ("Unsupported у части дисков", C["violet"],
         "Отсутствующие SMART-атрибуты (`pending`, `reported_uncorrect`, NVMe `media_errors`) не должны давать `null is not suitable for Numeric`. Коллектор отдаёт `0`, в прототипе страховка `CUSTOM_VALUE=0`. На стенде 0 unsupported."),
        ("«Снимок устарел»", C["orange"],
         r"`Get-Service HwCollector` и лог службы; ручной запуск `hwcollector.exe -Mode State -NoLog` или `-Mode Inventory -NoLog`; права и место в `out`; сверить `{$HW.STATE.NODATA.PERIOD}`/`{$HW.STATE.DATA.AGE.MAX}` и `{$HW.INVENTORY.NODATA.PERIOD}`/`{$HW.INVENTORY.DATA.AGE.MAX}` с интервалами: State 15m → 45m/1800, Inventory 12h → 26h/129600."),
        ("Ошибка 0x80131515 (LHM)", C["blue"],
         r"Кириллица или спецсимволы в пути к DLL. Разместить библиотеку на ASCII-пути `C:\ProgramData\HWCollector\lib` и указать его в `config\hwcollector.json` → `LhmLibraryPath` (установщик делает это сам)."),
        ("Таймаут и размер снимка", C["teal"],
         "State ~18,3 с, Inventory ~16,1 с; `Timeout=30 с` на агенте/сервере/прокси. Каждый Text < 64 КБ: State ~13,0 КБ, Inventory ~11,4 КБ. При росте отключить `IncludeSmartAttributes`, затем `CollectVolumes`."),
    ]
    for i, (title, col, text) in enumerate(cases):
        x = 5.92 + (i % 2) * 3.44
        y = 1.78 + (i // 2) * 1.70
        add_accent_card(s, x, y, 3.35, 1.58, accent=col, bar="top", fill=C["white"], line=C["border"])
        add_text(s, x + 0.14, y + 0.13, 3.07, 0.24, title, size=8.9, color=C["navy"], bold=True)
        add_text(s, x + 0.14, y + 0.42, 3.08, 1.10, text, size=7.3, color=C["slate"], line_spacing=1.0)
    d.notes(s, "Эксплуатация построена вокруг простого чек-листа. Проверяем метаданные exe, службу, свежесть и размер обоих снимков, "
               "строку здоровья и ответ агента через zabbix_agent2 с двумя ключами. Слева внизу — готовый фрагмент PowerShell для "
               "ежедневной проверки. Справа — типовые инциденты. Если данных нет в Zabbix, идём по цепочке: служба, файлы, агент, сеть "
               "и привязка шаблонов. Если master есть, а dependent пустые — смотрим preprocessing. Если часть дисков unsupported — "
               "проверяем отсутствующие счётчики SMART и CUSTOM_VALUE. Если сработал триггер устаревания — сверяем службу, лог и макросы. "
               "Ошибка 0x80131515 лечится ASCII-путём к LHM. И отдельно — таймаут тридцать секунд и контроль размера каждого снимка до "
               "шестидесяти четырёх килобайт.")
