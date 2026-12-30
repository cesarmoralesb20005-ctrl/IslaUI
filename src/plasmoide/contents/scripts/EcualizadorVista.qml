import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

Flickable {
    id: eqRoot
    property var eq: ({})
    property color texto: "white"
    property color sub: "#99ffffff"
    property color suave: "#14ffffff"
    property color linea: "#1affffff"
    property color acento: "#0a84ff"
    property bool oscuro: true

    signal fijarActivo(bool activo)
    signal fijarPreamp(real db)
    signal fijarAutoPreamp(bool autoPreamp)
    signal fijarBanda(int indice, real db)
    signal aplicarPreset(string nombre)
    signal guardarPreset(string nombre)
    signal borrarPreset(string nombre)
    signal reiniciar()

    readonly property bool eqActivo: !!eq.enabled
    readonly property var bandas: eq.bands || [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    readonly property var etiquetas: eq.labels || ["31", "62", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]
    readonly property var frecuencias: eq.freqs || [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    readonly property real minDb: eq.minDb !== undefined ? eq.minDb : -15
    readonly property real maxDb: eq.maxDb !== undefined ? eq.maxDb : 15
    readonly property string presetActual: eq.preset || "Plano"
    property var presetsLista: []
    property var customLista: []
    property int controlesActivos: 0

    contentWidth: width
    contentHeight: contenido.implicitHeight + 112
    clip: true
    interactive: !curvaArea.pressed && controlesActivos === 0
    boundsBehavior: Flickable.StopAtBounds
    ScrollBar.vertical: ScrollBar {}

    onEqChanged: {
        if (!presetsLista.length && eq.presets && eq.presets.length) {
            presetsLista = eq.presets
        }
        var nuevasCustom = Object.keys(eq.customPresets || {})
        if (JSON.stringify(nuevasCustom) !== JSON.stringify(customLista)) {
            customLista = nuevasCustom
        }
        curvaCanvas.requestPaint()
    }
    onVisibleChanged: if (visible) curvaCanvas.requestPaint()

    function fmtDb(v) {
        if (Math.abs(v) < 0.05) return "0.0"
        return (v > 0 ? "+" : "") + Number(v).toFixed(1)
    }

    component PildoraBtn: AbstractButton {
        id: pb
        property bool activo: false
        property color colorActivo: eqRoot.acento
        implicitHeight: 32
        leftPadding: 14; rightPadding: 14
        hoverEnabled: true
        focusPolicy: Qt.NoFocus
        opacity: enabled ? 1 : 0.4
        scale: down ? 0.94 : 1
        Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutBack } }
        background: Rectangle {
            radius: 16
            color: pb.activo ? pb.colorActivo : (pb.hovered ? eqRoot.linea : eqRoot.suave)
            border.color: pb.activo ? "transparent" : eqRoot.linea
            Behavior on color { ColorAnimation { duration: 150 } }
        }
        contentItem: Label {
            text: pb.text
            color: pb.activo ? "white" : eqRoot.texto
            font.pixelSize: 12
            font.weight: pb.activo ? Font.DemiBold : Font.Medium
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }

    component InterruptorTahoe: AbstractButton {
        id: sw
        checkable: true
        implicitWidth: 46; implicitHeight: 26
        hoverEnabled: true
        focusPolicy: Qt.NoFocus
        background: Rectangle {
            radius: 13
            color: sw.checked ? eqRoot.acento : eqRoot.linea
            Behavior on color { ColorAnimation { duration: 180 } }
            Rectangle {
                width: 20; height: 20; radius: 10
                y: 3
                x: sw.checked ? parent.width - width - 3 : 3
                color: "white"
                Behavior on x { NumberAnimation { duration: 220; easing.type: Easing.OutBack; easing.overshoot: 1.1 } }
            }
        }
    }

    ColumnLayout {
        id: contenido
        width: eqRoot.width - 10
        spacing: 12

        // ---- Barra superior: Activado, Reset, Guardar preset ----
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: topRow.implicitHeight + 24
            radius: 18
            color: eqRoot.suave
            border.color: eqRoot.linea

            RowLayout {
                id: topRow
                anchors.fill: parent
                anchors.margins: 12
                spacing: 10

                InterruptorTahoe {
                    checked: eqRoot.eqActivo
                    onClicked: eqRoot.fijarActivo(checked)
                }
                ColumnLayout {
                    spacing: 0
                    Label {
                        text: eqRoot.eqActivo ? "Ecualizador activo" : "Ecualizador apagado"
                        color: eqRoot.texto
                        font.pixelSize: 14
                        font.weight: Font.DemiBold
                    }
                    Label {
                        text: eqRoot.presetActual
                        color: eqRoot.sub
                        font.pixelSize: 12
                    }
                }
                Item { Layout.fillWidth: true }
                PildoraBtn {
                    text: "Plano"
                    onClicked: eqRoot.reiniciar()
                }
                PildoraBtn {
                    text: guardarBox.visible ? "Cancelar" : "+ Guardar preset"
                    onClicked: {
                        guardarBox.visible = !guardarBox.visible
                        if (guardarBox.visible) {
                            nombrePreset.text = ""
                            nombrePreset.forceActiveFocus()
                        }
                    }
                }
            }
        }

        // ---- Cuadro rápido para guardar preset personalizado ----
        Rectangle {
            id: guardarBox
            Layout.fillWidth: true
            visible: false
            implicitHeight: visible ? 54 : 0
            radius: 16
            color: eqRoot.suave
            border.color: eqRoot.acento

            RowLayout {
                anchors.fill: parent
                anchors.margins: 10
                spacing: 8
                TextField {
                    id: nombrePreset
                    Layout.fillWidth: true
                    placeholderText: "Nombre del preset personalizado…"
                    placeholderTextColor: eqRoot.sub
                    color: eqRoot.texto
                    leftPadding: 14
                    background: Rectangle {
                        implicitHeight: 34; radius: 17
                        color: eqRoot.suave
                        border.color: nombrePreset.activeFocus ? eqRoot.acento : eqRoot.linea
                    }
                    onAccepted: btnGuardar.clicked()
                }
                PildoraBtn {
                    id: btnGuardar
                    text: "Guardar"
                    activo: true
                    onClicked: {
                        if (nombrePreset.text.trim()) {
                            eqRoot.guardarPreset(nombrePreset.text.trim())
                            guardarBox.visible = false
                        }
                    }
                }
            }
        }

        // ---- Presets ----
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 54
            radius: 16
            color: eqRoot.suave
            border.color: eqRoot.linea

            Flickable {
                anchors.fill: parent
                anchors.margins: 10
                contentWidth: filaPresets.implicitWidth
                contentHeight: height
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Row {
                    id: filaPresets
                    height: parent.height
                    spacing: 6

                    Repeater {
                        model: eqRoot.presetsLista
                        delegate: PildoraBtn {
                            required property var modelData
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.nombre
                            activo: eqRoot.presetActual === modelData.nombre
                            onClicked: eqRoot.aplicarPreset(modelData.nombre)
                        }
                    }
                    Repeater {
                        model: eqRoot.customLista
                        delegate: Row {
                            required property string modelData
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2
                            PildoraBtn {
                                text: parent.modelData
                                activo: eqRoot.presetActual === parent.modelData
                                onClicked: eqRoot.aplicarPreset(parent.modelData)
                            }
                            AbstractButton {
                                width: 24; height: 32
                                hoverEnabled: true
                                focusPolicy: Qt.NoFocus
                                onClicked: eqRoot.borrarPreset(parent.modelData)
                                background: Rectangle { radius: 12; color: parent.hovered ? "#44ff453a" : "transparent" }
                                contentItem: Label {
                                    text: "×"
                                    color: parent.hovered ? "#ff453a" : eqRoot.sub
                                    font.pixelSize: 15
                                    font.weight: Font.Bold
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                            }
                        }
                    }
                }
            }
        }

        // ---- Curva interactiva de respuesta en frecuencia ----
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 176
            radius: 18
            color: eqRoot.oscuro ? Qt.rgba(0, 0, 0, 0.24) : Qt.rgba(0, 0, 0, 0.04)
            border.color: eqRoot.linea
            opacity: eqRoot.eqActivo ? 1.0 : 0.55

            Canvas {
                id: curvaCanvas
                anchors.fill: parent
                anchors.margins: 8
                antialiasing: true
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()

                readonly property real margenIzq: 34
                readonly property real margenDer: 14
                readonly property real margenArr: 12
                readonly property real margenAba: 22
                readonly property real rangoDb: 18.0

                function freqAX(f) {
                    var lo = Math.log10(20.0), hi = Math.log10(20000.0)
                    var t = (Math.log10(Math.max(20.0, Math.min(20000.0, f))) - lo) / (hi - lo)
                    return margenIzq + t * Math.max(10, width - margenIzq - margenDer)
                }
                function dbAY(db) {
                    var c = Math.max(-rangoDb, Math.min(rangoDb, db))
                    var t = (rangoDb - c) / (2.0 * rangoDb)
                    return margenArr + t * Math.max(10, height - margenArr - margenAba)
                }
                function yADb(y) {
                    var h = Math.max(10, height - margenArr - margenAba)
                    var t = (y - margenArr) / h
                    var db = rangoDb - t * (2.0 * rangoDb)
                    db = Math.max(eqRoot.minDb, Math.min(eqRoot.maxDb, db))
                    return Math.round(db * 2.0) / 2.0
                }

                onPaint: {
                    var ctx = getContext("2d")
                    ctx.clearRect(0, 0, width, height)

                    var pw = Math.max(10, width - margenIzq - margenDer)
                    var ph = Math.max(10, height - margenArr - margenAba)

                    // Líneas horizontales de dB
                    var niveles = [15, 8, 0, -8, -15]
                    ctx.font = "10px sans-serif"
                    for (var i = 0; i < niveles.length; i++) {
                        var db = niveles[i]
                        var y = dbAY(db)
                        ctx.beginPath()
                        ctx.moveTo(margenIzq, y)
                        ctx.lineTo(margenIzq + pw, y)
                        ctx.strokeStyle = db === 0
                            ? (eqRoot.oscuro ? "rgba(255,255,255,0.22)" : "rgba(0,0,0,0.22)")
                            : (eqRoot.oscuro ? "rgba(255,255,255,0.07)" : "rgba(0,0,0,0.07)")
                        ctx.lineWidth = db === 0 ? 1.2 : 1.0
                        ctx.stroke()

                        ctx.fillStyle = eqRoot.oscuro ? "rgba(255,255,255,0.52)" : "rgba(0,0,0,0.52)"
                        ctx.textAlign = "right"
                        ctx.textBaseline = "middle"
                        ctx.fillText((db > 0 ? "+" : "") + db, margenIzq - 6, y)
                    }

                    // Guías verticales de frecuencia
                    var freqs = eqRoot.frecuencias
                    var labs = eqRoot.etiquetas
                    for (var j = 0; j < freqs.length; j++) {
                        var x = freqAX(freqs[j])
                        ctx.beginPath()
                        ctx.moveTo(x, margenArr)
                        ctx.lineTo(x, margenArr + ph)
                        ctx.strokeStyle = eqRoot.oscuro ? "rgba(255,255,255,0.06)" : "rgba(0,0,0,0.06)"
                        ctx.lineWidth = 1
                        ctx.stroke()

                        ctx.fillStyle = eqRoot.oscuro ? "rgba(255,255,255,0.52)" : "rgba(0,0,0,0.52)"
                        ctx.textAlign = "center"
                        ctx.textBaseline = "top"
                        ctx.fillText(labs[j], x, margenArr + ph + 5)
                    }

                    // Curva suave calculada por el motor RBJ
                    var curva = eqRoot.eq.curve || []
                    var colorLinea = eqRoot.eqActivo ? eqRoot.acento : "rgba(142,142,147,0.7)"

                    if (curva.length > 1) {
                        var y0 = dbAY(0)
                        ctx.beginPath()
                        for (var k = 0; k < curva.length; k++) {
                            var fk = 20.0 * Math.pow(1000.0, k / (curva.length - 1))
                            var xk = freqAX(fk)
                            var yk = dbAY(curva[k])
                            if (k === 0) ctx.moveTo(xk, yk)
                            else ctx.lineTo(xk, yk)
                        }
                        ctx.strokeStyle = colorLinea
                        ctx.lineWidth = 2.4
                        ctx.stroke()

                        ctx.lineTo(freqAX(20000.0), y0)
                        ctx.lineTo(freqAX(20.0), y0)
                        ctx.closePath()
                        var grad = ctx.createLinearGradient(0, margenArr, 0, margenArr + ph)
                        if (eqRoot.eqActivo) {
                            grad.addColorStop(0, "rgba(10,132,255,0.28)")
                            grad.addColorStop(1, "rgba(10,132,255,0.02)")
                        } else {
                            grad.addColorStop(0, "rgba(142,142,147,0.14)")
                            grad.addColorStop(1, "rgba(142,142,147,0.02)")
                        }
                        ctx.fillStyle = grad
                        ctx.fill()
                    }

                    // Nodos de las 10 bandas
                    for (var b = 0; b < freqs.length; b++) {
                        var bx = freqAX(freqs[b])
                        var by = dbAY(eqRoot.bandas[b] || 0)
                        ctx.beginPath()
                        ctx.arc(bx, by, 5.2, 0, Math.PI * 2)
                        ctx.fillStyle = eqRoot.oscuro ? "#1c1c1e" : "#ffffff"
                        ctx.fill()
                        ctx.lineWidth = 2.2
                        ctx.strokeStyle = colorLinea
                        ctx.stroke()
                    }
                }

                MouseArea {
                    id: curvaArea
                    anchors.fill: parent
                    preventStealing: true
                    property int arrastre: -1
                    function indiceMasCercano(mx) {
                        var best = -1, bestDist = 99999
                        for (var i = 0; i < eqRoot.frecuencias.length; i++) {
                            var d = Math.abs(mx - curvaCanvas.freqAX(eqRoot.frecuencias[i]))
                            if (d < bestDist) { bestDist = d; best = i }
                        }
                        return best
                    }
                    onPressed: (m) => {
                        arrastre = indiceMasCercano(m.x)
                        if (arrastre >= 0) {
                            if (!eqRoot.eqActivo) eqRoot.fijarActivo(true)
                            eqRoot.fijarBanda(arrastre, curvaCanvas.yADb(m.y))
                        }
                    }
                    onPositionChanged: (m) => {
                        if (pressed && arrastre >= 0) {
                            eqRoot.fijarBanda(arrastre, curvaCanvas.yADb(m.y))
                        }
                    }
                    onDoubleClicked: (m) => {
                        var idx = indiceMasCercano(m.x)
                        if (idx >= 0) eqRoot.fijarBanda(idx, 0.0)
                    }
                }
            }
        }

        // ---- Preamp y Auto-Preamp ----
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 56
            radius: 16
            color: eqRoot.suave
            border.color: eqRoot.linea
            opacity: eqRoot.eqActivo ? 1.0 : 0.6

            MouseArea {
                anchors.fill: parent
                preventStealing: true
                onWheel: (w) => w.accepted = false
            }

            RowLayout {
                anchors.fill: parent
                anchors.margins: 12
                spacing: 12

                Label {
                    text: "Preamp: " + eqRoot.fmtDb(eqRoot.eq.preamp || 0) + " dB"
                    color: eqRoot.texto
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    Layout.preferredWidth: 122
                }
                Slider {
                    id: preampSlider
                    Layout.fillWidth: true
                    from: eqRoot.eq.minPreamp !== undefined ? eqRoot.eq.minPreamp : -15
                    to: eqRoot.eq.maxPreamp !== undefined ? eqRoot.eq.maxPreamp : 6
                    stepSize: 0.5
                    value: eqRoot.eq.preamp !== undefined ? eqRoot.eq.preamp : 0
                    focusPolicy: Qt.NoFocus
                    hoverEnabled: true
                    onPressedChanged: eqRoot.controlesActivos = Math.max(0, eqRoot.controlesActivos + (pressed ? 1 : -1))
                    onMoved: eqRoot.fijarPreamp(value)
                    background: Rectangle {
                        x: preampSlider.leftPadding
                        y: preampSlider.topPadding + preampSlider.availableHeight / 2 - height / 2
                        width: preampSlider.availableWidth; height: 5; radius: 2.5
                        color: eqRoot.linea
                        Rectangle {
                            width: preampSlider.visualPosition * parent.width
                            height: parent.height; radius: 2.5
                            color: eqRoot.acento
                        }
                    }
                    handle: Rectangle {
                        x: preampSlider.leftPadding + preampSlider.visualPosition * (preampSlider.availableWidth - width)
                        y: preampSlider.topPadding + preampSlider.availableHeight / 2 - height / 2
                        width: 16; height: 16; radius: 8
                        color: "white"
                        border.color: eqRoot.acento
                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.LeftButton
                            propagateComposedEvents: true
                            onDoubleClicked: eqRoot.fijarPreamp(0.0)
                            onPressed: (m) => m.accepted = false
                        }
                    }
                }
                Label {
                    text: "Efectivo " + eqRoot.fmtDb(eqRoot.eq.effectivePreamp || 0) + " dB"
                    color: eqRoot.sub
                    font.pixelSize: 12
                }
                PildoraBtn {
                    text: "Auto-Preamp"
                    activo: !!eqRoot.eq.autoPreamp
                    onClicked: eqRoot.fijarAutoPreamp(!eqRoot.eq.autoPreamp)
                }
            }
        }

        // ---- Sliders de 10 bandas ----
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 236
            radius: 18
            color: eqRoot.suave
            border.color: eqRoot.linea
            opacity: eqRoot.eqActivo ? 1.0 : 0.6

            MouseArea {
                anchors.fill: parent
                preventStealing: true
                onWheel: (w) => w.accepted = false
            }

            RowLayout {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 6

                Repeater {
                    model: eqRoot.frecuencias.length
                    delegate: ColumnLayout {
                        required property int index
                        readonly property real ganancia: eqRoot.bandas[index] !== undefined ? eqRoot.bandas[index] : 0
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 4

                        Label {
                            Layout.alignment: Qt.AlignHCenter
                            text: eqRoot.fmtDb(ganancia)
                            color: Math.abs(ganancia) >= 0.1 ? eqRoot.acento : eqRoot.sub
                            font.pixelSize: 11
                            font.weight: Math.abs(ganancia) >= 0.1 ? Font.DemiBold : Font.Normal
                        }

                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true

                            Slider {
                                id: bandaSlider
                                anchors.centerIn: parent
                                height: parent.height
                                width: 32
                                orientation: Qt.Vertical
                                from: eqRoot.minDb
                                to: eqRoot.maxDb
                                stepSize: 0.5
                                focusPolicy: Qt.NoFocus
                                hoverEnabled: true
                                Binding on value {
                                    value: ganancia
                                    when: !bandaSlider.pressed
                                }
                                onPressedChanged: eqRoot.controlesActivos = Math.max(0, eqRoot.controlesActivos + (pressed ? 1 : -1))
                                onMoved: {
                                    if (!eqRoot.eqActivo) eqRoot.fijarActivo(true)
                                    eqRoot.fijarBanda(index, value)
                                }

                                background: Rectangle {
                                    x: bandaSlider.leftPadding + bandaSlider.availableWidth / 2 - width / 2
                                    y: bandaSlider.topPadding
                                    width: 6
                                    height: bandaSlider.availableHeight
                                    radius: 3
                                    color: eqRoot.linea

                                    // Marca central 0 dB
                                    Rectangle {
                                        width: 14; height: 1
                                        x: (parent.width - width) / 2
                                        y: parent.height / 2
                                        color: eqRoot.sub
                                        opacity: 0.5
                                    }

                                    // Barra de ganancia desde el centro 0 dB
                                    Rectangle {
                                        readonly property real centroY: parent.height / 2
                                        readonly property real posY: bandaSlider.visualPosition * parent.height
                                        width: parent.width; radius: 3
                                        y: Math.min(centroY, posY)
                                        height: Math.abs(posY - centroY)
                                        color: eqRoot.acento
                                    }
                                }

                                handle: Rectangle {
                                    x: bandaSlider.leftPadding + bandaSlider.availableWidth / 2 - width / 2
                                    y: bandaSlider.topPadding + bandaSlider.visualPosition * (bandaSlider.availableHeight - height)
                                    width: 16; height: 16; radius: 8
                                    color: "white"
                                    border.color: eqRoot.acento
                                    border.width: bandaSlider.hovered || bandaSlider.pressed ? 2 : 1
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                acceptedButtons: Qt.LeftButton
                                propagateComposedEvents: true
                                onDoubleClicked: eqRoot.fijarBanda(index, 0.0)
                                onPressed: (m) => m.accepted = false
                            }
                        }

                        Label {
                            Layout.alignment: Qt.AlignHCenter
                            text: eqRoot.etiquetas[index] || ""
                            color: eqRoot.texto
                            font.pixelSize: 12
                            font.weight: Font.Medium
                        }
                    }
                }
            }
        }

        Label {
            Layout.fillWidth: true
            text: "Doble clic sobre una banda para volver a 0 dB."
            color: eqRoot.sub
            font.pixelSize: 11
            wrapMode: Text.WordWrap
        }
    }
}
