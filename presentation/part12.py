# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s23(d):
    s, top = d.content("02 · Метрики", "Остаточный ресурс: формула, статусы и стенд",
                       "`health.percent` считается детерминированно, а `health.reasons` объясняет каждый штраф — "
                       "видно, почему диск получил 74 % или 75 %.")
    # NVMe
    add_accent_card(s, 0.62, 1.78, 6.05, 1.56, accent=C["blue"], bar="top")
    add_text(s, 0.80, 1.90, 3.0, 0.24, "NVMe", size=11.0, color=C["navy"], bold=True)
    add_text(s, 5.20, 1.92, 1.30, 0.22, "база: 100 − used", size=7.8, color=C["blue"], bold=True, align=PP_ALIGN.RIGHT)
    add_bullets(s, 0.80, 2.20, 5.68, 1.05, [
        "`available_spare < threshold` → ресурс не выше **10 %**",
        "media errors `n`: штраф `min(30, 5 + 5·log10(n + 1))`",
        "`critical_warning > 0` → ресурс не выше **20 %**; SMART `FAILED` → **0 %**",
    ], size=8.4, space_after=2.5, line_spacing=0.98, bullet_color=C["blue"])

    # SATA SSD + status scale
    add_accent_card(s, 0.62, 3.44, 6.05, 1.42, accent=C["teal"], bar="top")
    add_text(s, 0.80, 3.56, 2.2, 0.24, "SATA SSD", size=11.0, color=C["navy"], bold=True)
    add_text(s, 0.80, 3.84, 2.76, 0.87,
             "Минимум из life-атрибутов **231, 202, 233, 169, 177, 232** (0–100). "
             "Если данных нет — ресурс неизвестен (`unknown`).", size=8.1, color=C["slate"], line_spacing=1.0)
    add_rect(s, 3.72, 3.58, 0.012, 1.10, fill=C["border"])
    add_text(s, 3.88, 3.56, 2.6, 0.22, "СТАТУС ПО ПОРОГАМ", size=7.6, color=C["faint"], bold=True)
    st = [("good", "≥ 70 %", "16A34A", "DCFCE7"), ("warning", "≥ 50 %", "B45309", "FEF3C7"),
          ("caution", "≥ 30 %", "C2410C", "FFEDD5"), ("bad", "< 30 %", "B91C1C", "FEE2E2")]
    for i, (name, rng, col, bg) in enumerate(st):
        x = 3.88 + (i % 2) * 1.30
        y = 3.84 + (i // 2) * 0.36
        add_chip(s, x, y, 1.22, 0.29, f"{name} {rng}", fill=bg, color=col, size=7.2)
    add_text(s, 3.88, 4.56, 2.6, 0.2, "нет данных → unknown", size=7.4, color=C["faint"])

    # HDD table
    add_text(s, 0.62, 4.98, 6.05, 0.22, "HDD: ШТРАФЫ ЗА СЧЁТЧИКИ (ИТОГ 0–100, ОКРУГЛЕНИЕ)", size=7.8,
             color=C["faint"], bold=True)
    rows = [
        ["Атрибут", "База", "За ед.", "Макс", "Стенд ST4000"],
        ["5 · Reallocated", "5", "0,5", "40", "0"],
        ["197 · Pending", "10", "2,0", "40", "0"],
        ["198 · Uncorrectable", "10", "2,0", "40", "0"],
        ["187 · Reported uncorrect", "5", "1,0", "20", "158 → −20"],
        ["196 · Realloc events", "2", "1,0", "15", "0"],
        ["188 · Command timeouts", "2", "0,5", "10", "4 → −4"],
        ["10 · Spin retry", "10", "10,0", "20", "0"],
        ["184 · End-to-end", "5", "1,0", "15", "0"],
        ["199 · UDMA CRC", "1", "0,2", "10", "2 → −1,4"],
    ]
    add_table(s, 0.62, 5.24, 6.05, [2.20, 0.62, 0.66, 0.66, 1.91], rows,
              font_size=7.4, header_size=7.2, row_h=0.158, header_h=0.24,
              aligns=[PP_ALIGN.LEFT, PP_ALIGN.CENTER, PP_ALIGN.CENTER, PP_ALIGN.CENTER, PP_ALIGN.LEFT],
              colors={**{(r, 4): "B45309" for r in (4, 6, 9)}, **{(r, 0): "0F172A" for r in range(1, 10)}},
              cell_margin=0.045)

    # chart + stand card
    add_image(s, os.path.join(ASSETS, "chart_smart_health.png"), 6.85, 1.72, w=5.86)
    add_text(s, 6.85, 4.08, 5.86, 0.2, "ОСТАТОЧНЫЙ РЕСУРС ДИСКОВ СТЕНДА, %", size=7.8, color=C["faint"], bold=True)

    add_accent_card(s, 6.85, 4.34, 5.86, 1.20, accent=C["amber"], bar="left", fill="FFFBEB", line="FDE68A")
    add_text(s, 7.04, 4.43, 5.5, 0.22, "ST4000VX000: 100 − 20 − 4 − 1,4 = 74,6 → 75 % · good", size=9.0,
             color="92400E", bold=True)
    add_text(s, 7.04, 4.69, 5.5, 0.74,
             "`health.reasons`: Reported uncorrect 158 (−20), Command timeouts 4 (−4), UDMA CRC 2 (−1,4). "
             "У Kingston NVMe причина одна: Percentage Used 26 % → 100 − 26 = 74 %. Остальные два HDD — 100 %.",
             size=7.9, color="78350F", line_spacing=1.02)

    add_card(s, 6.85, 5.66, 5.86, 1.22, fill="F8FAFC", line=C["border"], radius=0.08)
    add_text(s, 7.04, 5.76, 5.5, 0.22, "Агрегаты для дашборда и триггеров", size=10.0, color=C["navy"], bold=True)
    aggs = [("health_min", "74 %", C["amber"]), ("status_worst", "good", C["green"]),
            ("smart_failed", "0", C["teal"]), ("disks_total", "4", C["blue"])]
    for i, (lab, val, col) in enumerate(aggs):
        x = 7.04 + i * 1.40
        add_text(s, x, 6.04, 1.34, 0.26, val, size=13.5, color=col, bold=True)
        add_text(s, x, 6.33, 1.34, 0.2, lab, size=7.2, color=C["muted"])
    add_text(s, 7.04, 6.58, 5.5, 0.24,
             "`storage.health_min` питает два общих триггера: < 70 % — WARNING, < 40 % — HIGH.",
             size=7.9, color=C["muted"])
    d.notes(s, "Остаточный ресурс — не «магия», а прозрачная формула. Для NVMe база — сто минус процент износа; дополнительно "
               "учитываются доступный резерв, ошибки носителя и критическое предупреждение. Для SATA SSD берётся минимум из "
               "life-атрибутов. Для HDD из ста вычитаются штрафы за девять счётчиков. На стенде у ST4000VX000 штраф 20 за "
               "158 сообщённых некорректируемых ошибок, 4 за таймауты команд и 1,4 за UDMA CRC: получается 74,6, округляем до 75. "
               "У Kingston NVMe износ 26 процентов, ресурс 74. Оба диска в статусе good, минимальный ресурс по стенду — 74 процента, "
               "ошибок SMART нет. Важно, что в снимке сохраняются причины штрафов, поэтому инженер сразу видит, откуда взялась цифра.")
