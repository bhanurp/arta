import AppKit
import CompanionCore

@main enum CheckSessionsPresentation {
  static func main() {
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.prohibited)
    let name = "ArtaSessionsPresentation-" + UUID().uuidString
    let defaults = UserDefaults(suiteName: name)!
    defer { defaults.removePersistentDomain(forName: name) }
    let panel = SessionsPanel(defaults: defaults)
    defer { panel.setVisible(false); panel.window.close() }
    var store = SessionStore()
    let longRequest = String(repeating: "Permission detail ", count: 40).trimmingCharacters(in: .whitespaces)
    for index in 0..<40 {
      var event = SessionEvent(sessionID: "fixture-\(index)", kind: index == 39 ? .needsInput : .working,
                               project: "/tmp/Fixture", message: "Reading files")
      event.time = Date(timeIntervalSince1970: Double(index))
      if index == 39 { event.message = longRequest }
      store.apply(event)
    }
    let rows = SessionCards.build(store, enabled: ["claude-code"])
    panel.update(rows)
    panel.setVisible(true)
    precondition(panel.window.isVisible && panel.window.alphaValue == 0)
    precondition(panel.rows.count == 40 && panel.rows[0].id == "fixture-39")
    precondition(panel.table.rowHeight <= 66, "Cards must retain compact density")
    if let path = ProcessInfo.processInfo.environment["ARTA_SESSIONS_RENDER_PATH"],
      let content = panel.window.contentView,
      let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds)
    {
      content.cacheDisplay(in: content.bounds, to: bitmap)
      try! bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    }
    let table = panel.table
    let scroll = table.enclosingScrollView!
    scroll.contentView.scroll(to: NSPoint(x: 0, y: 140))
    let offset = scroll.contentView.bounds.origin
    panel.update(rows)
    precondition(panel.table === table && scroll.contentView.bounds.origin == offset,
                 "Unchanged refresh must preserve native views and scrolling")
    var selected: String?
    panel.onOpen = { selected = $0 }
    let first = table.view(atColumn: 0, row: 0, makeIfNecessary: true) as! NSButton
    precondition(first.toolTip?.contains(longRequest) == true, "Tooltip must retain the complete input request")
    precondition(first.accessibilityLabel()?.contains(longRequest) == true, "Accessibility must retain the complete input request")
    first.performClick(nil)
    precondition(selected == "fixture-39", "Card must dispatch the original internal identity")
    selected = nil
    table.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
    let keyboardRow = table.view(atColumn: 0, row: 1, makeIfNecessary: true)!
    precondition((keyboardRow.layer?.borderWidth ?? 0) > 0,
                 "Keyboard-selected session must have a visible static outline")
    let enter = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                windowNumber: panel.window.windowNumber, context: nil,
                                characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
    table.keyDown(with: enter)
    precondition(selected == rows[1].id, "Return must open the keyboard-selected session")
    panel.window.performClose(nil)
    panel.update(rows)
    precondition(!panel.window.isVisible, "An update must not reopen a closed stack")
    panel.setVisible(true)
    precondition(panel.window.isVisible)
    var frame = panel.window.frame
    frame.size = NSSize(width: 280, height: 300)
    panel.window.setFrame(frame, display: false)
    let header = panel.window.contentView!.subviews.first!
    let firstControlX = header.subviews.compactMap { $0 as? NSButton }.map { $0.frame.minX }.min()!
    precondition(header.subviews.compactMap { $0 as? NSTextField }.allSatisfy {
      $0.frame.maxX <= firstControlX - 4
    }, "Header labels must not overlap controls at minimum width")
    panel.update([])
    precondition(panel.rows.isEmpty && panel.window.isVisible, "Empty mode still provides settings")
    precondition(panel.window.frame.height == 300, "Changing session count must preserve user-sized height")
    let restored = SessionsPanel(defaults: defaults)
    restored.update(rows)
    precondition(restored.window.frame.height == 300 && restored.window.frame.width == 280,
                 "User-selected size must survive reopening with sessions")
    restored.window.close()
    panel.window.setFrameOrigin(NSPoint(x: -100000, y: -100000))
    panel.clamp()
    precondition(NSScreen.screens.contains { $0.visibleFrame.intersects(panel.window.frame) })
    print("Compact sessions: ordering, density, navigation, scroll, close/reopen, empty state and clamping passed.")
  }
}
