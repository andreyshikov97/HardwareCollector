# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s03(d):
    s = d.divider("01", "Идея и архитектура",
                  "Фоновая служба, два независимых снимка и два шаблона: состояние — для метрик, инвентарь — для идентификаторов",
                  ["Два JSON", "Служба Windows", "Два шаблона", "Только exe", "Установка одним файлом"])
    d.notes(s, "Первый раздел — как всё устроено внутри: от службы Windows и источников данных до единого установочного exe.")


def s04(d):
    s, top = d.content("01 · Идея", "Задача: видеть железо всего парка",
                       "Штатный Zabbix Agent видит ОС и сервисы, но почти ничего не знает о «железе» рабочей станции.")
    add_accent_card(s, 0.62, 1.78, 5.93, 3.15, accent=C["red"], bar="top")
    add_text(s, 0.84, 1.96, 5.5, 0.35, "Проблема", size=15, color=C["navy"], bold=True)
    add_bullets(s, 0.84, 2.42, 5.5, 2.4, [
        "Инвентаризация размазана по WMI, SMBIOS, реестру и сторонним утилитам",
        "Температуры, напряжения, обороты и мощности недоступны штатными средствами",
        "SMART и остаточный ресурс дисков не собираются централизованно",
        "Замену комплектующих не видно: серийники и артикулы нигде не сверяются",
    ], size=11.2, bullet_color=C["red"], space_after=9, line_spacing=0.98)

    add_accent_card(s, 6.78, 1.78, 5.93, 3.15, accent=C["blue"], bar="top")
    add_text(s, 7.00, 1.96, 5.5, 0.35, "Решение HwCollector", size=15, color=C["navy"], bold=True)
    add_bullets(s, 7.00, 2.42, 5.5, 2.4, [
        "Два документа с разным назначением и разной частотой",
        "Служба Windows собирает их в фоне, без планировщика задач",
        "Два шаблона Zabbix: метрики и инвентарь с триггерами замены",
        "Интервалы и пороги — в макросах, без пересборки шаблонов",
        "Русские наименования и полная документация",
    ], size=11.2, bullet_color=C["blue"], space_after=7, line_spacing=0.98)

    reqs = [
        ("01", "Только exe", "На целевом ПК ни одного `.ps1` — коллектор, служба и установщик скомпилированы", C["blue"]),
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
    d.notes(s, "Ключевая проблема: Zabbix из коробки не даёт инвентаризацию и сенсоры железа, а самодельные скрипты плохо "
               "масштабируются. В 1.0.3 HwCollector разделяет две задачи: частые метрики состояния и редкий инвентарь с "
               "серийниками и артикулами, по которому ловятся замены комплектующих. Требования по exe-поставке, русскому "
               "интерфейсу и массовому развёртыванию выполнены.")


def s05(d):
    s, top = d.content("01 · Идея", "Две задачи — два документа, два master-item",
                       "Частые метрики и редкий инвентарь разведены по разным файлам, шаблонам и интервалам: "
                       "инвентарь не грузит БД, метрики не ждут двенадцать часов.")
    add_text(s, 0.62, 1.78, 5.9, 0.2, "СОСТОЯНИЕ  ·  КАЖДЫЕ 15 МИНУТ", size=8.5, color=C["faint"], bold=True)
    add_text(s, 6.90, 1.78, 5.8, 0.2, "ИНВЕНТАРЬ  ·  КАЖДЫЕ 12 ЧАСОВ", size=8.5, color=C["faint"], bold=True,
             align=PP_ALIGN.RIGHT)

    left = [
        ("Служба: `-Mode State`", "запуск по таймеру StateIntervalMinutes", C["blue"]),
        ("out\\hw_state.json  ·  schema 2", "метрики, модели узлов, сенсоры, SMART-статусы  ·  13,0 КБ", C["blue"]),
        ("Master `hwmetrics.state.get`", "State-шаблон: 77 item, 20 триггеров, 8 LLD-правил", C["blue_dark"]),
    ]
    right = [
        ("Служба: `-Mode Inventory`", "запуск по таймеру InventoryIntervalHours", C["teal"]),
        ("out\\hw_inventory.json  ·  schema 2", "S/N, P/N, артикулы, прошивки, хеши  ·  11,4 КБ", C["teal"]),
        ("Master `hwmetrics.inventory.get`", "Inventory-шаблон: 48 item, 20 триггеров, 3 LLD-правила", C["teal"]),
    ]
    for i, ((t1, s1, c1), (t2, s2, c2)) in enumerate(zip(left, right)):
        y = 2.06 + i * 1.20
        add_accent_card(s, 0.62, y, 5.90, 1.02, accent=c1, bar="left", fill=C["white"])
        add_text(s, 0.84, y + 0.12, 5.5, 0.26, t1, size=10.8, color=C["navy"], bold=True)
        add_text(s, 0.84, y + 0.42, 5.5, 0.52, s1, size=8.3, color=C["muted"], line_spacing=1.0)
        add_accent_card(s, 6.80, y, 5.90, 1.02, accent=c2, bar="left", fill=C["white"])
        add_text(s, 7.02, y + 0.12, 5.5, 0.26, t2, size=10.8, color=C["navy"], bold=True)
        add_text(s, 7.02, y + 0.42, 5.5, 0.52, s2, size=8.3, color=C["muted"], line_spacing=1.0)
        if i < 2:
            arrow_down(s, 3.44, y + 1.03, 0.24, 0.15, color=C["faint"])
            arrow_down(s, 9.62, y + 1.03, 0.24, 0.15, color=C["faint"])

    add_card(s, 0.62, 5.72, 12.09, 0.56, fill=C["lightblue"], line="BFDBFE", radius=0.14)
    add_text(s, 0.84, 5.82, 11.6, 0.38,
             "Разделение снимает главный конфликт: инвентарь можно хранить 30 дней и сравнивать по изменению, "
             "а метрики — писать часто и держать 7 дней, не оплачивая редкие поля на каждом опросе.",
             size=9.2, color=C["blue_dark"], line_spacing=1.02)

    benefits = [
        ("Разная частота", "15 минут для состояния и 12 часов для инвентаря — каждый документ живёт в своём темпе.", C["blue"]),
        ("Лёгкий State", "В состоянии нет серийников, артикулов и прошивок — только метрики и модели узлов.", C["teal"]),
        ("Инвентарь по изменению", "18 триггеров `change()` на хеши, S/N, P/N и CPUID ловят замену комплектующих.", C["violet"]),
        ("Геттеры только читают", "`GetState` и `GetInventory` отдают файл и не запускают сбор — агент не ждёт LHM.", C["amber"]),
    ]
    for i, (title, text, col) in enumerate(benefits):
        x = 0.62 + i * 3.05
        add_accent_card(s, x, 6.36, 2.88, 0.66, accent=col, bar="top", fill="F8FAFC", line=C["border"])
        add_text(s, x + 0.14, 6.44, 2.62, 0.2, title, size=8.8, color=C["navy"], bold=True)
        add_text(s, x + 0.14, 6.64, 2.62, 0.34, text, size=7.2, color=C["muted"], line_spacing=0.96)
    d.notes(s, "Главное изменение версии — два документа вместо одного. Состояние содержит метрики, модели узлов и сенсоры "
               "и пишется каждые пятнадцать минут. Инвентарь содержит серийные номера, артикулы, прошивки и хеши и пишется "
               "раз в двенадцать часов. У каждого документа свой master-item и свой шаблон. Инвентарь хранится тридцать дней "
               "и сравнивается по изменению, метрики — семь дней. Геттеры только читают файл, поэтому агент никогда не ждёт "
               "тяжёлую сборку.")


def s06(d):
    s, top = d.content("01 · Архитектура", "Архитектура решения")
    add_card(s, 0.62, 1.34, 7.20, 5.62, fill="F8FAFC", line=C["border"], radius=0.05)
    add_text(s, 0.82, 1.45, 5.6, 0.25, "Windows-хост  ·  C:\\ProgramData\\HWCollector", size=10.5,
             color=C["navy"], bold=True)
    add_chip(s, 6.80, 1.44, 0.86, 0.26, "SYSTEM", fill=C["lightblue"], color=C["blue"], size=8)

    box(s, 0.82, 1.82, 6.80, 0.62, "Служба HwCollector  ·  hwcollector-service.exe",
        "Automatic · LocalSystem · StartupDelaySeconds=3 · sc failure restart/60s ×3",
        fill=C["white"], title_size=11.2, sub_size=8.0, align=PP_ALIGN.LEFT, accent=C["blue"], margin=0.14)
    arrow_down(s, 4.09, 2.47, 0.26, 0.18, color=C["blue"])
    box(s, 0.82, 2.68, 6.80, 0.52, "config\\hwcollector.json",
        "Service.StateIntervalMinutes=15  ·  Service.InventoryIntervalHours=12",
        fill=C["white"], title_size=10.2, sub_size=8.0, align=PP_ALIGN.LEFT, accent=C["violet"], margin=0.14)
    arrow_down(s, 4.09, 3.23, 0.26, 0.16, color=C["faint"])
    box(s, 0.82, 3.44, 3.28, 0.52, "hwcollector.exe -Mode State", "метрики и модели",
        fill=C["white"], title_size=9.6, sub_size=7.8, align=PP_ALIGN.LEFT, accent=C["blue"], margin=0.12)
    box(s, 4.34, 3.44, 3.28, 0.52, "hwcollector.exe -Mode Inventory", "идентификаторы",
        fill=C["white"], title_size=9.6, sub_size=7.8, align=PP_ALIGN.LEFT, accent=C["teal"], margin=0.12)
    arrow_down(s, 2.32, 3.99, 0.22, 0.16, color=C["blue"])
    arrow_down(s, 5.84, 3.99, 0.22, 0.16, color=C["teal"])
    box(s, 0.82, 4.18, 3.28, 0.64, "out\\hw_state.json", "schema 2 · 13,0 КБ · ~15 мин",
        fill=C["white"], title_size=9.6, sub_size=7.8, align=PP_ALIGN.LEFT, accent=C["blue"], margin=0.12)
    box(s, 4.34, 4.18, 3.28, 0.64, "out\\hw_inventory.json", "schema 2 · 11,4 КБ · ~12 ч",
        fill=C["white"], title_size=9.6, sub_size=7.8, align=PP_ALIGN.LEFT, accent=C["teal"], margin=0.12)
    box(s, 0.82, 4.94, 3.28, 0.46, "logs\\hwcollector-service.log", "ротация · этапы и коды",
        fill=C["white"], title_size=8.6, sub_size=7.6, align=PP_ALIGN.LEFT, accent=C["amber"], margin=0.12)
    box(s, 4.34, 4.94, 3.28, 0.46, "Global\\HwCollectorCollect", "мьютекс · Local\\ fallback",
        fill=C["white"], title_size=8.6, sub_size=7.6, align=PP_ALIGN.LEFT, accent=C["slate"], margin=0.12)
    arrow_down(s, 2.32, 5.43, 0.22, 0.16, color=C["sky"])
    arrow_down(s, 5.84, 5.43, 0.22, 0.16, color=C["sky"])
    box(s, 0.82, 5.62, 6.80, 0.72, "Zabbix Agent 2  ·  UserParameter",
        "hwmetrics.state.get → -Mode GetState   ·   hwmetrics.inventory.get → -Mode GetInventory   ·   Timeout=30",
        fill=C["white"], title_size=10.4, sub_size=8.0, align=PP_ALIGN.LEFT, accent=C["sky"], margin=0.14)
    add_text(s, 0.82, 6.44, 6.8, 0.42,
             "ACL каталога: запись только администраторам и SYSTEM. Геттеры файл только читают.",
             size=8.2, color=C["muted"], line_spacing=1.0)

    add_card(s, 8.25, 1.34, 4.46, 5.62, fill=C["lightblue"], line="BFDBFE", radius=0.05)
    add_text(s, 8.45, 1.45, 2.9, 0.25, "Zabbix 8.0  ·  Server / Proxy", size=10.5, color=C["navy"], bold=True)
    add_chip(s, 11.32, 1.44, 1.08, 0.26, "TCP 10050", fill=C["white"], color=C["blue"], size=7.8)
    box(s, 8.45, 1.82, 4.06, 0.74, "Master hwmetrics.state.get", "Text · history=0 · {$HW.STATE.INTERVAL}=15m",
        fill=C["white"], line="BFDBFE", title_size=9.6, sub_size=7.8, align=PP_ALIGN.LEFT, accent=C["blue"], margin=0.12)
    box(s, 8.45, 2.64, 4.06, 0.74, "Master hwmetrics.inventory.get", "Text · history=0 · {$HW.INVENTORY.INTERVAL}=12h",
        fill=C["white"], line="BFDBFE", title_size=9.6, sub_size=7.8, align=PP_ALIGN.LEFT, accent=C["teal"], margin=0.12)
    box(s, 8.45, 3.46, 4.06, 0.56, "Dependent items  ·  76 + 47", "JSONPath · preprocessing",
        fill=C["white"], line="BFDBFE", title_size=9.4, sub_size=7.8, align=PP_ALIGN.LEFT, accent=C["violet"], margin=0.12)
    box(s, 8.45, 4.10, 4.06, 0.56, "LLD-правила  ·  8 + 3", "77 прототипов items · 29 прототипов триггеров",
        fill=C["white"], line="BFDBFE", title_size=9.4, sub_size=7.8, align=PP_ALIGN.LEFT, accent=C["amber"], margin=0.12)
    box(s, 8.45, 4.74, 4.06, 0.56, "Триггеры  ·  20 + 20", "пороги, доступность, `change()` по инвентарю",
        fill=C["white"], line="BFDBFE", title_size=9.4, sub_size=7.8, align=PP_ALIGN.LEFT, accent=C["red"], margin=0.12)
    box(s, 8.45, 5.38, 4.06, 0.46, "Макросы  ·  22 + 3", "интервалы, пороги, NODATA, AGE",
        fill=C["white"], line="BFDBFE", title_size=9.2, sub_size=7.6, align=PP_ALIGN.LEFT, accent=C["slate"], margin=0.12)
    add_card(s, 8.45, 5.94, 4.06, 0.72, fill="DBEAFE", line="93C5FD", radius=0.08)
    add_text(s, 8.60, 6.02, 3.8, 0.28, "На стенде: 314 items  ·  0 unsupported", size=9.6, color=C["blue_dark"], bold=True)
    add_text(s, 8.60, 6.30, 3.8, 0.26, "109 триггеров HwCollector  ·  0 PROBLEM  ·  0 ошибок", size=8.0, color=C["slate"])
    arrow_right(s, 7.86, 6.22, 0.36, 0.22, color=C["sky"])
    d.notes(s, "Слева — Windows-хост. Служба от SYSTEM по таймерам запускает коллектор в режиме State или Inventory. "
               "Коллектор берёт мьютекс, собирает данные изолированными этапами, строит проекцию нужного документа и "
               "атомарно пишет файл. Конфигурация задаёт интервалы пятнадцать минут и двенадцать часов. Справа — Zabbix: "
               "два master-item, 76 и 47 dependent items, восемь и три LLD-правила, по двадцать триггеров и макросы. "
               "Агент по UserParameter вызывает геттеры, которые только читают файл.")
