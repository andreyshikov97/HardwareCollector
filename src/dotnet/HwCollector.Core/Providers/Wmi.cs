using System.Globalization;
using System.Management;
using HwCollector.Core.Common;

namespace HwCollector.Core.Providers;

public sealed class WmiRow
{
    private readonly Dictionary<string, object?> _values;

    public WmiRow(Dictionary<string, object?> values) { _values = values; }

    public object? this[string name] => _values.TryGetValue(name, out var value) ? value : null;

    public string Text(string name)
    {
        if (!_values.TryGetValue(name, out var value) || value is null) { return ""; }
        return value switch
        {
            string s => s,
            bool b => b ? "True" : "False",
            IFormattable f => f.ToString(null, CultureInfo.InvariantCulture),
            _ => value.ToString() ?? "",
        };
    }

    public string? Real(string name) => HwPowerShell.RealString(Text(name));

    public double? Num(string name) => _values.TryGetValue(name, out var value) ? HwPowerShell.ToDouble(value) : null;

    public int? Int(string name) => _values.TryGetValue(name, out var value) ? HwPowerShell.ToInt(value) : null;

    public bool? Bool(string name)
    {
        if (!_values.TryGetValue(name, out var value) || value is null) { return null; }
        if (value is bool flag) { return flag; }
        return HwPowerShell.Truthy(value);
    }

    public WmiRow? Related => _values.TryGetValue("__related", out var value) ? value as WmiRow : null;
}

public static class Wmi
{
    private static System.Management.EnumerationOptions Options() => new()
    {
        ReturnImmediately = true,
        Rewindable = false,
        Timeout = TimeSpan.FromSeconds(60),
    };

    public static List<WmiRow> Query(string ns, string wql)
    {
        var rows = new List<WmiRow>();
        var scope = new ManagementScope(ns);
        using var searcher = new ManagementObjectSearcher(scope, new ObjectQuery(wql), Options());
        using var results = searcher.Get();
        foreach (ManagementBaseObject item in results)
        {
            using (item)
            {
                rows.Add(new WmiRow(ReadValues(item)));
            }
        }
        return rows;
    }

    public static List<WmiRow> TryQuery(string ns, string wql)
    {
        try { return Query(ns, wql); }
        catch { return []; }
    }

    public static List<WmiRow> QueryWithRelated(string ns, string wql, string relatedClass)
    {
        var rows = new List<WmiRow>();
        var scope = new ManagementScope(ns);
        using var searcher = new ManagementObjectSearcher(scope, new ObjectQuery(wql), Options());
        using var results = searcher.Get();
        foreach (ManagementBaseObject item in results)
        {
            using (item)
            {
                var values = ReadValues(item);
                if (item is ManagementObject managementObject)
                {
                    try
                    {
                        using var related = managementObject.GetRelated(relatedClass);
                        foreach (ManagementBaseObject rel in related)
                        {
                            using (rel)
                            {
                                values["__related"] = new WmiRow(ReadValues(rel));
                                break;
                            }
                        }
                    }
                    catch { }
                }
                rows.Add(new WmiRow(values));
            }
        }
        return rows;
    }

    private static Dictionary<string, object?> ReadValues(ManagementBaseObject item)
    {
        var values = new Dictionary<string, object?>(StringComparer.OrdinalIgnoreCase);
        foreach (PropertyData property in item.Properties)
        {
            values[property.Name] = Normalize(property.Value);
        }
        return values;
    }

    private static object? Normalize(object? value)
    {
        return value switch
        {
            null => null,
            byte[] bytes => bytes,
            ushort[] shorts => shorts,
            uint[] uints => uints,
            string[] strings => strings,
            ManagementBaseObject embedded => ReadValues(embedded),
            _ => value,
        };
    }
}
