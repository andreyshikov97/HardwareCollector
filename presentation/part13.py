# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s24(d):
    s, top = d.content("02 · Метрики", "Охлаждение и определение СЖО",
                       "СЖО определяется по совокупности признаков, а не по одному датчику. Результат — флаг, статус, "
                       "уровень уверенности и список найденных устройств.")
    add_accent_card(s, 0.62, 1.78, 5.72, 1.78, accent=C["cyan"], bar="top")
    add_text(s, 0.80, 1.90, 4.8, 0.24, "Признаки СЖО", size=11.0, color=C["navy"], bold=True)
    feats = [
        ("1", "Сенсор или устройство помпы: `pump_present=true`, тип `pump` в `fan_map`."),
        ("2", "Помпа или связанные вентиляторы имеют ненулевые обороты."),
        ("3", "Эвристика по имени устройства (AIO, pump, liquid) и количеству вентиляторов."),
    ]
    for i, (num, text) in enumerate(feats):
        y = 2.20 + i * 0.43
        num_circle(s, 0.80, y, 0.27, num, fill=C["cyan"], size=7.8)
        add_text(s, 1.16, y - 0.01, 5.0, 0.38, text, size=8.3, color=C["slate"], line_spacing=0.98)

    add_accent_card(s, 0.62, 3.70, 5.72, 1.60, accent=C["violet"], bar="top")
    add_text(s, 0.80, 3.82, 4.8, 0.24, "Результат в снимке", size=11.0, color=C["navy"], bold=True)
    fields = [
        ("`liquid_cooling_present`", "bool — СЖО обнаружена"),
        ("`liquid_cooling_status`", "`running` / `stopped` / `not_detected`"),
        ("`liquid_cooling_confidence`", "`low` / `medium` / `high`"),
        ("`liquid_cooling_devices[]`", "найденные устройства СЖО"),
    ]
    for i, (k, v) in enumerate(fields):
        y = 4.12 + i * 0.27
        add_text(s, 0.80, y, 2.25, 0.2, k, size=7.9, color=C["violet"], bold=True)
        add_text(s, 3.05, y, 3.1, 0.2, v, size=8.1, color=C["slate"])

    add_accent_card(s, 0.62, 5.44, 5.72, 1.44, accent=C["red"], bar="left", fill="FEF2F2", line="FECACA")
    add_text(s, 0.84, 5.54, 5.2, 0.22, "Триггер «HwCollector: помпа СЖО не работает» · HIGH", size=9.3,
             color="991B1B", bold=True)
    add_code(s, 0.84, 5.82, 5.28, 0.62, [
        ("last(hwmetrics.cooling.liquid_present)=1", "FEE2E2"),
        ("  and min(hwmetrics.cooling.pump_rpm,3m) < {$HW.FAN.MIN.RPM}", "FEE2E2"),
    ], size=8.0, fill="7F1D1D", line="991B1B", padding=0.09)
    add_text(s, 0.84, 6.50, 5.2, 0.30,
             "На стенде `liquid_present=0` и `pump_rpm=0`, но триггер не активен: признаков СЖО нет, помпа не ожидается.",
             size=7.9, color="7F1D1D", line_spacing=1.0)

    # right: states
    states = [
        ("running", "СЖО работает", "помпа / связанные вентиляторы вращаются", "16A34A", "DCFCE7"),
        ("stopped", "СЖО остановлена", "СЖО есть, но помпа 0 rpm", "B91C1C", "FEE2E2"),
        ("not_detected", "СЖО не обнаружена", "признаков СЖО недостаточно", "475569", "F1F5F9"),
    ]
    for i, (name, title, sub, col, bg) in enumerate(states):
        x = 6.52 + i * 2.08
        add_card(s, x, 1.78, 1.98, 1.05, fill=bg, line=bg, radius=0.08)
        add_text(s, x + 0.10, 1.86, 1.78, 0.24, title, size=9.0, color=col, bold=True)
        add_text(s, x + 0.10, 2.12, 1.78, 0.2, name, size=8.4, color=col, bold=True, font=MONO)
        add_text(s, x + 0.10, 2.36, 1.78, 0.4, sub, size=7.2, color=C["slate"], line_spacing=0.96)
    add_text(s, 6.52, 2.90, 6.18, 0.2,
             "Статус не выбирается по одному датчику: учитываются помпа, вентиляторы, имена устройств и уверенность.",
             size=7.8, color=C["muted"])

    rows = [
        ["Item охлаждения", "Стенд", "Смысл"],
        ["hwmetrics.cooling.cpu_fan_rpm", "888", "CPU-вентилятор, rpm"],
        ["hwmetrics.cooling.pump_rpm", "0", "помпа, rpm"],
        ["hwmetrics.cooling.liquid_present", "0", "СЖО обнаружена (bool → 0/1)"],
        ["hwmetrics.cooling.liquid_status", "not_detected", "running / stopped / not_detected"],
        ["hwmetrics.cooling.case_fans_running", "0", "работающих корпусных"],
        ["hwmetrics.cooling.fans_total", "7", "всего вентиляторов"],
        ["hwmetrics.cooling.fans_running", "1", "вращается сейчас"],
    ]
    add_table(s, 6.52, 3.16, 6.19, [2.86, 1.02, 2.31], rows, font_size=8.0, header_size=7.9,
              row_h=0.265, header_h=0.28,
              colors={**{(r, 0): "0F766E" for r in range(1, 8)}, (3, 1): "B45309", (2, 1): "B45309"},
              first_col_bold=False, cell_margin=0.05)
    # monospace-ish key col via code color is not directly supported; set teal

    add_accent_card(s, 6.52, 5.44, 6.19, 1.44, accent=C["amber"], bar="left", fill="FFFBEB", line="FDE68A")
    add_text(s, 6.72, 5.54, 5.8, 0.22, "Стенд: датчик помпы есть, но это не СЖО", size=9.6, color="92400E", bold=True)
    add_text(s, 6.72, 5.82, 5.82, 0.98,
             "`pump_present=true`, `Pump Fan` = 0 rpm, корпусные вентиляторы = 0 rpm, вращается только CPU Fan (888 rpm). "
             "Итог: `liquid_cooling_present=false`, `status=not_detected`, `confidence=medium`, `devices=[]` — на стенде "
             "воздушное охлаждение. `System Fan #2` отброшен как implausible и не искажает картину.",
             size=8.1, color="78350F", line_spacing=1.04)
    d.notes(s, "Определение СЖО — эвристика, и это честно отражено в снимке. Учитываются три группы признаков: наличие сенсора "
               "или устройства помпы, ненулевые обороты помпы или связанных вентиляторов, а также имена устройств вроде AIO, "
               "pump или liquid. Результат — логический флаг, статус running, stopped или not_detected, уверенность и список "
               "устройств. Триггер на неработающую помпу срабатывает только если liquid_present равен единице и обороты помпы "
               "ниже 200. На стенде есть датчик Pump Fan, но он показывает ноль, корпусные вентиляторы тоже стоят, а крутится "
               "только CPU-вентилятор. Поэтому система корректно говорит: СЖО не обнаружена, уверенность средняя, триггер не активен.")
