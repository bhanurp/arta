import AppKit
import CompanionCore

extension AppDelegate {
  /// Wires the saved presentation choice to the existing session and utility actions.
  func configurePresentation(in menu: NSMenu) {
    sessionsPanel.onOpen = { [weak self] id in
      self?.openSession(id) { [weak self] _, message in self?.sessionsPanel.showFeedback(message) }
    }
    sessionsPanel.onSettings = { [weak self] in self?.showSessions() }
    sessionsPanel.onGit = { [weak self] in self?.gitCommitsController.show() }
    sessionsPanel.onNewChat = { [weak self] in self?.newChat() }
    let item = NSMenuItem(title: "View", action: nil, keyEquivalent: "")
    let choices = NSMenu()
    for (index, mode) in CompanionPresentation.allCases.enumerated() {
      let choice = NSMenuItem(
        title: mode.title, action: #selector(selectPresentation(_:)), keyEquivalent: "")
      choice.tag = index
      choice.target = self
      choices.addItem(choice)
      presentationMenuItems.append(choice)
    }
    item.submenu = choices
    menu.addItem(item)
  }

  /// Applies the mode chosen in either the menu or Settings and saves it.
  @objc func selectPresentation(_ sender: AnyObject) {
    let index =
      (sender as? NSPopUpButton)?.indexOfSelectedItem ?? (sender as? NSMenuItem)?.tag ?? -1
    guard CompanionPresentation.allCases.indices.contains(index) else { return }
    presentation = CompanionPresentation.allCases[index]
    presentation.save()
    applyPresentation()
  }

  /// Selecting a mode shows that surface; ordinary refreshes never reopen a hidden window.
  func applyPresentation() {
    panel.setVisible(presentation == .pet)
    sessionsPanel.setVisible(presentation == .sessions)
    for (index, item) in presentationMenuItems.enumerated() {
      item.state = CompanionPresentation.allCases[index] == presentation ? .on : .off
    }
    presentationPicker?.selectItem(
      at: CompanionPresentation.allCases.firstIndex(of: presentation) ?? 0)
    updatePetAnimation()
    refresh()
  }

  /// Quiet mode has no pet animation timer, hidden indicator animation or particle window.
  func updatePetAnimation() {
    animation?.invalidate()
    animation = nil
    guard presentation == .pet && panel.petPanel.isVisible else { return }
    animation = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
      self?.panel.animate()
    }
  }
  /// Keeps commit history accessible while the pet is replaced.
  @objc func showGitCommits() { gitCommitsController.show() }
}
