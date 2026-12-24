using System.Collections;
using System.Diagnostics;
using System.Globalization;
using System.Security.Principal;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;

namespace HwCollector.Core.Common;

/// <summary>
/// Helpers ported from src\lib\Common.ps1. PowerShell 5.1 semantics are kept
/// intentionally (case-insensitive string comparisons/regexes, invariant
/// rounding, placeholder filtering) because the golden gate compares the .NET
/// collector against 1.0.3 field by field.
/// </summary>
public static class HwPowerShell
{
    public const string CollectorVersion = "1.1.0";

    private static readonly string[] Placeholders =
    [
        "", "to be filled by o.e.m.", "to be filled by oem", "default string",
        "system serial number", "system manufacturer", "system product name",
        "not specified", "not applicable", "not available", "none", "n/a", "na",
        "unknown", "oem", "o.e.m.", "0123456789", "1234567890", "00000000",
        "ffffffff", "ffffffff-ffff-ffff-ffff-ffffffffffff", "invalid",
        "chassis serial number", "base board serial number",
        "[n/a]", "[na]", "[none]", "[not supported]", "[unknown]", "[no serial]",
    ];

    private static readonly HashSet<string> PlaceholderSet =
        new(Placeholders, StringComparer.OrdinalIgnoreCase);

    public static JsonNode? S(string? value) => value is null ? null : JsonValue.Create(value);
    public static JsonNode? N(double? value) => value is null ? null : JsonValue.Create(value.Value);
    public static JsonNode? N(int? value) => value is null ? null : JsonValue.Create(value.Value);
    public static JsonNode? N(long? value) => value is null ? null : JsonValue.Create(value.Value);
    public static JsonNode? N(ulong? value) => value is null ? null : JsonValue.Create(value.Value);
    public static JsonNode? B(bool? value) => value is null ? null : JsonValue.Create(value.Value);

    public static bool IsAdministrator()
    {
        try
        {
            using var identity = WindowsIdentity.GetCurrent();
            var principal = new WindowsPrincipal(identity);
            return principal.IsInRole(WindowsBuiltInRole.Administrator);
        }
        catch
        {
            return false;
        }
    }

    public static string? RealString(object? value)
    {
        if (value is null) { return null; }
        if (value is DBNull) { return null; }
        string? text = value switch
        {
            string s => s,
            bool b => b ? "True" : "False",
            IFormattable formattable => formattable.ToString(null, CultureInfo.InvariantCulture),
            _ => value.ToString(),
        };
        if (string.IsNullOrWhiteSpace(text)) { return null; }
        var trimmed = text.Trim();
        if (PlaceholderSet.Contains(trimmed)) { return null; }
        if (Regex.IsMatch(trimmed, "^0+$")) { return null; }
        return trimmed;
    }

    public static string? RealString(JsonNode? node) => RealString(JsonScalar(node));

    private static object? JsonScalar(JsonNode? node)
    {
        if (node is not JsonValue value) { return null; }
        if (value.TryGetValue<string>(out var text)) { return text; }
        if (value.TryGetValue<bool>(out var flag)) { return flag; }
        if (value.TryGetValue<JsonElement>(out var element))
        {
            return element.ValueKind switch
            {
                JsonValueKind.String => element.GetString(),
                JsonValueKind.True => true,
                JsonValueKind.False => false,
                JsonValueKind.Number => element.GetRawText(),
                _ => null,
            };
        }
        if (value.TryGetValue<double>(out var d)) { return d; }
        if (value.TryGetValue<long>(out var l)) { return l; }
        if (value.TryGetValue<int>(out var i)) { return i; }
        if (value.TryGetValue<ulong>(out var u)) { return u; }
        return null;
    }

    public static double? ToDouble(object? value)
    {
        if (value is null || value is DBNull) { return null; }
        switch (value)
        {
            case double d: return d;
            case float f: return f;
            case int i: return i;
            case long l: return l;
            case uint ui: return ui;
            case ulong ul: return ul;
            case short sh: return sh;
            case ushort us: return us;
            case byte b: return b;
            case sbyte sb: return sb;
            case decimal m: return (double)m;
            case bool flag: return flag ? 1.0 : 0.0;
        }
        var text = Convert.ToString(value, CultureInfo.InvariantCulture);
        if (string.IsNullOrWhiteSpace(text)) { return null; }
        text = text.Trim();
        if (double.TryParse(text, NumberStyles.Float, CultureInfo.InvariantCulture, out var invariant))
        {
            return invariant;
        }
        if (double.TryParse(text, NumberStyles.Float, CultureInfo.CurrentCulture, out var local))
        {
            return local;
        }
        return null;
    }

    public static double? Round(object? value, int digits = 2)
    {
        var number = ToDouble(value);
        if (number is null) { return null; }
        var rounded = Math.Round(number.Value, digits, MidpointRounding.AwayFromZero);
        if (rounded == 0) { rounded = 0; }
        return rounded;
    }

    public static int? ToInt(object? value, int? fallback = null)
    {
        if (value is null || value is DBNull) { return fallback; }
        if (value is int i) { return i; }
        if (value is long l) { return checked((int)l); }
        if (value is uint ui) { return checked((int)ui); }
        if (value is ulong ul) { return checked((int)ul); }
        if (value is short sh) { return sh; }
        if (value is ushort us) { return us; }
        if (value is byte b) { return b; }
        var number = ToDouble(value);
        if (number is null) { return fallback; }
        return (int)Math.Round(number.Value, MidpointRounding.ToEven);
    }

    public static long? ToLong(object? value, long? fallback = null)
    {
        if (value is null || value is DBNull) { return fallback; }
        if (value is long l) { return l; }
        if (value is int i) { return i; }
        if (value is uint ui) { return ui; }
        if (value is ulong ul) { return ul > long.MaxValue ? long.MaxValue : (long)ul; }
        if (value is ushort us) { return us; }
        if (value is byte b) { return b; }
        var number = ToDouble(value);
        if (number is null) { return fallback; }
        return (long)Math.Round(number.Value, MidpointRounding.ToEven);
    }

    public static ulong? ToULong(object? value, ulong? fallback = null)
    {
        if (value is null || value is DBNull) { return fallback; }
        if (value is ulong ul) { return ul; }
        if (value is long l) { return l < 0 ? 0 : (ulong)l; }
        if (value is uint ui) { return ui; }
        if (value is int i) { return i < 0 ? 0 : (ulong)i; }
        if (value is ushort us) { return us; }
        if (value is byte b) { return b; }
        var number = ToDouble(value);
        if (number is null) { return fallback; }
        return (ulong)Math.Round(number.Value, MidpointRounding.ToEven);
    }

    public static bool Truthy(object? value)
    {
        if (value is null || value is DBNull) { return false; }
        if (value is bool flag) { return flag; }
        if (value is string text) { return !string.IsNullOrEmpty(text); }
        if (value is byte[] bytes) { return bytes.Length > 0; }
        if (value is Array array) { return array.Length > 0; }
        if (value is ICollection collection) { return collection.Count > 0; }
        return true;
    }

    public static bool Truthy(JsonNode? node)
    {
        if (node is null) { return false; }
        if (node is JsonObject obj) { return obj.Count > 0; }
        if (node is JsonArray array) { return array.Count > 0; }
        if (node is JsonValue value)
        {
            if (value.TryGetValue<bool>(out var flag)) { return flag; }
            if (value.TryGetValue<string>(out var text)) { return !string.IsNullOrEmpty(text); }
            if (value.TryGetValue<JsonElement>(out var element))
            {
                return element.ValueKind switch
                {
                    JsonValueKind.Null or JsonValueKind.False => false,
                    JsonValueKind.True => true,
                    JsonValueKind.String => !string.IsNullOrEmpty(element.GetString()),
                    JsonValueKind.Number => element.GetDouble() != 0,
                    JsonValueKind.Array => element.GetArrayLength() > 0,
                    _ => true,
                };
            }
            if (value.TryGetValue<double>(out var d)) { return d != 0; }
            if (value.TryGetValue<long>(out var l)) { return l != 0; }
            if (value.TryGetValue<int>(out var i)) { return i != 0; }
        }
        return true;
    }

    public static string SafeId(string? value, string fallback = "item")
    {
        if (string.IsNullOrWhiteSpace(value)) { value = fallback; }
        var id = value!.Trim().ToLowerInvariant();
        id = Regex.Replace(id, "[^a-z0-9]+", "_").Trim('_');
        if (string.IsNullOrWhiteSpace(id)) { id = fallback; }
        if (id.Length > 64) { id = id.Substring(0, 64).Trim('_'); }
        return id;
    }

    public static string IsoTimestamp(DateTimeOffset? timestamp = null)
    {
        var value = timestamp ?? DateTimeOffset.Now;
        return value.ToString("yyyy-MM-ddTHH:mm:sszzz", CultureInfo.InvariantCulture);
    }

    public static string? ResolvePath(string? path, string baseDirectory)
    {
        if (string.IsNullOrWhiteSpace(path)) { return null; }
        var expanded = Environment.ExpandEnvironmentVariables(path);
        if (Path.IsPathRooted(expanded))
        {
            return Path.GetFullPath(expanded);
        }
        if (string.IsNullOrWhiteSpace(baseDirectory))
        {
            baseDirectory = Directory.GetCurrentDirectory();
        }
        return Path.GetFullPath(Path.Combine(baseDirectory, expanded));
    }

    public static void WriteLog(string? message, string level, string? logPath, string minLevel = "INFO")
    {
        if (string.IsNullOrWhiteSpace(logPath)) { return; }
        var order = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase)
        {
            ["DEBUG"] = 0, ["INFO"] = 1, ["WARN"] = 2, ["ERROR"] = 3,
        };
        if (!order.TryGetValue(level, out var levelOrder)) { levelOrder = 1; }
        if (!order.TryGetValue(minLevel, out var minOrder)) { minOrder = 1; }
        if (levelOrder < minOrder) { return; }
        try
        {
            var directory = Path.GetDirectoryName(logPath);
            if (!string.IsNullOrWhiteSpace(directory) && !Directory.Exists(directory))
            {
                Directory.CreateDirectory(directory);
            }
            if (File.Exists(logPath))
            {
                var info = new FileInfo(logPath);
                if (info.Length > 5 * 1024 * 1024)
                {
                    var archive = logPath + ".1";
                    try { if (File.Exists(archive)) { File.Delete(archive); } } catch { }
                    try { File.Move(logPath, archive, true); } catch { }
                }
            }
            var line = $"{IsoTimestamp()} [{level}] {message}";
            var utf8 = new UTF8Encoding(false);
            using var stream = new FileStream(logPath, FileMode.Append, FileAccess.Write, FileShare.Read);
            var bytes = utf8.GetBytes(line + Environment.NewLine);
            stream.Write(bytes, 0, bytes.Length);
        }
        catch
        {
            // Logging must never break collection.
        }
    }

    public static void WriteJsonAtomic(string path, string json)
    {
        var directory = Path.GetDirectoryName(path);
        if (!string.IsNullOrWhiteSpace(directory) && !Directory.Exists(directory))
        {
            Directory.CreateDirectory(directory);
        }
        var utf8 = new UTF8Encoding(false);
        var temp = $"{path}.tmp.{Environment.ProcessId}";
        File.WriteAllText(temp, json, utf8);
        Exception? lastError = null;
        for (var attempt = 0; attempt < 5; attempt++)
        {
            try
            {
                File.Move(temp, path, true);
                return;
            }
            catch (Exception ex)
            {
                lastError = ex;
                Thread.Sleep(150);
            }
        }
        try { if (File.Exists(temp)) { File.Delete(temp); } } catch { }
        throw new IOException($"Cannot atomically replace '{path}': {lastError?.Message}", lastError);
    }

    public static ProcessResult InvokeProcess(string filePath, IReadOnlyList<string>? argumentList = null, int timeoutSec = 30)
    {
        if (!File.Exists(filePath))
        {
            throw new FileNotFoundException($"Executable not found: {filePath}", filePath);
        }
        var psi = new ProcessStartInfo
        {
            FileName = filePath,
            UseShellExecute = false,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            CreateNoWindow = true,
        };
        var quoted = new List<string>();
        foreach (var argument in argumentList ?? [])
        {
            if (argument is null) { continue; }
            var text = argument;
            if (Regex.IsMatch(text, "[\\s\"]"))
            {
                quoted.Add("\"" + text.Replace("\"", "\\\"") + "\"");
            }
            else
            {
                quoted.Add(text);
            }
        }
        psi.Arguments = string.Join(' ', quoted);
        using var process = new Process { StartInfo = psi };
        process.Start();
        var stdoutTask = process.StandardOutput.ReadToEndAsync();
        var stderrTask = process.StandardError.ReadToEndAsync();
        if (!process.WaitForExit(Math.Max(1000, timeoutSec * 1000)))
        {
            try { process.Kill(true); } catch { }
            throw new TimeoutException($"Process '{filePath}' timed out after {timeoutSec} seconds.");
        }
        return new ProcessResult(process.ExitCode, stdoutTask.Result, stderrTask.Result);
    }

    public static string? GetHostName()
    {
        try { return System.Net.Dns.GetHostName(); }
        catch { return Environment.GetEnvironmentVariable("COMPUTERNAME"); }
    }

    public static string? GetHostFqdn()
    {
        try
        {
            var computer = Environment.GetEnvironmentVariable("COMPUTERNAME");
            if (!string.IsNullOrEmpty(computer))
            {
                var entry = System.Net.Dns.GetHostEntry(computer);
                if (entry?.HostName is { Length: > 0 } hostName) { return hostName; }
            }
        }
        catch { }
        return Environment.GetEnvironmentVariable("COMPUTERNAME");
    }

    public static IEnumerable<string> NormalizeStrings(JsonNode? node)
    {
        if (node is not JsonArray array) { yield break; }
        foreach (var item in array)
        {
            var text = JsonString(item);
            if (text is not null) { yield return text; }
        }
    }

    public static string? JsonString(JsonNode? node)
    {
        if (node is not JsonValue value) { return null; }
        if (value.TryGetValue<string>(out var text)) { return text; }
        if (value.TryGetValue<JsonElement>(out var element))
        {
            return element.ValueKind == JsonValueKind.String ? element.GetString() : element.GetRawText();
        }
        return node?.ToString();
    }

    public static double? JsonDouble(JsonNode? node)
    {
        if (node is not JsonValue value) { return null; }
        if (value.TryGetValue<double>(out var d)) { return d; }
        if (value.TryGetValue<long>(out var l)) { return l; }
        if (value.TryGetValue<int>(out var i)) { return i; }
        if (value.TryGetValue<JsonElement>(out var element))
        {
            return element.ValueKind == JsonValueKind.Number && element.TryGetDouble(out var parsed)
                ? parsed
                : null;
        }
        return null;
    }

    public static JsonNode? JsonField(JsonNode? node, string name)
    {
        if (node is not JsonObject obj) { return null; }
        return obj.TryGetPropertyValue(name, out var value) ? value : null;
    }
}

public sealed record ProcessResult(int ExitCode, string StdOut, string StdErr);
