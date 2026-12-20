import Foundation

/// Desktop presentation is independent of the selected companion artwork.
public enum CompanionPresentation: String, CaseIterable {
  case pet, sessions
  public static let preferenceKey = "companionPresentation"
  public var title: String { self == .pet ? "Pet" : "Floating sessions" }
  /// Reads the saved mode, defaulting older or invalid preferences to Pet.
  public static func selected(in defaults: UserDefaults = .standard) -> Self {
    Self(rawValue: defaults.string(forKey: preferenceKey) ?? "") ?? .pet
  }
  /// Persists presentation without changing companion artwork preferences.
  public func save(in defaults: UserDefaults = .standard) {
    defaults.set(rawValue, forKey: Self.preferenceKey)
  }
}

/// A bounded, presentation-only projection; identity is never used as display text.
public struct SessionCardSnapshot: Equatable, Identifiable {
  public var id: String
  public var title: String
  public var activity: String
  public var fullTitle: String
  public var fullActivity: String
  public var detail: String
  public var state: SessionState
}

public enum SessionCards {
  /// Sorts actionable sessions first without mutating tracking or notification state.
  public static func build(_ store: SessionStore, enabled: Set<String>) -> [SessionCardSnapshot] {
    let current = store.sessions.values.filter { session in
      guard enabled.contains(session.integrationID ?? "claude-code") else { return false }
      if session.state == .needsInput
        || !(store.agentLifecycles?[session.id]?.requests.isEmpty ?? true)
      {
        return true
      }
      return ![.closed, .disconnected].contains(session.state)
        && session.connectionState != .disconnected
    }
    /// Unresolved lifecycle requests override a retained terminal state.
    func state(_ session: SessionSnapshot) -> SessionState {
      (store.agentLifecycles?[session.id]?.requests.isEmpty == false) ? .needsInput : session.state
    }
    /// Input takes precedence over work and other current sessions.
    func rank(_ state: SessionState) -> Int {
      state == .needsInput ? 0 : state == .working ? 1 : 2
    }
    return current.sorted {
      let left = rank(state($0))
      let right = rank(state($1))
      if left != right { return left < right }
      if $0.updated != $1.updated { return $0.updated > $1.updated }
      return $0.id < $1.id
    }.map { session in
      let effectiveState = state(session)
      let integration = session.integrationID ?? "claude-code"
      let agent = IntegrationRegistry.bundled.manifest(for: integration)?.name ?? "Agent"
      var label = session.title
      let project = URL(fileURLWithPath: session.project).lastPathComponent
      let rawName = session.sessionName ?? ""
      let isAttachmentMetadata =
        rawName.contains("# Files mentioned by the user:")
        || rawName.contains("Image attachment: true")
      if isAttachmentMetadata {
        label = project.isEmpty || project.hasPrefix("g-p-") ? agent : project
      }
      if project.hasPrefix("g-p-") {
        let name = isAttachmentMetadata ? "" : normalized(rawName)
        label = name.isEmpty ? agent : agent + " · " + name
      }
      let turn = store.agentLifecycles?[session.id]?.currentTurnID
      var activity: String
      switch effectiveState {
      case .needsInput:
        let request =
          store.agentLifecycles?[session.id]?.requests.sorted { $0.key < $1.key }.first?.value
        activity = nonempty(request) ?? nonempty(session.message) ?? "Your agent needs input"
      case .working:
        if let turn,
          let check = store.background?.checks.filter({
            $0.sessionID == session.id && $0.turnID == turn && $0.started != nil
              && $0.finished == nil
          }).max(by: { $0.updated < $1.updated })
        {
          activity = "Running " + check.label
        } else {
          activity = nonempty(session.activityMessage) ?? "Working…"
        }
      case .finished:
        let verification =
          store.background?.verification(sessionID: session.id, turnID: turn) ?? .missing
        activity = "Response finished · " + verification.label
      case .failed: activity = "Response failed · Open session for details"
      case .idle: activity = "Ready for the next prompt"
      case .unknown: activity = "Waiting for current activity"
      case .disconnected, .closed: activity = "Session disconnected"
      }
      let status: String
      switch effectiveState {
      case .needsInput: status = "Needs your input"
      case .working: status = "Working"
      case .finished: status = "Finished"
      case .failed: status = "Failed"
      case .idle: status = "Idle"
      default: status = "Status unknown"
      }
      let disconnected =
        session.connectionState == .disconnected
        || [.closed, .disconnected].contains(session.state)
      return SessionCardSnapshot(
        id: session.id, title: bounded(label, limit: 100),
        activity: bounded(activity, limit: 180),
        fullTitle: normalized(label), fullActivity: normalized(activity),
        detail: status + " · " + agent + (disconnected ? " · Disconnected" : ""),
        state: effectiveState)
    }
  }

  /// Collapse provider whitespace and cap by grapheme clusters, preserving Unicode.
  private static func bounded(_ value: String, limit: Int) -> String {
    let line = normalized(value)
    return line.count > limit ? String(line.prefix(limit - 1)) + "…" : line
  }

  /// Retains complete provider text while collapsing whitespace for descriptions.
  private static func normalized(_ value: String) -> String {
    value.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
  }

  /// Treats whitespace-only messages as absent before selecting activity fallbacks.
  private static func nonempty(_ value: String?) -> String? {
    guard let value else { return nil }
    let line = normalized(value)
    return line.isEmpty ? nil : line
  }
}
