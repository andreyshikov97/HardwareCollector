using System.ServiceProcess;
using System.Text;
using System.Text.RegularExpressions;

namespace HwCollector.Installer;

/// <summary>
/// Zabbix Agent 2 integration ported from deploy\install.ps1 (1.0.3):
///   * writes the hwmetrics.conf UserParameters include file;
///   * restarts (or starts) the agent so the parameters are picked up;
///   * ensures the inbound TCP 10050 firewall rule;
///   * self-checks both UserParameters with "zabbix_agent2.exe -t".
/// </summary>
public static class ZabbixAgent
{
    public static void Configure(SetupOptions options, SetupLog log)
    {
        Directory.CreateDirectory(options.AgentConfDir);
        var collectorPath = options.CollectorExePath;
        var content = string.Join("\r\n", new[]
        {
            "# Managed by HwCollector " + SetupInfo.Version + " hwcollector-setup.exe",
            "UserParameter=hwmetrics.state.get,\"" + collectorPath + "\" -Mode GetState",
            "UserParameter=hwmetrics.inventory.get,\"" + collectorPath + "\" -Mode GetInventory",
        }) + "\r\n";
        File.WriteAllText(options.UserParameterPath, content, new UTF8Encoding(false));
        log.Step("Zabbix user parameters written: " + options.UserParameterPath + " (state + inventory)");

        RestartAgent(options, log, startIfStopped: true);
        Firewall.EnsureInboundRule(log);
        SelfCheck(options, log);
    }

    public static void RestartAgent(SetupOptions options, SetupLog log, bool startIfStopped)
    {
        var status = ServiceManager.GetStatus(options.AgentServiceName);
        if (status is null)
        {
            log.Warn("Service '" + options.AgentServiceName + "' was not found; check that Zabbix Agent 2 is installed.");
            return;
        }
        try
        {
            if (status == ServiceControllerStatus.Running)
            {
                ServiceManager.Stop(options.AgentServiceName, 30);
            }
            else if (!startIfStopped)
            {
                return;
            }

            ServiceManager.Start(options.AgentServiceName, 30);
            var deadline = DateTime.UtcNow.AddSeconds(20);
            ServiceControllerStatus? current = null;
            while (true)
            {
                Thread.Sleep(500);
                current = ServiceManager.GetStatus(options.AgentServiceName);
                if (current == ServiceControllerStatus.Running || DateTime.UtcNow >= deadline) { break; }
            }
            if (current == ServiceControllerStatus.Running)
            {
                log.Step("Service '" + options.AgentServiceName + "' is Running.");
            }
            else
            {
                log.Warn("Service '" + options.AgentServiceName + "' did not reach Running state (current: " +
                         (current?.ToString() ?? "not found") + ").");
            }
        }
        catch (Exception ex)
        {
            log.Warn("Service '" + options.AgentServiceName + "' could not be restarted: " + ex.Message);
        }
    }

    private static void SelfCheck(SetupOptions options, SetupLog log)
    {
        var agentConfDir = options.AgentConfDir.TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        var agentRoot = Path.GetDirectoryName(agentConfDir);
        if (string.IsNullOrEmpty(agentRoot)) { return; }
        var agentExe = Path.Combine(agentRoot, "zabbix_agent2.exe");
        var agentConf = Path.Combine(agentRoot, "zabbix_agent2.conf");
        if (!File.Exists(agentExe) || !File.Exists(agentConf)) { return; }

        var checks = new[] { ("hwmetrics.state.get", "State"), ("hwmetrics.inventory.get", "Inventory") };
        foreach (var (key, mode) in checks)
        {
            try
            {
                var result = ProcessRunner.Run(agentExe, new[] { "-c", agentConf, "-t", key }, 60);
                var raw = (result.StdOut + "\n" + result.StdErr).Trim();
                var schemaOk = Regex.IsMatch(raw, "\"schema\"\\s*:\\s*2", RegexOptions.IgnoreCase);
                var modeOk = Regex.IsMatch(raw, "\"mode\"\\s*:\\s*\"" + mode + "\"", RegexOptions.IgnoreCase);
                if (schemaOk && modeOk)
                {
                    log.Step(string.Format("Agent check OK: {0} returned {1} chars (schema 2, mode {2}).", key, raw.Length, mode));
                }
                else
                {
                    log.Warn(string.Format("Agent self-check for {0} returned unexpected output: {1}", key, Truncate(raw, 200)));
                }
            }
            catch (Exception ex)
            {
                log.Warn(string.Format("Agent self-check for {0} failed: {1}", key, ex.Message));
            }
        }
    }

    private static string Truncate(string text, int max)
    {
        if (text.Length <= max) { return text; }
        return text[..max];
    }
}
