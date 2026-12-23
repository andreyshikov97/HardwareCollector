# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s25(d):
    s, top = d.content('02 · Метрики', 'Охлаждение и определение СЖО',
                       'СЖО определяется по совокупности признаков, а не по одному датчику. Результат — флаг, статус, уровень уверенности и список найденных устройств.')
    add_accent_card(s, 0.62, 1.78, 5.70, 1.76, accent=C['cyan'], bar='top')
    add_text(s, 0.80, 1.90, 4.8, 0.24, 'Признаки СЖО', size=11.0, color=C['navy'], bold=True)
    feats = [
        ('1', 'Сенсор или устройство помпы: pump_present=true, тип pump в fan_map.'),
        ('2', 'Помпа или связанные вентиляторы имеют ненулевые обороты.'),
        ('3', 'Эвристика по имени устройства (AIO, pump, liquid) и количеству вентиляторов.'),
    ]
    for i, (num, text) in enumerate(feats):
        y = 2.20 + i * 0.42
        num_circle(s, 0.80, y, 0.27, num, fill=C['cyan'], size=7.8)
        add_text(s, 1.16, y - 0.01, 4.98, 0.38, text, size=8.3, color=C['slate'], line_spacing=0.98)

    add_accent_card(s, 0.62, 3.68, 5.70, 1.56, accent=C['violet'], bar='top')
    add_text(s, 0.80, 3.80, 4.8, 0.24, 'Результат в снимке', size=11.0, color=C['navy'], bold=True)
    fields = [
        ('liquid_cooling_present', 'bool — СЖО обнаружена'),
        ('liquid_cooling_status', 'running / stopped / not_detected'),
        ('liquid_cooling_confidence', 'low / medium / high'),
        ('liquid_cooling_devices[]', 'найденные устройства СЖО'),
    ]
    for i, (k, v) in enumerate(fields):
        y = 4.10 + i * 0.27
        add_text(s, 0.80, y, 2.25, 0.2, k, size=7.8, color=C['violet'], bold=True)
        add_text(s, 3.05, y, 3.1, 0.2, v, size=8.0, color=C['slate'])

    add_accent_card(s, 6.52, 1.78, 6.19, 1.76, accent=C['red'], bar='left', fill='FEF2F2', line='FECACA')
    add_text(s, 6.74, 1.90, 5.4, 0.22, 'Триггер «помпа СЖО не работает» · HIGH', size=9.6, color='991B1B', bold=True)
    add_code(s, 6.74, 2.18, 5.66, 0.64, [
        ('last(hwmetrics.cooling.liquid_present)=1', 'FEE2E2'),
        ('  and last(hwmetrics.cooling.pump_rpm)<{$HW.FAN.MIN.RPM}', 'FEE2E2'),
    ], size=7.7, fill='7F1D1D', line='991B1B', padding=0.09)
    add_text(s, 6.74, 2.96, 5.6, 0.48,
             'На стенде liquid_present=0 и pump_rpm=0, но триггер не активен: признаков СЖО нет, помпа не ожидается.',
             size=8.0, color='7F1D1D', line_spacing=1.0)

    add_text(s, 6.52, 3.72, 6.19, 0.22, 'Items охлаждения в State', size=8.0, color=C['faint'], bold=True)
    rows = [
        ['Item', 'Стенд', 'Смысл'],
        ['hwmetrics.cooling.cpu_fan_rpm', '891', 'CPU-вентилятор, rpm'],
        ['hwmetrics.cooling.pump_rpm', '0', 'помпа, rpm'],
        ['hwmetrics.cooling.pump_present', '1', 'разъём помпы задействован'],
        ['hwmetrics.cooling.liquid_present', '0', 'СЖО обнаружена (0/1)'],
        ['hwmetrics.cooling.liquid_status', 'not_detected', 'running / stopped / not_detected'],
        ['hwmetrics.cooling.case_fans_running', '0', 'работающих корпусных'],
        ['hwmetrics.cooling.fans_total', '7', 'всего вентиляторов'],
        ['hwmetrics.cooling.fans_running', '1', 'вращается сейчас'],
    ]
    add_table(s, 6.52, 3.98, 6.19, [2.72, 1.26, 2.21], rows, font_size=7.4, header_size=7.3,
              row_h=0.235, header_h=0.26, cell_margin=0.04,
              colors={**{(r, 0): '0F766E' for r in range(1, 9)}, (3, 1): 'B45309', (4, 1): 'B45309'},
              fills={(3, 1): 'FFFBEB', (4, 1): 'FFFBEB'})
    add_card(s, 6.52, 6.20, 6.19, 0.54, fill='FFFBEB', line='FDE68A', radius=0.12)
    add_text(s, 6.70, 6.27, 5.86, 0.40,
             'Стенд: pump_present=true, Pump Fan 0 rpm, корпусные 0 rpm, вращается только CPU Fan 891 rpm. Итог: liquid_present=false, status=not_detected, confidence=medium, devices=[].',
             size=7.4, color='78350F', line_spacing=0.98)
    d.notes(s, 'Определение СЖО — эвристика, и это честно отражено в снимке. Учитываются три группы признаков: наличие сенсора или устройства помпы, '
               'ненулевые обороты помпы или связанных вентиляторов, а также имена устройств вроде AIO, pump или liquid. Результат — логический флаг, '
               'статус running, stopped или not_detected, уверенность и список устройств. Триггер на неработающую помпу срабатывает только если '
               'liquid_present равен единице и обороты помпы ниже 200. На стенде есть датчик Pump Fan, но он показывает ноль, корпусные вентиляторы тоже стоят, '
               'а крутится только CPU-вентилятор. Поэтому система корректно говорит: СЖО не обнаружена, уверенность средняя, триггер не активен.')
