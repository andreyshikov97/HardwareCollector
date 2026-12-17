# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s37(d):
    s, top = d.content("04 · Эксплуатация", "Эксплуатация и диагностика",
                       "Ежедневный чек-лист занимает пять команд, а при инциденте достаточно пройти цепочку от файла и задачи "
                       "к агенту, Zabbix API и логу.")
    add_accent_card(s, 0.62, 1.78, 5.12, 3.16, accent=C["teal"], bar="top")
    add_text(s, 0.80, 1.90, 4.3, 0.24, "Ежедневный чек-лист", size=11.2, color=C["navy"], bold=True)
    checks = [
        ("Метаданные exe", "`hwcollector.exe` → FileVersion 1.0.1.0, ProductName HwCollector"),
        ("Задача", "`Get-ScheduledTaskInfo -TaskName HWCollector` → LastTaskResult = 0, NextRunTime заполнен"),
        ("Снимок", "`out\\hw_metrics.json` свежий, ~27 КБ; нет `src` и `*.ps1`, лог `hwcollect.log` ротируется при 5 МБ"),
        ("Строка здоровья", "`schema=1`, `version=1.0.1`, `health_status=ok`, `collector.errors=[]`, `issues=[]`"),
        ("Агент", "`zabbix_agent2.exe -c ... -t hwmetrics.get` возвращает JSON с `\"schema\":1`"),
    ]
    for i, (title, text) in enumerate(checks):
        y = 2.22 + i * 0.52
        num_circle(s, 0.80, y + 0.02, 0.27, i + 1, fill=C["teal"], size=7.8)
        add_text(s, 1.16, y - 0.02, 1.25, 0.22, title, size=8.2, color=C["navy"], bold=True)
        add_text(s, 2.38, y - 0.03, 3.18, 0.48, text, size=7.5, color=C["slate"], line_spacing=0.97)

    add_code(s, 0.62, 5.08, 5.12, 1.76, [
        ("$j = Get-Content out\\hw_metrics.json -Raw -Encoding UTF8 |", "E2E8F0"),
        ("     ConvertFrom-Json", "E2E8F0"),
        ("\"schema=$($j.schema) version=$($j.collector.version)\"", "7DD3FC"),
        ("\"health=$($j.summary.health_status) errors=$(@($j.collector.errors).Count)\"", "7DD3FC"),
        ("Get-ScheduledTaskInfo -TaskName HWCollector |", "E2E8F0"),
        ("     Select LastRunTime, LastTaskResult, NextRunTime", "E2E8F0"),
    ], size=8.1, title="ПРОВЕРКА ЗДОРОВЬЯ ОДНИМ БЛОКОМ", padding=0.13)

    cases = [
        ("Нет данных в Zabbix", C["red"],
         "Задача → файл снимка → `zabbix_agent2 -t hwmetrics.get` → интерфейс хоста IP:10050, привязка шаблона, `Server=`, firewall → `zabbix_agent2.log` и `hwcollect.log`. Проверить, что в `hwmetrics.conf` путь к exe, а не к старому `.ps1`."),
        ("Master есть, dependent пустые", C["amber"],
         "Latest data → Item → ошибка preprocessing: JSONPath не совпадает с JSON, `null` в numeric, нужен `CUSTOM_VALUE=0`, для текста — `STR_REPLACE`. Помнить: `history=0` у master → `lastclock=0` это норма, смотреть `collected_at`."),
        ("Unsupported у части дисков", C["violet"],
         "Отсутствующие SMART-атрибуты (`pending`, `reported_uncorrect`, NVMe `media_errors`) не должны давать `null is not suitable for Numeric`. Коллектор отдаёт `0`, в прототипе страховка `CUSTOM_VALUE=0`."),
        ("«Снимок метрик устарел»", C["orange"],
         "`Get-ScheduledTaskInfo` → LastTaskResult и лог; ручной запуск `hwcollector.exe -Mode File -NoLog`; права и место в `out`; сверить `{$HW.DATA.AGE.MAX}` с интервалом задачи (5m → 960, 15m → 2760)."),
        ("Ошибка 0x80131515 (LHM)", C["blue"],
         "Кириллица или спецсимволы в пути к DLL. Разместить библиотеку на ASCII-пути `C:\\ProgramData\\HWCollector\\lib` и указать его в `config\\hwcollector.json` → `LhmLibraryPath` (установщик делает это сам)."),
        ("Таймаут и размер снимка", C["teal"],
         "Сборка 14–20 с, `Timeout=30 с` на агенте/сервере/прокси; штатный `GetCached` ~1,2 с. Снимок ~27 КБ при лимите Text 64 КБ: при росте отключить `IncludeSmartAttributes`, затем `CollectVolumes`."),
    ]
    for i, (title, col, text) in enumerate(cases):
        x = 5.92 + (i % 2) * 3.44
        y = 1.78 + (i // 2) * 1.70
        add_accent_card(s, x, y, 3.35, 1.58, accent=col, bar="top", fill=C["white"], line=C["border"])
        add_text(s, x + 0.14, y + 0.13, 3.07, 0.24, title, size=8.9, color=C["navy"], bold=True)
        add_text(s, x + 0.14, y + 0.42, 3.08, 1.10, text, size=7.35, color=C["slate"], line_spacing=1.0)
    d.notes(s, "Эксплуатация построена вокруг простого чек-листа. Проверяем метаданные exe, результат задачи, свежесть и размер "
               "снимка, строку здоровья и ответ агента через zabbix_agent2 с ключом hwmetrics.get. Слева внизу — готовый фрагмент "
               "PowerShell для ежедневной проверки. Справа — типовые инциденты. Если данных нет в Zabbix, идём по цепочке: задача, "
               "файл, агент, сеть и привязка шаблона. Если master есть, а dependent пустые — смотрим preprocessing. Если часть "
               "дисков unsupported — проверяем отсутствующие счётчики SMART и CUSTOM_VALUE. Если сработал триггер устаревания — "
               "сверяем задачу, лог и макрос DATA.AGE.MAX. Ошибка 0x80131515 лечится ASCII-путём к LHM. И отдельно — таймаут "
               "30 секунд и контроль размера снимка до 64 килобайт.")
