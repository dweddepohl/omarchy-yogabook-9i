.pragma library

// The bottom screen while the physical keyboard is off it, as one choice of four.
var layouts = ["free", "pad", "keyboard", "both"]
var positions = ["top", "bottom"]
var padPositions = ["pad-left", "pad", "pad-right"]   // the touchpad alone: corner, middle, corner

// The choices of the position row for a layout (none: no row).
function positionsFor(layout) {
  return layout === "keyboard" ? positions : layout === "pad" ? padPositions : []
}

// The layout the service's two settings (on/off, mode) add up to.
function layoutOf(wanted, mode) {
  if (!wanted) return "free"
  if (isPad(mode)) return "pad"
  return mode === "touchpad" ? "both" : "keyboard"
}

function isPad(mode) {
  return mode === "pad" || mode === "pad-left" || mode === "pad-right" || /^pad@[01](\.\d+)?,[01](\.\d+)?$/.test(mode)
}

// The service mode for a layout; the keyboard alone and the touchpad alone sit
// where they last sat.
function modeFor(layout, keyboardPosition, padPosition) {
  if (layout === "pad") return isPad(padPosition) ? padPosition : "pad"
  if (layout === "both") return "touchpad"
  return keyboardPosition === "top" ? "top" : "bottom"
}

function cleanMode(text) {
  var m = String(text || "").trim()
  return m === "top" || m === "bottom" || isPad(m) ? m : "touchpad"
}

function cleanLevel(text, fallback) {
  var n = parseInt(String(text || "").trim(), 10)
  return n >= 0 && n <= 3 ? n : fallback
}

// The rows the cursor can stand on, top to bottom.
function rows(hasPosition) {
  return hasPosition ? ["layout", "position", "haptics", "rotation"] : ["layout", "haptics", "rotation"]
}

// One cursor step. Returns the new row and the index within it; a sideways step
// on the haptics row is the slider's, reported as `nudge`.
function moveFocus(row, index, dx, dy, hasPosition, positionCount) {
  var list = rows(hasPosition)
  var at = Math.max(0, list.indexOf(row))
  if (dy !== 0) {
    var next = list[Math.max(0, Math.min(list.length - 1, at + dy))]
    if (next === row) return { row: row, index: index, nudge: 0 }
    return { row: next, index: -1, nudge: 0 }   // -1: land on the row's current choice
  }
  var count = row === "layout" ? layouts.length : row === "position" ? positionCount : 0
  if (row === "haptics") return { row: row, index: index, nudge: dx }
  if (count === 0) return { row: row, index: index, nudge: 0 }
  return { row: row, index: Math.max(0, Math.min(count - 1, index + dx)), nudge: 0 }
}
