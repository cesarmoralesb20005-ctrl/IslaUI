/*
    Sonda opcional de monitor activo (ScreenLocker.ActiveScreenMonitor, disponible desde Plasma 6.8).
    Se carga mediante Loader en LockScreenUi.qml solo cuando el símbolo existe en ScreenLocker.
*/
import QtQuick
import org.kde.kscreenlocker as ScreenLocker

Item {
    property var targetWindow: null
    signal deactivated()

    ScreenLocker.ActiveScreenMonitor {
        lockscreenState: ScreenLocker.LockscreenState
        window: parent.targetWindow
        onActiveChanged: {
            if (!active) {
                parent.deactivated();
            }
        }
    }
}
