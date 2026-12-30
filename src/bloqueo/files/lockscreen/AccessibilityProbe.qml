/*
    Sonda opcional de accesibilidad (org.kde.plasma.private.accessibility, disponible desde Plasma 6.8).
    Se carga mediante Loader en LockScreenUi.qml para mantener compatibilidad con Plasma 6.3–6.7.
*/
import QtQuick
import org.kde.plasma.private.accessibility

Item {
    readonly property bool slowKeysEnabled: st.slowKeysEnabled

    AccessibilityStatus {
        id: st
    }
}
