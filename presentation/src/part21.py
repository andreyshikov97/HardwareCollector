# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s32(d):
    s, top = d.content("03 · Макросы", "Макросы шаблонов: 25 параметров без пересборки",
                       "Пороги и интервалы вынесены в макросы: их можно переопределить на хосте или в копии шаблона, "
                       "не меняя JSONPath и preprocessing.")
    add_accent_card(s, 0.62, 1.78, 6.15, 3.30, accent=C["blue"], bar="top")
    add_text(s, 0.80, 1.90, 4.4, 0.26, "State · 22 макроса", size=11.2, color=C["navy"], bold=True)
    add_chip(s, 5.56, 1.92, 1.02, 0.26, "15m", fill=C["lightblue"], color=C["blue"], size=7.6)
    add_bullets(s, 0.80, 2.22, 5.80, 2.70, [
        "Интервалы: `{$HW.STATE.INTERVAL}` = 15m · `{$HW.STATE.NODATA.PERIOD}` = 45m · `{$HW.STATE.DATA.AGE.MAX}` = 1800.",
        "CPU: `{$HW.CPU.TEMP.MAX}` = 95 · `{$HW.CPU.LOAD.MAX}` = 90.",
        "Память: `{$HW.RAM.TEMP.MAX}` = 65 · `{$HW.RAM.USED.MAX}` = 90.",
        "GPU: `{$HW.GPU.TEMP.MAX}` = 85 · `{$HW.GPU.HOTSPOT.MAX}` = 95 · `{$HW.GPU.VRAM.MAX}` = 95.",
        "Плата: `{$HW.VRM.TEMP.MAX}` = 95 · `{$HW.CHIPSET.TEMP.MAX}` = 80.",
        "Диски: `{$HW.DISK.TEMP.WARN}` = 55 · `CRIT` = 65 · `HEALTH.WARN` = 70 · `CRIT` = 40 · `USED.MAX` = 90.",
        "NVMe, питание, вентиляторы: `{$HW.NVME.WEAR.MAX}` = 90 · `{$HW.NVME.SPARE.MIN}` = 10 · `{$HW.CMOS.MIN}` = 2.8 · "
        "`{$HW.FAN.MIN.RPM}` = 200 · `{$HW.SMART.FAIL.MAX}` = 0.",
    ], size=7.9, space_after=3.0, line_spacing=0.97, bullet_color=C["blue"])

    add_accent_card(s, 7.02, 1.78, 5.69, 3.30, accent=C["teal"], bar="top")
    add_text(s, 7.20, 1.90, 4.4, 0.26, "Inventory · 3 макроса", size=11.2, color=C["navy"], bold=True)
    add_chip(s, 11.30, 1.92, 1.22, 0.26, "12h / 26h", fill=C["lightteal"], color=C["teal"], size=7.4)
    add_bullets(s, 7.20, 2.22, 5.34, 1.40, [
        "`{$HW.INVENTORY.INTERVAL}` = 12h — интервал мастера `hwmetrics.inventory.get`.",
        "`{$HW.INVENTORY.NODATA.PERIOD}` = 26h — порог отсутствия данных с запасом к 12 часам.",
        "`{$HW.INVENTORY.DATA.AGE.MAX}` = 129600 с — максимальный возраст inventory-снимка (36 часов).",
    ], size=7.9, space_after=3.0, line_spacing=0.97, bullet_color=C["teal"])
    add_card(s, 7.20, 3.78, 5.34, 1.12, fill=C["lightblue"], line="BFDBFE", radius=0.08)
    add_text(s, 7.34, 3.88, 5.04, 0.92,
             "Триггеры используют макросы напрямую: смена порога на хосте применяется со следующим опросом. "
             "Для Inventory меняйте `INVENTORY.INTERVAL` вместе с интервалом службы.",
             size=7.9, color=C["blue_dark"], line_spacing=1.0)

    add_card(s, 0.62, 5.28, 12.09, 1.52, fill="F8FAFC", line=C["border"], radius=0.08)
    add_text(s, 0.82, 5.38, 11.6, 0.24, "Как переопределять", size=10.2, color=C["navy"], bold=True)
    add_bullets(s, 0.82, 5.66, 11.6, 1.02, [
        "На хосте: Macros → `{$HW.CPU.TEMP.MAX}` = 85 — переопределение применяется только к этому хосту.",
        "В копии шаблона: меняйте макросы на уровне шаблона, затем привязывайте копию к группе хостов.",
        "Интервалы согласуйте со службой: State 15m / Inventory 12h; макрос и параметр установщика должны совпадать.",
    ], size=8.2, space_after=2.5, line_spacing=0.98, bullet_color=C["teal"])
    d.notes(s, "Макросы — это способ менять пороги и интервалы без пересборки шаблонов. В State 22 макроса: интервалы, "
               "пороги температур CPU, GPU, RAM, VRM и чипсета, пороги загрузок, здоровья и температуры дисков, износ NVMe, "
               "CMOS, минимальные обороты и максимальное число ошибок SMART. В Inventory три макроса: интервал 12 часов, "
               "NODATA 26 часов и максимальный возраст 129600 секунд. Переопределять макросы можно на хосте или в копии "
               "шаблона; для интервалов важно совпадение с параметрами службы.")
