## 0.2.43 — 2026-12-28

- **Full-screen apps have the screen to themselves.** Kolom's rail stayed on top of an app in full screen, and took sideways scrolling from it. The rail, resize handles and cards now stay away until the app leaves full screen. Performance or the guide, if open, makes way too and comes back afterwards; asking for one while in full screen still shows it.
- **Windows use the space of a Dock that hides itself.** macOS can go on keeping room for the Dock after it has hidden, and windows then ended 90 points too high. With "Automatically hide and show the Dock" on, windows now always reach down to the usual gap, and the Dock slides over them. A Dock that is always visible keeps its room.

## 0.2.42 — 2026-12-28

- **No more gap beside a window that stays narrow.** Some windows have a widest size: Astropad Workbench stops at 480 points. Its column kept the width Kolom had asked for, which left an empty strip beside it. The column now closes up around the window. In a stack the widest window decides, and grids keep their even columns.
- **A scrolled-away window that macOS keeps drawing in view is noticed.** Kolom looked for windows drawn in the wrong place only among those in view, so one that belonged past the edge could sit over the others without a word. Kolom now nudges it once, and if that does not help puts a card on it that offers to quit and reopen the app. The card goes away while another window is in front.

## 0.2.41 — 2026-12-26

- **Ask Kolom understands what you mean.** It now sees which windows are open, with their titles and kinds of app, so it can work with ordinary words:
  - groups: "move all the text editors next to each other", "stack the terminals", "close the browser windows"
  - subjects: "show me my spreadsheet", "find the thing I'm writing for my trip"
  - descriptions: "stack the apps I talk to people in", "close whatever is to do with travel"
  - loose wishes: "clean this up", "I only want to see my code"
  - follow-ups, for three minutes: "now make them bigger", "put it on the other screen", "no, put it back"
  - questions: "what do I have open?", "how many browser windows are there?"

  When it works out for itself what to close or quit, it names it and asks first. It still runs on Apple's on-device model, and nothing leaves your Mac.
- **Talk to Ask Kolom.** The bar (⌃⌥Space) listens as soon as it opens: say what you want, stop talking, and it runs. Typing closes the microphone, and so do 8 seconds of silence. Closing, quitting, pausing, undoing a grid and grids of more than 12 windows ask first when spoken: say yes or press Return. The microphone button switches listening off for good. Speech becomes text on your Mac with Apple's on-device model (macOS 26); macOS asks for the microphone the first time.
- **Open apps by asking.** "Open Safari and Notes" opens both, or shows the windows they already have; "on screen 2" puts them there. Short names work: Chrome, VS Code, Zoom.
- **Close, hide and rearrange by asking.** "Close Slack and Notes" quits them the normal way, so an app with unsaved work still asks; "close this window" closes one. "Put Slack before Safari", "stack Notes under Safari", "swap Mail and Notes", "move this to the front" and "arrange Slack, Safari, Notes" reorder the strip. "Move Slack to screen 1" and "make Safari half the screen" now work for a named app; they used to change the window in use.
- **Several steps at once**: "open Notes, then put it first". Kolom understands every step before it runs the first.
- **New windows and tabs by asking.** "Open a fresh Safari window", "new tab in Safari", "open three new tabs" or "⌘T in Safari" choose the app's own menu command. "New tab" without an app goes to the app in use, or to your browser if that app has no tabs. An app without such a command says so.
- **Websites by asking.** "Open GitHub in a fresh Safari tab", "go to bbc.com" or "open GitHub and YouTube in new tabs". Kolom knows more than 50 sites by name; any other works by its address. It does not guess an address it does not know.
- **Less of the windows beyond the right edge.** Windows that are scrolled out of sight left a strip 6 points wide at the edge of the screen, over the last column. It is 1 point now, the least macOS allows without bringing the window back.
- **Undo for the layout.** ⌃⌥Z, "undo that" or the menu takes back the last move, resize, reorder or setup, up to 40 of them; "redo" does it again. A request with several steps is undone as one. Quitting, closing and hiding cannot be undone, and Kolom says so.
- **Saved setups.** Arrange your windows and say "save this as Writing". "Set up Writing" opens the apps that are missing and puts every window back in order, at the same widths, on the same screens. Other windows stay open after them. Documents and tabs are not part of a setup. Replacing or deleting one asks first.
- **Find a window by its title.** "Show the Kolom pull request" looks in window titles when no app has that name, and "move the budget window to screen 1" works too. If no title has the words, Apple's on-device model may pick the window that is about the same thing. For a browser this is the tab in front. Closing a window by its title names it and asks first.
- **Ask why your Mac is slow.** "Why is my Mac slow?" or "which app uses the most memory?" measures for a second and answers. Kolom can offer to quit one app, never one with terminal sessions in it, and waits for your yes.
- **Setups from Spotlight, Siri and Shortcuts.** Each setup is in Spotlight as "Set up Writing". For Siri, copy its link from the menu bar icon's menu, under **Setups**, into a shortcut's Open URLs action. `kolom://` links can only show a setup, undo, or fill in the bar.
- **Ask Kolom opens with ⌃⌥Space**, not ⌥K, which was easy to mix up with the ⌘K of other apps. Choose another key in the guide, under **Moves**. If you switch keyboard languages with ⌃⌥Space, the guide says so there.
- **Alerts no longer open behind your windows.** When an app opened a window together with an alert, Kolom brought the window forward and covered the alert. And macOS puts an alert of an app you are not using directly behind the front window, where full columns hid it completely. Kolom now keeps alerts above their app's windows, and brings one that opens out of sight to the front once, waiting while you type so that a key press does not answer it.
- **A window macOS draws off screen no longer leaves an unexplained gap.** After macOS had paused an app in the background, its window could stay drawn past the edge of the screen while the app reported it in its place. Kolom now compares the two, nudges the window once, and if that does not help puts a card in its place that offers to quit and reopen the app.

## 0.2.39 — 2026-12-22

- **A window on several desktops keeps a place on each.** One that shows on all desktops of a display joined the strip of the desktop you switched to, and came back at the end of its own at the standard width.
- **Restarting or updating Kolom on one desktop keeps the strips of the others.** Their order and widths were lost.
- **An app that stops answering says so.** macOS pauses apps when memory runs out, and Kolom cannot move their windows: their place in the strip was just empty. After 10 seconds a card there now names the app and offers to resume it, which closes nothing.

## 0.2.38 — 2026-12-22

- **The mouse can no longer get stuck on one display.** Kolom keeps displays corner to corner while it manages windows, and carries the pointer across. macOS could bring them back that way after a reconnect, when Kolom no longer knew how you had arranged them, and quitting did not help. Kolom now remembers your arrangement for each set of monitors for good, always gives the pointer a way across, and puts such leftovers right on pause and quit.
- **A window out of view no longer ends up on another display.** When a display came on, macOS could push a window that was still too tall for it onto the next one, where it floated over everything. Kolom now keeps at it until the window is back in its place.
- **Apps hidden together come back in order.** When several were hidden and shown again, their columns could swap places, and a stack could come back at the end of the strip.
- **A display that comes back shows what it showed before.** It started at the beginning of its strip, and the display that had looked after its windows could be left on an empty desktop.
- **A start that sees no windows keeps your layout.** Now and then macOS lists none for a while. Kolom waited 15 seconds, then took every window for a new one, and widths and order were lost.
- **Choose the gaps between windows**: narrow (8 points), standard (16) or wide (24), in the menu bar menu or the guide under **Displays**. Columns keep their share of the screen, so two halves still fill it exactly.
- **For contributors:** a check that GitHub had no free Mac for is started again, twice at most. Checks that ran and failed stay red.

## 0.2.37 — 2026-12-22

- **Full screen and switching Spaces work after a display was unplugged.** Kolom still counted unplugged displays as showing their old Space, so it moved windows that were on a Space out of view. macOS then jumped back to that Space, and the window lost its place and width.

## 0.2.36 — 2026-12-22

- **Hiding and showing an app leaves the strip as it was.** A window scrolled out of view could come back over the others when its app was shown again (⌘H, then a click in the Dock), and stay there. Kolom now puts it back out of view.
- **What you are looking at stays put** when a column to its left closes, is hidden or comes back. It used to slide sideways by that column's width.
- When the window in use closes, its neighbour takes over as the one in use, where new windows open beside it. It used to be the first window of the strip.
- Update Now and `install.sh --quit-running` build first and quit Kolom after, so a build that fails leaves Kolom running.
- A hidden app no longer leaves an empty column behind when its window was scrolled out of view.

## 0.2.35 — 2026-12-21

- **Move and stack windows from the keyboard.** ⌃⌥⇧← and ⌃⌥⇧→ trade places with the next column, or take a window out of its stack on that side. ⌃⌥⇧↑ and ⌃⌥⇧↓ move it within its stack; a window on its own is stacked with the column beside it. In a grid, windows trade places and the grid keeps its shape.
- **Choose your own shortcuts.** Click any key in the guide, under **Moves**, and press the new one, or ⌫ to switch it off. Kolom says when a key is already used by Kolom, macOS or another app. The rail, menus and commands show your keys.

## 0.2.34 — 2026-12-21

- **Safari windows end at the right size.** Safari animates a resize, and any move stops it partway. Scrolling the strip right after a resize could leave a window up to 185 points off in a simulation, and nothing asked again. Kolom now watches a resized window until it is still, then asks for whatever is missing. A slow app is no longer cut off after 0.8 seconds. The same goes for putting windows back on pause and quit.
- **Claude and cmux keep their column's width when it runs off the screen.** They limit a window to the room it has, so a column partly out of view could be 72 points too narrow or 18 too wide. Kolom now sizes such a window on screen, then puts it in its place.
- Dragging a window while Kolom is still sizing it hands it to you at once.

## 0.2.33 — 2026-12-21

- **Fixed a crash in the Disk Map after removing a folder.** If something inside the removed folder was selected, the side panel could read a folder that was already gone. Removing a folder now also clears anything inside it from the selection and from Back and Forward.

## 0.2.32 — 2026-12-21

- **New windows open beside the column you are using** instead of at the far end of the strip. If you have swiped away from it, they open beside the column you are looking at; at the desktop they join the end. A grid is never split.
- **⌃⌥← and ⌃⌥→ make a column narrower or wider.** The sizes fill the screen exactly together (two halves, a third beside two thirds; quarters on wide displays), and the width you dragged yourself stays one of the stops. The rail's **Column width** menu offers the same sizes instead of fixed point widths, Kolom commands has both steps, and Ask Kolom understands "make this half the screen".

## 0.2.31 — 2026-12-21

- **The website's front page is rebuilt.** A strip you can move yourself at the top, a larger demo with its instructions above the screen, the shortcuts, pictures for displays, Ask Kolom, the Disk Map and the app queues, and answers to the usual questions before installing. The app itself is unchanged.
- The README and the guide no longer say that no private API is used: Kolom reads which Space each display shows through one.

## 0.2.30 — 2026-12-21

- **Pause and quit put Safari back at its full size.** Safari animates resizes, and Kolom stopped waiting before the animation ended, so a window came back a little short (1760 × 971 instead of 1785 × 964) and the next session took that for its own size. Kolom now waits until each window has had its last step, for at most 1.5 seconds per attempt.

## 0.2.29 — 2026-12-21

- Safari could still end up to a few points off its size: 0.2.28 asked for the size again and then moved the window at once, which stopped the second animation as well. The move now waits for it.

## 0.2.28 — 2026-12-21

- **Safari ends a resize at the size it was given.** Safari animates resizes, and Kolom's follow-up move 0.2 seconds later stopped the animation where it was: seen at 1535 points wide instead of 1527 after an update. Kolom now waits for the animation, moves the window only if it is out of place, and asks for the size once more if it stopped short.
- A click on a window that is still taking its new size no longer sets the column to the size it was passing through.

## 0.2.27 — 2026-12-21

- The website has a section on responsiveness: a queue per app, dragging an edge to resize, and quiet checks. The app itself is unchanged.

## 0.2.26 — 2026-12-21

- **Less work per frame while the strip moves.** Each frame of a scroll, a strip animation or a handle drag redrew the rails on every display, raised every panel, rebuilt every handle and checked the wallpaper. A frame now moves the handles and nothing else; the rest runs when something it shows has changed.
- The resize log is written once per drag instead of on every step.
- `live-state.json` reports how long scroll events waited for Kolom (`scrollTap`).

## 0.2.25 — 2026-12-21

- **A busy app no longer holds up scrolling and dragging.** Kolom sent each window its new frame from its main thread and waited for the app to answer, up to half a second per window. Each app now has a queue of its own, so a slow one delays only its own windows. When frames come faster than an app can take them, it gets the newest and skips the ones between.
- An app that has stopped answering is asked again in the background instead of on every check, which cost 0.15 seconds each time. Its windows keep their places, as before.
- Kolom sees every scroll on the Mac before the app under the pointer does. It now decides on a thread of its own, and ordinary vertical scrolling never waits for Kolom's main thread.
- Bringing a window of a slow app forward does not block Kolom, and a slow app does not come forward after another window was chosen.
- A move that overtakes a resize still sends the new size. Scrolling just after a resize could drop it until the next check.

## 0.2.24 — 2026-12-21

- **Kolom does much less while nothing changes.** Every 1.5 seconds it asked every app about its windows, which held its main thread for about 30 ms. It now first reads the WindowServer's list of what is on screen, and asks the apps only when that differs, for 5 seconds after a change, while something is unsettled (a window missing, an app not answering, a size being retried), and at least every 15 seconds. Windows that open, close, move or take focus are noticed as before.
- The periodic check no longer lands in the middle of a scroll or strip animation, where it could drop frames.
- `restore.json` is written only when a record changes, not on every check.

## 0.2.23 — 2026-12-21

- **Dragging to resize works from the whole handle.** Column and stack handles are 10 points wide, but macOS gives a clear panel clicks only where it has drawn, so only the 2 × 48 point grip took them and the rest fell through to the window. The whole handle now takes the drag, and its grip lights up under the pointer.
- **Dragging a window's own edge is no longer undone.** macOS takes edge presses up to about 4 points outside a window; Kolom counted only presses inside it, took the rest for the app changing its own size, and put the old size back. The WindowServer now says which window a press lands on.
- A drag released while Kolom cannot judge it yet (just after scrolling, or before the app reports its new size) is kept for up to a second instead of forgotten.
- A window whose edge passes the screen's edge follows the handle while it is dragged. Each step used to cancel the delayed resize of the one before, so the window changed size only when the pointer paused.

## 0.2.22 — 2026-11-11

- **Leaving full screen keeps the strip's widths.** Full screen gives a window a Space of its own, and macOS removes that Space as it shows the one beneath. When Kolom read the Spaces after the removal, it took the missing Space for a renumbering and kept the full-screen Space's empty strip, so the windows of the strip beneath (cmux and Safari, `display-trace.json` 18:18) came back as new 640-point columns. The strip beneath now returns as it was, with any window opened in full screen after it. Whether it worked depended on timing: the same exit four minutes earlier was read before the removal and kept its widths.

## 0.2.21 — 2026-11-10

- **Pinch to zoom in the Disk Map.** Pinching apart over a folder goes into it and pinching together goes up, like scrolling; zooming with a trackpad pinch did nothing before. Scrolling takes a slightly shorter swipe (24 points instead of 36).

## 0.2.20 — 2026-11-09

- **Disk Map, phase 3.** Size, Files and Age views (Files sizes tiles by file count and labels them in files; Age colours by last write, from this week to older), depth 1–6 (`[` `]`), a hidden toggle (`.`), a name filter (`/`) that keeps matches and their folders in colour, scroll up to go into a folder and down to go up, and a key sheet (`?`).
- **Marks are kept** per mapped folder between openings and restarts, and come back after the next scan, checked against the removal rules again.
- **Git before removing:** the review shows, for each marked checkout, its uncommitted changes, commits on no remote and stashes, so nothing that exists only here goes by accident.

## 0.2.19 — 2026-11-09

- **Switching an LG to its second Space no longer bounces back.** Kolom took "listed by Accessibility" to mean "on a Space shown", but macOS lists some windows while they are on a Space not shown. After the switch Kolom pulled such a window out of the waiting strip and placed it on the new Space's strip, and moving a window that lives on another Space makes macOS switch to that Space: the LG returned to its first Space within a second (display trace, twice). Kolom now asks the WindowServer which Space each window is on: a window on a Space not shown waits in that Space's strip and is never placed, whether or not it is listed; a window moved to a hidden Space with Mission Control leaves the strip on screen.

## 0.2.18 — 2026-11-09

- **Dragging a window by its title bar to another display works again.** Kolom treats a window move as yours only if the press was on that window's title bar or edge; it took "that window" to be the focused one, so pressing on a background window (the usual way to drag one, as the press comes before it is focused) counted as the app moving itself, and Kolom put the window back. It also counted only the top 36 points, while cmux's and Safari's bars with tabs are taller. The window under the pointer is now asked of the WindowServer, focused or not, and the top area counts down to 15% of the window's height (36–120 points). Dragging a rail icon to another display's rail was unaffected.

## 0.2.17 — 2026-11-09

- **Locking the screen no longer makes Kolom forget your windows.** As the screen locked, Accessibility reported every window closed at once (cmux, two Stickies notes, Safari; `window-events.json`, 15:28:00). Kolom dropped them, and with them the display memory that would have returned cmux to its LG after a KVM switch; when the displays came back 34 minutes later the windows were treated as new and cmux stayed on the 1080p display. A window now counts as closed only when the WindowServer no longer has it too.
- A departed window's place is kept for 12 hours (was 30 minutes), long enough for a KVM switch to another computer or a night with the screen locked.
- Dropping a window onto a column that already holds three places it beside that column instead of refusing (“A column holds at most three windows”), so a drag always lands.

## 0.2.16 — 2026-11-09

- **Every Space has its own strip.** Each display × Space keeps its own columns, widths and order, as if it were another display. Switching a Space on one display swaps only that display's strip; the others carry on (0.2.14 suspended Kolom on every display when any one switched Space, which took it off the bottom display when the top one switched). Windows on a Space not shown wait untouched and are where you left them when you return; a window moved with Mission Control joins the strip of the Space it is in; a DisplayLink reconnect that renumbers a display's Spaces keeps their strips, matched by position. Strips are saved in `space-strips.json`. Without the WindowServer's Space list, a Space change pauses as before.

## 0.2.15 — 2026-11-09

- **One correction on a DisplayLink reconnect, not two.** The display trace from 0.2.14 showed each reconnect moving windows twice: macOS moved 4–5 windows as the displays appeared and Kolom put them back after 0.9 s; then, 4 s after the reconnect, Kolom applied its display staircase, macOS moved 4 windows again, and Kolom put them back again. The staircase is now applied as soon as the displays settle (with the display change Kolom already waits 0.35 s for), before any window is placed, and windows are placed once, after it.

## 0.2.14 — 2026-11-09

- **Switching Spaces no longer pauses Kolom.** It used to: Accessibility lists only the current Space's windows, so a Space switch looked like most windows vanishing, and Kolom paused and put every window back, which looks like a crash (the owner's first try of Spaces with Kolom did exactly that). Kolom now reads which Space each display shows from the WindowServer and manages the Spaces shown when it started; on another Space it waits like it does for sleep (layout kept, rails hidden, nothing moved) and picks up again when you return. Displays that connect adopt their Space; a Space that vanishes is replaced. Without the WindowServer's Space list, the old pause remains. Tested with shared Spaces; per-display Spaces suspend all displays and are untested live.
- **Display trace.** `display-trace.json` records display reconfigurations (with their stages), the staircase, Spaces, suspend and resume, and the refreshes and applies right after them, with millisecond times, to find where the DisplayLink flicker comes from. Nothing about the flicker changes yet.

## 0.2.13 — 2026-11-09

- Restructured, no behaviour change. `Controller.swift` (1,698 lines) keeps the controller's state, `refresh` and `apply`; its other methods moved, unchanged, into `Controller+Session`, `+Displays`, `+Commands`, `+Panels` and `+Logs`. The app delegate left `main.swift` (now startup, the instance lock and the recovery watchdog) for `AppDelegate.swift` and `AppDelegate+Menus`, `+Panels`, `+Updates`, `+Palette`. The core checks moved from one 1,683-line file into one file per area, run in the same order. Checked by a script that every original line survives (only file headers, extension wrappers and access modifiers differ), the same 35 PASS lines in the same order, and the smoke test.

## 0.2.12 — 2026-11-09

- **Idle sessions.** Performance reads when each terminal last saw typing or output (macOS stamps the terminal device). Sessions say "idle 7 h"; those idle for more than a day are gathered under **Idle for more than a day**, longest first, with "(folder deleted)" when the shell's folder is gone and temporary folders shown as `tmp/`. On the test Mac, 18 of 32 cmux shells had been untouched for 3–21 days. Right-click stops them: shells get SIGHUP (they ignore SIGTERM), other programs SIGTERM.
- **One macOS row.** WindowServer, Spotlight indexing, Time Machine, Photo & media analysis, Widgets & extensions and background services sit beneath **macOS**, which names its busiest part; when macOS is on top, the line above the table names that part ("WindowServer (macOS) uses the most CPU").
- The Disk Map's legend no longer cuts off in a narrow panel: shorter labels, then swatches with tooltips.
- The smoke test no longer touches the desktop. 0.2.11's smoke mode restored the running Kolom's themed wallpaper (its record lives in the real storage folder); the wallpaper code now does nothing in smoke mode, and a smoke step fails if any desktop picture changes. To bring a theme back after it: choose another theme under Appearance, then yours.

## 0.2.11 — 2026-11-09

- **App smoke test.** `./scripts/smoke-test.sh` opens the built app in a smoke mode that never manages windows and uses its own storage, then drives Performance (grouped rows that include itself), the Disk Map (scan, kinds, mark, a refused mark, permanent removal, close and release) and the guide, renders each panel and must see it drawn, and quits on SIGTERM. About 5 s; safe beside a running Kolom. CI runs it after every build and keeps the report and renders.
- The Disk Map's kind rules no longer list `dev` twice (it is Code).

## 0.2.10 — 2026-11-09

- Performance no longer costs most of a CPU core while open. Since 0.2.6 it ran Apple's `nettop` every two seconds for per-app network; `nettop` uses about 0.9 s of CPU per second it runs, so an open dashboard cost about 70% of one core (charged to `nettop`, not to Kolom). Per-app network is now measured when you click the NETWORK column header: for one minute, with a countdown, then it stops. Measured with the same harness: an open dashboard now costs about 4% of one core (was about 75%); the rail's readings alone about 0.2%.
- A window that drops out of the layout and comes back returns to its place. A Stickies note left its three-note stack and came back as a new 640-point column after Safari: when a window was missing past the 10 s grace (or Accessibility briefly called it closed) it was forgotten, and when it was listed again it was treated as new and appended to the end of the strip. Kolom now remembers where a departed window sat for 30 minutes (its stack, its place in it, its neighbours, its width) and puts it back there, on its old display, without scrolling the strip to it. Drops and returns, with the reason, are kept in `window-events.json` in Kolom's Application Support folder.
- An app that is momentarily busy (Safari loading a page) is no longer reported as refusing a resize: "cannot complete" is retried after 0.25 s and 0.75 s before it counts. A refusal that resolves no longer stays on the status line.

## 0.2.9 — 2026-11-09

- The Disk Map is a wide panel beside Performance instead of a separate window: part of Kolom, with the strip making room for it. × or Escape at the top closes it; closing Performance closes both.
- **Mark and remove.** Space, X or ⌘-click marks (right-click too); marked tiles and their contents turn red. Marks never count space twice: a folder absorbs marks inside it, and nothing inside a marked folder can be marked alone. The panel shows what is marked and the free space after removing it; **Review…** (C) lists each mark with what to know (synced, code, apps), then **Move to Trash** (default) or **Delete Permanently…** (asks again). Paths are re-checked just before removal; the map updates at once and says how much space came back. Your home, its standard folders, the mapped folder and macOS are never offered; refusals say why.
- Click targets: the rail's CPU/MEM/NET/GPU block, its column arrows and the commands panel's collapse button now take clicks anywhere in their area, not only on their text or glyph.

## 0.2.8 — 2026-11-09

- **Disk Map**, replacing 0.2.7's folder list: a treemap of a disk or folder in its own window, adopting DiskTree's design (MIT, credited). Squarified tiles three levels deep, coloured by kind of data, with space that can be had back hatched in amber; go in and up with an animated zoom; breadcrumbs with sibling menus; keyboard (Enter, Backspace, arrows, Tab, ⌘[ ⌘], ⌘R); a panel with the selection, **Worth a look** (the largest reclaimable folders, such as caches, build output and logs) and the disk. Open it from the Storage panel (a disk, or **Choose a folder…**) or **Disk Map…** in the menus.
- The scan is parallel (cores − 2 threads): 2.37 million files in 17–39 s on the test Mac, against 50 s before; one disk, symlinks not followed, cloud-only folders never opened. A live overview fills in while it runs. About 110 MB while the window is open, released when it closes.
- Kolom appears in the Dock and ⌘-Tab while the Disk Map is open.

## 0.2.7 — 2026-11-09

- **Storage** in Performance: a fifth panel shows the startup disk's free space; click it for every mounted disk (kind, usage bar, used and available), then open one to scan its folders, largest first, and drill in, as DiskTree does. Sizes only, on that disk only, and only while it is open: measured 2.3 million files in about 50 seconds at about a quarter of one core and at most 52 MB, released when you leave. **Files in this folder** lists the largest files; **Not in the folders scanned** accounts for macOS, snapshots, purgeable space and unreadable folders; protected folders are counted and explained, with a Full Disk Access button. Process sampling pauses while storage is shown.
- The explanations under the process table moved into a **?** beside the Performance title, which opens them in a panel over the dashboard, by topic.

## 0.2.6 — 2026-11-09

- Performance groups more sensibly. Only real apps (in the Dock, or menu bar apps not part of macOS) head rows; things macOS registers as apps without being one belong to whoever is responsible for them: AutoFill (cmux) under cmux, Safari Networking under Safari, Wallpaper and Accessibility under macOS. Widgets and extensions (Stocks, Podcasts, Journal, Batteries' "Avocado" widgets, Quick Look thumbnails) share **Widgets & extensions**, which explains that macOS keeps them loaded while their apps are closed. **WindowServer**, **Spotlight indexing**, **Time Machine** and **Photo & media analysis** leave the macOS row for rows of their own, each saying what it does. Programs whose terminal session closed while they kept running (a forgotten `npm run dev`) are gathered under **Left running** in the app that started them, and are named as macOS registers them ("npm run dev", not "node").
- Network per process is back, measured: while the dashboard is open, Apple's `nettop` measures bytes per process for one second every two seconds and exits. Sortable, totalled per app and session, with sparklines. (0.2.3 removed the column after a test that read nettop's cumulative mode wrongly.)
- Other users' processes are measured instead of counted as unavailable: WindowServer and macOS's daemons are read through `ps`. On the test Mac WindowServer was the second-busiest row, above DisplayLink's own process; DisplayLink's cost lands partly in WindowServer, and the WindowServer row says so. The CPU column explains that Activity Monitor shows per-core numbers (×10 on a 10-core Mac).
- Right-click a row to quit or force quit an app, or stop or force stop a session, a group, **Left running** or a process. Every action is confirmed, lists what it stops and reports the result; macOS's processes and Kolom's own are not offered.

## 0.2.5 — 2026-11-09

- Quitting by signal (`install.sh --quit-running`, and so **Update now…** and the copied update command) no longer hangs. Since 0.2.2 the SIGTERM handler called Quit from inside a main-queue block, and Quit waits for window restoration that is queued on that same main queue, so Kolom waited forever and the installer gave up after two minutes. Quit now starts after the handler returns; measured: paused, windows restored by Kolom itself and every process gone in about 4 seconds.
- Updating from 0.2.2, 0.2.3 or 0.2.4, which always hang this way, the installer stops them outright instead of waiting; their recovery helper restores the windows, as after a crash. Other versions are still asked to quit.

## 0.2.4 — 2026-11-09

- **Check for updates now** answers. The menu closed before GitHub replied and the result went to a status line inside it, so the check seemed to do nothing. It now answers in a dialog: up to date, couldn't check (and why), or a newer version with **Update Now**, **Copy Update Command** and **What's New**.
- A dot on the menu bar icon says an update is waiting, so a daily check that finds one is seen without opening the menu.
- **Update now…** runs the update in Terminal instead of asking you to paste it: Kolom writes the update command to `update.command` in its Application Support folder and opens it. The installer quits Kolom (windows are restored), builds, installs and opens the new version; if the update stops partway, the script reopens the installed Kolom. Offered only when the build knows its checkout.

## 0.2.3 — 2026-11-09

- Performance groups every process under the app responsible for it, as Activity Monitor does, and unfolds in three levels. A terminal's shells and what runs in them now sit under the terminal (cmux: one row, not 40 loose `zsh` and `node` rows); Safari's Web Content processes sit under Safari. Unfold an app for its main process and its sessions, each named by shell and folder (`zsh · kolom`, with what it runs), then a session for its process tree with PIDs and working directories. Same-named processes are gathered (**Web Content · 10 processes**; macOS does not say which tab each one is). macOS background services share one **macOS** row. The filter also matches folders and PIDs, and **Fold all** closes everything.
- GPU is measured: the rail and the dashboard show GPU utilization, and each row shows its share of GPU time, sortable, from the GPU's own per-app accounting in the IOKit registry. The per-process network column, which could never be filled without administrator access, is gone.
- An app's CPU no longer blanks for a sample whenever one of its processes has just started.
- Tools installed as one executable per version (Claude Code's `2.1.316`) are named after the tool.

## 0.2.2 — 2026-11-09

- Kolom tells you when a newer release exists. Once a day (first a minute after launch) it asks GitHub for the latest release; when it is newer, the menu bar menu shows **Kolom x.y.z is available · What's new…** and **Copy update command**. **Check for updates now** checks at once and **Check for updates automatically** turns it off. It is one HTTPS GET with a `Kolom/<version>` user agent and no cookies; nothing about the Mac or its windows is sent, and Kolom never downloads or installs anything itself. `kolom_state` reports it under `update`, so agents can mention it. README and SECURITY.md no longer say Kolom makes no network connections.
- Every version merged to `main` becomes a GitHub release (`v0.2.2`), with its changelog section as the notes.
- `scripts/install.sh --quit-running` quits a running Kolom first and waits for it to exit, so one pasted command updates it. Kolom now quits on SIGTERM as its Quit item does, restoring windows first; earlier copies exit and their recovery helper restores them.
- Builds record their source checkout (`KolomSource`), so the update command returns to it.

## 0.2.1 — 2026-11-09

- Display changes (KVM switches, DisplayLink monitors coming and going) no longer scatter the layout. While displays reconfigure, macOS moves windows itself; Kolom took those moves as drags, which forgot a window's home display and pulled it out of its stack. Window moves are read as drags only once displays have settled and match what Kolom laid out against. A window briefly missing during a display change also keeps its remembered home.
- A column can no longer be wider than its display. One carried over from a wider monitor, or resized past the edge, was clamped by macOS on every pass (Kolom then reported the app as constraining its geometry) and pushed the columns after it off the strip. Widths now fit the display's full viewport; side panels do not narrow them.
- Every build carries its own version. `VERSION` holds the release (now 0.2.1) and `build-app.sh` stamps it with a build number that counts commits (continuing above 0.2.0's 26) and the commit it came from (`-dirty` with uncommitted changes); the menu shows `Kolom · 0.2.1 (b1a2c3d)`, and pause and startup logs record the same. kolomctl reports the bundle's version to MCP clients instead of a fixed 0.2.0. CI fails a pull request that does not raise `VERSION` above `main`.
- Builds no longer fail after the checkout moves or is renamed: module caches built at another path are started over.
- Pauses after a Space change record which rule fired (an unexplained Space change, or a display that stopped listing most of its windows), when displays last reconfigured and which displays were connected, in `pause-log.json`. Both rules used to log the same sentence.

## 0.2.0 — 2026-10-26

- Renamed Ribbon → Kolom (bundle id `io.github.ckluis.kolom`; storage `~/Library/Application Support/Kolom`). Settings and layout migrate once from Ribbon, which must be quit first.
- Open-sourced under MIT.
- Repository restructured: Swift package at the root, website in `site/`, documentation in `docs/`.
- The CLI is `kolomctl` and the MCP server is `kolom`; tools renamed `ribbon_*` → `kolom_*`.
- Removed the commercial and remote-access plans.
- Ask Kolom (⌥K): type a request such as "3×2 terminals on screen 2"; Apple's on-device model (macOS 26, Apple Intelligence) turns it into one action, which is checked before it runs. Grids, desktop, columns, focus an app, move the focused window, theme, undo the last grid, pause, guide, performance. Screens are numbered left to right on the desk. FoundationModels is weak-linked, so older macOS still runs Kolom without it.
- Built-in guide: the ? button in each rail (above the readings) opens a setup and usage guide beside the rail, like Performance; it also opens on first launch and from the menu bar icon and Help → Kolom Guide. It shows live setup status and the MCP command to copy.
- Performance and the guide stay open through display changes that keep their display (the staircase reports one).
- `scripts/install.sh` builds, installs to /Applications and links `kolomctl`; it offers to register the MCP server with Claude Code for all projects (`--mcp` to do so without asking).
- Ask Kolom results now wait for the grid to be verified; Escape cancels a pending request; build-app.sh weak-links FoundationModels only when the SDK has it, so macOS 13–15 builds work.
- The website is a new interactive multi-monitor playground, deployed from `site/` to GitHub Pages.

## 0.1.24 (hardening; built and unit-checked, not yet live-tested)

- Fix the crash seen twice on 0.1.23 (Dictionary(uniqueKeysWithValues:) trap in refresh): discovery could give two windows the same ID. Retained windows now claim their IDs and WindowServer rows first; IDs are always unique.
- Keep windows of a busy or hung app in their columns instead of dropping and re-appending them; skip AX calls into such apps. Bound every AX call with a 0.5 s timeout.
- Park on the bottom edge when a display has neighbours on both sides, instead of pausing the whole session.
- Pause and restore from memory when the recovery record cannot be written.
- Single owner for the windows: an instance lock keeps a second copy, or a recovering watchdog, from fighting the running app. The watchdog yields to a relaunched Kolom, restores a themed wallpaper after a crash, and stops after ten minutes, leaving records for the next launch.
- Quit is never refused silently: logout, shutdown and missing permission always quit; otherwise the user chooses.
- A quit request that reaches the recovery watchdog (it shares Kolom's bundle identifier) is passed on to the app; before, it stopped the watchdog and Kolom kept running.
- Wallpaper records are keyed by display UUID, and Kolom's own theme image is never recorded as an original (it had been on 6 of 7 records on the development Mac).
- Clear stale drag state on pause; dismiss the palette on pause; remove force-unwraps in the height slider; tolerate NULL display UUIDs.
- Agent channel: refuse FIFOs, symlinks and oversized files; bounds-check operation files; scope undo to its own grid; plan redo before changing anything; claim requests atomically and withdraw timed-out ones; handle requests in creation order.
- Captured edges: drop pending handoff state for windows that close mid-handoff.
- Build: sign with a stable local identity when present (scripts/make-signing-identity.sh) so window-control permission survives rebuilds.
- Sources are formatted with swift-format (.swift-format).
- Sleep, display sleep, screen lock and user switching suspend management instead of pausing: the layout and records are kept, rails hide, nothing moves, and Kolom resumes afterwards. A Space switch still pauses and restores, now with the reason shown. A Space change that lands just after Kolom's own transfer or a display change is re-checked instead of ignored. While paused, windows whose records were dropped because they were on another Space are rescued when that Space is shown. Session suspension re-derives its state from the session dictionary, so a missed wake or unlock cannot leave it stuck. Windows missing from one discovery pass keep their column for 10 s, or for as long as they are in native full screen. (Ideas taken from Defi; see the spec's references.)
- Theme wallpapers: only the Space whose original was recorded is themed, and only screens showing Kolom's theme image are restored, so a Space switch can no longer write one Space's wallpaper onto another.
- Connecting displays no longer pauses Kolom. Displays (DisplayLink adapters especially) come up in stages, each with its own Space; every stage now extends the window in which Space changes are not taken as the user's, and the re-check waits until the displays settle. A Space switch by the user still pauses, about half a second later; until it is judged, shortcuts, strip scrolling, the palette and agent commands wait. A Space switch just before sleep or lock is judged on wake. Displays that keep changing for 15 s pause.
- A window moved to another display returns to its place on its former display when that display disconnects, instead of joining the end of the primary strip.
- Removed the extended secondary strip (Combine Aligned Secondary Displays) and the captured-edge experiment, about 600 lines and their pause, split and handoff paths. The display staircase solves edge disappearance with native windows; the shared strip needed separate Spaces off and a logout and never passed live. A window can no longer span two displays.
- Displays side by side no longer make columns disappear early at their shared edge. While Kolom manages windows, displays whose heights overlap are moved corner to corner (the display staircase, adapted from Defi, MIT); a column now slides off any edge without reaching a neighbor. A pointer router on its own thread warps the pointer across the user's real arrangement, so crossings feel unchanged. The arrangement is applied with `.forAppOnly` and returns on pause, quit, the Keep Displays Apart menu toggle, or a crash (macOS reverts it). Recovery records are kept in real-arrangement coordinates. live-check.py reports the arrangement and routed crossings.
- Saved windows keep their place and stacks when Kolom starts, is enabled or resumes after sleep or lock, even if the first passes miss them (seen after an update: the whole strip came back in discovery order, stacks split). A saved window of a running app is held for 15 s, or while its app does not answer; startup-hold.json records how many the first pass missed, and live-check.py reports it.
- Every pause is logged with its reason (pause-log.json, last 30) and live-check.py reports pauses from the last hour; a pause restores every window and hides the rails, which looks like a crash. Pause reasons from parking, captured edges and lost permission now survive into the final status.
- Crash recovery never swaps a record of a window on another Space for a different window of the same app; the watchdog keeps such records and retries on Space changes, with one pending retry and a one-hour cap.

## 0.1.23

- Replace the resource popover with a themed performance sidebar: four system widgets above a sortable app/process offenders table.
- Add live CPU and physical-memory footprint per readable process, grouping helpers inside identified app bundles, expandable children, filtering, and a flat process view.
- Add bounded two-minute real-sample sparklines. Preserve missing samples as gaps; handle PID reuse with process start identity. Convert libproc CPU hardware ticks using Mach timebase before normalizing across cores.
- Keep GPU and per-process network explicitly unavailable; retain measured system-wide network throughput. Show protected/unreadable process coverage.
- Poll process details only while the sidebar is open. Add a read-only Performance entry to the menu and access prompt; it works with tiling paused.

## 0.1.22

- Retain still-live, deliberately parked native windows through temporary AX discovery gaps so scrolling does not remove and reappend their columns.
- Trace against the full combined display rectangle; show an accurate Combine/Separate menu label.
- Expose the effective GUI-session Spaces flag in live state for diagnosis.
- Physical testing confirmed macOS clips seam-spanning windows with Displays have separate Spaces enabled. The setting must be tested off after a user-controlled logout/login; this is not a proven smooth-spanning release yet.

## 0.1.21

- Add session-only extended-strip mode for two aligned secondary displays; keep the primary independent.
- Merge secondary workspaces into one continuous native viewport with one left rail and no parking at their shared edge.
- Preserve physical window homes when separating, saving, quitting, or disconnecting displays. Newly created windows return to the left member.
- Add geometry checks for compatible displays, seam-spanning columns, primary independence, and splitting with new/closed windows.
- Live build starts successfully. Physical cross-seam rendering is pending while the two LG displays are disconnected.

## 0.1.20

- Remove the 1,200-point command-slider and 1,600-point drag limits. The slider follows the available display width; dragging supports larger logical columns, with a 10,000-point safety bound. Add a Fill display context action.
- Add compact CPU, memory, and aggregate physical-interface network readings at the bottom of each rail. One shared utility-queue sampler updates every two seconds. GPU is explicitly unavailable, not estimated.
- Retain native app titlebars and controls. Captured edges remains session-only and experimental; it has not passed live handoff validation.

## 0.1.19 (experimental)

- Replace the minimizing capture handoff with staged native parking behind an in-memory scene shield. Keep window ownership through discovery gaps and restore the pre-experiment layout on pause.
- The capture experiment remains unvalidated for production. Failure pauses and restores native windows.

## 0.1.18 (experimental)

- Added session-only captured-edge preview mode using public ScreenCaptureKit and bounded memory-only frames.
- Window surfaces clip to their owning display viewport, including negative coordinates and both shared edges.
- Temporarily minimize off-edge native windows; verify native position before restoring, and click a partial preview to reveal its real window.
- Existing native-only mode remains the default. Capture/handoff failure restores windows and pauses.

## 0.1.17

- Launch and reopen recover stranded windows first, then automatically enable management when recovery succeeds. Failed recovery stays paused.
- Added explicit close-all Apple Terminal windows through CLI/MCP with native process warnings preserved and observed closure counts.
- Consolidated source, website, and original designs under `projects/kolom`. The native app was in `native/` and the website at the root; both moved in 0.2.0.

# 0.1.16 — native agent grids and per-display boundary handling

- Add session-only opt-in local CLI/MCP window-layout control, with no shell command parameter or network listener.
- Create and verify distinct Terminal windows in named grids; link widths and row proportions, and expose progress, cancellation and non-destructive undo.
- Live creation verified 18 windows in a 6×3 grid on display 3. Desktop reveal on that display produced 94 sampled native frames with zero foreign-display overlap. Main-display animation traversed offsets 295–3467.6 with 95 samples and zero foreign-display overlaps.
- Keep parked windows beside their assigned display instead of using the vertical lane of a different monitor. This is native boundary handoff, not compositor clipping; unsupported parking topology pauses and restores.
- Add a visible recovery/access prompt, preserve pending records, and refuse builds that overwrite a running bundle.
- Live quit restored all 26 managed windows with zero pending records.
- Defer size growth until a staging move has been processed; live parked Terminal heights returned to full height. Keep logical size intent for parked new sessions and verify it upon reveal.
- Live width drag passed 640→760→640.
- Add explicit per-display local navigation and same-window grid redo; undo verification waits for native settling and distinguishes parked size intent from visible geometry.

# 0.1.15 — screen-edge resize live check passed

- Keep resize hit areas reachable at the viewport edge and retain a tracking handle until mouse-up when a drag carries the column past the edge.
- Boundary regression checks pass. Live Finder drag at the flush edge changed 640 to 652 with full height, delivered mouse-up past the viewport, and allowed subsequent navigation.
- Final normal quit restored all nine remaining windows with no pending recovery records. Cross-monitor peeking remains unresolved.

# 0.1.14 — live drag tests and display buffer findings

- Preserve resize views across updates; use mouse-event coordinates; commit the last drag delta once on release.
- Live two-window stack: exact +120/-120 shared-width drags and +80/-80 height-divider drags passed.
- Add WindowServer bounds to local diagnostics. Cross-display rendering reproduced at 6 pixels with ordinary parking.
- Add 110% virtual desktop destination. Physical buffered parking failed for several apps: macOS relocated them onto a foreign display by 40 pixels. The experiment remains off by default.
- Add local kolomctl help/state/grid previews and an on-demand read-only MCP stdio adapter, with shared definitions and validation. Voice, agent execution and first-class grid groups remain design work.
- Give app and CLI distinct executable names on case-insensitive macOS filesystems.

# 0.1.12 — live resize improvement, partial acceptance

- Allow native resizing to settle before correcting position, with cancellation when superseded by newer requests.
- Live Finder testing accepted 640-point width and eventually full requested height; a three-app shared-width stack also resized to its short height.
- Two live quit cycles restored all nine remaining windows with no pending recovery records.
- Drag resizing is still unverified; display peeking and the proposed desktop parking buffer remain unresolved.

# 0.1.11 — live geometry test failed

- Moving before growth when the current origin leaves insufficient room did not fix Finder's half-height behavior on either tested display.

# 0.1.10 — shared-width accommodation passed, height failed

- When a native app retains a width larger than requested after bounded retries, expand its entire shared column to that accepted width and shift following columns.
- Retrying full-height sizing with the expanded width still left Finder half height in the live test.
- Add regression checks for a 920-point native window in a 640-point stack and for widths beyond the normal 1600-point user resize limit.
- Cross-display clipping remains unresolved.

# 0.1.9 — live geometry test failed

- Treat unsolicited app size/position changes as observations, not user drag instructions.
- Retry a rejected geometry request only once after settling, then stop repeating it.
- Accept native move/resize gestures only after a tracked title-bar/border interaction.
- Avoid moving an already-local window both before and after resizing it.
- Add a bounded local geometry feedback log without document titles or contents.
- Regression checks cover 250 alternating half-height/top-bottom observations.
- This does not solve cross-display clipping or establish that launch-time bouncing is fixed.

# 0.1.8

- Place new windows on the active display and reveal/focus them.
- Live checks verified command sidebar, move palette, width slider and pause restoration of nine windows.
- Live new-Finder-window testing exposed unstable focus/placement; drag resizing and shortcut dispatch were not conclusively verified.

# 0.1.7

- Restore windows to usable connected-display bounds and verify actual positions before deleting recovery records.
- Retry delayed moves; wait for verified recovery before normal quit.
- Rescue unreachable windows even when an older version left no recovery file.
- Add a same-executable parent-exit recovery helper; live integration testing pending.
- Keep only the active distributable build and remove older release archives/backups.

# 0.1.6

- Animate icon focus and Option D to the uncovered desktop; keep real apps open and maintain their column sizes.
- Use position-only native writes during animation and debounce persistence.
- Move disconnected display columns to the primary display and restore surviving windows on reconnect using stable display UUIDs.
- Prune remembered positions for closed windows and override them on explicit transfers.
- Retain menu-only controls. Cross-display clipping is still unresolved and no minimization fallback was introduced.

# 0.1.5

- Remove the floating settings/demo window; move controls and permission setup to the menu-bar menu.
- Remove the Desktop file menu, Desktop folder access code, and Option D binding. Scrolling uncovers the actual desktop.
- Start management on launch only when permission is valid and no interrupted-session recovery is pending.
- Keep current native off-strip positioning while evaluating screen-isolation tradeoffs; no automatic minimization introduced.

# 0.1.4

- Light and Dark theme the real desktop to match the inset workspace, preserving original wallpaper settings for restoration. Wallpaper mode uses a clear rail.
- Scroll beyond the final column to uncover the real desktop.
- Remove rail utility buttons; expose Desktop and display actions through the menu bar and shortcuts.
- Add empty-rail display drop targets, explicit app launch destinations and persistent source selection when targeting an empty display.
- Recognize cross-display title-bar movement when the native window is also resized.

# 0.1.3

- Three windows can share a vertical column. Newly stacked windows receive an equal share relative to existing average height; manual resizing preserves the other members’ proportions.
- Every stack gap has a resize handle. Shared column widths remain synchronized.
- Desktop is a transient menu opened with Option D or the rail’s Desktop button. It takes no strip space and closes when clicking away.
- Desktop files are grouped by file type with compact native icons and filenames; click to open, or use the context menu to reveal in Finder.
- Light, Dark and Wallpaper appearance choices persist in settings. Rail and command text use matching contrast. Wallpaper uses the existing macOS background with a readability layer, without changing the system wallpaper.

Layout checks pass. Application-enforced minimum heights can limit three-way stacking. Live integration requires the current locally signed build’s Accessibility permission.
