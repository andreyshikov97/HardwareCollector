# -*- coding: utf-8 -*-
from deck_lib import *
from deck_lib import set_alpha, set_line_alpha
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR
from pptx.enum.shapes import MSO_SHAPE


def s46(d):
    s = d._new(bg=C["navy"])
    c1 = s.shapes.add_shape(MSO_SHAPE.OVAL, Inches(10.1), Inches(-1.8), Inches(5.6), Inches(5.6))
    c1.fill.solid(); c1.fill.fore_color.rgb = rgb("2563EB"); c1.line.fill.background()
    c1.shadow.inherit = False; set_alpha(c1, 16)
    c2 = s.shapes.add_shape(MSO_SHAPE.OVAL, Inches(-1.5), Inches(5.6), Inches(3.8), Inches(3.8))
    c2.fill.solid(); c2.fill.fore_color.rgb = rgb("0D9488"); c2.line.fill.background()
    c2.shadow.inherit = False; set_alpha(c2, 15)
    ring = s.shapes.add_shape(MSO_SHAPE.OVAL, Inches(8.95), Inches(4.95), Inches(1.55), Inches(1.55))
    ring.fill.background(); ring.line.color.rgb = rgb("38BDF8"); ring.line.width = Pt(1.25)
    ring.shadow.inherit = False; set_line_alpha(ring, 40)

    add_chip(s, 0.66, 0.52, 2.55, 0.31, "ИТОГИ  ·  HWCOLLECTOR 1.0.3", fill="142B4D", color="7DD3FC", size=8.6)
    add_text(s, 0.62, 0.95, 10.5, 0.65, "Готово к пилоту на парке", size=35, color="FFFFFF", bold=True,
             line_spacing=0.95)
    add_text(s, 0.66, 1.64, 11.7, 0.62,
             "Два независимых JSON, два шаблона Zabbix (125 items, на стенде — 314) и 109 триггеров HwCollector; установка и обслуживание — одним exe.",
             size=12.0, color="A8B8CC", line_spacing=1.08)

    kpis = [
        ("125 → 314", "item: шаблоны → стенд", "2 шаблона · 11 LLD · 77 + 29 прототипов", "38BDF8"),
        ("40 + 69", "триггеров: общие + LLD", "109 HwCollector · PROBLEM 0", "F87171"),
        ("1 exe", "установка и обслуживание", "~52 с · тихо · 6,49 МБ", "34D399"),
        ("5m / 15m", "профили для тысяч ПК", "1m — стенды и критичные", "FBBF24"),
    ]
    for i, (v, lab, sub, col) in enumerate(kpis):
        x = 0.66 + i * 3.05
        add_card(s, x, 2.52, 2.90, 1.38, fill="102845", line="1E3A5F", radius=0.08)
        add_rect(s, x + 0.02, 2.52, 2.86, 0.06, fill=col, radius=0.5)
        add_text(s, x + 0.16, 2.68, 2.6, 0.42, v, size=21, color=col, bold=True, line_spacing=0.9)
        add_text(s, x + 0.16, 3.14, 2.6, 0.22, lab, size=9.2, color="E2E8F0", bold=True)
        add_text(s, x + 0.16, 3.42, 2.6, 0.34, sub, size=8.0, color="94A3B8", line_spacing=0.98)

    add_card(s, 0.66, 4.22, 7.60, 1.72, fill="102845", line="1E3A5F", radius=0.07)
    add_text(s, 0.86, 4.34, 6.8, 0.24, "Путь к парку", size=10.8, color="FFFFFF", bold=True)
    steps = [("Пилот", "10–50 ПК"), ("Нагрузочный", "100–500 ПК"), ("Волны", "5–10 → 100 %"), ("Эксплуатация", "дашборды и алерты")]
    fills = ["1D4ED8", "0D9488", "7C3AED", "0F766E"]
    for i, (t, sub) in enumerate(steps):
        x = 0.86 + i * 1.80
        chevron(s, x, 4.76, 1.96, 0.84, f"{t}\n{sub}", fill=fills[i], size=8.2)
    add_text(s, 0.86, 5.66, 7.1, 0.22,
             "Перед волнами: подписанные exe, отдельный API-пользователь, согласованные профили 5m / 15m и резервная копия шаблона.",
             size=7.5, color="94A3B8")

    add_card(s, 8.42, 4.22, 4.29, 1.72, fill="102845", line="1E3A5F", radius=0.07)
    add_text(s, 8.60, 4.34, 3.8, 0.24, "Ближайшие шаги", size=10.8, color="FFFFFF", bold=True)
    add_bullets(s, 8.60, 4.66, 3.95, 1.10, [
        "Подписать exe (Authenticode) и проверить AV / EDR на пилоте",
        "MSI / Intune, доставка trapper/HTTP, новые сенсоры",
        "Ресурс SATA/NVMe, логи в журнал событий, затем 2.0",
    ], size=8.0, space_after=4, line_spacing=0.98, color="CBD5E1", bullet_color="38BDF8")

    add_rect(s, 0.66, 6.24, 4.2, 0.045, fill="38BDF8")
    add_text(s, 0.66, 6.42, 7.5, 0.4, "Спасибо за внимание", size=22, color="FFFFFF", bold=True)
    add_text(s, 0.66, 6.86, 8.0, 0.22, "Andrey Shikov  ·  декабрь 2026  ·  HwCollector 1.0.3", size=9.5, color="94A3B8")
    d.footer(s, dark=True)
    d.notes(s, "Подведём итог. HwCollector 1.0.3 — это законченное решение: два независимых JSON-снимка, 125 шаблонных item, "
               "которые на стенде превращаются в 314 items, 40 общих и 69 LLD-триггеров, без единой проблемы и ошибки. "
               "В поставку входят подписанный драйвер PawnIO и smartmontools 7.5, а матрица платформ охватывает Intel от LGA1156, "
               "ноутбуки HP, тонкие клиенты и неттопы. Всё упаковано в один установщик размером около 6,5 мегабайта: обновление "
               "на stand-01 заняло около 52 секунд и прошло в тихом режиме. Для парка есть модель нагрузки и три профиля интервалов; "
               "для тысяч машин рекомендуются 5 или 15 минут и Zabbix proxies по площадкам. Дальше — пилот на 10–50 ПК, нагрузочный "
               "пилот на 100–500, затем волны до 100 процентов; в плане 1.0.4+ — подпись exe, AV/EDR, MSI/Intune и новые сенсоры. "
               "Спасибо за внимание, готов ответить на вопросы.")
