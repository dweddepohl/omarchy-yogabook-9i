import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons

// Lenovo Yoga Book 9: everything drawn on the bottom screen (eDP-2) for the keyboard
// and touchpad: the on-screen keyboard's keys (further down) and the black areas
// under or around a keyboard. Black = OLED pixels off = no power.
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
//   pad <x> <y> <w> <h> [k]  the touchpad alone, keyboard off the screen: a black strip
//                            from y down on the Bottom layer (windows stay above it,
//                            yogabook-rotate reserves the area) with the same outline
//                            and two buttons beside it: keyboard on, touchpad off
// A bare number is read as "strip <n>". Clicks pass through, except on those buttons.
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
    } else if ((parts[0] === "touchpad" || parts[0] === "pad") && (parts.length === 5 || parts.length === 6)) {
      var x = clampInt(parts[1], 0, 4000), y = clampInt(parts[2], 0, 4000)
      var w = clampInt(parts[3], 1, 4000), hh = clampInt(parts[4], 1, 4000)
      var k = parts.length === 6 ? clampInt(parts[5], 0, 4000) : 0
      if (!isNaN(x) && !isNaN(y) && !isNaN(w) && !isNaN(hh) && !isNaN(k)) {
        root.pad = Qt.rect(x, y, w, hh); root.buttons = Math.min(k, hh); root.mode = parts[0]; return
      }
    }
    root.mode = "off"
  }

  // ---------- The on-screen keyboard ----------
  // The yogabook-touchpad service turns the touch controller's keyboard mode on and
  // reports it in /run/yogabook/osk: 0 off, 1 keys at the top, 2 keys + touchpad,
  // 3 keys at the bottom, 4 touchpad alone. While it reads 1-3 this draws the keys
  // (daan.yogabook/layout-us.json, measured in bottom-panel pixels). The controller
  // types them; /run/yogabook/osk-keys says which are touched or held.
  readonly property var panelPx: [2880, 1800]
  readonly property int keyboardPx: 1100   // keyboard band height in panel pixels
  // Touchpad under the keys (panel px), as the service sets it up (Lenovo's layout).
  readonly property rect padPx: Qt.rect(893, 1100, 1987 - 893, 1800 - 1100)
  readonly property int padButtonsPx: 127
  property int oskState: 0
  readonly property bool atBottom: oskState === 3
  readonly property bool oskActive: oskState >= 1 && oskState <= 3
  property var keys: []
  property var touchRects: []
  property var heldKeys: []
  property bool capsLock: false
  property var latchedKeys: []        // sticky modifiers: down until the next key
  property var lockedKeys: []         // sticky modifiers: down until tapped again
  readonly property bool shiftHeld: heldKeys.indexOf("LEFTSHIFT") >= 0 || heldKeys.indexOf("RIGHTSHIFT") >= 0
  // Fn types nothing itself; the MCU switches the top row while a finger is on it.
  readonly property var fnKey: {
    for (var i = 0; i < keys.length; i++) if (keys[i].label === "Fn") return keys[i]
    return null
  }
  readonly property bool fnHeld: fnKey !== null && touched(fnKey)
  // OLED: a keyboard drawn for hours burns in. The service marks it idle after a
  // while without a touch (only faint key outlines stay) and wakes it on the next
  // touch, which it does not type.
  property bool idle: false
  property int settingsTaps: -1       // taps on the settings key: opens the daan.yogabook panel
  property int hideTaps: -1           // taps on the "keyboard away" button beside the touchpad

  function touched(k) {
    var cx = k.x + k.w / 2, cy = k.y + k.h / 2
    for (var i = 0; i < touchRects.length; i++) {
      var t = touchRects[i]
      if (cx >= t[0] && cx <= t[0] + t[2] && cy >= t[1] && cy <= t[1] + t[3]) return true
    }
    return false
  }

  function keyLabel(k) {
    if (k.fn && (fnHeld || k.label === "")) return k.fn
    if (k.letter) return (shiftHeld !== capsLock) ? k.shift : k.label
    return shiftHeld && k.shift ? k.shift : k.label
  }

  // Keyboard + touchpad -> the touchpad alone (one command: mode before on).
  function keyboardAway() {
    var osk = "'" + Quickshell.env("HOME") + "/.local/bin/yogabook-osk'"
    Quickshell.execDetached(["sh", "-c", osk + " mode pad && " + osk + " on"])
  }

  FileView {
    path: "/run/yogabook/osk"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      var n = parseInt(String(text()).trim(), 10)
      root.oskState = (n >= 1 && n <= 4) ? n : 0
    }
    onLoadFailed: root.oskState = 0
  }

  FileView {
    path: "/run/yogabook/osk-keys"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try {
        var d = JSON.parse(text())
        root.touchRects = Array.isArray(d.touch) ? d.touch.slice(0, 20) : []
        root.heldKeys = Array.isArray(d.held) ? d.held.slice(0, 20).map(String) : []
        root.capsLock = d.caps === true
        root.latchedKeys = Array.isArray(d.latched) ? d.latched.slice(0, 8).map(String) : []
        root.lockedKeys = Array.isArray(d.locked) ? d.locked.slice(0, 8).map(String) : []
        root.idle = d.idle === true
        var taps = +d.settings || 0
        if (root.settingsTaps >= 0 && taps > root.settingsTaps) Quickshell.execDetached(["omarchy-shell", "-q", "daan.yogabook", "toggle"])
        root.settingsTaps = taps
        var hides = +d.hide || 0
        if (root.hideTaps >= 0 && hides > root.hideTaps) root.keyboardAway()
        root.hideTaps = hides
      } catch (e) {
        root.touchRects = []; root.heldKeys = []; root.latchedKeys = []; root.lockedKeys = []
      }
    }
  }

  FileView {
    path: Qt.resolvedUrl("../daan.yogabook/layout-us.json")
    printErrors: false
    onLoaded: {
      try {
        var data = JSON.parse(text())
        var list = []
        var src = Array.isArray(data.keys) ? data.keys : []
        for (var i = 0; i < src.length && i < 200; i++) {
          var k = src[i]
          list.push({ x: +k.x || 0, y: +k.y || 0, w: +k.w || 0, h: +k.h || 0,
                      label: String(k.label || "").slice(0, 8),
                      shift: k.shift ? String(k.shift).slice(0, 8) : "",
                      letter: k.letter === true,
                      code: String(k.code || "").slice(0, 24),
                      fn: k.fn ? String(k.fn).slice(0, 8) : "",
                      action: k.action === "close" || k.action === "settings" ? k.action : "" })
        }
        root.keys = list
      } catch (e) {
        root.keys = []
      }
    }
  }

  component PadOutline: Rectangle {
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

  // A button in the strip beside the touchpad. That part of the screen is ordinary
  // touchscreen (the touch controller passes it through), so a tap is a plain click.
  component PadButton: Rectangle {
    id: padButton
    property string glyph: ""
    signal tapped()
    width: 60
    height: 60
    radius: 14
    color: Qt.rgba(1, 1, 1, tapArea.pressed ? 0.22 : 0.08)
    border.width: 2
    border.color: Qt.rgba(1, 1, 1, 0.16)

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: padButton.glyph
      color: Qt.rgba(1, 1, 1, 0.75)
      font.family: Style.font.family
      font.pixelSize: 28
    }
    MouseArea {
      id: tapArea
      anchors.fill: parent
      onClicked: padButton.tapped()
    }
  }

  function osk(args) {
    Quickshell.execDetached([Quickshell.env("HOME") + "/.local/bin/yogabook-osk"].concat(args))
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

        PadOutline { x: root.pad.x; y: root.pad.y }
      }

      // Touchpad alone: black strip from the touchpad's top edge down, beneath windows.
      PanelWindow {
        screen: perScreen.modelData
        visible: root.mode === "pad"
        anchors { bottom: true; left: true; right: true }
        implicitHeight: Math.max(1, perScreen.modelData.height - root.pad.y)
        color: "black"
        exclusionMode: ExclusionMode.Ignore
        mask: Region { item: padButtons }
        WlrLayershell.namespace: "yogabook-blackout"
        WlrLayershell.layer: WlrLayer.Bottom
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        PadOutline { x: root.pad.x; y: 0 }

        // Beside the touchpad's top right corner: add the keyboard, or put the touchpad away.
        Row {
          id: padButtons
          x: root.pad.x + root.pad.width + 16
          y: 0
          spacing: 12
          PadButton {
            glyph: "\u{F030C}"     // md-keyboard
            onTapped: root.osk(["mode", "touchpad"])
          }
          PadButton {
            glyph: "\u{F0156}"     // md-close
            onTapped: { root.mode = "off"; root.osk(["off"]) }   // away at once; the file follows
          }
        }
      }
    }
  }

  // The keys, drawn where the touch controller has them: the top keyboardPx of the
  // bottom panel, measured from the panel edge (so over the bar there). A second,
  // empty surface reserves the band so windows on eDP-2 stay below it. Touches in
  // the band are handled by the controller, so input passes straight through.
  Variants {
    model: Quickshell.screens.filter(s => s.name === root.targetScreen)

    Scope {
      id: keysScreen
      required property var modelData
      readonly property real k: modelData.width / root.panelPx[0]
      readonly property bool shown: root.oskActive && root.keys.length > 0

      PanelWindow {
        screen: keysScreen.modelData
        visible: keysScreen.shown && root.oskState !== 2
        anchors { top: !root.atBottom; bottom: root.atBottom; left: true; right: true }
        implicitHeight: Math.round(root.keyboardPx * keysScreen.k)
        color: "transparent"
        exclusionMode: ExclusionMode.Normal
        exclusiveZone: implicitHeight
        mask: Region {}
        WlrLayershell.namespace: "yogabook-osk-reserve"
        WlrLayershell.layer: WlrLayer.Bottom
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      }

      PanelWindow {
        screen: keysScreen.modelData
        visible: keysScreen.shown
        anchors { top: !root.atBottom; bottom: root.atBottom; left: true; right: true }
        // Keyboard only: the band. With the touchpad: the whole screen (Lenovo-style).
        implicitHeight: root.oskState === 2 ? keysScreen.modelData.height
                                            : Math.round(root.keyboardPx * keysScreen.k)
        color: "black"
        exclusionMode: ExclusionMode.Ignore
        // Takes the touches the touchscreen still reports here, so they cannot reach
        // the bar or a window under the keys; the keys themselves are typed by the MCU.
        WlrLayershell.namespace: "yogabook-osk"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        Repeater {
          model: root.keys
          Rectangle {
            required property var modelData
            readonly property bool held: modelData.code !== "" && root.heldKeys.indexOf(modelData.code) >= 0
            readonly property bool locked: modelData.code !== "" && root.lockedKeys.indexOf(modelData.code) >= 0
            readonly property bool lit: root.touched(modelData) || (modelData.label === "Fn" && root.fnHeld)
            // A top-row key that only types with Fn: its Fn label, faint, until Fn is held.
            readonly property bool fnOnly: modelData.label === "" && modelData.fn !== "" && !root.fnHeld
            x: Math.round(modelData.x * keysScreen.k)
            y: Math.round(modelData.y * keysScreen.k)
            width: Math.round(modelData.w * keysScreen.k)
            height: Math.round(modelData.h * keysScreen.k)
            radius: 8
            // Resting: dim. Finger on it: lit. Held down (Shift, Ctrl...): brightest.
            // Latched and locked modifiers are held down too; locked ones get a frame.
            color: root.idle ? "transparent"
                 : held ? Qt.rgba(1, 1, 1, 0.42) : lit ? Qt.rgba(1, 1, 1, 0.26) : Qt.rgba(1, 1, 1, 0.10)
            border.width: root.idle ? 1 : locked ? 2 : 0
            border.color: root.idle ? Qt.rgba(1, 1, 1, 0.07) : Qt.rgba(1, 1, 1, 0.8)


            // Caps Lock lamp
            Rectangle {
              visible: modelData.code === "CAPSLOCK" && !root.idle
              anchors { left: parent.left; top: parent.top; margins: 8 }
              width: 8; height: 8; radius: 4
              color: root.capsLock ? Commons.Color.accent : Qt.rgba(1, 1, 1, 0.18)
            }

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: root.keyLabel(modelData)
              visible: !root.idle
              color: held || lit ? "white" : Qt.rgba(1, 1, 1, fnOnly ? 0.3 : 0.75)
              font.family: Style.font.family
              font.pixelSize: Math.max(10, Math.round(parent.height * 0.28))
            }
          }
        }

        // "Keyboard away" beside the touchpad's top right corner, where the touchpad-alone
        // layout has its buttons. The touch controller passes this spot through and the
        // service reports a tap (hideTaps); nothing here is clickable.
        Rectangle {
          visible: root.oskState === 2
          opacity: root.idle ? 0.35 : 1
          x: Math.round((root.padPx.x + root.padPx.width) * keysScreen.k) + 16
          y: Math.round(root.padPx.y * keysScreen.k)
          width: 60
          height: 60
          radius: 14
          color: Qt.rgba(1, 1, 1, 0.08)
          border.width: 2
          border.color: Qt.rgba(1, 1, 1, 0.16)
          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "\u{F0310}"      // md-keyboard-off
            color: Qt.rgba(1, 1, 1, 0.75)
            font.family: Style.font.family
            font.pixelSize: 28
          }
        }

        // Touchpad outline and its two haptic click buttons, as on the docked touchpad.
        Rectangle {
          visible: root.oskState === 2
          opacity: root.idle ? 0.35 : 1
          x: Math.round(root.padPx.x * keysScreen.k)
          y: Math.round(root.padPx.y * keysScreen.k)
          width: Math.round(root.padPx.width * keysScreen.k)
          height: Math.round(root.padPx.height * keysScreen.k) - 2
          radius: 18
          color: "transparent"
          border.width: 2
          border.color: Qt.rgba(1, 1, 1, 0.16)

          Repeater {
            model: 2
            Rectangle {
              required property int index
              readonly property int g: 4
              readonly property int b: 2
              readonly property real mid: parent.width / 2
              readonly property int buttons: Math.round(root.padButtonsPx * keysScreen.k)
              x: index === 0 ? b + g : Math.round(mid + g / 2)
              width: index === 0 ? Math.round(mid - g / 2) - (b + g) : parent.width - b - g - x
              y: parent.height - buttons + g
              height: buttons - 2 * g - b
              radius: 0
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
