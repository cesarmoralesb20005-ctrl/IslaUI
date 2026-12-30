"""Motor de audio GStreamer y ecualizador RBJ biquad para Música de Isla.

Integra un banco de filtros `audioiirfilter` (10 bandas gráficas en tiempo real
sobre una cadena extensible de hasta 32 ranuras), preamplificador, auto-preamp
opcional anti-clipping, presets integrados/personalizados y cálculo de curva.
"""

from __future__ import annotations

import cmath
import json
import math
import os
import threading
import time
from typing import Any

from PyQt6.QtCore import QObject, QTimer, pyqtSignal

try:
    import gi

    gi.require_version("Gst", "1.0")
    from gi.repository import Gst

    Gst.init(None)
    _GST_IMPORTADO = True
except Exception:
    Gst = None
    _GST_IMPORTADO = False


XDG_CONFIG = os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config")
EQ_CONFIG_PATH = os.path.join(XDG_CONFIG, "islaui", "musica-eq.json")

BAND_FREQS: tuple[int, ...] = (31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000)
BAND_LABELS: tuple[str, ...] = ("31", "62", "125", "250", "500", "1k", "2k", "4k", "8k", "16k")
BAND_TYPES: tuple[str, ...] = (
    "lowshelf",
    "peaking",
    "peaking",
    "peaking",
    "peaking",
    "peaking",
    "peaking",
    "peaking",
    "peaking",
    "highshelf",
)
BAND_Q: tuple[float, ...] = (0.707, 1.41, 1.41, 1.41, 1.41, 1.41, 1.41, 1.41, 1.41, 0.707)

MIN_GAIN_DB = -15.0
MAX_GAIN_DB = 15.0
MIN_PREAMP_DB = -15.0
MAX_PREAMP_DB = 6.0
NUM_FILTER_SLOTS = 32
DSP_SAMPLE_RATE = 48000.0
CURVE_POINTS = 96

BUILTIN_PRESETS: list[dict[str, Any]] = [
    {"nombre": "Plano", "preamp": 0.0, "bandas": [0.0] * 10},
    {"nombre": "Acústico", "preamp": 0.0, "bandas": [5.5, 5.5, 4.0, 1.0, 0.5, 1.5, 3.5, 5.0, 4.0, 2.5]},
    {"nombre": "Graves Potentes", "preamp": 0.0, "bandas": [9.5, 8.0, 5.5, 2.5, 0.0, -1.5, -0.5, 0.5, 1.5, 2.0]},
    {"nombre": "Reducir Graves", "preamp": 0.0, "bandas": [-10.0, -8.5, -6.0, -3.0, -1.0, 0.0, 0.0, 0.5, 1.0, 1.0]},
    {"nombre": "Clásica", "preamp": 0.0, "bandas": [6.0, 5.0, 3.5, 2.0, -2.5, -2.5, 0.5, 3.0, 5.0, 6.5]},
    {"nombre": "Electrónica", "preamp": 0.0, "bandas": [8.0, 6.5, 3.0, -1.0, -2.5, 1.0, 3.0, 5.0, 7.0, 7.5]},
    {"nombre": "Hip-Hop", "preamp": 0.0, "bandas": [8.5, 7.0, 2.5, 3.5, -2.0, -2.0, 1.5, -1.0, 3.0, 4.5]},
    {"nombre": "Jazz", "preamp": 0.0, "bandas": [5.0, 3.5, 1.5, 2.5, -2.5, -2.5, 0.5, 2.0, 4.0, 5.5]},
    {"nombre": "Pop", "preamp": 0.0, "bandas": [-3.0, 1.5, 4.5, 6.0, 6.5, 5.0, 2.5, -1.5, -2.5, -2.5]},
    {"nombre": "R&B", "preamp": 0.0, "bandas": [4.5, 9.0, 6.5, 2.5, -3.0, -1.5, 2.5, 4.0, 4.0, 5.0]},
    {"nombre": "Rock", "preamp": 0.0, "bandas": [6.5, 5.0, -2.5, -5.0, -3.0, 1.5, 4.0, 6.5, 8.0, 8.0]},
    {"nombre": "Voces", "preamp": 0.0, "bandas": [-5.0, -5.5, -4.0, 2.5, 6.0, 7.0, 5.5, 2.0, -1.5, -3.0]},
    {"nombre": "Realce Agudos", "preamp": 0.0, "bandas": [-1.0, -0.5, 0.0, 0.0, 0.5, 2.0, 5.0, 7.0, 8.5, 9.5]},
    {"nombre": "Modo Nocturno", "preamp": 0.0, "bandas": [-7.5, -5.5, -2.5, 1.5, 3.0, 3.0, 1.5, -2.5, -5.5, -7.5]},
]

CURVE_FREQS: list[float] = [
    20.0 * (1000.0 ** (i / (CURVE_POINTS - 1))) for i in range(CURVE_POINTS)
]


def _clamp(val: float, lo: float, hi: float) -> float:
    return round(max(lo, min(hi, float(val))), 2)


def _clamp_bands(raw: Any) -> list[float]:
    if not isinstance(raw, (list, tuple)):
        return [0.0] * len(BAND_FREQS)
    out = [round(max(MIN_GAIN_DB, min(MAX_GAIN_DB, float(v))), 1) for v in raw[: len(BAND_FREQS)]]
    while len(out) < len(BAND_FREQS):
        out.append(0.0)
    return out


def effective_preamp_db(
    bands: list[float], preamp_db: float, auto_preamp: bool
) -> float:
    """Calcula el preamplificador efectivo en dB (con compensación anti-clipping)."""
    base = max(MIN_PREAMP_DB, min(MAX_PREAMP_DB, float(preamp_db)))
    if auto_preamp and bands:
        peak_pos = max(0.0, *(float(g) for g in bands))
        base = min(base, -peak_pos)
    return round(max(-24.0, min(MAX_PREAMP_DB, base)), 2)


def biquad_coefficients(
    filter_type: str,
    freq_hz: float,
    q: float,
    gain_db: float,
    sample_rate: float = DSP_SAMPLE_RATE,
) -> tuple[list[float], list[float]]:
    """Calcula coeficientes RBJ normalizados ([b0, b1, b2], [1.0, a1, a2]) para GStreamer audioiirfilter."""
    if filter_type not in ("lowpass", "highpass") and abs(gain_db) < 1e-4:
        return [1.0, 0.0, 0.0], [1.0, 0.0, 0.0]

    w0 = 2.0 * math.pi * max(10.0, min(float(freq_hz), sample_rate * 0.49)) / sample_rate
    cos_w = math.cos(w0)
    sin_w = math.sin(w0)
    alpha = sin_w / (2.0 * max(0.1, float(q)))
    a_amp = 10.0 ** (float(gain_db) / 40.0)

    if filter_type == "lowshelf":
        beta = 2.0 * math.sqrt(a_amp) * alpha
        b0 = a_amp * ((a_amp + 1.0) - (a_amp - 1.0) * cos_w + beta)
        b1 = 2.0 * a_amp * ((a_amp - 1.0) - (a_amp + 1.0) * cos_w)
        b2 = a_amp * ((a_amp + 1.0) - (a_amp - 1.0) * cos_w - beta)
        a0 = (a_amp + 1.0) + (a_amp - 1.0) * cos_w + beta
        a1 = -2.0 * ((a_amp - 1.0) + (a_amp + 1.0) * cos_w)
        a2 = (a_amp + 1.0) + (a_amp - 1.0) * cos_w - beta
    elif filter_type == "highshelf":
        beta = 2.0 * math.sqrt(a_amp) * alpha
        b0 = a_amp * ((a_amp + 1.0) + (a_amp - 1.0) * cos_w + beta)
        b1 = -2.0 * a_amp * ((a_amp - 1.0) + (a_amp + 1.0) * cos_w)
        b2 = a_amp * ((a_amp + 1.0) + (a_amp - 1.0) * cos_w - beta)
        a0 = (a_amp + 1.0) - (a_amp - 1.0) * cos_w + beta
        a1 = 2.0 * ((a_amp - 1.0) - (a_amp + 1.0) * cos_w)
        a2 = (a_amp + 1.0) - (a_amp - 1.0) * cos_w - beta
    elif filter_type == "lowpass":
        b0 = (1.0 - cos_w) * 0.5
        b1 = 1.0 - cos_w
        b2 = (1.0 - cos_w) * 0.5
        a0 = 1.0 + alpha
        a1 = -2.0 * cos_w
        a2 = 1.0 - alpha
    elif filter_type == "highpass":
        b0 = (1.0 + cos_w) * 0.5
        b1 = -(1.0 + cos_w)
        b2 = (1.0 + cos_w) * 0.5
        a0 = 1.0 + alpha
        a1 = -2.0 * cos_w
        a2 = 1.0 - alpha
    else:  # peaking
        b0 = 1.0 + alpha * a_amp
        b1 = -2.0 * cos_w
        b2 = 1.0 - alpha * a_amp
        a0 = 1.0 + alpha / a_amp
        a1 = -2.0 * cos_w
        a2 = 1.0 - alpha / a_amp

    return [b0 / a0, b1 / a0, b2 / a0], [1.0, a1 / a0, a2 / a0]


def compute_eq_curve_db(
    bands: list[float],
    preamp_db: float,
    auto_preamp: bool,
    enabled: bool = True,
    sample_rate: float = DSP_SAMPLE_RATE,
) -> list[float]:
    """Evalúa la respuesta en frecuencia (dB) resultante sobre 96 puntos logarítmicos."""
    if not enabled:
        return [0.0] * len(CURVE_FREQS)

    gains = _clamp_bands(bands)
    eff_pre = effective_preamp_db(gains, preamp_db, auto_preamp)
    filters = [
        biquad_coefficients(ftype, float(f0), q, g, sample_rate)
        for ftype, f0, q, g in zip(BAND_TYPES, BAND_FREQS, BAND_Q, gains)
        if abs(g) >= 1e-4
    ]
    curve: list[float] = []
    for f in CURVE_FREQS:
        w = 2.0 * math.pi * f / sample_rate
        z1 = cmath.exp(-1j * w)
        z2 = z1 * z1
        mag_sq = 1.0
        for b, a in filters:
            num = b[0] + b[1] * z1 + b[2] * z2
            den = a[0] + a[1] * z1 + a[2] * z2
            ratio = num / den
            mag_sq *= ratio.real * ratio.real + ratio.imag * ratio.imag
        db = eff_pre + 10.0 * math.log10(max(1e-12, mag_sq))
        curve.append(round(db, 2))
    return curve


def default_eq_state() -> dict[str, Any]:
    return {
        "enabled": False,
        "preamp": 0.0,
        "autoPreamp": False,
        "bands": [0.0] * len(BAND_FREQS),
        "preset": "Plano",
        "customPresets": {},
    }


def load_eq_state(path: str = EQ_CONFIG_PATH) -> dict[str, Any]:
    state = default_eq_state()
    try:
        with open(path, encoding="utf-8") as f:
            raw = json.load(f)
        if not isinstance(raw, dict):
            return state
        state["enabled"] = bool(raw.get("enabled", False))
        state["preamp"] = _clamp(float(raw.get("preamp", 0.0)), MIN_PREAMP_DB, MAX_PREAMP_DB)
        state["autoPreamp"] = bool(raw.get("autoPreamp", False))
        state["bands"] = _clamp_bands(raw.get("bands"))
        state["preset"] = str(raw.get("preset") or "Personalizado")
        custom = raw.get("customPresets")
        if isinstance(custom, dict):
            cleaned: dict[str, Any] = {}
            for name, payload in custom.items():
                cname = str(name).strip()
                if cname and isinstance(payload, dict):
                    cleaned[cname] = {
                        "preamp": _clamp(float(payload.get("preamp", 0.0)), MIN_PREAMP_DB, MAX_PREAMP_DB),
                        "bandas": _clamp_bands(payload.get("bandas")),
                    }
            state["customPresets"] = cleaned
    except (OSError, ValueError, TypeError):
        pass
    return state


def save_eq_state(state: dict[str, Any], path: str = EQ_CONFIG_PATH) -> None:
    try:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as f:
            json.dump(state, f, indent=2, ensure_ascii=False)
    except OSError:
        pass


def gst_disponible() -> bool:
    """Devuelve True si GStreamer y todos los elementos necesarios para DSP están disponibles."""
    if not _GST_IMPORTADO:
        return False
    req = ("playbin3", "audioconvert", "audioresample", "capsfilter", "audioiirfilter", "volume", "level", "autoaudiosink")
    return all(Gst.ElementFactory.find(name) is not None for name in req)


class MotorAudioGst(QObject):
    """Reproductor de audio GStreamer con banco de filtros biquad en tiempo real."""

    estadoCambiado = pyqtSignal(str)      # "Playing" | "Paused" | "Stopped"
    posicionCambiada = pyqtSignal(float)  # ms
    duracionCambiada = pyqtSignal(float)  # ms
    terminado = pyqtSignal()
    errorAudio = pyqtSignal(str)
    nivelAudio = pyqtSignal(float)

    def __init__(self, parent: QObject | None = None) -> None:
        super().__init__(parent)
        self._disponible = gst_disponible()
        self._lock = threading.Lock()
        self._playbin = None
        self._filter_bin = None
        self._filters: list[Any] = []
        self._filter_cache: list[tuple[tuple[float, ...], tuple[float, ...]] | None] = []
        self._preamp_elem = None
        self._preamp_cache: float | None = None
        self._audio_sink = None
        self._estado = "Stopped"
        self._volumen = 0.8
        self._duracion_ms = 0.0
        self._escuchando_nivel = False
        self._pico = 0.02
        self._ultimo_nivel = 0.0
        self._eq_state = default_eq_state()

        self._poll_timer = QTimer(self)
        self._poll_timer.setInterval(200)
        self._poll_timer.timeout.connect(self._consultar_tiempo)

    @property
    def disponible(self) -> bool:
        return self._disponible

    def configurar_eq(self, eq_state: dict[str, Any]) -> None:
        self._eq_state = eq_state
        with self._lock:
            self._aplicar_eq_en_pipeline()

    def escuchar_nivel(self, activo: bool) -> None:
        self._escuchando_nivel = bool(activo)

    def set_volumen(self, vol: float) -> None:
        self._volumen = max(0.0, min(1.0, float(vol)))
        with self._lock:
            if self._playbin is not None:
                self._playbin.set_property("volume", self._volumen)

    def _crear_audio_sink(self):
        # pulsesink en PipeWire/Pulse permite bajar el ringbuffer de 200 ms a 35 ms
        # para que los cambios del ecualizador se escuchen casi al instante.
        if Gst.ElementFactory.find("pulsesink") is not None:
            sink = Gst.ElementFactory.make("pulsesink", "isla_sink")
            if sink is not None:
                sink.set_property("buffer-time", 35000)
                sink.set_property("latency-time", 10000)
                return sink
        sink = Gst.ElementFactory.make("autoaudiosink", "isla_sink")
        if sink is not None:
            def _al_hijo(_bin, child, _name=None):
                for prop, val in (("buffer-time", 35000), ("latency-time", 10000)):
                    if child.find_property(prop) is not None:
                        try:
                            child.set_property(prop, val)
                        except Exception:
                            pass
            sink.connect("child-added", _al_hijo)
        return sink

    def cargar_y_tocar(self, uri: str, tocar: bool = True) -> None:
        if not self._disponible or not uri:
            return
        self.detener()

        playbin = Gst.ElementFactory.make("playbin3", "isla_playbin")
        sink = self._crear_audio_sink()
        filter_bin, preamp_elem, filters = self._construir_filter_bin()
        if playbin is None or sink is None or filter_bin is None:
            self.errorAudio.emit("No se pudo iniciar la cadena de audio GStreamer.")
            return

        playbin.set_property("uri", uri)
        playbin.set_property("volume", self._volumen)
        playbin.set_property("audio-sink", sink)
        playbin.set_property("audio-filter", filter_bin)

        with self._lock:
            self._playbin = playbin
            self._filter_bin = filter_bin
            self._preamp_elem = preamp_elem
            self._filters = filters
            self._filter_cache = [None] * len(filters)
            self._preamp_cache = None
            self._audio_sink = sink
            self._duracion_ms = 0.0
            self._aplicar_eq_en_pipeline()

        bus = playbin.get_bus()
        threading.Thread(target=self._bucle_bus, args=(playbin, bus), daemon=True).start()

        target_state = Gst.State.PLAYING if tocar else Gst.State.PAUSED
        ret = playbin.set_state(target_state)
        if ret == Gst.StateChangeReturn.FAILURE:
            self.errorAudio.emit("Error al abrir el archivo de audio.")
            self.detener()
            return

        self._fijar_estado("Playing" if tocar else "Paused")
        if tocar:
            self._poll_timer.start()

    def pausar(self) -> None:
        with self._lock:
            pb = self._playbin
        if pb is not None:
            pb.set_state(Gst.State.PAUSED)
            self._poll_timer.stop()
            self._fijar_estado("Paused")

    def reanudar(self) -> None:
        with self._lock:
            pb = self._playbin
        if pb is not None:
            pb.set_state(Gst.State.PLAYING)
            self._poll_timer.start()
            self._fijar_estado("Playing")

    def buscar(self, ms: float) -> None:
        with self._lock:
            pb = self._playbin
        if pb is None:
            return
        ns = max(0, int(float(ms) * Gst.MSECOND))
        pb.seek_simple(Gst.Format.TIME, Gst.SeekFlags.FLUSH | Gst.SeekFlags.KEY_UNIT, ns)
        self.posicionCambiada.emit(float(max(0.0, ms)))

    def detener(self) -> None:
        self._poll_timer.stop()
        with self._lock:
            pb = self._playbin
            self._playbin = None
            self._filter_bin = None
            self._preamp_elem = None
            self._filters = []
            self._filter_cache = []
            self._preamp_cache = None
            self._audio_sink = None
            self._duracion_ms = 0.0
        if pb is not None:
            pb.set_state(Gst.State.NULL)
        self._fijar_estado("Stopped")

    def _fijar_estado(self, nuevo: str) -> None:
        if nuevo != self._estado:
            self._estado = nuevo
            self.estadoCambiado.emit(nuevo)

    def _consultar_tiempo(self) -> None:
        with self._lock:
            pb = self._playbin
        if pb is None:
            return
        ok_pos, pos_ns = pb.query_position(Gst.Format.TIME)
        if ok_pos and pos_ns >= 0:
            self.posicionCambiada.emit(pos_ns / Gst.MSECOND)
        ok_dur, dur_ns = pb.query_duration(Gst.Format.TIME)
        if ok_dur and dur_ns > 0:
            dur_ms = dur_ns / Gst.MSECOND
            if abs(dur_ms - self._duracion_ms) > 200:
                self._duracion_ms = dur_ms
                self.duracionCambiada.emit(dur_ms)

    def _construir_filter_bin(self):
        bin_elem = Gst.Bin.new("isla_audio_filter")
        conv_in = Gst.ElementFactory.make("audioconvert", "conv_in")
        resample = Gst.ElementFactory.make("audioresample", "resample_dsp")
        caps_filt = Gst.ElementFactory.make("capsfilter", "caps_dsp")
        conv_mid = Gst.ElementFactory.make("audioconvert", "conv_mid")
        preamp = Gst.ElementFactory.make("volume", "isla_preamp")
        conv_out = Gst.ElementFactory.make("audioconvert", "conv_out")
        level = Gst.ElementFactory.make("level", "isla_level")

        elems = [conv_in, resample, caps_filt, conv_mid, preamp]
        filters = []
        for i in range(NUM_FILTER_SLOTS):
            flt = Gst.ElementFactory.make("audioiirfilter", f"eq_band_{i}")
            if flt is None:
                return None, None, []
            flt.set_property("a", [1.0, 0.0, 0.0])
            flt.set_property("b", [1.0, 0.0, 0.0])
            filters.append(flt)
            elems.append(flt)
        elems.extend([conv_out, level])

        if any(e is None for e in elems):
            return None, None, []

        caps = Gst.Caps.from_string("audio/x-raw,rate=48000,channels=2,format=F32LE")
        caps_filt.set_property("caps", caps)
        level.set_property("message", True)
        level.set_property("interval", 33_000_000)

        for e in elems:
            bin_elem.add(e)
        for prev, nxt in zip(elems, elems[1:]):
            if not prev.link(nxt):
                return None, None, []

        ghost_sink = Gst.GhostPad.new("sink", conv_in.get_static_pad("sink"))
        ghost_src = Gst.GhostPad.new("src", level.get_static_pad("src"))
        bin_elem.add_pad(ghost_sink)
        bin_elem.add_pad(ghost_src)
        return bin_elem, preamp, filters

    def _aplicar_eq_en_pipeline(self) -> None:
        if not self._filters or self._preamp_elem is None:
            return
        st = self._eq_state
        active = bool(st.get("enabled"))
        flat = ([1.0, 0.0, 0.0], [1.0, 0.0, 0.0])
        if not active:
            if self._preamp_cache != 1.0:
                self._preamp_elem.set_property("volume", 1.0)
                self._preamp_cache = 1.0
            key_flat = (tuple(flat[0]), tuple(flat[1]))
            for idx, flt in enumerate(self._filters):
                if self._filter_cache[idx] != key_flat:
                    flt.set_property("b", flat[0])
                    flt.set_property("a", flat[1])
                    self._filter_cache[idx] = key_flat
            return

        bands = _clamp_bands(st.get("bands"))
        eff_pre = effective_preamp_db(bands, float(st.get("preamp", 0.0)), bool(st.get("autoPreamp", False)))
        mult = 10.0 ** (eff_pre / 20.0)
        if self._preamp_cache is None or abs(self._preamp_cache - mult) > 1e-6:
            self._preamp_elem.set_property("volume", mult)
            self._preamp_cache = mult

        for idx, flt in enumerate(self._filters):
            if idx < len(BAND_FREQS):
                b, a = biquad_coefficients(BAND_TYPES[idx], float(BAND_FREQS[idx]), BAND_Q[idx], bands[idx], DSP_SAMPLE_RATE)
            else:
                b, a = flat
            key = (tuple(b), tuple(a))
            if self._filter_cache[idx] != key:
                flt.set_property("b", b)
                flt.set_property("a", a)
                self._filter_cache[idx] = key

    def _bucle_bus(self, playbin, bus) -> None:
        mask = Gst.MessageType.EOS | Gst.MessageType.ERROR | Gst.MessageType.ELEMENT | Gst.MessageType.STATE_CHANGED
        while True:
            msg = bus.timed_pop_filtered(250 * Gst.MSECOND, mask)
            with self._lock:
                vigente = self._playbin is playbin
            if not vigente:
                break
            if msg is None:
                continue
            t = msg.type
            if t == Gst.MessageType.EOS:
                self.terminado.emit()
                break
            elif t == Gst.MessageType.ERROR:
                err, _dbg = msg.parse_error()
                self.errorAudio.emit(err.message if err else "Error de reproducción")
                break
            elif t == Gst.MessageType.STATE_CHANGED and msg.src == playbin:
                _old, new, _pend = msg.parse_state_changed()
                if new == Gst.State.NULL:
                    break
            elif t == Gst.MessageType.ELEMENT and self._escuchando_nivel:
                s = msg.get_structure()
                if s and s.get_name() == "level":
                    ahora = time.monotonic()
                    if ahora - self._ultimo_nivel < 0.03:
                        continue
                    self._ultimo_nivel = ahora
                    vals = s.get_value("rms") if s.has_field("rms") else None
                    if isinstance(vals, (list, tuple)) and vals:
                        try:
                            max_db = max(float(v) for v in vals)
                        except (TypeError, ValueError):
                            max_db = -100.0
                        if max_db > -60.0:
                            lin = ((max_db + 60.0) / 60.0) ** 3
                            self._pico = max(lin, self._pico * 0.995, 0.02)
                            self.nivelAudio.emit(min(1.0, lin / max(0.02, self._pico)))
                        else:
                            self.nivelAudio.emit(0.0)
