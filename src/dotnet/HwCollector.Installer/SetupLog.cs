using System.Globalization;
using System.Text;

namespace HwCollector.Installer;

/// <summary>
/// Installer log. Steps are printed to the console unless -Quiet is set,
/// warnings and errors always go to stderr, and every line is appended to the
/// setup log file (logs\setup.log under the target root by default) so that
/// MSI custom action runs can be diagnosed without a console.
/// </summary>
public sealed class SetupLog
{
    private static readonly UTF8Encoding Utf8NoBom = new(false);

    private readonly bool _quiet;
    private string? _path;
    private readonly object _sync = new();
    private readonly List<string> _lines = [];

    public SetupLog(bool quiet, string? path)
    {
        _quiet = quiet;
        _path = path;
    }

    public IReadOnlyList<string> Lines
    {
        get { lock (_sync) { return _lines.ToArray(); } }
    }

    public void Step(string message) => Write("INFO", message, show: !_quiet, toError: false);

    public void Warn(string message) => Write("WARN", message, show: true, toError: true);

    public void Error(string message) => Write("ERROR", message, show: true, toError: true);

    public void Detail(string message) => Write("INFO", message, show: false, toError: false);

    private void Write(string level, string message, bool show, bool toError)
    {
        var now = DateTimeOffset.Now;
        var stamp = now.ToString("yyyy-MM-ddTHH:mm:sszzz", CultureInfo.InvariantCulture);
        var line = stamp + " [" + level + "] " + message;
        lock (_sync)
        {
            _lines.Add(line);
            if (!string.IsNullOrEmpty(_path))
            {
                try
                {
                    var directory = Path.GetDirectoryName(_path);
                    if (!string.IsNullOrEmpty(directory)) { Directory.CreateDirectory(directory); }
                    File.AppendAllText(_path!, line + Environment.NewLine, Utf8NoBom);
                }
                catch
                {
                    // Logging must never break the installation.
                }
            }
        }
        if (!show) { return; }
        try
        {
            var text = "[" + now.ToString("HH:mm:ss", CultureInfo.InvariantCulture) + "] " + message;
            if (toError) { Console.Error.WriteLine(text); } else { Console.WriteLine(text); }
        }
        catch
        {
            // No console (for example an MSI custom action): the log file has the line.
        }
    }
}
