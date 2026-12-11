import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Lenovo Yoga Book 9 virtual input.
//  - Touchpad haptics: tap intensity 0-3 of the virtual touchpad's click buttons.
//    /var/lib/yogabook/haptics-level, set with ~/.local/bin/yogabook-haptics.
//  - On-screen keyboard switch: /var/lib/yogabook/osk-enabled, set with
//    ~/.local/bin/yogabook-osk. The yogabook-touchpad service turns the touch
//    controller's keyboard mode on while the physical keyboard is off the screen
//    and reports it in /run/yogabook/osk; while that reads 1 this draws the keys
//    (layout-us.json, measured in bottom-panel pixels) at the top of eDP-2.
BarWidget {
  id: root
  moduleName: "daan.yogabook"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property string home: Quickshell.env("HOME")
  property int level: 3
  property bool oskWanted: false
  property string oskMode: "touchpad"  // touchpad | top | bottom (the user's choice)
  property int oskState: 0            // what is up: 0 off, 1 top, 2 keyboard + touchpad, 3 bottom
  readonly property bool atBottom: oskState === 3
  readonly property bool oskActive: oskState > 0
  // Touchpad under the keys (bottom-panel px), as the service sets it up (Lenovo's layout).
  readonly property rect padPx: Qt.rect(893, 1100, 1987 - 893, 1800 - 1100)
  readonly property int padButtonsPx: 127
  property var keys: []
  // From the service (/run/yogabook/osk-keys): keys a finger is on (MCU rects, panel
  // px), keys held down (evdev names) and Caps Lock.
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
  // touch, which it does not type. The settings key (top right) opens and closes the popup.
  property bool idle: false
  property int settingsTaps: -1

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
  readonly property var panelPx: [2880, 1800]
  readonly property int keyboardPx: 1100   // keyboard band height in panel pixels
  property bool popupOpen: false
  // The bar exists once per monitor; only its first instance draws the keyboard.
  readonly property bool overlayOwner: {
    var items = bar && typeof bar.moduleWidgets === "function" ? bar.moduleWidgets(moduleName) : [root]
    return items.length === 0 || items[0] === root
  }

  function close() { popupOpen = false }

  function setLevel(n) {
    if (n < 0 || n > 3 || n === root.level) return
    root.level = n   // optimistic; the file watch confirms
    root.bar.run("'" + root.home + "/.local/bin/yogabook-haptics' " + n)
  }

  function setOsk(on) {
    root.oskWanted = on
    root.bar.run("'" + root.home + "/.local/bin/yogabook-osk' " + (on ? "on" : "off"))
  }

  function setOskMode(mode) {
    root.oskMode = mode
    root.bar.run("'" + root.home + "/.local/bin/yogabook-osk' mode " + mode)
  }

  function readFlag(text) { return String(text || "").trim() === "1" }

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  FileView {
    path: "/var/lib/yogabook/haptics-level"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      var n = parseInt(String(text()).trim(), 10)
      if (n >= 0 && n <= 3) root.level = n
    }
  }

  FileView {
    path: "/var/lib/yogabook/osk-enabled"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.oskWanted = root.readFlag(text())
    onLoadFailed: root.oskWanted = false
  }

  FileView {
    path: "/var/lib/yogabook/osk-mode"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      var m = String(text()).trim()
      root.oskMode = (m === "top" || m === "bottom") ? m : "touchpad"
    }
    onLoadFailed: root.oskMode = "touchpad"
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
        if (root.settingsTaps >= 0 && taps > root.settingsTaps && root.overlayOwner) root.popupOpen = !root.popupOpen
        root.settingsTaps = taps
      } catch (e) {
        root.touchRects = []; root.heldKeys = []; root.latchedKeys = []; root.lockedKeys = []
      }
    }
  }

  FileView {
    path: "/run/yogabook/osk"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      var n = parseInt(String(text()).trim(), 10)
      root.oskState = (n >= 1 && n <= 3) ? n : 0
    }
    onLoadFailed: root.oskState = 0
  }

  FileView {
    path: Qt.resolvedUrl("layout-us.json")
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

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.oskWanted ? "󰌌" : "󰌐"
    tooltipText: strings.t("tooltip").arg(strings.t("level." + root.level))
                                     .arg(strings.t(root.oskWanted ? "osk.on" : "osk.off"))
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) root.setOsk(!root.oskWanted)
      else root.popupOpen = !root.popupOpen
    }
  }

  component PopupText: Text {
    textFormat: Text.PlainText
    color: Commons.Color.popups.text
    font.family: Style.font.family
    wrapMode: Text.WordWrap
  }

  component Choice: Button {
    fontSize: Style.font.caption
    foreground: root.bar ? root.bar.foreground : Commons.Color.popups.text
    fontFamily: root.bar ? root.bar.fontFamily : Style.font.family
    horizontalPadding: Style.spacing.sm
    verticalPadding: Style.spacing.controlPaddingY
    bordered: true
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(300))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(10)

      PopupText {
        width: parent.width
        text: strings.t("title")
        font.pixelSize: Style.font.subtitle
        font.bold: true
      }

      PopupText { width: parent.width; text: strings.t("haptics"); font.pixelSize: Style.font.body; font.bold: true }
      PopupText { width: parent.width; text: strings.t("haptics.meta"); opacity: 0.7; font.pixelSize: Style.font.caption }
      Grid {
        id: levelGrid
        width: parent.width
        columns: 4
        spacing: Style.spacing.xs
        readonly property real cellWidth: (width - spacing * (columns - 1)) / columns
        Repeater {
          model: 4
          Choice {
            required property int index
            width: levelGrid.cellWidth
            text: strings.t("level." + index)
            active: root.level === index
            onClicked: root.setLevel(index)
          }
        }
      }

      PopupText { width: parent.width; text: strings.t("osk"); font.pixelSize: Style.font.body; font.bold: true }
      PopupText { width: parent.width; text: strings.t("osk.meta"); opacity: 0.7; font.pixelSize: Style.font.caption }
      Grid {
        id: oskGrid
        width: parent.width
        columns: 2
        spacing: Style.spacing.xs
        readonly property real cellWidth: (width - spacing * (columns - 1)) / columns
        Choice { width: oskGrid.cellWidth; text: strings.t("osk.off"); active: !root.oskWanted; onClicked: root.setOsk(false) }
        Choice { width: oskGrid.cellWidth; text: strings.t("osk.on"); active: root.oskWanted; onClicked: root.setOsk(true) }
      }
      Grid {
        id: modeGrid
        width: parent.width
        columns: 3
        spacing: Style.spacing.xs
        readonly property real cellWidth: (width - spacing * (columns - 1)) / columns
        Repeater {
          model: ["touchpad", "top", "bottom"]
          Choice {
            required property string modelData
            width: modeGrid.cellWidth
            text: strings.t("osk.mode." + modelData)
            active: root.oskMode === modelData
            onClicked: root.setOskMode(modelData)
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
    model: Quickshell.screens.filter(s => s.name === "eDP-2" && root.overlayOwner)

    Scope {
      id: perScreen
      required property var modelData
      readonly property real k: modelData.width / root.panelPx[0]
      readonly property bool shown: root.oskActive && root.keys.length > 0

      PanelWindow {
        screen: perScreen.modelData
        visible: perScreen.shown && root.oskState !== 2
        anchors { top: !root.atBottom; bottom: root.atBottom; left: true; right: true }
        implicitHeight: Math.round(root.keyboardPx * perScreen.k)
        color: "transparent"
        exclusionMode: ExclusionMode.Normal
        exclusiveZone: implicitHeight
        mask: Region {}
        WlrLayershell.namespace: "yogabook-osk-reserve"
        WlrLayershell.layer: WlrLayer.Bottom
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      }

      PanelWindow {
        screen: perScreen.modelData
        visible: perScreen.shown
        anchors { top: !root.atBottom; bottom: root.atBottom; left: true; right: true }
        // Keyboard only: the band. With the touchpad: the whole screen (Lenovo-style).
        implicitHeight: root.oskState === 2 ? perScreen.modelData.height
                                            : Math.round(root.keyboardPx * perScreen.k)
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
            x: Math.round(modelData.x * perScreen.k)
            y: Math.round(modelData.y * perScreen.k)
            width: Math.round(modelData.w * perScreen.k)
            height: Math.round(modelData.h * perScreen.k)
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
              color: root.capsLock ? "#7cf29a" : Qt.rgba(1, 1, 1, 0.18)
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

        // Touchpad outline and its two haptic click buttons, as on the docked touchpad.
        Rectangle {
          visible: root.oskState === 2
          opacity: root.idle ? 0.35 : 1
          x: Math.round(root.padPx.x * perScreen.k)
          y: Math.round(root.padPx.y * perScreen.k)
          width: Math.round(root.padPx.width * perScreen.k)
          height: Math.round(root.padPx.height * perScreen.k) - 2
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
              readonly property int buttons: Math.round(root.padButtonsPx * perScreen.k)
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
