# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s21(d):
    s, top = d.content('02 · Метрики', 'LLD State: 8 правил, 41 прототип item и 21 триггер',
                       'Правила читают готовые карты снимка и создают items и триггеры под каждый диск, GPU, модуль RAM и вентилятор.')
    rows = [
        ['Правило', 'Ключ', 'Фильтр', 'Item', 'Триг.', 'Стенд: объекты и триггеры'],
        ['Диски (базовые)', 'hwmetrics.discovery.disks', '—', '10', '6', '4 диска · 24 триггера'],
        ['SATA SMART', 'hwmetrics.discovery.disks.sata', '{#DISK_BUS} MATCHES_REGEX SATA', '5', '5', '3 диска · 15 триггеров'],
        ['NVMe SMART', 'hwmetrics.discovery.disks.nvme', '{#DISK_BUS} MATCHES_REGEX NVMe', '6', '4', '1 диск · 4 триггера'],
        ['GPU', 'hwmetrics.discovery.gpus', '—', '10', '3', '1 GPU · 3 триггера'],
        ['RAM', 'hwmetrics.discovery.ram', 'только установленные модули', '5', '1', '2 модуля · 2 триггера'],
        ['Вентиляторы', 'hwmetrics.discovery.fans', '{#FAN_TYPE} MATCHES_REGEX case', '3', '0', '5 корпусных · 0 триггеров'],
        ['CPU-вентилятор', 'hwmetrics.discovery.cpu_fan', '{#FAN_TYPE} MATCHES_REGEX cpu', '1', '1', '1 вентилятор · 1 триггер'],
        ['Помпа', 'hwmetrics.discovery.pump', '{#FAN_TYPE} MATCHES_REGEX pump', '1', '1', '1 помпа · 1 триггер'],
        ['Итого', '—', '—', '41', '21', '50 LLD-триггеров'],
    ]
    add_table(s, 0.62, 1.78, 12.09, [1.52, 2.62, 2.78, 0.55, 0.52, 4.10], rows,
              font_size=7.5, header_size=7.7, row_h=0.335, header_h=0.32,
              first_col_bold=True, cell_margin=0.045,
              aligns=[PP_ALIGN.LEFT, PP_ALIGN.LEFT, PP_ALIGN.LEFT, PP_ALIGN.CENTER, PP_ALIGN.CENTER, PP_ALIGN.LEFT],
              colors={**{(r, 0): '0F172A' for r in range(1, 10)}, **{(r, 1): '1D4ED8' for r in range(1, 10)}, **{(9, c): '0D9488' for c in range(6)}},
              fills={(9, c): 'E6FFFA' for c in range(6)})
    add_card(s, 0.62, 5.50, 12.09, 0.92, fill='F8FAFC', line=C['border'], radius=0.08)
    add_text(s, 0.82, 5.58, 11.7, 0.76,
             'На стенде 8 LLD-правил отработали без ошибок: 50 LLD-триггеров — 43 по дискам, 3 по GPU, 2 по RAM, 1 по CPU-вентилятору и 1 по помпе. '
             'LLD создаёт items по каждому объекту; всего на хосте 314 hwmetrics items (125 шаблонных + 189 обнаруженных), 0 unsupported. '
             'Пустые слоты RAM и невращающиеся корпусные вентиляторы items не создают, но видны в сводных счётчиках.',
             size=8.1, color=C['slate'], line_spacing=1.03)
    d.notes(s, 'LLD-правила State читают готовые карты снимка: storage_map, gpu_map, modules_map и fan_map. '
               'Для дисков три правила: базовое создаёт по 10 items и 6 триггеров на диск, SATA добавляет 5 items и 5 триггеров, '
               'NVMe — 6 items и 4 триггера. GPU даёт 10 items и 3 триггера, модуль RAM — 5 items и 1 триггер, '
               'корпусные вентиляторы — 3 items без триггеров, CPU-вентилятор и помпа — по 1 item и 1 триггеру. '
               'Всего 41 прототип item и 21 прототип триггера. На стенде это 50 LLD-триггеров, все в состоянии OK. '
               'Вместе с шаблонными на хосте 314 hwmetrics items, ни одного unsupported.')
