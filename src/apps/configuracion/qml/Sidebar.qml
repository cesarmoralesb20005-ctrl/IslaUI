import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Window
import Cristal
import CristalBackend
import "Pages.js" as Pages

// Barra lateral flotante dentro de la ventana: usuario, buscador y secciones.
Rectangle {
    id: side
    property string current
    signal picked(string id)
    function focusSearch() { search.forceActiveFocus() }

    radius: 20

    // la selección se desliza de un apartado a otro
    property Item sel: null
    property real selY: 0
    function mover() { if (sel && sel.visible) selY = sel.mapToItem(col, 0, 0).y }
    onSelChanged: Qt.callLater(mover)
    onQueryChanged: Qt.callLater(mover)
    color: Theme.side
    border.color: Theme.line

    property var me: Backend.user()
    property string query: search.text.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase().trim()
    property var index: {
        var m = {}
        for (var id in Pages.pages) m[id] = Pages.searchText(id)
        return m
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 8
        spacing: 8

        // Botones de ventana + zona para arrastrar
        Item {
            Layout.fillWidth: true
            implicitHeight: 22
            visible: !Theme.derecha
            DragHandler { target: null; onActiveChanged: if (active) side.Window.window.startSystemMove() }
            TrafficLights { x: 6; anchors.verticalCenter: parent.verticalCenter }
        }

        // Buscador
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 34
            radius: 10
            color: Theme.ctl
            border.color: search.activeFocus ? Theme.accent : "transparent"
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10; anchors.rightMargin: 8
                spacing: 6
                Image { source: "image://icon/g-search"; sourceSize: Qt.size(16, 16); Layout.preferredWidth: 16; Layout.preferredHeight: 16; mipmap: true }
                TextField {
                    id: search
                    Layout.fillWidth: true
                    placeholderText: "Buscar"
                    placeholderTextColor: Theme.sub
                    color: Theme.text
                    background: null
                    leftPadding: 0
                    selectByMouse: true
                    Keys.onReturnPressed: { var f = list.firstVisible(); if (f) side.picked(f) }
                    Keys.onEscapePressed: text = ""
                }
            }
        }

        Flickable {
            id: list
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentHeight: col.height
            boundsBehavior: Flickable.StopAtBounds
            function firstVisible() {
                for (var g = 0; g < Pages.nav.length; g++)
                    for (var i = 0; i < Pages.nav[g].items.length; i++) {
                        var id = Pages.nav[g].items[i][0]
                        if (!side.query || side.index[id].indexOf(side.query) >= 0) return id
                    }
                return ""
            }

            Rectangle {
                width: col.width; height: 34; radius: 12
                color: Theme.accent
                visible: side.sel !== null && side.sel.visible
                y: side.selY
                Behavior on y { NumberAnimation { duration: 340; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
            }

            Column {
                id: col
                onHeightChanged: Qt.callLater(side.mover)
                width: list.width
                spacing: 2

                // Tarjeta del usuario
                ItemDelegate {
                    width: parent.width
                    height: 58
                    visible: !side.query
                    onClicked: side.picked("usuarios")
                    topPadding: 0; bottomPadding: 0; leftPadding: 8; rightPadding: 8
                    background: Rectangle {
                        radius: 10
                        color: side.current === "usuarios" ? Theme.accent : parent.hovered ? Theme.ctl : "transparent"
                    }
                    contentItem: RowLayout {
                        spacing: 10
                        Rectangle {
                            implicitWidth: 40; implicitHeight: 40; radius: 20
                            color: Theme.accent
                            clip: true
                            Label {
                                anchors.centerIn: parent
                                text: (side.me.name || "?").slice(0, 1).toUpperCase()
                                color: Theme.onAccent; font.bold: true; font.pointSize: 14
                                visible: !avatar.visible
                            }
                            Image {
                                id: avatar
                                anchors.fill: parent
                                source: side.me.avatar ? "file://" + side.me.avatar : ""
                                visible: status === Image.Ready
                                fillMode: Image.PreserveAspectCrop
                                sourceSize: Qt.size(80, 80)
                            }
                        }
                        Column {
                            Layout.fillWidth: true
                            Label {
                                text: side.me.name; font.weight: Font.DemiBold
                                color: side.current === "usuarios" ? Theme.onAccent : Theme.text
                                width: parent.width; elide: Text.ElideRight
                            }
                            Label {
                                text: side.me.login + "@" + side.me.host
                                font.pointSize: Qt.application.font.pointSize * 0.85
                                color: side.current === "usuarios" ? Theme.onAccent : Theme.sub
                                width: parent.width; elide: Text.ElideRight
                            }
                        }
                    }
                }

                Repeater {
                    model: Pages.nav
                    delegate: Column {
                        width: col.width
                        property var grp: modelData
                        topPadding: shown > 0 ? 8 : 0
                        property int shown: {
                            var n = 0
                            grp.items.forEach(it => { if (!side.query || side.index[it[0]].indexOf(side.query) >= 0) n++ })
                            return n
                        }
                        Repeater {
                            model: grp.items
                            delegate: ItemDelegate {
                                id: item
                                property bool on: side.current === modelData[0]
                                onOnChanged: if (on) side.sel = item
                                Component.onCompleted: if (on) side.sel = item
                                onYChanged: if (on) Qt.callLater(side.mover)
                                width: col.width
                                height: visible ? 34 : 0
                                visible: !side.query || side.index[modelData[0]].indexOf(side.query) >= 0
                                onClicked: side.picked(modelData[0])
                                topPadding: 0; bottomPadding: 0; leftPadding: 10; rightPadding: 10
                                background: Rectangle {
                                    radius: 12
                                    color: !item.on && item.hovered ? Theme.ctl : "transparent"
                                    Behavior on color { ColorAnimation { duration: 140 } }
                                }
                                contentItem: RowLayout {
                                    spacing: 10
                                    Image {
                                        source: "image://icon/" + (modelData[0] === "wifi" && Theme.ethOnly ? "c-ethernet" : modelData[2])
                                        sourceSize: Qt.size(22, 22)
                                        Layout.preferredWidth: 22; Layout.preferredHeight: 22
                                        mipmap: true
                                        scale: item.down ? 0.82 : 1
                                        Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.222, 0.12, 0.422, 0.173, 0.688, 0.227, 0.909, 0.28, 1.006, 0.347, 1.128, 0.413, 1.1, 0.48, 1.07, 0.56, 1.034, 0.64, 1, 0.72, 0.993, 0.813, 0.986, 0.907, 1, 1, 1] } }
                                    }
                                    Label {
                                        text: modelData[0] === "wifi" && Theme.ethOnly ? "Ethernet y red" : modelData[1]
                                        color: item.on ? Theme.onAccent : Theme.text
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                        }
                    }
                }
                Label {
                    visible: side.query && list.firstVisible() === ""
                    text: "Sin resultados"
                    color: Theme.sub
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    topPadding: 20
                }
            }
        }
    }
}
