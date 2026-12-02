using System.Text.Json;
using WhatCable.Core;
using WhatCable.Video.Core;
using WhatCable.Windows.Backend.Usb;

namespace WhatCable.Windows.Backend;

public static class SupportReportRenderer
{
    private static readonly JsonSerializerOptions Options = new() { WriteIndented = true };
    private static readonly HashSet<string> SpeedClasses = Enum.GetValues<UsbSpeed>()
        .Select(UsbSpeedLabels.Describe).ToHashSet(StringComparer.Ordinal);

    public static string Render(WhatCableReport report, Version appVersion)
    {
        ArgumentNullException.ThrowIfNull(report);
        ArgumentNullException.ThrowIfNull(appVersion);

        // Project only allowed fields. New fields on the diagnostic models must not become public by default.
        var summary = new
        {
            schemaVersion = 1,
            appVersion = appVersion.ToString(),
            ucsi = new { available = report.Ucsi.Available, unavailable_reason = KnownReason(report.Ucsi.UnavailableReason) },
            ports = report.Snapshot.Ports.Select((port, index) => new
            {
                ordinal = index + 1,
                connected = port.ConnectionActive,
                speedClasses = ReadSpeedClasses(port.Device),
                unavailable_reason = KnownReason(port.UnavailableReason),
            }),
            displays = report.Video.Select((display, index) => new
            {
                ordinal = index + 1,
                connector = Enum.GetName(display.Port.ConnectorType) ?? nameof(VideoConnectorType.Unknown),
                activeMode = display.Port.ActiveMode is { } mode ? new
                {
                    widthPx = mode.WidthPx,
                    heightPx = mode.HeightPx,
                    refreshRateHz = double.IsFinite(mode.RefreshRateHz) && mode.RefreshRateHz > 0 ? (double?)mode.RefreshRateHz : null,
                } : null,
                bottleneck = display.Diagnostic is { } diagnostic &&
                    (diagnostic.Bottleneck != VideoBottleneck.None || !string.IsNullOrWhiteSpace(diagnostic.Verdict))
                    ? Enum.GetName(diagnostic.Bottleneck) ?? nameof(VideoBottleneck.Unknown)
                    : nameof(VideoBottleneck.Unknown),
            }),
            thunderboltDeviceCount = report.Thunderbolt.Count,
        };
        return JsonSerializer.Serialize(summary, Options) + "\n";
    }

    private static IEnumerable<string> ReadSpeedClasses(DeviceNode? node)
    {
        if (node is null)
        {
            yield break;
        }
        if (!string.IsNullOrEmpty(node.Speed))
        {
            yield return SpeedClasses.Contains(node.Speed) ? node.Speed : UsbSpeedLabels.Describe(UsbSpeed.Unknown);
        }
        if (node.Children is not null)
        {
            foreach (var speed in node.Children.SelectMany(ReadSpeedClasses))
            {
                yield return speed;
            }
        }
    }

    private static string? KnownReason(string? reason) => reason switch
    {
        null or UcsiUnavailableReasons.NotSupported or UcsiUnavailableReasons.TransportUnavailable
            or UcsiUnavailableReasons.PortMappingUnavailable or UcsiUnavailableReasons.ConnectorDataUnavailable => reason,
        _ => "unknown",
    };
}
