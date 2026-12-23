# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s28(d):
    s, top = d.content('02 · Метрики', 'Inventory-триггеры: 20 общих, 8 прототипов и 19 LLD на стенде',
                       '18 триггеров change() ловят замену комплектующих, 2 триггера доступности следят за свежестью inventory-снимка.')
    rows = [
        ['Группа', 'Триггеров', 'Условие', 'Что проверяется'],
        ['Доступность', '2', 'nodata / возраст', 'hwmetrics.inv.collected_at: 26h и 129600 с'],
        ['Система', '2', 'change() <> 0', 'system.serial · system.uuid'],
        ['Материнская плата', '2', 'change() <> 0', 'board.part_number · board.serial'],
        ['CPU', '3', 'change() <> 0', 'part_number · serial · processor_id'],
        ['Хеши', '7', 'change() <> 0', 'config · system · motherboard · cpu · memory · gpu · storage'],
        ['Счётчики', '4', 'change() <> 0', 'components_total · memory_modules · gpus · disks'],
        ['Итого', '20', '—', '18 change() + 2 доступность'],
    ]
    add_table(s, 0.62, 1.78, 7.85, [1.72, 0.78, 1.25, 4.10], rows, font_size=7.9, header_size=7.9,
              row_h=0.43, header_h=0.32, first_col_bold=True, cell_margin=0.05,
              aligns=[PP_ALIGN.LEFT, PP_ALIGN.CENTER, PP_ALIGN.CENTER, PP_ALIGN.LEFT],
              colors={**{(r, 0): '0F172A' for r in range(1, 8)}, **{(7, c): '0D9488' for c in range(4)}},
              fills={(7, c): 'E6FFFA' for c in range(4)})

    add_accent_card(s, 8.66, 1.78, 4.05, 2.10, accent=C['violet'], bar='top')
    add_text(s, 8.84, 1.90, 3.6, 0.24, 'LLD-триггеры Inventory', size=10.6, color=C['navy'], bold=True)
    add_text(s, 8.84, 2.22, 3.68, 1.54,
             '8 прототипов триггеров: RAM 2, GPU 3, диски 3. На стенде 19 LLD-триггеров: RAM 2×2 = 4, GPU 3, диски 3×4 = 12. '
             'Все проверяют change() по артикулу, серийному номеру, прошивке или UUID.',
             size=8.1, color=C['slate'], line_spacing=1.04)

    add_accent_card(s, 8.66, 4.02, 4.05, 2.62, accent=C['amber'], bar='top', fill='FFFBEB', line='FDE68A')
    add_text(s, 8.84, 4.14, 3.6, 0.24, 'Пороги и макросы', size=10.6, color='92400E', bold=True)
    add_bullets(s, 8.84, 4.46, 3.66, 2.00, [
        '{$HW.INVENTORY.INTERVAL} = 12h — интервал мастера hwmetrics.inventory.get.',
        '{$HW.INVENTORY.NODATA.PERIOD} = 26h — отсутствие данных; с запасом к 12 часам.',
        '{$HW.INVENTORY.DATA.AGE.MAX} = 129600 с — максимальный возраст снимка, 36 часов.',
        'history 30d, trends 0; DISCARD_UNCHANGED_HEARTBEAT на служебных полях.',
    ], size=7.5, space_after=2.5, line_spacing=0.98, bullet_color=C['amber'])

    add_card(s, 0.62, 5.26, 7.85, 1.62, fill=C['lightblue'], line='BFDBFE', radius=0.08)
    add_text(s, 0.82, 5.36, 7.4, 0.24, 'Как Inventory ловит замену комплектующего', size=10.2, color=C['blue_dark'], bold=True)
    add_bullets(s, 0.82, 5.66, 7.44, 1.12, [
        'При замене модуля RAM меняется part_number или serial — срабатывает триггер по конкретному слоту {#RAM_SLOT}.',
        'При замене GPU меняется P/N, S/N или UUID — срабатывает триггер по конкретному GPU {#GPU_NAME}.',
        'При замене диска меняется P/N, S/N или firmware — срабатывает триггер по {#DISK_MODEL}. Хеши конфигурации дают быстрый сводный сигнал.',
    ], size=7.9, space_after=2.5, line_spacing=0.98, bullet_color=C['blue'])

    add_card(s, 8.66, 5.26, 4.05, 0.62, fill='F8FAFC', line=C['border'], radius=0.1)
    add_text(s, 8.82, 5.34, 3.72, 0.46,
             'На стенде 109 триггеров HwCollector: 40 общих + 69 LLD. PROBLEM = 0, ошибок нет.',
             size=7.8, color=C['slate'], line_spacing=1.0)
    d.notes(s, 'Inventory-триггеров двадцать. Два относятся к доступности: отсутствие данных по inv.collected_at и устаревание снимка. '
               'Остальные восемнадцать используют change() по нулевой: серийники и UUID системы, артикулы и серийники платы, три поля CPU, '
               'семь хешей и четыре счётчика комплектующих. Восемь прототипов LLD превращаются на стенде в девятнадцать триггеров: '
               'четыре по модулям RAM, три по видеокарте и двенадцать по дискам. Всего на хосте 109 триггеров HwCollector: сорок общих и шестьдесят девять LLD. '
               'Ни одного PROBLEM и ни одной ошибки вычисления.')
