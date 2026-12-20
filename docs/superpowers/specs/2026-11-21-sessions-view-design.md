# Animation-free Sessions view

## Intent and agreed approach

Add a second desktop presentation for Arta: a window stacking all current tracked
sessions with a heading and one short activity line beneath each heading.
The user chose **replace the pet while selected**, providing an animation-free
alternative to the companion.

## Approaches

- **Selected:** switch between Pet and Sessions presentations. Sessions mode hides
  the pet, its notification bubbles and particle effects. It gives users one quiet
  surface without duplicate session displays.
- **Considered:** keep a sessions window alongside the pet. This retains ambient
  animation and does not meet the user's chosen replacement behavior.

## Proposed interface and behavior

- Add Pet / Sessions choices to the menu-bar View menu and a matching settings
  control. Save the selected presentation; existing users retain Pet mode.
- Use the existing native AppKit stack. Sessions is a compact, movable, resizable
  floating window that stays visible across application switches. Restore its
  position and size without moving the pet's saved position.
- Each stacked row has a static state symbol, project/session heading, and a
  single bounded activity line underneath. Keep session IDs internal. Show the
  agent name as quiet supporting context, and provide full text as a tooltip.
- Include enabled integrations' current sessions: working, input needed, idle,
  finished, failed and unknown. Exclude closed/disconnected sessions unless an
  unresolved input request still needs attention. Put input first, then working,
  then other current sessions, with deterministic order within groups.
- Use observed activity when supplied and neutral state-based text otherwise.
  A completed turn must not imply verified success. Avoid presenting old work
  details as current after a state transition.
- Clicking a row invokes existing source-session navigation. Preserve keyboard
  access, native close behavior, readable contrast and scroll position on updates.
- Update from Arta's existing tracking state, without a second tracking poller,
  model calls or new persistence of session content. Refresh changed rows without
  animation; skip hidden pet animation and particle work in Sessions mode.
- Input-needed and completion events update the row in place with static emphasis;
  they must not reveal the pet or steal keyboard focus. Pending input is retained
  under the existing lifecycle rules. Closing the window hides it without
  changing the mode; the menu-bar Show action reopens the selected presentation.
- Empty state explains that no current sessions are available and offers settings.
  Existing settings, Git history and briefing actions remain accessible.

## Verification

Check filtering/order, unresolved input retention, activity fallback and text
bounds with deterministic core tests. Exercise mode switching, persisted mode,
close/reopen, source-navigation dispatch, and suppression of pet/particles in a
native presentation fixture. Run repository formatting, Swift tests, native
notification checks, app build and signature verification. Distinguish fixtures
from live agent testing. Do not install, commit, push or release as part of this
request unless separately authorized.

## Decisions and boundaries

The presentation choice is approved by the user. Window styling, static status
symbols, saved window geometry and update mechanics above are implementation
proposals. Agent integration/trust, event replay, disk-write fixes and monitoring
backlog items are outside this feature's scope. Preserve existing user files.
