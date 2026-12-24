using System.IO.Compression;

namespace HwCollector.Installer;

/// <summary>
/// Locates the distribution payload for a script-driven install:
///   1. -Source <dir> when given;
///   2. a directory next to the setup executable that contains the payload
///      (exe dir, its parent, exe dir\dist, exe dir\payload);
///   3. the payload zip embedded into the single-file setup bundle.
/// The MSI flow installs files itself and does not use the payload layout.
/// </summary>
public static class PayloadLayout
{
    public const string EmbeddedPayloadResource = "HwCollector.Installer.payload.zip";

    public static string FindSource(SetupOptions options, SetupLog log)
    {
        if (!string.IsNullOrWhiteSpace(options.SourceRoot))
        {
            var explicitRoot = Path.GetFullPath(options.SourceRoot!);
            if (!IsPayload(explicitRoot))
            {
                throw new SetupException("HwCollector payload not found in -Source: " + explicitRoot);
            }
            return explicitRoot;
        }

        var baseDirectory = AppContext.BaseDirectory.TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        var candidates = new List<string>();
        if (!string.IsNullOrEmpty(baseDirectory))
        {
            candidates.Add(baseDirectory);
            var parent = Path.GetDirectoryName(baseDirectory);
            if (!string.IsNullOrEmpty(parent)) { candidates.Add(parent!); }
            candidates.Add(Path.Combine(baseDirectory, "dist"));
            candidates.Add(Path.Combine(baseDirectory, "payload"));
        }
        foreach (var candidate in candidates)
        {
            try
            {
                if (IsPayload(candidate)) { return Path.GetFullPath(candidate); }
            }
            catch
            {
                // Unreadable candidate directories are skipped.
            }
        }

        var embedded = ExtractEmbeddedPayload(log);
        if (embedded is not null) { return embedded; }

        throw new SetupException(
            "HwCollector payload not found near '" + baseDirectory +
            "'. Pass -Source <dir> with hwcollector.exe, hwcollector-service.exe and lib\\, " +
            "or run the bundled setup executable.");
    }

    public static bool IsPayload(string directory)
    {
        if (string.IsNullOrWhiteSpace(directory) || !Directory.Exists(directory)) { return false; }
        return File.Exists(Path.Combine(directory, "hwcollector.exe")) &&
               File.Exists(Path.Combine(directory, "hwcollector-service.exe")) &&
               Directory.Exists(Path.Combine(directory, "lib"));
    }

    public static bool HasEmbeddedPayload()
    {
        using var stream = typeof(PayloadLayout).Assembly.GetManifestResourceStream(EmbeddedPayloadResource);
        return stream is not null;
    }

    private static string? ExtractEmbeddedPayload(SetupLog log)
    {
        using var stream = typeof(PayloadLayout).Assembly.GetManifestResourceStream(EmbeddedPayloadResource);
        if (stream is null) { return null; }

        var directory = Path.Combine(Path.GetTempPath(), "HwCollectorSetup", "pkg");
        try
        {
            if (Directory.Exists(directory)) { Directory.Delete(directory, recursive: true); }
            Directory.CreateDirectory(directory);
            using var archive = new ZipArchive(stream, ZipArchiveMode.Read);
            archive.ExtractToDirectory(directory, overwriteFiles: true);
            log.Detail("Embedded payload extracted to " + directory);
            return directory;
        }
        catch (Exception ex)
        {
            throw new SetupException("Embedded setup payload could not be extracted: " + ex.Message);
        }
    }
}
