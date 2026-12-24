using System.Text;
using HwCollector.Core.Json;
using HwCollector.Core.Projection;

// Projects a captured schema=1 legacy document through the .NET projection
// layer. Used by the golden gate to validate the models/projection stage
// before the providers are ported.
if (args.Length != 2)
{
    Console.Error.WriteLine("Usage: ProjectionCheck <capture-dir> <out-dir>");
    return 2;
}

var captureDir = args[0];
var outDir = args[1];
var inputPath = Path.Combine(captureDir, "stdout.json");
if (!File.Exists(inputPath))
{
    Console.Error.WriteLine("Input not found: " + inputPath);
    return 2;
}

var document = HwJson.ParseObject(File.ReadAllText(inputPath, Encoding.UTF8));
Directory.CreateDirectory(outDir);
var utf8 = new UTF8Encoding(false);
File.WriteAllText(Path.Combine(outDir, "state.json"),
    HwJson.Serialize(ProfileProjector.BuildState(document)), utf8);
File.WriteAllText(Path.Combine(outDir, "inventory.json"),
    HwJson.Serialize(ProfileProjector.BuildInventory(document)), utf8);
Console.WriteLine("Projected state.json and inventory.json into " + outDir);
return 0;
