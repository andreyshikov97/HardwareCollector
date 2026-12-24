using System.ComponentModel;
using System.ServiceProcess;

namespace HwCollector.Installer;

/// <summary>
/// Windows service management equivalent to deploy\install.ps1 (1.0.3):
///   New-Service -StartupType Automatic
///   sc.exe description ...
///   sc.exe failure ... reset= 86400 actions= restart/60000 x3
///   Stop-Service -Force with a 35 s wait
///   sc.exe delete in a loop until the service disappears
/// </summary>
public static class ServiceManager
{
    public const string ServiceDisplayName = "HwCollector Hardware Collector";
    public const string ServiceDescription =
        "HwCollector hardware metrics collector for Zabbix: state every 15 min, inventory twice a day.";

    private static string ScExe => Path.Combine(Environment.SystemDirectory, "sc.exe");

    public static ServiceControllerStatus? GetStatus(string name)
    {
        try
        {
            using var controller = new ServiceController(name);
            return controller.Status;
        }
        catch (InvalidOperationException) { return null; }
        catch (ArgumentException) { return null; }
        catch (Win32Exception) { return null; }
    }

    public static bool Exists(string name) => GetStatus(name) is not null;

    public static bool Remove(string name, SetupLog log, int stopTimeoutSeconds = 35, int deleteTimeoutSeconds = 30)
    {
        if (!Exists(name)) { return false; }
        Stop(name, stopTimeoutSeconds);
        var deadline = DateTime.UtcNow.AddSeconds(deleteTimeoutSeconds);
        while (true)
        {
            var result = ProcessRunner.Run(ScExe, new[] { "delete", name }, 30);
            log.Detail($"sc.exe delete {name}: exit={result.ExitCode} {ProcessRunner.Summary(result)}");
            Thread.Sleep(500);
            if (!Exists(name)) { return true; }
            if (DateTime.UtcNow >= deadline) { break; }
        }
        throw new SetupException($"Service '{name}' could not be removed (marked for deletion?).");
    }

    public static void Stop(string name, int timeoutSeconds = 35)
    {
        try
        {
            using var controller = new ServiceController(name);
            if (controller.Status == ServiceControllerStatus.Stopped) { return; }
            if (controller.CanStop) { controller.Stop(); }
            controller.WaitForStatus(ServiceControllerStatus.Stopped, TimeSpan.FromSeconds(timeoutSeconds));
        }
        catch (InvalidOperationException)
        {
            return;
        }
        catch (System.ServiceProcess.TimeoutException)
        {
            throw new SetupException($"Service '{name}' did not stop within {timeoutSeconds} s.");
        }
        catch (Win32Exception ex)
        {
            throw new SetupException($"Service '{name}' could not be stopped: {ex.Message}");
        }
    }

    public static void Create(string name, string binaryPath, SetupLog log, string? displayName = null, string? description = null)
    {
        var quotedBinary = '"' + binaryPath + '"';
        var create = ProcessRunner.Run(ScExe, new[]
        {
            "create", name,
            "binPath=", quotedBinary,
            "start=", "auto",
            "DisplayName=", displayName ?? ServiceDisplayName,
        }, 60);
        if (create.ExitCode != 0)
        {
            throw new SetupException($"Service '{name}' could not be created (sc.exe exit {create.ExitCode}): {ProcessRunner.Summary(create)}");
        }
        var describe = ProcessRunner.Run(ScExe, new[] { "description", name, description ?? ServiceDescription }, 60);
        if (describe.ExitCode != 0)
        {
            log.Detail($"sc.exe description {name}: exit={describe.ExitCode} {ProcessRunner.Summary(describe)}");
        }
        var failure = ProcessRunner.Run(ScExe, new[]
        {
            "failure", name,
            "reset=", "86400",
            "actions=", "restart/60000/restart/60000/restart/60000",
        }, 60);
        if (failure.ExitCode != 0)
        {
            log.Warn($"Service failure actions could not be set for '{name}': {ProcessRunner.Summary(failure)}");
        }
    }

    public static void Start(string name, int timeoutSeconds = 60)
    {
        try
        {
            using var controller = new ServiceController(name);
            if (controller.Status == ServiceControllerStatus.Running) { return; }
            controller.Start();
            controller.WaitForStatus(ServiceControllerStatus.Running, TimeSpan.FromSeconds(timeoutSeconds));
        }
        catch (InvalidOperationException ex)
        {
            throw new SetupException($"Service '{name}' could not be started: {ex.Message}");
        }
        catch (System.ServiceProcess.TimeoutException)
        {
            throw new SetupException($"Service '{name}' did not reach Running within {timeoutSeconds} s.");
        }
        catch (Win32Exception ex)
        {
            throw new SetupException($"Service '{name}' could not be started: {ex.Message}");
        }
    }
}
