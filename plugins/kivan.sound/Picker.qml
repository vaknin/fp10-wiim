// Where the sound goes: a four-row picker over `wiim-cast`, alt-tab style.
//
// Hold Super+Shift and tap R: the first tap opens it on the row after the current one, each
// further tap moves down (wrapping); letting go of Super or Shift switches to the highlighted
// row. Nothing connects until then. Opened from the bar icon instead (`open`), it waits for a
// click or Enter. Esc, or a click outside the card, closes it unchanged.
//
// Hyprland (~/.config/hypr/bindings.lua) sends both keys as global shortcuts: the chord as
// kivan:sound-next, the release of Super or Shift as kivan:sound-commit. They arrive here over
// one Wayland connection, in order, so a quick tap-and-release can't switch before it moved.
// The release reaches the shell on every Super/Shift release; it acts only while a held
// picker is open.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Item {
  id: root

  // Injected by omarchy-shell's panel loader.
  property var shell: null
  property var manifest: null

  readonly property var options: [
    { id: "off", glyph: "󰌢", title: "Laptop", detail: "Sound on the laptop's own output" },
    { id: "wifi", glyph: "󰜟", title: "WiiM over Wi-Fi", detail: "Laptop sound on the Receiver (~0.7 s late)" },
    { id: "earbuds", glyph: "󱡏", title: "AirPods Pro", detail: "Laptop sound over Bluetooth" },
    { id: "piano", glyph: "󰙽", title: "Piano", detail: "The Receiver plays its Line In" }
  ]

  property bool opened: false
  // Opened by the chord: letting go of Super or Shift switches.
  property bool held: false
  property int index: 0
  // What wiim-cast has selected, read on each open; failed: selected but not running.
  property string current: "off"
  property bool failed: false

  readonly property string runtimeDir: Quickshell.env("XDG_RUNTIME_DIR") || "/run/user/1000"

  // wiim-cast replaces this file atomically (a watch would lose it), and pings `refresh` over
  // IPC after every change, so `current` is already right when the picker opens. A reload
  // right before reading gave the content from before (8 Dec), hence no read on open.
  FileView {
    id: stateFile
    path: root.runtimeDir + "/wiim-cast.json"
    printErrors: false
    onLoaded: root.parseState(text())
    onLoadFailed: root.parseState("")
  }

  function indexOf(id) {
    for (var i = 0; i < options.length; i++) if (options[i].id === id) return i
    return 0
  }

  function parseState(raw) {
    var mode = "off", failed = false
    try {
      var s = JSON.parse(raw || "{}")
      if (typeof s.mode === "string" && indexOf(s.mode) > 0) mode = s.mode
      failed = !!s.failed
    } catch (e) {}
    root.current = mode
    root.failed = failed
  }

  function show(hold) {
    root.held = hold
    root.opened = true
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  // The chord: open on the row after the current one, or move down.
  function next() {
    if (!root.opened) {
      show(true)
      root.index = (indexOf(root.current) + 1) % options.length
    } else {
      root.held = true
      root.index = (root.index + 1) % options.length
    }
  }

  // The bar icon: open on the current row and wait for a click or Enter.
  function open() {
    if (root.opened) return
    show(false)
    root.index = indexOf(root.current)
  }

  function cancel() {
    root.opened = false
    root.held = false
  }

  function commit() {
    if (!root.opened) return
    var id = options[root.index].id
    cancel()
    // The row already running: nothing to do. A failed one is tried again.
    if (id === root.current && !root.failed) return
    Quickshell.execDetached(id === "off" ? ["wiim-cast", "off"] : ["wiim-cast", "on", id])
  }

  GlobalShortcut {
    appid: "kivan"
    name: "sound-next"
    description: "Sound picker: open, or move to the next row"
    onPressed: root.next()
  }

  // Hyprland may deliver a release bind as either event; commit acts once.
  GlobalShortcut {
    appid: "kivan"
    name: "sound-commit"
    description: "Sound picker: switch to the highlighted row (Super or Shift let go)"
    onPressed: if (root.held) root.commit()
    onReleased: if (root.held) root.commit()
  }

  ShellIpc {
    target: "kivan.sound"
    function open(): void { root.open() }
    function next(): void { root.next() }
    function commit(): void { root.commit() }
    function refresh(): void { stateFile.reload() }
    function cancel(): void { root.cancel() }
    function selected(): string { return root.opened ? root.options[root.index].id : "" }
  }

  OverlayWindow {
    id: panel
    shown: root.opened
    WlrLayershell.namespace: "kivan-sound"

    Rectangle {
      anchors.fill: parent
      color: Commons.Color.menu.scrim
    }

    MouseArea {
      anchors.fill: parent
      onClicked: root.cancel()
    }

    BorderSurface {
      id: card
      anchors.centerIn: parent
      width: Style.space(420)
      height: list.implicitHeight + card.contentTopInset + card.contentBottomInset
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
            root.cancel()
          } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
            root.commit()
          } else if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab || event.key === Qt.Key_R || event.key === Qt.Key_J) {
            root.index = (root.index + 1) % root.options.length
          } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab || event.key === Qt.Key_K) {
            root.index = (root.index + root.options.length - 1) % root.options.length
          } else if (event.key >= Qt.Key_1 && event.key <= Qt.Key_4) {
            root.index = event.key - Qt.Key_1
            root.commit()
          } else {
            return
          }
          event.accepted = true
        }
      }

      Column {
        id: list
        x: card.contentLeftInset
        y: card.contentTopInset
        width: card.width - card.contentLeftInset - card.contentRightInset
        spacing: Style.spacing.sm

        Repeater {
          model: root.options

          delegate: Rectangle {
            id: row
            required property var modelData
            required property int index
            readonly property bool selected: index === root.index
            readonly property bool isCurrent: modelData.id === root.current

            width: list.width
            height: Math.max(Style.space(52), body.implicitHeight + Style.spacing.lg * 2)
            radius: Style.cornerRadius
            color: selected ? Commons.Color.menu.selectedBackground : "transparent"

            Text {
              id: glyph
              textFormat: Text.PlainText
              anchors.left: parent.left
              anchors.leftMargin: Style.spacing.rowPaddingX
              anchors.verticalCenter: parent.verticalCenter
              width: Style.space(32)
              horizontalAlignment: Text.AlignHCenter
              text: row.modelData.glyph
              color: row.selected ? Commons.Color.menu.selectedText : Commons.Color.menu.text
              font.family: Style.font.family
              font.pixelSize: Style.font.display
            }

            Column {
              id: body
              anchors.left: glyph.right
              anchors.leftMargin: Style.spacing.rowPaddingX
              anchors.right: tag.left
              anchors.rightMargin: Style.spacing.md
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.spacing.xxs

              Text {
                textFormat: Text.PlainText
                width: parent.width
                text: row.modelData.title
                color: row.selected ? Commons.Color.menu.selectedText : Commons.Color.menu.text
                font.family: Style.font.menuFamily
                font.pixelSize: Style.font.heading
                elide: Text.ElideRight
              }
              Text {
                textFormat: Text.PlainText
                width: parent.width
                text: row.modelData.detail
                color: Commons.Color.menu.text
                opacity: 0.6
                font.family: Style.font.menuFamily
                font.pixelSize: Style.font.bodySmall
                elide: Text.ElideRight
              }
            }

            // The fixed green/red the bar's Receiver icon uses (the theme has no green).
            Text {
              id: tag
              textFormat: Text.PlainText
              anchors.right: parent.right
              anchors.rightMargin: Style.spacing.rowPaddingX
              anchors.verticalCenter: parent.verticalCenter
              text: !row.isCurrent ? "" : (root.failed && row.modelData.id !== "off" ? "failed" : "now")
              color: root.failed ? "#e5534b" : "#4cc38a"
              font.family: Style.font.menuFamily
              font.pixelSize: Style.font.bodySmall
            }

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              // Not while held: the pointer resting where the card opens would steal the row.
              onContainsMouseChanged: if (containsMouse && !root.held) root.index = row.index
              onClicked: {
                root.index = row.index
                root.commit()
              }
            }
          }
        }
      }
    }
  }
}
