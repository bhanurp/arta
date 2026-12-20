# Changelog

## 0.2.0

- Add **View → Floating sessions**, a compact, animation-free alternative to the
  desktop pet, with project/session headings and observed activity summaries.
- Keep input requests first, preserve unresolved requests across disconnection,
  and open the source session when a card is clicked.
- Save the selected view and independent stack position/size; support scrolling,
  keyboard selection, close/reopen and connected-screen bounds.
- Keep completion neutral when verification checks were not observed; avoid
  showing stale activity or attachment metadata as a heading.
- Add Git history with commit SHA copying, repository names, branches and
  Today / All recorded views (previously unreleased).

Activity detail depends on provider events; a neutral status appears when no
current detail is available. Source-window navigation retains each terminal's
existing capabilities and permission requirements.

Known issue: elevated state-persistence disk writes remain under investigation.
This release does not include a fix for that issue.
