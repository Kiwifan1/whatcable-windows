using WhatCable.Video.Core;
using WhatCable.Windows.App.Core.Localization;
using WhatCable.Windows.App.Core.Services;
using WhatCable.Windows.App.Core.Settings;
using WhatCable.Windows.App.Core.ViewModels;
using Xunit;
using static WhatCable.Windows.App.Core.Tests.SnapshotFactory;

namespace WhatCable.Windows.App.Core.Tests;

public sealed class TrayViewModelDisplayTests
{
    private static readonly VideoMode FullHd = new() { WidthPx = 1920, HeightPx = 1080, RefreshRateHz = 60 };

    private static VideoPortReport Display(string? name, VideoConnectorType connector, VideoMode? mode, string verdict) => new()
    {
        DisplayName = name,
        Port = new() { ConnectorType = connector, ActiveMode = mode },
        Diagnostic = new() { Bottleneck = VideoBottleneck.Unknown, Verdict = verdict },
    };

    private static TrayViewModel Tray(params TraySnapshot[] polls) => new(
        new FakeSnapshotProvider(polls),
        new InMemorySettingsStore(new AppSettings { HideEmptyPorts = true }),
        new DictionaryLocalizer(new Dictionary<string, string>
        {
            [StringKeys.TrayPortsSummary] = "{0} of {1} USB ports active",
            [StringKeys.DisplayNumber] = "Screen {0}",
            [StringKeys.DisplayConnector] = "Socket: {0}",
            [StringKeys.DisplayActiveMode] = "Mode: {0}",
            [StringKeys.DisplayRefreshRate] = "{0:0.###} Hz",
            [StringKeys.DisplayUnknownRefreshRate] = "rate not reported",
            [StringKeys.DisplayVerdict] = "Assessment: {0}",
            [StringKeys.CommonUnknown] = "unreported",
        }));

    [Fact]
    public void Refresh_ShowsReportedModeAndQualifiedVerdictWithoutAVisibleUsbPort()
    {
        const string verdict = "The display advertises a higher mode; the limiting component is unknown.";
        var display = Display("Studio panel", VideoConnectorType.UsbCDisplayPort,
            FullHd with { RefreshRateHz = 59.94, Interlaced = true }, verdict);
        var vm = Tray(new TraySnapshot(Snapshot(null, Port("Unused USB port", active: false)), [display]));

        vm.Refresh();

        Assert.Empty(vm.Ports);
        Assert.Equal("0 of 1 USB ports active", vm.StatusSummary);
        Assert.True(vm.HasDisplays);
        var row = Assert.Single(vm.Displays);
        Assert.Equal("Studio panel", row.Name);
        Assert.Equal("Socket: USB-C (DisplayPort)", row.ConnectorText);
        Assert.Equal($"Mode: 1920×1080i · {59.94} Hz", row.ActiveModeText);
        Assert.Equal($"Assessment: {verdict}", row.VerdictText);
    }

    [Fact]
    public void Refresh_ReplacesSameTypeDisplaysAndClearsRemovedRows()
    {
        var first = Display("Twin", VideoConnectorType.HDMI, FullHd, "No higher mode reported.");
        var second = Display("Twin", VideoConnectorType.HDMI, FullHd with { WidthPx = 2560, HeightPx = 1440 },
            "Insufficient evidence.");
        var vm = Tray(
            new TraySnapshot(Snapshot(null, Port("USB A", active: true)), [first, second]),
            new TraySnapshot(Snapshot(null, Port("USB B", active: true)), [second]),
            new TraySnapshot(Snapshot(null), []));

        Assert.PropertyChanged(vm, nameof(vm.Displays), vm.Refresh);
        Assert.Equal("USB A", Assert.Single(vm.Ports).Name);
        Assert.Equal(new[] { "Mode: 1920×1080 · 60 Hz", "Mode: 2560×1440 · 60 Hz" },
            vm.Displays.Select(d => d.ActiveModeText));

        vm.Refresh();
        Assert.Equal("USB B", Assert.Single(vm.Ports).Name);
        var remaining = Assert.Single(vm.Displays);
        Assert.Equal("Mode: 2560×1440 · 60 Hz", remaining.ActiveModeText);
        Assert.Equal("Assessment: Insufficient evidence.", remaining.VerdictText);

        Assert.PropertyChanged(vm, nameof(vm.HasDisplays), vm.Refresh);
        Assert.Empty(vm.Displays);
        Assert.False(vm.HasDisplays);
        Assert.Empty(vm.Ports);
    }

    [Theory]
    [InlineData(VideoConnectorType.Unknown)]
    [InlineData((VideoConnectorType)99)]
    public void Refresh_LocalizesMissingDisplayFields(VideoConnectorType connector)
    {
        var vm = Tray(new TraySnapshot(Snapshot(null), [Display("  ", connector, null, " ")]));

        vm.Refresh();

        var row = Assert.Single(vm.Displays);
        Assert.Equal("Screen 1", row.Name);
        Assert.Equal("Socket: unreported", row.ConnectorText);
        Assert.Equal("Mode: unreported", row.ActiveModeText);
        Assert.Equal("Assessment: unreported", row.VerdictText);
    }

    [Theory]
    [InlineData(0)]
    [InlineData(double.NaN)]
    public void Refresh_KeepsResolutionWhenRefreshRateIsUnknown(double rate)
    {
        var display = Display("Panel", VideoConnectorType.HDMI, FullHd with { RefreshRateHz = rate }, "");
        var vm = Tray(new TraySnapshot(Snapshot(null), [display]));

        vm.Refresh();

        Assert.Equal("Mode: 1920×1080 · rate not reported", Assert.Single(vm.Displays).ActiveModeText);
    }

    [Fact]
    public void Refresh_KeepsRefreshRateWhenResolutionIsIncomplete()
    {
        var display = Display("Panel", VideoConnectorType.DisplayPort, FullHd with { HeightPx = 0 }, "");
        var vm = Tray(new TraySnapshot(Snapshot(null), [display]));

        vm.Refresh();

        Assert.Equal("Mode: unreported · 60 Hz", Assert.Single(vm.Displays).ActiveModeText);
    }
}
