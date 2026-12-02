using WhatCable.Video.Core;
using WhatCable.Windows.App.Core.Localization;
using WhatCable.Windows.App.Core.Services;

namespace WhatCable.Windows.App.Core.ViewModels;

/// <summary>A read-only display row; the verdict comes from the report, not from mode or connector heuristics.</summary>
public sealed class DisplayViewModel
{
    internal DisplayViewModel(TrayDisplay display, int number, ILocalizer localizer)
    {
        var unknown = localizer.Get(StringKeys.CommonUnknown);
        Name = string.IsNullOrWhiteSpace(display.Name)
            ? localizer.Format(StringKeys.DisplayNumber, number)
            : display.Name;
        var connector = display.Connector switch
        {
            VideoConnectorType.UsbCDisplayPort => "USB-C (DisplayPort)",
            VideoConnectorType.Unknown => unknown,
            var type when Enum.IsDefined(type) => type.ToString(),
            _ => unknown,
        };
        ConnectorText = localizer.Format(StringKeys.DisplayConnector, connector);
        ActiveModeText = localizer.Format(StringKeys.DisplayActiveMode, FormatMode(display.ActiveMode, localizer, unknown));
        VerdictText = localizer.Format(StringKeys.DisplayVerdict,
            string.IsNullOrWhiteSpace(display.Verdict) ? unknown : display.Verdict);
    }

    public string Name { get; }
    public string ConnectorText { get; }
    public string ActiveModeText { get; }
    public string VerdictText { get; }

    private static string FormatMode(VideoMode? mode, ILocalizer localizer, string unknown)
    {
        if (mode is null) return unknown;

        var hasResolution = mode.WidthPx > 0 && mode.HeightPx > 0;
        var hasRefresh = double.IsFinite(mode.RefreshRateHz) && mode.RefreshRateHz > 0;
        if (!hasResolution && !hasRefresh) return unknown;

        var resolution = hasResolution
            ? $"{mode.WidthPx}×{mode.HeightPx}{(mode.Interlaced ? "i" : "")}"
            : unknown;
        var refresh = hasRefresh
            ? localizer.Format(StringKeys.DisplayRefreshRate, mode.RefreshRateHz)
            : localizer.Get(StringKeys.DisplayUnknownRefreshRate);
        return $"{resolution} · {refresh}";
    }
}
