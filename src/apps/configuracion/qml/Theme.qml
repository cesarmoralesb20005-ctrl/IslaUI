pragma Singleton
import QtQuick

// Colores derivados de la paleta del sistema: cambian en vivo al cambiar el
// esquema de color de Plasma (Brisa claro/oscuro, acento, etc.).
QtObject {
    id: t
    property SystemPalette pal: SystemPalette { colorGroup: SystemPalette.Active }
    property real glass: 0.62
    property bool derecha: false   // semáforo a la derecha
    property double pageStart: 0   // cuándo se abrió la página (las tarjetas solo entran entonces)
    property string page: ""   // página actual (para el icono de las ventanas de módulos)
    property bool hasWifi: true
    property bool hasEthernet: false
    readonly property bool ethOnly: hasEthernet && !hasWifi

    readonly property bool dark: pal.window.hslLightness < 0.5
    readonly property color text: pal.windowText
    readonly property color sub: Qt.rgba(text.r, text.g, text.b, 0.62)
    readonly property color line: Qt.rgba(text.r, text.g, text.b, 0.08)
    readonly property color accent: pal.highlight
    readonly property color onAccent: pal.highlightedText
    readonly property color bg: Qt.rgba(pal.window.r, pal.window.g, pal.window.b, glass)
    readonly property color side: Qt.rgba(text.r, text.g, text.b, 0.06)
    readonly property color card: Qt.rgba(text.r, text.g, text.b, 0.07)
    readonly property color ctl: dark ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(0, 0, 0, 0.07)
    readonly property color ctlHover: dark ? Qt.rgba(1, 1, 1, 0.18) : Qt.rgba(0, 0, 0, 0.11)
    readonly property color edge: dark ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(1, 1, 1, 0.55)
    readonly property color popup: Qt.rgba(pal.window.r, pal.window.g, pal.window.b, 0.97)
    readonly property int radius: 16
}
