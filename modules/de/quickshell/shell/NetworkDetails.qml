pragma ComponentBehavior: Bound

import "config"
import "stylized"
import QtQuick
import QtQuick.Layouts
import Quickshell.Networking

StylizedColumnLayout {
    id: details

    required property Network network

    property real labelWidth: Fonts.size * 11

    readonly property var device: details.network ? details.network.device : null
    readonly property bool wifi: details.device !== null && details.device.type === DeviceType.Wifi
    readonly property var wifiNetwork: details.wifi ? details.network : null

    readonly property var fields: {
        const network = details.network;
        if (!network)
            return [];

        const device = details.device;
        const result = [
            {
                label: "name",
                value: network.name
            },
            {
                label: "connected",
                value: network.connected
            },
            {
                label: "known",
                value: network.known
            },
            {
                label: "state",
                value: ConnectionState.toString(network.state)
            },
            {
                label: "stateChanging",
                value: network.stateChanging
            }
        ];

        if (details.wifiNetwork) {
            result.push({
                label: "signalStrength",
                value: Math.round(details.wifiNetwork.signalStrength * 100) + "% (" + Number(details.wifiNetwork.signalStrength).toFixed(2) + ")"
            });
            result.push({
                label: "security",
                value: WifiSecurityType.toString(details.wifiNetwork.security)
            });
        }

        if (device) {
            result.push({
                label: "device.name",
                value: device.name
            });
            result.push({
                label: "device.type",
                value: DeviceType.toString(device.type)
            });
            result.push({
                label: "device.address",
                value: device.address
            });
            result.push({
                label: "device.connected",
                value: device.connected
            });
            result.push({
                label: "device.state",
                value: ConnectionState.toString(device.state)
            });
            result.push({
                label: "device.nmManaged",
                value: device.nmManaged
            });
            result.push({
                label: "device.autoconnect",
                value: device.autoconnect
            });

            if (details.wifi) {
                result.push({
                    label: "device.mode",
                    value: WifiDeviceMode.toString(device.mode)
                });
                result.push({
                    label: "device.scannerEnabled",
                    value: device.scannerEnabled
                });
            } else if (device.type === DeviceType.Wired) {
                result.push({
                    label: "device.hasLink",
                    value: device.hasLink
                });
                result.push({
                    label: "device.linkSpeed",
                    value: device.linkSpeed + " Mbps"
                });
            }
        }

        const settings = network.nmSettings || [];
        for (let index = 0; index < settings.length; index++) {
            result.push({
                label: "nmSettings[" + index + "].id",
                value: settings[index].id
            });
            result.push({
                label: "nmSettings[" + index + "].uuid",
                value: settings[index].uuid
            });
        }

        return result;
    }

    Repeater {
        model: details.fields

        StylizedKeyValueRow {
            required property var modelData

            Layout.fillWidth: true
            labelWidth: details.labelWidth
            label: modelData.label
            value: details.formatValue(modelData.value)
        }
    }

    function formatValue(value) {
        return value === undefined || value === null ? "" : String(value);
    }
}
