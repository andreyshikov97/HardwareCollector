# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s28(d):
    s, top = d.content("03 · Шаблон Zabbix", "22 макроса: все пороги и интервалы — на уровне шаблона",
                       "Макросы `{$HW.*}` наследуются хостом и переопределяются в Host → Macros без пересборки шаблона.")
    left = [
        ["Макрос", "По умолч.", "Смысл"],
        ["{$HW.COLLECT.INTERVAL}", "1m", "интервал опроса master-item"],
        ["{$HW.NODATA.PERIOD}", "5m", "период отсутствия данных; для 5m → 15m"],
        ["{$HW.DATA.AGE.MAX}", "180", "макс. возраст снимка, с; 5m → 960, 15m → 2760"],
        ["{$HW.CPU.TEMP.MAX}", "95", "CPU package, °C"],
        ["{$HW.CPU.LOAD.MAX}", "90", "средняя загрузка CPU за 5m, %"],
        ["{$HW.RAM.USED.MAX}", "90", "занято RAM, %"],
        ["{$HW.RAM.TEMP.MAX}", "65", "температура DIMM, °C"],
        ["{$HW.GPU.TEMP.MAX}", "85", "температура ядра GPU, °C"],
        ["{$HW.GPU.HOTSPOT.MAX}", "95", "горячая точка GPU, °C"],
        ["{$HW.GPU.VRAM.MAX}", "95", "использование VRAM, %"],
        ["{$HW.VRM.TEMP.MAX}", "95", "VRM MOS, °C"],
    ]
    right = [
        ["Макрос", "По умолч.", "Смысл"],
        ["{$HW.CHIPSET.TEMP.MAX}", "80", "чипсет PCH, °C"],
        ["{$HW.DISK.TEMP.WARN}", "55", "диск: предупреждение, °C"],
        ["{$HW.DISK.TEMP.CRIT}", "65", "диск: критично, °C"],
        ["{$HW.DISK.HEALTH.WARN}", "70", "ресурс диска: предупреждение, %"],
        ["{$HW.DISK.HEALTH.CRIT}", "40", "ресурс диска: критично, %"],
        ["{$HW.DISK.USED.MAX}", "90", "том почти заполнен, %"],
        ["{$HW.NVME.WEAR.MAX}", "90", "NVMe Percentage Used, %"],
        ["{$HW.NVME.SPARE.MIN}", "10", "NVMe Available Spare, %"],
        ["{$HW.CMOS.MIN}", "2.8", "батарейка CMOS, В"],
        ["{$HW.FAN.MIN.RPM}", "200", "мин. обороты вентилятора / помпы"],
        ["{$HW.SMART.FAIL.MAX}", "0", "допустимо дисков с ошибкой SMART"],
    ]
    for x, rows in ((0.62, left), (6.78, right)):
        colors = {}
        for r in range(1, 12):
            colors[(r, 0)] = "1D4ED8"
            colors[(r, 1)] = "B45309" if r <= 3 else "0F766E"
        add_table(s, x, 1.78, 5.93, [2.20, 0.76, 2.97], rows, font_size=7.8, header_size=8.0,
                  row_h=0.315, header_h=0.30, colors=colors,
                  aligns=[PP_ALIGN.LEFT, PP_ALIGN.CENTER, PP_ALIGN.LEFT], cell_margin=0.05)
    cards = [
        ("Переопределение без пересборки", C["blue"],
         "UI: **Data collection → Hosts → хост → Macros → Inherited and host macros**. Меняйте `{$HW.*}` на хосте или в копии шаблона для группы — шаблон пересобирать не нужно."),
        ("Массово для тысяч хостов", C["teal"],
         "Zabbix API: `host.update` / `usermacro.update`, либо копии шаблона под профили 1m / 5m / 15m и привязка групп хостов к нужной копии."),
        ("Три макроса согласуются с задачей", C["amber"],
         "`{$HW.COLLECT.INTERVAL}` = интервал задачи; `{$HW.NODATA.PERIOD}` = 3–5 интервалов; `{$HW.DATA.AGE.MAX}` больше интервала с запасом."),
    ]
    for i, (title, col, text) in enumerate(cards):
        x = 0.62 + i * 4.08
        add_accent_card(s, x, 5.80, 3.93, 1.06, accent=col, bar="left", fill="F8FAFC", line=C["border"])
        add_text(s, x + 0.20, 5.90, 3.58, 0.22, title, size=9.6, color=C["navy"], bold=True)
        add_text(s, x + 0.20, 6.16, 3.58, 0.62, text, size=7.7, color=C["slate"], line_spacing=1.0)
    d.notes(s, "Все пороги и интервалы вынесены в 22 макроса с префиксом HW. Слева — интервалы и пороги для процессора, памяти, "
               "GPU, VRM, справа — чипсет, диски, NVMe, CMOS, вентиляторы и SMART. Важно: макросы наследуются хостом, поэтому "
               "их можно переопределить в свойствах хоста или в копии шаблона для группы, не пересобирая шаблон. Для массового "
               "изменения используйте API. И отдельно про интервалы: интервал опроса master должен совпадать с интервалом задачи, "
               "период отсутствия данных — это три-пять интервалов, а максимальный возраст снимка должен быть больше интервала "
               "с запасом, иначе триггер «снимок устарел» будет гореть постоянно.")
