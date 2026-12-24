using System.Globalization;
using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace HwCollector.Core.Json;

/// <summary>
/// JSON helpers that mirror the PowerShell 5.1 ordered-document behaviour of
/// HwCollector 1.0.3. Projections operate on the internal schema=1 document
/// and produce the same key order and value shapes as src\lib\Profiles.ps1.
/// </summary>
public static class HwJson
{
    public static readonly JsonSerializerOptions CompactOptions = new()
    {
        WriteIndented = false,
        Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping,
    };

    public static readonly JsonSerializerOptions PrettyOptions = new()
    {
        WriteIndented = true,
        Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping,
    };

    public static JsonNode? Parse(string json)
    {
        return JsonNode.Parse(json, documentOptions: new JsonDocumentOptions
        {
            AllowTrailingCommas = false,
            CommentHandling = JsonCommentHandling.Disallow,
        });
    }

    public static JsonObject ParseObject(string json)
    {
        return JsonNode.Parse(json) as JsonObject
            ?? throw new InvalidDataException("Expected a JSON object.");
    }

    public static string Serialize(JsonNode? node, bool pretty = false)
    {
        return node?.ToJsonString(pretty ? PrettyOptions : CompactOptions) ?? "null";
    }

    /// <summary>Equivalent of Get-HwObjectField: returns null for missing fields.</summary>
    public static JsonNode? Field(JsonNode? obj, string name)
    {
        if (obj is not JsonObject o) { return null; }
        return o.TryGetPropertyValue(name, out var value) ? value : null;
    }

    /// <summary>Equivalent of Select-HwFields: every named field is present, in order.</summary>
    public static JsonObject SelectFields(JsonNode? source, params string[] names)
    {
        var result = new JsonObject();
        foreach (var name in names)
        {
            result[name] = Field(source, name)?.DeepClone();
        }
        return result;
    }

    /// <summary>
    /// Reads a JSON scalar as a string approximately like PowerShell [string].
    /// Null stays null; booleans are "True"/"False"; numbers use invariant culture.
    /// </summary>
    public static string? ScalarString(JsonNode? node)
    {
        if (node is null) { return null; }
        if (node is JsonValue value)
        {
            if (value.TryGetValue<string>(out var text)) { return text; }
            if (value.TryGetValue<bool>(out var flag)) { return flag ? "True" : "False"; }
            if (value.TryGetValue<JsonElement>(out var element))
            {
                return element.ValueKind switch
                {
                    JsonValueKind.String => element.GetString(),
                    JsonValueKind.True => "True",
                    JsonValueKind.False => "False",
                    JsonValueKind.Number => element.GetRawText(),
                    JsonValueKind.Null => null,
                    _ => element.ToString(),
                };
            }
        }
        return node.ToString();
    }

    public static bool IsTruthy(JsonNode? node)
    {
        if (node is null) { return false; }
        if (node is JsonValue value)
        {
            if (value.TryGetValue<bool>(out var flag)) { return flag; }
            if (value.TryGetValue<string>(out var text)) { return !string.IsNullOrEmpty(text); }
            if (value.TryGetValue<JsonElement>(out var element))
            {
                return element.ValueKind switch
                {
                    JsonValueKind.Null or JsonValueKind.False => false,
                    JsonValueKind.True => true,
                    JsonValueKind.String => !string.IsNullOrEmpty(element.GetString()),
                    JsonValueKind.Number => element.GetDouble() != 0,
                    _ => true,
                };
            }
        }
        return true;
    }

    /// <summary>Returns the numeric value of a JSON node, or null if it is not numeric.</summary>
    public static double? AsDouble(JsonNode? node)
    {
        if (node is not JsonValue value) { return null; }
        if (value.TryGetValue<double>(out var number)) { return number; }
        if (value.TryGetValue<long>(out var integer)) { return integer; }
        if (value.TryGetValue<int>(out var int32)) { return int32; }
        if (value.TryGetValue<decimal>(out var dec)) { return (double)dec; }
        if (value.TryGetValue<string>(out var text)
            && double.TryParse(text, NumberStyles.Float, CultureInfo.InvariantCulture, out var parsed))
        {
            return parsed;
        }
        return null;
    }

    /// <summary>Returns the integer value of a JSON node, or null if it is not numeric.</summary>
    public static int? AsInt(JsonNode? node)
    {
        var number = AsDouble(node);
        if (number is null) { return null; }
        return (int)Math.Truncate(number.Value);
    }

    /// <summary>Creates a JSON array from projected items, preserving array shape.</summary>
    public static JsonArray ToArray(IEnumerable<JsonNode?> items)
    {
        var array = new JsonArray();
        foreach (var item in items)
        {
            array.Add(item?.DeepClone());
        }
        return array;
    }
}
