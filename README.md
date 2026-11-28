# Focus Shield for macOS

Focus Shield is a personal macOS study blocker. Save a list of distracting applications and website domains, then start a timed focus session.

Blocking is local and system-wide. It does not require a browser extension, browser developer mode, a paid Apple Developer membership, a VPN, or Accessibility permission.

## Install and start using it

1. Quit any running copy of Focus Shield.
2. Drag `Release/FocusShield.app` into **Applications**, replacing the previous copy if prompted.
3. Open **Applications → FocusShield**.
4. Click **Install Helper**, or **Reinstall Helper** after updating or moving the app. macOS requests administrator approval because website blocking updates `/etc/hosts`.

The standalone `.app` is the preferred release. No DMG or installer is needed. If an old Dock shortcut keeps opening a disk image, remove that shortcut and drag the copy from **Applications** into the Dock.

If using an older `.dmg` download, open it and **drag `FocusShield.app` into Applications** first. Then eject the disk image, open the copy in **Applications**, and click **Reinstall Helper**. Opening the app inside the disk image does not install it; a Dock shortcut to that copy can mount the image again.

To build the standalone app from source, install full Xcode and run:

```sh
bash Scripts/build-app.sh
```

This builds and verifies a locally signed Release app for Apple Silicon at `Release/FocusShield.app`. Build files stay in the ignored `Build` directory. Drag the app into **Applications**; helper setup happens when you click **Install Helper** in the installed app. An optional `.pkg` installer is still available through `bash Scripts/package-release.sh`.

If Xcode cannot load its IDE or simulator plug-ins, use `bash Scripts/build-app.sh --direct`. This compiles the current app and helper sources with the Swift compiler, includes the existing app icon, and signs and verifies the standalone app without loading those plug-ins.

For development, open `FocusShield.xcodeproj`, select the **FocusShield** scheme and **My Mac**, choose **Sign to Run Locally** if prompted, and press **Command-R**. Copy a build into `/Applications` before installing helpers for everyday use.

## Everyday use

1. Open the **Block List** tab, click **Choose Apps**, and select applications from `/Applications`.
2. Add website domains such as `youtube.com`, `reddit.com`, or `x.com`.
3. Open the **Timer** tab, enter the number of hours to block—up to **24**, including decimals such as `1.5`—and click **Start Timer**. Once started, the timer cannot be stopped early.
4. Focus Shield asks selected running apps to quit and blocks each saved domain plus its `www` address across browsers and other apps. When a session starts with websites in the list, Chrome closes after the hosts-file update so it cannot reuse an existing connection; reopen it to continue with blocking active.
5. The block list is locked during focus, and blocking is removed automatically when the timer ends.

Your block list remains saved for the next session.

## Automatic blocking

Open the **Automatic Timer** tab at the top of the window, select **Weekly**, choose weekdays, set the **From** and **To** times (for example Monday–Friday, 9–11 PM), and click **Add Schedule**. Use **Once on a date** for a single dated block. You can add multiple schedules, toggle them on or off, or delete them outside an active focus block.

Schedules use the same saved apps and websites as the manual timer. Blocking starts and ends automatically in this Mac’s local time zone. An end time earlier than the start time runs into the next day; selected weekdays refer to the starting day. Equal start and end times are not allowed. Overlapping schedules and manual timers keep blocking active while any window is active. Schedules and the block list are locked during active focus.

**After updating the app, click Reinstall Helper once** to give both installed helpers schedule support. Helpers must be installed for automatic blocking after quitting the app and for website blocking. The Mac must be awake and your user logged in for app blocking; if it wakes during a scheduled block, enforcement resumes. When a scheduled website block starts, Chrome closes to clear existing connections. Save your work before the start time.

## Architecture

- The SwiftUI app edits the block list, displays focus state, and starts timed sessions.
- `FocusBlockManager` owns timed-session state.
- `FocusShieldAgent` runs as a per-user login agent to keep application blocking active after the main window closes.
- A second instance of `FocusShieldAgent` runs as a privileged launch daemon. It manages a clearly marked Focus Shield section in `/etc/hosts`, then flushes the macOS DNS cache whenever that section changes.
- State is stored as JSON at `~/Library/Application Support/FocusShield/state.json`.

The one-time helper setup creates:

- `~/Library/LaunchAgents/com.example.FocusShield.agent.plist`
- `/Library/PrivilegedHelperTools/com.example.FocusShield.hosts-agent`
- `/Library/LaunchDaemons/com.example.FocusShield.hosts-agent.plist`

## Honest limitations

- Application blocking is a graceful quit request. An app can refuse to terminate or show a save dialog.
- `/etc/hosts` has no wildcard support. Focus Shield blocks the exact saved domain and automatically adds its `www` address; add other subdomains explicitly when needed.
- A determined administrator can unload the helpers or edit `/etc/hosts`. This is a personal self-control tool, not parental-control software.

## Build verification

Schedule logic checks (no helpers installed or real apps/websites blocked):

```sh
xcrun swiftc Shared/FocusShieldState.swift Tests/ScheduleTests.swift -o /tmp/focus-shield-schedule-tests
/tmp/focus-shield-schedule-tests
```

```sh
xcodebuild -project FocusShield.xcodeproj \
  -scheme FocusShield \
  -configuration Debug \
  CODE_SIGNING_ALLOWED=NO build
```
