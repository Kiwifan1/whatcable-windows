namespace WhatCable.Core;

/// <summary>Machine-readable reasons for unavailable Windows UCSI-derived data.</summary>
public static class UcsiUnavailableReasons
{
    public const string NotSupported = "ucsi_not_supported";
    public const string TransportUnavailable = "ucsi_transport_unavailable";
    public const string PortMappingUnavailable = "ucsi_port_mapping_unavailable";
    public const string ConnectorDataUnavailable = "ucsi_connector_data_unavailable";
}
