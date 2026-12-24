using System.Globalization;

namespace HwCollector.Installer;

/// <summary>
/// Windows Firewall inbound rule for Zabbix Agent 2 passive checks
/// (TCP 10050, Domain and Private profiles), as created by deploy\install.ps1
/// (New-NetFirewallRule in 1.0.3). Uses the HNetCfg COM API through the
/// built-in firewall policy object and falls back to netsh.exe; no PowerShell
/// module is required and the friendly name stays locale independent.
/// </summary>
public static class Firewall
{
    public const string RuleName = "Zabbix Agent 2 (TCP 10050)";
    public const int Port = 10050;

    // NET_FW_PROFILE2_DOMAIN (1) | NET_FW_PROFILE2_PRIVATE (2)
    private const int RuleProfiles = 3;

    public static bool EnsureInboundRule(SetupLog log)
    {
        if (RuleExists(log)) { return false; }

        try
        {
            if (CreateWithCom())
            {
                log.Step("Firewall rule for TCP 10050 created.");
                return true;
            }
        }
        catch (Exception ex)
        {
            log.Detail("Firewall COM API failed: " + ex.Message);
        }

        if (CreateWithNetsh(log))
        {
            log.Step("Firewall rule for TCP 10050 created.");
            return true;
        }
        log.Warn("Firewall rule for TCP 10050 could not be created; Zabbix passive checks may be blocked.");
        return false;
    }

    private static bool RuleExists(SetupLog log)
    {
        try
        {
            var policyType = Type.GetTypeFromProgID("HNetCfg.FwPolicy2");
            if (policyType is null) { return false; }
            dynamic policy = Activator.CreateInstance(policyType)!;
            foreach (dynamic rule in policy.Rules)
            {
                string name = rule.Name;
                if (string.Equals(name, RuleName, StringComparison.OrdinalIgnoreCase)) { return true; }
            }
            return false;
        }
        catch (Exception ex)
        {
            log.Detail("Firewall rule lookup failed: " + ex.Message);
            return false;
        }
    }

    private static bool CreateWithCom()
    {
        var ruleType = Type.GetTypeFromProgID("HNetCfg.FWRule");
        var policyType = Type.GetTypeFromProgID("HNetCfg.FwPolicy2");
        if (ruleType is null || policyType is null) { return false; }

        dynamic rule = Activator.CreateInstance(ruleType)!;
        rule.Name = RuleName;
        rule.Description = "Zabbix Agent 2 passive checks (created by HwCollector setup).";
        rule.Enabled = true;
        rule.Direction = 1;                                   // NET_FW_RULE_DIR_IN
        rule.Action = 1;                                      // NET_FW_ACTION_ALLOW
        rule.Protocol = 6;                                    // TCP
        rule.LocalPorts = Port.ToString(CultureInfo.InvariantCulture);
        rule.Profiles = RuleProfiles;
        dynamic policy = Activator.CreateInstance(policyType)!;
        policy.Rules.Add(rule);
        return true;
    }

    private static bool CreateWithNetsh(SetupLog log)
    {
        var netsh = Path.Combine(Environment.SystemDirectory, "netsh.exe");
        var arguments =
            "advfirewall firewall add rule name=\"" + RuleName + "\" dir=in action=allow protocol=TCP " +
            "localport=" + Port.ToString(CultureInfo.InvariantCulture) + " profile=domain,private enable=yes";
        var result = ProcessRunner.RunRaw(netsh, arguments, 60);
        if (result.ExitCode != 0)
        {
            log.Detail("netsh firewall rule failed: " + ProcessRunner.Summary(result));
            return false;
        }
        return true;
    }
}
