import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Zones bar widget.
//
// The bar shows a grid icon; hover for the active layout. Click for a panel
// with a preview of every layout in ~/.config/hypr/zones.conf, each zone
// numbered in the order windows fill it. Click a preview (or press its number,
// or move with the arrows and press Enter) to use it on the workspace this
// bar's screen shows: each workspace keeps its own layout, and Hyprland's
// zones.lua re-tiles it at once. Workspaces with no choice use the default. Right-click, or `e` in
// the panel, opens zones.conf in the editor.
BarWidget {
  id: root
  moduleName: "kchase.zones"

  // ---- Panel lifecycle (shape the bar's summon/popout routing expects) ----
  property bool opened: false
  property bool popoutSwitchClosing: false
  function open() {
    opened = true
    cursor = Math.max(0, activeIndex)
    refresh()
  }
  function close() { opened = false }
  function toggle() { opened ? close() : open() }
  function closeForPopoutSwitch() {
    popoutSwitchClosing = true
    close()
    Qt.callLater(function() { popoutSwitchClosing = false })
  }
  function switchPanel(direction) {
    return bar && typeof bar.switchPanelFrom === "function" ? bar.switchPanelFrom(root, direction) : false
  }

  // ---- State ----
  property var layouts: []         // [{ id, name, zones: [{x,y,w,h}] }]
  property string defaultId: ""     // zones-active: for workspaces with no choice
  property var perWorkspace: ({})   // workspace id -> layout id

  // The workspace shown on this bar's screen.
  readonly property var hyprMonitor: {
    var window = root.QsWindow.window
    var screen = window ? window.screen : null
    return screen ? Hyprland.monitorFor(screen) : Hyprland.focusedMonitor
  }
  readonly property int workspaceId: hyprMonitor && hyprMonitor.activeWorkspace ? hyprMonitor.activeWorkspace.id : -1
  readonly property string workspaceLabel: workspaceId > 0 ? String((workspaceId - 1) % 10 + 1) : String(workspaceId)
  readonly property bool onZonedScreen: hyprMonitor !== null && monitors.split(",").indexOf(hyprMonitor.name) >= 0
  readonly property bool hasWorkspaceChoice: perWorkspace[workspaceId] !== undefined
    && (perWorkspace[workspaceId] === "auto" || layoutIndex(perWorkspace[workspaceId]) >= 0)
  readonly property string active: hasWorkspaceChoice
    ? perWorkspace[workspaceId] : (onZonedScreen ? defaultId : "auto")
  property string monitors: ""     // qualifying screens, comma separated
  property string error: ""
  property int cursor: 0

  function layoutIndex(id) {
    for (var i = 0; i < layouts.length; i++) if (layouts[i].id === id) return i
    return -1
  }
  readonly property int activeIndex: layoutIndex(active)
  readonly property string activeName: active === "auto" ? "Auto" : (activeIndex >= 0 ? layouts[activeIndex].name : active)

  function scriptPath(name) {
    return decodeURIComponent(String(Qt.resolvedUrl("scripts/" + name)).replace(/^file:\/\//, ""))
  }
  function confPath() { return Quickshell.env("HOME") + "/.config/hypr/zones.conf" }

  function refresh() { if (!stateProc.running) stateProc.running = true }

  // Same format zones.lua reads: id | name | x,y,w,h x,y,w,h ...
  function parse(text) {
    var section = "", act = "", mons = "", list = [], seen = {}, per = {}
    var lines = text.split("\n")
    for (var i = 0; i < lines.length; i++) {
      var line = lines[i]
      if (line.charAt(0) === "@") { section = line.slice(1).trim(); continue }
      if (section === "active") { if (line.trim() !== "") act = line.trim(); continue }
      if (section === "monitors") { if (line.trim() !== "") mons = line.trim(); continue }
      if (section === "workspaces") {
        var wm = line.trim().match(/^(-?\d+)\s+([A-Za-z0-9_-]+)$/)
        if (wm) per[Number(wm[1])] = wm[2]
        continue
      }
      if (section !== "layouts" || /^\s*#/.test(line) || !/\S/.test(line)) continue
      var parts = line.split("|")
      if (parts.length < 3) continue
      var id = parts[0].trim()
      if (!/^[A-Za-z0-9_-]+$/.test(id) || seen[id]) continue
      var zones = []
      var re = /([\d.]+),([\d.]+),([\d.]+),([\d.]+)/g, m
      var spec = parts.slice(2).join("|")
      while ((m = re.exec(spec)) !== null) {
        var z = { x: Number(m[1]), y: Number(m[2]), w: Number(m[3]), h: Number(m[4]) }
        if (z.w > 0 && z.h > 0 && z.x + z.w <= 1.001 && z.y + z.h <= 1.001) zones.push(z)
      }
      if (zones.length === 0) continue
      seen[id] = true
      list.push({ id: id, name: parts[1].trim(), zones: zones })
    }
    layouts = list
    monitors = mons
    perWorkspace = per
    defaultId = act !== "" && seen[act] ? act : (seen["quad-columns"] ? "quad-columns" : (list.length ? list[0].id : ""))
    error = list.length === 0 ? "No layouts in ~/.config/hypr/zones.conf" : ""
    if (cursor >= list.length) cursor = Math.max(0, list.length - 1)
  }

  function select(i) {
    if (i < 0 || i >= layouts.length) return
    var id = layouts[i].id
    if (!/^[A-Za-z0-9_-]+$/.test(id)) return
    var ws = root.workspaceId
    if (!Number.isInteger(ws)) return
    cursor = i
    var next = Object.assign({}, perWorkspace)
    next[ws] = id        // shown at once; the state read below confirms it
    perWorkspace = next
    selectProc.command = ["hyprctl", "eval", "zones_select(\"" + id + "\", " + ws + ")"]
    selectProc.running = true
  }

  function selectAuto() {
    var ws = root.workspaceId
    if (!Number.isInteger(ws)) return
    var next = Object.assign({}, perWorkspace)
    next[ws] = "auto"    // shown at once; the state read below confirms it
    perWorkspace = next
    selectProc.command = ["hyprctl", "eval", "zones_select(\"auto\", " + ws + ")"]
    selectProc.running = true
  }

  function editLayouts() {
    close()
    if (root.bar) root.bar.run("omarchy-launch-editor " + confPath())
  }

  Process {
    id: stateProc
    command: ["bash", root.scriptPath("state.sh")]
    running: true
    stdout: StdioCollector { onStreamFinished: root.parse(text) }
  }

  Process {
    id: selectProc
    onExited: root.refresh()
  }

  // Pick up a choice made elsewhere (hyprctl eval) now and then.
  Timer {
    interval: 30000
    running: true
    repeat: true
    onTriggered: root.refresh()
  }

  // ---- Bar ----
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰕰"
    fontSize: Style.font.body
    tooltipText: root.opened ? "" : "Zones, workspace " + root.workspaceLabel + ": " + root.activeName
      + (!root.onZonedScreen && !root.hasWorkspaceChoice ? "  (default auto split)" : "")
    onPressed: function(b) {
      if (b === Qt.RightButton) root.editLayouts()
      else root.toggle()
    }
  }

  // ---- Panel ----
  readonly property color fg: root.bar ? root.bar.foreground : Commons.Color.foreground
  readonly property color dim: Qt.darker(fg, 1.4)
  readonly property color accent: Commons.Color.accent
  readonly property string family: root.bar ? root.bar.fontFamily : Style.font.family

  readonly property int columns: 2
  readonly property real gap: Style.space(12)
  property real thumbW: Style.space(200)
  readonly property real thumbH: thumbW * 9 / 16

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    centerOnBar: false
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(200) * root.columns + root.gap * (root.columns - 1))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
      anchors.fill: parent
      implicitHeight: body.implicitHeight
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onMoveRequested: function(dx, dy) {
        var n = root.layouts.length
        if (n === 0) return
        root.cursor = Math.max(0, Math.min(n - 1, root.cursor + dx + dy * root.columns))
      }
      onActivateRequested: function(modifiers) { root.select(root.cursor) }
      onReturnRequested: root.select(root.cursor)
      onTextKey: function(t) {
        if (t === "e") root.editLayouts()
        else if (t === "0" || t === "a") root.selectAuto()
        else if (/^[1-9]$/.test(t)) root.select(Number(t) - 1)
      }

      Column {
        id: body
        width: parent.width
        spacing: Style.space(12)
        onWidthChanged: root.thumbW = Math.floor((width - root.gap * (root.columns - 1)) / root.columns)

        Item {
          width: parent.width
          height: titleLabel.implicitHeight
          Text {
            id: titleLabel
            text: "Zones"
            textFormat: Text.PlainText
            color: root.fg
            font.family: root.family
            font.pixelSize: Style.font.title
            font.bold: true
          }
          Text {
            anchors.right: parent.right
            anchors.baseline: titleLabel.baseline
            text: "workspace " + root.workspaceLabel
              + (!root.onZonedScreen && !root.hasWorkspaceChoice ? "  ·  auto split (default)" : "")
            textFormat: Text.PlainText
            color: root.dim
            font.family: root.family
            font.pixelSize: Style.font.bodySmall
          }
        }

        Text {
          visible: root.error !== ""
          width: parent.width
          wrapMode: Text.Wrap
          text: root.error
          textFormat: Text.PlainText
          color: Commons.Color.urgent
          font.family: root.family
          font.pixelSize: Style.font.body
        }

        Flow {
          width: parent.width
          spacing: root.gap

          Repeater {
            model: root.layouts

            Item {
              id: card
              required property var modelData
              required property int index
              readonly property bool isActive: modelData.id === root.active
              readonly property bool isCursor: index === root.cursor
              width: root.thumbW
              height: root.thumbH + nameText.implicitHeight + Style.space(6)

              Rectangle {
                id: screen
                width: root.thumbW
                height: root.thumbH
                radius: Style.space(4)
                color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, cardMouse.containsMouse ? 0.10 : 0.05)
                border.width: card.isActive || card.isCursor ? 2 : 1
                border.color: card.isActive ? root.accent
                  : card.isCursor ? Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.6)
                  : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.15)

                Repeater {
                  model: card.modelData.zones
                  Rectangle {
                    required property var modelData
                    required property int index
                    readonly property real inset: Style.space(3)
                    x: inset + modelData.x * (screen.width - 2 * inset) + 1.5
                    y: inset + modelData.y * (screen.height - 2 * inset) + 1.5
                    width: modelData.w * (screen.width - 2 * inset) - 3
                    height: modelData.h * (screen.height - 2 * inset) - 3
                    radius: Style.space(2)
                    color: card.isActive ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.30)
                      : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.12)
                    Text {
                      anchors.centerIn: parent
                      text: String(index + 1)
                      textFormat: Text.PlainText
                      color: card.isActive ? root.accent : root.dim
                      font.family: root.family
                      font.pixelSize: Style.font.body
                      font.bold: true
                    }
                  }
                }
              }

              Text {
                id: nameText
                anchors.top: screen.bottom
                anchors.topMargin: Style.space(6)
                width: parent.width
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
                text: (card.index < 9 ? (card.index + 1) + "  " : "") + card.modelData.name
                textFormat: Text.PlainText
                color: card.isActive ? root.accent : root.fg
                font.family: root.family
                font.pixelSize: Style.font.bodySmall
                font.bold: card.isActive
              }

              MouseArea {
                id: cardMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.select(card.index)
              }
            }
          }
        }

        Rectangle {
          width: parent.width
          height: autoLabel.implicitHeight + Style.space(12)
          radius: Style.space(4)
          color: root.active === "auto"
            ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.22)
            : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, autoMouse.containsMouse ? 0.10 : 0.05)
          border.width: root.active === "auto" ? 2 : 1
          border.color: root.active === "auto"
            ? root.accent
            : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.15)

          Text {
            id: autoLabel
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: Style.space(10)
            text: root.onZonedScreen ? "0  Auto split (Hyprland's normal tiling)" : "0  Auto split (default)"
            textFormat: Text.PlainText
            color: root.active === "auto" ? root.accent : root.fg
            font.family: root.family
            font.pixelSize: Style.font.bodySmall
            font.bold: root.active === "auto"
          }

          MouseArea {
            id: autoMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.selectAuto()
          }
        }

        Text {
          width: parent.width
          wrapMode: Text.Wrap
          text: root.onZonedScreen
            ? "Each workspace keeps its own layout.  Numbers show the order windows fill the zones.  1-9 or Enter picks a layout;  0 or a turns zones off;  e edits the layouts file."
            : "Default is automatic split; picking a layout applies it to this workspace.  0 or a resets to auto;  1-9 or Enter picks a layout;  e edits the layouts file."
          textFormat: Text.PlainText
          color: root.dim
          font.family: root.family
          font.pixelSize: Style.font.caption
        }
      }
    }
  }
}
