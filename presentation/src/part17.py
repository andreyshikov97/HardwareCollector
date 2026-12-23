# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s27(d):
    s, top = d.content('02 · Метрики', 'Inventory LLD: 3 правила, 36 item и 8 триггер-прототипов',
                       'Inventory-правила создают items по каждому модулю RAM, GPU и диску: серийники, артикулы и прошивки для контроля замены.')
    rows = [
        ['Правило LLD', 'Ключ', 'Источник JSON', 'Item', 'Триг.', 'Стенд'],
        ['Модули RAM', 'hwmetrics.inv.discovery.ram', '$.memory.modules', '10', '2', '2 модуля → 20 items / 4 триггера'],
        ['GPU', 'hwmetrics.inv.discovery.gpus', '$.gpus.gpus', '14', '3', '1 GPU → 14 items / 3 триггера'],
        ['Накопители', 'hwmetrics.inv.discovery.disks', '$.storage.disks', '12', '3', '4 диска → 48 items / 12 триггеров'],
        ['Итого', '—', '—', '36', '8', '82 LLD-item / 19 LLD-триггеров'],
    ]
    add_table(s, 0.62, 1.78, 12.09, [1.70, 3.55, 2.25, 0.62, 0.58, 3.39], rows,
              font_size=8.0, header_size=7.9, row_h=0.44, header_h=0.32,
              first_col_bold=True, cell_margin=0.05,
              aligns=[PP_ALIGN.LEFT, PP_ALIGN.LEFT, PP_ALIGN.LEFT, PP_ALIGN.CENTER, PP_ALIGN.CENTER, PP_ALIGN.LEFT],
              colors={**{(r, 0): '0F172A' for r in range(1, 5)}, **{(r, 1): '1D4ED8' for r in range(1, 5)}, **{(4, c): '0D9488' for c in range(6)}},
              fills={(4, c): 'E6FFFA' for c in range(6)})

    add_accent_card(s, 0.62, 3.92, 6.05, 2.72, accent=C['teal'], bar='top')
    add_text(s, 0.80, 4.04, 5.3, 0.24, 'Что создаётся по каждому объекту', size=10.8, color=C['navy'], bold=True)
    add_bullets(s, 0.80, 4.34, 5.66, 2.12, [
        'RAM: manufacturer, part_number, serial, size, speed, configured_speed, type, form_factor, voltage, bank. Триггеры: change() по part_number и serial.',
        'GPU: name, vendor, partner, pn, pn_source, serial, uuid, pnp_device_id, vram_total, vram_type, driver, driver_windows, driver_date, vbios. Триггеры: P/N, S/N, UUID.',
        'Диски: model, manufacturer, part_number, serial, firmware, capacity, media_type, bus_type, interface, health_status, smart_status, power_on_hours. Триггеры: P/N, S/N, firmware.',
    ], size=7.5, space_after=3, line_spacing=0.98, bullet_color=C['teal'])

    add_accent_card(s, 6.86, 3.92, 5.85, 2.72, accent=C['violet'], bar='top')
    add_text(s, 7.04, 4.04, 5.1, 0.24, 'Макросы LLD Inventory', size=10.8, color=C['navy'], bold=True)
    macros = [
        ('RAM', '{#RAM_ID} · {#RAM_SLOT} · {#RAM_BANK} · {#RAM_TYPE} · {#RAM_MANUFACTURER} · {#RAM_PART} · {#RAM_SERIAL} · {#RAM_SIZE}'),
        ('GPU', '{#GPU_ID} · {#GPU_NAME} · {#GPU_VENDOR} · {#GPU_PARTNER} · {#GPU_PN} · {#GPU_SERIAL} · {#GPU_UUID}'),
        ('Диски', '{#DISK_ID} · {#DISK_INDEX} · {#DISK_MODEL} · {#DISK_MEDIA} · {#DISK_BUS} · {#DISK_CAPACITY} · {#DISK_PART} · {#DISK_SERIAL}'),
    ]
    for i, (lab, txt) in enumerate(macros):
        y = 4.36 + i * 0.62
        add_chip(s, 7.04, y, 0.86, 0.28, lab, fill=C['lightviolet'], color=C['violet'], size=7.4)
        add_text(s, 8.02, y - 0.01, 4.46, 0.58, txt, size=7.4, color=C['slate'], line_spacing=1.0)
    add_text(s, 7.04, 6.32, 5.45, 0.26,
             'LLD создаёт items только по установленным модулям; пустые слоты видны в memory.slots[] и slots_free.',
             size=7.4, color=C['muted'], line_spacing=1.0)
    d.notes(s, 'Inventory-правил три. RAM создаёт по десять items на установленный модуль и два триггера замены: по артикулу и серийному номеру. '
               'GPU создаёт четырнадцать items и три триггера: артикул, серийный номер и UUID. Накопители создают двенадцать items и три триггера: '
               'артикул, серийный номер и прошивка. На стенде два модуля RAM, одна видеокарта и четыре диска, поэтому получилось 82 LLD-item и 19 LLD-триггеров. '
               'LLD создаёт items только по установленным модулям, пустые слоты остаются только в сводных полях.')
