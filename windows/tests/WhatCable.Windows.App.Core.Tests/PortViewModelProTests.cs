using WhatCable.Windows.App.Core.Localization;
using WhatCable.Windows.App.Core.Pro;
using WhatCable.Windows.App.Core.ViewModels;
using WhatCable.Core;
using Xunit;

namespace WhatCable.Windows.App.Core.Tests;

public sealed class PortViewModelProTests
{
    private static ILocalizer Localizer() => new DictionaryLocalizer(new Dictionary<string, string>
    {
        [StringKeys.TrayNothingConnected] = "Nothing connected",
    });

    [Fact]
    public void NonUcsiPort_NoPinDiagram()
    {
        var port = SnapshotFactory.Port("Port 1", active: true);
        var vm = new PortViewModel(port, Localizer(), proUnlocked: true);

        Assert.False(vm.SupportsPinDiagram);
        Assert.False(vm.ShowPinDiagram);
        Assert.False(vm.ShowPinDiagramUpsell);
    }

    [Theory]
    [InlineData(UcsiUnavailableReasons.NotSupported)]
    [InlineData(UcsiUnavailableReasons.TransportUnavailable)]
    public void UnavailablePort_PreservesReasonAndDoesNotAdvertiseProDiagram(string reason)
    {
        var port = SnapshotFactory.Port("USB Host Controller", active: true) with { UnavailableReason = reason };
        var unlocked = new PortViewModel(port, Localizer(), proUnlocked: true);
        var locked = new PortViewModel(port, Localizer(), proUnlocked: false);

        Assert.True(unlocked.IsUnavailable);
        Assert.Equal(reason, unlocked.UnavailableReason);
        Assert.Equal(reason, unlocked.PinDiagramUnavailableReason);
        Assert.False(unlocked.ShowPinDiagram);
        Assert.False(locked.SupportsPinDiagram);
        Assert.False(locked.ShowPinDiagramUpsell);
    }

    [Fact]
    public void ConnectorWithoutStatus_DoesNotClaimNothingAttachedOrUpsellPins()
    {
        var payload = System.Text.Json.JsonSerializer.SerializeToElement(new { versionBcd = 0x0200 });
        var port = UcsiJson.Port("USB-C Connector 1", false, payload);
        var unlocked = new PortViewModel(port, Localizer(), proUnlocked: true);

        Assert.Equal(UcsiUnavailableReasons.ConnectorDataUnavailable, unlocked.PinDiagramUnavailableReason);
        Assert.False(unlocked.ShowPinDiagram);
        Assert.False(new PortViewModel(port, Localizer()).ShowPinDiagramUpsell);
    }

    [Fact]
    public void UcsiPort_ProLocked_ShowsUpsellNoDiagram()
    {
        var port = UcsiJson.Port("Port 1", true, UcsiJson.Build(connected: true, usb3: true));
        var vm = new PortViewModel(port, Localizer(), proUnlocked: false);

        Assert.True(vm.SupportsPinDiagram);
        Assert.False(vm.ShowPinDiagram);
        Assert.True(vm.ShowPinDiagramUpsell);
        Assert.Null(vm.PinDiagramSvg);
    }

    [Fact]
    public void UcsiPort_ProUnlocked_RendersDiagram()
    {
        var port = UcsiJson.Port("Port 1", true, UcsiJson.Build(connected: true, usb3: true));
        var vm = new PortViewModel(port, Localizer(), proUnlocked: true);

        Assert.True(vm.ShowPinDiagram);
        Assert.False(vm.ShowPinDiagramUpsell);
        Assert.NotNull(vm.PinDiagramSvg);
        Assert.Contains("<svg", vm.PinDiagramSvg);
    }

    [Fact]
    public void UcsiPort_ProUnlocked_NotConnected_ReportsUnavailableReason()
    {
        var port = UcsiJson.Port("Port 1", false, UcsiJson.Build(connected: false));
        var vm = new PortViewModel(port, Localizer(), proUnlocked: true);

        Assert.False(vm.ShowPinDiagram);
        Assert.Equal(PinDiagramRenderer.ReasonNotConnected, vm.PinDiagramUnavailableReason);
    }
}
