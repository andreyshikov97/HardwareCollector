# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s44(d):
    s, top = d.content("04 · Ограничения", "Ограничения 1.0.3 и меры безопасности",
                       "Что важно знать до пилота: ограничения платформы и стенда, и что сделать перед массовым развёртыванием.")
    rows = [
        ["Ограничение", "Причина и обход"],
        ["smartctl не запускался на стендах", "нативное покрытие: ata-wmi для SATA, lhm-nvme для NVMe; smartctl 7.5 в поставке (SmartCtlOnlyIfNeeded)"],
        ["Только Zabbix 8.0", "формат шаблонов; отдельная ветка для 7.4 — в roadmap"],
        ["Нет истории у master-item", "`hwmetrics.state.get` и `hwmetrics.inventory.get` — Text с history=0; контроль по `collected_at` и `hwmetrics.inv.collected_at`"],
        ["Пересборка шаблона теряет привязку", "удаление/создание шаблона → новый templateid; привязать заново"],
        ["LHM требует ASCII-путь", "ограничение загрузки сборки; `C:\\ProgramData\\HWCollector\\lib`"],
        ["Часть сенсоров зависит от платы", "нет универсальных WMI-имён; LHM + эвристики"],
        ["Get-StorageReliabilityCounter неполон", "особенность Windows; используем LHM"],
        ["Снимок ≤ 64 КБ", "лимит типа Text; отключать `attributes` и тома"],
        ["Проверено на двух стендах", "stand-01 (Z690 / DDR5 / RTX 4080 SUPER) и stand-02 (H77 / DDR3 / RX 580); парка тестовых машин нет — матрицу платформ расширяем"],
        ["Exe не подписаны Authenticode", "нет сертификата на стенде; подписать до пилота"],
        ["Пассивные проверки: TCP 10050", "master — Zabbix agent (passive); proxies в сегментах, firewall Domain/Private"],
    ]
    add_table(s, 0.62, 1.78, 7.05, [2.65, 4.40], rows, font_size=7.7, header_size=8.0,
              row_h=0.365, header_h=0.30, first_col_bold=True,
              colors={**{(r, 0): "0F172A" for r in range(1, 12)}, **{(r, 1): "475569" for r in range(1, 12)}})

    add_accent_card(s, 7.86, 1.78, 4.85, 3.02, accent=C["red"], bar="top")
    add_text(s, 8.04, 1.90, 4.4, 0.24, "Безопасность", size=11.0, color=C["navy"], bold=True)
    add_bullets(s, 8.04, 2.20, 4.48, 2.48, [
        "Задача работает от `SYSTEM`: ограничьте ACL на `C:\\ProgramData\\HWCollector` — запись только администраторам и SYSTEM.",
        "UserParameter запускает фиксированный exe — не добавляйте туда пользовательский ввод.",
        "`Server=` / `ServerActive=` — только доверенный Zabbix Server; firewall TCP 10050 только Domain/Private и с адресов Zabbix.",
        "API — отдельный пользователь с минимальными правами; не хранить production-пароль в скриптах, передавать `-User`/`-Password` или токен.",
        "Подпишите setup и все exe сертификатом Authenticode (`signtool`) и проверьте в пилоте SmartScreen/антивирус: ps2exe может вызывать эвристику.",
        "Контролируйте целостность setup exe на файловом ресурсе (SHA256 / подпись).",
    ], size=7.6, space_after=3.2, line_spacing=0.98, bullet_color=C["red"])

    add_accent_card(s, 7.86, 4.94, 4.85, 1.92, accent=C["blue"], bar="top", fill="F8FAFC", line=C["border"])
    add_text(s, 8.04, 5.06, 4.4, 0.24, "Что сделать до пилота", size=10.6, color=C["navy"], bold=True)
    steps = [
        "Подписать exe и проверить AV/EDR на 10–50 ПК",
        "Ограничить ACL и завести отдельного API-пользователя",
        "Выбрать профиль 5m / 15m и согласовать макросы",
        "Сохранить шаблон через `configuration.export`",
    ]
    for i, t in enumerate(steps):
        y = 5.36 + i * 0.34
        num_circle(s, 8.04, y, 0.25, i + 1, fill=C["blue"], size=7.4)
        add_text(s, 8.40, y + 0.02, 4.12, 0.24, t, size=8.0, color=C["slate"])

    add_text(s, 0.62, 6.48, 7.05, 0.32,
             "Стенд: MSI MEG Z690 ACE, i7-12700KF, RTX 4080 SUPER, 3×HDD + NVMe. На AMD, ноутбуках, RAID-контроллерах и Windows Server "
             "набор сенсоров может отличаться — это главный аргумент расширения тестовой матрицы.",
             size=7.7, color=C["muted"], line_spacing=1.0)
    d.notes(s, "Ограничения важно озвучить до пилота. Главные: на стендах smartctl не запускался — его подменяют ata-wmi и lhm-nvme, "
               "а smartctl 7.5 входит в поставку и запускается только при неполном нативном покрытии; шаблоны собраны под Zabbix 8.0, "
               "у двух master-item нет истории, пересборка шаблона меняет templateid и требует повторной привязки. LHM требует ASCII-путь, "
               "часть сенсоров зависит от платы, снимок ограничен 64 килобайтами. Проверено на двух стендах, exe не подписаны, "
               "а пассивные проверки требуют доступности TCP 10050. По безопасности: служба работает от системы, поэтому нужно "
               "ограничить ACL на каталог; не добавлять пользовательский ввод в UserParameter; использовать доверенный Zabbix Server "
               "и отдельного API-пользователя; подписать все exe и проверить антивирусом. Справа внизу — четыре шага перед пилотом.")
