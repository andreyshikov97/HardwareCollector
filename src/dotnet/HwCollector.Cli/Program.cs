using System.Globalization;
using System.Text;
using System.Text.Json.Nodes;
using HwCollector.Core.Collection;
using HwCollector.Core.Common;
using HwCollector.Core.Json;
using HwCollector.Core.Projection;

namespace HwCollector.Cli;

internal static class Program
{
    private static readonly string[] Modes =
        ["State", "Inventory", "GetState", "GetInventory", "Stdout", "File", "Send", "GetCached"];

    private static int Main(string[] args)
    {
        try { Console.OutputEncoding = new UTF8Encoding(false); } catch { }

        var mode = "Stdout";
        string? configPath = null;
        string? outputPath = null;
        string? rootArg = null;
        var pretty = false;
        var maxAgeSec = 0;
        var collectOnMiss = false;
        var noLog = false;

        for (var i = 0; i < args.Length; i++)
        {
            var arg = args[i];
            if (string.IsNullOrEmpty(arg)) { continue; }
            var trimmed = arg.StartsWith("-", StringComparison.Ordinal) || arg.StartsWith("/", StringComparison.Ordinal)
                ? arg.TrimStart('-', '/')
                : arg;
            string? inlineValue = null;
            var colon = trimmed.IndexOf(':');
            var name = trimmed;
            if (colon >= 0)
            {
                inlineValue = trimmed.Substring(colon + 1);
                name = trimmed.Substring(0, colon);
            }
            string? NextValue()
            {
                if (inlineValue is not null) { return inlineValue; }
                if (i + 1 < args.Length) { i++; return args[i]; }
                return null;
            }
            switch (name.ToLowerInvariant())
            {
                case "mode":
                {
                    var value = NextValue();
                    if (!string.IsNullOrEmpty(value)) { mode = value; }
                    break;
                }
                case "configpath": configPath = NextValue(); break;
                case "outputpath": outputPath = NextValue(); break;
                case "root": rootArg = NextValue(); break;
                case "maxagesec":
                {
                    var value = NextValue();
                    if (value is not null && int.TryParse(value, NumberStyles.Integer, CultureInfo.InvariantCulture, out var parsed)) { maxAgeSec = parsed; }
                    break;
                }
                case "pretty": pretty = inlineValue is null || !inlineValue.Equals("false", StringComparison.OrdinalIgnoreCase); break;
                case "collectonmiss": collectOnMiss = inlineValue is null || !inlineValue.Equals("false", StringComparison.OrdinalIgnoreCase); break;
                case "nolog": noLog = inlineValue is null || !inlineValue.Equals("false", StringComparison.OrdinalIgnoreCase); break;
            }
        }

        var canonicalMode = Modes.FirstOrDefault(m => string.Equals(m, mode, StringComparison.OrdinalIgnoreCase));
        if (canonicalMode is null)
        {
            Console.Error.WriteLine($"HwCollector: invalid Mode '{mode}'. Allowed: {string.Join(", ", Modes)}.");
            return 1;
        }
        mode = canonicalMode;

        var root = ResolveRoot(rootArg);
        HwConfig config;
        try { config = HwConfig.Load(configPath ?? DefaultConfigPath(root), root); }
        catch { config = HwConfig.Load(null, root); }
        if (!string.IsNullOrWhiteSpace(outputPath)) { config.OutputPath = outputPath!; }
        if (maxAgeSec > 0) { config.CollectorMaxAgeSec = maxAgeSec; }

        void Log(string message, string level)
        {
            if (noLog) { return; }
            HwPowerShell.WriteLog(message, level, config.LogPath, config.LogLevel);
        }

        string GetFreshDocument()
        {
            var document = Collector.Collect(config, mode, root, (message, level) => Log(message, level));
            var json = HwJson.Serialize(document, false);
            HwPowerShell.WriteJsonAtomic(config.OutputPath, json);
            return json;
        }

        void Run()
        {
            switch (mode)
            {
                case "State":
                {
                    var document = Collector.Collect(config, mode, root, (message, level) => Log(message, level));
                    var profile = ProfileProjector.BuildState(document);
                    var json = HwJson.Serialize(profile, false);
                    HwPowerShell.WriteJsonAtomic(config.StateOutputPath, json);
                    var size = new FileInfo(config.StateOutputPath).Length;
                    var duration = document["collector"]?["duration_ms"];
                    Log($"Collected state metrics: {size} bytes, {duration} ms", "INFO");
                    if (pretty) { Console.WriteLine(json); }
                    return;
                }
                case "Inventory":
                {
                    var document = Collector.Collect(config, mode, root, (message, level) => Log(message, level));
                    var profile = ProfileProjector.BuildInventory(document);
                    var json = HwJson.Serialize(profile, false);
                    HwPowerShell.WriteJsonAtomic(config.InventoryOutputPath, json);
                    var size = new FileInfo(config.InventoryOutputPath).Length;
                    var duration = document["collector"]?["duration_ms"];
                    Log($"Collected inventory: {size} bytes, {duration} ms", "INFO");
                    if (pretty) { Console.WriteLine(json); }
                    return;
                }
                case "GetState":
                    Console.WriteLine(GetCachedJson(config.StateOutputPath, "State"));
                    return;
                case "GetInventory":
                    Console.WriteLine(GetCachedJson(config.InventoryOutputPath, "Inventory"));
                    return;
                case "Stdout":
                {
                    var document = Collector.Collect(config, mode, root, (message, level) => Log(message, level));
                    Console.WriteLine(HwJson.Serialize(document, pretty));
                    return;
                }
                case "File":
                {
                    var document = Collector.Collect(config, mode, root, (message, level) => Log(message, level));
                    var json = HwJson.Serialize(document, false);
                    HwPowerShell.WriteJsonAtomic(config.OutputPath, json);
                    var size = new FileInfo(config.OutputPath).Length;
                    var duration = document["collector"]?["duration_ms"];
                    Log($"Collected hardware metrics: {size} bytes, {duration} ms", "INFO");
                    if (pretty) { Console.WriteLine(json); }
                    return;
                }
                case "Send":
                {
                    var document = Collector.Collect(config, mode, root, (message, level) => Log(message, level));
                    var json = HwJson.Serialize(document, false);
                    HwPowerShell.WriteJsonAtomic(config.OutputPath, json);
                    var hostName = config.Zabbix.Host;
                    if (string.IsNullOrWhiteSpace(hostName)) { hostName = HwPowerShell.GetHostName() ?? ""; }
                    var result = SendZabbix(json, config.Zabbix.SenderPath, config.Zabbix.Server, hostName, config.Zabbix.Key);
                    Log($"zabbix_sender: {result}", "INFO");
                    Console.WriteLine(result);
                    return;
                }
                case "GetCached":
                {
                    var cache = GetCacheState(config.OutputPath);
                    if (cache.Exists && cache.AgeSec is not null && cache.AgeSec.Value <= config.CollectorMaxAgeSec)
                    {
                        var cached = ReadCacheJson(config.OutputPath);
                        if (!string.IsNullOrWhiteSpace(cached))
                        {
                            Console.WriteLine(cached!.Trim());
                            return;
                        }
                    }
                    if (cache.Exists && !collectOnMiss && !config.CollectOnCacheMiss)
                    {
                        var stale = ReadCacheJson(config.OutputPath);
                        if (!string.IsNullOrWhiteSpace(stale))
                        {
                            Log($"Serving stale cache, age {cache.AgeSec} s", "WARN");
                            Console.WriteLine(stale!.Trim());
                            return;
                        }
                    }
                    var fresh = GetFreshDocument();
                    Log("Cache miss; collected synchronously (0 ms)", "INFO");
                    Console.WriteLine(fresh);
                    return;
                }
            }
        }

        var collectModes = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
        { "State", "Inventory", "Stdout", "File", "Send", "GetCached" };
        Mutex? mutex = null;
        var mutexHeld = false;
        var exitCode = 0;
        try
        {
            if (collectModes.Contains(mode))
            {
                try { mutex = new Mutex(false, @"Global\HwCollectorCollect"); }
                catch
                {
                    try { mutex = new Mutex(false, @"Local\HwCollectorCollect"); }
                    catch { mutex = null; }
                }
                if (mutex is not null)
                {
                    try { mutexHeld = mutex.WaitOne(TimeSpan.FromSeconds(240)); }
                    catch (AbandonedMutexException) { mutexHeld = true; }
                    if (!mutexHeld) { throw new InvalidOperationException("Another HwCollector collection is already running."); }
                }
            }
            Run();
        }
        catch (Exception ex)
        {
            exitCode = 1;
            var errorMessage = ex.Message;
            Log($"Fatal: {errorMessage}", "ERROR");
            if (string.Equals(mode, "GetState", StringComparison.OrdinalIgnoreCase) ||
                string.Equals(mode, "GetInventory", StringComparison.OrdinalIgnoreCase))
            {
                var kind = string.Equals(mode, "GetState", StringComparison.OrdinalIgnoreCase) ? "State" : "Inventory";
                var document = new JsonObject
                {
                    ["schema"] = 2,
                    ["collector"] = new JsonObject
                    {
                        ["name"] = "HwCollector",
                        ["version"] = HwPowerShell.CollectorVersion,
                        ["mode"] = kind,
                        ["host"] = HwPowerShell.GetHostName(),
                        ["duration_ms"] = null,
                        ["errors"] = new JsonArray(new JsonObject { ["stage"] = "collector", ["message"] = errorMessage }),
                    },
                    ["collected_at"] = HwPowerShell.IsoTimestamp(),
                    ["collected_at_unix"] = 0,
                    ["error"] = errorMessage,
                };
                Console.WriteLine(HwJson.Serialize(document, false));
                exitCode = 0;
            }
            else
            {
                var computerName = Environment.GetEnvironmentVariable("COMPUTERNAME");
                var document = new JsonObject
                {
                    ["schema"] = 2,
                    ["collector"] = new JsonObject
                    {
                        ["name"] = "HwCollector",
                        ["version"] = HwPowerShell.CollectorVersion,
                        ["mode"] = mode,
                        ["host"] = computerName,
                        ["fqdn"] = computerName,
                        ["duration_ms"] = null,
                        ["errors"] = new JsonArray(new JsonObject { ["stage"] = "collector", ["message"] = errorMessage }),
                    },
                    ["collected_at"] = HwPowerShell.IsoTimestamp(),
                    ["collected_at_unix"] = DateTimeOffset.UtcNow.ToUnixTimeSeconds(),
                    ["error"] = errorMessage,
                };
                var errorJson = HwJson.Serialize(document, false);
                if (string.Equals(mode, "Stdout", StringComparison.OrdinalIgnoreCase) ||
                    string.Equals(mode, "GetCached", StringComparison.OrdinalIgnoreCase))
                {
                    Console.WriteLine(errorJson);
                }
                else if (string.Equals(mode, "File", StringComparison.OrdinalIgnoreCase))
                {
                    try { HwPowerShell.WriteJsonAtomic(config.OutputPath, errorJson); } catch { }
                }
            }
        }
        finally
        {
            if (mutex is not null)
            {
                if (mutexHeld) { try { mutex.ReleaseMutex(); } catch { } }
                try { mutex.Dispose(); } catch { }
            }
        }
        return exitCode;
    }

    private static string? DefaultConfigPath(string root)
    {
        var candidate = Path.Combine(root, "config", "hwcollector.json");
        return File.Exists(candidate) ? candidate : null;
    }

    private static string ResolveRoot(string? explicitRoot)
    {
        if (!string.IsNullOrWhiteSpace(explicitRoot)) { return Path.GetFullPath(explicitRoot!); }
        var env = Environment.GetEnvironmentVariable("HWCOLLECTOR_ROOT");
        if (!string.IsNullOrWhiteSpace(env)) { return Path.GetFullPath(env!); }
        var directory = AppContext.BaseDirectory.TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        var probe = directory;
        for (var i = 0; i < 8 && !string.IsNullOrEmpty(probe); i++)
        {
            if (File.Exists(Path.Combine(probe, "config", "hwcollector.json")) ||
                File.Exists(Path.Combine(probe, "src", "lib", "Common.ps1")))
            {
                return probe;
            }
            var parent = Path.GetDirectoryName(probe);
            if (string.IsNullOrEmpty(parent) || string.Equals(parent, probe, StringComparison.OrdinalIgnoreCase)) { break; }
            probe = parent!;
        }
        return directory;
    }

    private static string? ReadCacheJson(string? path)
    {
        try
        {
            if (string.IsNullOrWhiteSpace(path) || !File.Exists(path)) { return null; }
            return File.ReadAllText(path);
        }
        catch
        {
            return null;
        }
    }

    private static (bool Exists, int? AgeSec) GetCacheState(string? path)
    {
        if (string.IsNullOrWhiteSpace(path) || !File.Exists(path)) { return (false, null); }
        try
        {
            var age = (int)Math.Max(0, (DateTime.Now - File.GetLastWriteTime(path)).TotalSeconds);
            return (true, age);
        }
        catch
        {
            return (false, null);
        }
    }

    private static string GetCachedJson(string path, string kind)
    {
        var cached = ReadCacheJson(path);
        if (!string.IsNullOrWhiteSpace(cached)) { return cached!.Trim(); }
        var document = new JsonObject
        {
            ["schema"] = 2,
            ["collector"] = new JsonObject
            {
                ["name"] = "HwCollector",
                ["version"] = HwPowerShell.CollectorVersion,
                ["mode"] = kind,
                ["host"] = HwPowerShell.GetHostName(),
                ["fqdn"] = HwPowerShell.GetHostFqdn(),
                ["duration_ms"] = null,
                ["errors"] = new JsonArray(new JsonObject
                {
                    ["stage"] = "cache",
                    ["message"] = $"No {kind} JSON document found at '{path}'.",
                }),
            },
            ["collected_at"] = HwPowerShell.IsoTimestamp(),
            ["collected_at_unix"] = 0,
            ["error"] = $"No {kind} JSON document found at '{path}'.",
        };
        return HwJson.Serialize(document, false);
    }

    private static string SendZabbix(string json, string senderPath, string server, string hostName, string key, int timeoutSec = 30)
    {
        if (string.IsNullOrWhiteSpace(senderPath) || !File.Exists(senderPath))
        {
            throw new FileNotFoundException($"zabbix_sender not found: {senderPath}", senderPath);
        }
        var escaped = json.Replace("\\", "\\\\").Replace("\"", "\\\"");
        var line = $"\"{hostName}\" {key} \"{escaped}\"";
        var temp = Path.Combine(Path.GetTempPath(), $"hwcollector_sender_{Environment.ProcessId}.txt");
        try
        {
            File.WriteAllText(temp, line, new UTF8Encoding(false));
            var run = HwPowerShell.InvokeProcess(senderPath,
                ["-z", server, "-i", temp, "-t", timeoutSec.ToString(CultureInfo.InvariantCulture)],
                Math.Max(30, timeoutSec + 10));
            if (run.ExitCode != 0)
            {
                var message = $"zabbix_sender exited with code {run.ExitCode}: {run.StdOut.Trim()} {run.StdErr.Trim()}".Trim();
                throw new InvalidOperationException(message);
            }
            return run.StdOut.Trim();
        }
        finally
        {
            try { if (File.Exists(temp)) { File.Delete(temp); } } catch { }
        }
    }
}
