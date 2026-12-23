# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s34(d):
    s, top = d.content("03 · Триггеры Inventory", "Inventory-триггеры: 20 общих и 8 прототипов",
                       "18 триггеров `change()` ловят замену комплектующих, 2 триггера доступности следят за свежестью "
                       "inventory-снимка; LLD-прототипы создают триггеры по каждому модулю RAM, GPU и диску.")
    rows = [
        ["Группа", "Триггеров", "Условие", "Что меняется"],
        ["Доступность", "2", "nodata / возраст", "hwmetrics.inv.collected_at: 26h и 129600 с"],
        ["Система", "2", "change()<>0", "system.serial · system.uuid"],
        ["Плата", "2", "change()<>0", "board.part_number · board.serial"],
        ["CPU", "3", "change()<>0", "part_number · serial · processor_id"],
        ["Хеши", "7", "change()<>0", "config · system · motherboard · cpu · memory · gpu · storage"],
        ["Счётчики", "4", "change()<>0", "components_total · memory_modules · gpus · disks"],
        ["Итого", "20", "18 change + 2 доступность", "0 PROBLEM на стенде"],
    ]
    add_table(s, 0.62, 1.78, 7.55, [1.50, 0.85, 1.58, 3.62], rows, font_size=7.9, header_size=7.9,
              row_h=0.42, header_h=0.32, first_col_bold=True, cell_margin=0.05,
              aligns=[PP_ALIGN.LEFT, PP_ALIGN.CENTER, PP_ALIGN.CENTER, PP_ALIGN.LEFT],
              colors={**{(r, 0): "0F172A" for r in range(1, 9)},
                      **{(r, 2): "7C3AED" for r in range(1, 9)}},
              fills={(8, c): "EDE9FE" for c in range(4)})

    add_accent_card(s, 8.38, 1.78, 4.33, 2.42, accent=C["violet"], bar="top")
    add_text(s, 8.56, 1.90, 3.9, 0.24, "LLD-прототипы Inventory", size=10.4, color=C["navy"], bold=True)
    add_bullets(s, 8.56, 2.20, 3.96, 1.88, [
        "RAM: 2 прототипа на модуль — change() по P/N и S/N.",
        "GPU: 3 прототипа — P/N, S/N, UUID.",
        "Диски: 3 прототипа — P/N, S/N, firmware.",
        "На стенде 19 LLD-триггеров: RAM 4, GPU 3, диски 12.",
    ], size=7.8, space_after=2.5, line_spacing=0.98, bullet_color=C["violet"])

    add_card(s, 8.38, 4.34, 4.33, 1.94, fill="FFFBEB", line="FDE68A", radius=0.08)
    add_text(s, 8.56, 4.46, 3.9, 0.24, "Поведение change()", size=10.2, color="92400E", bold=True)
    add_text(s, 8.56, 4.76, 3.96, 1.40,
             "Триггер срабатывает при изменении значения и сам снимается после следующего опроса (12 ч), если значение "
             "стабильно. При плановой замене подтвердите её в Latest data. В сообщении — прежнее и новое значение.",
             size=7.8, color="78350F", line_spacing=1.0)

    add_card(s, 0.62, 5.42, 7.55, 1.72, fill="F8FAFC", line=C["border"], radius=0.08)
    add_text(s, 0.82, 5.52, 7.1, 0.24, "Зачем это нужно", size=10.2, color=C["navy"], bold=True)
    add_bullets(s, 0.82, 5.82, 7.14, 1.22, [
        "Триггеры замены показывают факт замены комплектующего: серийник, артикул, UUID, прошивка.",
        "Семь хешей дают быстрый сводный сигнал, а 18 триггеров — точную причину по конкретному полю.",
        "На стенде 109 триггеров HwCollector: 40 обычных и 69 LLD; PROBLEM = 0.",
    ], size=8.0, space_after=2.5, line_spacing=0.98, bullet_color=C["amber"])
    d.notes(s, "Inventory-триггеры устроены вокруг change. Два следят за свежестью inventory-снимка: nodata 26 часов и "
               "возраст больше 129600 секунд. Восемнадцать триггеров change проверяют серийники и UUID системы, артикулы и "
               "серийники платы, три поля процессора, семь хешей и четыре счётчика комплектующих. Восемь прототипов LLD "
               "создают на стенде 19 триггеров по модулям памяти, видеокарте и дискам. Всего на хосте 109 триггеров "
               "HwCollector: сорок обычных и шестьдесят девять обнаруженных, ни одного PROBLEM.")
