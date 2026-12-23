# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s22(d):
    s, top = d.content('02 · Метрики', 'State LLD: 21 прототип триггера → 50 триггеров на стенде',
                       'Прототип описывает правило один раз, а Zabbix инстанцирует его для каждого диска, GPU, модуля RAM и вентилятора.')
    rows = [
        ['Группа LLD', 'Прототипов триггеров', 'Объектов на стенде', 'Триггеров на стенде', 'Пример условия'],
        ['Диски (базовые)', '6', '4', '24', 'last(disk.health[...]) < {$HW.DISK.HEALTH.WARN}'],
        ['SATA SMART', '5', '3', '15', 'change(disk.reallocated[...]) > 0'],
        ['NVMe SMART', '4', '1', '4', 'disk.percentage_used[...] > {$HW.NVME.WEAR.MAX}'],
        ['GPU', '3', '1', '3', 'last(gpu.item.temperature[...]) > {$HW.GPU.TEMP.MAX}'],
        ['RAM', '1', '2', '2', 'last(ram.temperature[...]) > {$HW.RAM.TEMP.MAX}'],
        ['Вентиляторы', '0', '5', '0', '—'],
        ['CPU-вентилятор', '1', '1', '1', 'last(fan.cpu.rpm[...]) < {$HW.FAN.MIN.RPM}'],
        ['Помпа', '1', '1', '1', 'liquid_present=1 and pump_rpm < {$HW.FAN.MIN.RPM}'],
        ['Итого', '21', '18', '50', 'PROBLEM = 0 · ошибок вычисления 0'],
    ]
    add_table(s, 0.62, 1.78, 12.09, [1.72, 1.45, 1.48, 1.48, 5.96], rows,
              font_size=7.9, header_size=7.8, row_h=0.345, header_h=0.32,
              first_col_bold=True, cell_margin=0.045,
              aligns=[PP_ALIGN.LEFT, PP_ALIGN.CENTER, PP_ALIGN.CENTER, PP_ALIGN.CENTER, PP_ALIGN.LEFT],
              colors={**{(r, 0): '0F172A' for r in range(1, 10)}, **{(r, 3): '0D9488' for r in range(1, 10)}, **{(9, c): '0D9488' for c in range(5)}},
              fills={(9, c): 'E6FFFA' for c in range(5)})
    add_card(s, 0.62, 5.64, 12.09, 0.86, fill='F8FAFC', line=C['border'], radius=0.08)
    add_text(s, 0.82, 5.72, 11.7, 0.70,
             'Пороговые макросы: health WARN 70 / CRIT 40, температура диска 55 / 65, NVMe wear 90 / spare 10, минимальные обороты 200, SMART fail max 0. '
             'На стенде 50 LLD-триггеров, PROBLEM = 0, ошибок вычисления 0. Все имена прототипов на русском, макросы подставляют реальные модели и слоты.',
             size=8.1, color=C['slate'], line_spacing=1.03)
    d.notes(s, 'LLD-триггеры устроены через прототипы. В таблице видно, как 21 прототип превращается в 50 триггеров на стенде: '
               'базовые дисковые правила на четыре диска дают 24 триггера, SATA на три диска — 15, NVMe на один диск — четыре, GPU — три, RAM — два, '
               'CPU-вентилятор и помпа — по одному. Корпусные вентиляторы триггеров не создают. Справа приведены примеры условий. '
               'Все имена на русском, макросы подставляют реальные модели и слоты. После пересборки шаблона обнаруженные сущности пересоздаются автоматически.')
