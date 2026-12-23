# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s43(d):
    s, top = d.content("04 · Проверка", "Стенд 1.0.3: что проверено и с каким результатом",
                       "Полный цикл на MSI MEG Z690 ACE / i7-12700KF / RTX 4080 SUPER / 3×HDD + NVMe: сборка, установка, "
                       "обновление, удаление и проверка через Zabbix API 8.0.")
    kpis = [
        ("314", "items на хосте", "125 шаблонных + 189 LLD", C["blue"]),
        ("312 / 312", "non-master с данными", "0 unsupported · 0 ошибок", C["teal"]),
        ("109", "триггеров HwCollector", "40 общих + 69 LLD · PROBLEM 0", C["red"]),
        ("11 / 11", "LLD-правил без ошибок", "State 8 + Inventory 3", C["violet"]),
        ("13,0 / 11,4 КБ", "State / Inventory JSON", "служба Running · 15m / 12h", C["amber"]),
    ]
    for i, (v, lab, sub, col) in enumerate(kpis):
        x = 0.62 + i * 2.44
        add_card(s, x, 1.74, 2.33, 1.08, fill=C["white"], line=C["border"], radius=0.08)
        add_rect(s, x + 0.02, 1.74, 2.29, 0.06, fill=col, radius=0.5)
        add_text(s, x + 0.12, 1.86, 2.1, 0.34, v, size=18.0, color=col, bold=True, line_spacing=0.9)
        add_text(s, x + 0.12, 2.22, 2.1, 0.19, lab, size=7.8, color=C["navy"], bold=True)
        add_text(s, x + 0.12, 2.43, 2.10, 0.30, sub, size=6.7, color=C["muted"], line_spacing=0.95)
    add_accent_card(s, 0.62, 2.96, 5.70, 2.86, accent=C["blue"], bar="left")
    add_text(s, 0.84, 3.06, 5.2, 0.24, "Zabbix API · хост 10834 (RABST02)", size=10.2, color=C["navy"], bold=True)
    rows = [
        ["Проверка", "Результат"],
        ["hwmetrics items", "314 = 125 шаблонных + 189 LLD"],
        ["non-master items с данными", "312 из 312"],
        ["unsupported / item errors", "0 / 0"],
        ["LLD-правила / с ошибками", "11 / 0"],
        ["Триггеры HwCollector", "109 = 40 + 69 · PROBLEM 0"],
        ["state ≠ 0 / errors триггеров", "0 / 0"],
        ["expandExpression=true", "nodata(...,45m)=1 · now()−last(...)>1800"],
    ]
    add_table(s, 0.84, 3.36, 5.24, [2.12, 3.12], rows, font_size=7.7, header_size=7.8,
              row_h=0.285, header_h=0.28,
              colors={**{(r, 1): "0F766E" for r in range(1, 8)}, **{(r, 0): "475569" for r in range(1, 8)}},
              fills={(1, 1): "ECFDF5", (2, 1): "ECFDF5", (3, 1): "ECFDF5", (5, 1): "ECFDF5", (6, 1): "ECFDF5"},
              cell_margin=0.05)
    add_accent_card(s, 6.50, 2.96, 6.21, 2.86, accent=C["teal"], bar="left")
    add_text(s, 6.72, 3.06, 5.8, 0.24, "Жизненный цикл установки и обновления", size=10.2, color=C["navy"], bold=True)
    rows2 = [
        ["Сценарий", "Результат"],
        ["Обновление 1.0.2 → 1.0.3 `-Quiet -NoPause`", "exit 0 · ~52 с · 15m / 12h · schema 2 · errors 0 · без перезагрузки"],
        ["Повторная установка `-Quiet -NoPause`", "exit 0 · служба Running · одинаковые файлы пропускаются"],
        ["Установка `-StateIntervalMinutes 5 -InventoryIntervalHours 6`", "exit 0 · `Service.*`: 5 мин / 6 ч"],
        ["Удаление `-Uninstall`", "служба и UserParameter удалены · каталог сохранён · агент перезапущен"],
        ["Удаление `-RemoveData` + возврат", "каталог удалён → чистая установка"],
    ]
    add_table(s, 6.72, 3.36, 5.81, [2.45, 3.36], rows2, font_size=7.35, header_size=7.7,
              row_h=0.385, header_h=0.28,
              colors={**{(r, 0): "0F172A" for r in range(1, 6)}, **{(r, 1): "0F766E" for r in range(1, 6)}},
              fills={(1, c): "F0FDFA" for c in range(2)}, cell_margin=0.045)
    add_card(s, 0.62, 5.96, 12.09, 0.88, fill="F8FAFC", line=C["border"], radius=0.08)
    add_text(s, 0.80, 6.04, 11.7, 0.72,
             "**Снимок стенда:** `schema=2`, `version=1.0.3`, `health=ok`, `issues=0`, `collector.errors=[]`, State 18,3 с / 13 000 Б, "
             "Inventory 16,1 с / 11 399 Б; 4 диска 6753 ГБ, `health_min=74 %`, `smart_failed=0`; 7 вентиляторов, вращается 1; "
             "`liquid_present=0`, `status=not_detected`, `confidence=none`. **Целостность поставки:** `dist` = `deploy` = установленные YAML и exe; ссылки в документации валидны.",
             size=7.9, color=C["slate"], line_spacing=1.04)
    d.notes(s, "Это итоги приёмочной проверки на стенде. В Zabbix на хосте RABST02 триста четырнадцать hwmetrics items: сто двадцать пять шаблонных и "
               "сто восемьдесят девять обнаруженных через LLD. Все триста двенадцать non-master item имеют данные, ни одного unsupported или с "
               "ошибкой. Одиннадцать LLD-правил отработали без ошибок, получилось сто девять триггеров HwCollector: сорок общих и "
               "шестьдесят девять LLD. Ни одного PROBLEM и ни одного триггера с ошибкой вычисления. Проверка expandExpression подтвердила "
               "подстановку сорока пяти минут и тысячи восьмисот секунд. Справа — сценарии жизненного цикла установщика; для 1.0.3 на RABST02 "
               "обновление с 1.0.2 заняло около 52 секунд без перезагрузки. Дополнительно сверено, "
               "что YAML и exe в dist, deploy и установленном каталоге идентичны, а ссылки в документации валидны.")
