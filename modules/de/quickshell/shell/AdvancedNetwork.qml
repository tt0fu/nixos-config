pragma ComponentBehavior: Bound

import qs
import "config"
import "stylized"
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Networking

StylizedPaddedRectangle {
    id: advancedNetwork

    level: 0
    anchors.margins: Sizes.gap

    property real columnWidth: 400
    property real maxColumnHeight: 600
    property bool scanning: true

    readonly property var wifiDevices: Networking.devices.values.filter(device => device.type === DeviceType.Wifi)
    readonly property var networks: {
        const result = [];
        for (const device of Networking.devices.values)
            for (const network of device.networks.values)
                result.push(network);
        return result.sort((a, b) => Number(b.connected) - Number(a.connected) || a.name.localeCompare(b.name));
    }

    function applyScanning() {
        for (const device of advancedNetwork.wifiDevices)
            device.scannerEnabled = advancedNetwork.scanning;
    }

    onWifiDevicesChanged: advancedNetwork.applyScanning()
    onScanningChanged: {
        advancedNetwork.applyScanning();
        if (!advancedNetwork.scanning)
            GlobalState.networkTextFieldHovered = false;
    }
    Component.onCompleted: advancedNetwork.applyScanning()

    child: ScrollView {
        id: networkScroll

        anchors.fill: parent
        anchors.margins: Sizes.gap

        implicitWidth: advancedNetwork.columnWidth
        implicitHeight: Math.min(networkList.implicitHeight, advancedNetwork.maxColumnHeight)
        contentWidth: availableWidth
        Layout.alignment: Qt.AlignTop
        clip: true
        ScrollBar.vertical.policy: ScrollBar.AsNeeded
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

        StylizedColumnLayout {
            id: networkList

            width: networkScroll.availableWidth

            Repeater {
                // ScriptModel preserves delegates across network list updates; a plain
                // JS array would recreate every entry and collapse open details.
                model: ScriptModel {
                    values: advancedNetwork.networks
                }

                StylizedPaddedRectangle {
                    id: networkEntry

                    required property Network modelData

                    readonly property Network network: modelData
                    readonly property bool connected: networkEntry.network !== null && networkEntry.network.connected
                    readonly property bool requiresPassword: {
                        const net = networkEntry.network;
                        if (!net || net.connected || !net.device || net.device.type !== DeviceType.Wifi)
                            return false;
                        const security = net.security;
                        return security === WifiSecurityType.WpaPsk
                            || security === WifiSecurityType.Wpa2Psk
                            || security === WifiSecurityType.Sae;
                    }

                    function connectToNetwork() {
                        const net = networkEntry.network;
                        if (!net)
                            return;
                        if (networkEntry.requiresPassword && passwordField.text !== "")
                            net.connectWithPsk(passwordField.text);
                        else
                            net.connect();
                    }

                    function disconnectFromNetwork() {
                        if (networkEntry.network)
                            networkEntry.network.disconnect();
                    }

                    function forgetNetwork() {
                        if (networkEntry.network)
                            networkEntry.network.forget();
                    }

                    Layout.fillWidth: true
                    level: 1

                    child: StylizedColumnLayout {
                        anchors.fill: parent
                        anchors.margins: Sizes.gap

                        StylizedRowLayout {
                            Layout.fillWidth: true

                            StylizedText {
                                Layout.fillWidth: true
                                text: networkEntry.network ? networkEntry.network.name : ""
                                wrapMode: Text.Wrap
                            }

                            StylizedCenterText {
                                Layout.preferredWidth: Sizes.iconSize
                                Layout.preferredHeight: Sizes.iconSize
                                Layout.alignment: Qt.AlignVCenter
                                visible: networkEntry.connected
                                text: "\uf00c"
                            }
                        }

                        StylizedColumnLayout {
                            Layout.fillWidth: true

                            StylizedPaddedRectangle {
                                Layout.fillWidth: true
                                visible: networkEntry.requiresPassword
                                level: 2

                                child: StylizedTextField {
                                    id: passwordField

                                    anchors.fill: parent
                                    anchors.margins: Sizes.gap
                                    placeholderText: "password"
                                    echoMode: TextInput.Password
                                    inputMethodHints: Qt.ImhSensitiveData
                                    hoverEnabled: true
                                    onHoveredChanged: GlobalState.networkTextFieldHovered = hovered
                                    onAccepted: networkEntry.connectToNetwork()
                                }
                            }

                            StylizedRowLayout {
                                Layout.fillWidth: true

                                StylizedButton {
                                    Layout.fillWidth: true
                                    visible: !networkEntry.connected
                                    text: "connect"
                                    onClicked: networkEntry.connectToNetwork()
                                }

                                StylizedButton {
                                    Layout.fillWidth: true
                                    visible: networkEntry.connected
                                    text: "disconnect"
                                    onClicked: networkEntry.disconnectFromNetwork()
                                }

                                StylizedButton {
                                    Layout.fillWidth: true
                                    visible: networkEntry.connected
                                    text: "forget"
                                    onClicked: networkEntry.forgetNetwork()
                                }
                            }
                        }

                        StylizedDisclosure {
                            id: detailsToggle

                            Layout.fillWidth: true
                            title: "details"
                        }

                        Loader {
                            Layout.fillWidth: true
                            active: detailsToggle.expanded && networkEntry.network !== null
                            visible: active
                            sourceComponent: Component {
                                NetworkDetails {
                                    network: networkEntry.network
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
