<#
.SYNOPSIS
    The closure check of a DiGi Node package: is everything its assemblies need in it, or in Microsoft.NETCore.App?

.DESCRIPTION
    Runs in a process of its own; PublishNodePackage.ps1 starts it before it packs (DiGi.Node, 06 section 7). It checks a
    folder laid out as the package: lib\ and runtimes\win-x64\native\.

    1. Every reference of every assembly is an assembly of the package, DiGi.Node.Runtime (the worker brings it), or an
       assembly of Microsoft.NETCore.App of at least the version asked for. One that only Microsoft.AspNetCore.App or
       Microsoft.WindowsDesktop.App has is named as forbidden: a node has neither.
    2. Every assembly is loaded in a fresh AssemblyLoadContext by the rules of the worker, with all its types. This also
       finds a library of another version that lacks a base type.
    3. The entry point can be created and is an INodeTask.

    The names come from the installed frameworks and not from this process, because PowerShell brings WPF and others along.
    A native library that is neither in the package nor in Windows is only a warning: many are named for other systems.
    A method that is missing in a library of another version is found only when it runs.

    Exit codes: 0 complete, 1 the check could not run, 2 the package is refused.

.PARAMETER Directory
    The folder of the package.

.PARAMETER RuntimePath
    DiGi.Node.Runtime.dll, the contract between the worker and a package.

.PARAMETER EntryAssembly
    The file name of the assembly with the entry point. Without it only the closure is checked.

.PARAMETER EntryType
    The full name of the type of the entry point.
#>
param (
    [Parameter(Mandatory = $true)]
    [string]$Directory,

    [Parameter(Mandatory = $true)]
    [string]$RuntimePath,

    [string]$EntryAssembly = "",
    [string]$EntryType = ""
)

$ErrorActionPreference = "Stop"

$code = @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Reflection.Metadata;
using System.Reflection.Metadata.Ecma335;
using System.Reflection.PortableExecutable;
using System.Runtime.InteropServices;
using System.Runtime.Loader;

public sealed class NodePackageCheckContext : AssemblyLoadContext
{
    private readonly Dictionary<string, string> paths;

    public NodePackageCheckContext(Dictionary<string, string> paths) : base("Package") { this.paths = paths; }

    protected override Assembly Load(AssemblyName assemblyName)
    {
        string name = string.IsNullOrEmpty(assemblyName.CultureName) ? assemblyName.Name : assemblyName.CultureName + "/" + assemblyName.Name;
        return paths.TryGetValue(name, out string path) ? LoadFromAssemblyPath(path) : null;
    }
}

public static class NodePackageCheck
{
    public static List<string> Errors = new List<string>();
    public static List<string> Warnings = new List<string>();

    public static Dictionary<string, Version> Framework(string directory)
    {
        Dictionary<string, Version> result = new Dictionary<string, Version>(StringComparer.OrdinalIgnoreCase);
        foreach (string path in Directory.GetFiles(directory, "*.dll"))
        {
            try { result[Path.GetFileNameWithoutExtension(path)] = AssemblyName.GetAssemblyName(path).Version; }
            catch (BadImageFormatException) { }
        }
        return result;
    }

    public static void Run(string directory, string runtimePath, string entryAssembly, string entryType, Dictionary<string, Version> core, Dictionary<string, Version> web, Dictionary<string, Version> desktop)
    {
        const string runtime = "DiGi.Node.Runtime";
        string lib = Path.Combine(directory, "lib");
        Dictionary<string, string> paths = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        HashSet<string> natives = new HashSet<string>(Directory.GetFiles(directory, "*.dll", SearchOption.AllDirectories).Select(Path.GetFileNameWithoutExtension), StringComparer.OrdinalIgnoreCase);
        foreach (string path in Directory.GetFiles(lib, "*.dll", SearchOption.AllDirectories))
        {
            string folder = Path.GetFileName(Path.GetDirectoryName(path));
            string name = Path.GetFileNameWithoutExtension(path);
            paths[path.EndsWith(".resources.dll", StringComparison.OrdinalIgnoreCase) ? folder + "/" + name : name] = path;
        }

        Dictionary<string, Version> versions = paths.Where(x => !x.Key.Contains('/')).ToDictionary(x => x.Key, x => AssemblyName.GetAssemblyName(x.Value).Version, StringComparer.OrdinalIgnoreCase);
        versions[runtime] = AssemblyName.GetAssemblyName(runtimePath).Version;

        foreach (KeyValuePair<string, string> pair in paths.OrderBy(x => x.Key, StringComparer.OrdinalIgnoreCase))
        {
            using FileStream stream = File.OpenRead(pair.Value);
            using PEReader peReader = new PEReader(stream);
            MetadataReader reader = peReader.GetMetadataReader();
            foreach (AssemblyReferenceHandle handle in reader.AssemblyReferences)
            {
                AssemblyReference reference = reader.GetAssemblyReference(handle);
                string name = reader.GetString(reference.Name);
                if (versions.TryGetValue(name, out Version version))
                {
                    if (version < reference.Version)
                    {
                        Warnings.Add(pair.Key + " was built with " + name + " " + reference.Version + ", the package has " + version);
                    }
                    continue;
                }

                if (core.TryGetValue(name, out version) && version >= reference.Version)
                {
                    continue;
                }

                string framework = web.ContainsKey(name) ? "Microsoft.AspNetCore.App" : desktop.ContainsKey(name) ? "Microsoft.WindowsDesktop.App" : null;
                Errors.Add(framework != null
                    ? pair.Key + " needs " + name + " of " + framework + ", which no node has"
                    : version != null
                    ? pair.Key + " needs " + name + " " + reference.Version + ", .NET has " + version
                    : pair.Key + " needs " + name + " " + reference.Version + ", which is not in the package");
            }

            for (int i = 1; i <= reader.GetTableRowCount(TableIndex.ModuleRef); i++)
            {
                string name = reader.GetString(reader.GetModuleReference(MetadataTokens.ModuleReferenceHandle(i)).Name);
                string bare = name.EndsWith(".dll", StringComparison.OrdinalIgnoreCase) ? name.Substring(0, name.Length - 4) : name;
                if (bare.Length > 0 && !natives.Contains(bare) && !bare.StartsWith("api-ms-", StringComparison.OrdinalIgnoreCase) && !File.Exists(Path.Combine(Environment.SystemDirectory, bare + ".dll")))
                {
                    Warnings.Add(pair.Key + " may call the native library " + name + ", which is not in the package");
                }
            }
        }

        if (Errors.Count > 0)
        {
            return;
        }

        // The contract belongs to the worker's own context there, and to the default one here.
        Assembly contract = AssemblyLoadContext.Default.LoadFromAssemblyPath(Path.GetFullPath(runtimePath));
        NodePackageCheckContext context = new NodePackageCheckContext(paths);
        foreach (KeyValuePair<string, string> pair in paths.Where(x => !x.Key.Contains('/')))
        {
            try
            {
                context.LoadFromAssemblyPath(pair.Value).GetTypes();
            }
            catch (ReflectionTypeLoadException exception)
            {
                Errors.Add(pair.Key + " does not load: " + string.Join("; ", exception.LoaderExceptions.Where(x => x != null).Select(x => x.Message).Distinct().Take(3)));
            }
            catch (Exception exception)
            {
                Errors.Add(pair.Key + " does not load: " + exception.Message);
            }
        }

        if (Errors.Count > 0 || string.IsNullOrEmpty(entryAssembly))
        {
            return;
        }

        if (!paths.TryGetValue(Path.GetFileNameWithoutExtension(entryAssembly), out string path_Entry) || !string.Equals(Path.GetFileName(path_Entry), entryAssembly, StringComparison.Ordinal))
        {
            Errors.Add("The assembly of the entry point, " + entryAssembly + ", is not in the package");
            return;
        }

        Type type = context.LoadFromAssemblyPath(path_Entry).GetType(entryType, false);
        if (type == null)
        {
            Errors.Add("The entry point " + entryType + " is not in " + entryAssembly);
        }
        else if (!contract.GetType(runtime + ".Interfaces.INodeTask", true).IsAssignableFrom(type) || type.IsAbstract || type.GetConstructor(Type.EmptyTypes) == null)
        {
            Errors.Add("The entry point " + entryType + " is no INodeTask with a public constructor without parameters");
        }
    }
}
'@

try {
    $major = [System.Environment]::Version.Major
    if ($major -ne 10) {
        throw "Packages are for .NET 10, and this PowerShell runs on .NET $major."
    }

    # The newest installed 10.0.x of each framework; the last two only to tell a forbidden reference from a missing one.
    $frameworks = @{}
    foreach ($line in & dotnet --list-runtimes) {
        if ($line -match "\A(\S+) ($major\.0\.\d+) \[(.+)\]\z") {
            $directory_Framework = Join-Path $Matches[3] $Matches[2]
            if (-not $frameworks[$Matches[1]] -or [version](Split-Path $frameworks[$Matches[1]] -Leaf) -lt [version]$Matches[2]) {
                $frameworks[$Matches[1]] = $directory_Framework
            }
        }
    }

    if (-not $frameworks["Microsoft.NETCore.App"]) {
        throw "The .NET $major runtime is not installed."
    }

    Add-Type -TypeDefinition $code -IgnoreWarnings -WarningAction SilentlyContinue
    $names = @("Microsoft.NETCore.App", "Microsoft.AspNetCore.App", "Microsoft.WindowsDesktop.App") | ForEach-Object {
        , $(if ($frameworks[$_]) { [NodePackageCheck]::Framework($frameworks[$_]) } else { [System.Collections.Generic.Dictionary[string, version]]::new() })
    }

    [NodePackageCheck]::Run((Resolve-Path -LiteralPath $Directory).ProviderPath, (Resolve-Path -LiteralPath $RuntimePath).ProviderPath, $EntryAssembly, $EntryType, $names[0], $names[1], $names[2])
}
catch {
    Write-Host "The closure check could not run. $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}

[NodePackageCheck]::Warnings | Select-Object -Unique | ForEach-Object { Write-Host "  warning: $_" -ForegroundColor Yellow }
if ([NodePackageCheck]::Errors.Count -gt 0) {
    [NodePackageCheck]::Errors | Select-Object -Unique | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }
    exit 2
}

Write-Host "  The closure is complete, with .NET $(Split-Path $frameworks["Microsoft.NETCore.App"] -Leaf)." -ForegroundColor Green
exit 0
