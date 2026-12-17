# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s04(d):
    s, top = d.content("01 · Идея", "Задача: видеть железо всего парка",
                       "Штатный Zabbix Agent видит ОС и сервисы, но почти ничего не знает о «железе» рабочей станции.")
    add_accent_card(s, 0.62, 1.78, 5.93, 3.15, accent=C["red"], bar="top")
    add_text(s, 0.84, 1.96, 5.5, 0.35, "Проблема", size=15, color=C["navy"], bold=True)
    add_bullets(s, 0.84, 2.42, 5.5, 2.4, [
        "Инвентаризация размазана по WMI, SMBIOS, реестру и сторонним утилитам",
        "Температуры, напряжения, обороты и мощности недоступны штатными средствами",
        "SMART и остаточный ресурс дисков не собираются централизованно",
        "Каждый самодельный скрипт — свой формат, таймауты и обслуживание",
    ], size=11.2, bullet_color=C["red"], space_after=9, line_spacing=0.98)

    add_accent_card(s, 6.78, 1.78, 5.93, 3.15, accent=C["blue"], bar="top")
    add_text(s, 7.00, 1.96, 5.5, 0.35, "Решение HwCollector", size=15, color=C["navy"], bold=True)
    add_bullets(s, 7.00, 2.42, 5.5, 2.4, [
        "Один снимок JSON со всеми метриками оборудования",
        "Фоновая задача пишет кэш, Zabbix забирает его одним запросом",
        "Шаблон Zabbix 8.0: dependent items, LLD, триггеры и макросы",
        "Настраиваемый интервал и тихая установка для парка",
        "Русские наименования и полная документация",
    ], size=11.2, bullet_color=C["blue"], space_after=7, line_spacing=0.98)

    reqs = [
        ("01", "Только exe", "На целевом ПК ни одного `.ps1` — все компоненты скомпилированы", C["blue"]),
        ("02", "Масштаб на парк", "Тысячи ПК, тихие параметры, GPO / SCCM / Intune", C["teal"]),
        ("03", "Русский интерфейс", "Items, LLD-правила, триггеры, описания и opdata", C["violet"]),
        ("04", "Один setup exe", "Установка, обновление и удаление одним файлом", C["amber"]),
    ]
    for i, (num, title, sub, col) in enumerate(reqs):
        x = 0.62 + i * 3.05
        add_card(s, x, 5.20, 2.88, 1.48, fill=C["white"], line=C["border"], radius=0.09)
        add_rect(s, x, 5.22, 0.075, 1.44, fill=col, radius=0.5)
        num_circle(s, x + 0.16, 5.37, 0.38, num, fill=col, size=9.5)
        add_text(s, x + 0.64, 5.34, 2.13, 0.3, title, size=11.5, color=C["navy"], bold=True)
        add_text(s, x + 0.64, 5.68, 2.13, 0.85, sub, size=9.0, color=C["muted"], line_spacing=0.98)
    d.notes(s, "Ключевая проблема: Zabbix из коробки не даёт инвентаризацию и сенсоры железа, а самодельные скрипты "
               "плохо масштабируются и требуют обслуживания. HwCollector закрывает это одним снимком и готовым шаблоном. "
               "В версии 1.0.1 отдельно выполнены требования по русскому интерфейсу, exe-поставке и массовому развёртыванию.")


def s05(d):
    s, top = d.content("01 · Идея", "Ключевая идея: один снимок — один запрос — много метрик",
                       "Тяжёлая сборка отделена от опроса Zabbix: агент всегда получает уже готовый кэшированный JSON.")
    add_text(s, 0.62, 1.80, 5.0, 0.2, "WINDOWS-ХОСТ", size=8.5, color=C["faint"], bold=True)
    add_text(s, 9.92, 1.80, 2.74, 0.2, "ZABBIX SERVER / PROXY", size=8.5, color=C["faint"], bold=True,
             align=PP_ALIGN.RIGHT)
    boxes = [
        ("Сбор в фоне", "SMBIOS · WMI · LHM\nSMART · PerfDisk", "14–20 с", C["blue"]),
        ("JSON-снимок", "out\\hw_metrics.json\nschema=1 · ~27 КБ", "атомарно", C["teal"]),
        ("Zabbix Agent 2", "UserParameter\nhwmetrics.get → GetCached", "~1,2 с", C["sky"]),
        ("Zabbix 8.0", "1 master → 71 dependent\n+ 8 LLD → 176 items", "1 запрос / интервал", C["violet"]),
    ]
    xs = [0.62, 3.72, 6.82, 9.92]
    for i, (title, sub, chip, col) in enumerate(boxes):
        x = xs[i]
        add_accent_card(s, x, 2.08, 2.74, 1.76, accent=col, bar="top", fill=C["white"])
        add_text(s, x + 0.14, 2.22, 2.46, 0.28, title, size=12, color=C["navy"], bold=True,
                 align=PP_ALIGN.CENTER)
        add_text(s, x + 0.14, 2.55, 2.46, 0.52, sub, size=9.0, color=C["muted"], align=PP_ALIGN.CENTER,
                 line_spacing=0.98)
        cw = 0.1 * len(chip) + 0.36
        add_chip(s, x + (2.74 - cw) / 2, 3.40, cw, 0.28, chip, fill=C["light"], color=col, size=8.2)
        if i < 3:
            arrow_right(s, x + 2.775, 2.82, 0.30, 0.24, color=col)
    benefits = [
        ("Развязка таймаутов", "Сбор идёт 14–20 с в фоне, агент отвечает из кэша ~1,2 с. Timeout=30 с нужен только для синхронной сборки без кэша.", C["blue"]),
        ("Минимум запросов", "Один master-item на хост за интервал вместо десятков UserParameter-вызовов; dependent items не создают сетевых обращений.", C["teal"]),
        ("Гибкость без пересборки", "Новая метрика — новый JSONPath в dependent item; LLD работает по тем же данным, пороги вынесены в макросы.", C["violet"]),
        ("Готовность к парку", "Задача от SYSTEM, идемпотентная тихая установка, настраиваемый интервал, макросы и работа через Zabbix proxies.", C["amber"]),
    ]
    for i, (title, text, col) in enumerate(benefits):
        x = 0.62 + i * 3.05
        add_accent_card(s, x, 4.22, 2.88, 2.02, accent=col, bar="top", fill=C["white"])
        add_text(s, x + 0.16, 4.36, 2.56, 0.3, title, size=11.5, color=C["navy"], bold=True, line_spacing=0.95)
        add_text(s, x + 0.16, 4.70, 2.56, 1.45, text, size=9.2, color=C["muted"], line_spacing=1.08)
    add_card(s, 0.62, 6.40, 12.09, 0.42, fill=C["lightblue"], line="BFDBFE", radius=0.2)
    add_text(s, 0.82, 6.48, 11.7, 0.26,
             "Итог: вместо десятков тяжёлых проверок — один master-item и готовая модель данных для LLD, dependent items и триггеров.",
             size=9.6, color=C["blue_dark"], align=PP_ALIGN.CENTER)
    d.notes(s, "Главная идея — разделить сбор и опрос. Фоновая задача раз в N минут собирает тяжёлый снимок и атомарно "
               "пишет его в файл. Агент Zabbix при запросе master-item просто запускает hwcollector.exe в режиме GetCached "
               "и отдаёт готовый JSON примерно за секунду. Дальше Zabbix один раз разбирает JSON на 70 dependent items и "
               "строит LLD-элементы. Это даёт минимум запросов, независимость от таймаутов и лёгкое расширение метрик.")


def s06(d):
    s, top = d.content("01 · Архитектура", "Архитектура решения")
    add_card(s, 0.62, 1.34, 7.20, 5.62, fill="F8FAFC", line=C["border"], radius=0.05)
    add_text(s, 0.82, 1.45, 5.8, 0.25, "Windows-хост  ·  C:\\ProgramData\\HWCollector", size=10.5,
             color=C["navy"], bold=True)
    add_chip(s, 6.80, 1.44, 0.86, 0.26, "SYSTEM", fill=C["lightblue"], color=C["blue"], size=8)

    box(s, 0.82, 1.82, 6.80, 0.66, "Планировщик задач: HWCollector",
        "при старте системы + каждые N минут (по умолчанию 1)  ·  MultipleInstances=IgnoreNew  ·  ExecutionTimeLimit=10m",
        fill=C["white"], title_size=11.5, sub_size=8.3, align=PP_ALIGN.LEFT, accent=C["blue"], margin=0.14)
    arrow_down(s, 4.09, 2.53, 0.26, 0.28, color=C["blue"])
    add_card(s, 0.82, 2.86, 6.80, 1.78, fill=C["white"], line=C["border"], radius=0.08)
    add_text(s, 0.98, 2.95, 4.0, 0.28, "hwcollector.exe -Mode File", size=12, color=C["navy"], bold=True, font=MONO)
    add_text(s, 4.30, 2.99, 3.2, 0.22, "один снимок LHM · изолированные этапы", size=8.2, color=C["faint"],
             align=PP_ALIGN.RIGHT)
    r1 = [("SMBIOS (RSMB)", 1.34), ("WMI / CIM", 1.02), ("LibreHardwareMonitor 0.9.6", 2.10), ("nvidia-smi (опц.)", 1.28)]
    x = 0.98
    for t, w in r1:
        add_chip(s, x, 3.34, w, 0.30, t, fill=C["lightblue"], color=C["blue_dark"], size=8.3)
        x += w + 0.09
    r2 = [("SMART: smartctl → ATA WMI → LHM NVMe", 2.95), ("PerfDisk: загрузка дисков", 1.80), ("тома: Get-Volume", 1.28)]
    x = 0.98
    for t, w in r2:
        add_chip(s, x, 3.74, w, 0.30, t, fill=C["lightteal"], color=C["teal"], size=8.3)
        x += w + 0.09
    add_text(s, 0.98, 4.18, 6.5, 0.3,
             "Каждый этап изолирован: ошибка попадает в `collector.errors[]` и `issues[]`, остальные данные собираются",
             size=8.4, color=C["muted"])
    arrow_down(s, 4.09, 4.66, 0.26, 0.16, color=C["faint"])
    box(s, 0.82, 4.86, 3.26, 0.84, "out\\hw_metrics.json", "атомарная запись · ~27 КБ · schema=1",
        fill=C["white"], title_size=9.8, sub_size=8.0, align=PP_ALIGN.LEFT, accent=C["teal"], margin=0.12)
    box(s, 4.20, 4.86, 1.50, 0.84, "logs\\hwcollect.log", "ротация 5 МБ",
        fill=C["white"], title_size=8.0, sub_size=8.0, align=PP_ALIGN.LEFT, accent=C["amber"], margin=0.10)
    box(s, 5.82, 4.86, 1.80, 0.84, "config\\hwcollector.json", "LHM path · MaxAgeSec",
        fill=C["white"], title_size=8.0, sub_size=8.0, align=PP_ALIGN.LEFT, accent=C["violet"], margin=0.10)
    arrow_down(s, 2.32, 5.72, 0.24, 0.20, color=C["sky"])
    box(s, 0.82, 5.94, 6.80, 0.80, "Zabbix Agent 2  ·  UserParameter hwmetrics.get",
        "`\"C:\\ProgramData\\HWCollector\\hwcollector.exe\" -Mode GetCached`  ·  Timeout=30",
        fill=C["white"], title_size=11, sub_size=8.2, align=PP_ALIGN.LEFT, accent=C["sky"], margin=0.14)

    # Zabbix side
    add_card(s, 8.25, 1.34, 4.46, 5.62, fill=C["lightblue"], line="BFDBFE", radius=0.05)
    add_text(s, 8.45, 1.45, 2.9, 0.25, "Zabbix 8.0  ·  Server / Proxy", size=10.5, color=C["navy"], bold=True)
    add_chip(s, 11.32, 1.44, 1.08, 0.26, "TCP 10050", fill=C["white"], color=C["blue"], size=7.8)
    box(s, 8.45, 1.86, 4.06, 0.92, "Master-item hwmetrics.get",
        "«HwCollector: исходный JSON»  ·  Text  ·  history=0\n`delay={$HW.COLLECT.INTERVAL}` по умолчанию 1m",
        fill=C["white"], line="BFDBFE", title_size=10.8, sub_size=8.1, align=PP_ALIGN.LEFT, accent=C["blue"], margin=0.12)
    arrow_down(s, 10.35, 2.86, 0.26, 0.22, color=C["blue"])
    box(s, 8.45, 3.14, 4.06, 0.78, "Dependent items  ·  70 шт",
        "JSONPath  ·  preprocessing  ·  DISCARD_VALUE / CUSTOM_VALUE=0",
        fill=C["white"], line="BFDBFE", title_size=10.5, sub_size=8.1, align=PP_ALIGN.LEFT, accent=C["teal"], margin=0.12)
    box(s, 8.45, 4.04, 4.06, 0.78, "LLD-правила  ·  8",
        "46 прототипов items  ·  21 прототип триггеров  ·  фильтры",
        fill=C["white"], line="BFDBFE", title_size=10.5, sub_size=8.1, align=PP_ALIGN.LEFT, accent=C["violet"], margin=0.12)
    box(s, 8.45, 4.94, 4.06, 0.78, "Триггеры и макросы",
        "19 общих триггеров  ·  22 макроса `{$HW.*}` для порогов и интервалов",
        fill=C["white"], line="BFDBFE", title_size=10.5, sub_size=8.1, align=PP_ALIGN.LEFT, accent=C["amber"], margin=0.12)
    add_card(s, 8.45, 5.86, 4.06, 0.82, fill="DBEAFE", line="93C5FD", radius=0.08)
    add_text(s, 8.60, 5.95, 3.8, 0.3, "На стенде: 176 items  ·  0 unsupported", size=10, color=C["blue_dark"], bold=True)
    add_text(s, 8.60, 6.26, 3.8, 0.25, "69 триггеров HwCollector  ·  0 PROBLEM  ·  0 ошибок", size=8.2, color=C["slate"])
    arrow_right(s, 7.86, 6.22, 0.36, 0.22, color=C["sky"])
    d.notes(s, "На схеме слева — Windows-хост. Задача от SYSTEM запускает hwcollector.exe в режиме File: он опрашивает SMBIOS, "
               "WMI/CIM, LibreHardwareMonitor, SMART и счётчики производительности, после чего атомарно пишет JSON и лог. "
               "Zabbix Agent 2 по UserParameter hwmetrics.get вызывает тот же exe в режиме GetCached. Справа — Zabbix: один master-item "
               "получает JSON, 70 dependent items разбирают его через JSONPath, 8 LLD-правил создают items и триггеры для дисков, "
               "GPU, RAM и охлаждения, а 22 макроса управляют порогами и интервалами.")
