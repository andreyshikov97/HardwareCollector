using System.Text;

namespace HwCollector.Installer;

internal static class Program
{
    private static int Main(string[] args)
    {
        try { Console.OutputEncoding = new UTF8Encoding(false); } catch { }

        SetupOptions options;
        try
        {
            options = SetupOptions.Parse(args);
        }
        catch (SetupException ex)
        {
            Console.Error.WriteLine("ERROR: " + ex.Message);
            return 1;
        }

        if (options.Verb == SetupVerb.Help)
        {
            PrintHelp();
            return 0;
        }
        if (options.Verb == SetupVerb.Version)
        {
            Console.WriteLine("HwCollector setup " + SetupInfo.Version);
            return 0;
        }

        // Running from a localized folder ("Загрузки") breaks file writes for
        // .NET executables on some systems; relaunch from an ASCII copy.
        if (SelfRelocate.TryRelaunch(args, out var relaunchExit))
        {
            return relaunchExit;
        }

        var log = new SetupLog(options.Quiet, ResolveLogPath(options));
        try
        {
            log.Detail("hwcollector-setup " + SetupInfo.Version + " " + options.Verb + " " + string.Join(" ", args));
            SetupFlow.Execute(options, log);
            return 0;
        }
        catch (Exception ex)
        {
            log.Error("ERROR: " + ex.Message);
            log.Detail(ex.ToString());
            try { Console.Error.WriteLine(ex.ToString()); } catch { }
            return 1;
        }
    }

    private static string ResolveLogPath(SetupOptions options)
    {
        if (!string.IsNullOrWhiteSpace(options.LogPath)) { return options.LogPath!; }
        if (options.Verb is SetupVerb.Uninstall or SetupVerb.UninstallFinish)
        {
            // Outside the target directory so -RemoveData can delete it.
            return Path.Combine(Path.GetTempPath(), "HwCollectorSetup", "uninstall.log");
        }
        return options.EffectiveLogPath;
    }

    private static void PrintHelp()
    {
        Console.WriteLine("HwCollector setup " + SetupInfo.Version);
        Console.WriteLine();
        Console.WriteLine("Usage:");
        Console.WriteLine("  hwcollector-setup.exe [install] [options]   install or upgrade from the payload");
        Console.WriteLine("  hwcollector-setup.exe uninstall [options]   remove service, user parameters, data");
        Console.WriteLine("  hwcollector-setup.exe prepare|deploy|configure|uninstall-finish");
        Console.WriteLine("                                              steps used by the MSI custom actions");
        Console.WriteLine("  hwcollector-setup.exe --version");
        Console.WriteLine("  hwcollector-setup.exe --help");
        Console.WriteLine();
        Console.WriteLine("Options (1.0.3 parameter names, PowerShell or --long form):");
        Console.WriteLine("  -TargetRoot <path>             installation directory (ASCII, default C:\\ProgramData\\HWCollector)");
        Console.WriteLine("  -ServiceName <name>            Windows service name (default HwCollector)");
        Console.WriteLine("  -LegacyTaskName <name>         scheduled task removed on upgrade (default HWCollector)");
        Console.WriteLine("  -StateIntervalMinutes <1..1440>  state interval (default 15)");
        Console.WriteLine("  -InventoryIntervalHours <1..168> inventory interval (default 12)");
        Console.WriteLine("  -StartupDelaySeconds <0..300>  service startup delay (default 3)");
        Console.WriteLine("  -AgentServiceName <name>       Zabbix agent service (default Zabbix Agent 2)");
        Console.WriteLine("  -AgentConfDir <path>           Zabbix agent include directory");
        Console.WriteLine("  -Source <dir>                  payload directory for install");
        Console.WriteLine("  -SkipAgent                     do not create user parameters or restart the agent");
        Console.WriteLine("  -SkipPawnIO                    do not install the bundled PawnIO driver");
        Console.WriteLine("  -SkipSmartCtl                  do not deploy smartctl.exe");
        Console.WriteLine("  -SkipServiceStart              register the service without starting it");
        Console.WriteLine("  -RemoveData                    uninstall: delete the data directory");
        Console.WriteLine("  -Quiet                         suppress progress messages");
        Console.WriteLine("  -LogPath <file>                setup log (default <TargetRoot>\\logs\\setup.log)");
    }
}
