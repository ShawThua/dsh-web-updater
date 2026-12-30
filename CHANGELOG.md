# Changelog

## 0.1.8 — 2026-12-30

Documentation and packaging only; `lib/` and `bin/` are unchanged.

- New suite overview, `docs/SETUP.md` and `docs/SETUP.zh-CN.md` (shipped in the
  package): what the single-Host web setup is, which gap each of
  dsh-web-updater, dsh-draft-persistence and dsh-reconnect-guard fills, how
  they fit together around a Host restart, and how to install any subset.
- README (English and Chinese): a new "single-Host web setup" section near the
  top lists all three plugins and links the suite overview, so each package can
  reach its siblings from npm or GitHub.

## 0.1.7 — 2026-12-29

Fix the install hand-off for DSH 0.4's directory-swap installer.

- After stopping the old Host, the PowerShell script still waits briefly for
  child processes loaded from the install directory to exit and then ends any
  that remain. This is defence in depth for helpers that can outlive the Host.
  It is deliberately not a general handle scanner: a separate local app can
  open a file inside the install directory through its own link or handle and
  still make the installer's `MoveFileExW` rename fail with Windows error 5.
  The script does not kill unrelated apps by executable name.
- The script now takes a named maintenance mutex,
  `Local\DshWebUpdater.Install`, before it stops the Host and holds it until
  the script exits. Local watchdogs and launchers can try to acquire the same
  mutex for zero milliseconds and defer while an update is in progress.
  Windows releases the mutex if the updater crashes; a waiter handles an
  abandoned mutex as acquired. This is the coordination contract, not the
  old `install.started` handshake file (which can remain after a failure).
  Acquisition is non-blocking: a second updater reports failure and asks for
  a retry instead of queuing and reinstalling over a finished update.
- The installer is bound to a Windows Job Object with `KILL_ON_JOB_CLOSE`.
  If the updater process dies while the installer is running, Windows
  terminates the installer and its children as it releases the mutex, so a
  watchdog cannot revive the old Host in the middle of an orphaned install.
- A version mismatch now includes the installer exit code, so a silent
  installer failure is visible in the update row.
- The PowerShell sweep and installer hand-off log what they find. The Windows
  regression covers the process sweep, a real directory rename, cross-process
  mutex exclusion, release, recovery after the owner is killed, and job-object
  termination of a bound child. CI runs it on `windows-latest`.
- DSH 0.4 compatibility: `/dsh-update/web-url` now obtains the launch-token
  link through the public `webserver/entry-url` event when
  `connection.authenticatedUrl` is absent, matching how 0.4 advertises entry
  URLs. Older hosts keep the previous path. Verified on a real
  0.3.0-rc.5 → 0.4.0-rc.2 update: installer exit 0, new Host serving 7979,
  update status and local/phone link routes all working.
- Install results are written as UTF-8 without a BOM (Windows PowerShell 5.1's
  `-Encoding UTF8` had added one), and the reader also accepts older BOM
  results, so the completed `last-install.json` appears in status.

## 0.1.6 — 2026-12-13

Documentation only; `lib/` and `bin/` are unchanged.

- README (English and Chinese): a new section, *The setup this comes from*, names
  the situation the plugin exists for before the feature list — one always-on
  web Host, the Desktop app deliberately kept closed (it is a second Host and
  rewrites the session list), the same Sessions opened from a PC and a phone.
  The duplicated paragraph between that section and *Why this exists* is gone.

## 0.1.5 — 2026-11-19

Packaging and documentation only; no host or client code change.

- `package.json`: `keywords` gained `deepseek`, `web-ui`, `nightly` and `windows`;
  `assets` is now shipped in `files`.
- New 512×512 raster icon at `assets/icon.png`, used as the plugin-market tile.
  `icon.svg` stays the bundle icon; the catalog only accepts raster images.
- README (English and Chinese): the install section now opens with the single
  `dsh plugin --profile web add …` command, and the plugin-manager route moved
  into a collapsed block.

## 0.1.4 — 2026-11-15

Package asset only; no host or client code change.

- New plugin icon: a blue rounded tile with the `DSH` wordmark, replacing the
  download-arrow mark (the arrow read as "download" first and "updater" second).

## 0.1.3 — 2026-11-15

Documentation only; no change to the host or client code.

- Added **"If you want an icon on the phone's home screen"**: a `302` redirector
  cannot back a home-screen icon (the icon stores the post-redirect URL), the
  page must carry `apple-touch-icon` and `apple-mobile-web-app-title`, the image
  should be 180×180, and adding the icon is a one-time action.
- This is the trap that made the author re-copy the phone link every day; the
  published guidance previously implied a token URL was a normal bookmark.

## 0.1.2 — 2026-11-15

Documentation and release pipeline only; no change to the host or client code.

- **Corrected the phone-link guidance.** The token in the URL is minted at every
  host start, so a saved token URL dies at the next start (boot, login, update,
  manual restart). The session cookie the host issues lasts 30 days and survives
  restarts, so a browser that keeps its cookies stays signed in. A bookmark
  should point at a redirector rather than at a token URL — and a phone
  home-screen icon cannot rely on a redirector that answers with `302`, because
  the icon is saved with the URL you land on after the redirect.
- **Stated what `--trusted-host` actually gates.** DSH fences `/api` requests by
  `Host`: an authority that is neither loopback nor listed answers `403`, while
  the page itself may still load.
- Documented the npm package name as an install source.
- Releases now publish from GitHub Releases through npm trusted publishing
  (OIDC) with provenance.

## 0.1.0 — 2026-11-15

First public release.

- Host half: reads the installed version and the update feed
  (`resources/app-update.yml` → `nightly.yml`), compares release candidates,
  downloads the installer with progress over SSE, and verifies its sha512
  digest. All routes live under `/dsh-update`; the mutating ones are
  loopback-only, so a remote browser can watch but not install.
- Installation hand-off: the host writes `relaunch.json` (executable, argv,
  cwd, `ELECTRON_RUN_AS_NODE=1`) and starts a detached PowerShell script with a
  single pre-quoted argument string. The script waits for the host to exit,
  runs the NSIS installer silently (`/S /D=<dir>`), verifies the new file
  version, writes `last-install.json`, and restarts the host by replaying the
  recorded command line. It falls back to `dsh.cmd` when no launch record
  exists.
- Client half: an Update row in Settings → General with check, download
  progress, two-step install confirmation, phone-link copy, and a status dot on
  the collapsed sidebar toggle. All copy goes through the Client locale
  service (English and Chinese baseline).
- Failures never strand the host: a failed install restarts the previous
  version and reports the reason on the next page load.
- 32 unit tests (version ordering, feed parsing against a captured nightly
  feed, installer argument quoting, client copy), run in CI on Node 22 and 24.
- Verified on DSH 0.2.2-rc.3 on Windows 11: one real in-place upgrade
  (0.2.2-rc.1 → 0.2.2-rc.3) through the settings row, plus rehearsal runs of the
  stop → install → verify → restart path in an isolated host.
