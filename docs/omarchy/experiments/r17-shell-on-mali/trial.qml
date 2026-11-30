import QtQuick
import QtQuick.Effects
import Quickshell

ShellRoot {
    PanelWindow {
        anchors { bottom: true; right: true }
        implicitWidth: 360
        implicitHeight: 144
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        Rectangle {
            anchors.fill: parent
            radius: 25
            gradient: Gradient {
                GradientStop { position: 0; color: "#ff914d" }
                GradientStop { position: 1; color: "#6542bb" }
            }
            Text {
                anchors.centerIn: parent
                text: "Mali Qt render probe"
                font.pixelSize: 30
                color: "white"
            }
        }
    }
}
