# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s31(d):
    s, top = d.content("03 · Триггеры", "LLD-триггеры: 21 прототип → 50 триггеров на стенде",
                       "Прототип описывает правило один раз, а Zabbix инстанцирует его для каждого обнаруженного диска, GPU, "
                       "модуля RAM, вентилятора CPU и помпы.")
    rows = [
        ["Правило LLD", "Прототипов", "Объектов на стенде", "Триггеров"],
        ["Обнаружение дисков", "6", "4 диска", "24"],
        ["SATA-диски (SMART)", "5", "3 диска", "15"],
        ["NVMe-диски (SMART)", "4", "1 диск", "4"],
        ["Обнаружение GPU", "3", "1 GPU", "3"],
        ["Обнаружение модулей RAM", "1", "2 модуля", "2"],
        ["Обнаружение вентиляторов", "0", "7 вентиляторов", "0"],
        ["Обнаружение вентилятора CPU", "1", "1 вентилятор", "1"],
        ["Обнаружение помпы", "1", "1 помпа", "1"],
        ["Итого", "21", "—", "50"],
    ]
    colors = {}
    for r in range(1, 10):
        colors[(r, 0)] = "0F172A"
        colors[(r, 1)] = "1D4ED8"
        colors[(r, 2)] = "475569"
        colors[(r, 3)] = "0D9488"
    add_table(s, 0.62, 1.78, 6.90, [2.72, 1.05, 1.98, 1.15], rows, font_size=8.6, header_size=8.2,
              row_h=0.335, header_h=0.32, colors=colors, first_col_bold=True,
              aligns=[PP_ALIGN.LEFT, PP_ALIGN.CENTER, PP_ALIGN.CENTER, PP_ALIGN.CENTER],
              fills={(9, c): "EAF2FF" for c in range(4)})

    add_code(s, 0.62, 5.34, 6.90, 1.50, [
        ("Прототип:  Диск [{#DISK_MODEL}]: низкий ресурс", "FDE68A"),
        ("Условие:   last(hwmetrics.disk.health[{#DISK_ID}]) < {$HW.DISK.HEALTH.WARN}", "E2E8F0"),
        ("Объекты:   ST4000VX000, TOSHIBA DT01ACA200, MB1000GCWCV, KINGSTON...", "7DD3FC"),
        ("На стенде: 43 дисковых + 3 GPU + 2 RAM + 1 CPU fan + 1 помпа = 50", "86EFAC"),
    ], size=8.0, title="ПРИМЕР: ОДИН ПРОТОТИП → ЧЕТЫРЕ ТРИГГЕРА ПО ДИСКАМ", padding=0.12)

    add_card(s, 7.70, 1.78, 5.01, 5.06, fill="F8FAFC", line=C["border"], radius=0.06)
    add_text(s, 7.88, 1.90, 3.2, 0.24, "21 прототип по Severity", size=10.8, color=C["navy"], bold=True)
    add_chip(s, 11.72, 1.90, 0.80, 0.25, "всего 21", fill=C["light"], color=C["slate"], size=7.2)
    dist = [("WARNING", 8, "A16207", "FEF9C3"), ("HIGH", 9, "C2410C", "FFEDD5"),
            ("AVERAGE", 3, "B45309", "FEF3C7"), ("DISASTER", 1, "B91C1C", "FEE2E2")]
    for i, (sev, cnt, col, bg) in enumerate(dist):
        y = 2.26 + i * 0.40
        add_chip(s, 7.88, y, 0.95, 0.27, sev, fill=bg, color=col, size=6.8)
        add_rect(s, 8.94, y + 0.07, 1.55, 0.13, fill="E2E8F0", radius=0.5)
        add_rect(s, 8.94, y + 0.07, max(0.12, 1.55 * cnt / 9.0), 0.13, fill=col, radius=0.5)
        add_text(s, 10.58, y, 0.30, 0.24, str(cnt), size=9.2, color=col, bold=True, align=PP_ALIGN.RIGHT)
    add_rect(s, 7.88, 3.96, 4.64, 0.012, fill=C["border"])
    add_text(s, 7.88, 4.06, 4.64, 0.22, "Что важно", size=10.0, color=C["navy"], bold=True)
    add_bullets(s, 7.88, 4.36, 4.66, 2.32, [
        "Прототипы наследуют LLD-макросы `{#DISK_ID}`, `{#GPU_NAME}`, `{#RAM_SLOT}`, `{#FAN_NAME}` и пороги `{$HW.*}` — пороги можно менять на хосте.",
        "Имена, описания и opdata прототипов — на русском; реальные имена триггеров подставляют модель диска, GPU или слот RAM.",
        "На стенде 50 LLD-триггеров: 43 по дискам, 3 по GPU, 2 по RAM, 1 по CPU-вентилятору, 1 по помпе — все в состоянии OK, ошибок вычисления нет.",
        "При пересборке шаблона обнаруженные items и триггеры пересоздаются при следующем запуске LLD.",
    ], size=7.9, space_after=4, line_spacing=0.99, bullet_color=C["violet"])
    d.notes(s, "LLD-триггеры устроены через прототипы. В таблице видно, как 21 прототип превращается в 50 триггеров на стенде: "
               "шесть базовых дисковых прототипов на четыре диска дают 24 триггера, пять SATA на три диска — 15, четыре NVMe на один "
               "диск — четыре. GPU даёт три, RAM — два, CPU-вентилятор и помпа — по одному. Для корпусных вентиляторов прототипов "
               "триггеров нет. Справа распределение прототипов по приоритетам: восемь WARNING, девять HIGH, три AVERAGE и один "
               "DISASTER. Все имена на русском, макросы подставляют реальные модели и слоты. После пересборки шаблона обнаруженные "
               "сущности пересоздаются автоматически.")
