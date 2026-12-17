// Dynamic Island v1.1
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Mpris
import Quickshell.Widgets
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Quickshell.Bluetooth
import Quickshell.Services.Pipewire

ShellRoot {
  PanelWindow {
    id: win
    anchors.top: true
    margins.top: cfg.notch ? 0 : 3
    implicitWidth: 560
    implicitHeight: 320
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "isla"
    WlrLayershell.keyboardFocus: abierta && (tab === 2 || tab === 6) ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    mask: Region { item: isla; Region { item: circulos } }

    property bool abierta: false
    property int tab: 0
    property real cpu: 0
    property real ram: 0
    property real gpu: 0
    property real temp: 0
    property var disco: [0, 1]
    readonly property real carga: Math.max(cpu, ram, gpu)
    property var prev: [0, 0]
    property var clips: []
    property var redHist: Array(40).fill(0)
    property var netPrev: [0, 0, 0]
    property real rx: 0
    property real tx: 0
    property real lat: -2
    property real ramUsada: 0
    property real ramTotal: 0
    property int nuevosDesde: 1000000
    property string archivoGrab: ""
    property string pendiente: ""
    onAbiertaChanged: if (!abierta) pendiente = ""
    readonly property color tonoRed: lat === -2 ? "#8e8e93" : (lat < 0 || lat > 150) ? "#ff453a" : lat > 60 ? "#ffd60a" : "#4ade80"
    readonly property bool completa: ToplevelManager.activeToplevel?.fullscreen ?? false
    readonly property var player: Mpris.players.values.find(p => p.isPlaying) ?? Mpris.players.values[0] ?? null
    readonly property bool sonando: player?.isPlaying ?? false

    // Actividades activas en el orden en que se abrieron: la primera va grande, las demás en círculos
    property var orden: []
    readonly property string principal: orden.length > 0 ? orden[0] : ""
    function actualizarOrden() {
      const act = { graba: grab.running, crono: corre, musica: sonando }
      const o = orden.filter(k => act[k])
      for (const k of ["graba", "crono", "musica"]) if (act[k] && !o.includes(k)) o.push(k)
      orden = o
    }
    // Pestaña que se abre al pasar el mouse: la de la actividad principal
    function tabInicial() { return principal === "crono" ? 1 : principal === "musica" ? 0 : tab }
    onCorreChanged: actualizarOrden()
    onSonandoChanged: actualizarOrden()
    Component.onCompleted: actualizarOrden()
    readonly property var tintes: [["#8c1d3f", "Rojo"], ["#1d4ed8", "Azul"], ["#6d28d9", "Morado"], ["#047857", "Verde"], ["#c2410c", "Naranja"], ["#52525b", "Gris"]]
    readonly property var colores: [["#000000", "Negro"], ["#1c1c1e", "Grafito"], ["#1f1147", "Índigo"], ["#0d2b22", "Bosque"], ["#3a0d16", "Vino"], ["#0b1f3a", "Marino"]]

    property var notif: null
    property var avisos: []
    property bool letras: false
    property var versos: []
    property real pos: 0
    property int modo: 0
    property real crono: 0
    property real desde: 0
    property bool corre: false
    property string respuesta: "Escribe una pregunta y pulsa Enter."
    readonly property string cancion: player?.trackTitle ?? ""
    readonly property var nombres: ["Música", "Cronómetro", "Tareas", "Copiado", "Archivos", "Avisos", "Groq", "Ajustes", "Sistema"]
    function mmss(t) { const x = Math.max(0, Math.floor(t)); return String(Math.floor(x / 60)).padStart(2, "0") + ":" + String(x % 60).padStart(2, "0") }
    function ir(n) { tab = (n + nombres.length) % nombres.length; if (tab === 3) lista.running = true }
    function avisar(tipo, titulo, cuerpo) {
      notif = { app: tipo === "tiempo" ? "Temporizador" : "Grabación", tipo: tipo, limpio: true, bt: false, icono: "", titulo: titulo, cuerpo: cuerpo }
      avisos = [notif].concat(avisos).slice(0, 20)
      ocultar.restart()
    }
    function vel(b) { return b >= 1048576 ? (b / 1048576).toFixed(1).replace(".", ",") + " MB/s" : b >= 1024 ? Math.round(b / 1024) + " KB/s" : Math.round(b) + " B/s" }
    function poner(s) { modo = s; corre = false; crono = 0 }
    function pedirLetra() {
      versos = []; letra.running = false
      if (!letras || !cancion) return
      letra.command = ["curl", "-sG", "https://lrclib.net/api/search", "--data-urlencode", "track_name=" + cancion, "--data-urlencode", "artist_name=" + (player?.trackArtist ?? "")]
      Qt.callLater(() => letra.running = true)
    }
    onCancionChanged: pedirLetra()
    onLetrasChanged: pedirLetra()
    Process {
      id: letra
      stdout: StdioCollector {
        onStreamFinished: {
          try {
            const x = JSON.parse(this.text).find(e => e.syncedLyrics)
            win.versos = x.syncedLyrics.split("\n").map(l => l.match(/^\[(\d+):([\d.]+)\]\s*(.*)/)).filter(m => m && m[3]).map(m => ({ t: m[1] * 60 + Number(m[2]), v: m[3] }))
          } catch (e) { win.versos = [] }
        }
      }
    }
    Process {
      id: ia
      stdout: StdioCollector {
        onStreamFinished: {
          try {
            const j = JSON.parse(this.text)
            if (j.error) { win.respuesta = j.error.message; return }
            let t = j.choices[0].message.content ?? ""
            const app = t.match(/\[\[APP:([^\]]+)\]\]/), cmd = t.match(/\[\[CMD:([\s\S]+?)\]\]/)
            t = t.replace(/\[\[(APP|CMD):[\s\S]*?\]\]/g, "").trim()
            if (app) {
              const e = win.buscarApp(app[1])
              if (e) { e.execute(); t += "\n\n✓ Abriendo " + e.name } else t += "\n\n✗ No encontré la app \"" + app[1].trim() + "\""
            }
            if (cmd) win.pendiente = cmd[1].trim()
            win.respuesta = t || "Listo."
          } catch (e) { win.respuesta = "Sin respuesta. Revisa tu internet y la clave." }
        }
      }
    }
    function buscarApp(q) {
      const f = x => String(x ?? "").toLowerCase().normalize("NFD").replace(/[̀-ͯ]/g, "")
      const t = f(q).trim()
      if (t.length < 2) return null
      const apps = DesktopEntries.applications.values.filter(a => !a.noDisplay)
      const nom = a => f(a.name), id = a => f(a.id).replace(/\.desktop$/, "")
      const extra = a => f((a.genericName ?? "") + " " + [].concat(a.keywords ?? []).join(" ") + " " + (a.comment ?? ""))
      return apps.find(a => nom(a) === t) ?? apps.find(a => id(a) === t) ?? apps.find(a => nom(a).startsWith(t)) ?? apps.find(a => nom(a).includes(t)) ?? apps.find(a => id(a).includes(t)) ?? apps.find(a => extra(a).includes(t)) ?? null
    }
    function preguntar(q) {
      // "abre firefox": se abre directo, sin depender de que la IA responda bien
      const m = q.trim().match(/^(?:abre|abrir|abreme|ábreme|inicia|iniciar|lanza|open)\s+(?:el |la |los |las |mi |un |una )?(.+)$/i)
      if (m) {
        const e = buscarApp(m[1])
        if (e) { e.execute(); respuesta = "✓ Abriendo " + e.name; pendiente = ""; return }
      }
      respuesta = "Pensando…"; pendiente = ""
      const apps = DesktopEntries.applications.values.filter(a => !a.noDisplay).map(a => a.name).slice(0, 200).join(", ")
      const sis = "Eres el asistente de una isla dinámica en Linux (CachyOS con Hyprland). Responde siempre en español y muy breve (máximo 3 frases). Si el usuario pide abrir una aplicación, responde con una frase corta y añade al final [[APP:nombre]] usando exactamente un nombre de esta lista: " + apps + ". Si pide algo que requiere la terminal (volumen, brillo, apagar, mover archivos, etc.), explica en una frase y añade al final [[CMD:comando]] con un solo comando de shell completo (en este sistema se usa wpctl o pactl para el audio y brightnessctl para el brillo). Usa como máximo un marcador por respuesta y nunca lo uses si el usuario no pidió una acción."
      ia.command = ["sh", "-c", "curl -s https://api.groq.com/openai/v1/chat/completions -H \"Authorization: Bearer $(cat ~/.config/isla-groq.key)\" -H 'Content-Type: application/json' -d \"$1\"", "_", JSON.stringify({ model: "qwen/qwen3.8-27b", reasoning_format: "hidden", messages: [{ role: "system", content: sis }, { role: "user", content: q }] })]
      ia.running = true
    }
    Timer {
      interval: 200; repeat: true; running: win.abierta || win.corre || grab.running || (win.letras && win.sonando)
      onTriggered: {
        win.pos = win.player?.position ?? 0
        if (grab.running) win.grabado = (Date.now() - win.inicio) / 1000
        if (win.corre) {
          win.crono = (Date.now() - win.desde) / 1000
          if (win.modo && win.crono >= win.modo) { win.corre = false; win.crono = win.modo; win.abierta = false; win.avisar("tiempo", "Se acabó el tiempo", win.modo === 60 ? "Temporizador de 1 minuto" : "Temporizador de " + win.modo / 60 + " minutos") }
        }
      }
    }
    readonly property string arte: player?.trackArtUrl ?? ""

    // Escucha las notificaciones sin quitarle el puesto a MacShell
    Process {
      running: true
      command: ["busctl", "--user", "--json=short", "monitor", "--match=type='method_call',interface='org.freedesktop.Notifications',member='Notify'"]
      stdout: SplitParser {
        onRead: linea => {
          try {
            const m = JSON.parse(linea)
            if (m.member !== "Notify") return
            const d = m.payload.data
            const h = d[6] ?? {}
            const ic = String(h["image-path"]?.data || d[2] || h["desktop-entry"]?.data || d[0].toLowerCase())
            win.notif = { app: d[0], titulo: d[3], cuerpo: d[4].replace(/<[^>]*>/g, ""), bt: false, icono: ic.startsWith("/") ? "file://" + ic : ic.startsWith("file:") ? ic : Quickshell.iconPath(ic, "dialog-information") }
            win.avisos = [win.notif].concat(win.avisos).slice(0, 20)
            ocultar.restart()
          } catch (e) {}
        }
      }
    }
    Timer { id: ocultar; interval: 5000; onTriggered: win.notif = null }

    // Ajustes y archivos guardados
    FileView {
      path: Quickshell.env("HOME") + "/.config/isla.json"
      printErrors: false
      onAdapterUpdated: writeAdapter()
      JsonAdapter {
        id: cfg
        property bool animar: true
        property bool h24: true
        property bool cristal: false
        property var tareas: []
        property bool juego: false
        property bool difum: true
        property string tinte: "#8c1d3f"
        property bool notch: false
        property string color: "#000000"
        property int estilo: 0
        property bool lento: false
        property bool achicar: true
        property var archivos: []
      }
    }

    function guardar(texto) {
      const nuevos = texto.split(/\r?\n/).filter(u => u.startsWith("file://") && !cfg.archivos.includes(u))
      if (nuevos.length === 0) return
      nuevosDesde = cfg.archivos.length
      cfg.archivos = cfg.archivos.concat(nuevos)
      salto.restart()
    }

    // Uso de CPU y RAM
    Process {
      id: stats
      command: ["sh", "-c", "head -n1 /proc/stat; grep -E '^(MemTotal|MemAvailable)' /proc/meminfo; g=$(cat /sys/class/drm/card*/device/gpu_busy_percent 2>/dev/null | head -n1); echo ${g:-0}; t=$(for h in /sys/class/hwmon/hwmon*; do [ \"$(cat $h/name)\" = k10temp ] && cat $h/temp1_input; done); echo ${t:-0}; df -P / | awk 'NR==2{print $3, $2}'; awk -F'[: ]+' 'NR>2&&$2!~/^(lo|veth|docker|br-)/{r+=$3;t+=$11}END{print r+0, t+0}' /proc/net/dev; cat /sys/class/drm/card*/device/hwmon/hwmon*/temp1_input 2>/dev/null | head -n1"]
      stdout: StdioCollector {
        onStreamFinished: {
          const l = this.text.split("\n")
          const c = l[0].trim().split(/\s+/).slice(1, 9).map(Number)
          const total = c.reduce((a, b) => a + b, 0), idle = c[3] + c[4]
          const dt = total - win.prev[0]
          if (dt > 0) win.cpu = 1 - (idle - win.prev[1]) / dt
          win.prev = [total, idle]
          win.gpu = Number(l[3]) / 100
          win.temp = Number(l[4]) / 1000
          win.disco = l[5].split(" ").map(Number)
          win.gtemp = Number(l[7] || 0) / 1000
          const mt = Number(l[1].split(/\s+/)[1]), ma = Number(l[2].split(/\s+/)[1])
          win.ram = 1 - ma / mt
          win.ramTotal = mt / 1048576
          win.ramUsada = (mt - ma) / 1048576
          const n = (l[6] || "0 0").split(" ").map(Number), ahora = Date.now()
          if (win.netPrev[2] > 0) {
            const dt = (ahora - win.netPrev[2]) / 1000
            win.rx = Math.max(0, (n[0] - win.netPrev[0]) / dt)
            win.tx = Math.max(0, (n[1] - win.netPrev[1]) / dt)
            win.redHist = win.redHist.concat([win.rx + win.tx]).slice(-40)
          }
          win.netPrev = [n[0], n[1], ahora]
        }
      }
    }
    Timer { interval: 2000; running: true; repeat: true; triggeredOnStart: true; onTriggered: stats.running = true }

    // Calidad de la red: latencia hacia 1.1.1.1 (solo mide con el menú Sistema abierto)
    Process {
      id: ping
      command: ["sh", "-c", "ping -c1 -W1 1.1.1.1 2>/dev/null | awk -F'time=' 'NF>1{split($2,a,\" \"); print a[1]}'"]
      stdout: StdioCollector { onStreamFinished: { const t = parseFloat(this.text); win.lat = isNaN(t) ? -1 : t } }
    }
    Timer { interval: 4000; repeat: true; running: win.abierta && win.tab === 8; triggeredOnStart: true; onTriggered: if (!ping.running) ping.running = true }

    Process {
      id: lista
      command: ["sh", "-c", "cliphist list | head -n 30"]
      stdout: StdioCollector { onStreamFinished: win.clips = this.text.split("\n").filter(x => x) }
    }
    Process {
      id: pegar
      command: ["wl-paste", "-t", "text/uri-list"]
      stdout: StdioCollector { onStreamFinished: win.guardar(this.text) }
    }

    Timer { id: cerrar; interval: 600; onTriggered: win.abierta = false }
    Timer { id: cierraTap; interval: 2500; onTriggered: if (!sobreIsla.hovered) win.abierta = false }

    component Boton: Rectangle {
      property alias text: t.text
      property bool activo: false
      signal pulsado()
      width: t.implicitWidth + 20; height: 28; radius: 14
      color: activo ? "#48484f" : "#1c1c1e"
      Text { id: t; anchors.centerIn: parent; color: "white"; font.pixelSize: 12 }
      TapHandler { onTapped: parent.pulsado() }
    }

    component Oreja: Canvas {
      property bool derecha: false
      property color tono
      width: 12; height: 12
      onTonoChanged: requestPaint()
      onPaint: {
        const g = getContext("2d")
        g.reset(); if (derecha) { g.translate(12, 0); g.scale(-1, 1) }
        g.fillStyle = tono
        g.beginPath(); g.moveTo(0, 0); g.lineTo(12, 0); g.lineTo(12, 12); g.arc(0, 12, 12, 0, -Math.PI / 2, true); g.fill()
      }
    }
    Oreja { visible: cfg.notch; tono: cfg.color; anchors.right: isla.left }
    Oreja { visible: cfg.notch; tono: cfg.color; anchors.left: isla.right; derecha: true }

    // Actividades secundarias: círculos a la derecha de la isla o del notch
    Row {
      id: circulos
      x: isla.x + isla.width + (cfg.notch ? 18 : 8)
      y: cfg.notch ? 1 : 0
      spacing: 6
      Repeater {
        model: win.orden.slice(1)
        delegate: Rectangle {
          id: bola
          required property string modelData
          visible: !win.abierta && !isla.aviso && !isla.mini
          width: 32; height: 32; radius: 16
          color: cfg.cristal ? Qt.alpha(cfg.color, 0.72) : cfg.color
          NumberAnimation on scale { from: 0; to: 1; duration: 350; easing.type: Easing.OutBack }
          ClippingRectangle {
            visible: bola.modelData === "musica"
            anchors { fill: parent; margins: 3 }
            radius: width / 2; color: "#2c2c2e"
            Image { anchors.fill: parent; source: win.arte; fillMode: Image.PreserveAspectCrop }
            Text { visible: win.arte === ""; anchors.centerIn: parent; color: "white"; text: "♪" }
          }
          Item {
            visible: bola.modelData === "crono"
            anchors.centerIn: parent; width: 20; height: 20
            Rectangle { anchors.fill: parent; radius: 10; color: "transparent"; border.width: 2; border.color: "#ff9f0a" }
            Rectangle { x: 9; y: 4; width: 2; height: 7; radius: 1; color: "#ff9f0a" }
            Rectangle { x: 9; y: 9; width: 5; height: 2; radius: 1; color: "#ff9f0a" }
          }
          Rectangle {
            visible: bola.modelData === "graba"
            anchors.centerIn: parent; width: 14; height: 14; radius: 7; color: "#ff3b30"
            SequentialAnimation on opacity { running: grab.running; loops: Animation.Infinite; NumberAnimation { to: 0.35; duration: 700 } NumberAnimation { to: 1; duration: 700 } }
          }
          TapHandler {
            onTapped: {
              win.tab = bola.modelData === "musica" ? 0 : bola.modelData === "crono" ? 1 : 7
              cerrar.stop(); win.abierta = true; cierraTap.restart()
            }
          }
        }
      }
    }

    component Control: Rectangle {
      id: ctl
      property string tipo
      property bool activo: false
      property bool redondo: true
      signal pulsado()
      width: 42; height: 42; radius: 21
      color: redondo ? "#2c2c2e" : "transparent"
      scale: toque.pressed ? 0.88 : 1
      Behavior on scale { NumberAnimation { duration: 100 } }
      Canvas {
        anchors.centerIn: parent
        width: 20; height: 20
        property string t: ctl.tipo
        property bool a: ctl.activo
        onTChanged: requestPaint()
        onAChanged: requestPaint()
        onPaint: {
          const g = getContext("2d")
          g.reset(); g.fillStyle = g.strokeStyle = a ? "#ff4d0a" : "white"; g.lineWidth = 2
          const tri = (x1, x2) => { g.beginPath(); g.moveTo(x1, 4); g.lineTo(x2, 10); g.lineTo(x1, 16); g.fill() }
          const linea = p => { g.beginPath(); g.moveTo(p[0], p[1]); for (let i = 2; i < p.length; i += 2) g.lineTo(p[i], p[i + 1]); g.stroke() }
          if (t === "play") tri(6, 16)
          if (t === "pausa") { g.fillRect(5, 4, 3, 12); g.fillRect(12, 4, 3, 12) }
          if (t === "sigue") { tri(4, 13); g.fillRect(13, 4, 3, 12) }
          if (t === "antes") { tri(16, 7); g.fillRect(4, 4, 3, 12) }
          if (t === "azar") { linea([2, 5, 6, 5, 13, 15, 18, 15]); linea([2, 15, 6, 15, 13, 5, 18, 5]); linea([15, 2, 18, 5, 15, 8]); linea([15, 12, 18, 15, 15, 18]) }
          if (t === "repetir") { linea([3, 11, 3, 6, 17, 6]); linea([14, 3, 17, 6, 14, 9]); linea([17, 9, 17, 14, 3, 14]); linea([6, 11, 3, 14, 6, 17]) }
        }
      }
      TapHandler { id: toque; onTapped: ctl.pulsado() }
    }

    property real gtemp: 0
    property real grabado: 0
    property real inicio: 0
    readonly property string verso: { let v = ""; for (const x of versos) { if (x.t > pos) break; v = x.v } return v }
    readonly property bool mudo: Pipewire.defaultAudioSource?.audio?.muted ?? false
    PwObjectTracker { objects: [Pipewire.defaultAudioSource] }

    Instantiator {
      model: Bluetooth.devices
      delegate: Timer {
        required property var modelData
        readonly property bool unido: modelData.connected
        interval: 2500
        onUnidoChanged: unido ? restart() : stop()
        onTriggered: {
          win.notif = { app: "Bluetooth", bt: true, icono: "", titulo: modelData.name, cuerpo: "Conectado" + (modelData.batteryAvailable ? "  ·  Batería " + Math.round(modelData.battery * 100) + " %" : "") }
          win.avisos = [win.notif].concat(win.avisos).slice(0, 20)
          ocultar.restart()
        }
      }
    }

    Process {
      id: grab
      command: ["sh", "-c", "f=\"$(xdg-user-dir VIDEOS)/grabacion-$(date +%F_%H-%M-%S).mp4\"; echo \"$f\"; exec wf-recorder --audio=\"$(pactl get-default-sink).monitor\" -f \"$f\""]
      stdout: SplitParser { onRead: l => { if (l.startsWith("/") && l.endsWith(".mp4")) win.archivoGrab = l } }
      onRunningChanged: {
        if (running) { win.inicio = Date.now(); win.grabado = 0; win.archivoGrab = "" }
        else if (win.archivoGrab && Date.now() - win.inicio > 1500) { win.abierta = false; win.avisar("grab", "Grabación guardada", win.archivoGrab.split("/").pop()) }
        win.actualizarOrden()
      }
    }
    function grabar() { if (grab.running) grab.signal(2); else { abierta = false; grab.running = true } }
    function capturar(area) {
      abierta = false
      Quickshell.execDetached(["sh", "-c", "sleep 0.8; f=\"$(xdg-user-dir PICTURES)/captura-$(date +%F_%H-%M-%S).png\"; " + (area ? "grim -g \"$(slurp)\" \"$f\"" : "grim \"$f\"") + " && wl-copy < \"$f\" && notify-send -i \"$f\" 'Captura guardada' \"$f\""])
    }

    component Avatar: Item {
      property var dato
      width: 34; height: 34
      Rectangle {
        anchors.fill: parent; radius: 17; color: "#0a84ff"; visible: dato?.bt ?? false
        Text { anchors.centerIn: parent; color: "white"; font.pixelSize: 20; text: "ᛒ" }
      }
      Image { anchors.fill: parent; visible: !(dato?.bt ?? false) && !(dato?.tipo ?? ""); source: dato?.icono ?? ""; fillMode: Image.PreserveAspectFit }
      Rectangle {
        anchors.fill: parent; radius: width * 0.32; visible: (dato?.tipo ?? "") !== ""
        color: dato?.tipo === "tiempo" ? "#33ff9f0a" : "#3330d158"
        Canvas {
          anchors.centerIn: parent; width: 20; height: 20
          property string k: dato?.tipo ?? ""
          onKChanged: requestPaint()
          onPaint: {
            const g = getContext("2d")
            g.reset(); g.lineWidth = 1.8; g.lineCap = "round"; g.lineJoin = "round"
            if (k === "tiempo") {
              g.strokeStyle = g.fillStyle = "#ff9f0a"
              g.beginPath(); g.moveTo(4, 2); g.lineTo(16, 2); g.moveTo(4, 18); g.lineTo(16, 18); g.stroke()
              g.beginPath(); g.moveTo(5.5, 2); g.lineTo(5.5, 5); g.lineTo(10, 10); g.lineTo(5.5, 15); g.lineTo(5.5, 18)
              g.moveTo(14.5, 2); g.lineTo(14.5, 5); g.lineTo(10, 10); g.lineTo(14.5, 15); g.lineTo(14.5, 18); g.stroke()
              g.beginPath(); g.moveTo(7.5, 16); g.lineTo(12.5, 16); g.lineTo(10, 13); g.closePath(); g.fill()
            } else if (k === "grab") {
              g.strokeStyle = g.fillStyle = "#30d158"
              g.strokeRect(2.5, 3.5, 15, 13)
              g.beginPath(); g.moveTo(6.5, 3.5); g.lineTo(6.5, 16.5); g.moveTo(13.5, 3.5); g.lineTo(13.5, 16.5); g.moveTo(6.5, 10); g.lineTo(13.5, 10); g.stroke()
              ;[5.5, 8.5, 11.5, 14].forEach(y => { g.fillRect(3.4, y, 2, 1.6); g.fillRect(14.6, y, 2, 1.6) })
            }
          }
        }
      }
    }

    component Icono: Rectangle {
      property string tipo
      property string nombre
      property bool activo: false
      property var clave
      signal pulsado()
      signal ayuda(string t)
      width: 36; height: 36; radius: 12
      color: activo ? "#58585e" : "#1c1c1e"
      scale: tap.pressed ? 0.9 : 1
      Behavior on color { ColorAnimation { duration: 200 } }
      Behavior on scale { NumberAnimation { duration: 100 } }
      Canvas {
        id: lienzo
        anchors.centerIn: parent; width: 24; height: 24
        property string t: parent.tipo
        property var k: parent.clave
        onTChanged: requestPaint()
        onKChanged: requestPaint()
        onPaint: {
          const g = getContext("2d")
          g.reset(); g.lineWidth = 2; g.lineCap = "round"; g.lineJoin = "round"
          g.strokeStyle = "white"; g.fillStyle = "white"
          const rr = (x, y, w, h, r) => { g.beginPath(); g.moveTo(x + r, y); g.arcTo(x + w, y, x + w, y + h, r); g.arcTo(x + w, y + h, x, y + h, r); g.arcTo(x, y + h, x, y, r); g.arcTo(x, y, x + w, y, r); g.closePath() }
          const esq = () => { [[3,8,3,3,8,3],[16,3,21,3,21,8],[21,16,21,21,16,21],[8,21,3,21,3,16]].forEach(p => { g.beginPath(); g.moveTo(p[0], p[1]); g.lineTo(p[2], p[3]); g.lineTo(p[4], p[5]); g.stroke() }) }
          const ruta = p => { g.beginPath(); g.moveTo(p[0], p[1]); for (let i = 2; i < p.length; i += 2) g.lineTo(p[i], p[i + 1]); g.stroke() }
          if (t === "notch") { rr(2, 4, 20, 15, 3); g.stroke(); g.fillRect(8, 4, 8, 4) }
          if (t === "isla") { rr(3, 9, 18, 7, 3.5); g.stroke() }
          if (t === "hora") { g.beginPath(); g.arc(12, 12, 9.5, 0, 6.3); g.stroke(); g.font = "bold 9px sans-serif"; g.textAlign = "center"; g.fillText(k ? "24" : "12", 12, 15.5) }
          if (t === "cristal") { ruta([12, 2, 21, 10, 12, 22, 3, 10, 12, 2]); ruta([3, 10, 21, 10]) }
          if (t === "difum") { const gr = g.createLinearGradient(0, 3, 0, 21); gr.addColorStop(0, "rgba(255,255,255,0)"); gr.addColorStop(1, "rgba(255,255,255,1)"); g.fillStyle = gr; g.beginPath(); g.arc(12, 12, 9, 0, 6.3); g.fill(); g.beginPath(); g.arc(12, 12, 9.5, 0, 6.3); g.stroke() }
          if (t === "anim") { g.beginPath(); g.moveTo(12, 2); g.quadraticCurveTo(12, 12, 22, 12); g.quadraticCurveTo(12, 12, 12, 22); g.quadraticCurveTo(12, 12, 2, 12); g.quadraticCurveTo(12, 12, 12, 2); g.fill() }
          if (t === "estilo") { g.fillRect(4, k === 0 ? 10 : 12, 3, k === 0 ? 10 : 8); g.fillRect(10, k === 1 ? 8 : 4, 3, k === 1 ? 12 : 16); g.fillRect(16, 7, 3, 13); if (k === 2) { g.clearRect(0, 0, 24, 24); [5, 12, 19].forEach(x => { g.beginPath(); g.arc(x, 12, 2.5, 0, 6.3); g.fill() }) } }
          if (t === "lenta") ruta([6, 3, 18, 3, 6, 21, 18, 21, 6, 3])
          if (t === "achicar") { ruta([4, 4, 10, 10]); ruta([10, 5, 10, 10, 5, 10]); ruta([20, 20, 14, 14]); ruta([14, 19, 14, 14, 19, 14]) }
          if (t === "captura") { esq(); ruta([7, 17, 11, 12, 14, 15, 17, 11]); g.beginPath(); g.arc(9, 8.5, 1.5, 0, 6.3); g.fill() }
          if (t === "recortar") { ruta([7, 2, 7, 17, 22, 17]); ruta([2, 7, 17, 7, 17, 22]) }
          if (t === "grabar") { esq(); rr(7, 9, 7, 7, 2); g.fill(); g.beginPath(); g.moveTo(15, 11.5); g.lineTo(18, 9.5); g.lineTo(18, 15.5); g.lineTo(15, 13.5); g.fill() }
          if (t === "tinte") { g.fillStyle = k; g.beginPath(); g.moveTo(12, 3); g.bezierCurveTo(16, 8, 19, 11, 19, 15); g.arc(12, 15, 7, 0, Math.PI, false); g.bezierCurveTo(5, 11, 8, 8, 12, 3); g.closePath(); g.fill(); g.stroke() }
          if (t === "colisla") { g.fillStyle = k; rr(3, 8, 18, 8, 4); g.fill(); g.stroke() }
          if (t === "juego") { rr(2, 7, 20, 11, 5); g.stroke(); ruta([7, 12.5, 11, 12.5]); ruta([9, 10.5, 9, 14.5]); g.beginPath(); g.arc(15.5, 11.5, 1, 0, 6.3); g.fill(); g.beginPath(); g.arc(18, 13.5, 1, 0, 6.3); g.fill() }
        }
      }
      HoverHandler { onHoveredChanged: parent.ayuda(hovered ? parent.nombre : "") }
      TapHandler { id: tap; onTapped: parent.pulsado() }
    }

    component Anillo: Canvas {
      width: 17; height: 17
      property real v: win.carga
      Behavior on v { NumberAnimation { duration: 600 } }
      onVChanged: requestPaint()
      onPaint: {
        const g = getContext("2d"), c = width / 2
        g.reset(); g.lineWidth = 3
        g.strokeStyle = "#3a3a3c"; g.beginPath(); g.arc(c, c, c - 2, 0, 2 * Math.PI); g.stroke()
        g.strokeStyle = v > 0.85 ? "#ff453a" : v > 0.65 ? "#ffd60a" : "#4ade80"
        g.beginPath(); g.arc(c, c, c - 2, -Math.PI / 2, -Math.PI / 2 + 2 * Math.PI * v); g.stroke()
      }
    }
    component Aro: Item {
      id: aro
      property real v: 0
      property real alto: 0.65
      property real critico: 0.85
      property string nombre
      property string detalle
      property real anim: v
      Behavior on anim { NumberAnimation { duration: 600 } }
      readonly property color tono: v > critico ? "#ff453a" : v > alto ? "#ffd60a" : "#4ade80"
      width: 75; height: 86
      Canvas {
        id: arco
        anchors.horizontalCenter: parent.horizontalCenter
        width: 56; height: 56
        property real p: aro.anim
        property color k: aro.tono
        onPChanged: requestPaint()
        onKChanged: requestPaint()
        onPaint: {
          const g = getContext("2d"), c = width / 2
          g.reset(); g.lineWidth = 6; g.lineCap = "round"
          g.strokeStyle = "#2c2c2e"; g.beginPath(); g.arc(c, c, c - 4, 0, 2 * Math.PI); g.stroke()
          g.strokeStyle = k; g.beginPath(); g.arc(c, c, c - 4, -Math.PI / 2, -Math.PI / 2 + 2 * Math.PI * Math.max(0.02, Math.min(1, p))); g.stroke()
        }
      }
      Text { anchors.centerIn: arco; color: "white"; font.bold: true; font.pixelSize: 14; text: Math.round(aro.v * 100) + "%" }
      Text { y: 58; width: parent.width; horizontalAlignment: Text.AlignHCenter; color: "#e5e5ea"; font.pixelSize: 11; text: aro.nombre }
      Text { y: 72; width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; color: "#8e8e93"; font.pixelSize: 9; text: aro.detalle }
    }
    component Linea: Canvas {
      property var datos: []
      property color tono: "#4ade80"
      onDatosChanged: requestPaint()
      onTonoChanged: requestPaint()
      onPaint: {
        const g = getContext("2d"), d = datos
        g.reset()
        if (d.length < 2) return
        const mx = Math.max(1024, ...d), paso = width / 39
        g.lineWidth = 1.5; g.lineJoin = "round"; g.strokeStyle = tono
        g.beginPath()
        d.forEach((v, i) => { const x = width - (d.length - 1 - i) * paso, y = height - 2 - (height - 4) * v / mx; if (i === 0) g.moveTo(x, y); else g.lineTo(x, y) })
        g.stroke()
      }
    }
    component Pagina: Item {
      property int n
      property int actual
      anchors.fill: parent
      opacity: actual === n ? 1 : 0
      visible: opacity > 0
      enabled: actual === n
      transform: Translate { x: (n - actual) === 0 ? 0 : (n > actual ? 50 : -50); Behavior on x { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } } }
      Behavior on opacity { NumberAnimation { duration: 280 } }
    }
    component Flecha: Text {
      signal pulsado()
      color: "white"; font.pixelSize: 24; width: 22; horizontalAlignment: Text.AlignHCenter
      opacity: sobre.hovered ? 1 : 0.22
      Behavior on opacity { NumberAnimation { duration: 200 } }
      HoverHandler { id: sobre }
      TapHandler { onTapped: parent.pulsado() }
    }

    Rectangle {
      id: isla
      readonly property string estado: {
        if (win.abierta) return ""
        if (win.notif) return "aviso"
        if (win.principal === "graba" || win.principal === "crono") return win.principal
        if (cfg.juego) return "juego"
        return win.letras && win.sonando && win.verso ? "letra" : "reposo"
      }
      readonly property bool mini: win.completa && cfg.achicar && (estado === "reposo" || estado === "letra")
      readonly property bool aviso: win.notif !== null && !win.abierta
      readonly property bool doble: win.abierta && win.tab === 0 && win.letras
      anchors.horizontalCenter: parent.horizontalCenter
      width: doble ? 540 : win.abierta ? 370 : aviso ? 360 : mini ? 70 : estado === "graba" || estado === "crono" ? 150 : estado === "juego" ? 470 : estado === "letra" ? Math.max(210, Math.min(520, medida.advanceWidth + 96)) : win.arte ? 220 : 190
      height: win.abierta ? (win.tab === 7 ? 272 : win.tab === 8 ? 214 : win.tab === 6 ? 210 : 168) : aviso ? 70 : mini ? 7 : 32
      radius: win.abierta || aviso ? 24 : height / 2
      topLeftRadius: cfg.notch ? 0 : radius
      topRightRadius: cfg.notch ? 0 : radius
      color: cfg.cristal ? Qt.alpha(cfg.color, 0.72) : cfg.color
      clip: true
      Behavior on width { NumberAnimation { duration: cfg.lento ? 700 : 420; easing.type: Easing.OutBack; easing.overshoot: 0.9 } }
      Behavior on height { NumberAnimation { duration: cfg.lento ? 700 : 420; easing.type: Easing.OutBack; easing.overshoot: 0.9 } }
      Behavior on radius { NumberAnimation { duration: 300 } }
      SequentialAnimation {
        id: salto
        NumberAnimation { target: isla; property: "scale"; to: 1.06; duration: 120 }
        NumberAnimation { target: isla; property: "scale"; to: 1; duration: 300; easing.type: Easing.OutBack }
      }

      HoverHandler {
        id: sobreIsla
        onHoveredChanged: {
          if (hovered) { cerrar.stop(); if (!cfg.juego && win.principal !== "graba") { if (!win.abierta) win.tab = win.tabInicial(); win.abierta = true } }
          else cerrar.restart()
        }
      }
      DropArea {
        id: soltar
        anchors.fill: parent
        onEntered: { cerrar.stop(); win.abierta = true; win.tab = 4 }
        onDropped: drop => { win.guardar(drop.urls.map(u => u.toString()).join("\n")); drop.accept() }
      }

      // Aviso al arrastrar un archivo
      Item {
        id: suelta
        z: 10
        anchors { fill: parent; leftMargin: 34; rightMargin: 34; topMargin: 8; bottomMargin: 17 }
        opacity: soltar.containsDrag && win.abierta ? 1 : 0; visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 200 } }
        Rectangle { anchors.fill: parent; radius: 18; color: Qt.alpha(cfg.color, 0.94) }
        Shape {
          anchors.fill: parent
          layer.enabled: true; layer.samples: 4
          ShapePath {
            strokeColor: "white"; strokeWidth: 2; fillColor: "transparent"
            strokeStyle: ShapePath.DashLine; dashPattern: [3, 2.5]
            PathSvg {
              path: {
                const w = suelta.width, h = suelta.height, r = Math.max(1, Math.min(18, w / 2 - 1, h / 2 - 1))
                return `M ${r + 1} 1 H ${w - r - 1} A ${r} ${r} 0 0 1 ${w - 1} ${r + 1} V ${h - r - 1} A ${r} ${r} 0 0 1 ${w - r - 1} ${h - 1} H ${r + 1} A ${r} ${r} 0 0 1 1 ${h - r - 1} V ${r + 1} A ${r} ${r} 0 0 1 ${r + 1} 1 Z`
              }
            }
          }
        }
        Column {
          anchors.centerIn: parent; spacing: 8
          Canvas {
            anchors.horizontalCenter: parent.horizontalCenter; width: 44; height: 44
            onPaint: {
              const g = getContext("2d")
              g.reset()
              g.fillStyle = "#8e8e93"; g.fillRect(8, 20, 28, 10)
              g.fillStyle = "white"; g.fillRect(19, 3, 6, 15)
              g.beginPath(); g.moveTo(12, 15); g.lineTo(32, 15); g.lineTo(22, 25); g.closePath(); g.fill()
              g.beginPath(); g.moveTo(5, 28); g.lineTo(39, 28); g.lineTo(39, 38); g.lineTo(5, 38); g.closePath(); g.fill()
              g.fillStyle = "#1c1c1e"; g.beginPath(); g.moveTo(14, 28); g.lineTo(30, 28); g.lineTo(26, 33); g.lineTo(18, 33); g.closePath(); g.fill()
            }
          }
          Text { anchors.horizontalCenter: parent.horizontalCenter; color: "white"; font.pixelSize: 16; font.bold: true; text: "Suelta para agregar" }
        }
      }

      // Difuminado con la portada
      ClippingRectangle {
        anchors.fill: parent; radius: isla.radius; color: "transparent"
        opacity: win.abierta && win.tab === 0 && win.arte ? 0.55 : 0
        Behavior on opacity { NumberAnimation { duration: 400 } }
        Image { id: fondo; anchors.fill: parent; source: win.arte; fillMode: Image.PreserveAspectCrop; visible: false }
        MultiEffect { anchors.fill: parent; source: fondo; blurEnabled: true; blur: 1; blurMax: 64; brightness: -0.25 }
      }

      // Reposo
      Item {
        id: reposo
        anchors.fill: parent
        opacity: isla.estado === "reposo" && !isla.mini ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 220 } }
        Anillo { x: 11; anchors.verticalCenter: parent.verticalCenter }
        ClippingRectangle {
          visible: win.arte !== ""; x: 38; anchors.verticalCenter: parent.verticalCenter
          width: 22; height: 22; radius: 6; color: "#1c1c1e"
          Image { anchors.fill: parent; source: win.arte; fillMode: Image.PreserveAspectCrop }
        }
        SystemClock { id: hora; precision: SystemClock.Minutes }
        Text { anchors.centerIn: parent; color: "white"; font.pixelSize: 14; font.bold: true; text: Qt.formatDateTime(hora.date, cfg.h24 ? "HH:mm" : "h:mm AP") }
        Row {
          anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
          spacing: 2
          Repeater {
            model: 5
            Rectangle {
              required property int index
              width: cfg.estilo === 2 ? 3 : 2
              height: cfg.estilo === 2 ? 3 : win.sonando && cfg.animar ? 5 + 9 * Math.abs(Math.sin(onda.f * (cfg.estilo ? 1 : index + 1) + index)) : 4
              radius: 1; color: "white"; anchors.verticalCenter: parent.verticalCenter
              Behavior on height { NumberAnimation { duration: 180 } }
            }
          }
        }
        Timer { id: onda; property real f: 0; interval: 200; repeat: true; running: reposo.visible && win.sonando && cfg.animar; onTriggered: f += 0.7 }
      }

      // Notificación
      Item {
        anchors { fill: parent; leftMargin: 16; rightMargin: 16 }
        opacity: isla.aviso ? 1 : 0; visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 250 } }
        Avatar { id: av; dato: win.notif; anchors.verticalCenter: parent.verticalCenter }
        Column {
          anchors { left: av.right; leftMargin: 12; right: parent.right; verticalCenter: parent.verticalCenter }
          Text { width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText; color: "#8e8e93"; font.pixelSize: 10; visible: !(win.notif?.limpio ?? false); text: win.notif?.app ?? "" }
          Text { width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText; color: "white"; font.bold: true; text: win.notif?.titulo ?? "" }
          Text { width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText; maximumLineCount: 1; color: "#c7c7cc"; font.pixelSize: 12; text: win.notif?.cuerpo ?? "" }
        }
      }

      // Grabando
      Item {
        anchors.fill: parent; visible: isla.estado === "graba"
        Rectangle {
          x: 12; anchors.verticalCenter: parent.verticalCenter; width: 16; height: 16; radius: 8; color: "#ff3b30"
          SequentialAnimation on opacity { running: grab.running; loops: Animation.Infinite; NumberAnimation { to: 0.35; duration: 700 } NumberAnimation { to: 1; duration: 700 } }
          MouseArea { anchors { fill: parent; margins: -8 } onClicked: win.grabar() }
        }
        Text {
          anchors { right: parent.right; rightMargin: 16; verticalCenter: parent.verticalCenter }
          color: "white"; font.bold: true; text: Math.floor(win.grabado / 60) + ":" + String(Math.floor(win.grabado % 60)).padStart(2, "0")
          MouseArea { anchors { fill: parent; margins: -8 } onClicked: win.abierta = true }
        }
      }

      // Cronómetro compacto
      Item {
        anchors.fill: parent; visible: isla.estado === "crono"
        Rectangle {
          x: 11; anchors.verticalCenter: parent.verticalCenter; width: 20; height: 20; radius: 10; color: "transparent"; border.width: 2; border.color: "#ff9f0a"
          Rectangle { x: 8; y: 4; width: 2; height: 7; radius: 1; color: "#ff9f0a" }
          Rectangle { x: 8; y: 9; width: 5; height: 2; radius: 1; color: "#ff9f0a" }
        }
        Text {
          anchors { right: parent.right; rightMargin: 16; verticalCenter: parent.verticalCenter }
          color: "#ff9f0a"; font.bold: true; font.pixelSize: 16; text: win.mmss(win.modo ? win.modo - win.crono : win.crono)
          MouseArea { anchors { fill: parent; margins: -8 } onClicked: { win.tab = 1; win.abierta = true } }
        }
      }

      // Modo juego
      Row {
        anchors.centerIn: parent; spacing: 14; visible: isla.estado === "juego"
        Repeater {
          model: ["CPU " + Math.round(win.cpu * 100) + "% " + Math.round(win.temp) + "°", "GPU " + Math.round(win.gpu * 100) + "% " + Math.round(win.gtemp) + "°", "RAM " + Math.round(win.ram * 100) + "%"]
          Text { required property string modelData; anchors.verticalCenter: parent.verticalCenter; color: "white"; font.family: "monospace"; font.pixelSize: 12; text: modelData }
        }
        Rectangle {
          width: 24; height: 24; radius: 12; color: win.mudo ? "#ff3b30" : "#2c2c2e"
          Rectangle { x: 9; y: 5; width: 6; height: 10; radius: 3; color: "white" }
          Rectangle { x: 11; y: 16; width: 2; height: 4; color: "white" }
          Rectangle { visible: win.mudo; anchors.centerIn: parent; width: 2; height: 20; rotation: 45; color: "white" }
          MouseArea { anchors.fill: parent; onClicked: { const a = Pipewire.defaultAudioSource?.audio; if (a) a.muted = !a.muted } }
        }
        Text {
          anchors.verticalCenter: parent.verticalCenter; color: "white"; font.bold: true; font.pixelSize: 12
          text: Qt.formatDateTime(hora.date, cfg.h24 ? "HH:mm" : "h:mm AP")
          MouseArea { anchors { fill: parent; margins: -8 } onClicked: win.abierta = true }
        }
      }

      // Letra compacta
      TextMetrics { id: medida; font.pixelSize: 13; font.bold: true; text: win.verso }
      Item {
        anchors.fill: parent; visible: isla.estado === "letra" && !isla.mini
        ClippingRectangle {
          x: 10; anchors.verticalCenter: parent.verticalCenter; width: 22; height: 22; radius: 6; color: "#1c1c1e"
          Image { anchors.fill: parent; source: win.arte; fillMode: Image.PreserveAspectCrop }
        }
        Text { x: 42; width: parent.width - 84; anchors.verticalCenter: parent.verticalCenter; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; textFormat: Text.PlainText; color: "white"; font.pixelSize: 13; font.bold: true; text: win.verso }
        Row {
          anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
          spacing: 2
          Repeater {
            model: 5
            Rectangle {
              required property int index
              width: 2; radius: 1; color: "white"; anchors.verticalCenter: parent.verticalCenter
              height: 4 + 10 * Math.abs(Math.sin(win.pos * 6 + index * 1.7))
              Behavior on height { NumberAnimation { duration: 180 } }
            }
          }
        }
      }

      // Color difuminado de los menús
      Rectangle {
        anchors.fill: parent; radius: isla.radius
        topLeftRadius: isla.topLeftRadius; topRightRadius: isla.topRightRadius
        opacity: win.abierta && win.tab !== 0 && cfg.difum ? 0.85 : 0
        Behavior on opacity { NumberAnimation { duration: 350 } }
        gradient: Gradient { GradientStop { position: 0.3; color: "transparent" } GradientStop { position: 1; color: cfg.tinte } }
      }

      // Abierta
      Item {
        anchors.fill: parent
        opacity: win.abierta ? 1 : 0; visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 260 } }
        Flecha { text: "‹"; x: 8; anchors.verticalCenter: parent.verticalCenter; onPulsado: win.ir(win.tab - 1) }
        Flecha { text: "›"; anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter } onPulsado: win.ir(win.tab + 1) }
        Row {
          anchors { bottom: parent.bottom; bottomMargin: 6; horizontalCenter: parent.horizontalCenter }
          spacing: 5
          Repeater {
            model: win.nombres.length
            Rectangle {
              required property int index
              width: win.tab === index ? 22 : 5; height: 5; radius: 3; color: "white"
              opacity: win.tab === index ? 1 : 0.3
              Behavior on width { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
              Behavior on opacity { NumberAnimation { duration: 300 } }
              TapHandler { margin: 5; onTapped: win.ir(parent.index) }
            }
          }
        }

        Item {
          anchors { fill: parent; leftMargin: 34; rightMargin: 34; topMargin: 8; bottomMargin: 17 }

          Pagina {
            n: 0; actual: win.tab
            Item {
              id: rep
              width: win.letras ? 220 : parent.width; height: parent.height
              Row {
                visible: !win.letras; anchors.horizontalCenter: parent.horizontalCenter; spacing: 7
                Anillo { width: 14; height: 14 }
                Text { color: "white"; font.pixelSize: 11; text: hora.date.toLocaleDateString(Qt.locale("es_GT"), "ddd d MMM yyyy") + "  " + Qt.formatDateTime(hora.date, cfg.h24 ? "HH:mm" : "h:mm AP") }
              }
              ClippingRectangle {
                y: 19; width: 48; height: 48; radius: 10; color: "#1c1c1e"
                Image { anchors.fill: parent; source: win.arte; fillMode: Image.PreserveAspectCrop }
              }
              Column {
                x: 58; y: 25; width: parent.width - 58
                Text { width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText; color: "white"; font.bold: true; text: win.cancion || "Nada sonando" }
                Text { width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText; color: "#c7c7cc"; font.pixelSize: 11; text: win.player?.trackArtist ?? "" }
              }
              Text { y: 76; color: "white"; font.pixelSize: 11; text: win.mmss(win.pos) }
              Text { y: 76; anchors.right: parent.right; color: "white"; font.pixelSize: 11; text: "-" + win.mmss((win.player?.length ?? 0) - win.pos) }
              Rectangle {
                x: 42; y: 81; width: parent.width - 88; height: 4; radius: 2; color: "#55ffffff"
                Rectangle { height: 4; radius: 2; color: "white"; width: parent.width * Math.min(1, win.pos / Math.max(1, win.player?.length ?? 1)) }
                MouseArea { anchors { fill: parent; margins: -6 } onClicked: e => { if (win.player?.canSeek) win.player.position = win.player.length * Math.max(0, e.x - 6) / parent.width } }
              }
              Row {
                anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter }
                spacing: 12
                Boton { text: "❝❞"; activo: win.letras; onPulsado: win.letras = !win.letras }
                Control { redondo: false; height: 32; tipo: "antes"; onPulsado: win.player?.previous() }
                Control { redondo: false; height: 32; tipo: win.sonando ? "pausa" : "play"; onPulsado: win.player?.togglePlaying() }
                Control { redondo: false; height: 32; tipo: "sigue"; onPulsado: win.player?.next() }
              }
            }
            ListView {
              id: ly
              visible: win.letras
              anchors { left: rep.right; leftMargin: 16; right: parent.right; top: parent.top; bottom: parent.bottom }
              clip: true; spacing: 8; interactive: false
              model: win.versos
              currentIndex: { let i = 0; while (i + 1 < win.versos.length && win.versos[i + 1].t <= win.pos) i++; return i }
              preferredHighlightBegin: 45; preferredHighlightEnd: 80
              highlightRangeMode: ListView.StrictlyEnforceRange
              highlightMoveDuration: 450
              delegate: Text {
                required property var modelData
                required property int index
                width: ListView.view.width; wrapMode: Text.Wrap; textFormat: Text.PlainText
                color: "white"; font.bold: true; text: modelData.v
                opacity: ListView.isCurrentItem ? 1 : 0.28
                Behavior on opacity { NumberAnimation { duration: 300 } }
              }
              Text { visible: ly.count === 0; anchors.centerIn: parent; color: "#a1a1a6"; text: "Sin letra sincronizada" }
            }
          }

          Pagina {
            n: 1; actual: win.tab
            Text { color: "white"; font.bold: true; text: win.modo === 0 ? "Cronómetro" : "Temporizador · " + win.modo / 60 + " min" }
            Rectangle {
              y: 30; width: 66; height: 66; radius: 33; color: "#33ff453a"; border.width: 6; border.color: "#ff4d57"
              scale: win.corre ? 1.06 : 1
              Behavior on scale { NumberAnimation { duration: 300 } }
              Text { anchors.centerIn: parent; color: "white"; font.pixelSize: 26; text: "⏱\uFE0E" }
            }
            Column {
              x: 82; width: parent.width - 82; y: 16; spacing: 12
              Text { anchors.horizontalCenter: parent.horizontalCenter; color: "white"; font.pixelSize: 38; font.bold: true; text: win.mmss(win.modo ? win.modo - win.crono : win.crono) }
              Row {
                anchors.horizontalCenter: parent.horizontalCenter; spacing: 6
                Boton { text: "↻"; onPulsado: { win.corre = false; win.crono = 0 } }
                Boton { text: win.corre ? "Pausa" : "Iniciar"; color: "#ff4d57"; onPulsado: { win.desde = Date.now() - win.crono * 1000; win.corre = !win.corre } }
              }
            }
            Row {
              y: 112; anchors.horizontalCenter: parent.horizontalCenter; spacing: 5
              Boton { text: "Libre"; activo: win.modo === 0; onPulsado: win.poner(0) }
              Repeater {
                model: [5, 10, 25, 45]
                Boton { required property int modelData; text: String(modelData); activo: win.modo === modelData * 60; onPulsado: win.poner(modelData * 60) }
              }
              Boton { text: "−"; onPulsado: if (win.modo > 60) win.poner(win.modo - (win.modo > 600 ? 300 : 60)) }
              Boton { text: "+"; onPulsado: win.poner(win.modo + (win.modo >= 600 ? 300 : 60)) }
            }
          }

          Pagina {
            n: 2; actual: win.tab
            Column {
              Text { color: "white"; font.bold: true; text: "Tareas" }
              Text { color: "white"; font.pixelSize: 34; font.bold: true; text: cfg.tareas.filter(t => t.ok).length + "/" + cfg.tareas.length }
              Text { color: "#8e8e93"; font.pixelSize: 11; text: "hechas" }
            }
            ListView {
              x: 80; width: parent.width - 80; height: parent.height - 30; clip: true; spacing: 4
              model: cfg.tareas
              delegate: Rectangle {
                id: tarea
                required property var modelData
                required property int index
                width: ListView.view.width; height: 26; radius: 8
                color: modelData.ok ? "#3322c55e" : "#22ffffff"
                Text { x: 8; anchors.verticalCenter: parent.verticalCenter; color: tarea.modelData.ok ? "#4ade80" : "#a1a1a6"; font.pixelSize: 15; text: tarea.modelData.ok ? "●" : "○" }
                Text { x: 28; width: parent.width - 56; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; textFormat: Text.PlainText; color: "white"; opacity: tarea.modelData.ok ? 0.5 : 1; font.strikeout: tarea.modelData.ok; text: tarea.modelData.t }
                MouseArea { anchors.fill: parent; onClicked: cfg.tareas = cfg.tareas.map((t, i) => i === tarea.index ? { t: t.t, ok: !t.ok } : t) }
                Text {
                  anchors.right: parent.right; width: 30; height: parent.height
                  horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                  color: "white"; text: "✕"
                  MouseArea { anchors.fill: parent; onClicked: cfg.tareas = cfg.tareas.filter((t, i) => i !== tarea.index) }
                }
              }
            }
            Rectangle {
              x: 80; width: parent.width - 80; height: 24; radius: 8; color: "#22ffffff"; anchors.bottom: parent.bottom
              TextInput {
                id: nueva
                anchors { fill: parent; margins: 4 } color: "white"; clip: true
                onAccepted: { if (text.trim()) cfg.tareas = cfg.tareas.concat([{ t: text.trim(), ok: false }]); text = "" }
                Text { visible: !nueva.text; color: "#8e8e93"; text: "Nueva tarea y Enter" }
              }
            }
          }

          Pagina {
            n: 3; actual: win.tab
            Text { y: 5; color: "white"; font.bold: true; text: "Copiado" }
            Boton {
              id: vaciar
              anchors.right: parent.right; text: "Vaciar portapapeles"
              onPulsado: { Quickshell.execDetached(["sh", "-c", "cliphist wipe; wl-copy --clear"]); win.clips = [] }
            }
            ListView {
              anchors { top: vaciar.bottom; topMargin: 6; left: parent.left; right: parent.right; bottom: parent.bottom }
              clip: true; spacing: 4; model: win.clips
              delegate: Rectangle {
                id: copia
                required property string modelData
                property bool listo: false
                width: ListView.view.width; height: 28; radius: 8; color: "#22ffffff"
                Text { x: 8; width: parent.width - 46; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; textFormat: Text.PlainText; color: "white"; text: copia.modelData.replace(/^\d+\t/, "") }
                Item {
                  anchors.right: parent.right; width: 34; height: parent.height
                  Rectangle { visible: !copia.listo; x: 10; y: 6; width: 10; height: 12; radius: 2; color: "transparent"; border.color: "white" }
                  Rectangle { visible: !copia.listo; x: 14; y: 10; width: 10; height: 12; radius: 2; color: "#48484a"; border.color: "white" }
                  Text { visible: copia.listo; anchors.centerIn: parent; color: "#4ade80"; text: "✓" }
                  MouseArea {
                    anchors.fill: parent
                    onClicked: {
                      Quickshell.execDetached(["sh", "-c", "printf '%s' \"$1\" | cliphist decode | wl-copy", "_", copia.modelData])
                      copia.listo = true; aviso.restart()
                    }
                  }
                }
                Timer { id: aviso; interval: 1200; onTriggered: copia.listo = false }
              }
            }
          }

          Pagina {
            n: 4; actual: win.tab
            Boton { id: pg; text: "Pegar archivos copiados"; onPulsado: pegar.running = true }
            Boton { anchors.right: parent.right; text: "Vaciar"; onPulsado: { win.nuevosDesde = 1000000; cfg.archivos = [] } }
            ListView {
              anchors { top: pg.bottom; topMargin: 8; left: parent.left; right: parent.right; bottom: parent.bottom }
              clip: true; spacing: 4; model: cfg.archivos
              delegate: Boton {
                id: fila
                required property string modelData
                required property int index
                Component.onCompleted: if (index >= win.nuevosDesde) intro.start()
                ParallelAnimation {
                  id: intro
                  NumberAnimation { target: fila; property: "opacity"; from: 0; to: 1; duration: 350 }
                  NumberAnimation { target: fila; property: "scale"; from: 0.7; to: 1; duration: 500; easing.type: Easing.OutBack }
                }
                width: ListView.view.width; text: decodeURIComponent(modelData.split("/").pop()).slice(0, 40)
                onPulsado: Quickshell.execDetached(["sh", "-c", "printf '%s\\r\\n' \"$1\" | wl-copy -t text/uri-list", "_", modelData])
              }
            }
          }

          Pagina {
            n: 5; actual: win.tab
            ListView {
              anchors.fill: parent; clip: true; spacing: 6; model: win.avisos
              header: Text { color: "white"; font.bold: true; bottomPadding: 6; text: win.avisos.length ? "Avisos" : "Sin avisos" }
              delegate: Item {
                required property var modelData
                width: ListView.view.width; height: 36
                Avatar { width: 28; height: 28; dato: modelData }
                Text { x: 36; width: parent.width - 36; elide: Text.ElideRight; textFormat: Text.PlainText; color: "white"; font.bold: true; font.pixelSize: 12; text: modelData.app + " · " + modelData.titulo }
                Text { x: 36; y: 17; width: parent.width - 36; elide: Text.ElideRight; textFormat: Text.PlainText; maximumLineCount: 1; color: "#c7c7cc"; font.pixelSize: 11; text: modelData.cuerpo }
              }
            }
          }

          Pagina {
            n: 6; actual: win.tab
            Flickable {
              width: parent.width; height: parent.height - 32 - (win.pendiente ? 36 : 0); clip: true; contentHeight: resp.height
              Text { id: resp; width: parent.width; wrapMode: Text.Wrap; textFormat: Text.PlainText; color: "white"; text: win.respuesta }
            }
            Rectangle {
              visible: win.pendiente !== ""
              width: parent.width; height: 30; radius: 10; color: "#33ff9f0a"
              anchors { bottom: parent.bottom; bottomMargin: 32 }
              Text { x: 8; width: parent.width - 150; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; textFormat: Text.PlainText; color: "#ffd60a"; font.family: "monospace"; font.pixelSize: 11; text: win.pendiente }
              Row {
                anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                spacing: 4
                Boton { text: "Ejecutar"; color: "#30d158"; onPulsado: { Quickshell.execDetached(["sh", "-c", win.pendiente]); win.respuesta = "✓ Ejecutado: " + win.pendiente; win.pendiente = "" } }
                Boton { text: "Cancelar"; onPulsado: { win.respuesta = "Cancelado."; win.pendiente = "" } }
              }
            }
            Rectangle {
              width: parent.width; height: 26; radius: 13; color: "#22ffffff"; anchors.bottom: parent.bottom
              TextInput {
                id: preg
                anchors { fill: parent; leftMargin: 12; rightMargin: 12; topMargin: 5 } color: "white"; clip: true
                onAccepted: { if (text.trim() && !ia.running) { win.preguntar(text); text = "" } }
                Text { visible: !preg.text; color: "#8e8e93"; text: "Pregunta a Groq" }
              }
            }
          }

          Pagina {
            n: 8; actual: win.tab
            Row {
              anchors.horizontalCenter: parent.horizontalCenter
              Aro { nombre: "CPU"; v: win.cpu; detalle: win.temp > 0 ? Math.round(win.temp) + " °C" : "" }
              Aro { nombre: "RAM"; v: win.ram; detalle: win.ramUsada.toFixed(1).replace(".", ",") + " de " + win.ramTotal.toFixed(1).replace(".", ",") + " GB" }
              Aro { nombre: "GPU"; v: win.gpu; detalle: win.gtemp > 0 ? Math.round(win.gtemp) + " °C" : "" }
              Aro { nombre: "Disco"; v: win.disco[0] / win.disco[1]; alto: 0.8; critico: 0.92; detalle: Math.round(win.disco[0] / 1048576) + " de " + Math.round(win.disco[1] / 1048576) + " GB" }
            }
            Linea { y: 98; width: 190; height: 48; datos: win.redHist; tono: win.tonoRed }
            Column {
              x: 206; y: 98; spacing: 4
              Row { spacing: 5; Text { color: "#30d158"; font.pixelSize: 12; text: "↓" } Text { color: "white"; font.pixelSize: 11; text: win.vel(win.rx) } }
              Row { spacing: 5; Text { color: "#ff9f0a"; font.pixelSize: 12; text: "↑" } Text { color: "white"; font.pixelSize: 11; text: win.vel(win.tx) } }
              Text { color: win.tonoRed; font.pixelSize: 10; text: win.lat === -2 ? "Midiendo…" : win.lat < 0 ? "Sin conexión" : Math.round(win.lat) + " ms" }
            }
          }

          Pagina {
            n: 7; actual: win.tab
            id: ajustes
            property string ayuda: ""
            Column {
              anchors { left: parent.left; right: parent.right }
              spacing: 9
              Row {
                spacing: 8
                Icono { tipo: cfg.notch ? "notch" : "isla"; nombre: cfg.notch ? "Forma: notch" : "Forma: isla dinámica"; onPulsado: cfg.notch = !cfg.notch; onAyuda: t => parent.parent.parent.ayuda = t }
                Icono { tipo: "cristal"; nombre: "Cristal"; activo: cfg.cristal; onPulsado: cfg.cristal = !cfg.cristal; onAyuda: t => parent.parent.parent.ayuda = t }
                Icono { tipo: "difum"; nombre: "Difuminado de color"; activo: cfg.difum; onPulsado: cfg.difum = !cfg.difum; onAyuda: t => parent.parent.parent.ayuda = t }
                Icono { tipo: "anim"; nombre: "Animación de música"; activo: cfg.animar; onPulsado: cfg.animar = !cfg.animar; onAyuda: t => parent.parent.parent.ayuda = t }
                Icono { tipo: "estilo"; clave: cfg.estilo; nombre: "Estilo: " + ["barras", "ondas", "puntos"][cfg.estilo]; onPulsado: cfg.estilo = (cfg.estilo + 1) % 3; onAyuda: t => parent.parent.parent.ayuda = t }
                Icono { tipo: "lenta"; nombre: "Animaciones lentas"; activo: cfg.lento; onPulsado: cfg.lento = !cfg.lento; onAyuda: t => parent.parent.parent.ayuda = t }
              }
              Row {
                spacing: 8
                Icono { tipo: "hora"; clave: cfg.h24; nombre: cfg.h24 ? "Hora de 24 h" : "Hora de 12 h"; onPulsado: cfg.h24 = !cfg.h24; onAyuda: t => parent.parent.parent.ayuda = t }
                Icono { tipo: "achicar"; nombre: "Achicar en pantalla completa"; activo: cfg.achicar; onPulsado: cfg.achicar = !cfg.achicar; onAyuda: t => parent.parent.parent.ayuda = t }
                Icono { tipo: "juego"; nombre: "Modo juego"; activo: cfg.juego; onPulsado: { cfg.juego = !cfg.juego; win.abierta = false }
                  onAyuda: t => parent.parent.parent.ayuda = t }
              }
              Row {
                spacing: 8
                Icono { tipo: "captura"; nombre: "Captura de pantalla"; onPulsado: win.capturar(false); onAyuda: t => parent.parent.parent.ayuda = t }
                Icono { tipo: "recortar"; nombre: "Captura de un área"; onPulsado: win.capturar(true); onAyuda: t => parent.parent.parent.ayuda = t }
                Icono { tipo: "grabar"; nombre: grab.running ? "Detener grabación" : "Grabar pantalla"; activo: grab.running; onPulsado: win.grabar(); onAyuda: t => parent.parent.parent.ayuda = t }
              }
              Row {
                spacing: 8
                Icono {
                  tipo: "tinte"; clave: cfg.tinte; nombre: "Color del difuminado (toca para cambiar)"
                  onPulsado: { const i = win.tintes.findIndex(c => c[0] === cfg.tinte); cfg.tinte = win.tintes[(i + 1) % win.tintes.length][0] }
                  onAyuda: t => ajustes.ayuda = t
                }
                Repeater {
                  model: win.tintes
                  Item {
                    id: pt
                    required property var modelData
                    width: 26; height: 36
                    Rectangle {
                      anchors.centerIn: parent; width: 26; height: 26; radius: 13; color: pt.modelData[0]
                      border.width: cfg.tinte === pt.modelData[0] ? 3 : 0; border.color: "white"
                    }
                    HoverHandler { onHoveredChanged: ajustes.ayuda = hovered ? "Difuminado " + pt.modelData[1].toLowerCase() : "" }
                    TapHandler { onTapped: cfg.tinte = pt.modelData[0] }
                  }
                }
              }
              Row {
                spacing: 8
                Icono {
                  tipo: "colisla"; clave: cfg.color; nombre: "Color de la isla (toca para cambiar)"
                  onPulsado: { const i = win.colores.findIndex(c => c[0] === cfg.color); cfg.color = win.colores[(i + 1) % win.colores.length][0] }
                  onAyuda: t => ajustes.ayuda = t
                }
                Repeater {
                  model: win.colores
                  Item {
                    id: pc
                    required property var modelData
                    width: 26; height: 36
                    Rectangle {
                      anchors.centerIn: parent; width: 26; height: 26; radius: 13; color: pc.modelData[0]
                      border.width: cfg.color === pc.modelData[0] ? 3 : 1; border.color: "white"
                    }
                    HoverHandler { onHoveredChanged: ajustes.ayuda = hovered ? "Isla " + pc.modelData[1].toLowerCase() : "" }
                    TapHandler { onTapped: cfg.color = pc.modelData[0] }
                  }
                }
              }
            }
            Text { anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter } color: "#c7c7cc"; font.pixelSize: 11; text: parent.ayuda }
          }
        }
      }
    }
  }
}
