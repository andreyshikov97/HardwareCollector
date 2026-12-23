# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s24(d):
    s, top = d.content('02 · Метрики', 'Остаточный ресурс: формула, статусы и стенд',
                       'health.percent считается детерминированно, а health.reasons объясняет каждый штраф — видно, почему диск получил 74 % или 75 %.')
    add_accent_card(s, 0.62, 1.78, 5.90, 1.58, accent=C['blue'], bar='top')
    add_text(s, 0.80, 1.90, 3.2, 0.24, 'NVMe', size=12.0, color=C['navy'], bold=True)
    add_bullets(s, 0.80, 2.20, 5.54, 1.06, [
        'База: 100 − Percentage Used. Дополнительно: available_spare < threshold → ресурс не выше 10 %.',
        'media errors n: штраф min(30, 5 + 5·log10(n + 1)); critical_warning > 0 → не выше 20 %.',
        'SMART FAILED → 0 %. На стенде Kingston: Percentage Used 26 % → ресурс 74 %.',
    ], size=8.2, space_after=2.5, line_spacing=0.98, bullet_color=C['blue'])

    add_accent_card(s, 0.62, 3.46, 5.90, 1.26, accent=C['teal'], bar='top')
    add_text(s, 0.80, 3.58, 3.0, 0.24, 'SATA SSD', size=11.5, color=C['navy'], bold=True)
    add_text(s, 0.80, 3.88, 5.54, 0.72,
             'Минимум из life-атрибутов 231, 202, 233, 169, 177, 232 (0–100). Если данных нет — ресурс неизвестен (unknown). '
             'Шкала статусов: good ≥ 70 %, warning ≥ 50 %, caution ≥ 30 %, bad < 30 %.',
             size=8.2, color=C['slate'], line_spacing=1.02)

    add_text(s, 0.62, 4.90, 6.0, 0.22, 'HDD: штрафы за счётчики SMART (итог 0–100, округление)', size=7.8, color=C['faint'], bold=True)
    rows = [
        ['Атрибут', 'База', 'За ед.', 'Макс', 'Стенд ST4000'],
        ['5 · Reallocated', '5', '0,5', '40', '0'],
        ['197 · Pending', '10', '2,0', '40', '0'],
        ['198 · Uncorrectable', '10', '2,0', '40', '0'],
        ['187 · Reported uncorrect', '5', '1,0', '20', '158 → −20'],
        ['196 · Realloc events', '2', '1,0', '15', '0'],
        ['188 · Command timeouts', '2', '0,5', '10', '4 → −4'],
        ['10 · Spin retry', '10', '10,0', '20', '0'],
        ['184 · End-to-end', '5', '1,0', '15', '0'],
        ['199 · UDMA CRC', '1', '0,2', '10', '2 → −1,4'],
    ]
    add_table(s, 0.62, 5.14, 5.90, [1.86, 0.58, 0.62, 0.62, 2.22], rows,
              font_size=7.0, header_size=6.9, row_h=0.158, header_h=0.22,
              aligns=[PP_ALIGN.LEFT, PP_ALIGN.CENTER, PP_ALIGN.CENTER, PP_ALIGN.CENTER, PP_ALIGN.LEFT],
              colors={**{(r, 4): 'B45309' for r in (4, 6, 9)}, **{(r, 0): '0F172A' for r in range(1, 10)}},
              cell_margin=0.04)

    add_accent_card(s, 6.78, 1.78, 5.93, 2.32, accent=C['amber'], bar='top', fill='FFFBEB', line='FDE68A')
    add_text(s, 6.98, 1.92, 5.5, 0.24, 'Стенд: как получились цифры', size=11.0, color='92400E', bold=True)
    add_text(s, 6.98, 2.24, 5.52, 1.70,
             'ST4000VX000: 100 − 20 − 4 − 1,4 = 74,6 → 75 %. Причины: Reported uncorrect 158 (−20), Command timeouts 4 (−4), UDMA CRC 2 (−1,4). '
             'Остальные три диска — 100 %. Kingston NVMe: причина одна — Percentage Used 26 % → 74 %. '
             'Оба проблемных диска в статусе good, SMART FAILED = 0, минимальный ресурс 74 %.',
             size=8.2, color='78350F', line_spacing=1.04)

    add_card(s, 6.78, 4.26, 5.93, 1.42, fill=C['white'], line=C['border'], radius=0.08)
    add_text(s, 6.96, 4.36, 4.6, 0.24, 'Агрегаты для дашборда и триггеров', size=10.2, color=C['navy'], bold=True)
    aggs = [('health_min', '74 %', C['amber']), ('status_worst', 'good', C['green']), ('smart_failed', '0', C['teal']), ('disks_total', '4', C['blue'])]
    for i, (lab, val, col) in enumerate(aggs):
        x = 6.96 + i * 1.40
        add_text(s, x, 4.70, 1.34, 0.26, val, size=13.5, color=col, bold=True)
        add_text(s, x, 4.99, 1.34, 0.2, lab, size=7.2, color=C['muted'])
    add_text(s, 6.96, 5.26, 5.56, 0.34,
             'storage.health_min питает два общих триггера: < 70 % — WARNING, < 40 % — HIGH.',
             size=7.6, color=C['slate'], line_spacing=1.0)

    add_card(s, 6.78, 5.84, 5.93, 0.82, fill='F8FAFC', line=C['border'], radius=0.08)
    add_text(s, 6.96, 5.94, 5.6, 0.62,
             'health.reasons хранит причины штрафов, health.source — фактический источник SMART. '
             'В State есть только здоровье и статусы, в Inventory — серийники, артикулы и прошивки.',
             size=7.8, color=C['muted'], line_spacing=1.02)
    d.notes(s, 'Остаточный ресурс — не магия, а прозрачная формула. Для NVMe база — сто минус процент износа; дополнительно учитываются доступный резерв, '
               'ошибки носителя и критическое предупреждение. Для SATA SSD берётся минимум из life-атрибутов. Для HDD из ста вычитаются штрафы за девять счётчиков. '
               'На стенде у ST4000VX000 штраф 20 за 158 сообщённых некорректируемых ошибок, 4 за таймауты команд и 1,4 за UDMA CRC: получается 74,6, округляем до 75. '
               'У Kingston NVMe износ 26 процентов, ресурс 74. Оба диска в статусе good, минимальный ресурс по стенду — 74 процента, ошибок SMART нет. '
               'В снимке сохраняются причины штрафов, поэтому инженер сразу видит, откуда взялась цифра.')
