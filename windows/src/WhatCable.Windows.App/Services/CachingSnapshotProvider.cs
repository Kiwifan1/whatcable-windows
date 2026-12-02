using WhatCable.Windows.App.Core.Services;

namespace WhatCable.Windows.App.Services;

/// <summary>
/// Thread-safe <see cref="ISnapshotProvider"/> that caches a pre-built <see cref="TraySnapshot"/>
/// supplied by the poll loop, so both the tray ViewModel and the widget publisher share the same
/// single backend query per poll interval.
/// </summary>
internal sealed class CachingSnapshotProvider : ISnapshotProvider
{
    private volatile TraySnapshot _current = new(new(), []);

    /// <summary>Replaces the cached snapshot. Safe to call from any thread.</summary>
    public void Update(TraySnapshot snapshot) => _current = snapshot;

    /// <inheritdoc />
    public TraySnapshot GetSnapshot() => _current;
}
