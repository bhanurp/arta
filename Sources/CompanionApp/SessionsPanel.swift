import AppKit
import CompanionCore

private final class SessionStackWindow: NSPanel {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }
  /// Hides the selected surface when Escape reaches the window.
  override func cancelOperation(_ sender: Any?) { orderOut(sender) }
  /// Supports close actions without destroying the reusable borderless panel.
  override func performClose(_ sender: Any?) { orderOut(sender) }
}

private final class SessionStackHeader: NSView {
  override var mouseDownCanMoveWindow: Bool { true }
  /// Starts native dragging from the header without moving the pet.
  override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
}

private final class SessionListTable: NSTableView {
  var openSelection: (() -> Void)?
  /// Opens the selected session on Return and hides the stack on Escape.
  override func keyDown(with event: NSEvent) {
    if [36, 76].contains(event.keyCode) {
      openSelection?()
    } else if event.keyCode == 53 {
      window?.orderOut(nil)
    } else {
      super.keyDown(with: event)
    }
  }
}

/// Native button semantics and one compact, static drawing for each session.
private final class SessionCardButton: NSButton {
  override var isFlipped: Bool { false }
  var row: SessionCardSnapshot? { didSet { needsDisplay = true } }
  var open: ((String) -> Void)?
  /// Creates a reusable native session button with a static selection outline.
  override init(frame: NSRect) {
    super.init(frame: frame)
    isBordered = false
    title = ""
    target = self
    action = #selector(activate)
    setButtonType(.momentaryChange)
    wantsLayer = true
    layer?.cornerRadius = 14
  }
  /// Cards are constructed in code rather than decoded from an archive.
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
  /// Dispatches the row identity associated with this reused button.
  @objc private func activate() { if let row { open?(row.id) } }

  /// Draws bounded title, activity and status lines in a compact static card.
  override func draw(_ dirtyRect: NSRect) {
    guard let row else { return }
    let surface = NSBezierPath(roundedRect: bounds, xRadius: 14, yRadius: 14)
    let attention = row.state == .needsInput || row.state == .failed
    let background =
      attention
      ? NSColor(calibratedRed: 0.20, green: 0.17, blue: 0.13, alpha: 1)
      : NSColor(calibratedWhite: isHighlighted ? 0.22 : 0.145, alpha: 1)
    background.setFill()
    surface.fill()
    let ink = NSColor(calibratedWhite: 0.95, alpha: 1)
    let secondary = NSColor(calibratedWhite: 0.75, alpha: 1)
    let accent = attention ? NSColor.systemOrange : NSColor(calibratedWhite: 0.72, alpha: 1)
    let symbol: String
    switch row.state {
    case .needsInput: symbol = "questionmark.circle"
    case .failed: symbol = "exclamationmark.circle"
    case .working: symbol = "terminal"
    case .finished: symbol = "circle"
    default: symbol = "minus.circle"
    }
    let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
    image?.withSymbolConfiguration(
      NSImage.SymbolConfiguration(pointSize: 14, weight: .regular).applying(
        .init(paletteColors: [accent]))
    )?.draw(
      in: NSRect(x: 10, y: bounds.height - 23, width: 16, height: 16),
      from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false,
      hints: nil)
    // Use attributed text instead of live animation layers or editable text views.
    /// Draws a single truncated line using the card's unflipped coordinates.
    func text(_ value: String, y: CGFloat, size: CGFloat, weight: NSFont.Weight, color: NSColor) {
      let paragraph = NSMutableParagraphStyle()
      paragraph.lineBreakMode = .byTruncatingTail
      (value as NSString).draw(
        in: NSRect(x: 36, y: y, width: max(0, bounds.width - 56), height: size + 5),
        withAttributes: [
          .font: NSFont.systemFont(ofSize: size, weight: weight),
          .foregroundColor: color, .paragraphStyle: paragraph,
        ])
    }
    text(row.title, y: bounds.height - 24, size: 14, weight: .semibold, color: ink)
    text(row.activity, y: bounds.height - 42, size: 12, weight: .regular, color: secondary)
    text(row.detail, y: 5, size: 10, weight: .medium, color: attention ? accent : secondary)
    let arrow = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)
    arrow?.withSymbolConfiguration(.init(paletteColors: [secondary]))?.draw(
      in: NSRect(x: bounds.width - 16, y: 27, width: 7, height: 10))
  }
}

/// One transparent movable window; card views are reused and the store is never polled here.
final class SessionsPanel: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate {
  let window: NSPanel
  let table: NSTableView = SessionListTable()
  private(set) var rows: [SessionCardSnapshot] = []
  var onOpen: ((String) -> Void)?
  var onSettings: (() -> Void)?
  var onGit: (() -> Void)?
  var onNewChat: (() -> Void)?
  private let defaults: UserDefaults
  private let scroll = NSScrollView()
  private let heading = NSTextField(labelWithString: "Arta / Sessions")
  private let summary = NSTextField(labelWithString: "")
  private let empty = NSTextField(
    wrappingLabelWithString:
      "No current sessions.\nEnable an integration in Settings to get started.")
  private let footer = NSTextField(labelWithString: "")
  private var changingFrame = false
  private var restoring = true
  private var userSized = false
  private var feedback: String?

  /// Restores independent geometry and builds the transparent floating stack.
  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    userSized = defaults.bool(forKey: "sessionsPanelUserSized")
    window = SessionStackWindow(
      contentRect: NSRect(x: 0, y: 0, width: 450, height: 200),
      styleMask: [.borderless, .nonactivatingPanel, .closable, .resizable],
      backing: .buffered, defer: false)
    super.init()
    window.title = "Arta floating sessions"
    window.appearance = NSAppearance(named: .darkAqua)
    window.backgroundColor = .clear
    window.isOpaque = false
    window.hasShadow = false
    window.hidesOnDeactivate = false
    window.isReleasedWhenClosed = false
    window.level = .floating
    window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    window.minSize = NSSize(width: 280, height: 150)
    window.maxSize = NSSize(width: 680, height: 1600)
    window.delegate = self
    if CommandLine.arguments.contains("--verify-presentation") { window.alphaValue = 0 }
    let content = NSView(frame: window.contentLayoutRect)
    window.contentView = content
    let header = SessionStackHeader(frame: NSRect(x: 0, y: 154, width: 450, height: 46))
    header.wantsLayer = true
    header.layer?.backgroundColor = NSColor(calibratedWhite: 0.145, alpha: 1).cgColor
    header.layer?.cornerRadius = 12
    header.autoresizingMask = [.width, .minYMargin]
    content.addSubview(header)
    heading.frame = NSRect(x: 4, y: 24, width: 326, height: 19)
    heading.font = .systemFont(ofSize: 13, weight: .semibold)
    heading.autoresizingMask = [.width]
    heading.lineBreakMode = .byTruncatingTail
    summary.frame = NSRect(x: 4, y: 5, width: 326, height: 16)
    summary.autoresizingMask = [.width]
    summary.lineBreakMode = .byTruncatingTail
    summary.font = .systemFont(ofSize: 11)
    summary.textColor = .secondaryLabelColor
    header.addSubview(heading)
    header.addSubview(summary)
    for (offset, symbol, label, selector) in [
      (0, "xmark", "Hide sessions", #selector(hide)),
      (1, "gearshape", "Sessions & settings", #selector(settings)),
      (2, "arrow.triangle.branch", "Git commits", #selector(git)),
      (3, "square.and.pencil", "New agent session", #selector(newChat)),
    ] {
      let button = NSButton(
        image: NSImage(systemSymbolName: symbol, accessibilityDescription: label)!, target: self,
        action: selector)
      button.frame = NSRect(x: 422 - CGFloat(offset) * 26, y: 14, width: 24, height: 26)
      button.autoresizingMask = [.minXMargin]
      button.isBordered = false
      button.toolTip = label
      button.setAccessibilityLabel(label)
      header.addSubview(button)
    }
    scroll.frame = NSRect(x: 0, y: 22, width: 450, height: 130)
    scroll.autoresizingMask = [.width, .height]
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = true
    scroll.scrollerStyle = .overlay
    scroll.borderType = .noBorder
    table.backgroundColor = .clear
    table.headerView = nil
    table.rowHeight = 64
    table.intercellSpacing = NSSize(width: 0, height: 6)
    table.selectionHighlightStyle = .none
    table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
    let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("session"))
    column.width = 450
    column.resizingMask = .autoresizingMask
    table.addTableColumn(column)
    table.dataSource = self
    table.delegate = self
    table.target = self
    table.doubleAction = #selector(openSelected)
    (table as? SessionListTable)?.openSelection = { [weak self] in self?.openSelected() }
    scroll.documentView = table
    content.addSubview(scroll)
    empty.frame = NSRect(x: 16, y: 60, width: 400, height: 70)
    empty.autoresizingMask = [.width, .minYMargin]
    empty.font = .systemFont(ofSize: 13)
    empty.textColor = .secondaryLabelColor
    content.addSubview(empty)
    footer.frame = NSRect(x: 4, y: 1, width: 440, height: 18)
    footer.autoresizingMask = [.width]
    footer.font = .systemFont(ofSize: 10)
    footer.textColor = .secondaryLabelColor
    footer.drawsBackground = true
    footer.backgroundColor = NSColor(calibratedWhite: 0.145, alpha: 1)
    content.addSubview(footer)
    let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
    if let frame = defaults.string(forKey: "sessionsPanelFrame") {
      window.setFrame(NSRectFromString(frame), display: false)
    } else {
      window.setFrameOrigin(NSPoint(x: screen.maxX - 470, y: screen.minY + 60))
    }
    clamp()
    update([])
    restoring = false
  }

  /// Only changed projections reload the table; unchanged polls preserve selection and scroll.
  func update(_ next: [SessionCardSnapshot]) {
    let changed = next != rows
    let oldCount = rows.count
    let offset = scroll.contentView.bounds.origin
    let selection = rows.indices.contains(table.selectedRow) ? rows[table.selectedRow].id : nil
    rows = next
    summary.stringValue =
      "\(rows.filter { $0.state == .working }.count) working · \(rows.filter { $0.state == .needsInput }.count) need input"
    footer.stringValue = feedback ?? "\(rows.count) current sessions · Input requests stay visible"
    empty.isHidden = !rows.isEmpty
    scroll.isHidden = rows.isEmpty
    if changed {
      table.reloadData()
      if let selection, let index = rows.firstIndex(where: { $0.id == selection }) {
        table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
      }
      scroll.contentView.scroll(to: offset)
      scroll.reflectScrolledClipView(scroll.contentView)
    }
    if oldCount != rows.count { fitHeight() }
  }

  /// Supplies the current projection size to the native table.
  func numberOfRows(in tableView: NSTableView) -> Int { rows.count }
  /// Reuses a card button and updates its content, identity and accessibility.
  func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView?
  {
    guard rows.indices.contains(row) else { return nil }
    let identifier = NSUserInterfaceItemIdentifier("sessionCard")
    let button =
      tableView.makeView(withIdentifier: identifier, owner: self) as? SessionCardButton
      ?? SessionCardButton(frame: NSRect(x: 0, y: 0, width: tableView.bounds.width, height: 64))
    button.identifier = identifier
    button.row = rows[row]
    button.layer?.borderWidth = tableView.selectedRow == row ? 1.5 : 0
    button.layer?.borderColor = NSColor.controlAccentColor.cgColor
    button.open = { [weak self] in self?.onOpen?($0) }
    button.toolTip = rows[row].fullTitle + "\n" + rows[row].fullActivity + "\n" + rows[row].detail
    button.setAccessibilityLabel(
      rows[row].fullTitle + ". " + rows[row].fullActivity + ". " + rows[row].detail)
    return button
  }

  /// Moves the static outline to the keyboard-selected realized row.
  func tableViewSelectionDidChange(_ notification: Notification) {
    for index in rows.indices {
      table.view(atColumn: 0, row: index, makeIfNecessary: false)?.layer?.borderWidth =
        index == table.selectedRow ? 1.5 : 0
    }
  }

  /// Shows or hides the stack without activating another app or changing mode.
  func setVisible(_ visible: Bool) {
    if visible {
      clamp()
      window.orderFrontRegardless()
    } else {
      window.orderOut(nil)
    }
  }
  /// Retains navigation feedback in the footer and its full-text tooltip.
  func showFeedback(_ message: String) {
    feedback = message
    footer.stringValue = message
    footer.toolTip = message
  }
  /// Keep the independent stack on a connected screen after display/geometry changes.
  func clamp() {
    let screen =
      NSScreen.screens.first { $0.visibleFrame.intersects(window.frame) }?.visibleFrame
      ?? NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
    var frame = window.frame
    frame.size.width = min(max(280, frame.width), min(680, screen.width))
    frame.size.height = min(max(150, frame.height), screen.height)
    frame.origin.x = min(max(screen.minX, frame.minX), screen.maxX - frame.width)
    frame.origin.y = min(max(screen.minY, frame.minY), screen.maxY - frame.height)
    changingFrame = true
    window.setFrame(frame, display: true)
    changingFrame = false
  }
  /// Fits automatic-height stacks while respecting explicitly resized geometry.
  private func fitHeight() {
    guard !userSized else {
      clamp()
      return
    }
    let screen = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? .zero
    let height = max(150, min(CGFloat(rows.count) * 70 + 68, max(150, screen.height - 100)))
    var frame = window.frame
    frame.origin.y += frame.height - height
    frame.size.height = height
    changingFrame = true
    window.setFrame(frame, display: true)
    changingFrame = false
    clamp()
  }
  /// Saves user-originated movement independently from pet geometry.
  func windowDidMove(_ notification: Notification) { saveFrame() }
  /// Marks explicit sizing so later session-count changes preserve it.
  func windowDidResize(_ notification: Notification) {
    if !changingFrame && !restoring {
      userSized = true
      defaults.set(true, forKey: "sessionsPanelUserSized")
    }
    saveFrame()
  }
  /// Persists geometry only outside restoration and automatic layout.
  private func saveFrame() {
    if !changingFrame && !restoring {
      defaults.set(NSStringFromRect(window.frame), forKey: "sessionsPanelFrame")
    }
  }
  /// Keeps the reusable window alive when a native close is requested.
  func windowShouldClose(_ sender: NSWindow) -> Bool {
    sender.orderOut(nil)
    return false
  }
  /// Hides the current stack until the user explicitly reopens it.
  @objc private func hide() { window.orderOut(nil) }
  /// Opens the app-owned tracking and presentation settings.
  @objc private func settings() { onSettings?() }
  /// Opens the app-owned commit-history window.
  @objc private func git() { onGit?() }
  /// Dispatches the existing new-session flow.
  @objc private func newChat() { onNewChat?() }
  /// Opens the current table selection using its original internal identity.
  @objc private func openSelected() {
    if rows.indices.contains(table.selectedRow) { onOpen?(rows[table.selectedRow].id) }
  }
}
