using WhatCable.Core;
using WhatCable.Video.Core;

namespace WhatCable.Windows.App.Core.Services;

/// <summary>USB/power and display data from one poll, without a dependency on the Windows backend.</summary>
public sealed class TraySnapshot(Snapshot snapshot, IReadOnlyList<VideoPortReport> video)
{
    public Snapshot Snapshot { get; } = snapshot;

    // Keep one row per reported display, not per connector type or USB port. The tray
    // needs neither the raw EDID nor a second diagnosis of the link.
    public IReadOnlyList<TrayDisplay> Displays { get; } = video.Select(v => new TrayDisplay(
        v.DisplayName, v.Port.ConnectorType, v.Port.ActiveMode, v.Diagnostic.Verdict)).ToList().AsReadOnly();
}

public sealed record TrayDisplay(string? Name, VideoConnectorType Connector, VideoMode? ActiveMode, string Verdict);
