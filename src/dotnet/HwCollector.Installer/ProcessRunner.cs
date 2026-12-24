using System.Diagnostics;
using System.Text;

namespace HwCollector.Installer;

public sealed record ProcessResult(int ExitCode, string StdOut, string StdErr);

/// <summary>
/// Small process launcher used instead of Start-Process / Invoke-HwProcess from
/// the 1.0.3 scripts: arguments are passed as an argument list (no manual
/// quoting), output is captured and the process tree is killed on timeout.
/// </summary>
public static class ProcessRunner
{
    public static ProcessResult Run(string fileName, IReadOnlyList<string> arguments, int timeoutSeconds)
    {
        var info = new ProcessStartInfo
        {
            FileName = fileName,
            UseShellExecute = false,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            CreateNoWindow = true,
            WindowStyle = ProcessWindowStyle.Hidden,
        };
        foreach (var argument in arguments) { info.ArgumentList.Add(argument); }
        return Execute(info, timeoutSeconds);
    }

    /// <summary>
    /// Runs a process with a pre-built command line (used for netsh.exe where
    /// the quoted rule name is part of the argument string).
    /// </summary>
    public static ProcessResult RunRaw(string fileName, string arguments, int timeoutSeconds)
    {
        var info = new ProcessStartInfo
        {
            FileName = fileName,
            Arguments = arguments,
            UseShellExecute = false,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            CreateNoWindow = true,
            WindowStyle = ProcessWindowStyle.Hidden,
        };
        return Execute(info, timeoutSeconds);
    }

    private static ProcessResult Execute(ProcessStartInfo info, int timeoutSeconds)
    {
        using var process = new Process { StartInfo = info };
        var stdout = new StringBuilder();
        var stderr = new StringBuilder();
        process.OutputDataReceived += (_, e) => { if (e.Data is not null) { stdout.AppendLine(e.Data); } };
        process.ErrorDataReceived += (_, e) => { if (e.Data is not null) { stderr.AppendLine(e.Data); } };
        process.Start();
        process.BeginOutputReadLine();
        process.BeginErrorReadLine();

        if (!process.WaitForExit(timeoutSeconds * 1000))
        {
            try { process.Kill(entireProcessTree: true); } catch { }
            try { process.WaitForExit(5000); } catch { }
            var error = (stderr + Environment.NewLine + $"Timed out after {timeoutSeconds} s.").Trim();
            return new ProcessResult(-1, stdout.ToString(), error);
        }
        process.WaitForExit();
        return new ProcessResult(process.ExitCode, stdout.ToString(), stderr.ToString());
    }

    public static string Summary(ProcessResult result)
    {
        var text = (result.StdOut + " " + result.StdErr).Trim();
        if (text.Length == 0) { return "exit " + result.ExitCode; }
        var lineBreak = text.IndexOfAny(new[] { '\r', '\n' });
        if (lineBreak >= 0) { text = text[..lineBreak]; }
        if (text.Length > 300) { text = text[..300]; }
        return text.Trim();
    }
}
