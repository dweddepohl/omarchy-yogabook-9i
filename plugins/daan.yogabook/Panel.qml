import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// Lenovo Yoga Book 9i: what the bottom screen does while the physical keyboard is
// off it, the touchpad's haptics and the rotation lock.
//  - Bottom screen: /var/lib/yogabook/osk-enabled and osk-mode, set with
//    ~/.local/bin/yogabook-osk; what is up right now is in /run/yogabook/osk.
//    The keys and the touchpad are drawn by the daan.yogabook-blackout service.
//  - Haptics: tap intensity 0-3 in /var/lib/yogabook/haptics-level, set with
//    ~/.local/bin/yogabook-haptics.
//  - Voice: the layout with only two dictation buttons at the foot of the screen
//    (osk-mode "voice"): left starts and stops dictation, right is Enter.
//  - Rotation lock: ~/.local/bin/yogabook-rotate lock on|off; locked while
//    $XDG_STATE_HOME/yogabook/rotation-locked exists (checked while the panel is open).
// Opens from the bar, from `omarchy-shell daan.yogabook toggle` and from the
// settings key of the on-screen keyboard.
Panel {
  id: root
  moduleName: "daan.yogabook"
  ipcTarget: "daan.yogabook"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property string home: Quickshell.env("HOME")
  readonly property string rotationLockFile: (Quickshell.env("XDG_STATE_HOME") || root.home + "/.local/state")
                                             + "/yogabook/rotation-locked"
  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  property bool rotationLocked: false
  property int level: 3
  property bool oskWanted: false
  property string oskMode: "touchpad"   // touchpad | top | bottom | pad[-left|-right] (the user's choice)
  property string kbPos: "bottom"       // where the keyboard alone sits: top | bottom
  property string padPos: "pad-right"   // where the touchpad alone sits: a corner, or where it was dragged
  readonly property string layout: Model.layoutOf(oskWanted, oskMode)
  readonly property var positionChoices: Model.positionsFor(layout)
  readonly property bool hasPosition: positionChoices.length > 0
  readonly property string currentPosition: layout === "pad" ? padPos : kbPos

  // Cursor shared by keyboard and mouse: a row, and a choice within it.
  property bool cursorActive: false
  property string focusRow: "layout"    // layout | position | haptics | rotation
  property int focusIndex: 0
  property real wheelAccumulator: 0

  function osk(args) { return "'" + root.home + "/.local/bin/yogabook-osk' " + args }

  function setLevel(n) {
    n = Math.max(0, Math.min(3, Math.round(n)))
    if (n === root.level) return
    root.level = n   // optimistic; the file watch confirms
    root.bar.run("'" + root.home + "/.local/bin/yogabook-haptics' " + n)
  }

  function setLayout(name) {
    if (name === "free") {
      root.oskWanted = false
      root.bar.run(root.osk("off"))
      return
    }
    var mode = Model.modeFor(name, root.kbPos, root.padPos)
    root.oskMode = mode
    root.oskWanted = true
    root.bar.run(root.osk("mode " + mode) + " && " + root.osk("on"))   // one command: mode before on
  }

  function setPosition(position) {
    if (Model.isPad(position)) root.padPos = position
    else root.kbPos = position
    root.oskMode = position
    root.bar.run(root.osk("mode " + position))
  }

  function setRotationLocked(locked) {
    root.rotationLocked = locked   // optimistic; the next check confirms
    root.bar.run("'" + root.home + "/.local/bin/yogabook-rotate' lock " + (locked ? "on" : "off"))
  }

  function pointAt(row, index) {
    root.cursorActive = true
    root.focusRow = row
    root.focusIndex = index
  }

  function currentIndex(row) {
    if (row === "layout") return Math.max(0, Model.layouts.indexOf(root.layout))
    if (row === "position") return Math.max(0, root.positionChoices.indexOf(root.currentPosition))
    return 0
  }

  function moveCursor(dx, dy) {
    var next = Model.moveFocus(root.focusRow, root.focusIndex, dx, dy, root.hasPosition, root.positionChoices.length)
    if (next.nudge !== 0) { root.setLevel(root.level + next.nudge); return }
    root.focusRow = next.row
    root.focusIndex = next.index < 0 ? root.currentIndex(next.row) : next.index
  }

  function activateCursor() {
    if (root.focusRow === "layout") root.setLayout(Model.layouts[root.focusIndex])
    else if (root.focusRow === "position") root.setPosition(root.positionChoices[root.focusIndex])
    else if (root.focusRow === "rotation") root.setRotationLocked(!root.rotationLocked)
  }

  onOpenedChanged: {
    if (!opened) return
    root.focusRow = "layout"
    root.focusIndex = root.currentIndex("layout")
    root.cursorActive = false
  }
  // The position row comes and goes with the layout; never leave the cursor on it.
  onHasPositionChanged: if (!hasPosition && focusRow === "position") {
    focusRow = "layout"
    focusIndex = currentIndex("layout")
  }

  // The lock is a file that exists or not, so it is checked rather than watched:
  // when the panel opens and every second while it is open (the hotkey may toggle it).
  Process {
    id: rotationCheck
    command: ["test", "-e", root.rotationLockFile]
    onExited: function(exitCode) { root.rotationLocked = exitCode === 0 }
  }

  Timer {
    interval: 1000
    repeat: true
    triggeredOnStart: true
    running: root.opened
    onTriggered: if (!rotationCheck.running) rotationCheck.running = true
  }

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  FileView {
    path: "/var/lib/yogabook/haptics-level"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.level = Model.cleanLevel(text(), root.level)
  }

  FileView {
    path: "/var/lib/yogabook/osk-enabled"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.oskWanted = String(text()).trim() === "1"
    onLoadFailed: root.oskWanted = false
  }

  FileView {
    path: "/var/lib/yogabook/osk-mode"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      root.oskMode = Model.cleanMode(text())
      if (root.oskMode === "top" || root.oskMode === "bottom") root.kbPos = root.oskMode
      if (Model.isPad(root.oskMode)) root.padPos = root.oskMode
    }
    onLoadFailed: root.oskMode = "touchpad"
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.oskWanted ? "󰌌" : "󰌐"
    onPressed: function(b) {
      if (b === Qt.RightButton) root.setLayout(root.oskWanted ? "free" : Model.layoutOf(true, root.oskMode))
      else root.toggle()
    }
    onWheelMoved: function(delta) {
      var wheel = Util.wheelSteps(root.wheelAccumulator, delta)
      root.wheelAccumulator = wheel.remainder
      if (wheel.steps !== 0) root.setLevel(root.level + wheel.steps)
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(380))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
      anchors.fill: parent
      implicitHeight: column.implicitHeight
      onMoveRequested: function(dx, dy) {
        if (!root.cursorActive) { root.cursorActive = true; return }
        root.moveCursor(dx, dy)
      }
      onActivateRequested: if (root.cursorActive) root.activateCursor()
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Column {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: Style.space(14)

        // ---------- Hero: what the bottom screen is doing ----------
        PanelHero {
          width: parent.width
          title: strings.t("title")
          meta: strings.t("meta." + root.layout).toUpperCase()
          foreground: root.foreground
          fontFamily: root.fontFamily
          iconComponent: Component {
            Text {
              textFormat: Text.PlainText
              text: root.oskWanted ? "󰌌" : "󰌐"
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.display
            }
          }
        }

        // ---------- Bottom screen: one layout of four ----------
        PanelSeparator { foreground: root.foreground }

        Column {
          width: parent.width
          spacing: Style.space(10)

          PanelSectionHeader {
            text: strings.t("screen")
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          Row {
            id: layoutRow
            width: parent.width
            spacing: Style.space(6)
            readonly property real cellWidth: (width - spacing * (Model.layouts.length - 1)) / Model.layouts.length

            Repeater {
              model: Model.layouts
              LayoutTile {
                required property string modelData
                required property int index
                width: layoutRow.cellWidth
                name: modelData
                current: root.layout === modelData
                hasCursor: root.cursorActive && root.focusRow === "layout" && root.focusIndex === index
                onClicked: root.setLayout(modelData)
                onPointed: root.pointAt("layout", index)
              }
            }
          }

          // Top or bottom for the keyboard alone. Slides open instead of snapping.
          Item {
            width: parent.width
            clip: height < positionRow.implicitHeight
            visible: height > 0
            height: root.hasPosition ? positionRow.implicitHeight : 0
            opacity: root.hasPosition ? 1 : 0

            Behavior on height {
              NumberAnimation { duration: Style.duration(140); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
            }
            Behavior on opacity {
              NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic }
            }

            Row {
              id: positionRow
              width: parent.width
              spacing: Style.space(6)
              readonly property int count: Math.max(1, root.positionChoices.length)
              readonly property real cellWidth: (width - spacing * (count - 1)) / count

              Repeater {
                model: root.positionChoices
                Button {
                  required property string modelData
                  required property int index
                  width: positionRow.cellWidth
                  text: strings.t("position." + modelData)
                  fontSize: Style.font.caption
                  foreground: root.foreground
                  fontFamily: root.fontFamily
                  horizontalPadding: Style.spacing.sm
                  verticalPadding: Style.spacing.controlPaddingY
                  bordered: true
                  active: root.currentPosition === modelData
                  hasCursor: root.cursorActive && root.focusRow === "position" && root.focusIndex === index
                  onClicked: root.setPosition(modelData)
                  onHovered: function(h) { if (h) root.pointAt("position", index) }
                }
              }
            }
          }
        }

        // ---------- Touchpad haptics: off to strong ----------
        PanelSeparator { foreground: root.foreground }

        Column {
          width: parent.width
          spacing: Style.space(6)

          Item {
            width: parent.width
            implicitHeight: Math.max(hapticsHeader.implicitHeight, hapticsValue.implicitHeight)

            PanelSectionHeader {
              id: hapticsHeader
              text: strings.t("haptics")
              foreground: root.foreground
              fontFamily: root.fontFamily
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
            }

            Text {
              id: hapticsValue
              textFormat: Text.PlainText
              text: strings.t("level." + (hapticsSlider.dragging ? Math.round(hapticsSlider.liveValue) : root.level))
              color: Qt.darker(root.foreground, 1.4)
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
              anchors.right: parent.right
              anchors.rightMargin: Style.space(6)
              anchors.verticalCenter: parent.verticalCenter
            }
          }

          CursorSurface {
            width: parent.width
            height: hapticsSlider.implicitHeight + Style.spacing.controlGap
            hasCursor: root.cursorActive && root.focusRow === "haptics"
            foreground: root.foreground
            outline: true

            PanelSlider {
              id: hapticsSlider
              bar: root.bar
              anchors.fill: parent
              anchors.leftMargin: Style.space(6)
              anchors.rightMargin: Style.space(6)
              minimum: 0
              maximum: 3
              step: 1
              integer: true
              tickCount: 4
              value: root.level
              onReleased: function(v) { root.setLevel(v) }
            }

            HoverHandler {
              onHoveredChanged: if (hovered) root.pointAt("haptics", 0)
            }
          }
        }

        // ---------- Rotation ----------
        PanelSeparator { foreground: root.foreground }

        Column {
          width: parent.width
          spacing: Style.space(10)

          PanelSectionHeader {
            text: strings.t("rotation")
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          Item {
            width: parent.width
            implicitHeight: rotationLabel.implicitHeight

            Text {
              id: rotationLabel
              textFormat: Text.PlainText
              text: strings.t("rotation.lock")
              color: root.foreground
              opacity: 0.6
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              elide: Text.ElideRight
              anchors.left: parent.left
              anchors.right: rotationSwitch.left
              anchors.rightMargin: Style.space(8)
            }

            ToggleSwitch {
              id: rotationSwitch
              checked: root.rotationLocked
              trackHeight: Math.round(rotationLabel.font.pixelSize * 1.2)
              cursorPad: Style.space(3)
              hasCursor: root.cursorActive && root.focusRow === "rotation"
              foreground: root.foreground
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              onHovered: function(h) { if (h) root.pointAt("rotation", 0) }
              onToggled: root.setRotationLocked(!root.rotationLocked)
            }
          }
        }
      }
    }
  }

  // One bottom-screen layout: a small drawing of the screen and its name.
  component LayoutTile: CursorSurface {
    id: tile
    property string name: ""
    signal clicked()
    signal pointed()
    readonly property bool hasKeys: name === "keyboard" || name === "both"
    readonly property bool hasPad: name === "pad" || name === "both"
    readonly property real inset: Style.space(8)
    foreground: root.foreground
    bordered: true
    implicitHeight: tileColumn.implicitHeight + 2 * inset

    Column {
      id: tileColumn
      x: tile.inset
      y: tile.inset
      width: tile.width - 2 * tile.inset
      spacing: Style.space(6)

      Item {
        id: mini
        width: parent.width
        height: Math.round(width * 0.625)   // the panel is 16:10

        Rectangle {     // the screen
          anchors.fill: parent
          color: "transparent"
          border.width: 1
          border.color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.35)
        }
        Rectangle {     // the keys
          visible: tile.hasKeys
          x: 3
          width: mini.width - 6
          height: Math.round((mini.height - 6) * 0.58)
          y: tile.name === "keyboard" && root.kbPos === "bottom" ? mini.height - 3 - height : 3
          color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.5)
        }
        Row {           // the two voice buttons
          visible: tile.name === "voice"
          spacing: 2
          x: Math.round((mini.width - width) / 2)
          y: mini.height - 3 - height
          Repeater {
            model: 2
            Rectangle {
              width: Math.round(mini.width * 0.13)
              height: Math.round((mini.height - 6) * 0.14)
              radius: 2
              color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.8)
            }
          }
        }
        Rectangle {     // the touchpad
          visible: tile.hasPad
          width: Math.round(mini.width * 0.38)
          height: Math.round((mini.height - 6) * 0.34)
          // under the keyboard in the middle; alone it floats, in a corner at first
          x: tile.name === "pad" ? mini.width - 3 - width : Math.round((mini.width - width) / 2)
          y: mini.height - 3 - height
          color: "transparent"
          border.width: 1
          border.color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.8)
        }
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: strings.t("layout." + tile.name)
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
      }
    }

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onContainsMouseChanged: if (containsMouse) tile.pointed()
      onClicked: tile.clicked()
    }
  }
}
