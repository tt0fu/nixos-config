import qs
import "../config"
import QtQuick

StylizedPaddedRectangle {
    id: button

    property string text: ""

    readonly property bool hovered: mouseArea.containsMouse

    signal clicked

    level: 2
    border.color: button.hovered ? Colors.hover : Colors.border

    child: StylizedCenterText {
        anchors.fill: parent
        anchors.margins: Sizes.gap
        text: button.text
        color: button.hovered ? Colors.hover : Colors.foreground
    }

    MouseArea {
        id: mouseArea

        anchors.fill: parent
        hoverEnabled: true
        onClicked: button.clicked()
    }
}
