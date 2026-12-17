# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s18(d):
    s, top = d.content("02 · Метрики", "GPU, температуры, напряжения, охлаждение и сводка",
                       "Остальные компоненты снимка: графический адаптер, тепловые сенсоры, линии питания, "
                       "вентиляторы и агрегированный статус здоровья.")
    # GPU
    add_accent_card(s, 0.62, 1.78, 6.00, 2.40, accent=C["pink"], bar="top")
    add_text(s, 0.80, 1.92, 3.4, 0.26, "GPU", size=12.5, color=C["navy"], bold=True)
    add_chip(s, 5.10, 1.92, 1.34, 0.27, "5 сводных item", fill="FCE7F3", color="BE185D", size=7.8)
    add_text(s, 0.80, 2.22, 5.6, 0.26, "NVIDIA GeForce RTX 4080 SUPER · MSI · GDDR6X 16 ГБ",
             size=10.5, color="BE185D", bold=True)
    gpu = [("33 °C", "ядро"), ("43,2 °C", "hotspot"), ("32 °C", "VRAM"), ("5 %", "загрузка"),
           ("9,43 %", "VRAM · 1545 МБ"), ("11,77 Вт", "мощность")]
    for i, (v, lab) in enumerate(gpu):
        x = 0.80 + i * 0.95
        add_text(s, x, 2.58, 0.92, 0.26, v, size=11.5, color=C["navy"], bold=True)
        add_text(s, x, 2.85, 0.92, 0.18, lab, size=7.0, color=C["muted"])
    add_rect(s, 0.80, 3.12, 5.64, 0.012, fill=C["border"])
    add_text(s, 0.80, 3.20, 5.64, 0.48,
             "`count` · `load` · `temperature` · `hotspot` · `memory_temperature` — сводные items; "
             "драйвер 621.47, VBIOS 95.03.44.00.6a, вентилятор 30 % / 1171 rpm, PN 10DE:2702-1462:5118.",
             size=8.1, color=C["slate"], line_spacing=1.02)
    add_text(s, 0.80, 3.72, 5.64, 0.34,
             "LLD «Обнаружение GPU» добавляет 14 item на карту: загрузка, температуры, VRAM, вентилятор, мощность, "
             "драйвер, VBIOS, серийный номер и др.", size=8.0, color=C["muted"], line_spacing=1.0)

    # Cooling
    add_accent_card(s, 6.72, 1.78, 5.99, 2.40, accent=C["cyan"], bar="top")
    add_text(s, 6.90, 1.92, 3.4, 0.26, "Охлаждение", size=12.5, color=C["navy"], bold=True)
    add_chip(s, 11.28, 1.92, 1.24, 0.27, "7 item", fill=C["lightteal"], color=C["teal"], size=7.8)
    cool = [("888 rpm", "CPU Fan · 38 %", C["teal"]), ("0 rpm", "Pump Fan · есть сенсор", C["amber"]),
            ("1 из 7", "вентиляторов вращается", C["slate"])]
    for i, (v, lab, col) in enumerate(cool):
        x = 6.90 + i * 1.90
        add_text(s, x, 2.24, 1.82, 0.3, v, size=15, color=col, bold=True)
        add_text(s, x, 2.57, 1.82, 0.2, lab, size=7.3, color=C["muted"])
    add_rect(s, 6.90, 2.85, 5.62, 0.012, fill=C["border"])
    add_text(s, 6.90, 2.94, 5.62, 0.44,
             "`liquid_cooling_present=false` · `liquid_cooling_status=not_detected` · `confidence=medium`\n"
             "`pump_present=true`, но признаков работающей СЖО нет; корпусные вентиляторы — 0 rpm, `System Fan #2` помечен как implausible.",
             size=8.0, color=C["slate"], line_spacing=1.03)
    add_text(s, 6.90, 3.50, 5.62, 0.54,
             "Items: `cpu_fan_rpm`, `pump_rpm`, `liquid_present`, `liquid_status`, `case_fans_running`, "
             "`fans_total`, `fans_running`. Триггер на помпу требует `liquid_present=1`, поэтому на стенде он не активен.",
             size=8.0, color=C["muted"], line_spacing=1.0)

    # Temperatures & voltages
    add_accent_card(s, 0.62, 4.34, 6.00, 2.52, accent=C["amber"], bar="top")
    add_text(s, 0.80, 4.48, 3.2, 0.26, "Температуры и напряжения", size=12.5, color=C["navy"], bold=True)
    add_text(s, 0.80, 4.82, 2.75, 0.2, "ТЕМПЕРАТУРЫ, °C", size=7.6, color=C["faint"], bold=True)
    temps = [("CPU Package", "38"), ("CPU Socket", "40"), ("VRM MOS", "44,5"), ("Чипсет PCH", "49"),
             ("Плата", "44"), ("GPU hotspot", "43,2"), ("GPU memory", "32"), ("Макс. диск", "40")]
    for i, (lab, val) in enumerate(temps):
        y = 5.06 + (i // 2) * 0.40
        x = 0.80 + (i % 2) * 1.38
        add_text(s, x, y, 0.86, 0.2, lab, size=7.5, color=C["muted"])
        add_text(s, x + 0.84, y, 0.46, 0.2, val, size=9.0, color=C["navy"], bold=True, align=PP_ALIGN.RIGHT)
        add_rect(s, x, y + 0.24, 1.26, 0.05, fill="FEF3C7", radius=0.5)
        try:
            frac = min(1.0, float(val.replace(",", ".")) / 100.0)
        except Exception:
            frac = 0.5
        add_rect(s, x, y + 0.24, max(0.08, 1.26 * frac), 0.05, fill=C["amber"], radius=0.5)
    add_text(s, 3.88, 4.82, 2.55, 0.2, "НАПРЯЖЕНИЯ, В", size=7.6, color=C["faint"], bold=True)
    volts = [("CMOS", "3,160", True), ("Vcore", "1,313", True), ("DIMM", "1,288", False),
             ("+12 В", "12,192", False), ("+5 В", "4,990", False), ("+3,3 В", "3,348", False)]
    for i, (lab, val, warn) in enumerate(volts):
        y = 5.07 + i * 0.26
        add_text(s, 3.88, y, 1.3, 0.2, lab, size=8.2, color=C["slate"])
        add_text(s, 5.12, y, 1.28, 0.2, val, size=8.8, color=C["teal"] if warn else C["navy"], bold=True,
                 align=PP_ALIGN.RIGHT)
    add_text(s, 3.88, 6.58, 2.52, 0.2, "Порог CMOS: ≥ 2,8 В", size=7.4, color=C["faint"])

    # Summary & collector
    add_accent_card(s, 6.72, 4.34, 5.99, 2.52, accent=C["violet"], bar="top")
    add_text(s, 6.90, 4.48, 3.4, 0.26, "Сводка и коллектор", size=12.5, color=C["navy"], bold=True)
    add_text(s, 6.90, 4.82, 5.62, 0.44,
             "`summary` — 4 item: `health`, `issues`, `issues_critical`, `issues_warning`. "
             "`collector` — 4 item: `collected_at`, `duration`, `host`, `version`.",
             size=8.0, color=C["slate"], line_spacing=1.0)
    kp = [("ok", "health_status", C["green"]), ("0", "issues всего", C["teal"]),
          ("0", "critical / warning", C["blue"]), ("15,2 с", "duration_ms = 15219", C["violet"])]
    for i, (v, lab, col) in enumerate(kp):
        x = 6.90 + i * 1.42
        add_text(s, x, 5.32, 1.36, 0.34, v, size=17, color=col, bold=True)
        add_text(s, x, 5.68, 1.36, 0.3, lab, size=7.2, color=C["muted"], line_spacing=0.95)
    add_rect(s, 6.90, 6.02, 5.62, 0.012, fill=C["border"])
    add_text(s, 6.90, 6.12, 5.62, 0.56,
             "Снимок: `schema=1`, версия 1.0.1, `collector.errors=[]`, uptime 3647 с, размер ~27 КБ. "
             "Именно `summary.health` и `issues_critical` питают два общих триггера, а `collected_at` — контроль свежести данных.",
             size=8.1, color=C["slate"], line_spacing=1.03)
    d.notes(s, "Здесь собраны остальные компоненты. GPU: одна карта RTX 4080 SUPER, 33 градуса, hotspot 43,2, VRAM 32 градуса, "
               "загрузка 5%, занято 9,43% видеопамяти, мощность 11,77 ватта. Помимо пяти сводных items, LLD создаёт 14 items по карте. "
               "Охлаждение: CPU-вентилятор 888 оборотов, помпа 0, вращается 1 вентилятор из 7. Важный нюанс: датчик помпы есть, "
               "но СЖО не обнаружена, статус not_detected, confidence medium, поэтому триггер на помпу не срабатывает. "
               "Температуры и шесть линий напряжения — от 3,16 вольта на CMOS до 12,192 на линии +12. "
               "Сводка: health ok, проблем нет, сборка заняла 15,2 секунды, ошибок этапов нет.")
