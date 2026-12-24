# -*- coding: utf-8 -*-
from deck_lib import *
from deck_lib import set_alpha, set_line_alpha
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR
from pptx.enum.shapes import MSO_SHAPE


def s01(d):
    s = d._new(bg=C["navy"])
    c1 = s.shapes.add_shape(MSO_SHAPE.OVAL, Inches(9.3), Inches(-1.9), Inches(6.2), Inches(6.2))
    c1.fill.solid(); c1.fill.fore_color.rgb = rgb("2563EB"); c1.line.fill.background()
    c1.shadow.inherit = False; set_alpha(c1, 18)
    c2 = s.shapes.add_shape(MSO_SHAPE.OVAL, Inches(-1.7), Inches(5.3), Inches(4.2), Inches(4.2))
    c2.fill.solid(); c2.fill.fore_color.rgb = rgb("0D9488"); c2.line.fill.background()
    c2.shadow.inherit = False; set_alpha(c2, 16)
    ring = s.shapes.add_shape(MSO_SHAPE.OVAL, Inches(7.25), Inches(4.55), Inches(1.6), Inches(1.6))
    ring.fill.background(); ring.line.color.rgb = rgb("38BDF8"); ring.line.width = Pt(1.25)
    ring.shadow.inherit = False; set_line_alpha(ring, 45)

    add_chip(s, 0.7, 0.62, 4.55, 0.33, "ВЕРСИЯ 1.1  ·  .NET 10  ·  ZABBIX 7.0/7.4/8.0", fill="142B4D", color="7DD3FC", size=9)
    add_text(s, 0.66, 1.25, 7.6, 1.05, "HwCollector", size=58, color="FFFFFF", bold=True, line_spacing=0.9)
    add_text(s, 0.70, 2.30, 7.4, 1.15, "Мониторинг оборудования\nWindows-парка в Zabbix", size=27,
             color="E2E8F0", line_spacing=1.02)
    add_rect(s, 0.72, 3.62, 1.1, 0.06, fill="38BDF8")
    add_text(s, 0.70, 3.86, 6.75, 1.40,
             "Фоновая служба Windows и два независимых JSON: состояние с метриками и инвентарь с серийными номерами. "
             "Два шаблона Zabbix — метрики, пороги и триггеры замены комплектующих.", size=12.8, color="A8B8CC",
             line_spacing=1.12)
    add_text(s, 0.70, 6.30, 6.0, 0.3, "Автор: Andrey Shikov", size=13, color="FFFFFF", bold=True)
    add_text(s, 0.70, 6.62, 6.0, 0.25, "Декабрь 2026", size=10.5, color="94A3B8")

    add_card(s, 8.30, 1.28, 4.42, 4.58, fill="102845", line="1E3A5F", radius=0.05)
    for i, col in enumerate(["EF4444", "F59E0B", "22C55E"]):
        dot = s.shapes.add_shape(MSO_SHAPE.OVAL, Inches(8.52 + i * 0.18), Inches(1.47), Inches(0.09), Inches(0.09))
        dot.fill.solid(); dot.fill.fore_color.rgb = rgb(col); dot.line.fill.background(); dot.shadow.inherit = False
    add_text(s, 9.15, 1.40, 3.4, 0.22, "hw_state.json  ·  schema 2", size=8.5, color="7DD3FC", font=MONO)
    code = [
        ("{", "94A3B8"),
        ('  "collector": { "version": "1.1.0",', "E2E8F0"),
        ('                 "mode": "State" },', "E2E8F0"),
        ('  "cpu": { "load_pct": 9.6,', "E2E8F0"),
        ('           "temperature_c": 40 },', "E2E8F0"),
        ('  "storage": { "disks_total": 4,', "E2E8F0"),
        ('    "health_min_pct": 74 },', "E2E8F0"),
        ('  "summary": { "health_status": "ok" }', "E2E8F0"),
        ("}", "94A3B8"),
    ]
    add_code(s, 8.46, 1.78, 4.10, 2.10, code, size=8.8, fill="0B1F3A", line="1E3A5F", padding=0.13)
    stats = [("77", "item в State"), ("48", "item в Inventory"), ("11", "LLD-правил")]
    for i, (v, lab) in enumerate(stats):
        x = 8.48 + i * 1.40
        add_text(s, x, 4.12, 1.32, 0.45, v, size=24, color="FFFFFF", bold=True, line_spacing=0.9)
        add_text(s, x, 4.60, 1.32, 0.4, lab, size=8, color="94A3B8", line_spacing=0.95)
    add_rect(s, 8.48, 5.02, 4.06, 0.012, fill="1E3A5F")
    add_text(s, 8.48, 5.13, 4.06, 0.2, "15 мин состояние  ·  12 ч инвентарь", size=8.5, color="7DD3FC")
    add_text(s, 8.48, 5.40, 4.06, 0.34, "Служба Windows  ·  без планировщика задач", size=8.5, color="94A3B8")
    d.footer(s, dark=True)
    d.notes(s, "Здравствуйте! Сегодня представляю HwCollector версии 1.1.0 — Windows-службу для Zabbix, которая собирает "
               "инвентаризацию оборудования, сенсоры, SMART и остаточный ресурс дисков. В версии 1.1 сбор разделён на два "
               "независимых документа: состояние с метриками раз в пятнадцать минут и инвентарь с серийными номерами, "
               "артикулами и прошивками раз в двенадцать часов. Утилита работает как служба Windows, планировщик задач больше "
               "не нужен. В презентации разберём архитектуру, оба документа, оба шаблона Zabbix и эксплуатацию парка.")


def s02(d):
    s, top = d.content("Навигация", "Содержание",
                       "Пять разделов: от идеи и архитектуры — до метрик, двух шаблонов Zabbix и эксплуатации парка.")
    rows = [
        ("01", "Идея и архитектура", "Служба Windows, два независимых JSON, два шаблона, exe-поставка и установка одним файлом", "слайды 3–14", C["blue"]),
        ("02", "Метрики", "Проекции State и Inventory, каталоги items, LLD-карты, SMART и ресурс, охлаждение и СЖО", "слайды 15–28", C["teal"]),
        ("03", "Мониторинг в Zabbix", "Два шаблона, два master-item, preprocessing, 25 макросов, 40 триггеров, 29 прототипов", "слайды 29–37", C["violet"]),
        ("04", "Парк и эксплуатация", "Модель нагрузки, ретеншн и proxies, GPO/SCCM/Intune, диагностика, ограничения", "слайды 38–45", C["amber"]),
        ("05", "Итоги и развитие", "Результаты проверки на стенде и план следующих версий", "слайд 46", C["green"]),
    ]
    y = top + 0.02
    for num, title, desc, rng, col in rows:
        add_card(s, 0.62, y, 12.09, 0.95, fill=C["white"], line=C["border"], radius=0.08)
        add_rect(s, 0.62, y + 0.02, 0.08, 0.91, fill=col, radius=0.5)
        add_text(s, 0.88, y + 0.15, 0.8, 0.6, num, size=28, color=col, bold=True, line_spacing=0.9)
        add_text(s, 1.80, y + 0.12, 8.7, 0.32, title, size=15, color=C["navy"], bold=True)
        add_text(s, 1.80, y + 0.47, 9.2, 0.38, desc, size=9.5, color=C["muted"], line_spacing=0.95)
        add_chip(s, 11.05, y + 0.30, 1.45, 0.34, rng, fill=C["light"], color=C["slate"], size=8.5)
        y += 1.065
    d.notes(s, "Структура презентации: сначала идея и архитектура — служба, два документа и два шаблона. Затем метрики: "
               "что попадает в State, что в Inventory и как работает LLD. Третий раздел — построение мониторинга в Zabbix. "
               "Четвёртый — масштабирование на парк, развёртывание и эксплуатация. В конце — итоги и roadmap.")
