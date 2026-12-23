# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s33(d):
    s, top = d.content("03 · Триггеры State", "State-триггеры: 20 общих триггеров по метрикам и доступности",
                       "Триггеры используют last() для температур и порогов, avg(...,#3) для загрузок и "
                       "nodata()/last() для контроля свежести снимка.")
    rows = [
        ["Группа", "Триггеров", "Условие и макрос", "Severity"],
        ["Доступность", "3", "nodata(collected_at,45m) · now()−last>1800 · last<1", "DISASTER/WARNING"],
        ["CPU, RAM, GPU", "5", "avg(cpu.load,#3)>90 · last(cpu.temp)>95 · avg(ram.used,#3)>90 · GPU temp/hotspot", "HIGH/WARNING"],
        ["Накопители", "5", "health_min<70 · <40 · temp_max>55 · >65 · smart_failed>0", "WARNING/HIGH/AVERAGE/DISASTER"],
        ["VRM и чипсет", "2", "last(temperature.vrm)>95 · last(temperature.chipset)>80", "WARNING"],
        ["CMOS", "1", "last(voltage.cmos)<2.8", "WARNING"],
        ["Охлаждение", "2", "cpu_fan_rpm<200 · liquid_present=1 and pump_rpm<200", "HIGH"],
        ["Сводка", "2", 'summary.health<>"ok" · summary.issues_critical>0', "WARNING"],
        ["Итого", "20", "3 доступность + 17 порогов", "0 PROBLEM на стенде"],
    ]
    add_table(s, 0.62, 1.78, 12.09, [1.50, 0.80, 6.94, 2.85], rows, font_size=7.7, header_size=7.8,
              row_h=0.40, header_h=0.34, first_col_bold=True, cell_margin=0.05,
              aligns=[PP_ALIGN.LEFT, PP_ALIGN.CENTER, PP_ALIGN.LEFT, PP_ALIGN.LEFT],
              colors={**{(r, 0): "0F172A" for r in range(1, 9)},
                      **{(r, 1): "1D4ED8" for r in range(1, 9)}},
              fills={(8, c): "EAF2FF" for c in range(4)})
    add_code(s, 0.62, 5.30, 6.70, 1.24, [
        ("last(hwmetrics.cpu.temperature)>{$HW.CPU.TEMP.MAX}", "7DD3FC"),
        ("avg(hwmetrics.cpu.load,#3)>{$HW.CPU.LOAD.MAX}", "7DD3FC"),
        ("last(hwmetrics.storage.health_min)<{$HW.DISK.HEALTH.WARN}", "FDE68A"),
        ("nodata(hwmetrics.collected_at,{$HW.STATE.NODATA.PERIOD})=1", "86EFAC"),
    ], size=8.0, title="ПРИМЕРЫ ВЫРАЖЕНИЙ STATE", padding=0.11)
    add_card(s, 7.60, 5.22, 5.11, 1.92, fill="F8FAFC", line=C["border"], radius=0.08)
    add_text(s, 7.78, 5.32, 4.7, 0.24, "Что важно", size=10.2, color=C["navy"], bold=True)
    add_bullets(s, 7.78, 5.60, 4.74, 1.44, [
        "Для температур и порогов — `last()`: реакция на последний сбор.",
        "Для загрузок — `avg(...,#3)`: сглаживание трёх сборов (45 минут при 15m).",
        "Свежесть — три триггера на `hwmetrics.collected_at`, а не на master `history=0`.",
        "На стенде 0 PROBLEM и 0 ошибок вычисления выражений.",
    ], size=7.8, space_after=2.5, line_spacing=0.98, bullet_color=C["blue"])
    d.notes(s, "В State-шаблоне 20 обычных триггеров. Три из них следят за доступностью снимка через hwmetrics.collected_at: "
               "nodata за 45 минут, возраст больше 1800 секунд и отсутствие значения. Остальные 17 — пороговые: температуры и "
               "загрузки CPU, RAM и GPU, ресурс и температура дисков, ошибки SMART, VRM, чипсет, CMOS, вентиляторы, помпа и "
               "сводка. Для температур используется last, для загрузок — среднее по трём последним сборам. На стенде нет ни "
               "одной проблемы и ни одной ошибки вычисления.")
