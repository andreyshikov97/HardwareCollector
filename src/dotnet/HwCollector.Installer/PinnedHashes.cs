namespace HwCollector.Installer;

/// <summary>
/// SHA256 hashes of bundled third-party executables. The setup helper never
/// deploys or executes a bundled helper whose hash does not match; PawnIO is
/// additionally checked for a valid Authenticode signature before
/// PawnIO_setup.exe -install -silent (same policy as deploy\install.ps1 in
/// 1.0.3 and tools\checksums.sha256). Update both places when bumping tools.
/// </summary>
public static class PinnedHashes
{
    public const string SmartCtl = "B5DB94E5082C042BE44994B7A4FA8F7B5C8E713B2AB1C9A560D8F7A7995EA27D";
    public const string PawnIoSetup = "1F519A22E47187F70A1379A48CA604981C4FCF694F4E65B734AAA74A9FBA3032";
}
