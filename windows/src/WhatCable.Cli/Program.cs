using WhatCable.Windows.Backend;

namespace WhatCable.Cli;

internal static class Program
{
    private static int Main(string[] args)
    {
        if (args is [] or ["-h"] or ["--help"])
        {
            PrintUsage();
            return 0;
        }

        if (args is ["support-report"])
        {
            return RunReport(support: true);
        }

        if (args.Count(arg => arg == "snapshot") == 1 && args.All(arg => arg is "snapshot" or "--json" or "--legacy"))
        {
            return RunReport(support: false, legacy: args.Contains("--legacy"));
        }

        Console.Error.WriteLine("whatcable-cli: unknown command or option combination; no report was written.");
        PrintUsage();
        return 1;
    }

    private static int RunReport(bool support, bool legacy = false)
    {
        string output;
        try
        {
            var report = SnapshotBuilder.CreateDefault().BuildReport();
            output = support
                ? SupportReportRenderer.Render(report, typeof(Program).Assembly.GetName().Version
                    ?? throw new InvalidOperationException("Missing CLI assembly version."))
                : ReportJsonRenderer.Render(report, legacy);
        }
        catch (Exception ex)
        {
            Console.Error.WriteLine(support
                ? $"whatcable-cli: failed to build support report ({ex.GetType().Name}); no report was written."
                : $"whatcable-cli: failed to build snapshot: {ex.Message}");
            return 1;
        }

        Console.Out.Write(output);
        return 0;
    }

    private static void PrintUsage()
    {
        Console.Error.WriteLine("Usage: whatcable-cli <command> [options]");
        Console.Error.WriteLine();
        Console.Error.WriteLine("Commands:");
        Console.Error.WriteLine("  snapshot        Emit a USB/power/video snapshot as JSON.");
        Console.Error.WriteLine("  support-report  Emit a local summary without device names or persistent IDs; review before sharing.");
        Console.Error.WriteLine();
        Console.Error.WriteLine("Options for snapshot:");
        Console.Error.WriteLine("  --json      Output JSON (default).");
        Console.Error.WriteLine("  --legacy    Suppress the ucsi, video and thunderbolt sections (macOS-compatible schema).");
    }
}
