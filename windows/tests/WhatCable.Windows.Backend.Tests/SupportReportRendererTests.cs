using System.Text.Json;
using System.Text.Json.Nodes;
using WhatCable.Core;
using WhatCable.Video.Core;
using WhatCable.Windows.Backend.Thunderbolt;
using WhatCable.Windows.Backend.Ucsi;
using WhatCable.Windows.Backend.Usb;
using Xunit;

namespace WhatCable.Windows.Backend.Tests;

public sealed class SupportReportRendererTests
{
    [Fact]
    public void Render_ExportsOnlyAllowedFieldsEvenWhenTheRawReportContainsIdentifiers()
    {
        var report = new WhatCableReport
        {
            Snapshot = new Snapshot
            {
                Version = "private-build-marker",
                Ports = [new Port
                {
                    Name = "private-port-marker",
                    ConnectionActive = true,
                    UnavailableReason = UcsiUnavailableReasons.PortMappingUnavailable,
                    RawProperties = JsonSerializer.SerializeToElement(new { path = @"C:\private-path-marker" }),
                    Device = new DeviceNode { Children = [new DeviceNode
                    {
                        Name = "private-usb-marker", LocationId = "private-location-marker",
                        Speed = UsbSpeedLabels.Describe(UsbSpeed.SuperSpeedPlusOrHigher),
                        Children = [new DeviceNode { Speed = "private-unrecognized-speed" }],
                    }] },
                }],
            },
            Video = [new VideoPortReport
            {
                DisplayName = "private-display-marker",
                Port = new VideoPortSnapshot
                {
                    ConnectorType = VideoConnectorType.HDMI,
                    ActiveMode = new VideoMode { WidthPx = 3840, HeightPx = 2160, RefreshRateHz = 59.94 },
                    EdidParsed = new EdidInfo { SerialNumber = 981234567, DisplayName = "private-edid-marker" },
                    EdidRaw = [1, 2, 3],
                },
                Diagnostic = new VideoLinkDiagnosticResult { Bottleneck = VideoBottleneck.Sink, Verdict = "private-verdict-marker" },
            }],
            Thunderbolt = [new ThunderboltDevice { InstanceId = "private-instance-marker" }],
        };

        var expected = JsonNode.Parse("""
            {
              "schemaVersion": 1, "appVersion": "1.2.3",
              "ucsi": {"available": false, "unavailable_reason": "ucsi_transport_unavailable"},
              "ports": [{"ordinal":1,"connected":true,"speedClasses":["SuperSpeedPlus or higher (10 Gbps class or above)","Unknown"],"unavailable_reason":"ucsi_port_mapping_unavailable"}],
              "displays": [{"ordinal":1,"connector":"HDMI","activeMode":{"widthPx":3840,"heightPx":2160,"refreshRateHz":59.94},"bottleneck":"Sink"}],
              "thunderboltDeviceCount": 1
            }
            """);
        var actual = SupportReportRenderer.Render(report, new Version(1, 2, 3));
        Assert.True(JsonNode.DeepEquals(expected, JsonNode.Parse(actual)), actual);
    }

    [Fact]
    public void Render_UnknownAndMissingFieldsStayUnknownAndDisplayOrdinalsAreLocal()
    {
        var report = new WhatCableReport
        {
            Ucsi = new UcsiSystem { UnavailableReason = "private-provider-error" },
            Video = [new VideoPortReport(), new VideoPortReport
            {
                Port = new VideoPortSnapshot { ConnectorType = (VideoConnectorType)999 },
                Diagnostic = new VideoLinkDiagnosticResult { Bottleneck = (VideoBottleneck)999 },
            }],
        };
        var root = JsonNode.Parse(SupportReportRenderer.Render(report, new Version(1, 2)))!;
        Assert.Equal("unknown", (string?)root["ucsi"]!["unavailable_reason"]);
        Assert.Empty(root["ports"]!.AsArray());
        var displays = root["displays"]!.AsArray();
        Assert.Equal(new[] { 1, 2 }, displays.Select(row => (int)row!["ordinal"]!));
        Assert.Null(displays[1]!["activeMode"]);
        Assert.Equal("Unknown", (string?)displays[1]!["connector"]);
        Assert.Equal("Unknown", (string?)displays[0]!["bottleneck"]);
        Assert.Equal("Unknown", (string?)displays[1]!["bottleneck"]);
    }

    [Fact]
    public void Render_EmptyDiagnosticsAreUnknownButExplicitVerdictsArePreserved()
    {
        var report = new WhatCableReport
        {
            Video = [
                new VideoPortReport { Diagnostic = null! },
                new VideoPortReport { Diagnostic = new VideoLinkDiagnosticResult { Bottleneck = VideoBottleneck.None } },
                new VideoPortReport { Diagnostic = new VideoLinkDiagnosticResult { Bottleneck = VideoBottleneck.None, Verdict = "Timings match." } },
                new VideoPortReport { Diagnostic = new VideoLinkDiagnosticResult { Bottleneck = VideoBottleneck.Cable } },
            ],
        };
        var displays = JsonNode.Parse(SupportReportRenderer.Render(report, new Version(1, 2)))!["displays"]!.AsArray();
        Assert.Equal(new[] { "Unknown", "Unknown", "None", "Cable" },
            displays.Select(row => (string?)row!["bottleneck"]));
    }
}
