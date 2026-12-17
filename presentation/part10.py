# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s21(d):
    s, top = d.content("02 · Метрики", "LLD: GPU, память, вентиляторы и помпа",
                       "Ещё 5 правил, 25 прототипов item и 6 прототипов триггеров. На стенде они дали "
                       "44 LLD-item и 7 триггеров.")
    rows = [
        ["Правило LLD", "Ключ", "Фильтр", "Items", "Триггеры", "Стенд: items / триггеры"],
        ["Обнаружение GPU", "hwmetrics.discovery.gpus", "—", "14", "3", "14 / 3"],
        ["Обнаружение модулей RAM", "hwmetrics.discovery.ram", "— · только установленные", "7", "1", "14 / 2"],
        ["Обнаружение вентиляторов", "hwmetrics.discovery.fans", "—", "2", "0", "14 / 0"],
        ["Обнаружение вентилятора CPU", "hwmetrics.discovery.cpu_fan", "{#FAN_TYPE} MATCHES_REGEX cpu", "1", "1", "1 / 1"],
        ["Обнаружение помпы", "hwmetrics.discovery.pump", "{#FAN_TYPE} MATCHES_REGEX pump", "1", "1", "1 / 1"],
    ]
    add_table(s, 0.62, 1.78, 12.09, [2.55, 3.15, 3.02, 0.72, 1.00, 1.65], rows,
              font_size=8.3, header_size=8.2, row_h=0.38, header_h=0.32,
              aligns=[PP_ALIGN.LEFT, PP_ALIGN.LEFT, PP_ALIGN.LEFT, PP_ALIGN.CENTER, PP_ALIGN.CENTER, PP_ALIGN.CENTER],
              colors={**{(r, 0): "0F172A" for r in range(1, 6)}, **{(r, 1): "1D4ED8" for r in range(1, 6)}},
              first_col_bold=True)

    cards = [
        ("GPU", "14 item · 3 триггера", C["pink"], "FCE7F3", [
            ("Прототипы item", "`load` · `temperature` · `hotspot` · `memory_temperature` · `vram_total` · "
                               "`vram_used_pct` · `fan_pct` · `fan_rpm` · `power` · `vram_type` · `pn` · `serial` · `driver` · `vbios`"),
            ("Триггеры", "высокая температура · WARNING; критическая температура горячей точки · HIGH; высокое использование VRAM · WARNING"),
            ("Стенд и макросы", "1 карта → 14 items и 3 триггера. `{#GPU_ID}`, `{#GPU_NAME}`, `{#GPU_VENDOR}`, `{#GPU_PARTNER}`, `{#GPU_PN}`."),
        ]),
        ("Модули RAM", "7 item · 1 триггер", C["violet"], "EDE9FE", [
            ("Прототипы item", "`size` · `temperature` · `speed` · `type` · `manufacturer` · `part_number` · `serial`"),
            ("Триггер", "RAM [{#RAM_SLOT}]: высокая температура · WARNING (порог `{$HW.RAM.TEMP.MAX}` = 65 °C)"),
            ("Стенд и макросы", "2 установленных модуля → 14 items и 2 триггера; пустые слоты items не создают. "
                                "`{#RAM_ID}`, `{#RAM_SLOT}`, `{#RAM_PART}`, `{#RAM_SERIAL}`, `{#RAM_MANUFACTURER}`."),
        ]),
        ("Вентиляторы", "2 item · 0 триггеров", C["cyan"], "CFFAFE", [
            ("Прототипы item", "`hwmetrics.fan.rpm[{#FAN_ID}]` и `hwmetrics.fan.control[{#FAN_ID}]` — обороты и ШИМ/управление, %"),
            ("Триггеры", "на корпусные вентиляторы прототипов триггеров нет — вентиляторы могут штатно стоять на 0 rpm"),
            ("Стенд и макросы", "7 вентиляторов → 14 items и 0 триггеров; вращается 1, `System Fan #2` помечен как implausible. "
                                "`{#FAN_ID}`, `{#FAN_NAME}`, `{#FAN_TYPE}`."),
        ]),
        ("CPU-вентилятор и помпа", "2 item · 2 триггера", C["amber"], "FEF3C7", [
            ("CPU fan", "фильтр `cpu`, 1 item + 1 триггер «вентилятор не вращается» · HIGH (`{$HW.FAN.MIN.RPM}` = 200)"),
            ("Помпа", "фильтр `pump`, 1 item + 1 триггер «помпа не работает» · HIGH; условие требует `liquid_present=1`"),
            ("Стенд", "CPU Fan 888 rpm → OK; Pump Fan 0 rpm → OK, так как `liquid_cooling_present=false`. "
                      "Ключи: `hwmetrics.fan.cpu.rpm[cpu_fan]`, `hwmetrics.fan.pump.rpm[pump_fan]`."),
        ]),
    ]
    for i, (title, cnt, col, bg, blocks) in enumerate(cards):
        x = 0.62 + i * 3.053
        add_accent_card(s, x, 4.16, 2.93, 2.72, accent=col, bar="top")
        add_text(s, x + 0.14, 4.30, 2.65, 0.24, title, size=11.0, color=C["navy"], bold=True)
        add_text(s, x + 0.14, 4.56, 2.65, 0.20, cnt, size=8.0, color=col, bold=True)
        add_rect(s, x + 0.14, 4.80, 2.65, 0.012, fill=C["border"])
        y = 4.88
        for label, text in blocks:
            add_text(s, x + 0.14, y, 2.66, 0.16, label.upper(), size=6.6, color=C["faint"], bold=True)
            n = max(1, int(len(text) / 55) + 1)
            h = 0.155 * n + 0.06
            add_text(s, x + 0.14, y + 0.15, 2.66, h, text, size=7.6, color=C["slate"], line_spacing=0.98)
            y += 0.15 + h + 0.08
    d.notes(s, "Пять оставшихся правил отвечают за GPU, память и охлаждение. GPU: 14 item, включая загрузку, температуры, VRAM, "
               "вентилятор, мощность, драйвер, VBIOS; три триггера — температура ядра, горячая точка и использование VRAM. "
               "Память: семь item на каждый установленный модуль — размер, температура, частота, тип, производитель, артикул "
               "и серийный номер; один триггер на температуру. На стенде два модуля, поэтому 14 items и два триггера. "
               "Вентиляторы: два item на вентилятор — обороты и управление; триггеров нет, потому что корпусные вентиляторы "
               "могут штатно не вращаться. Отдельные правила с фильтрами cpu и pump создают по одному item и триггеру для "
               "CPU-вентилятора и помпы. На стенде CPU-вентилятор крутится на 888 оборотах, помпа стоит, но СЖО не обнаружена, "
               "поэтому оба триггера в норме.")
