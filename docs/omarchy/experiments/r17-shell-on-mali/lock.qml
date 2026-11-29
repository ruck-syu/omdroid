import QtQuick
import Quickshell
import "Lock" as OmarchyLock

ShellRoot {
    PanelWindow {
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        OmarchyLock.LockView {
            anchors.fill: parent
            inputEnabled: false
            backgroundPath: "/home/omarchy/.local/state/omarchy/current/theme/backgrounds/3-mountain-moon.webp"
        }
    }
}
