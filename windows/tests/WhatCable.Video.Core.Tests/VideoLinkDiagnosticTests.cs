using Xunit;

namespace WhatCable.Video.Core.Tests;

public sealed class VideoLinkDiagnosticTests
{
    [Fact]
    public void Analyze_NullSnapshot_ReturnsUnknown()
    {
        var diagnostic = VideoLinkDiagnostic.Analyze(null);

        Assert.NotNull(diagnostic);
        Assert.Equal(VideoBottleneck.Unknown, diagnostic.Bottleneck);
        Assert.Contains("No video port information available", diagnostic.Verdict);
    }

    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public void Analyze_NoActiveSignal_ReportsMissingSignalNotCableFault(bool hasAdvertisedMode)
    {
        var snapshot = new VideoPortSnapshot
        {
            ConnectorType = VideoConnectorType.HDMI,
            ActiveMode = null,
            SinkMaxMode = hasAdvertisedMode
                ? new VideoMode { WidthPx = 3840, HeightPx = 2160, RefreshRateHz = 60 }
                : null
        };

        var diagnostic = VideoLinkDiagnostic.Analyze(snapshot);

        AssertInconclusive(diagnostic);
        Assert.Contains("no active", diagnostic.Verdict, StringComparison.OrdinalIgnoreCase);
        if (hasAdvertisedMode)
        {
            Assert.Contains(diagnostic.Details, d => d.Contains("3840×2160@60Hz"));
            Assert.Contains("advertis", diagnostic.Verdict, StringComparison.OrdinalIgnoreCase);
        }
    }

    [Fact]
    public void Analyze_MatchingTimings_ReportsMatchWithoutCertifyingCable()
    {
        var mode = new VideoMode { WidthPx = 1920, HeightPx = 1080, RefreshRateHz = 60 };
        var snapshot = new VideoPortSnapshot
        {
            ConnectorType = VideoConnectorType.HDMI,
            ActiveMode = mode,
            SinkMaxMode = mode,
            AdvertisedCableClass = VideoCableClass.HdmiStandard
        };

        var diagnostic = VideoLinkDiagnostic.Analyze(snapshot);

        Assert.NotNull(diagnostic);
        Assert.Equal(VideoBottleneck.None, diagnostic.Bottleneck);
        Assert.Contains("highest reported timing", diagnostic.Verdict);
        Assert.Null(diagnostic.RecommendedCableClass);
    }

    [Theory]
    [InlineData(VideoCableClass.UsbC31Gen1)]
    [InlineData(VideoCableClass.UsbC31Gen2)]
    [InlineData(VideoCableClass.UsbC4Gen3)]
    public void Analyze_UsbDataClassIsNotAnIndependentDisplayPortLinkRating(VideoCableClass dataClass)
    {
        var result = VideoLinkDiagnostic.Analyze(new VideoPortSnapshot
        {
            ConnectorType = VideoConnectorType.UsbCDisplayPort,
            ActiveMode = new VideoMode { WidthPx = 1920, HeightPx = 1080, RefreshRateHz = 60 },
            SinkMaxMode = new VideoMode { WidthPx = 7680, HeightPx = 4320, RefreshRateHz = 120 },
            AdvertisedCableClass = dataClass,
            SourceGpuCaps = new GpuCapabilities { MaxDisplayPortGen = "2.0" },
        });
        AssertInconclusive(result);
    }

    [Fact]
    public void Analyze_CableLimiting_ReturnsCableBottleneck()
    {
        var snapshot = new VideoPortSnapshot
        {
            ConnectorType = VideoConnectorType.HDMI,
            ActiveMode = new VideoMode { WidthPx = 3840, HeightPx = 2160, RefreshRateHz = 30 },
            SinkMaxMode = new VideoMode { WidthPx = 3840, HeightPx = 2160, RefreshRateHz = 120 },
            AdvertisedCableClass = VideoCableClass.HdmiStandard, // HDMI 1.4 - max 4K30
            SourceGpuCaps = new GpuCapabilities { MaxHdmiGen = "2.1" } // GPU supports HDMI 2.1
        };

        var diagnostic = VideoLinkDiagnostic.Analyze(snapshot);

        Assert.NotNull(diagnostic);
        Assert.Equal(VideoBottleneck.Cable, diagnostic.Bottleneck);
        Assert.Contains("Cable class", diagnostic.Verdict);
        Assert.Contains("advertised mode", diagnostic.Verdict);
        Assert.Equal(VideoCableClass.HdmiUltraHighSpeed, diagnostic.RecommendedCableClass);
    }

    [Theory]
    [InlineData(600.0, VideoCableClass.HdmiHighSpeed)]
    [InlineData(600.01, VideoCableClass.HdmiUltraHighSpeed)]
    [InlineData(1777.9166666666667, VideoCableClass.HdmiUltraHighSpeed)]
    [InlineData(1778.0, null)]
    public void Analyze_HdmiRecommendationUsesPixelClockBudget(double pixelClockMhz, VideoCableClass? expected)
    {
        var diagnostic = VideoLinkDiagnostic.Analyze(new VideoPortSnapshot
        {
            ConnectorType = VideoConnectorType.HDMI,
            ActiveMode = new VideoMode { WidthPx = 1920, HeightPx = 1080, RefreshRateHz = 60 },
            SinkMaxMode = new VideoMode { WidthPx = 2560, HeightPx = 1440, RefreshRateHz = 144, PixelClockMhz = pixelClockMhz },
            AdvertisedCableClass = VideoCableClass.HdmiStandard,
            SourceGpuCaps = new GpuCapabilities { MaxHdmiGen = "2.1" }
        });

        Assert.Equal(VideoBottleneck.Cable, diagnostic.Bottleneck);
        Assert.Equal(expected, diagnostic.RecommendedCableClass);
    }

    [Fact]
    public void Analyze_Hdmi1440p144RecommendationUsesEstimatedBandwidth()
    {
        var diagnostic = VideoLinkDiagnostic.Analyze(new VideoPortSnapshot
        {
            ConnectorType = VideoConnectorType.HDMI,
            ActiveMode = new VideoMode { WidthPx = 1920, HeightPx = 1080, RefreshRateHz = 60 },
            SinkMaxMode = new VideoMode { WidthPx = 2560, HeightPx = 1440, RefreshRateHz = 144 },
            AdvertisedCableClass = VideoCableClass.HdmiHighSpeed,
            SourceGpuCaps = new GpuCapabilities { MaxHdmiGen = "2.1" }
        });

        Assert.Equal(VideoBottleneck.Cable, diagnostic.Bottleneck);
        Assert.Equal(VideoCableClass.HdmiUltraHighSpeed, diagnostic.RecommendedCableClass);
    }

    [Theory]
    [InlineData(VideoConnectorType.DisplayPort, 1616.25, VideoCableClass.DisplayPort20Uhbr10)]
    [InlineData(VideoConnectorType.UsbCDisplayPort, 1616.26, VideoCableClass.DisplayPort20Uhbr135)]
    [InlineData(VideoConnectorType.DisplayPort, 2181.67, VideoCableClass.DisplayPort20Uhbr20)]
    [InlineData(VideoConnectorType.DisplayPort, 3232.51, null)]
    public void Analyze_DisplayPortRecommendationUsesPayloadBudget(
        VideoConnectorType connector, double pixelClockMhz, VideoCableClass? expected)
    {
        var diagnostic = VideoLinkDiagnostic.Analyze(new VideoPortSnapshot
        {
            ConnectorType = connector,
            ActiveMode = new VideoMode { WidthPx = 1920, HeightPx = 1080, RefreshRateHz = 60 },
            SinkMaxMode = new VideoMode { WidthPx = 3840, HeightPx = 2160, RefreshRateHz = 120, PixelClockMhz = pixelClockMhz },
            AdvertisedCableClass = VideoCableClass.DisplayPort14,
            SourceGpuCaps = new GpuCapabilities { MaxDisplayPortGen = "2.0" }
        });

        Assert.Equal(VideoBottleneck.Cable, diagnostic.Bottleneck);
        Assert.Equal(expected, diagnostic.RecommendedCableClass);
    }

    [Fact]
    public void Analyze_GpuLimiting_ReturnsSourceBottleneck()
    {
        var snapshot = new VideoPortSnapshot
        {
            ConnectorType = VideoConnectorType.HDMI,
            ActiveMode = new VideoMode { WidthPx = 3840, HeightPx = 2160, RefreshRateHz = 60 },
            SinkMaxMode = new VideoMode { WidthPx = 3840, HeightPx = 2160, RefreshRateHz = 120 },
            AdvertisedCableClass = VideoCableClass.HdmiUltraHighSpeed, // HDMI 2.1 cable
            SourceGpuCaps = new GpuCapabilities { MaxHdmiGen = "2.0" } // GPU only supports HDMI 2.0
        };

        var diagnostic = VideoLinkDiagnostic.Analyze(snapshot);

        Assert.NotNull(diagnostic);
        Assert.Equal(VideoBottleneck.Source, diagnostic.Bottleneck);
        Assert.Contains("GPU", diagnostic.Verdict);
        Assert.Contains("advertised mode", diagnostic.Verdict);
        Assert.Null(diagnostic.RecommendedCableClass);
    }

    [Fact]
    public void Analyze_MissingAdvertisedTiming_ReportsActiveModeWithoutAttribution()
    {
        var snapshot = new VideoPortSnapshot
        {
            ConnectorType = VideoConnectorType.HDMI,
            ActiveMode = new VideoMode { WidthPx = 1920, HeightPx = 1080, RefreshRateHz = 60 }
        };

        var diagnostic = VideoLinkDiagnostic.Analyze(snapshot);

        AssertInconclusive(diagnostic);
        Assert.Contains(diagnostic.Details, d => d.Contains("1920×1080@60Hz"));
        Assert.Contains("advertis", diagnostic.Verdict, StringComparison.OrdinalIgnoreCase);
    }

    [Fact]
    public void Analyze_MissingRefreshRates_AreNotAnObservedModeMatch()
    {
        // Windows reports zero when the refresh-rate denominator is unavailable.
        var partial = new VideoMode { WidthPx = 1920, HeightPx = 1080 };
        var diagnostic = VideoLinkDiagnostic.Analyze(new VideoPortSnapshot { ActiveMode = partial, SinkMaxMode = partial });

        AssertInconclusive(diagnostic);
        Assert.Contains(diagnostic.Details, d => d.Contains("1920×1080") && d.Contains("refresh rate not reported"));
    }

    [Fact]
    public void Analyze_1080pMode_HdmiStandardSufficient()
    {
        var snapshot = new VideoPortSnapshot
        {
            ConnectorType = VideoConnectorType.HDMI,
            ActiveMode = new VideoMode { WidthPx = 1920, HeightPx = 1080, RefreshRateHz = 60 },
            SinkMaxMode = new VideoMode { WidthPx = 1920, HeightPx = 1080, RefreshRateHz = 60 }
        };

        var diagnostic = VideoLinkDiagnostic.Analyze(snapshot);

        Assert.NotNull(diagnostic);
        // For 1080p60, HDMI Standard (1.4) is sufficient
        Assert.True(diagnostic.RecommendedCableClass == null ||
                   diagnostic.RecommendedCableClass == VideoCableClass.HdmiStandard);
    }

    [Fact]
    public void Analyze_DisplayPortUHBR_SupportsHighBandwidth()
    {
        var snapshot = new VideoPortSnapshot
        {
            ConnectorType = VideoConnectorType.DisplayPort,
            ActiveMode = new VideoMode { WidthPx = 7680, HeightPx = 4320, RefreshRateHz = 60 },
            SinkMaxMode = new VideoMode { WidthPx = 7680, HeightPx = 4320, RefreshRateHz = 60 },
            AdvertisedCableClass = VideoCableClass.DisplayPort20Uhbr20
        };

        var diagnostic = VideoLinkDiagnostic.Analyze(snapshot);

        Assert.NotNull(diagnostic);
        // Should be optimal with DP 2.0 UHBR20 for 8K60
        Assert.Equal(VideoBottleneck.None, diagnostic.Bottleneck);
    }

    [Fact]
    public void Analyze_DisplayPortBothLimiting_NoCableMeetsTarget()
    {
        var snapshot = new VideoPortSnapshot
        {
            ConnectorType = VideoConnectorType.DisplayPort,
            ActiveMode = new VideoMode { WidthPx = 3840, HeightPx = 2160, RefreshRateHz = 60, PixelClockMhz = 594.0 },
            SinkMaxMode = new VideoMode { WidthPx = 7680, HeightPx = 4320, RefreshRateHz = 120, PixelClockMhz = 4752.0 },
            AdvertisedCableClass = VideoCableClass.DisplayPort20Uhbr20,
            SourceGpuCaps = new GpuCapabilities { Vendor = "AMD", Model = "Radeon RX 7900 XTX", MaxPixelClockMhz = 1500.0 }
        };

        var diagnostic = VideoLinkDiagnostic.Analyze(snapshot);

        Assert.NotNull(diagnostic);
        Assert.Equal(VideoBottleneck.Source, diagnostic.Bottleneck);
        Assert.Null(diagnostic.RecommendedCableClass);
    }

    [Fact]
    public void Analyze_IncludesActiveAndMaxModeInDetails()
    {
        var snapshot = new VideoPortSnapshot
        {
            ConnectorType = VideoConnectorType.HDMI,
            ActiveMode = new VideoMode { WidthPx = 1920, HeightPx = 1080, RefreshRateHz = 60 },
            SinkMaxMode = new VideoMode { WidthPx = 3840, HeightPx = 2160, RefreshRateHz = 60 }
        };

        var diagnostic = VideoLinkDiagnostic.Analyze(snapshot);

        Assert.NotNull(diagnostic);
        Assert.NotEmpty(diagnostic.Details);
        Assert.Contains(diagnostic.Details, d => d.Contains("1920×1080"));
        Assert.Contains(diagnostic.Details, d => d.Contains("3840×2160"));
    }

    [Theory]
    [InlineData(null, null)]                                  // EDID and active timing only
    [InlineData(VideoCableClass.HdmiUltraHighSpeed, null)]    // one known rating with headroom
    [InlineData(VideoCableClass.HdmiHighSpeed, null)]         // cable rating below target, source unknown
    [InlineData(null, "2.0")]                                 // source rating below target, cable unknown
    [InlineData(VideoCableClass.HdmiUltraHighSpeed, "2.1")]   // both have headroom; intent still unknown
    public void Analyze_LowerTimingWithoutConclusiveRatings_ReportsBothTimings(
        VideoCableClass? cableClass, string? hdmiGeneration)
    {
        const double activeHz = 59.94;
        var snapshot = new VideoPortSnapshot
        {
            ConnectorType = VideoConnectorType.HDMI,
            ActiveMode = new VideoMode { WidthPx = 3840, HeightPx = 2160, RefreshRateHz = activeHz },
            SinkMaxMode = new VideoMode { WidthPx = 3840, HeightPx = 2160, RefreshRateHz = 120 },
            AdvertisedCableClass = cableClass,
            SourceGpuCaps = hdmiGeneration is null ? null : new GpuCapabilities { MaxHdmiGen = hdmiGeneration }
        };

        var diagnostic = VideoLinkDiagnostic.Analyze(snapshot);

        AssertInconclusive(diagnostic);
        Assert.Contains(diagnostic.Details, d => d.Contains($"3840×2160@{activeHz}Hz"));
        Assert.Contains(diagnostic.Details, d => d.Contains("3840×2160@120Hz"));
        Assert.Contains("advertis", diagnostic.Verdict, StringComparison.OrdinalIgnoreCase);
    }

    [Theory]
    [InlineData(20.0, 4)]    // more bandwidth than the advertised timing needs
    [InlineData(5.4, 2)]     // less bandwidth than the advertised timing needs
    [InlineData(8.1, null)]  // per-lane rate only
    public void Analyze_NegotiatedRateAlone_ReportsLinkNotCause(double rate, int? lanes)
    {
        var snapshot = new VideoPortSnapshot
        {
            ConnectorType = VideoConnectorType.DisplayPort,
            ActiveMode = new VideoMode { WidthPx = 1920, HeightPx = 1080, RefreshRateHz = 60 },
            SinkMaxMode = new VideoMode { WidthPx = 3840, HeightPx = 2160, RefreshRateHz = 120 },
            VendorGpuLink = new VendorGpuLinkInfo
            {
                Vendor = "NVIDIA",
                DpLinkRateGbps = rate,
                DpLaneCount = lanes
            }
        };

        var diagnostic = VideoLinkDiagnostic.Analyze(snapshot);

        AssertInconclusive(diagnostic);
        var link = Assert.Single(diagnostic.Details, d => d.Contains("NVIDIA"));
        Assert.Contains($"{rate:0.##} Gbps/lane", link);
        if (lanes.HasValue)
            Assert.Contains($"{lanes} lanes", link);
        else
            Assert.Contains("lane count not reported", link);
    }

    [Fact]
    public void Analyze_ReportedAggregateRate_PreservesVendorObservation()
    {
        var snapshot = new VideoPortSnapshot
        {
            ConnectorType = VideoConnectorType.DisplayPort,
            ActiveMode = new VideoMode { WidthPx = 1920, HeightPx = 1080, RefreshRateHz = 60 },
            SinkMaxMode = new VideoMode { WidthPx = 3840, HeightPx = 2160, RefreshRateHz = 120 },
            VendorGpuLink = new VendorGpuLinkInfo
            {
                Vendor = "AMD",
                NegotiatedLinkRateGbps = 40
            }
        };

        var diagnostic = VideoLinkDiagnostic.Analyze(snapshot);

        AssertInconclusive(diagnostic);
        Assert.Contains(diagnostic.Details, d => d.Contains("AMD") && d.Contains("40 Gbps"));
    }

    [Theory]
    [InlineData(10.8, false, VideoBottleneck.Cable)]    // independent ratings, not the low negotiated rate
    [InlineData(32.4, false, VideoBottleneck.Cable)]    // compare raw with raw, not payload
    [InlineData(40.0, false, VideoBottleneck.Unknown)]  // observed link exceeds the reported cable rating
    [InlineData(32.4, true, VideoBottleneck.Unknown)]   // uncompressed estimate doesn't explain DSC
    public void Analyze_IndependentRatingsMustAgreeWithObservedLink(double rawRate, bool dsc, VideoBottleneck expected)
    {
        var diagnostic = VideoLinkDiagnostic.Analyze(new VideoPortSnapshot
        {
            ConnectorType = VideoConnectorType.DisplayPort,
            ActiveMode = new VideoMode { WidthPx = 1920, HeightPx = 1080, RefreshRateHz = 60 },
            SinkMaxMode = new VideoMode { WidthPx = 3840, HeightPx = 2160, RefreshRateHz = 120 },
            AdvertisedCableClass = VideoCableClass.DisplayPort14,
            SourceGpuCaps = new GpuCapabilities { MaxDisplayPortGen = "2.0" },
            VendorGpuLink = new VendorGpuLinkInfo { NegotiatedLinkRateGbps = rawRate, DscEnabled = dsc }
        });

        Assert.Equal(expected, diagnostic.Bottleneck);
        if (expected == VideoBottleneck.Unknown)
            AssertInconclusive(diagnostic);
        else
            Assert.Equal(VideoCableClass.DisplayPort20Uhbr10, diagnostic.RecommendedCableClass);
    }

    [Fact]
    public void Analyze_EqualCableAndSourceInterfaceLimits_DoesNotPickPrimary()
    {
        var diagnostic = VideoLinkDiagnostic.Analyze(new VideoPortSnapshot
        {
            ConnectorType = VideoConnectorType.HDMI,
            ActiveMode = new VideoMode { WidthPx = 1920, HeightPx = 1080, RefreshRateHz = 60 },
            SinkMaxMode = new VideoMode { WidthPx = 3840, HeightPx = 2160, RefreshRateHz = 120 },
            AdvertisedCableClass = VideoCableClass.HdmiHighSpeed,
            SourceGpuCaps = new GpuCapabilities { MaxHdmiGen = "2.0", MaxPixelClockMhz = 2000 }
        });

        AssertInconclusive(diagnostic);
        Assert.Contains(diagnostic.Details, d => d.Contains("Both reported ratings fall below"));
    }

    [Theory]
    [InlineData(VideoConnectorType.HDMI, VideoCableClass.DisplayPort14)]
    [InlineData(VideoConnectorType.DisplayPort, VideoCableClass.HdmiHighSpeed)]
    [InlineData(VideoConnectorType.Unknown, VideoCableClass.HdmiStandard)]
    public void Analyze_CableRatingNotApplicableToPort_DoesNotRecommendHardware(VideoConnectorType connector, VideoCableClass rating)
    {
        var diagnostic = VideoLinkDiagnostic.Analyze(new VideoPortSnapshot
        {
            ConnectorType = connector,
            ActiveMode = new VideoMode { WidthPx = 1920, HeightPx = 1080, RefreshRateHz = 60 },
            SinkMaxMode = new VideoMode { WidthPx = 3840, HeightPx = 2160, RefreshRateHz = 120 },
            AdvertisedCableClass = rating,
            SourceGpuCaps = new GpuCapabilities { MaxPixelClockMhz = 2000 }
        });

        AssertInconclusive(diagnostic);
    }

    [Fact]
    public void TotalLinkBandwidthGbps_DerivesFromDpAndHdmiFields()
    {
        Assert.Equal(32.4, new VendorGpuLinkInfo { DpLinkRateGbps = 8.1, DpLaneCount = 4 }.TotalLinkBandwidthGbps);
        Assert.Equal(48.0, new VendorGpuLinkInfo { HdmiFrlRateGbps = 12.0, HdmiFrlLaneCount = 4 }.TotalLinkBandwidthGbps);
        Assert.Equal(40.0, new VendorGpuLinkInfo
        {
            NegotiatedLinkRateGbps = 40.0, DpLinkRateGbps = 8.1, DpLaneCount = 4
        }.TotalLinkBandwidthGbps);
        Assert.Null(new VendorGpuLinkInfo { Vendor = "Intel" }.TotalLinkBandwidthGbps);
    }

    [Theory]
    [InlineData(null)]
    [InlineData(0)]
    public void TotalLinkBandwidthGbps_MissingLaneCount_DoesNotInventAggregate(int? lanes)
    {
        Assert.Null(new VendorGpuLinkInfo
        {
            DpLinkRateGbps = 5.4, DpLaneCount = lanes, HdmiFrlLaneCount = 4
        }.TotalLinkBandwidthGbps);
        Assert.Null(new VendorGpuLinkInfo
        {
            HdmiFrlRateGbps = 6.0, HdmiFrlLaneCount = lanes, DpLaneCount = 4
        }.TotalLinkBandwidthGbps);
    }

    private static void AssertInconclusive(VideoLinkDiagnosticResult diagnostic)
    {
        Assert.Equal(VideoBottleneck.Unknown, diagnostic.Bottleneck);
        Assert.Null(diagnostic.RecommendedCableClass);
        Assert.Contains("unknown", diagnostic.Verdict, StringComparison.OrdinalIgnoreCase);
        Assert.Contains("Settings > System > Display > Advanced display", diagnostic.Verdict);
        Assert.DoesNotContain(diagnostic.Details, d =>
            d.Contains("cable or source limited", StringComparison.OrdinalIgnoreCase) ||
            d.Contains("intentional", StringComparison.OrdinalIgnoreCase));
    }
}
