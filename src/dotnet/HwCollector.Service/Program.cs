using System.Globalization;
using System.ServiceProcess;
using System.Text;
using HwCollector.Core.Common;

namespace HwCollector.Service;

internal static class Program
{
    private static int Main(string[] args)
    {
        try { Console.OutputEncoding = new UTF8Encoding(false); } catch { }

        var consoleMode = false;
        var collectOnce = false;
        var durationSec = 0;
        string? rootArg = null;

        for (var i = 0; i < args.Length; i++)
        {
            var arg = args[i] ?? string.Empty;
            switch (arg.ToLowerInvariant())
            {
                case "--version":
                case "/version":
                case "-version":
                    Console.WriteLine("HwCollector service host " + HwPowerShell.CollectorVersion);
                    return 0;
                case "--help":
                case "/help":
                case "-h":
                case "-?":
                    PrintHelp();
                    return 0;
                case "--console":
                case "/console":
                    consoleMode = true;
                    break;
                case "--collect-once":
                case "/collect-once":
                    collectOnce = true;
                    consoleMode = true;
                    break;
                case "--root":
                case "/root":
                    if (i + 1 < args.Length) { rootArg = args[++i]; }
                    break;
                case "--duration-sec":
                case "/duration-sec":
                    if (i + 1 < args.Length &&
                        int.TryParse(args[++i], NumberStyles.Integer, CultureInfo.InvariantCulture, out var parsed))
                    {
                        durationSec = Math.Max(0, parsed);
                    }
                    break;
            }
        }

        var root = ResolveRoot(rootArg);
        var config = ServiceHostConfig.Load(root);

        if (collectOnce)
        {
            using var onceScheduler = new CollectorScheduler(config);
            return onceScheduler.RunOnce() ? 0 : 1;
        }

        if (consoleMode)
        {
            using var scheduler = new CollectorScheduler(config);
            using var stopSignal = new ManualResetEventSlim(false);
            Console.CancelKeyPress += (_, eventArgs) =>
            {
                eventArgs.Cancel = true;
                stopSignal.Set();
            };
            scheduler.Start();
            if (durationSec > 0) { stopSignal.Wait(TimeSpan.FromSeconds(durationSec)); }
            else { stopSignal.Wait(); }
            scheduler.Stop("Console run stopped.");
            return 0;
        }

        ServiceBase.Run(new HwCollectorWindowsService());
        return 0;
    }

    private static string ResolveRoot(string? explicitRoot)
    {
        if (!string.IsNullOrWhiteSpace(explicitRoot)) { return Path.GetFullPath(explicitRoot!); }
        var env = Environment.GetEnvironmentVariable("HWCOLLECTOR_ROOT");
        if (!string.IsNullOrWhiteSpace(env)) { return Path.GetFullPath(env!); }
        var baseDir = AppContext.BaseDirectory.TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        return baseDir.Length == 0 ? AppContext.BaseDirectory : baseDir;
    }

    private static void PrintHelp()
    {
        Console.WriteLine("HwCollector service host " + HwPowerShell.CollectorVersion);
        Console.WriteLine();
        Console.WriteLine("Usage:");
        Console.WriteLine("  hwcollector-service.exe                 run as Windows service (SCM)");
        Console.WriteLine("  hwcollector-service.exe --console       run the scheduler in a console");
        Console.WriteLine("  hwcollector-service.exe --collect-once  run one State and one Inventory pass");
        Console.WriteLine("  hwcollector-service.exe --version       print the version");
        Console.WriteLine();
        Console.WriteLine("Options:");
        Console.WriteLine("  --root <path>        installation root (default: executable directory)");
        Console.WriteLine("  --duration-sec <n>   --console: stop after n seconds");
        Console.WriteLine();
        Console.WriteLine("Settings are read from config\\hwcollector.json in the installation root.");
    }
}
