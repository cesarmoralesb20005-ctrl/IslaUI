#!/usr/bin/env python3
"""Música de Isla: tu música con el aspecto de IslaUI. Se anuncia por MPRIS, así que los controles
de la isla y las teclas de reproducción funcionan con ella."""
import json
import os
import re
import subprocess
import sys
import threading
import time

from PyQt6 import sip
from PyQt6.QtCore import (QLockFile, QMetaType, QFileSystemWatcher, QObject, QRect, QStandardPaths, QTimer, QUrl, pyqtClassInfo,
                          pyqtProperty, pyqtProperty, pyqtSignal, pyqtSlot)
from PyQt6.QtDBus import (QDBusAbstractAdaptor, QDBusArgument, QDBusConnection, QDBusMessage,
                          QDBusObjectPath)
from PyQt6.QtGui import QActionGroup, QColor, QIcon, QImage
from PyQt6.QtNetwork import QLocalServer, QLocalSocket
from PyQt6.QtQml import QQmlApplicationEngine
from PyQt6.QtWidgets import QApplication, QMenu, QSystemTrayIcon

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import musica_biblioteca as biblioteca   # noqa: E402
import musica_dsp as dsp                 # noqa: E402

from cristal import KWinGlass, cristal_glass_default   # noqa: E402
from opaco import Opaco                              # noqa: E402

XDG_CONFIG = os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config")
AJUSTE_RENDIMIENTO = os.path.join(XDG_CONFIG, "islaui", "musica-rendimiento.json")

SERVICIO = "org.mpris.MediaPlayer2.islaui_musica"
RUTA = "/org/mpris/MediaPlayer2"


def _i64(n):
    a = QDBusArgument()
    a.add(int(n), QMetaType.Type.LongLong.value)
    return a


def _textos(l):
    a = QDBusArgument()                     # lista de textos de verdad; si no, llega como [<'…'>]
    a.add(l, QMetaType.Type.QStringList.value)
    return a


def color_de(ruta):
    """El color que se ve en una portada, para teñir el cristal de su estuche."""
    img = QImage(ruta)
    if img.isNull():
        return "#e8f4ff"
    img = img.scaled(32, 32)
    tonos = [[0.0, 0.0, 0.0, 0.0] for _ in range(12)]          # peso, r, g, b
    total = blanco = negro = 0.0
    medio = [0.0, 0.0, 0.0, 0.0]                              # los apagados (mezclilla, niebla…)
    for x in range(32):
        for y in range(32):
            c = img.pixelColor(x, y)
            h, s, v = max(0.0, c.hsvHueF()), c.hsvSaturationF(), c.valueF()
            # la orilla es casi siempre el fondo de la portada: cuenta doble
            area = 2.0 if x < 4 or x > 27 or y < 4 or y > 27 else 1.0
            total += area
            if v < 0.18:
                negro += area
            elif s < 0.18:
                if v > 0.75:
                    blanco += area
                else:
                    for i, val in enumerate((1.0, c.redF(), c.greenF(), c.blueF())):
                        medio[i] += val * area
            else:
                # los tonos de piel no son «el color del disco»: si no, todo lo que tenga gente sale naranja
                piel = 0.3 if 0.02 < h < 0.11 and s < 0.68 else 1.0
                t = tonos[int(h * 12 + 0.5) % 12]
                peso = area * piel * (0.4 + s * v)
                t[0] += peso
                t[1] += c.redF() * peso
                t[2] += c.greenF() * peso
                t[3] += c.blueF() * peso
    if blanco > total * 0.42:
        return "#f2f6ff"                                       # portada blanca: cristal claro
    if negro > total * 0.55:
        return "#5c6270"                                       # portada negra: cristal ahumado
    peso, r, g, b = max(tonos)
    if peso < total * 0.07:                                    # sin un color que mande: el matiz de sus grises
        if not medio[0]:
            return "#c9d2e0"
        m = QColor.fromRgbF(medio[1] / medio[0], medio[2] / medio[0], medio[3] / medio[0])
        if m.hsvSaturationF() < 0.07:                          # gris de verdad: humo, distinto del blanco
            return "#8e9bb0"
        return QColor.fromHsvF(max(0.0, m.hsvHueF()), min(0.55, max(0.3, m.hsvSaturationF() * 3.5)), 0.85).name()
    c = QColor.fromRgbF(r / peso, g / peso, b / peso)
    return QColor.fromHsvF(max(0.0, c.hsvHueF()), min(1.0, max(0.5, c.hsvSaturationF() * 1.15)),
                           max(0.85, c.valueF())).name()


def equipo_modesto(memoria="/proc/meminfo", procesador="/proc/cpuinfo", nucleos=None):
    """Poca memoria o procesador de gama de entrada: el 3D y los desenfoques vivos le pesan."""
    try:
        with open(memoria, encoding="utf-8") as f:
            kb = int(next(l for l in f if l.startswith("MemTotal")).split()[1])
        if kb < 5.5 * 1024 * 1024:
            return True
    except (OSError, ValueError, StopIteration, IndexError):
        pass
    try:
        with open(procesador, encoding="utf-8") as f:
            nombre = next((l.split(":", 1)[1] for l in f if l.startswith("model name")), "")
    except (OSError, IndexError):
        nombre = ""
    if re.search(r"Celeron|Pentium|Atom\b|Athlon Silver|\bA[469]-\d|\bE[12]-\d", nombre):
        return True
    return (nucleos or os.cpu_count() or 4) <= 2


def perfil_ligero():
    """El perfil Ligero de IslaUI."""
    try:
        with open(os.path.join(XDG_CONFIG, "islaui", "ajustes.json"), encoding="utf-8") as f:
            o = json.load(f)
        return bool(o.get("sinBlur") or o.get("blurSuave"))
    except (OSError, ValueError, AttributeError):
        return False


class Puente(QObject):
    biblioteca = pyqtSignal(str)            # la lista de canciones, ya leída
    orden = pyqtSignal(str, float)          # lo que piden la isla o las teclas
    abrir = pyqtSignal(list)                # archivos abiertos desde fuera
    cambiado = pyqtSignal()                 # otra canción, pausa… (para el icono de la bandeja)
    vistas = pyqtSignal(list)               # carpetas que hay que vigilar
    cambiada = pyqtSignal()                 # algo cambió en el disco y el aviso del sistema no llegó
    nivel = pyqtSignal(float)               # golpe de los graves, 0…1, para que el fondo baile
    reproduccionEstado = pyqtSignal(str)
    reproduccionPosicion = pyqtSignal(float)
    reproduccionDuracion = pyqtSignal(float)
    reproduccionTerminada = pyqtSignal()
    reproduccionError = pyqtSignal(str)
    eqCambiado = pyqtSignal(str)

    def __init__(self):
        super().__init__()
        musica = QStandardPaths.writableLocation(QStandardPaths.StandardLocation.MusicLocation)
        self.datos = biblioteca.leer_datos(musica or os.path.expanduser("~/Música"))
        self.estado = {}
        self.posicion = 0
        self.mpris = None
        self.kwin = KWinGlass()
        self.opaco = Opaco()
        self._turno = 0
        self._tintes = {}
        self.modo, self._lento = "auto", False
        try:
            with open(AJUSTE_RENDIMIENTO, encoding="utf-8") as f:
                o = json.load(f)
            self.modo = o["modo"] if o.get("modo") in ("auto", "completo", "ligero") else "auto"
            self._lento = bool(o.get("lento"))
        except (OSError, ValueError, KeyError, AttributeError):
            pass
        self._justo = equipo_modesto() or perfil_ligero()
        self._oye, self._pico, self._antes = False, 0.02, 0.0
        self._eq_state = dsp.load_eq_state()
        self._eq_save_timer = QTimer(self, interval=250, singleShot=True)
        self._eq_save_timer.timeout.connect(lambda: dsp.save_eq_state(self._eq_state))
        self._motor_gst = dsp.MotorAudioGst(self)
        self._motor_gst.configurar_eq(self._eq_state)
        self._motor_gst.estadoCambiado.connect(self.reproduccionEstado)
        self._motor_gst.posicionCambiada.connect(self.reproduccionPosicion)
        self._motor_gst.duracionCambiada.connect(self.reproduccionDuracion)
        self._motor_gst.terminado.connect(self.reproduccionTerminada)
        self._motor_gst.errorAudio.connect(self.reproduccionError)
        self._motor_gst.nivelAudio.connect(self.nivel)
        # la app sigue abierta de fondo: si llegan canciones a tus carpetas, aparecen solas
        self.vigia = QFileSystemWatcher(self)
        self.repaso = QTimer(self, interval=1200, singleShot=True)
        self.repaso.timeout.connect(self.escanear)
        self.vigia.directoryChanged.connect(lambda _: self.repaso.start())
        self.vistas.connect(self._vigilar)
        # el aviso del sistema no siempre llega (discos de red, USB, copias lentas): se repasa además cada 4 s
        self._firma, self._mirando = None, False
        self.cambiada.connect(self.repaso.start)
        self.ronda = QTimer(self, interval=4000)
        self.ronda.timeout.connect(self._rondar)
        self.ronda.start()

    def _rondar(self):
        if self._mirando or self._firma is None or self.repaso.isActive():
            return
        self._mirando, carpetas = True, list(self.datos["carpetas"])

        def trabajo():
            try:
                if biblioteca.firma(carpetas) != self._firma:
                    self.cambiada.emit()
            finally:
                self._mirando = False
        threading.Thread(target=trabajo, daemon=True).start()

    def _vigilar(self, carpetas):
        ya, quiero = set(self.vigia.directories()), set(carpetas)
        if ya - quiero:
            self.vigia.removePaths(list(ya - quiero))
        if quiero - ya:
            self.vigia.addPaths(list(quiero - ya))

    @pyqtSlot(result=str)
    def previas(self):
        """Lo leído la última vez, para que la biblioteca y sus portadas salgan al instante."""
        try:
            with open(biblioteca.INDICE, encoding="utf-8") as f:
                antes = json.load(f)
            dentro = tuple(os.path.join(c, "") for c in self.datos["carpetas"])
            sueltas = set(self.datos["sueltas"])
            salida = [v[1] for r, v in antes.items() if (r.startswith(dentro) or r in sueltas) and os.path.isfile(r)]
            return json.dumps(sorted(salida, key=lambda c: (c["t"].casefold(), c["p"])))
        except (OSError, ValueError, KeyError, TypeError, AttributeError, IndexError):
            return "[]"

    # ---------- biblioteca ----------
    @pyqtSlot(result=str)
    def cargar(self):
        return json.dumps(self.datos)

    @pyqtSlot()
    def escanear(self):
        self._turno += 1
        turno, carpetas, sueltas = self._turno, list(self.datos["carpetas"]), list(self.datos["sueltas"])

        def trabajo():
            huella = biblioteca.firma(carpetas)      # antes de leer: lo que llegue mientras tanto se verá luego
            canciones = biblioteca.escanear(carpetas, sueltas)
            if turno == self._turno:        # si mientras tanto se pidió otra lectura, manda la nueva
                self._firma = huella
                self.biblioteca.emit(json.dumps(canciones))
                self.vistas.emit([raiz for c in carpetas for raiz, subs, _ in os.walk(c)
                                  if "/." not in raiz[len(c):]][:2000])
        threading.Thread(target=trabajo, daemon=True).start()

    @pyqtSlot(str)
    def guardar(self, texto):
        try:
            self.datos.update(json.loads(texto))
            biblioteca.guardar_datos(self.datos)
        except (OSError, ValueError):
            pass

    @pyqtSlot(QUrl)
    def anadirCarpeta(self, url):
        ruta = url.toLocalFile()
        if ruta and ruta not in self.datos["carpetas"]:
            self.datos["carpetas"].append(ruta)
            self.guardar("{}")
        self.escanear()

    @pyqtSlot(str)
    def quitarCarpeta(self, ruta):
        if ruta in self.datos["carpetas"]:
            self.datos["carpetas"].remove(ruta)
            self.guardar("{}")
        self.escanear()

    def recibir(self, rutas):
        """Archivos abiertos con la app: se suman a la biblioteca si no están ya y suenan."""
        rutas = [os.path.abspath(r) for r in rutas if r.lower().endswith(biblioteca.EXTENSIONES) and os.path.isfile(r)]
        if not rutas:
            return
        dentro = tuple(os.path.join(c, "") for c in self.datos["carpetas"])
        nuevas = [r for r in rutas if not r.startswith(dentro) and r not in self.datos["sueltas"]]
        if nuevas:
            self.datos["sueltas"] += nuevas
            self.guardar("{}")
        self.abrir.emit(rutas)

    @pyqtSlot(str, result=bool)
    def compartir(self, ruta):
        try:
            r = subprocess.run(["busctl", "--user", "--timeout=5", "call", "org.kde.krunner", "/org/islaui",
                                "org.islaui.Spotlight", "Assistant", "s", "@isladrop:" + ruta],
                               capture_output=True, timeout=8)
            return r.returncode == 0
        except (OSError, subprocess.SubprocessError):
            return False

    # ---------- estado para la isla ----------
    @pyqtSlot(str)
    def publicar(self, texto):
        self.estado = json.loads(texto)
        self.cambiado.emit()
        if self.mpris:
            self.mpris.cambio()

    @pyqtSlot(float)
    def avanzar(self, ms):
        self.posicion = int(ms)

    @pyqtSlot(float)
    def salto(self, ms):
        self.posicion = int(ms)
        if self.mpris:
            self.mpris.saltado()

    @pyqtSlot(str, result=str)
    def tinte(self, portada):
        if portada not in self._tintes:
            self._tintes[portada] = color_de(QUrl(portada).toLocalFile())
        return self._tintes[portada]

    # ---------- rendimiento: automático, completo (3D) o ligero ----------
    rendimiento = pyqtSignal()

    @pyqtProperty(bool, notify=rendimiento)
    def modesto(self):
        if self.modo != "auto":
            return self.modo == "ligero"
        return self._lento or self._justo

    def elegir(self, modo):
        self.modo, self._lento = modo, False            # al elegir de nuevo, se vuelve a probar
        self._apuntar()
        self.rendimiento.emit()

    @pyqtSlot()
    def vaLento(self):
        """El 3D se movió a tirones en este equipo: en automático se pasa a ligero y se recuerda."""
        if self.modo != "auto" or self._lento:
            return
        self._lento = True
        self._apuntar()
        self.rendimiento.emit()
        try:
            subprocess.Popen(["notify-send", "-a", "IslaUI", "-i", "islaui-musica", "Música",
                              "Se activó el modo ligero para que vaya fluido. Puedes cambiarlo en el icono de la bandeja."])
        except OSError:
            pass

    def _apuntar(self):
        try:
            os.makedirs(os.path.dirname(AJUSTE_RENDIMIENTO), exist_ok=True)
            with open(AJUSTE_RENDIMIENTO, "w", encoding="utf-8") as f:
                json.dump({"modo": self.modo, "lento": self._lento}, f)
        except OSError:
            pass

    @pyqtSlot(str, result=str)
    def animada(self, ruta):
        return biblioteca.animada(ruta)

    # ---------- el sonido, para el fondo ----------
    @pyqtProperty(bool, constant=True)
    def motorGst(self):
        return self._motor_gst.disponible

    @pyqtSlot(str, bool)
    def reproducirUri(self, uri, tocar):
        self._motor_gst.cargar_y_tocar(uri, tocar)

    @pyqtSlot()
    def pausarAudio(self):
        self._motor_gst.pausar()

    @pyqtSlot()
    def reanudarAudio(self):
        self._motor_gst.reanudar()

    @pyqtSlot()
    def detenerAudio(self):
        self._motor_gst.detener()

    @pyqtSlot(float)
    def buscarAudio(self, ms):
        self._motor_gst.buscar(ms)

    @pyqtSlot(float)
    def fijarVolumenAudio(self, v):
        self._motor_gst.set_volumen(v)

    # ---------- ecualizador ----------
    def _eq_detectar_preset(self):
        bandas = self._eq_state["bands"]
        for p in dsp.BUILTIN_PRESETS:
            if [round(float(x), 1) for x in p["bandas"]] == [round(float(x), 1) for x in bandas]:
                return p["nombre"]
        for nombre, p in (self._eq_state.get("customPresets") or {}).items():
            if [round(float(x), 1) for x in p.get("bandas", [])] == [round(float(x), 1) for x in bandas]:
                return nombre
        return "Personalizado"

    def _eq_payload(self):
        bands = self._eq_state["bands"]
        preamp = float(self._eq_state.get("preamp", 0.0))
        auto_pre = bool(self._eq_state.get("autoPreamp", False))
        enabled = bool(self._eq_state.get("enabled", False))
        return json.dumps({
            "enabled": enabled,
            "preamp": preamp,
            "autoPreamp": auto_pre,
            "effectivePreamp": dsp.effective_preamp_db(bands, preamp, auto_pre),
            "bands": bands,
            "preset": self._eq_detectar_preset(),
            "presets": dsp.BUILTIN_PRESETS,
            "customPresets": self._eq_state.get("customPresets") or {},
            "freqs": list(dsp.BAND_FREQS),
            "labels": list(dsp.BAND_LABELS),
            "minDb": dsp.MIN_GAIN_DB,
            "maxDb": dsp.MAX_GAIN_DB,
            "minPreamp": dsp.MIN_PREAMP_DB,
            "maxPreamp": dsp.MAX_PREAMP_DB,
            "curve": dsp.compute_eq_curve_db(bands, preamp, auto_pre, enabled),
        })

    def _eq_actualizar(self):
        self._eq_state["preset"] = self._eq_detectar_preset()
        self._motor_gst.configurar_eq(self._eq_state)
        self._eq_save_timer.start()
        self.eqCambiado.emit(self._eq_payload())

    def eq_guardar_ahora(self):
        if self._eq_save_timer.isActive():
            self._eq_save_timer.stop()
            dsp.save_eq_state(self._eq_state)

    @pyqtSlot(result=str)
    def eqCargar(self):
        return self._eq_payload()

    @pyqtSlot(bool)
    def eqFijarActivo(self, activo):
        self._eq_state["enabled"] = bool(activo)
        self._eq_actualizar()

    @pyqtSlot(float)
    def eqFijarPreamp(self, preamp):
        self._eq_state["preamp"] = round(max(dsp.MIN_PREAMP_DB, min(dsp.MAX_PREAMP_DB, float(preamp))), 1)
        self._eq_actualizar()

    @pyqtSlot(bool)
    def eqFijarAutoPreamp(self, auto_pre):
        self._eq_state["autoPreamp"] = bool(auto_pre)
        self._eq_actualizar()

    @pyqtSlot(int, float)
    def eqFijarBanda(self, indice, ganancia):
        if 0 <= indice < len(dsp.BAND_FREQS):
            val = round(max(dsp.MIN_GAIN_DB, min(dsp.MAX_GAIN_DB, float(ganancia))), 1)
            self._eq_state["bands"][indice] = val
            self._eq_actualizar()

    @pyqtSlot(str)
    def eqAplicarPreset(self, nombre):
        for p in dsp.BUILTIN_PRESETS:
            if p["nombre"] == nombre:
                self._eq_state["bands"] = [float(x) for x in p["bandas"]]
                self._eq_state["preamp"] = float(p.get("preamp", 0.0))
                self._eq_actualizar()
                return
        custom = (self._eq_state.get("customPresets") or {}).get(nombre)
        if custom:
            self._eq_state["bands"] = [float(x) for x in custom.get("bandas", [0.0] * len(dsp.BAND_FREQS))]
            self._eq_state["preamp"] = float(custom.get("preamp", self._eq_state.get("preamp", 0.0)))
            self._eq_actualizar()

    @pyqtSlot(str)
    def eqGuardarPreset(self, nombre):
        limpio = nombre.strip()
        if not limpio:
            return
        if any(p["nombre"].casefold() == limpio.casefold() for p in dsp.BUILTIN_PRESETS):
            return
        custom = dict(self._eq_state.get("customPresets") or {})
        custom[limpio] = {
            "preamp": float(self._eq_state.get("preamp", 0.0)),
            "bandas": [float(x) for x in self._eq_state["bands"]],
        }
        self._eq_state["customPresets"] = custom
        self._eq_actualizar()

    @pyqtSlot(str)
    def eqBorrarPreset(self, nombre):
        custom = dict(self._eq_state.get("customPresets") or {})
        if nombre in custom:
            del custom[nombre]
            self._eq_state["customPresets"] = custom
            self._eq_actualizar()

    @pyqtSlot()
    def eqReiniciar(self):
        self._eq_state["bands"] = [0.0] * len(dsp.BAND_FREQS)
        self._eq_state["preamp"] = 0.0
        self._eq_actualizar()

    @pyqtSlot(bool)
    def escuchar(self, si):
        self._oye = si
        if self._motor_gst.disponible:
            self._motor_gst.escuchar_nivel(si)

    def oir(self, buf):
        """Mide los graves de lo que está sonando. Solo mientras hay un fondo que lo use."""
        ahora = time.monotonic()
        if not self._oye or ahora - self._antes < 0.033:
            return
        self._antes = ahora
        try:
            formato = buf.format()
            letra = {"Int16": "h", "Int32": "i", "Float": "f"}[formato.sampleFormat().name]
            muestras = memoryview(buf.constData().asstring(buf.byteCount())).cast(letra)
            canales = max(1, formato.channelCount())
            escala = {"h": 32768.0, "i": 2147483648.0, "f": 1.0}[letra]
            paso = 96 * canales                 # promediar tramos deja pasar solo lo grave
            tramos = [sum(muestras[i:i + paso:canales]) / 96 / escala for i in range(0, len(muestras) - paso + 1, paso)]
            golpe = (sum(t * t for t in tramos) / len(tramos)) ** 0.5
        except (KeyError, ValueError, TypeError, ZeroDivisionError, AttributeError):
            return
        self._pico = max(golpe, self._pico * 0.995, 0.02)
        self.nivel.emit(min(1.0, (golpe / self._pico) ** 2))

    # ---------- ventana ----------
    @pyqtSlot(result=bool)
    def botonesDerecha(self):
        try:
            with open(os.path.join(XDG_CONFIG, "islaui", "botones"), encoding="utf-8") as f:
                return f.read().startswith("derecha")
        except OSError:
            return False

    @pyqtSlot(result=int)
    def vidrio(self):
        return cristal_glass_default()

    @pyqtSlot(QObject, int, int, int, bool)
    def desenfocar(self, ventana, ancho, alto, radio, activo):
        if ventana is None:
            return
        self.kwin.apply(ventana, QRect(0, 0, ancho, alto), radio, activo)
        self.opaco.aplicar(ventana, ancho, alto, radio, not activo)     # tapada: KWin no pinta lo de detrás
        ventana.requestUpdate()


# ---------- icono en la bandeja: para pausar o cerrar con la ventana guardada ----------
def bandeja(app, puente):
    icono = QIcon.fromTheme("islaui-musica", QIcon(os.path.join(HERE, "musica.svg")))
    b, menu = QSystemTrayIcon(icono, app), QMenu()

    def accion(texto, orden):
        a = menu.addAction(texto)
        a.triggered.connect(lambda _=False: puente.orden.emit(orden, 0))
        return a

    titulo = menu.addAction("Música")
    titulo.setEnabled(False)
    menu.addSeparator()
    alternar = accion("Reproducir", "alternar")
    anterior = accion("Anterior", "anterior")
    siguiente = accion("Siguiente", "siguiente")
    menu.addSeparator()
    sub = menu.addMenu("Rendimiento")
    grupo = QActionGroup(sub)
    opciones = {}
    for modo, texto in (("auto", "Automático"), ("completo", "Completo (3D y animaciones)"), ("ligero", "Ligero")):
        a = sub.addAction(texto)
        a.setCheckable(True)
        a.setChecked(puente.modo == modo)
        a.triggered.connect(lambda _=False, m=modo: puente.elegir(m))
        grupo.addAction(a)
        opciones[modo] = a

    def segun():
        auto = puente.modo == "auto"
        opciones["auto"].setText("Automático (%s)" % ("ligero" if puente.modesto else "completo") if auto else "Automático")

    puente.rendimiento.connect(segun)
    segun()
    accion("Mostrar Música", "mostrar")
    accion("Salir de Música", "salir")

    def al_dia():
        c, sonando = puente.estado.get("cancion"), puente.estado.get("estado") == "Playing"
        nombre = "%s — %s" % (c["t"], c["a"]) if c else "Música"
        titulo.setText((nombre if len(nombre) <= 48 else nombre[:47] + "…").replace("&", "&&"))
        alternar.setText("Pausar" if sonando else "Reproducir")
        anterior.setEnabled(bool(c))
        siguiente.setEnabled(bool(c))
        b.setToolTip(nombre)

    def pulsado(motivo):
        if motivo == QSystemTrayIcon.ActivationReason.Trigger:
            puente.orden.emit("mostrar", 0)
        elif motivo == QSystemTrayIcon.ActivationReason.MiddleClick:
            puente.orden.emit("alternar", 0)

    puente.cambiado.connect(al_dia)
    b.activated.connect(pulsado)
    b.setContextMenu(menu)
    b._menu = menu              # que no se lo lleve el recolector
    al_dia()
    b.show()
    app.aboutToQuit.connect(b.hide)
    return b


def oido(ventana, puente):
    """Pide a Qt una copia del sonido (Qt 6.8 o posterior); si no se puede, el fondo solo gira."""
    try:
        from PyQt6.QtMultimedia import QAudioBufferOutput, QMediaPlayer
        medio = ventana.findChild(QObject, "medio")
        if not isinstance(medio, QMediaPlayer):
            medio = sip.cast(medio, QMediaPlayer)
        salida = QAudioBufferOutput(ventana)
        salida.audioBufferReceived.connect(puente.oir)
        medio.setAudioBufferOutput(salida)
        return salida
    except (ImportError, AttributeError, TypeError):
        return None


# ---------- MPRIS ----------
@pyqtClassInfo("D-Bus Interface", "org.mpris.MediaPlayer2")
class Raiz(QDBusAbstractAdaptor):
    def __init__(self, padre, puente):
        super().__init__(padre)
        self.p = puente

    CanQuit = pyqtProperty(bool, lambda s: True)
    CanRaise = pyqtProperty(bool, lambda s: True)
    HasTrackList = pyqtProperty(bool, lambda s: False)
    Identity = pyqtProperty(str, lambda s: "Música de Isla")
    DesktopEntry = pyqtProperty(str, lambda s: "org.islaui.musica")
    SupportedUriSchemes = pyqtProperty("QStringList", lambda s: ["file"])
    SupportedMimeTypes = pyqtProperty("QStringList", lambda s: ["audio/mpeg", "audio/flac", "audio/mp4", "audio/ogg"])

    @pyqtSlot()
    def Raise(self):
        self.p.orden.emit("mostrar", 0)

    @pyqtSlot()
    def Quit(self):
        self.p.orden.emit("salir", 0)


@pyqtClassInfo("D-Bus Interface", "org.mpris.MediaPlayer2.Player")
class Reproductor(QDBusAbstractAdaptor):
    def __init__(self, padre, puente):
        super().__init__(padre)
        self.p = puente

    def _metadatos(self):
        c = self.p.estado.get("cancion")
        if not c:
            return {"mpris:trackid": QDBusObjectPath("/org/mpris/MediaPlayer2/TrackList/NoTrack")}
        m = {"mpris:trackid": QDBusObjectPath("/org/islaui/musica/%d" % self.p.estado.get("n", 0)),
             "mpris:length": _i64(c["d"] * 1000), "xesam:title": c["t"], "xesam:artist": _textos([c["a"]]),
             "xesam:album": c["al"], "xesam:url": c["u"]}
        if c.get("c"):
            m["mpris:artUrl"] = c["c"]
        return m

    PlaybackStatus = pyqtProperty(str, lambda s: s.p.estado.get("estado", "Stopped"))
    Metadata = pyqtProperty("QVariantMap", _metadatos)
    Volume = pyqtProperty(float, lambda s: float(s.p.estado.get("volumen", 1)),
                          lambda s, v: s.p.orden.emit("volumen", v))
    Position = pyqtProperty("qlonglong", lambda s: s.p.posicion * 1000)
    Rate = pyqtProperty(float, lambda s: 1.0, lambda s, v: None)
    MinimumRate = pyqtProperty(float, lambda s: 1.0)
    MaximumRate = pyqtProperty(float, lambda s: 1.0)
    Shuffle = pyqtProperty(bool, lambda s: bool(s.p.estado.get("aleatorio")),
                           lambda s, v: s.p.orden.emit("aleatorio", float(v)))
    LoopStatus = pyqtProperty(str, lambda s: ("None", "Playlist", "Track")[s.p.estado.get("repetir", 0)],
                              lambda s, v: s.p.orden.emit("repetir", float(("None", "Playlist", "Track").index(v))
                                                          if v in ("None", "Playlist", "Track") else 0.0))
    CanGoNext = pyqtProperty(bool, lambda s: bool(s.p.estado.get("cancion")))
    CanGoPrevious = pyqtProperty(bool, lambda s: bool(s.p.estado.get("cancion")))
    CanPlay = pyqtProperty(bool, lambda s: True)
    CanPause = pyqtProperty(bool, lambda s: True)
    CanSeek = pyqtProperty(bool, lambda s: bool(s.p.estado.get("cancion")))
    CanControl = pyqtProperty(bool, lambda s: True)

    @pyqtSlot()
    def Next(self):
        self.p.orden.emit("siguiente", 0)

    @pyqtSlot()
    def Previous(self):
        self.p.orden.emit("anterior", 0)

    @pyqtSlot()
    def PlayPause(self):
        self.p.orden.emit("alternar", 0)

    @pyqtSlot()
    def Play(self):
        self.p.orden.emit("seguir", 0)

    @pyqtSlot()
    def Pause(self):
        self.p.orden.emit("pausa", 0)

    @pyqtSlot()
    def Stop(self):
        self.p.orden.emit("parar", 0)

    @pyqtSlot("qlonglong")
    def Seek(self, micro):
        self.p.orden.emit("mover", micro / 1000)

    @pyqtSlot(QDBusObjectPath, "qlonglong")
    def SetPosition(self, pista, micro):
        self.p.orden.emit("ir", micro / 1000)

    @pyqtSlot(str)
    def OpenUri(self, uri):
        self.p.recibir([QUrl(uri).toLocalFile()])


class Mpris:
    def __init__(self, puente):
        self.bus = QDBusConnection.sessionBus()
        self.objeto = QObject()
        self.raiz = Raiz(self.objeto, puente)
        self.rep = Reproductor(self.objeto, puente)
        self.antes = {}
        self.bus.registerObject(RUTA, self.objeto, QDBusConnection.RegisterOption.ExportAdaptors)
        self.ok = self.bus.registerService(SERVICIO)

    def cambio(self):
        ahora = {n: getattr(self.rep, n) for n in ("PlaybackStatus", "Volume", "Shuffle", "LoopStatus", "CanSeek",
                                                   "CanGoNext", "CanGoPrevious")}
        clave = json.dumps([self.rep.p.estado.get("cancion"), self.rep.p.estado.get("n")])
        cambiados = {k: v for k, v in ahora.items() if self.antes.get(k) != v}
        if self.antes.get("clave") != clave:
            cambiados["Metadata"] = self.rep.Metadata
        self.antes = dict(ahora, clave=clave)
        if not cambiados:
            return
        m = QDBusMessage.createSignal(RUTA, "org.freedesktop.DBus.Properties", "PropertiesChanged")
        invalidas = QDBusArgument()
        invalidas.beginArray(QMetaType.Type.QString.value)
        invalidas.endArray()
        m.setArguments(["org.mpris.MediaPlayer2.Player", cambiados, invalidas])
        self.bus.send(m)

    def saltado(self):
        m = QDBusMessage.createSignal(RUTA, "org.mpris.MediaPlayer2.Player", "Seeked")
        m.setArguments([_i64(self.rep.p.posicion * 1000)])
        self.bus.send(m)


def main():
    app = QApplication(sys.argv)               # el icono de la bandeja necesita QtWidgets
    app.setApplicationName("Música")
    app.setDesktopFileName("org.islaui.musica")
    app.setWindowIcon(QIcon.fromTheme("islaui-musica"))
    app.setQuitOnLastWindowClosed(False)        # al cerrar mientras suena, sigue sonando
    archivos = [os.path.abspath(a) for a in sys.argv[1:] if not a.startswith("-")]

    canal = "islaui-musica-%d" % os.getuid()
    candado = QLockFile(os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", canal + ".lock"))
    candado.setStaleLockTime(0)
    if not candado.tryLock(300):
        s = QLocalSocket()
        s.connectToServer(canal)
        if s.waitForConnected(1500):
            s.write(json.dumps(archivos).encode())
            s.waitForBytesWritten(1000)
        return 0
    QLocalServer.removeServer(canal)
    servidor = QLocalServer()
    servidor.listen(canal)

    puente = Puente()
    puente.mpris = Mpris(puente)
    motor = QQmlApplicationEngine()
    motor.rootContext().setContextProperty("Puente", puente)
    motor.load(QUrl.fromLocalFile(os.path.join(HERE, "musica_isla.qml")))
    if not motor.rootObjects():
        subprocess.run(["notify-send", "-a", "IslaUI", "-i", "islaui-musica", "Música",
                        "No se pudo abrir. Instala qt6-qtmultimedia."], check=False)
        return 1
    ventana = motor.rootObjects()[0]
    puente.oido = None if puente.motorGst else oido(ventana, puente)
    icono = bandeja(app, puente)

    def otro():
        s = servidor.nextPendingConnection()

        def atender():
            try:
                rutas = json.loads(bytes(s.readAll()).decode())
            except ValueError:
                rutas = []
            puente.orden.emit("mostrar", 0)
            puente.recibir(rutas)
        s.readyRead.connect(atender)
    servidor.newConnection.connect(otro)
    app.aboutToQuit.connect(lambda: (ventana.metaObject().invokeMethod(ventana, "guardarYa"), puente.eq_guardar_ahora(), puente.detenerAudio()))
    if archivos:
        puente.recibir(archivos)
    QTimer.singleShot(80, lambda: ventana.metaObject().invokeMethod(ventana, "cristal"))
    return app.exec()


if __name__ == "__main__":
    sys.exit(main())
