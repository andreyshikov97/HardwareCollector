# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s36(d):
    s, top = d.content("03 · Шаблоны", "Экспорт и импорт: in-place по стабильным UUID",
                       "Оба шаблона экспортируются через configuration.export и импортируются через configuration.import; "
                       "обновление in-place сохраняет templateid и привязки хостов.")
    add_accent_card(s, 0.62, 1.78, 6.05, 2.30, accent=C["blue"], bar="top")
    add_text(s, 0.80, 1.90, 4.8, 0.26, "Экспорт", size=11.2, color=C["navy"], bold=True)
    add_bullets(s, 0.80, 2.22, 5.66, 1.72, [
        "`zabbix_template_hwcollector_state.yaml` — State: 77 item, 20 триггеров, 8 LLD, 22 макроса.",
        "`zabbix_template_hwcollector_inventory.yaml` — Inventory: 48 item, 20 триггеров, 3 LLD, 3 макроса.",
        "Шесть YAML: 8.0 и копии `*_7.4.yaml`, `*_7.0.yaml` (отличаются только строкой версии); сверяйте SHA256 перед импортом.",
    ], size=8.2, space_after=4, line_spacing=0.98, bullet_color=C["blue"])
    add_accent_card(s, 6.86, 1.78, 5.85, 2.30, accent=C["teal"], bar="top")
    add_text(s, 7.04, 1.90, 4.8, 0.26, "Импорт in-place", size=11.2, color=C["navy"], bold=True)
    add_bullets(s, 7.04, 2.22, 5.46, 1.72, [
        "`configuration.import` с `rules` и `force`; `updateExisting` без удаления и без пересоздания шаблона.",
        "UUID State `8ed0127e8c234617896211295f0da253`, Inventory `78863074df1e4c0bb5bc3f521b907fd0`.",
        "После импорта проверьте: 125 item, 40 триггеров, 11 LLD, 77 item-прототипов, 29 trigger-прототипов, 25 макросов.",
    ], size=8.0, space_after=4, line_spacing=0.98, bullet_color=C["teal"])
    add_card(s, 0.62, 4.28, 12.09, 1.18, fill="FFFBEB", line="FDE68A", radius=0.08)
    add_text(s, 0.82, 4.38, 11.7, 0.24, "Не делайте полный реимпорт с удалением", size=10.4, color="92400E", bold=True)
    add_bullets(s, 0.82, 4.68, 11.5, 0.68, [
        "Удаление шаблона и повторный импорт меняет templateid, ломает привязку хостов и discovered items.",
        "При обновлении с 1.0.1 отвяжите старый `HwCollector Hardware Metrics` и привяжите два новых шаблона после импорта.",
        "`build_template.ps1 -InPlace` сам удаляет дубликаты триггеров и прототипов (UUID модели сохраняется); "
        "для копий 7.4 и 7.0 меняется только строка версии в заголовке YAML.",
    ], size=8.4, space_after=2.5, line_spacing=0.98, bullet_color=C["amber"])
    add_code(s, 0.62, 5.72, 12.09, 1.14, [
        ("configuration.export  →  zabbix_template_hwcollector_state.yaml", "7DD3FC"),
        ("configuration.export  →  zabbix_template_hwcollector_inventory.yaml", "7DD3FC"),
        ("configuration.import  { updateExisting: true, force: true }", "86EFAC"),
        ("проверка: hwmetrics.state.get  ·  hwmetrics.inventory.get", "E2E8F0"),
    ], size=8.2, title="API 8.0: ЭКСПОРТ, ИМПОРТ И ПРОВЕРКА", padding=0.13)
    d.notes(s, "Оба шаблона обновляются in-place по стабильным UUID. Экспорт делается через configuration.export и хранится в git, "
               "как два YAML-файла. Импорт — через configuration.import с updateExisting, без удаления существующего шаблона. "
               "Так сохраняются templateid и привязки хостов. После импорта сверяем количество элементов: сто двадцать пять item, "
               "сорок обычных триггеров, одиннадцать LLD-правил, семьдесят семь прототипов item, двадцать девять прототипов "
               "триггеров, и для 1.1 очистка дублей выполняется автоматически в режиме in-place: Zabbix при изменении выражения "
               "создаёт триггер заново, а скрипт оставляет один с UUID из модели. Если удалить "
               "шаблон и импортировать заново, templateid изменится, и хосты придётся привязывать повторно. При миграции с 1.0.1 "
               "старый шаблон нужно отвязать.")
