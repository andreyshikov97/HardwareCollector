# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s15(d):
    s = d.divider("02", "Метрики",
                  "Две проекции schema 2: State — метрики и модели узлов, Inventory — серийники, артикулы, прошивки и хеши",
                  ["Проекции", "Каталог State", "LLD-карты", "SMART и ресурс", "Охлаждение и СЖО", "Инвентарь"])
    d.notes(s, "Второй раздел — данные. Посмотрим, как устроены две проекции, что попадает в State и Inventory, "
               "как работают LLD-карты, как считается остаточный ресурс и как определяется СЖО.")


def s16(d):
    s, top = d.content("02 · Метрики", "Две проекции одного сбора: schema 2",
                       "Коллектор собирает общее ядро, а Profiles.ps1 строит из него два документа. "
                       "В State нет идентификаторов, в Inventory нет сенсоров.")
    add_accent_card(s, 0.62, 1.78, 5.90, 3.34, accent=C["blue"], bar="top")
    add_text(s, 0.80, 1.92, 5.4, 0.28, 'out\\hw_state.json  ·  mode = "State"', size=11.2, color=C["navy"], bold=True)
    add_chip(s, 5.34, 1.94, 1.02, 0.26, "13,0 КБ", fill=C["lightblue"], color=C["blue"], size=7.6)
    add_text(s, 0.80, 2.26, 5.5, 0.22, "ЕСТЬ", size=7.6, color=C["faint"], bold=True)
    add_text(s, 0.80, 2.48, 5.5, 0.92,
             "`system` · `motherboard` · `cpu` · `memory` · `gpus` · `storage` · `cooling` · `temperatures` · "
             "`voltages` · `summary` · `issues`", size=8.4, color=C["slate"], line_spacing=1.05)
    add_text(s, 0.80, 3.44, 5.5, 0.22, "НЕТ", size=7.6, color=C["faint"], bold=True)
    add_text(s, 0.80, 3.66, 5.5, 0.62,
             "серийных номеров, артикулов, прошивок, CPUID/UUID, SMART-атрибутов, хешей и блока `inventory`",
             size=8.4, color=C["slate"], line_spacing=1.05)
    add_card(s, 0.80, 4.34, 5.54, 0.62, fill=C["lightblue"], line="BFDBFE", radius=0.08)
    add_text(s, 0.92, 4.42, 5.3, 0.48,
             "Назначение: частые метрики, пороги, LLD по дискам, GPU, RAM и вентиляторам.", size=8.2,
             color=C["blue_dark"], line_spacing=1.0)

    add_accent_card(s, 6.80, 1.78, 5.90, 3.34, accent=C["teal"], bar="top")
    add_text(s, 6.98, 1.92, 5.4, 0.28, 'out\\hw_inventory.json  ·  mode = "Inventory"', size=11.2, color=C["navy"], bold=True)
    add_chip(s, 11.52, 1.94, 1.02, 0.26, "11,4 КБ", fill=C["lightteal"], color=C["teal"], size=7.6)
    add_text(s, 6.98, 2.26, 5.5, 0.22, "ЕСТЬ", size=7.6, color=C["faint"], bold=True)
    add_text(s, 6.98, 2.48, 5.5, 0.92,
             "`system.serial_number` · `system.uuid` · `cpu.processor_id` · `memory.modules[]` · `gpus[].pn` · "
             "`storage.disks[].serial_number` · `firmware` · `inventory.*_hash`", size=8.4, color=C["slate"], line_spacing=1.05)
    add_text(s, 6.98, 3.44, 5.5, 0.22, "НЕТ", size=7.6, color=C["faint"], bold=True)
    add_text(s, 6.98, 3.66, 5.5, 0.62,
             "загрузки, температур, напряжений, оборотов, мощностей, `summary` и `issues`", size=8.4,
             color=C["slate"], line_spacing=1.05)
    add_card(s, 6.98, 4.34, 5.54, 0.62, fill=C["lightteal"], line="B2F5EA", radius=0.08)
    add_text(s, 7.10, 4.42, 5.3, 0.48,
             "Назначение: идентификаторы и хеши для триггеров замены; история 30 дней, тренды 0.", size=8.2,
             color="0F766E", line_spacing=1.0)

    add_card(s, 0.62, 5.28, 12.09, 0.62, fill="F8FAFC", line=C["border"], radius=0.1)
    add_text(s, 0.82, 5.36, 11.7, 0.46,
             'Оба документа несут `schema: 2` и `collector.mode`; self-check установщика ждёт `"schema":2` и нужный '
             '`"mode"` — так проверяются оба геттера, а не только один.', size=8.8, color=C["slate"], line_spacing=1.02)

    chips = [
        ("8 хешей", "config, system, motherboard, cpu, memory, gpu, storage — по 8 символов SHA256", C["violet"]),
        ("10 комплектующих", "`components_total` = 1+1+1+2+1+4 на стенде", C["teal"]),
        ("0 пересечений", "ни одного S/N в State, ни одного сенсора в Inventory", C["blue"]),
    ]
    for i, (v, lab, col) in enumerate(chips):
        x = 0.62 + i * 4.08
        add_accent_card(s, x, 6.02, 3.93, 0.98, accent=col, bar="left", fill=C["white"])
        add_text(s, x + 0.20, 6.12, 3.5, 0.24, v, size=11.5, color=col, bold=True)
        add_text(s, x + 0.20, 6.40, 3.55, 0.52, lab, size=7.8, color=C["muted"], line_spacing=1.0)
    d.notes(s, "Один сбор даёт общее ядро, из которого строятся две проекции. В State есть системные блоки, сенсоры, "
               "сводка и проблемы, но нет серийников, артикулов, прошивок и хешей. В Inventory наоборот: идентификаторы, "
               "хеши и счётчики комплектующих, но нет сенсоров. Оба документа помечены schema 2 и режимом, и установщик "
               "проверяет оба геттера. Хеши восьмисимвольные, по семь блоков плюс общий хеш конфигурации.")
