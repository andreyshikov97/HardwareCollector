# Исходники презентации HwCollector

Сборка PDF-презентации из исходников на Python. Готовый файл кладётся в
`presentation\HwCollector-<версия>.pdf`.

## Требования

- Windows с установленным Microsoft PowerPoint (экспорт PDF идёт через COM;
  Aspose.Slides не используется — его eval-версия добавляет водяной знак).
- Python 3 с пакетами `python-pptx`, `matplotlib`, `pymupdf`, `pywin32`.
- Шрифты Segoe UI / Consolas из `C:\Windows\Fonts`.

## Порядок сборки

Из каталога `presentation\src`:

```powershell
python -X utf8 .\charts.py              # пересобрать графики в assets\ (при необходимости)
python -X utf8 .\build_presentation.py  # собрать HwCollector-<версия>.pptx
python -X utf8 .\export_pdf.py          # экспортировать PDF в presentation\
python -X utf8 .\render_preview.py      # превью страниц в preview\ (не коммитится)
python -X utf8 .\check_pptx.py          # проверка футеров, заметок и выхода текста за слайд
```

Версия `1.0.3` зашита в `build_presentation.py`, `export_pdf.py`,
`render_preview.py`, `check_pptx.py` и модулях `part*.py`; при выпуске новой
версии обновите её вместе с содержимым слайдов и пересоберите PDF.
