import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// Lenovo Yoga Book 9: blacks out the parts of the bottom screen (eDP-2) under
// the keyboard. Black = OLED pixels off = no power.
//
// State comes from ~/.local/bin/yogabook-rotate via $XDG_RUNTIME_DIR/yogabook-blackout:
//   off                      nothing
//   strip <h>                keyboard at the bottom: black strip of h logical px
//                            at the bottom, on the Bottom layer (under windows)
//   touchpad <x> <y> <w> <h> [k]
//                            keyboard at the top: whole screen black on the
//                            Overlay layer (no windows live there), with an
//                            outline of the virtual touchpad area and, when k > 0,
//                            dividers for the haptic left/right click buttons in
//                            its bottom k px
// A bare number is read as "strip <n>". Clicks always pass through.
Item {
  id: root

  // Injected by omarchy-shell (the service loader).
  property var shell: null

  readonly property string targetScreen: "eDP-2"
  property string mode: "off"
  property int strip: 0
  property rect pad: Qt.rect(0, 0, 0, 0)
  property int buttons: 0

  function clampInt(v, lo, hi) {
    var n = parseInt(v, 10)
    return isFinite(n) ? Math.min(hi, Math.max(lo, n)) : NaN
  }

  function parseState(raw) {
    var parts = String(raw || "").trim().split(/\s+/)
    if (parts.length === 1 && /^\d+$/.test(parts[0])) parts = ["strip", parts[0]]
    if (parts[0] === "strip" && parts.length === 2) {
      var h = clampInt(parts[1], 0, 2000)
      if (h > 0) { root.strip = h; root.mode = "strip"; return }
    } else if (parts[0] === "touchpad" && (parts.length === 5 || parts.length === 6)) {
      var x = clampInt(parts[1], 0, 4000), y = clampInt(parts[2], 0, 4000)
      var w = clampInt(parts[3], 1, 4000), hh = clampInt(parts[4], 1, 4000)
      var k = parts.length === 6 ? clampInt(parts[5], 0, 4000) : 0
      if (!isNaN(x) && !isNaN(y) && !isNaN(w) && !isNaN(hh) && !isNaN(k)) {
        root.pad = Qt.rect(x, y, w, hh); root.buttons = Math.min(k, hh); root.mode = "touchpad"; return
      }
    }
    root.mode = "off"
  }

  FileView {
    path: Quickshell.env("XDG_RUNTIME_DIR") + "/yogabook-blackout"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.parseState(text())
    onLoadFailed: root.mode = "off"
  }

  Variants {
    model: Quickshell.screens.filter(s => s.name === root.targetScreen)

    Scope {
      id: perScreen
      required property var modelData

      // Keyboard at the bottom: strip under the keyboard, beneath windows.
      PanelWindow {
        screen: perScreen.modelData
        visible: root.mode === "strip"
        anchors { bottom: true; left: true; right: true }
        implicitHeight: Math.max(1, root.strip)
        color: "black"
        exclusionMode: ExclusionMode.Ignore
        mask: Region {}
        WlrLayershell.namespace: "yogabook-blackout"
        WlrLayershell.layer: WlrLayer.Bottom
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      }

      // Keyboard at the top: whole screen black, touchpad outline.
      PanelWindow {
        screen: perScreen.modelData
        visible: root.mode === "touchpad"
        anchors { top: true; bottom: true; left: true; right: true }
        color: "black"
        exclusionMode: ExclusionMode.Ignore
        mask: Region {}
        WlrLayershell.namespace: "yogabook-touchpad"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        Rectangle {
          x: root.pad.x
          y: root.pad.y
          width: root.pad.width
          height: root.pad.height
          radius: 18
          color: "transparent"
          border.width: 2
          border.color: Qt.rgba(1, 1, 1, 0.16)

          // Haptic click buttons: two filled pads inside the bottom strip, with a
          // black margin to the outline and between them.
          Repeater {
            model: root.buttons > 0 ? 2 : 0
            Rectangle {
              required property int index
              // Same black gap (g) between the pads as between each pad and the
              // inside of the 2 px outline (b).
              readonly property int g: 4
              readonly property int b: 2
              readonly property real mid: parent.width / 2
              x: index === 0 ? b + g : Math.round(mid + g / 2)
              width: index === 0 ? Math.round(mid - g / 2) - (b + g) : parent.width - b - g - x
              y: parent.height - root.buttons + g
              height: root.buttons - 2 * g - b
              radius: 0
              // Only the outer bottom corners round, concentric with the outline.
              bottomLeftRadius: index === 0 ? 12 : 0
              bottomRightRadius: index === 1 ? 12 : 0
              color: Qt.rgba(1, 1, 1, 0.10)
            }
          }
        }
      }
    }
  }
}
