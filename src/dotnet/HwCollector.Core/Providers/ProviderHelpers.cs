using System.Text.Json.Nodes;
using HwCollector.Core.Common;

namespace HwCollector.Core.Providers;

internal static class Prov
{
    public static JsonNode? Field(JsonNode? node, string name) => HwPowerShell.JsonField(node, name);

    public static string? Real(JsonNode? node, string name) => HwPowerShell.RealString(HwPowerShell.JsonField(node, name));

    public static int? Int(JsonNode? node, string name) => ToIntNode(HwPowerShell.JsonField(node, name));

    public static int? ToIntNode(JsonNode? node)
    {
        if (node is null) { return null; }
        var number = HwPowerShell.JsonDouble(node);
        if (number is not null) { return (int)Math.Round(number.Value, MidpointRounding.ToEven); }
        return HwPowerShell.ToInt(HwPowerShell.JsonString(node));
    }
}
