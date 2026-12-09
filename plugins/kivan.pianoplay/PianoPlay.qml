// Search a piece and have the piano play it: a picker over `piano-play` (~/.local/bin).
//
// SUPER + SHIFT + P opens it. Type to search the library (MAESTRO and piano-midi.de, classical;
// every word must match), Up/Down to move, Enter to play. For what plays: Ctrl+P pauses/resumes
// (Ctrl+Space is Omarchy's terminal key), Ctrl+Left/Right slows/speeds it by 10 % (10-300 %),
// Ctrl+N skips to the radio's next pick, Ctrl+S stops. Ctrl+R turns the radio on/off (on: when a
// piece ends, a similar one follows, mostly by the same composer; piano-play's docstring says
// how). Ctrl+Up/Down turns the amp's piano volume by 5, shown at once, sent to the amp after.
// Esc clears the search or closes. The top line shows what plays (or is connecting, or why it failed);
// piano-play pings `refresh` over IPC whenever that changes.
//
// Results come from `piano-play search <words>` (SQLite FTS, ~0.3 s), rerun as you type. They
// are web text: every Text here is PlainText.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Item {
  id: root

  property var shell: null
  property var manifest: null

  property bool opened: false
  property string filterText: ""
  property int selectedIndex: 0
  property var matches: []       // [{id, composer, title, detail, genre, duration, source, recent}]
  property bool searched: false  // the first answer arrived
  property bool searchAgain: false
  property var now: ({})         // piano-play status
  property real nowTick: 0       // seconds since start, while open
  property int ampVol: -1        // the amp's piano-mode volume: read once on open, then ours
  property int volSent: -1       // what the last `wiim-cast piano-volume N` set
  property bool radioOn: true    // ~/.local/state/piano-play.json, `piano-play radio`

  readonly property string runtimeDir: Quickshell.env("XDG_RUNTIME_DIR") || "/run/user/1000"
  readonly property int maxResults: 300
  readonly property var sourceNames: ({
    "local": "my file", "maestro": "MAESTRO", "piano-midi": "piano-midi.de"
  })

  function loadResults(raw) {
    var out = []
    try {
      var parsed = JSON.parse(raw)
      for (var i = 0; i < parsed.length && out.length < maxResults; i++) {
        var p = parsed[i]
        if (!p || typeof p.id !== "string" || typeof p.title !== "string") continue
        out.push({ id: p.id, title: p.title.slice(0, 200), composer: String(p.composer || "").slice(0, 80),
                    detail: String(p.detail || "").slice(0, 160), duration: String(p.duration || "").slice(0, 8),
                    source: String(p.source || ""), recent: p.recent === true })
      }
    } catch (e) {
      console.warn("kivan.pianoplay: bad search answer", e)
    }
    root.matches = out
    root.searched = true
    root.selectedIndex = 0
    if (out.length) list.positionViewAtIndex(0, ListView.Beginning)
  }

  function search() {
    if (searchProc.running) {
      root.searchAgain = true
      return
    }
    var words = root.filterText.split(/\s+/).filter(function(w) { return w.length > 0 }).slice(0, 12)
    searchProc.command = ["piano-play", "search"].concat(words)
    searchProc.running = true
  }

  function setFilter(text) {
    root.filterText = text
    searchDelay.restart()
  }

  // Ctrl+Up/Down moves the number at once; the amp gets the latest value 150 ms after the last
  // key, one wiim-cast at a time (it takes ~0.5 s to start), so taps never wait for it.
  function turnVolume(step) {
    if (root.ampVol < 0) return
    root.ampVol = Math.max(0, Math.min(100, root.ampVol + step))
    volDelay.restart()
  }

  function sendVolume() {
    if (volProc.running || root.ampVol < 0 || root.ampVol === root.volSent) return
    root.volSent = root.ampVol
    volProc.command = ["wiim-cast", "piano-volume", String(root.ampVol)]
    volProc.running = true
  }

  function readVolume() {
    if (volProc.running) return
    root.ampVol = -1
    volProc.command = ["wiim-cast", "piano-volume"]
    volProc.running = true
  }

  function move(delta) {
    if (!root.matches.length) return
    root.selectedIndex = Math.max(0, Math.min(root.matches.length - 1, root.selectedIndex + delta))
    list.positionViewAtIndex(root.selectedIndex, ListView.Contain)
  }

  function playSelected() {
    if (!root.matches.length) return
    var piece = root.matches[root.selectedIndex]
    root.now = { id: piece.id, composer: piece.composer, title: piece.title, connecting: true }
    Quickshell.execDetached(["piano-play", "play", piece.id])  // stays open, to pick the next or steer this one
  }

  function stopPlaying() {
    Quickshell.execDetached(["piano-play", "stop"])
    root.now = ({})
  }

  // The player answers by rewriting its status, which piano-play pings us to reload.
  function control(args) {
    if (root.now && root.now.at)
      Quickshell.execDetached(["piano-play"].concat(args))
  }

  // Shell overlay contract.
  function open(payloadJson) {
    root.opened = true
    root.filterText = ""
    root.selectedIndex = 0
    nowFile.reload()
    root.searched = false
    search()
    readVolume()
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function close() {
    root.opened = false
  }

  function dismiss() {
    root.opened = false
    if (root.shell && typeof root.shell.hide === "function")
      root.shell.hide((root.manifest && root.manifest.id) || "kivan.pianoplay")
  }

  function toggle() {
    if (root.opened) root.dismiss()
    else root.open("{}")
  }

  function clock(seconds) {
    var s = Math.max(0, Math.floor(seconds))
    return Math.floor(s / 60) + ":" + ("0" + (s % 60)).slice(-2)
  }

  // Seconds into the piece now: the player's last report, run on at its tempo unless paused.
  function position() {
    if (!root.now || !root.now.at) return 0
    return root.now.paused ? root.now.pos : root.now.pos + (Date.now() / 1000 - root.now.at) * root.now.tempo / 100
  }

  readonly property string nowLine: {
    if (!root.now || !root.now.title) return ""
    var name = (root.now.composer ? root.now.composer + ": " : "") + root.now.title
    if (root.now.error) return "Failed: " + root.now.error + " (" + name + ")"
    if (root.now.connecting) return "Connecting to the piano: " + name
    var state = root.now.paused ? "Paused " : "Playing "
    var tempo = root.now.tempo && root.now.tempo !== 100 ? " · tempo " + root.now.tempo + "%" : ""
    return state + clock(root.nowTick) + (root.now.length ? " / " + clock(root.now.length) : "") + tempo
      + (root.now.radio && root.now.station ? " · " + root.now.station + " radio" : "") + ": " + name
  }

  Process {
    id: searchProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.loadResults(text)
        if (root.searchAgain) {
          root.searchAgain = false
          root.search()
        }
      }
    }
  }

  // Typing fast runs one search at the end, not one per key.
  Timer {
    id: searchDelay
    interval: 120
    onTriggered: root.search()
  }

  Timer {
    id: volDelay
    interval: 150
    onTriggered: root.sendVolume()
  }

  Process {
    id: volProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var v = parseInt(text.trim())
        if (root.ampVol < 0 && !isNaN(v)) {  // the first read
          root.ampVol = v
          root.volSent = v
        }
      }
    }
    onRunningChanged: if (!running) root.sendVolume()  // keys pressed while it ran
  }

  FileView {
    id: nowFile
    path: root.runtimeDir + "/piano-play.json"
    printErrors: false
    onLoaded: {
      try { root.now = JSON.parse(text()) || ({}) } catch (e) { root.now = ({}) }
    }
    onLoadFailed: root.now = ({})
  }

  FileView {
    path: Quickshell.env("HOME") + "/.local/state/piano-play.json"
    printErrors: false
    watchChanges: true
    onFileChanged: reload()
    onLoaded: {
      try { root.radioOn = JSON.parse(text()).radio !== false } catch (e) { root.radioOn = true }
    }
  }

  Timer {
    interval: 250
    repeat: true
    running: root.opened && !!root.now.at
    triggeredOnStart: true
    onTriggered: root.nowTick = root.position()
  }
  onNowChanged: root.nowTick = root.position()

  ShellIpc {
    target: "kivan.pianoplay"
    function refresh(): void { nowFile.reload() }
    function toggle(): void { root.toggle() }
  }

  OverlayWindow {
    id: panel
    shown: root.opened
    WlrLayershell.namespace: "kivan-pianoplay"

    Rectangle {
      anchors.fill: parent
      color: Commons.Color.menu.scrim
    }

    MouseArea {
      anchors.fill: parent
      onClicked: root.dismiss()
    }

    BorderSurface {
      id: card
      anchors.centerIn: parent
      width: Math.min(Style.space(640), panel.width - Style.gapsOut * 2)
      height: Math.min(Style.space(560), panel.height - Style.gapsOut * 2)
      radius: Style.cornerRadius
      color: Commons.Color.menu.background
      borderSpec: Border.surfaceSpec("menu", "border", Commons.Color.menu.border, Math.max(1, Style.space(2)))
      padding: Style.spacing.panelPadding

      MouseArea { anchors.fill: parent; onClicked: {} }

      Item {
        id: keyCatcher
        anchors.fill: parent
        focus: true
        Keys.priority: Keys.BeforeItem
        Keys.onPressed: function(event) {
          if (event.key === Qt.Key_Escape) {
            if (root.filterText) root.setFilter("")
            else root.dismiss()
          } else if (event.key === Qt.Key_S && (event.modifiers & Qt.ControlModifier)) {
            root.stopPlaying()
          } else if (event.key === Qt.Key_P && (event.modifiers & Qt.ControlModifier)) {
            root.control(["pause"])
          } else if (event.key === Qt.Key_N && (event.modifiers & Qt.ControlModifier)) {
            root.control(["next"])
          } else if (event.key === Qt.Key_R && (event.modifiers & Qt.ControlModifier)) {
            root.radioOn = !root.radioOn  // shown at once; the file follows
            Quickshell.execDetached(["piano-play", "radio", root.radioOn ? "on" : "off"])
          } else if (event.key === Qt.Key_Left && (event.modifiers & Qt.ControlModifier)) {
            root.control(["tempo", "down"])
          } else if (event.key === Qt.Key_Right && (event.modifiers & Qt.ControlModifier)) {
            root.control(["tempo", "up"])
          } else if (event.key === Qt.Key_Up && (event.modifiers & Qt.ControlModifier)) {
            root.turnVolume(5)
          } else if (event.key === Qt.Key_Down && (event.modifiers & Qt.ControlModifier)) {
            root.turnVolume(-5)
          } else if (Util.editsFilter(event, root.filterText)) {
            root.setFilter(Util.editedFilter(event, root.filterText))
          } else if (event.key === Qt.Key_Up) {
            root.move(-1)
          } else if (event.key === Qt.Key_Down) {
            root.move(1)
          } else if (event.key === Qt.Key_PageUp) {
            root.move(-10)
          } else if (event.key === Qt.Key_PageDown) {
            root.move(10)
          } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.playSelected()
          } else if (event.text && event.text.length === 1 && event.text.charCodeAt(0) >= 32
                     && event.text.charCodeAt(0) !== 127 && !(event.modifiers & Qt.ControlModifier)) {
            root.setFilter(root.filterText + event.text)
          } else {
            return
          }
          event.accepted = true
        }
      }

      Column {
        id: column
        x: card.contentLeftInset
        y: card.contentTopInset
        width: card.width - card.contentLeftInset - card.contentRightInset
        height: card.height - card.contentTopInset - card.contentBottomInset
        spacing: Style.spacing.md

        Item {
          id: header
          width: parent.width
          height: searchText.implicitHeight

          Text {
            id: searchText
            anchors.left: parent.left
            anchors.right: volText.left
            anchors.rightMargin: Style.spacing.md
            textFormat: Text.PlainText
            text: root.filterText || "Search: composer, title, opus…"
            color: Commons.Color.menu.text
            opacity: root.filterText ? 1 : 0.58
            font.family: Style.font.menuFamily
            font.pixelSize: Style.font.heading
            elide: Text.ElideLeft
          }

          Text {
            id: volText
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "Radio " + (root.radioOn ? "on" : "off") + (root.ampVol >= 0 ? " · Amp " + root.ampVol : "")
            color: Commons.Color.menu.text
            opacity: 0.7
            font.family: Style.font.menuFamily
            font.pixelSize: Style.font.bodySmall
          }
        }

        // What plays, with a stop button.
        Rectangle {
          id: nowBar
          width: parent.width
          height: visible ? Math.max(Style.space(30), nowText.implicitHeight + Style.spacing.md * 2) : 0
          visible: root.nowLine !== ""
          radius: Style.cornerRadius
          color: Commons.Color.menu.selectedBackground

          Text {
            id: nowText
            anchors.left: parent.left
            anchors.leftMargin: Style.spacing.rowPaddingX
            anchors.right: stopText.left
            anchors.rightMargin: Style.spacing.md
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.nowLine
            color: root.now.error ? "#e5534b" : Commons.Color.menu.text
            font.family: Style.font.menuFamily
            font.pixelSize: Style.font.body
            elide: Text.ElideRight
          }

          Text {
            id: stopText
            anchors.right: parent.right
            anchors.rightMargin: Style.spacing.rowPaddingX
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.now.error ? "dismiss (Ctrl+S)" : "stop (Ctrl+S)"
            color: Commons.Color.menu.selectedText
            font.family: Style.font.menuFamily
            font.pixelSize: Style.font.bodySmall

            MouseArea {
              anchors.fill: parent
              anchors.margins: -Style.spacing.md
              cursorShape: Qt.PointingHandCursor
              onClicked: root.stopPlaying()
            }
          }
        }

        ListView {
          id: list
          width: parent.width
          height: parent.height - header.height - hints.height - (nowBar.visible ? nowBar.height + column.spacing : 0) - 2 * column.spacing
          clip: true
          model: root.matches
          boundsBehavior: Flickable.StopAtBounds

          delegate: Rectangle {
            id: row
            required property var modelData
            required property int index
            readonly property bool selected: index === root.selectedIndex
            readonly property string sourceName: root.sourceNames[modelData.source] || modelData.source
            // The piece the piano is on (or connecting to): outlined in the accent, and said.
            readonly property bool current: !!root.now && !root.now.error && String(root.now.id) === row.modelData.id
            readonly property string currentLabel: !current ? ""
              : root.now.connecting ? "connecting" : root.now.paused ? "paused" : "playing"

            width: list.width
            height: Math.max(Style.space(40), body.implicitHeight + Style.spacing.md * 2)
            radius: Style.cornerRadius
            color: selected ? Commons.Color.menu.selectedBackground : "transparent"
            border.width: current ? 2 : 0
            border.color: Commons.Color.accent

            Column {
              id: body
              anchors.left: parent.left
              anchors.leftMargin: Style.spacing.rowPaddingX
              anchors.right: durationText.left
              anchors.rightMargin: Style.spacing.md
              anchors.verticalCenter: parent.verticalCenter

              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: (row.current ? "▶ " : "") + row.modelData.title
                color: row.current ? Commons.Color.accent
                  : row.selected ? Commons.Color.menu.selectedText : Commons.Color.menu.text
                font.family: Style.font.menuFamily
                font.pixelSize: Style.font.body
                elide: Text.ElideRight
              }
              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: (row.current ? row.currentLabel + " · " : row.modelData.recent ? "recent · " : "") + row.modelData.composer
                  + (row.modelData.detail && row.modelData.detail !== row.sourceName ? " · " + row.modelData.detail : "")
                  + " · " + row.sourceName
                color: Commons.Color.menu.text
                opacity: 0.6
                font.family: Style.font.menuFamily
                font.pixelSize: Style.font.bodySmall
                elide: Text.ElideRight
              }
            }

            Text {
              id: durationText
              anchors.right: parent.right
              anchors.rightMargin: Style.spacing.rowPaddingX
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: row.modelData.duration
              color: Commons.Color.menu.text
              opacity: 0.6
              font.family: Style.font.menuFamily
              font.pixelSize: Style.font.bodySmall
            }

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                root.selectedIndex = row.index
                root.playSelected()
              }
            }
          }

          Text {
            anchors.centerIn: parent
            visible: root.matches.length === 0
            textFormat: Text.PlainText
            text: root.searched ? "No piece matches \"" + root.filterText + "\"" : "Searching…"
            color: Commons.Color.menu.text
            opacity: 0.7
            font.family: Style.font.menuFamily
            font.pixelSize: Style.font.title
          }
        }

        Text {
          id: hints
          width: parent.width
          textFormat: Text.PlainText
          text: "Enter play · Ctrl+P pause · Ctrl+←/→ tempo · Ctrl+N next · Ctrl+R radio · Ctrl+↑/↓ amp · Ctrl+S stop"
          color: Commons.Color.menu.text
          opacity: 0.5
          font.family: Style.font.menuFamily
          font.pixelSize: Style.font.caption
          horizontalAlignment: Text.AlignHCenter
        }
      }
    }
  }
}
