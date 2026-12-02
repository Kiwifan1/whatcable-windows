using System;
using System.Collections.Generic;

namespace WhatCable.Video.Core;

/// <summary>
/// Video link diagnostic engine - determines what's limiting the video link.
/// </summary>
public static class VideoLinkDiagnostic
{
    /// <summary>
    /// Compare the observed timing with the display's advertised timing. Attribute a limit
    /// only when independent cable and source capabilities support that conclusion.
    /// </summary>
    public static VideoLinkDiagnosticResult Analyze(VideoPortSnapshot? snapshot)
    {
        var details = new List<string>();
        VideoLinkDiagnosticResult Result(VideoBottleneck bottleneck, string verdict, VideoCableClass? recommendation = null)
            => new()
            {
                Bottleneck = bottleneck,
                Verdict = verdict,
                Details = details,
                RecommendedCableClass = recommendation
            };

        VideoLinkDiagnosticResult Unknown(string observation) => Result(VideoBottleneck.Unknown,
            $"{observation} The cause is unknown. Check the selected display and refresh rate in Windows Settings > System > Display > Advanced display.");

        if (snapshot is null)
            return Unknown("No video port information available.");

        var activeMode = snapshot.ActiveMode;
        var sinkMaxMode = snapshot.SinkMaxMode;
        details.Add(activeMode is null ? "No active video signal was reported." : $"Active mode: {FormatMode(activeMode)}");
        details.Add(sinkMaxMode is null ? "No advertised display timing was reported." : $"Display maximum: {FormatMode(sinkMaxMode)}");
        if (snapshot.AdvertisedCableClass is { } cableClass)
            details.Add($"Cable class: {cableClass}");
        if (snapshot.VendorGpuLink is { } vendorLink)
            AddVendorLinkDetails(details, vendorLink);
        var gpuCaps = snapshot.SourceGpuCaps;
        if (gpuCaps != null && !string.IsNullOrEmpty(gpuCaps.Model))
            details.Add($"GPU: {gpuCaps.Vendor} {gpuCaps.Model}");

        if (activeMode is null)
        {
            return Unknown(sinkMaxMode is null
                ? "No active video signal or advertised display timing was reported."
                : "The display advertises a timing, but Windows reports no active video signal.");
        }
        if (sinkMaxMode is null)
            return Unknown("No advertised display timing is available to compare with the active mode.");
        if (!HasCompleteTiming(activeMode) || !HasCompleteTiming(sinkMaxMode))
            return Unknown("The active and advertised timings could not be fully compared.");
        if (ModesAreEquivalent(activeMode, sinkMaxMode))
        {
            return Result(VideoBottleneck.None, "The active mode matches the display's highest reported timing.");
        }

        const string differentTiming = "The active mode differs from the display's highest advertised timing.";
        if (GetCableRating(snapshot.AdvertisedCableClass, snapshot.ConnectorType) is not { } cable ||
            GetGpuBandwidthGbps(gpuCaps, snapshot.ConnectorType) is not { } gpuGbps)
        {
            return Unknown(differentTiming);
        }

        // These estimates assume uncompressed 8-bit RGB. A blanking allowance is an estimate,
        // not an observation that can disprove a rating; only the active pixels are certain.
        double activeGbps = CalculateRequiredBandwidthGbps(activeMode);
        double targetGbps = CalculateRequiredBandwidthGbps(sinkMaxMode);
        double activeFloorGbps = activeMode.PixelClockMhz is > 0 ? activeGbps : activeGbps / EstimatedBlankingFactor;
        double lowerRatingGbps = Math.Min(cable.TimingBudgetGbps, gpuGbps);
        bool activeFitsRatings = activeFloorGbps > 0 && activeFloorGbps <= lowerRatingGbps;
        bool targetExceedsRating = targetGbps > activeGbps && targetGbps > lowerRatingGbps;
        if (!activeFitsRatings || !targetExceedsRating || snapshot.VendorGpuLink?.DscEnabled == true)
            return Unknown(differentTiming);

        bool cableLimiting = targetGbps > cable.TimingBudgetGbps;
        bool gpuLimiting = targetGbps > gpuGbps;
        // A negotiated rate is not a cable rating. It can contradict a suspected cable
        // ceiling, but a slower link never supplies evidence that the cable is at its limit.
        if (cableLimiting && snapshot.VendorGpuLink?.TotalLinkBandwidthGbps > cable.RawLinkGbps)
        {
            details.Add("The negotiated link rate exceeds the nominal rate for the advertised cable class.");
            return Unknown(differentTiming);
        }
        if (cable.TimingBudgetGbps == gpuGbps)
        {
            details.Add("Both reported ratings fall below the estimate for the advertised timing; neither identifies a single bottleneck.");
            return Unknown(differentTiming);
        }

        var recommendation = cableLimiting ? RecommendCableForMode(sinkMaxMode, snapshot.ConnectorType) : null;
        if (cable.TimingBudgetGbps < gpuGbps)
        {
            details.Add(gpuLimiting ? "Both ratings fall below the estimate; the cable rating is lower."
                : "The reported GPU capability meets the estimate for this timing.");
            return Result(VideoBottleneck.Cable, "⚠ Cable class is below the estimated bandwidth for the advertised mode (uncompressed 8-bit RGB).", recommendation);
        }

        details.Add(cableLimiting ? "Both ratings fall below the estimate; the GPU rating is lower. A cable change alone would not meet the target."
            : "The advertised cable class meets the estimate for this timing.");
        return Result(VideoBottleneck.Source, "⚠ GPU capability is below the estimated bandwidth for the advertised mode (uncompressed 8-bit RGB).", recommendation);
    }

    private static string FormatMode(VideoMode mode)
    {
        string resolution = mode.WidthPx > 0 && mode.HeightPx > 0 ? $"{mode.WidthPx}×{mode.HeightPx}" : "resolution not reported";
        string refresh = HasRefreshRate(mode) ? $"{mode.RefreshRateHz:0.###}Hz" : "refresh rate not reported";
        string interlaced = mode.Interlaced ? "i" : "";
        return $"{resolution}@{refresh}{interlaced}";
    }

    private static bool HasRefreshRate(VideoMode mode) => mode.RefreshRateHz > 0 && !double.IsInfinity(mode.RefreshRateHz);

    private static bool HasCompleteTiming(VideoMode mode) => mode.WidthPx > 0 && mode.HeightPx > 0 && HasRefreshRate(mode);

    private static bool ModesAreEquivalent(VideoMode a, VideoMode b)
    {
        return a.WidthPx == b.WidthPx &&
               a.HeightPx == b.HeightPx &&
               Math.Abs(a.RefreshRateHz - b.RefreshRateHz) < 1.0 &&
               a.Interlaced == b.Interlaced;
    }

    private const double BitsPerPixelRgb8Bit = 24.0;
    private const double EstimatedBlankingFactor = 1.25;

    private static double CalculateRequiredBandwidthGbps(VideoMode mode)
    {
        if (mode.PixelClockMhz is { } clock and > 0)
        {
            // Pixel clock (MHz) × bits per pixel gives approximate link throughput in Gbps.
            return (clock * BitsPerPixelRgb8Bit) / 1000.0;
        }

        // Estimate throughput based on resolution and refresh rate.
        // Assume ~25% overhead for blanking intervals
        double pixelsPerSecond = (double)mode.WidthPx * mode.HeightPx * mode.RefreshRateHz;
        double pixelClockMhz = (pixelsPerSecond * EstimatedBlankingFactor) / 1_000_000;

        return (pixelClockMhz * BitsPerPixelRgb8Bit) / 1000.0;
    }

    private static void AddVendorLinkDetails(List<string> details, VendorGpuLinkInfo link)
    {
        string vendor = string.IsNullOrEmpty(link.Vendor) ? "Vendor GPU SDK" : link.Vendor!;

        if (link.NegotiatedLinkRateGbps is { } total and > 0)
            details.Add($"{vendor}: negotiated link rate {total:0.##} Gbps (total).");

        if (link.DpLinkRateGbps is { } dpRate and > 0)
        {
            string lanes = link.DpLaneCount is { } dpLanes and > 0 ? $" × {dpLanes} lanes" : " (lane count not reported)";
            details.Add($"{vendor}: DP link {dpRate:0.##} Gbps/lane{lanes}.");
        }

        if (link.HdmiFrlRateGbps is { } frlRate and > 0)
        {
            string lanes = link.HdmiFrlLaneCount is { } frlLanes and > 0 ? $" × {frlLanes} lanes" : " (lane count not reported)";
            details.Add($"{vendor}: HDMI FRL {frlRate:0.##} Gbps/lane{lanes}.");
        }

        if (link.ScramblingEnabled == true)
        {
            details.Add($"{vendor}: link scrambling enabled.");
        }

        if (link.DscEnabled.HasValue)
        {
            details.Add($"{vendor}: DSC {(link.DscEnabled.Value ? "enabled" : "disabled")}.");
        }
    }

    // Compare raw negotiated rates with raw ratings, and uncompressed timing estimates with
    // payload budgets after line coding (TMDS/HBR 8b/10b, FRL 16b/18b, UHBR 128b/132b).
    private static (double RawLinkGbps, double TimingBudgetGbps)? GetCableRating(VideoCableClass? cableClass, VideoConnectorType connector)
    {
        if (connector == VideoConnectorType.HDMI)
        {
            return cableClass switch
            {
                VideoCableClass.HdmiStandard => (10.2, 8.16),
                VideoCableClass.HdmiHighSpeed => (18, 14.4),
                VideoCableClass.HdmiUltraHighSpeed => (48, 42.67),
                _ => null
            };
        }
        if (connector is not (VideoConnectorType.DisplayPort or VideoConnectorType.UsbCDisplayPort or VideoConnectorType.Thunderbolt))
            return null;

        return cableClass switch
        {
            VideoCableClass.DisplayPort14 => (32.4, 25.92),
            VideoCableClass.DisplayPort20Uhbr10 => (40, 38.79),
            VideoCableClass.DisplayPort20Uhbr135 => (54, 52.36),
            VideoCableClass.DisplayPort20Uhbr20 => (80, 77.58),
            _ => null
        };
    }

    private static double? GetGpuBandwidthGbps(GpuCapabilities? gpuCaps, VideoConnectorType connectorType)
    {
        if (gpuCaps == null)
            return null;

        double? interfaceGbps = connectorType switch
        {
            VideoConnectorType.HDMI => gpuCaps.MaxHdmiGen switch
            {
                "1.4" => 8.16,
                "2.0" => 14.4,
                "2.1" => 42.67,
                _ => null
            },
            VideoConnectorType.DisplayPort or VideoConnectorType.UsbCDisplayPort => gpuCaps.MaxDisplayPortGen switch
            {
                "1.2" => 17.28,
                "1.4" => 25.92,
                "2.0" => 77.58,
                _ => null
            },
            _ => null
        };
        if (gpuCaps.MaxPixelClockMhz is { } clock and > 0)
        {
            double clockGbps = clock * BitsPerPixelRgb8Bit / 1000.0;
            return interfaceGbps is { } portGbps ? Math.Min(portGbps, clockGbps) : clockGbps;
        }
        return interfaceGbps;
    }

    private static VideoCableClass? RecommendCableForMode(VideoMode mode, VideoConnectorType connectorType)
    {
        return connectorType switch
        {
            VideoConnectorType.DisplayPort => RecommendDisplayPortCableForMode(mode),
            VideoConnectorType.UsbCDisplayPort => RecommendUsbCCableForMode(mode),
            VideoConnectorType.Thunderbolt => RecommendUsbCCableForMode(mode),
            _ => RecommendHdmiCableForMode(mode)
        };
    }

    private static VideoCableClass RecommendHdmiCableForMode(VideoMode mode)
    {
        bool is4K = mode.HeightPx >= 2160;
        bool is8K = mode.HeightPx >= 4320;
        bool highRefresh = mode.RefreshRateHz >= 120;

        if (is8K || (is4K && highRefresh))
        {
            // Need HDMI 2.1 or DP 2.0
            return VideoCableClass.HdmiUltraHighSpeed;
        }
        else if (is4K && mode.RefreshRateHz >= 60)
        {
            // Need HDMI 2.0 or DP 1.4
            return VideoCableClass.HdmiHighSpeed;
        }
        else if (is4K)
        {
            // 4K30 - HDMI 1.4 sufficient
            return VideoCableClass.HdmiStandard;
        }
        else
        {
            // 1080p or lower
            return VideoCableClass.HdmiStandard;
        }
    }

    private static VideoCableClass RecommendDisplayPortCableForMode(VideoMode mode)
    {
        bool is4K = mode.HeightPx >= 2160;
        bool is8K = mode.HeightPx >= 4320;
        bool highRefresh = mode.RefreshRateHz >= 120;

        if (is8K || (is4K && highRefresh))
        {
            return VideoCableClass.DisplayPort20Uhbr20;
        }

        return VideoCableClass.DisplayPort14;
    }

    private static VideoCableClass RecommendUsbCCableForMode(VideoMode mode)
    {
        bool is4K = mode.HeightPx >= 2160;
        bool is8K = mode.HeightPx >= 4320;
        bool highRefresh = mode.RefreshRateHz >= 120;

        if (is8K || (is4K && highRefresh))
        {
            return VideoCableClass.UsbC4Gen3;
        }

        if (is4K && mode.RefreshRateHz >= 60)
        {
            return VideoCableClass.UsbC31Gen2;
        }

        return VideoCableClass.UsbC31Gen1;
    }
}
