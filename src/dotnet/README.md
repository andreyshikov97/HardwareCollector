# HwCollector .NET (ветка 1.1)

Исходники версии 1.1.0 на C#/.NET 10 LTS (`HwCollector.Core`, `HwCollector.Cli`,
`HwCollector.Service`, `HwCollector.Installer`) и WiX-проект MSI
(`src\wix\HwCollector.Msi`). PowerShell-версия 1.0.3 в `src\HwCollector.ps1` и
`src\lib\*.ps1` сохранена как эталон для golden-гейта и legacy-сборки
(`tests\build_exe.ps1`). Сборка: `tests\build_dotnet.ps1` →
`tests\build_msi.ps1` → `tests\build_intune.ps1`.

## Состав

- `HwCollector.Core\` — модели/JSON-хелперы и проекции `schema=2`
  (`Projection\ProfileProjector.cs`), перенос `src\lib\Profiles.ps1`.
- `tests\dotnet\ProjectionCheck\` — проверка проекции по golden-фикстуре.

## Сборка и проверка

Требуется .NET 10 SDK (`10.0.405` или новее) и .NET 10 runtime. Локально SDK
установлен в `%USERPROFILE%\.dotnet\dotnet.exe` (в `PATH` может отсутствовать).

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\test_dotnet_projection.ps1
# сырой локальный эталон (не обезличенный):
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\test_dotnet_projection.ps1 -FixtureDir .\golden\baseline-1.0.3
```

Проверка собирает `ProjectionCheck`, проецирует `stdout.json` из фикстуры в
`state.json`/`inventory.json` и сверяет результат с 1.0.3 через
`tests\compare_golden.py`.

## Зависимости LHM для .NET 10

В `tools\lhm-runtime-net10\` лежит урезанный runtime из ассета
`LibreHardwareMonitor.NET.10.zip` (LHM 0.9.6): `LibreHardwareMonitorLib.dll`,
`BlackSharp.Core.dll`, `DiskInfoToolkit.dll`, `HidSharp.dll`,
`RAMSPDToolkit-NDD.dll`, `System.IO.Ports.dll`, `System.Management.dll` — семь
Windows-зависимостей без GUI/PDB/не-Windows runtime-ассетов. Проверено пробным
приложением на .NET 10: LHM открывает 12 hardware и 248 сенсоров на текущей
машине (включая SuperIO/PawnIO, память и диски). SHA256 зафиксированы в
`tools\checksums.sha256`; исходный zip — `tools\downloads\LibreHardwareMonitor.NET.10.zip`.
