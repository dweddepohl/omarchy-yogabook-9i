import QtQuick
import Quickshell
import Quickshell.Hyprland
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
//   corner <left|right> <x> <y> <w> <h> [k]
//                            the touchpad alone over the windows (nothing reserved): in
//                            a bottom corner or where it was dragged; left/right is the
//                            screen half it sits in. Buttons by it: fold away to a tab,
//                            drag, keyboard on, touchpad off
//   tab <left|right> <x> <y> <w> <h> [k]
//                            that touchpad folded away: a small tab on that edge, level
//                            with it, that brings it back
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
  property string side: "right"     // corner and tab: the screen half the pad sits in
  // Dragging the free touchpad: offset from where the service has it, until it moves.
  property real dragX: 0
  property real dragY: 0
  property bool dragging: false
  onPadChanged: if (!dragging) { dragX = 0; dragY = 0 }

  // The keyboard at the bottom, pulled down by its tab: how far it has slid off the
  // screen. The service switches the keys off for the pull (the same hold file), so
  // the finger types nothing when it gets to where they were.
  property real kbOffset: 0
  onOskStateChanged: { riseStop(); kbRising = false; kbBack.stop(); kbAway.stop(); kbOpen.stop(); kbHalf.stop(); kbGiveUp.stop(); kbOffset = 0 }
  // Pulled up instead (kbOffset below zero): the keyboard rises to the top of the
  // screen and the touchpad comes in under it, the full layout. It stays there until
  // the service has switched; if that never comes, back down.
  NumberAnimation {
    id: kbOpen; target: root; property: "kbOffset"; duration: 200; easing.type: Easing.OutCubic
    onFinished: { root.releasePad("touchpad"); kbGiveUp.restart() }
  }
  // And the way back: the full layout pulled down by the grip at the top of the
  // screen (kbOffset above zero there). The keyboard sinks to the bottom, the
  // touchpad leaves under it, and the keyboard alone is what stays.
  NumberAnimation {
    id: kbHalf; target: root; property: "kbOffset"; duration: 200; easing.type: Easing.OutCubic
    onFinished: { root.releasePad("bottom"); kbGiveUp.restart() }
  }
  Timer { id: kbGiveUp; interval: 5000; onTriggered: if (root.kbOffset !== 0) kbBack.start() }
  NumberAnimation { id: kbBack; target: root; property: "kbOffset"; to: 0; duration: 170; easing.type: Easing.OutCubic }
  NumberAnimation {
    id: kbAway; target: root; property: "kbOffset"; duration: 170; easing.type: Easing.OutCubic
    // Off first, then the hold: the keys do not come back in between.
    onFinished: Quickshell.execDetached(["sh", "-c", "\"$2\" off; echo 0 > \"$1\"", "sh", root.padHold,
                                         Quickshell.env("HOME") + "/.local/bin/yogabook-osk"])
  }

  // While a finger drags the pad the service switches it off (no haptics or touchpad
  // under the moving finger); the drawing stays. The hold file says so (1 = held).
  readonly property string padHold: "/var/lib/yogabook/pad-hold"
  function holdPad() { Quickshell.execDetached(["sh", "-c", "echo 1 > \"$1\"", "sh", root.padHold]) }
  // Store the new place first, then drop the hold: the touchpad comes back there.
  function releasePad(mode) {
    var cmd = "echo 0 > \"$1\""
    if (mode) cmd = "\"$2\" mode \"$3\"; " + cmd
    Quickshell.execDetached(["sh", "-c", cmd, "sh", root.padHold,
                             Quickshell.env("HOME") + "/.local/bin/yogabook-osk", mode || ""])
  }

  // Let go after a drag: snap to a screen edge within reach, and tell the service.
  // Against the bottom edge and a side it is a plain corner (pad-left/-right).
  function placePad(w, h) {
    var snap = 32
    var x = root.pad.x + root.dragX, y = root.pad.y + root.dragY
    var maxX = w - root.pad.width, maxY = h - root.pad.height
    if (Math.abs(root.dragX) < 8 && Math.abs(root.dragY) < 8) { root.dragX = 0; root.dragY = 0; root.releasePad(""); return }
    if (x < snap) x = 0
    if (x > maxX - snap) x = maxX
    if (y < snap) y = 0
    if (y > maxY - snap) y = maxY
    root.dragX = x - root.pad.x; root.dragY = y - root.pad.y
    var mode = y === maxY && x === 0 ? "pad-left"
             : y === maxY && x === maxX ? "pad-right"
             : "pad@" + (x / w).toFixed(4) + "," + (y / h).toFixed(4)
    root.releasePad(mode)
  }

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
    } else if ((parts[0] === "corner" || parts[0] === "tab") && (parts[1] === "left" || parts[1] === "right")
               && (parts.length === 6 || parts.length === 7)) {
      var cx = clampInt(parts[2], 0, 4000), cy = clampInt(parts[3], 0, 4000)
      var cw = clampInt(parts[4], 1, 4000), ch = clampInt(parts[5], 1, 4000)
      var ck = parts.length === 7 ? clampInt(parts[6], 0, 4000) : 0
      if (!isNaN(cx) && !isNaN(cy) && !isNaN(cw) && !isNaN(ch) && !isNaN(ck)) {
        root.pad = Qt.rect(cx, cy, cw, ch); root.buttons = Math.min(ck, ch)
        root.side = parts[1]; root.mode = parts[0]; return
      }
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
  // The two voice buttons together (VOICE_PAD in the service).
  readonly property rect voicePx: Qt.rect(1080, 1600, 720, 200)
  property int oskState: 0
  readonly property bool atBottom: oskState === 3 || kbRising
  // The keyboard being pulled up from the keyboard tab at the bottom edge while it
  // is still off: drawn like the keyboard at the bottom, kbOffset from the whole band
  // (out of sight) to 0 (up). Let go far enough and it is switched on there.
  property bool kbRising: false
  NumberAnimation {
    id: kbRise; target: root; property: "kbOffset"; to: 0; duration: 200; easing.type: Easing.OutCubic
    onFinished: {
      Quickshell.execDetached(["sh", "-c", "\"$1\" mode bottom && \"$1\" on", "sh",
                               Quickshell.env("HOME") + "/.local/bin/yogabook-osk"])
      kbRiseGiveUp.restart()
    }
  }
  NumberAnimation {
    id: kbSink; target: root; property: "kbOffset"; duration: 200; easing.type: Easing.InCubic
    onFinished: root.kbRising = false
  }
  // A tap on that tab: the keyboard peeks out and drops back, to say "pull me up".
  SequentialAnimation {
    id: kbHint
    property real band: 0
    NumberAnimation { target: root; property: "kbOffset"; to: kbHint.band - 70; duration: 160; easing.type: Easing.OutCubic }
    NumberAnimation { target: root; property: "kbOffset"; to: kbHint.band; duration: 260; easing.type: Easing.OutBounce }
    onFinished: root.kbRising = false
  }
  Timer { id: kbRiseGiveUp; interval: 6000; onTriggered: if (root.kbRising) { kbSink.to = kbHint.band; kbSink.start() } }
  function riseStop() { kbRise.stop(); kbSink.stop(); kbHint.stop(); kbRiseGiveUp.stop() }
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
  // Panel px the grip above the full layout is pulled down, -1 when not held. The
  // service reads it: it holds the touchscreen there, so no pointer reaches the grip.
  property real gripPull: -1
  property int padOffTaps: -1         // ...and on the "touchpad away" button under it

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

  // Keyboard + touchpad -> the touchpad alone, where it last sat alone (keys off).
  function keyboardAway() {
    Quickshell.execDetached([Quickshell.env("HOME") + "/.local/bin/yogabook-osk", "keys"])
  }

  FileView {
    path: "/run/yogabook/osk"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      var n = parseInt(String(text()).trim(), 10)
      var was = root.oskState
      root.oskState = (n >= 1 && n <= 5) ? n : 0
      // The keys went away: back to the voice buttons if they were opened from
      // there (yogabook-osk decides; it does nothing otherwise).
      if (was >= 1 && was <= 3 && root.oskState === 0) root.osk(["voice-return"])
    }
    onLoadFailed: root.oskState = 0
  }

  // The service replaces this file on every change, often twice within 10 ms
  // (a tap: key down, key up). The watcher then misses the second one now and
  // then, and the keys would show a stale state (a latched Super not lit) until
  // the next touch. So also look a few times a second while the keys are shown.
  property string oskKeysText: ""

  Timer {
    interval: root.idle ? 1000 : 150
    running: root.oskActive
    repeat: true
    onTriggered: oskKeysFile.reload()
  }

  FileView {
    id: oskKeysFile
    path: "/run/yogabook/osk-keys"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      var raw = text()
      if (raw === root.oskKeysText) return
      root.oskKeysText = raw
      try {
        var d = JSON.parse(raw)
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
        // Keyboard + touchpad -> the keyboard alone, at the bottom: there it has the
        // pull tab that brings the touchpad back.
        var padOffs = +d.nopad || 0
        if (root.padOffTaps >= 0 && padOffs > root.padOffTaps) root.osk(["mode", "bottom"])
        root.padOffTaps = padOffs
        root.gripPull = (typeof d.grip === "number") ? d.grip : -1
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

  // Keyboard tab: a small tab with a keyboard on it at the bottom edge of the bottom
  // screen, shown while an app has a text field active and the laptop is being
  // operated by touch or pen with no keys on the screen. A tap puts the keys there.
  //  - /run/yogabook/input-mode (service yogabook-input-mode): touch | keys, the
  //    kind of the last input (touch is a finger or the pen).
  //  - fcitx5 knows which input contexts are focused: apps report a text field to
  //    the input method (text-input), and its DebugInfo lists them with "focus:1".
  //    Asked only while the tab could show.
  property string inputKind: ""
  property bool textField: false
  property bool tabWanted: false      // textField, held a moment: no flicker between fields
  readonly property bool touchOrPen: inputKind === "touch"
  // Never with the real keyboard lying on the screen (strip: at the bottom, touchpad:
  // at the top): the keys are already there.
  readonly property bool keyboardOnScreen: mode === "strip" || mode === "touchpad"
  readonly property bool tabPossible: touchOrPen && !oskActive && !keyboardOnScreen
  onTabPossibleChanged: if (!tabPossible) { textField = false; tabWanted = false }
  onTextFieldChanged: {
    if (textField) { tabLinger.stop(); tabWanted = true }
    else tabLinger.restart()
  }

  Timer { id: tabLinger; interval: 1200; onTriggered: root.tabWanted = root.textField }

  FileView {
    id: inputKindFile
    path: "/run/yogabook/input-mode"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      var kind = text().trim()
      root.inputKind = (kind === "touch" || kind === "keys") ? kind : ""
    }
    onLoadFailed: root.inputKind = ""
  }

  // The watcher can miss a replaced file (see osk-keys below).
  Timer { interval: 2000; running: true; repeat: true; onTriggered: inputKindFile.reload() }

  Process {
    id: textFieldProbe
    command: ["busctl", "--user", "--timeout=1", "call", "org.fcitx.Fcitx5", "/controller",
              "org.fcitx.Fcitx.Controller1", "DebugInfo"]
    stdout: StdioCollector {
      onStreamFinished: root.textField = root.tabPossible && text.indexOf(" focus:1") >= 0
    }
  }

  Timer {
    interval: 400
    running: root.tabPossible
    repeat: true
    onTriggered: if (!textFieldProbe.running) textFieldProbe.running = true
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

      // Touchpad on its own over the windows (a bottom corner, or wherever it was
      // dragged): they run on underneath. A transparent surface over the whole screen,
      // so the pad can sit anywhere. Only its buttons take input: for the cursor the
      // pad is not there (it clicks what lies underneath), and the touch controller
      // keeps finger touches inside the frame for the touchpad.
      PanelWindow {
        id: cornerWindow
        screen: perScreen.modelData
        visible: root.mode === "corner"
        readonly property bool right: root.side === "right"
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        mask: Region { item: cornerButtons }
        // Own name: hyprexpo lets this one float over a full overview (float_layer).
        WlrLayershell.namespace: "yogabook-touchpad-float"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        Item {
          id: cornerSpace
          anchors.fill: parent
        }

        Rectangle {
          id: cornerPad
          x: root.pad.x + root.dragX
          y: root.pad.y + root.dragY
          width: root.pad.width
          height: root.pad.height
          // See-through: the window underneath stays readable; the outline marks the pad.
          color: Qt.rgba(0, 0, 0, 0.5)
          radius: 18
          PadOutline { border.color: Qt.rgba(1, 1, 1, root.dragging ? 0.7 : 0.35) }
        }

        Row {
          id: cornerButtons
          // Above the pad (below it when there is no room), on the screen-edge side
          // so the thumb finds them by the pad.
          readonly property bool above: cornerPad.y >= height + 12
          x: cornerWindow.right ? cornerPad.x + cornerPad.width - width : cornerPad.x
          y: above ? cornerPad.y - height - 12 : cornerPad.y + cornerPad.height + 12
          spacing: 12
          layoutDirection: cornerWindow.right ? Qt.RightToLeft : Qt.LeftToRight
          opacity: 0.85
          PadButton {
            glyph: cornerWindow.right ? "\u{F0142}" : "\u{F0141}"   // md-chevron right/left: fold away
            onTapped: { root.mode = "tab"; root.osk(["collapse"]) }
          }
          // Drag handle: the pad follows the finger; let go and the touchpad moves there.
          Rectangle {
            width: 60
            height: 60
            radius: 14
            color: Qt.rgba(1, 1, 1, dragArea.pressed ? 0.22 : 0.08)
            border.width: 2
            border.color: Qt.rgba(1, 1, 1, 0.16)
            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "\u{F0041}"     // md-arrow-all
              color: Qt.rgba(1, 1, 1, 0.75)
              font.family: Style.font.family
              font.pixelSize: 28
            }
            MouseArea {
              id: dragArea
              anchors.fill: parent
              property point start
              property point origin
              onPressed: function(m) {
                start = mapToItem(cornerSpace, m.x, m.y)
                origin = Qt.point(root.dragX, root.dragY)
                root.dragging = true
                root.holdPad()
              }
              onPositionChanged: function(m) {
                var p = mapToItem(cornerSpace, m.x, m.y)
                var w = cornerSpace.width, h = cornerSpace.height
                root.dragX = Math.max(-root.pad.x, Math.min(w - root.pad.width - root.pad.x, origin.x + p.x - start.x))
                root.dragY = Math.max(-root.pad.y, Math.min(h - root.pad.height - root.pad.y, origin.y + p.y - start.y))
              }
              onReleased: { root.dragging = false; root.placePad(cornerSpace.width, cornerSpace.height) }
              onCanceled: { root.dragging = false; root.dragX = 0; root.dragY = 0; root.releasePad("") }
            }
          }
          PadButton {
            glyph: "\u{F030C}"     // md-keyboard
            onTapped: root.osk(["mode", "touchpad"])
          }
          PadButton {
            glyph: "\u{F0156}"     // md-close
            onTapped: { root.mode = "off"; root.osk(["off"]) }
          }
        }
      }

      // The corner touchpad folded away: a small tab against the edge; a tap brings it back.
      PanelWindow {
        id: tabWindow
        screen: perScreen.modelData
        visible: root.mode === "tab"
        readonly property bool right: root.side === "right"
        // Against the edge it is nearest, level with where the touchpad was.
        anchors { top: true; left: !right; right: right }
        margins.top: Math.max(0, Math.round(root.pad.y + root.pad.height / 2 - implicitHeight / 2))
        implicitWidth: 34
        implicitHeight: 110
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "yogabook-touchpad"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        Rectangle {
          // Wider than the window by the overhang on the screen-edge side: that side's
          // outline falls off the screen, so fill and outline run on under the edge.
          readonly property int overhang: 20
          x: tabWindow.right ? 0 : -overhang
          width: parent.width + overhang
          height: parent.height
          color: Qt.rgba(0, 0, 0, tabArea.pressed ? 0.95 : 0.75)
          border.width: 2
          border.color: Qt.rgba(1, 1, 1, 0.22)
          // Rounded on the inner side only; the outer side sits on the screen edge.
          topLeftRadius: tabWindow.right ? 14 : 0
          bottomLeftRadius: tabWindow.right ? 14 : 0
          topRightRadius: tabWindow.right ? 0 : 14
          bottomRightRadius: tabWindow.right ? 0 : 14

          Text {
            // Centred on the visible part.
            x: (tabWindow.right ? 0 : parent.overhang) + (tabWindow.width - width) / 2
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: tabWindow.right ? "\u{F0141}" : "\u{F0142}"   // points inward: pull it out
            color: Qt.rgba(1, 1, 1, 0.8)
            font.family: Style.font.family
            font.pixelSize: 26
          }
          MouseArea {
            id: tabArea
            anchors.fill: parent
            onClicked: { root.mode = "off"; root.osk(["on"]) }
          }
        }
      }

      // The voice buttons (state 5): one tab against the bottom edge with two buttons
      // in it, where the service has them (voicePx, panel px). The touch controller
      // takes the touches and clicks; this only draws. Left starts and stops
      // dictation, right is Enter.
      PanelWindow {
        id: voiceWindow
        screen: perScreen.modelData
        visible: root.oskState === 5
        // The service puts them at the edge that is the foot of the screen as the
        // laptop is held, so here they are always at the bottom, in the middle.
        readonly property real k: Math.max(perScreen.modelData.width, perScreen.modelData.height) / root.panelPx[0]
        anchors { bottom: true; left: true }
        margins.left: Math.round((perScreen.modelData.width - implicitWidth) / 2)
        implicitWidth: Math.round(root.voicePx.width * k)
        implicitHeight: Math.round(root.voicePx.height * k)
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "yogabook-touchpad"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        Rectangle {
          // The tab: rounded at the top; the lower outline falls off the screen.
          width: parent.width
          height: parent.height + 20
          color: Qt.rgba(0, 0, 0, 0.82)
          border.width: 2
          border.color: Qt.rgba(1, 1, 1, 0.22)
          topLeftRadius: 22
          topRightRadius: 22
        }

        Row {
          id: voiceRow
          readonly property int pad: 12
          x: pad
          y: pad
          spacing: pad
          Repeater {
            model: 2
            Rectangle {
              required property int index
              width: (voiceWindow.width - 3 * voiceRow.pad) / 2
              height: voiceWindow.height - 2 * voiceRow.pad
              radius: 14
              color: Qt.rgba(1, 1, 1, 0.12)
              border.width: 1
              border.color: Qt.rgba(1, 1, 1, 0.28)

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: index === 0 ? "\u{F036C}" : "\u{F0311}"   // md-microphone, md-keyboard-return
                color: Qt.rgba(1, 1, 1, 0.9)
                font.family: Style.font.family
                font.pixelSize: Math.round(parent.height * 0.45)
              }
            }
          }
        }
      }

      // The keyboard tab (see tabWanted): against the bottom edge, in the middle, or
      // to the left while the touchpad alone or the voice buttons have the middle.
      PanelWindow {
        id: keysTab
        screen: perScreen.modelData
        // Not with the laptop turned to portrait: the keys are fixed on the panel
        // and go away again there (yogabook-rotate).
        // Stays while it is being pulled, also when the text field lets go meanwhile.
        visible: ((root.tabWanted && root.tabPossible) || keysTabArea.pressed || (root.kbRising && !root.oskActive)) && perScreen.modelData.width > perScreen.modelData.height
        anchors { bottom: true; left: true }
        margins.left: Math.round(perScreen.modelData.width * (root.oskState >= 4 ? 0.12 : 0.5) - implicitWidth / 2)
        implicitWidth: 120
        implicitHeight: 40
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "yogabook-touchpad"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        Rectangle {
          // Taller than the window by the overhang: the lower outline falls off the screen.
          readonly property int overhang: 20
          opacity: root.kbRising ? 0 : 1      // the rising keyboard brings its own tab
          width: parent.width
          height: parent.height + overhang
          color: Qt.rgba(0, 0, 0, keysTabArea.pressed ? 0.95 : 0.75)
          border.width: 2
          border.color: Qt.rgba(1, 1, 1, 0.22)
          topLeftRadius: 14
          topRightRadius: 14

          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            y: (keysTab.height - height) / 2
            textFormat: Text.PlainText
            text: "\u{F030C}"   // md-keyboard
            color: Qt.rgba(1, 1, 1, 0.8)
            font.family: Style.font.family
            font.pixelSize: 26
          }
          MouseArea {
            id: keysTabArea
            anchors.fill: parent
            preventStealing: true
            // Pull the keyboard up by it; a tap only shows that it can be pulled.
            readonly property real band: Math.round(root.keyboardPx * perScreen.modelData.width / root.panelPx[0])
            property real startY: 0
            property bool pulling: false
            property real sampleY: 0
            property real sampleT: 0
            property real speed: 0
            function sceneY(mouse) { return mapToItem(null, mouse.x, mouse.y).y }
            onPressed: function(mouse) {
              root.riseStop()
              startY = sceneY(mouse); pulling = false
              sampleY = startY; sampleT = Date.now(); speed = 0
              kbHint.band = band
              if (!root.kbRising) root.kbOffset = band
            }
            onPositionChanged: function(mouse) {
              if (!pressed) return
              var y = sceneY(mouse), now = Date.now(), up = startY - y
              if (!pulling && up < 6) return
              pulling = true
              root.kbRising = true
              root.kbOffset = Math.max(0, Math.min(band, band - up))
              if (now - sampleT >= 25) { speed = (y - sampleY) / (now - sampleT); sampleY = y; sampleT = now }
            }
            onReleased: {
              if (!pulling) { root.kbOffset = band; root.kbRising = true; kbHint.restart(); return }
              pulling = false
              var up = band - root.kbOffset
              if (up > band * 0.3 || (up > 24 && Date.now() - sampleT < 150 && speed <= -0.6)) kbRise.start()
              else { kbSink.to = band; kbSink.start() }
            }
            onCanceled: { pulling = false; if (root.kbRising) { kbSink.to = band; kbSink.start() } }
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
      readonly property bool shown: (root.oskActive || root.kbRising) && root.keys.length > 0

      PanelWindow {
        screen: keysScreen.modelData
        visible: keysScreen.shown && root.oskActive && root.oskState !== 2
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
        id: keysWindow
        readonly property int band: Math.round(root.keyboardPx * keysScreen.k)
        // The keyboard at the bottom, and the full layout being pulled down by its
        // grip: the surface is the whole screen, see-through, and the sheet with the
        // keys and the touchpad moves in it. The surface itself never changes size or
        // place between the two layouts or during a drag: that would flicker.
        readonly property bool lifting: root.atBottom || (root.oskState === 2 && root.kbOffset > 0)
        // Whole screen: held by all four edges, the same in both layouts.
        readonly property bool whole: root.oskState === 2 || lifting
        anchors { top: true; bottom: whole; left: true; right: true }
        // Keyboard only: the band. With the touchpad: the whole screen (Lenovo-style).
        implicitHeight: root.oskState === 2 || lifting ? keysScreen.modelData.height : band
        color: lifting ? "transparent" : "black"
        mask: lifting ? liftMask : null
        Region { id: liftMask; item: sheet }
        exclusionMode: ExclusionMode.Ignore
        // Takes the touches the touchscreen still reports here, so they cannot reach
        // the bar or a window under the keys; the keys themselves are typed by the MCU.
        WlrLayershell.namespace: "yogabook-osk"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        Item {
        id: sheet
        width: parent.width
        height: keysWindow.lifting ? keysScreen.modelData.height : parent.height
        y: !keysWindow.lifting ? 0
           : root.atBottom ? keysScreen.modelData.height - keysWindow.band + Math.round(root.kbOffset) : Math.round(root.kbOffset)

        Rectangle { anchors.fill: parent; color: "black"; visible: keysWindow.lifting }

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

        // The grip of the full layout, in the strip above the top row of keys: the
        // one place there the touch controller leaves alone. Pull it down and the
        // keyboard sinks to the bottom, the touchpad leaves, the keyboard alone stays.
        // Only drawn here: the service follows the finger (root.gripPull).
        Rectangle {
          id: topGrip
          visible: root.oskState === 2
          opacity: root.idle ? 0.5 : 1
          width: 240
          height: kbTab.grip
          x: Math.round((parent.width - width) / 2)
          // The same tab as on the keyboard alone: at rest its foot shows in the
          // strip, pulled down it stands on the keyboard's top edge.
          y: Math.max(-kbTab.grip, kbTab.topGap - kbTab.grip - Math.round(root.kbOffset))
          readonly property real onScreenY: sheet.y + y
          topLeftRadius: 14
          topRightRadius: 14
          color: "black"

          Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            // In the middle; lower when the tab is partly above the screen's edge.
            y: Math.min(parent.height - height - 7, Math.max((parent.height - height) / 2, 6 - parent.onScreenY))
            width: 76; height: 6; radius: 3
            color: Qt.rgba(1, 1, 1, 0.5)
          }
        }

        // "Keyboard away" beside the touchpad's top right corner, where the touchpad-alone
        // layout has its buttons. The touch controller passes this spot through and the
        // service reports a tap (hideTaps); nothing here is clickable.
        Rectangle {
          visible: root.oskState === 2 || keysWindow.lifting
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

        // "Touchpad away" under it: the keyboard alone. Reported the same way.
        Rectangle {
          visible: root.oskState === 2 || keysWindow.lifting
          opacity: root.idle ? 0.35 : 1
          x: Math.round((root.padPx.x + root.padPx.width) * keysScreen.k) + 16
          y: Math.round(root.padPx.y * keysScreen.k) + 72
          width: 60
          height: 60
          radius: 14
          color: Qt.rgba(1, 1, 1, 0.08)
          border.width: 2
          border.color: Qt.rgba(1, 1, 1, 0.16)
          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "\u{F07F8}"      // md-trackpad; the font has no crossed-out one
            color: Qt.rgba(1, 1, 1, 0.75)
            font.family: Style.font.family
            font.pixelSize: 28
          }
          Rectangle {             // the stroke through it, as on md-keyboard-off above
            anchors.centerIn: parent
            width: 34; height: 3; radius: 1.5
            rotation: 45
            color: Qt.rgba(1, 1, 1, 0.75)
            border.width: 0
          }
        }

        // Touchpad outline and its two haptic click buttons, as on the docked touchpad.
        Rectangle {
          visible: root.oskState === 2 || keysWindow.lifting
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

      // The pull tab on the keyboard at the bottom: drag it down and the keyboard goes
      // along; let go early and it comes back, further (or with a flick) and it is gone.
      // Pull it up instead and the touchpad comes with the keyboard: the full layout.
      // In the full layout the same drag goes on from the grip above the top row of
      // keys (topGrip, drawn with the keys: that surface covers this one).
      // The surface covers the band and the tab above it and does not move, so the
      // finger's place is steady; only the tab takes input.
      PanelWindow {
        id: kbTab
        screen: keysScreen.modelData
        // Up in the full layout as well, hidden under the keys' surface: appearing
        // only when the keyboard lands at the bottom, it would fly in.
        visible: keysScreen.shown && (root.atBottom || root.oskState === 2)
        // What is free above the top row of keys (they start 40 panel px down).
        readonly property int topGap: Math.round(40 * keysScreen.k)
        readonly property int band: Math.round(root.keyboardPx * keysScreen.k)
        readonly property int grip: 36
        // The whole screen high: the tab goes down with the keyboard and up to the top.
        readonly property int rise: Math.max(0, keysScreen.modelData.height - band)
        anchors { bottom: true; left: true; right: true }
        implicitHeight: keysScreen.modelData.height
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        mask: Region { item: kbHandle }
        WlrLayershell.namespace: "yogabook-osk-tab"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        Rectangle {
          id: kbHandle
          readonly property real onScreenY: y
          width: 240
          height: kbTab.grip
          x: Math.round((kbTab.width - width) / 2)
          // Up at the top only its foot shows, in that strip (see topGrip).
          // In the full layout: where topGrip is, so it is there when that one goes.
          y: Math.max(kbTab.topGap - kbTab.grip,
                      (root.atBottom ? kbTab.height - kbTab.band : 0) - kbTab.grip + Math.round(root.kbOffset))
          color: "black"
          topLeftRadius: 14
          topRightRadius: 14
          opacity: root.idle ? 0.5 : 1

          Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            // In the middle; lower when the tab is partly above the screen's edge.
            y: Math.min(parent.height - height - 7, Math.max((parent.height - height) / 2, 6 - parent.onScreenY))
            width: 76; height: 6; radius: 3
            color: Qt.rgba(1, 1, 1, 0.5)
          }

          // The tab runs on under the keyboard's top edge: the two are separate
          // surfaces and can be a few pixels apart for a frame while they move.
          Rectangle {
            visible: root.atBottom
            x: 0; y: parent.height
            width: parent.width; height: 16
            color: "black"
          }

          MouseArea {
            id: kbDrag
            anchors.fill: parent
            preventStealing: true
            property bool held: false
            property real grabY: 0
            property real sampleY: 0
            property real sampleT: 0
            property real speed: 0      // px per ms, downwards

            function sceneY(mouse) { return mapToItem(null, mouse.x, mouse.y).y }
            function settle(away) {
              if (away) { kbAway.to = kbTab.band; kbAway.start() }
              else { kbBack.start(); root.releasePad("") }
            }

            function press(y, fromService) {
              kbBack.stop(); kbAway.stop(); kbOpen.stop(); kbHalf.stop(); kbGiveUp.stop()
              held = true
              grabY = y - root.kbOffset
              sampleY = y; sampleT = Date.now(); speed = 0
              // The hold switches the touch controller off so the pointer comes
              // through; a pull the service reports needs it on.
              if (!fromService) root.holdPad()
            }
            Connections {
              target: root
              function onGripPullChanged() {
                if (root.gripPull < 0) { kbDrag.release(); return }
                if (root.oskState !== 2) return
                if (!kbDrag.held) { if (root.gripPull > 0) return; kbDrag.press(0, true) }
                kbDrag.move(root.gripPull * keysScreen.k)
              }
            }
            function move(y) {
              if (!held) return
              var now = Date.now()
              root.kbOffset = root.atBottom ? Math.max(-kbTab.rise, Math.min(kbTab.band, y - grabY))
                                            : Math.max(0, Math.min(kbTab.rise, y - grabY))
              if (now - sampleT >= 25) { speed = (y - sampleY) / (now - sampleT); sampleY = y; sampleT = now }
            }
            function release() {
              if (!held) return
              held = false
              if (!root.atBottom) {
                // The full layout: a third of the way down, or a flick, and the
                // keyboard alone stays. A tap does nothing.
                if (root.kbOffset > kbTab.rise * 0.3 || (root.kbOffset > 24 && Date.now() - sampleT < 150 && speed >= 0.6)) {
                  kbHalf.to = kbTab.rise; kbHalf.start()
                } else settle(false)
                return
              }
              if (root.kbOffset < 0) {
                // Up: a third of the way, or a flick, and the full layout opens.
                var up = -root.kbOffset
                if (up > kbTab.rise * 0.3 || (up > 24 && Date.now() - sampleT < 150 && speed <= -0.6)) {
                  kbOpen.to = -kbTab.rise; kbOpen.start()
                } else settle(false)
                return
              }
              settle(root.kbOffset > kbTab.band * 0.3
                     || (root.kbOffset > 24 && Date.now() - sampleT < 150 && speed >= 0.6))
            }
            function cancel() { if (held) { held = false; settle(false) } }

            onPressed: function(mouse) { press(sceneY(mouse)) }
            onPositionChanged: function(mouse) { move(sceneY(mouse)) }
            onReleased: release()
            onCanceled: cancel()
          }
        }
      }
    }
  }
}
