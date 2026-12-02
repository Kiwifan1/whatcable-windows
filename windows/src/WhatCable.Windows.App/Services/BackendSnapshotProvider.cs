using WhatCable.Windows.App.Core.Services;
using WhatCable.Windows.Backend;

namespace WhatCable.Windows.App.Services;

/// <summary>
/// <see cref="ISnapshotProvider"/> over the live Windows backend (<see cref="SnapshotBuilder"/>).
/// Collects one report for both USB/power and displays.
/// </summary>
public sealed class BackendSnapshotProvider : ISnapshotProvider
{
    public TraySnapshot GetSnapshot()
    {
        var report = SnapshotBuilder.CreateDefault().BuildReport();
        return new TraySnapshot(report.Snapshot, report.Video);
    }
}
