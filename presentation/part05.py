# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s13(d):
    s = d.divider("02", "Метрики",
                  "Единый JSON-снимок, 71 item и LLD-обнаружение: что именно HwCollector знает о каждом ПК",
                  ["Структура снимка", "Каталог item", "LLD-карты", "SMART и ресурс", "Охлаждение и СЖО"])
    d.notes(s, "Второй раздел — метрики. Посмотрим, из чего состоит JSON-снимок, какие 71 item есть в шаблоне, "
               "как работают LLD-карты, как считается остаточный ресурс дисков и как определяется СЖО.")


def s14(d):
    s, top = d.content("02 · Метрики", "Снимок JSON: единый документ schema=1",
                       "Все данные — в одном документе ~27 КБ: числа числами, недоступные значения null, "
                       "ошибки этапов не ломают остальные блоки.")
    rows = [
        ["Блок", "Что внутри", "Пример полей"],
        ["`collector`", "имя, версия, режим, хост, длительность, ошибки этапов", "version · duration_ms · errors[]"],
        ["`system`", "ОС, модель, серийный номер, UUID", "os_name · model · serial_number"],
        ["`cpu`", "модель, ядра/потоки, загрузка, температура, мощность, частота", "load_pct · temperature_c · power_w"],
        ["`motherboard`", "плата, BIOS, чипсет, артикул, серийный номер", "product · chipset · bios_version"],
        ["`memory`", "объём, слоты, модули, тип, частота", "total_gb · used_pct · modules_map"],
        ["`gpus`", "количество, массив GPU, gpu_map для LLD", "count · gpus[] · gpu_map"],
        ["`storage`", "диски, storage_map, сводка SMART", "health.percent · smart.source"],
        ["`cooling`", "вентиляторы, помпа, СЖО, fan_map", "cpu_fan_rpm · liquid_present"],
        ["`temperatures` / `voltages`", "температуры по узлам, линии питания", "vrm_c · cpu_core_v · rail_12v_v"],
        ["`summary` / `issues`", "агрегаты, health_status, найденные проблемы", "health_status · issues_critical"],
    ]
    add_table(s, 0.62, 1.80, 7.46, [1.62, 3.15, 2.69], rows, font_size=8.4, header_size=8.8,
              row_h=0.355, header_h=0.32, first_col_bold=True)
    add_card(s, 0.62, 5.88, 7.46, 0.80, fill=C["lightblue"], line="BFDBFE", radius=0.08)
    add_text(s, 0.80, 5.98, 7.1, 0.62,
             "В Zabbix текстовые `null` заменяются пустой строкой (`STR_REPLACE`), счётчики SMART при отсутствии "
             "публикуются как `0` (`CUSTOM_VALUE=0`) — dependent items не становятся unsupported.",
             size=8.9, color=C["blue_dark"], line_spacing=1.04)
    code = [
        ("{", "94A3B8"),
        ('  "schema": 1,', "E2E8F0"),
        ('  "collector": {', "E2E8F0"),
        ('    "version": "1.0.1", "mode": "File",', "E2E8F0"),
        ('    "duration_ms": 20397, "errors": []', "E2E8F0"),
        ("  },", "E2E8F0"),
        ('  "collected_at": "2026-12-17T08:49:29+03:00",', "E2E8F0"),
        ('  "cpu": { "name": "i7-12700KF",', "E2E8F0"),
        ('           "load_pct": 8.88, "temperature_c": 45 },', "E2E8F0"),
        ('  "storage": { "disks_total": 4,', "E2E8F0"),
        ('               "health_min_pct": 74 },', "E2E8F0"),
        ('  "summary": { "health_status": "ok" }', "E2E8F0"),
        ("}", "94A3B8"),
    ]
    add_code(s, 8.28, 1.80, 4.43, 3.88, code, size=8.4, title="hw_metrics.json  ·  фрагмент", padding=0.14)
    chips = ["schema=1", "UTF-8 без BOM", "атомарная запись", "~27 КБ · лимит 64 КБ"]
    for i, t in enumerate(chips):
        x = 8.28 + (i % 2) * 2.23
        y = 5.86 + (i // 2) * 0.42
        add_chip(s, x, y, 2.14, 0.33, t, fill=C["light"], color=C["slate"], size=8.2)
    d.notes(s, "Каждый снимок — один JSON-документ schema=1. В нем есть блоки collector, system, cpu, motherboard, memory, "
               "gpus, storage, cooling, temperatures, voltages, summary и issues. Числа передаются числами, недоступные "
               "значения — null. Важное свойство: ошибка на одном этапе не ломает остальные блоки, она попадает в "
               "collector.errors и issues. Для Zabbix это удобно: master получает один компактный JSON, а dependent items "
               "просто читают нужные поля через JSONPath.")


def s15(d):
    s, top = d.content("02 · Метрики", "Каталог метрик: 71 item по компонентам",
                       "77% состава — числовые и статусные метрики; 39 из них хранят историю и тренды, а мастер-элемент не пишется в БД.")
    add_image(s, os.path.join(ASSETS, "chart_items_donut.png"), 0.52, 1.70, w=7.35)
    add_card(s, 0.62, 6.02, 7.30, 0.62, fill=C["lightblue"], line="BFDBFE", radius=0.08)
    add_text(s, 0.80, 6.13, 6.95, 0.4,
             "71 = 1 master + 70 dependent items; на стенде после LLD — 176 items (71 шаблонный + 105 обнаруженных).",
             size=9.4, color=C["blue_dark"], line_spacing=1.0)

    add_card(s, 8.15, 1.76, 4.56, 1.42, fill=C["white"], line=C["border"], radius=0.08)
    add_text(s, 8.32, 1.86, 4.2, 0.26, "Типы значений", size=11.5, color=C["navy"], bold=True)
    types = [("FLOAT", "27", C["blue"]), ("UNSIGNED", "23", C["teal"]), ("CHAR", "17", C["violet"]), ("TEXT", "4", C["amber"])]
    for i, (name, cnt, col) in enumerate(types):
        x = 8.32 + (i % 2) * 2.17
        y = 2.20 + (i // 2) * 0.42
        add_chip(s, x, y, 2.05, 0.33, f"{name}  —  {cnt}", fill=C["light"], color=col, size=8.8)

    add_card(s, 8.15, 3.30, 4.56, 1.55, fill=C["white"], line=C["border"], radius=0.08)
    add_text(s, 8.32, 3.40, 4.2, 0.26, "История / тренды", size=11.5, color=C["navy"], bold=True)
    add_bullets(s, 8.32, 3.72, 4.22, 1.05, [
        "**7d / 7d** — 39 числовых items",
        "**7d / 0** — 11 инвентарных items",
        "**1d / 0** — 20 текстовых и статусов",
        "**0 / 0** — master `hwmetrics.get` (не пишется в БД)",
    ], size=8.8, space_after=2.5, line_spacing=0.95)

    add_card(s, 8.15, 4.97, 4.56, 1.71, fill=C["white"], line=C["border"], radius=0.08)
    add_text(s, 8.32, 5.07, 4.2, 0.26, "Теги component", size=11.5, color=C["navy"], bold=True)
    tags = [("collector", 1.02, 8.32, 5.42), ("system", 0.90, 9.42, 5.42), ("motherboard", 1.32, 10.40, 5.42),
            ("cpu", 0.66, 11.80, 5.42), ("memory", 0.96, 8.32, 5.80), ("gpu", 0.66, 9.36, 5.80),
            ("storage", 0.94, 10.10, 5.80), ("cooling", 0.94, 11.12, 5.80)]
    for t, w, x, y in tags:
        add_chip(s, x, y, w, 0.31, t, fill=C["lightblue"], color=C["blue_dark"], size=8.2)
    add_text(s, 8.32, 6.20, 4.22, 0.4, "Позволяют строить дашборды и действия по компонентам, не перечисляя ключи.",
             size=8.2, color=C["muted"], line_spacing=1.0)
    d.notes(s, "В шаблоне 71 item: один master и 70 dependent. Больше всего items у CPU — 13, затем накопители — 9, "
               "плата и память — по 8. По типам значений: 27 FLOAT, 23 UNSIGNED, 17 CHAR и 4 TEXT. История настроена "
               "так: 39 числовых items хранят историю и тренды 7 дней, 11 инвентарных — только историю 7 дней, 20 текстовых "
               "и статусных — 1 день, а master не пишется в базу вообще. Теги component позволяют строить дашборды по "
               "компонентам без перечисления ключей.")
