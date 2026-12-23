# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s26(d):
    s, top = d.content('02 · Метрики', 'Inventory: 48 item — серийники, артикулы, прошивки и хеши',
                       'Inventory — вторая проекция schema 2. Здесь нет сенсоров, но есть всё, что нужно для контроля замены комплектующих.')
    rows = [
        ['Блок', 'Item', 'Что внутри'],
        ['collector и inv', '4', 'collected_at · duration · host · version'],
        ['system', '7', 'hostname · manufacturer · model · serial · uuid · os · os_version'],
        ['motherboard', '8', 'manufacturer · product · part_number · serial · version · chipset · bios_version · bios_date'],
        ['cpu', '10', 'name · manufacturer · part_number · serial · processor_id · socket · cores · threads · base_clock · max_clock'],
        ['memory', '7', 'total · type · speed · voltage · slots_total · slots_used · slots_free'],
        ['hashes', '7', 'config_hash + system · motherboard · cpu · memory · gpu · storage'],
        ['counts', '4', 'components_total · memory_modules · gpus · disks'],
        ['Итого', '47 + master', '48 item в шаблоне Inventory'],
    ]
    add_table(s, 0.62, 1.78, 7.65, [1.55, 1.05, 5.05], rows, font_size=7.8, header_size=7.8,
              row_h=0.50, header_h=0.32, first_col_bold=True, cell_margin=0.05,
              aligns=[PP_ALIGN.LEFT, PP_ALIGN.CENTER, PP_ALIGN.LEFT],
              colors={**{(r, 0): '0F172A' for r in range(1, 9)}, **{(8, c): '0D9488' for c in range(3)}},
              fills={(8, c): 'E6FFFA' for c in range(3)})
    add_card(s, 0.62, 6.02, 7.65, 0.66, fill=C['lightblue'], line='BFDBFE', radius=0.12)
    add_text(s, 0.80, 6.10, 7.28, 0.52,
             'Inventory пишется раз в 12 часов, история 30 дней, тренды 0. Мастер hwmetrics.inventory.get имеет history=0 — сырой JSON в БД не хранится. '
             '18 триггеров change() ловят замену комплектующих, ещё 2 триггера следят за свежестью данных.',
             size=8.0, color=C['blue_dark'], line_spacing=1.02)

    add_accent_card(s, 8.48, 1.78, 4.23, 2.10, accent=C['violet'], bar='top')
    add_text(s, 8.66, 1.90, 3.8, 0.24, '8-символьные SHA256-хеши', size=10.6, color=C['navy'], bold=True)
    add_bullets(s, 8.66, 2.20, 3.88, 1.48, [
        'config_hash, system_hash, motherboard_hash, cpu_hash, memory_hash, gpu_hash, storage_hash.',
        'Хеш меняется при замене узла: это основа триггеров change() и быстрых дашбордов замены.',
    ], size=8.0, space_after=3, line_spacing=0.98, bullet_color=C['violet'])

    add_accent_card(s, 8.48, 4.06, 4.23, 2.62, accent=C['teal'], bar='top')
    add_text(s, 8.66, 4.18, 3.8, 0.24, 'Стенд: что реально собрано', size=10.6, color=C['navy'], bold=True)
    add_text(s, 8.66, 4.50, 3.88, 1.98,
             'system.uuid FE8AA800-…-D8BBC1D080AE · board P/N MS-7D27 · S/N M116211086. '
             'CPU processor_id BFEBFBFF00090672, base_clock 3600 MHz, max_clock null. '
             'memory_modules=2, gpus=1, disks=4, components_total=10. '
             'config_hash=998f4f70e843be64. Отсутствующие поля приходят как null и в Zabbix заменяются пустой строкой.',
             size=7.8, color=C['slate'], line_spacing=1.03)
    d.notes(s, 'Inventory — вторая проекция. В шаблоне 48 item: один master и 47 dependent. '
               'Четыре item служебные: время сбора, длительность, хост и версия коллектора. Семь item описывают систему, восемь — плату, '
               'десять — процессор, семь — память, семь — хеши и четыре — счётчики комплектующих. '
               'Хеши восьмисимвольные, по семь блоков плюс общий хеш конфигурации. На стенде собраны UUID системы, артикул и серийный номер платы, '
               'CPUID, два модуля памяти, одна видеокарта и четыре диска. Отсутствующие поля приходят как null и в Zabbix заменяются пустой строкой.')
