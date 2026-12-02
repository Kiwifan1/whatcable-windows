namespace WhatCable.Windows.App.Core.Services;

/// <summary>
/// Supplies the USB/power snapshot and display rows from the same poll.
/// </summary>
public interface ISnapshotProvider
{
    TraySnapshot GetSnapshot();
}
