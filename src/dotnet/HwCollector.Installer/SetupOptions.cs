using System.Globalization;

namespace HwCollector.Installer;

public enum SetupVerb
{
    None,
    Help,
    Version,
    Install,
    Prepare,
    Deploy,
    Configure,
    Uninstall,
    UninstallFinish,
}

public sealed class SetupException : Exception
{
    public SetupException(string message) : base(message) { }
}

/// <summary>
/// Command line of hwcollector-setup.exe. Parameter names follow deploy\install.ps1
/// (1.0.3), and both PowerShell style (-TargetRoot value) and long options
/// (--target-root value, --target-root=value, --target-root:value) are accepted so
/// the same executable can be used from scripts, Intune/SCCM and MSI custom actions.
/// </summary>
public sealed class SetupOptions
{
    public const string DefaultTargetRoot = @"C:\ProgramData\HWCollector";
    public const string DefaultServiceName = "HwCollector";
    public const string DefaultLegacyTaskName = "HWCollector";
    public const string DefaultAgentServiceName = "Zabbix Agent 2";
    public const string DefaultAgentConfDir = @"C:\Program Files\Zabbix Agent 2\zabbix_agent2.d";

    public SetupVerb Verb { get; private set; } = SetupVerb.None;
    public string TargetRoot { get; private set; } = DefaultTargetRoot;
    public string ServiceName { get; private set; } = DefaultServiceName;
    public string LegacyTaskName { get; private set; } = DefaultLegacyTaskName;
    public string AgentServiceName { get; private set; } = DefaultAgentServiceName;
    public string AgentConfDir { get; private set; } = DefaultAgentConfDir;
    public int StateIntervalMinutes { get; private set; } = 15;
    public int InventoryIntervalHours { get; private set; } = 12;
    public int StartupDelaySeconds { get; private set; } = 3;
    public string? SourceRoot { get; private set; }
    public string? LogPath { get; private set; }
    public bool SkipAgent { get; private set; }
    public bool SkipPawnIO { get; private set; }
    public bool SkipSmartCtl { get; private set; }
    public bool SkipServiceStart { get; private set; }
    public bool Quiet { get; private set; }
    public bool RemoveData { get; private set; }
    public bool MsiLayout { get; private set; }
    private bool _uninstallRequested;

    public string ConfigPath => Path.Combine(TargetRoot, "config", "hwcollector.json");
    public string CollectorExePath => Path.Combine(TargetRoot, "hwcollector.exe");
    public string ServiceExePath => Path.Combine(TargetRoot, "hwcollector-service.exe");
    public string SetupExePath => Path.Combine(TargetRoot, "hwcollector-setup.exe");
    public string StatePath => Path.Combine(TargetRoot, "out", "hw_state.json");
    public string InventoryPath => Path.Combine(TargetRoot, "out", "hw_inventory.json");
    public string SmartCtlPath => Path.Combine(TargetRoot, "tools", "smartctl", "smartctl.exe");
    public string PawnIoSetupPath => Path.Combine(TargetRoot, "tools", "pawnio", "PawnIO_setup.exe");
    public string UserParameterPath => Path.Combine(AgentConfDir, "hwmetrics.conf");
    public string EffectiveLogPath => LogPath ?? Path.Combine(TargetRoot, "logs", "setup.log");

    public static SetupOptions Parse(string[] args)
    {
        var options = new SetupOptions();
        var i = 0;
        while (i < args.Length)
        {
            var token = args[i] ?? string.Empty;
            i++;
            if (token.Length == 0) { continue; }
            if (token[0] != '-' && token[0] != '/' && token.IndexOf('=') < 0)
            {
                var verb = ParseVerb(token);
                if (verb == SetupVerb.None)
                {
                    throw new SetupException($"Unknown command '{token}'. Use --help for usage.");
                }
                if (options.Verb != SetupVerb.None)
                {
                    throw new SetupException($"Duplicate command '{token}'.");
                }
                options.Verb = verb;
                continue;
            }
            var trimmed = token.TrimStart('-', '/');
            string? inline = null;
            var separator = trimmed.IndexOfAny(new[] { ':', '=' });
            if (separator >= 0)
            {
                inline = trimmed[(separator + 1)..];
                trimmed = trimmed[..separator];
            }
            var name = trimmed.ToLowerInvariant();

            string TakeValue()
            {
                if (inline is not null) { return inline; }
                if (i < args.Length)
                {
                    var value = args[i] ?? string.Empty;
                    i++;
                    return value;
                }
                throw new SetupException($"Option '{token}' requires a value.");
            }

            bool TakeSwitch()
            {
                if (inline is not null) { return ParseSwitch(inline, token); }
                // Both PowerShell style switches (-Quiet) and explicit values
                // (-Quiet true / -Quiet 0) are accepted; a following option or
                // command token is never consumed as a switch value.
                if (i < args.Length && IsBooleanLiteral(args[i] ?? string.Empty))
                {
                    var value = args[i] ?? string.Empty;
                    i++;
                    return ParseSwitch(value, token);
                }
                return true;
            }

            switch (name)
            {
                case "targetroot":
                case "target-root":
                case "target":
                case "root":
                    options.TargetRoot = TakeValue();
                    break;
                case "servicename":
                case "service-name":
                    options.ServiceName = TakeValue();
                    break;
                case "legacytaskname":
                case "legacy-task-name":
                    options.LegacyTaskName = TakeValue();
                    break;
                case "agentservicename":
                case "agent-service-name":
                    options.AgentServiceName = TakeValue();
                    break;
                case "agentconfdir":
                case "agent-conf-dir":
                    options.AgentConfDir = TakeValue();
                    break;
                case "stateintervalminutes":
                case "state-interval-minutes":
                    options.StateIntervalMinutes = ParseInt(TakeValue(), token, 1, 1440);
                    break;
                case "inventoryintervalhours":
                case "inventory-interval-hours":
                    options.InventoryIntervalHours = ParseInt(TakeValue(), token, 1, 168);
                    break;
                case "startupdelayseconds":
                case "startup-delay-seconds":
                case "startdelayseconds":
                    options.StartupDelaySeconds = ParseInt(TakeValue(), token, 0, 300);
                    break;
                case "source":
                case "sourceroot":
                case "source-root":
                    options.SourceRoot = TakeValue();
                    break;
                case "log":
                case "logpath":
                case "log-path":
                    options.LogPath = TakeValue();
                    break;
                case "skipagent":
                case "skip-agent":
                    options.SkipAgent = TakeSwitch();
                    break;
                case "skippawnio":
                case "skip-pawnio":
                    options.SkipPawnIO = TakeSwitch();
                    break;
                case "skipsmartctl":
                case "skip-smartctl":
                    options.SkipSmartCtl = TakeSwitch();
                    break;
                case "skipservicestart":
                case "skip-service-start":
                    options.SkipServiceStart = TakeSwitch();
                    break;
                case "removedata":
                case "remove-data":
                    options.RemoveData = TakeSwitch();
                    break;
                case "quiet":
                case "q":
                    options.Quiet = TakeSwitch();
                    break;
                case "uninstall":
                    if (TakeSwitch()) { options._uninstallRequested = true; }
                    break;
                case "nopause":
                case "no-pause":
                    TakeSwitch();
                    break;
                case "msilayout":
                case "msi-layout":
                    options.MsiLayout = TakeSwitch();
                    break;
                case "help":
                case "h":
                case "?":
                    options.Verb = SetupVerb.Help;
                    break;
                case "version":
                case "v":
                    options.Verb = SetupVerb.Version;
                    break;
                default:
                    throw new SetupException($"Unknown option '{token}'. Use --help for usage.");
            }
        }

        if (options._uninstallRequested)
        {
            options.Verb = SetupVerb.Uninstall;
        }
        else if (options.Verb == SetupVerb.None)
        {
            // 1.0.3 setup ran installation when no verb was given.
            options.Verb = SetupVerb.Install;
        }
        if (options.Verb is SetupVerb.Help or SetupVerb.Version)
        {
            return options;
        }

        options.TargetRoot = NormalizeDirectory(options.TargetRoot, "TargetRoot");
        // Only the collector and the service host need an ASCII install path
        // (LibreHardwareMonitor native loading); uninstall must work for any
        // existing installation.
        if (options.Verb is SetupVerb.Install or SetupVerb.Prepare or SetupVerb.Deploy or SetupVerb.Configure)
        {
            if (options.TargetRoot.Any(c => c < 0x20 || c > 0x7E))
            {
                throw new SetupException("TargetRoot must contain ASCII characters only: " + options.TargetRoot);
            }
        }
        options.ServiceName = RequireText(options.ServiceName, "ServiceName");
        options.LegacyTaskName = RequireText(options.LegacyTaskName, "LegacyTaskName");
        options.AgentServiceName = RequireText(options.AgentServiceName, "AgentServiceName");
        options.AgentConfDir = NormalizeDirectory(options.AgentConfDir, "AgentConfDir");
        if (!string.IsNullOrWhiteSpace(options.SourceRoot))
        {
            options.SourceRoot = NormalizeDirectory(options.SourceRoot!, "SourceRoot");
        }
        if (!string.IsNullOrWhiteSpace(options.LogPath))
        {
            options.LogPath = NormalizeDirectory(options.LogPath!, "LogPath");
        }
        return options;
    }

    private static string NormalizeDirectory(string value, string name)
    {
        if (string.IsNullOrWhiteSpace(value)) { throw new SetupException(name + " is empty."); }
        var expanded = Environment.ExpandEnvironmentVariables(value.Trim());
        var full = Path.GetFullPath(expanded);
        if (full.Length > 3)
        {
            full = full.TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        }
        if (full.Length == 0) { throw new SetupException(name + " is invalid: " + value); }
        return full;
    }

    private static string RequireText(string value, string name)
    {
        var text = (value ?? string.Empty).Trim();
        if (text.Length == 0) { throw new SetupException(name + " is empty."); }
        return text;
    }

    private static int ParseInt(string text, string option, int min, int max)
    {
        if (!int.TryParse(text, NumberStyles.Integer, CultureInfo.InvariantCulture, out var value))
        {
            throw new SetupException($"Option '{option}' expects an integer, got '{text}'.");
        }
        if (value < min || value > max)
        {
            throw new SetupException($"Option '{option}' must be in range {min}..{max}, got {value}.");
        }
        return value;
    }

    private static bool IsBooleanLiteral(string text)
    {
        return text.Trim().ToLowerInvariant() is "1" or "0" or "true" or "false" or "yes" or "no" or "on" or "off";
    }

    private static bool ParseSwitch(string text, string option)
    {
        return text.Trim().ToLowerInvariant() switch
        {
            "" or "1" or "true" or "yes" or "on" => true,
            "0" or "false" or "no" or "off" => false,
            _ => throw new SetupException($"Option '{option}' expects true or false, got '{text}'."),
        };
    }

    private static SetupVerb ParseVerb(string text) => text.Trim().ToLowerInvariant() switch
    {
        "install" => SetupVerb.Install,
        "prepare" => SetupVerb.Prepare,
        "deploy" => SetupVerb.Deploy,
        "configure" => SetupVerb.Configure,
        "uninstall" => SetupVerb.Uninstall,
        "uninstall-finish" => SetupVerb.UninstallFinish,
        "help" => SetupVerb.Help,
        "version" => SetupVerb.Version,
        _ => SetupVerb.None,
    };
}
