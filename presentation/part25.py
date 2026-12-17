# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s38(d):
    s, top = d.content("04 · Проверка", "Стенд 1.0.1: что проверено и с каким результатом",
                       "Полный цикл на MSI MEG Z690 ACE / i7-12700KF / RTX 4080 SUPER / 3×HDD + NVMe: сборка, установка, "
                       "обновление, удаление и проверка через Zabbix API 8.0.")
    kpis = [
        ("176", "items на хосте", "71 шаблонный + 105 LLD", C["blue"]),
        ("175 / 175", "non-master с данными", "0 unsupported · 0 ошибок", C["teal"]),
        ("69", "триггеров HwCollector", "19 общих + 50 LLD · PROBLEM 0", C["red"]),
        ("8 / 8", "LLD-правил без ошибок", "105 items · 50 триггеров", C["violet"]),
        ("27–28 с", "тихая установка", "обновление 27,4 с · удаление 5,6 с", C["amber"]),
    ]
    for i, (v, lab, sub, col) in enumerate(kpis):
        x = 0.62 + i * 2.44
        add_card(s, x, 1.74, 2.33, 1.08, fill=C["white"], line=C["border"], radius=0.08)
        add_rect(s, x + 0.02, 1.74, 2.29, 0.06, fill=col, radius=0.5)
        add_text(s, x + 0.12, 1.86, 2.1, 0.34, v, size=19.5, color=col, bold=True, line_spacing=0.9)
        add_text(s, x + 0.12, 2.22, 2.1, 0.19, lab, size=8.1, color=C["navy"], bold=True)
        add_text(s, x + 0.12, 2.43, 2.10, 0.30, sub, size=6.8, color=C["muted"], line_spacing=0.95)

    # API table
    add_accent_card(s, 0.62, 2.96, 5.70, 2.86, accent=C["blue"], bar="left")
    add_text(s, 0.84, 3.06, 5.2, 0.24, "Zabbix API · хост 10834 (RABST02)", size=10.2, color=C["navy"], bold=True)
    rows = [
        ["Проверка", "Результат"],
        ["hwmetrics items", "176 = 71 шаблонный + 105 LLD"],
        ["non-master items с данными", "175 из 175"],
        ["unsupported / item errors", "0 / 0"],
        ["LLD-правила / с ошибками", "8 / 0"],
        ["Триггеры HwCollector", "69 = 19 + 50 · PROBLEM 0"],
        ["state ≠ 0 / errors триггеров", "0 / 0"],
        ["expandExpression=true", "nodata(...,5m)=1 · now()−last(...)>180"],
    ]
    add_table(s, 0.84, 3.36, 5.24, [2.12, 3.12], rows, font_size=7.7, header_size=7.8,
              row_h=0.285, header_h=0.28,
              colors={**{(r, 1): "0F766E" for r in range(1, 8)}, **{(r, 0): "475569" for r in range(1, 8)}},
              fills={(1, 1): "ECFDF5", (2, 1): "ECFDF5", (3, 1): "ECFDF5", (5, 1): "ECFDF5", (6, 1): "ECFDF5"},
              cell_margin=0.05)

    # lifecycle table
    add_accent_card(s, 6.50, 2.96, 6.21, 2.86, accent=C["teal"], bar="left")
    add_text(s, 6.72, 3.06, 5.8, 0.24, "Жизненный цикл установки и обновления", size=10.2, color=C["navy"], bold=True)
    rows2 = [
        ["Сценарий", "Результат", "Время"],
        ["Чистая установка `-Quiet -NoPause`", "exit 0 · PT1M · cache 300 · errors 0 · temp очищен", "27,1 с"],
        ["Установка `-IntervalMinutes 5`", "exit 0 · PT5M · cache 600", "28,5 с"],
        ["Обновление без `-IntervalMinutes`", "exit 0 · PT1M · cache 300 — интервал сброшен", "27,4 с"],
        ["Удаление `-Uninstall`", "задача и UserParameter удалены · каталог сохранён · агент Running", "5,6 с"],
        ["Удаление `-RemoveData` + возврат", "каталог удалён → чистая установка 28,1 с", "—"],
    ]
    add_table(s, 6.72, 3.36, 5.81, [2.12, 2.98, 0.71], rows2, font_size=7.35, header_size=7.7,
              row_h=0.385, header_h=0.28,
              colors={**{(r, 0): "0F172A" for r in range(1, 6)}, (3, 1): "B45309"},
              fills={(3, 1): "FFFBEB", (3, 2): "FFFBEB"}, cell_margin=0.045)

    add_card(s, 0.62, 5.96, 12.09, 0.88, fill="F8FAFC", line=C["border"], radius=0.08)
    add_text(s, 0.80, 6.04, 11.7, 0.72,
             "**Снимок стенда:** `schema=1`, `version=1.0.1`, `health=ok`, `issues=0`, `collector.errors=[]`, сборка 15,2 с, ~27 КБ; "
             "4 диска 6753 ГБ, `health_min=74 %`, `smart_failed=0`; 7 вентиляторов, вращается 1; `smartctl` отсутствует — работают "
             "`ata-wmi` и `lhm-nvme`. **Целостность поставки:** `dist` = `deploy` = установленные YAML и exe; ссылки в документации валидны.",
             size=7.9, color=C["slate"], line_spacing=1.04)
    d.notes(s, "Это итоги приёмочной проверки на стенде. В Zabbix на хосте RABST02 176 hwmetrics items: 71 шаблонный и 105 "
               "обнаруженных через LLD. Все 175 non-master items имеют данные, ни одного unsupported или с ошибкой. Восемь "
               "LLD-правил отработали без ошибок, получилось 69 триггеров HwCollector: 19 общих и 50 LLD. Ни одного PROBLEM, "
               "ни одного триггера с ошибкой вычисления. Проверка expandExpression подтвердила подстановку пяти минут и 180 секунд. "
               "Справа — прогнанные сценарии установки: чистая установка 27,1 секунды, установка с интервалом пять минут 28,5, "
               "обновление без параметра 27,4 секунды и сброс интервала на одну минуту, удаление без данных 5,6 секунды, удаление "
               "с данными и повторная установка 28,1. Дополнительно сверено, что YAML и exe в dist, deploy и установленном каталоге "
               "идентичны, а ссылки в документации валидны.")
