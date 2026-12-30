# The single-Host DSH web setup

Three small plugins written for one always-on, headless DSH Host that is opened
from a PC browser and from a phone. They are independent packages, not a meta
bundle — install any subset — but they were written for the same setup and fit
together around a Host restart.

## The setup

One machine stays on and runs the **only** DSH Host:

```bash
dsh web --profile web
```

The Desktop app is deliberately kept closed: it is a second Host, and two Hosts
overwrite each other's session list. The browser on the PC and the phone are two
views of the same Sessions. The phone reaches the Host through a portal or
reverse proxy that fronts it (for example `tailscale serve`) and hands out a
fresh launch token when entered with `?go=1`.

That setup works well until something has to happen *around* the Host: updating
it, keeping an unsent draft across windows, or getting an already-open tab back
after a restart. Each plugin covers one of those gaps.

| Plugin | The gap it fills | Platform |
|---|---|---|
| [dsh-web-updater](https://github.com/ShawThua/dsh-web-updater) | A web-only Host has no updater. Adds an **Update** row to Settings → General: check the nightly feed, download and verify the installer, install it, and restart the Host by replaying its own command line. | Windows |
| [dsh-draft-persistence](https://github.com/ShawThua/dsh-draft-persistence) | `localStorage` is scoped to one window of one origin, so an unsent draft does not follow the user to a phone, another browser, or across a Host restart. Saves the composer draft per Session on the Host and restores it when the Session opens. | DSH web Host |
| [dsh-reconnect-guard](https://github.com/ShawThua/dsh-reconnect-guard) | After a Host restart an open tab still holds the previous launch token, so every request answers `401` and the page goes black. Detects that and sends the tab through a configured portal landing page to pick up a fresh token. Inert until `portalUrls` is configured. | DSH web Host with a portal (`?go=1`) |

## How they fit together

Around a Host restart — the updater's install, a watchdog, or a manual restart:

1. `dsh-web-updater` installs the new version and restarts the Host.
2. Tabs that stayed open still send the old launch token and get `401`.
3. `dsh-reconnect-guard` sends such a tab to the portal, which bounces it back
   with the current token.
4. The page reloads into the same Session, and `dsh-draft-persistence` restores
   the unsent text that was last saved on the Host.

Each plugin does one thing, and none depends on the others:

- without the updater, the other two still work — updates are just done by hand;
- without the guard, you re-enter through the portal by hand after a restart;
- without draft persistence, a redirect or reload loses whatever was only in
  the composer.

## Install

One command per plugin, then restart the Host:

```bash
dsh plugin --profile web add dsh-web-updater
dsh plugin --profile web add dsh-draft-persistence
dsh plugin --profile web add dsh-reconnect-guard
```

They can also be added from the plugin manager UI (Settings → Plugins) or the
`plugin_manager` tool by package name. `dsh-reconnect-guard` does nothing until
its `portalUrls` are configured — see its README.

Each plugin has its own README with requirements, API, configuration, and limits:

- [dsh-web-updater](https://github.com/ShawThua/dsh-web-updater#readme) — Windows; update a DSH web Host from its own GUI.
- [dsh-draft-persistence](https://github.com/ShawThua/dsh-draft-persistence#readme) — Host-side composer drafts.
- [dsh-reconnect-guard](https://github.com/ShawThua/dsh-reconnect-guard#readme) — 401 recovery through a configured portal.

中文版：[SETUP.zh-CN.md](SETUP.zh-CN.md)

## License

MIT
