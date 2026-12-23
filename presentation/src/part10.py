# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s20(d):
    s, top = d.content('02 · Метрики', 'GPU, температуры, напряжения и охлаждение', 'State хранит сенсоры и сводные значения, Inventory — идентификаторы GPU и комплектующих. На стенде RTX 4080 SUPER и воздушное охлаждение.')
    add_accent_card(s, 0.62, 1.78, 6.05, 2.40, accent=C['pink'], bar='top')
    add_text(s, 0.80, 1.92, 3.2, 0.24, 'GPU', size=11.5, color=C['navy'], bold=True)
    add_chip(s, 5.10, 1.92, 1.38, 0.26, '5 сводных item', fill='FCE7F3', color='BE185D', size=7.6)
    add_text(s, 0.80, 2.22, 5.7, 0.26, 'NVIDIA GeForce RTX 4080 SUPER · MSI · GDDR6X 16 ГБ', size=10.2, color='BE185D', bold=True)
    gpu = [('36 °C', 'ядро'), ('45,7 °C', 'hotspot'), ('36 °C', 'VRAM'), ('37 %', 'загрузка'), ('10,42 %', 'VRAM 1706 МБ'), ('15,1 Вт', 'мощность')]
    for i, (v, lab) in enumerate(gpu):
        x = 0.80 + (i % 3) * 1.87
        y = 2.54 + (i // 3) * 0.56
        add_text(s, x, y, 1.76, 0.26, v, size=12.0, color=C['navy'], bold=True)
        add_text(s, x, y + 0.25, 1.76, 0.18, lab, size=7.0, color=C['muted'])
    add_rect(s, 0.80, 3.66, 5.68, 0.012, fill=C['border'])
    add_text(s, 0.80, 3.72, 5.68, 0.18, 'State: 10 LLD-item прототипов и 3 триггера на GPU; Inventory: 14 item идентификации GPU.', size=7.3, color=C['slate'])
    add_text(s, 0.80, 3.93, 5.68, 0.18, 'Драйвер 621.47 · VBIOS 95.03.44.00.6a · вентилятор 30 % / 1178 rpm · P/N 10DE:2702-1462:5118.', size=7.1, color=C['muted'], line_spacing=0.98)

    add_accent_card(s, 6.85, 1.78, 5.85, 2.40, accent=C['cyan'], bar='top')
    add_text(s, 7.03, 1.92, 3.2, 0.24, 'Охлаждение', size=11.5, color=C['navy'], bold=True)
    add_chip(s, 11.28, 1.92, 1.24, 0.26, '9 item', fill=C['lightteal'], color=C['teal'], size=7.6)
    cool = [('934 rpm', 'CPU Fan · 37 %', C['teal']), ('0 rpm', 'Pump Fan', C['amber']), ('1 из 7', 'вентиляторов вращается', C['slate'])]
    for i, (v, lab, col) in enumerate(cool):
        x = 7.03 + i * 1.88
        add_text(s, x, 2.24, 1.76, 0.30, v, size=14.5, color=col, bold=True)
        add_text(s, x, 2.56, 1.76, 0.2, lab, size=7.1, color=C['muted'])
    add_rect(s, 7.03, 2.84, 5.48, 0.012, fill=C['border'])
    add_text(s, 7.03, 2.90, 5.48, 0.38, 'pump_present=false · liquid_cooling_present=false\nliquid_cooling_status=not_detected · confidence=none · devices=[]', size=7.2, color=C['slate'], line_spacing=1.02)
    add_bullets(s, 7.03, 3.34, 5.48, 0.74, [
        'На стенде есть датчик Pump Fan, но СЖО не обнаружена: корпусные вентиляторы стоят, `System Fan #2` помечен как implausible.',
        'Триггер на помпу требует `liquid_present=1`, поэтому на стенде не активен.',
    ], size=7.2, space_after=2, line_spacing=0.96, bullet_color=C['cyan'])

    add_accent_card(s, 0.62, 4.34, 6.05, 2.38, accent=C['amber'], bar='top')
    add_text(s, 0.80, 4.46, 4.8, 0.24, 'Температуры, °C', size=10.5, color=C['navy'], bold=True)
    temps = ['CPU 42', 'Socket 41', 'VRM 45,5', 'Чипсет 51', 'Плата 45,5', 'GPU 36', 'Hotspot 45,7', 'GPU mem 36', 'Диски 40']
    for i, t in enumerate(temps):
        x = 0.82 + (i % 3) * 1.86
        y = 4.80 + (i // 3) * 0.44
        add_chip(s, x, y, 1.74, 0.34, t, fill='FEF3C7' if i in (2, 3) else C['light'], color='B45309' if i in (2, 3) else C['navy'], size=8.2)
    add_text(s, 0.82, 6.20, 5.65, 0.34, '10 температурных item в State; пороги `{$HW.*.TEMP.MAX}` и `{$HW.CMOS.MIN}`.', size=7.6, color=C['muted'])

    add_accent_card(s, 6.85, 4.34, 5.85, 2.38, accent=C['violet'], bar='top')
    add_text(s, 7.03, 4.46, 2.8, 0.24, 'Напряжения, В', size=10.5, color=C['navy'], bold=True)
    volts = ['CMOS 3,160', 'Vcore 1,320', 'DIMM 1,288', '+12 12,192', '+5 4,990', '+3,3 3,344']
    for i, v in enumerate(volts):
        x = 7.03 + (i % 2) * 2.68
        y = 4.78 + (i // 2) * 0.38
        add_chip(s, x, y, 2.52, 0.30, v, fill=C['lightviolet'], color=C['violet'], size=8.2)
    add_rect(s, 7.03, 5.98, 5.48, 0.012, fill=C['border'])
    add_text(s, 7.03, 6.06, 5.48, 0.50, 'Сводка State: health_status=ok · issues_total=0 · issues_critical=0 · collector.duration_ms=18315 · JSON 13 000 Б · 0 unsupported.', size=7.8, color=C['slate'], line_spacing=1.02)
    d.notes(s, 'Здесь остальные компоненты State. GPU: одна карта RTX 4080 SUPER, 36 градусов, hotspot 45,7, VRAM 36, загрузка 37 процентов, занято 10,42 процента видеопамяти, мощность 15,1 ватта, вентилятор 30 процентов и 1178 оборотов. В State у GPU десять LLD-item прототипов и три триггера, в Inventory — четырнадцать идентификационных item и три прототипа триггеров. Охлаждение: CPU-вентилятор 934 оборота и подтверждён флагом cpu_fan_present; помпы нет, pump_present=false, СЖО не обнаружена, статус not_detected, уверенность none, вращается один вентилятор из семи, System Fan #2 помечен как implausible. Температуры: CPU 42, сокет 41, VRM 45,5, чипсет 51, плата 45,5, GPU 36, hotspot 45,7, память GPU 36, диски 40. Напряжения: CMOS 3,16, ядро 1,32, DIMM 1,288, линия +12 12,192, +5 4,99, +3,3 3,344. Сводка здорова, проблем нет, сбор State занял 18,3 секунды, документ 13 000 байт.')