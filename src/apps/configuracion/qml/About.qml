import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Shapes
import Cristal
import CristalBackend

// "Acerca de este equipo", igual que la ventana que abre la barra: el equipo arriba y sus
// especificaciones en tarjetas. "Más información" despliega el detalle completo.
Column {
    id: a
    spacing: 16
    property var info: ({})
    // el detalle sale de los mismos datos (kinfo abre su propia ventana en Plasma nuevo: no se usa)
    readonly property var detalle: [["Sistema operativo", info.os], ["Versión de KDE Plasma", info.plasma], ["Kernel", info.kernel],
        ["Procesador", info.cpu], ["Memoria", [info.ram, info.ramtype, info.ramspeed].filter(Boolean).join(" ")],
        ["Gráficos", info.gpu], ["Almacenamiento", info.disk], ["Pantalla", info.screen], ["Modelo", info.model],
        ["Nombre del equipo", info.host]].filter(p => !!p[1]).map(p => ({ k: p[0], v: p[1] }))
    property bool mas: false
    property int pedido: -1
    readonly property string isla: Backend.homePath() + "/.local/share/plasma/plasmoids/org.local.dynamicisland/contents/"
    readonly property string logo: "file://" + encodeURI(isla + "icons/islaui.svg")
    readonly property bool esPortatil: info.form ? info.form === "laptop" : (info.laptop !== false)

    function v(k) { return info[k] !== undefined && info[k] !== "" ? info[k] : "—" }
    function leer(t) {
        var l = t.split("\n").filter(x => x.charAt(0) === "{")
        try { info = JSON.parse(l[l.length - 1]); return true } catch (e) { return false }
    }
    Component.onCompleted: {
        leer(Backend.run("cat", [Backend.homePath() + "/.cache/islaui/equipo.json"]))    // lo de la última vez, al instante
        pedido = Backend.runAsync("python3", [isla + "scripts/sysinfo.py"])
    }
    Connections {
        target: Backend
        function onProcessFinished(id, code, salida) {
            if (id !== a.pedido) return
            a.leer(salida)
        }
    }

    // dibujos de línea en una cuadrícula de 24 × 24
    readonly property var glyphs: ({
        laptop: "M5 5.5h14a1 1 0 0 1 1 1V16H4V6.5a1 1 0 0 1 1-1z M2 18.5h20",
        tower: "M7 3.5h10a1.5 1.5 0 0 1 1.5 1.5v14a1.5 1.5 0 0 1-1.5 1.5H7A1.5 1.5 0 0 1 5.5 19V5A1.5 1.5 0 0 1 7 3.5z M9 7.5h6 M9 10.5h6 M12 16.5h.1",
        system: "M4 4.5h16a1.5 1.5 0 0 1 1.5 1.5v12a1.5 1.5 0 0 1-1.5 1.5H4A1.5 1.5 0 0 1 2.5 18V6A1.5 1.5 0 0 1 4 4.5z M2.5 9h19 M5.5 6.8h.1 M8 6.8h.1",
        desktop: "M4 3.5h16a1.5 1.5 0 0 1 1.5 1.5v10a1.5 1.5 0 0 1-1.5 1.5H4A1.5 1.5 0 0 1 2.5 15V5A1.5 1.5 0 0 1 4 3.5z M9 20.5h6 M12 16.5v4 M6 13.5h12",
        gpu: "M2.5 4v16 M2.5 6.5h18a1 1 0 0 1 1 1v8a1 1 0 0 1-1 1h-18 M14.5 8.5a3 3 0 1 0 .01 0z M5.5 9.5h4 M5.5 13h4 M6 16.5v3 M9 16.5v3 M12 16.5v3",
        battery: "M4 7h13.5A1.5 1.5 0 0 1 19 8.500v7a1.5 1.5 0 0 1-1.5 1.5H4a1.5 1.5 0 0 1-1.500-1.500v-7A1.5 1.5 0 0 1 4 7z M21.5 10.500v3 M11.500 8.800l-3 3.700h4l-3 3.300",
        kernel: "M7 6h10a1 1 0 0 1 1 1v10a1 1 0 0 1-1 1H7a1 1 0 0 1-1-1V7a1 1 0 0 1 1-1z M10 10h4v4h-4z M9 2.500V6 M15 2.500V6 M9 18v3.500 M15 18v3.500 M2.500 9H6 M2.500 15H6 M18 9h3.500 M18 15h3.500"
    })


    // la marca
    Row {
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: 12
        Image {
            width: 56; height: 56; sourceSize: Qt.size(112, 112); source: a.logo
            NumberAnimation on scale { from: 0.5; to: 1; duration: 420; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.222, 0.12, 0.422, 0.173, 0.688, 0.227, 0.909, 0.28, 1.006, 0.347, 1.128, 0.413, 1.1, 0.48, 1.07, 0.56, 1.034, 0.64, 1, 0.72, 0.993, 0.813, 0.986, 0.907, 1, 1, 1] }
        }
        Column {
            anchors.verticalCenter: parent.verticalCenter
            Label { text: "IslaUI"; color: Theme.text; font.pixelSize: 28; font.weight: Font.Bold }
            Label { text: "Basada en " + a.v("os") + " y KDE Plasma"; color: Theme.sub; font.pixelSize: 12 }
        }
    }

    Item {
        width: parent.width; height: Math.max(250, datos.height)
        Label {
            y: 205; width: 250
            horizontalAlignment: Text.AlignHCenter
            text: a.v("model"); color: Theme.text; font.pixelSize: 17; font.weight: Font.Bold; wrapMode: Text.WordWrap
        }
        // tu foto del equipo, si la pusiste; si no, ilustración QML según chasis (portátil, All-in-One o PC de escritorio)
        Image {
            id: photo
            width: 250; height: 195
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            source: a.info.photo ? "file://" + encodeURI(a.info.photo) : ""
        }
        // PC de escritorio: monitor minimalista + mini torre de aluminio (Opción 2)
        Item {
            width: 250; height: 195
            visible: photo.status !== Image.Ready && !a.esPortatil && a.info.form !== "aio"
            Rectangle {
                x: 84; y: 134; width: 28; height: 30; radius: 3
                gradient: Gradient {
                    GradientStop { position: 0; color: "#767a83" }
                    GradientStop { position: 0.45; color: "#c9ccd2" }
                    GradientStop { position: 1; color: "#8d9199" }
                }
            }
            Rectangle {
                x: 56; y: 162; width: 84; height: 6; topLeftRadius: 3; topRightRadius: 3; bottomLeftRadius: 5; bottomRightRadius: 5
                gradient: Gradient { GradientStop { position: 0; color: "#d5d8de" } GradientStop { position: 1; color: "#72767e" } }
            }
            Rectangle {
                x: 6; y: 18; width: 184; height: 118; radius: 9
                color: "#15161a"; border.width: 1.2; border.color: "#8d9097"
                Rectangle {
                    anchors.fill: parent; anchors.margins: 5.5; radius: 4.5
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: "#1d3f8f" }
                        GradientStop { position: 0.55; color: "#7b4fc9" }
                        GradientStop { position: 1; color: "#e9896a" }
                    }
                    Image { anchors.centerIn: parent; width: 54; height: 54; sourceSize: Qt.size(108, 108); source: a.logo }
                }
            }
            Rectangle {
                x: 200; y: 66; width: 44; height: 102; radius: 8
                border.width: 1; border.color: "#8d9097"
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: "#c9ccd2" }
                    GradientStop { position: 0.7; color: "#9da1aa" }
                    GradientStop { position: 1; color: "#72767e" }
                }
                Rectangle { x: 10; y: 12; width: 24; height: 3; radius: 1.5; color: "#555963"; opacity: 0.55 }
                Rectangle { x: 10; y: 19; width: 24; height: 3; radius: 1.5; color: "#555963"; opacity: 0.4 }
                Rectangle { anchors.horizontalCenter: parent.horizontalCenter; y: 84; width: 5; height: 5; radius: 2.5; color: "#6ec6ff" }
            }
        }
        // All-in-One: estilo iMac con mentón de aluminio
        Item {
            width: 250; height: 195
            visible: photo.status !== Image.Ready && !a.esPortatil && a.info.form === "aio"
            Rectangle {
                x: 107; y: 144; width: 36; height: 30
                gradient: Gradient { GradientStop { position: 0; color: "#757982" } GradientStop { position: 0.5; color: "#c9ccd2" } GradientStop { position: 1; color: "#8c9099" } }
            }
            Rectangle {
                x: 78; y: 171; width: 94; height: 7; topLeftRadius: 3; topRightRadius: 3; bottomLeftRadius: 6; bottomRightRadius: 6
                gradient: Gradient { GradientStop { position: 0; color: "#d5d8de" } GradientStop { position: 1; color: "#6f737b" } }
            }
            Rectangle {
                x: 20; y: 12; width: 210; height: 135; radius: 10
                color: "#15161a"; border.width: 1.2; border.color: "#8d9097"
                Rectangle {
                    x: 1; y: 114; width: parent.width - 2; height: 20; bottomLeftRadius: 9; bottomRightRadius: 9
                    gradient: Gradient { GradientStop { position: 0; color: "#d0d3d9" } GradientStop { position: 1; color: "#9da1aa" } }
                    Rectangle { anchors.centerIn: parent; width: 6; height: 6; radius: 3; color: "#7d828c"; opacity: 0.7 }
                }
                Rectangle {
                    x: 6; y: 6; width: parent.width - 12; height: 106; radius: 5
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: "#1d3f8f" }
                        GradientStop { position: 0.55; color: "#7b4fc9" }
                        GradientStop { position: 1; color: "#e9896a" }
                    }
                    Image { anchors.centerIn: parent; width: 56; height: 56; sourceSize: Qt.size(112, 112); source: a.logo }
                }
            }
        }
        Item {
            width: 250; height: 150
            y: 40
            visible: photo.status !== Image.Ready && a.esPortatil
            Rectangle {
                x: 25; y: 4; width: 200; height: 130; radius: 9
                color: "#15161a"; border.width: 1; border.color: "#8d9097"
                Rectangle {
                    anchors.fill: parent; anchors.margins: 6; radius: 4
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: "#1d3f8f" }
                        GradientStop { position: 0.55; color: "#7b4fc9" }
                        GradientStop { position: 1; color: "#e9896a" }
                    }
                    Image { anchors.centerIn: parent; width: 62; height: 62; sourceSize: Qt.size(124, 124); source: a.logo }
                }
            }
            Rectangle {
                x: 2; y: 134; width: 246; height: 10
                bottomLeftRadius: 9; bottomRightRadius: 9; topLeftRadius: 2; topRightRadius: 2
                gradient: Gradient {
                    GradientStop { position: 0; color: "#c9ccd2" }
                    GradientStop { position: 1; color: "#6f737b" }
                }
                Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: 44; height: 4; bottomLeftRadius: 4; bottomRightRadius: 4; color: "#80848c" }
            }
        }
        Column {
            id: datos
            x: 272
            width: parent.width - x
            anchors.verticalCenter: parent.verticalCenter
            spacing: 11
            Repeater {
                model: [
                    { l: "Procesador", v: a.v("cpu"),
                      d: [a.info.cores ? a.info.cores + " núcleos" : "", a.info.threads ? a.info.threads + " hilos" : "", a.info.ghz || ""] },
                    { l: "Memoria", v: [a.info.ram, a.info.ramtype].filter(Boolean).join(" ") || "—", d: [a.info.ramspeed || ""] },
                    { l: "Almacenamiento", v: a.v("disk"), d: [a.info.free || ""] },
                    { l: "Pantalla", v: a.info.panel || (a.esPortatil ? "Integrada" : "Monitor externo"), d: [a.info.screen || ""] }
                ]
                delegate: Column {
                    required property var modelData
                    width: parent.width
                    Label { text: modelData.l; color: Theme.sub; font.pixelSize: 12 }
                    Label { width: parent.width; text: modelData.v; color: Theme.text; font.pixelSize: 16; font.weight: Font.DemiBold; wrapMode: Text.WordWrap }
                    Label { width: parent.width; visible: text !== ""; text: modelData.d.filter(Boolean).join(" · "); color: Theme.text; opacity: 0.8; font.pixelSize: 12; wrapMode: Text.WordWrap }
                }
            }
        }
    }

    Grid {
        width: parent.width
        columns: 3
        spacing: 12
        Repeater {
            model: ["laptop", "system", "desktop", "gpu", "battery", "kernel"]
            delegate: Rectangle {
                id: ficha
                required property string modelData
                required property int index
                readonly property string iconKey: (modelData === "laptop" && !a.esPortatil) ? "tower" : modelData
                readonly property var dato: ({
                    laptop: [a.v("host"), "Nombre del equipo"],
                    system: [a.v("os"), "Sistema"],
                    desktop: ["Plasma " + a.v("plasma"), "Escritorio"],
                    gpu: [a.v("gpu"), "Gráficos"],
                    battery: [!a.info.battery && !a.esPortatil ? "Sin batería" : a.v("battery"),
                              "Batería" + (a.info.health ? " · " + a.info.health : "")],
                    kernel: [a.v("kernel"), "Kernel"] })[modelData]
                property real entra: 0
                width: (a.width - 24) / 3; height: 108; radius: 20
                color: Theme.card
                border.color: Theme.line
                opacity: entra
                transform: Translate { y: (1 - ficha.entra) * 22 }
                SequentialAnimation {
                    running: true
                    PauseAnimation { duration: 80 + ficha.index * 60 }
                    NumberAnimation { target: ficha; property: "entra"; to: 1; duration: 340; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.32, 0.72, 0, 1, 1, 1] }
                }
                Column {
                    anchors.centerIn: parent
                    width: parent.width - 16
                    spacing: 5
                    Shape {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 28; height: 28
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            scale: Qt.size(28 / 24, 28 / 24)
                            strokeColor: Theme.text; strokeWidth: 1.6; fillColor: "transparent"
                            capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
                            PathSvg { path: a.glyphs[ficha.iconKey] }
                        }
                    }
                    Label { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: ficha.dato[0]; color: Theme.text; font.pixelSize: 12; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight }
                    Label { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: ficha.dato[1]; color: Theme.sub; font.pixelSize: 11; elide: Text.ElideRight }
                }
            }
        }
    }

    GButton {
        anchors.horizontalCenter: parent.horizontalCenter
        text: a.mas ? "Menos información" : "Más información…"
        onClicked: a.mas = !a.mas
    }

    Column {
        width: parent.width
        spacing: 10
        visible: opacity > 0
        opacity: a.mas ? 1 : 0
        height: a.mas ? implicitHeight : 0
        Behavior on opacity { NumberAnimation { duration: 260 } }
        Card {
            width: parent.width
            anima: false
            Repeater {
                model: a.detalle
                delegate: TextRow {
                    width: parent.width; first: index === 0
                    label: modelData.k
                    Label { text: modelData.v; color: Theme.sub; horizontalAlignment: Text.AlignRight; elide: Text.ElideMiddle
                            width: Math.min(implicitWidth, 380) }
                }
            }
        }
        Row {
            anchors.right: parent.right
            spacing: 8
            GButton {
                text: "Copiar al portapapeles"
                onClicked: { Backend.copyText(a.detalle.map(p => p.k + ": " + p.v).join("\n")); text = "Copiado" }
            }
            GButton { text: "Centro de información"; onClicked: Backend.launch("kinfocenter", []) }
        }
    }
}
