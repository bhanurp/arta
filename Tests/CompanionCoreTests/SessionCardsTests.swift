import XCTest

@testable import CompanionCore

final class SessionCardsTests: XCTestCase {
  private func session(_ id: String, _ state: SessionState, _ time: TimeInterval = 0)
    -> SessionSnapshot
  {
    SessionSnapshot(
      id: id, state: state, project: "/tmp/Project", updated: Date(timeIntervalSince1970: time),
      integrationID: "codex", sessionName: "Task " + id)
  }

  func testEnabledCurrentSessionsAreOrderedWithInputFirstAndStableTies() {
    var store = SessionStore()
    for s in [
      session("done", .finished), session("z", .working), session("a", .working),
      session("input", .needsInput), session("gone", .disconnected), session("closed", .closed),
    ] { store.sessions[s.id] = s }
    var disabled = session("disabled", .working)
    disabled.integrationID = "opencode"
    store.sessions[disabled.id] = disabled
    XCTAssertEqual(
      SessionCards.build(store, enabled: ["codex"]).map(\.id), ["input", "a", "z", "done"])
  }

  func testDisconnectedInputSurvivesEvenWhenItsNotificationWasRead() {
    var store = SessionStore()
    var s = session("input", .needsInput)
    s.connectionState = .disconnected
    store.sessions[s.id] = s
    var notice = Notice(
      sessionID: s.id, title: "Task", message: "Choose a branch", needsInput: true)
    notice.read = true
    store.queue.history = [notice]
    let rows = SessionCards.build(store, enabled: ["codex"])
    XCTAssertEqual(rows.count, 1)
    XCTAssertEqual(rows.first?.state, .needsInput)
    XCTAssertTrue(rows.first?.detail.contains("Disconnected") == true)
  }

  func testLegacyWorkingMessageAndCompletedMessageAreNotShownAsCurrentActivity() {
    var store = SessionStore()
    var s = session("a", .working)
    s.message = "Allow a command from the last turn?"
    store.sessions[s.id] = s
    XCTAssertEqual(SessionCards.build(store, enabled: ["codex"]).first?.activity, "Working…")
    store.sessions[s.id]?.state = .finished
    XCTAssertEqual(
      SessionCards.build(store, enabled: ["codex"]).first?.activity,
      "Response finished · Checks not observed")
  }

  func testPendingLifecycleRequestKeepsClosedSessionActionable() {
    var store = SessionStore()
    let s = session("closed", .closed)
    store.sessions[s.id] = s
    var lifecycle = AgentLifecycle(runID: "run")
    lifecycle.requests = ["request": "Choose an option"]
    store.agentLifecycles = [s.id: lifecycle]
    let rows = SessionCards.build(store, enabled: ["codex"])
    XCTAssertEqual(rows.first?.state, .needsInput)
    XCTAssertEqual(rows.first?.activity, "Choose an option")
    XCTAssertEqual(
      store.sessions[s.id]?.state, .closed, "Projection must not change tracking state")
  }

  func testLabelsCollapseWhitespaceAndBoundUnicodeWithoutShowingIDs() {
    var store = SessionStore()
    var s = session("internal-id", .needsInput)
    s.sessionName = String(repeating: "界\n", count: 200)
    s.message = String(repeating: "é\t", count: 300)
    store.sessions[s.id] = s
    let row = SessionCards.build(store, enabled: ["codex"])[0]
    XCTAssertLessThanOrEqual(row.title.count, 100)
    XCTAssertLessThanOrEqual(row.activity.count, 180)
    XCTAssertFalse(row.title.contains("\n"))
    XCTAssertFalse(row.activity.contains("\t"))
    XCTAssertFalse(row.title.contains("internal-id"))
    XCTAssertEqual(
      row.fullTitle, "Project · " + Array(repeating: "界", count: 200).joined(separator: " "))
    XCTAssertEqual(row.fullActivity, Array(repeating: "é", count: 300).joined(separator: " "))
  }

  func testBlankActivityUsesNeutralFallbacks() {
    var store = SessionStore()
    var working = session("work", .working)
    working.activityMessage = " \n\t "
    var input = session("input", .needsInput)
    input.message = " \t "
    store.sessions = [working.id: working, input.id: input]
    XCTAssertEqual(
      SessionCards.build(store, enabled: ["codex"]).map(\.activity),
      ["Your agent needs input", "Working…"])
    var lifecycle = AgentLifecycle(runID: "run")
    lifecycle.requests = ["request": " \n "]
    store.agentLifecycles = [input.id: lifecycle]
    XCTAssertEqual(
      SessionCards.build(store, enabled: ["codex"]).first?.activity, "Your agent needs input")
  }

  func testAttachmentMetadataIsNotUsedAsAHeading() {
    var store = SessionStore()
    var s = session("internal-id", .working)
    s.project = "/tmp/g-p-opaque-project"
    s.sessionName =
      "# Files mentioned by the user: ## codex-clipboard-private.png Image attachment: true"
    store.sessions[s.id] = s
    let row = SessionCards.build(store, enabled: ["codex"])[0]
    XCTAssertEqual(row.title, "Codex")
    XCTAssertFalse(row.title.contains("clipboard"))
  }

  func testModeDefaultsToPetAndPersistsSessions() throws {
    let name = "ArtaSessionsTests-" + UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    XCTAssertEqual(CompanionPresentation.selected(in: defaults), .pet)
    CompanionPresentation.sessions.save(in: defaults)
    XCTAssertEqual(CompanionPresentation.selected(in: defaults), .sessions)
  }

  func testCurrentProgressIsClearedOnAStateChangeAndNewTurn() throws {
    var store = SessionStore()
    var event = AgentEvent(
      integrationID: "codex", sourceInstanceID: "local", sessionID: "a", runID: "run",
      kind: .turnStarted, project: "/tmp/Project")
    event.turnID = "one"
    try AgentReducer.apply(event, to: &store)
    event.kind = .turnProgress
    event.eventID = "progress"
    event.message = "Reading source files"
    event.occurredAt = event.occurredAt.addingTimeInterval(1)
    try AgentReducer.apply(event, to: &store)
    XCTAssertEqual(
      SessionCards.build(store, enabled: ["codex"]).first?.activity, "Reading source files")
    event.kind = .turnCompleted
    event.eventID = "complete"
    event.message = nil
    event.occurredAt = event.occurredAt.addingTimeInterval(1)
    try AgentReducer.apply(event, to: &store)
    XCTAssertEqual(
      SessionCards.build(store, enabled: ["codex"]).first?.activity,
      "Response finished · Checks not observed")
    event.kind = .turnStarted
    event.eventID = "next"
    event.turnID = "two"
    event.occurredAt = event.occurredAt.addingTimeInterval(1)
    try AgentReducer.apply(event, to: &store)
    XCTAssertEqual(SessionCards.build(store, enabled: ["codex"]).first?.activity, "Working…")
  }
}
