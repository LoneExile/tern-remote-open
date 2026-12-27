# Changelog

All notable changes to Remote Open. Versions follow the `version` in `plugin.toml`; each one is a
[GitHub release](https://github.com/LoneExile/tern-remote-open/releases) with a ready-to-install
archive.

## 0.3.4 - 2026-12-27

### Fixed

- **"Port … is already in use on this Mac" no longer gives a wrong tip.** It told you to hold ⌥ and
  click, but Tern then opens the link in your default browser, on the very program that already uses
  the port. It now says to stop that program and click the link again.

### Documentation

- The [README](https://github.com/LoneExile/tern-remote-open#readme) is rewritten to be easier to
  follow, with a picture of how Remote Open works, a three-step start that checks your ssh first, and
  a page to try it on. It also says what recent versions of Tern already do without the plugin.

## 0.3.3 - 2026-12-27

A follow-up to [0.3.2](https://github.com/LoneExile/tern-remote-open/releases/tag/v0.3.2), which made
previews of remote files work again on Tern 0.9.16 and newer. If you still have 0.3.1 or older, you
get both.

### Fixed

- **A page no longer opens on the wrong host when you switch hosts while it loads.** If you clicked
  something on one remote host and moved to another before it was ready, the page opened beside the
  pane you had moved to, and looked for its preview or its port on that host. A sign-in link would
  have sent its callback there too. Remote Open now goes back to the pane you clicked in and opens
  the page beside it. This covers files, images, **Render in browser**, `localhost` links and
  sign-in links.
- If you closed that pane in the meantime, nothing opens on another host: a file goes to your
  default browser, and for a link a message asks you to click it again.

### Good to know

- Going back to the pane moves your focus, also when you only switched to another pane or tab of the
  same host. If you do not want that, set Tern's `link_target` to `"Browser"`: pages then open in
  your default browser and your focus stays where it is.

## 0.3.2 - 2026-12-27

Previews of remote files work again. **Update if your Tern is 0.9.16 or newer** (it is if you
installed or updated Tern lately): with 0.3.1, a ⌘-clicked image, PDF or HTML file from a remote
pane opened as an empty block, at most with a line saying `cannot connect to 127.0.0.1:…`.

### Fixed

- **Images, PDFs and HTML files from remote panes show up again**, and so does **Render in browser**
  on a remote file. Since 0.9.16, Tern loads `127.0.0.1` in a remote pane's browser block from the
  remote host instead of your Mac, where Remote Open serves the preview. The preview now answers on
  both, over an ssh tunnel that ends with it. Nothing is installed on the remote host, and there is
  nothing to set up. It works the same if you set Tern's `remote_localhost` to `"this_machine"`.
- **Copy image** and **Save to Downloads** work in the viewer on these versions of Tern.
- A large image or PDF is no longer cut off when it takes longer than 20 seconds to load.
- Previews from several Tern windows, or several Macs, no longer all try the same few ports first.
- An `[::1]` link opens as `localhost`, so it also works when the server on the remote host listens
  only on IPv6.

### Good to know

- The SSH server must allow port forwarding for a preview inside Tern (`AllowTcpForwarding yes`, the
  usual default). If it does not, the file opens in your default browser, as it does whenever a
  preview cannot start.
- While a preview is open, its address also answers on the remote host's own `127.0.0.1`, behind an
  unguessable 128-bit token. As a limit on what that could be used for, one viewer now saves at most
  20 copies. The
  [security notes](https://github.com/LoneExile/tern-remote-open/blob/main/docs/how-it-works.md#security)
  have the details.

### Checked

- Run end to end on Tern 1.0.4 against a real SSH host: remote HTML, PDF and image previews, both
  viewer buttons, Render in browser, `localhost` links, a sign-in callback, and List and Stop
  forwards. Type-checked against the plugin API of
  [Tern 1.0.4](https://github.com/stencil-hq/tern/tree/v1.0.4).

## 0.3.1 - 2026-11-09

No change to what the plugin does; it works as 0.3.0 did.

### Changed

- Checked against the plugin API of Tern 0.9.13
  ([tern-sdk `a3ba62f`](https://github.com/stencil-hq/tern-sdk/tree/a3ba62fd180625a70de80b595f6accc383f27d58)).
  Nothing it uses was renamed or removed.
- The README's
  [Troubleshooting](https://github.com/LoneExile/tern-remote-open/blob/main/README.md#nothing-happens-at-all)
  says what to do when Tern switched the plugin off while loading it: Tern allows a plugin 50 ms of
  its own code and 500 ms in all, compiling its files included, and a busy Mac (Tern starting at
  login, a Home Manager switch) can go past that. The log line to look for is `load exceeded … ms`.
- The README's
  [Limitations](https://github.com/LoneExile/tern-remote-open/blob/main/README.md#limitations) show
  how to view a page that loads images, fonts, scripts or styles from other files: serve its folder
  on the remote host and ⌘-click the localhost link, which Remote Open forwards.

## 0.3.0 - 2026-10-13

### Added

- **Render in browser.** Tern shows an `.html` file as source code. The new palette command
  **Remote Open: Render in browser** shows the page of the focused file block (`html`, `htm`) in
  Tern's browser block, and leaves the file block open for editing. A file on a connected remote
  host is copied with `scp` first, the way a clicked `file://` link is; a file on the Mac is shown
  where it is. The palette lists the command only while an HTML file block has focus. It has no
  default key: bind the action `plugin.remote-open.render` in Tern's `settings.json`, for example
  `"keybinds": { "ctrl+a>v": "plugin.remote-open.render" }`.
- **Release archives.** Each GitHub release carries `remote-open-X.Y.Z.tar.gz` (the plugin, its
  README, changelog and license) and a `.sha256` file, so you can install a fixed version.

### Changed

- The README is now a user guide. How the plugin works, its security model and what has been
  measured moved to [docs/how-it-works.md](https://github.com/LoneExile/tern-remote-open/blob/main/docs/how-it-works.md);
  building, testing and releasing moved to [CONTRIBUTING.md](https://github.com/LoneExile/tern-remote-open/blob/main/CONTRIBUTING.md).

## 0.2.0 - 2026-10-11

### Added

- **Image viewer.** An image (`png jpg jpeg gif webp`) from a remote pane opens in a small page with
  two buttons: **Copy image** (onto the macOS clipboard, as PNG and TIFF) and **Save to Downloads**
  (into `~/Downloads`, never overwriting a file). Click the image to switch to actual size.
  `serve.pl` carries out both buttons on the Mac (`copy-image.js` through `osascript`), and only
  for a `POST` carrying `X-Remote-Open: 1` from its own origin.
- An image **path** printed in a remote pane (no `file://`) opens in the same viewer, through a
  `tern.route.open` handler that takes only clicks (origin `link`) on a connected remote host.

### Unchanged

- SVG, PDF and HTML are served as before, without the viewer.

## 0.1.0 - 2026-10-11

First release.

### Added

- **Remote files.** ⌘-click a `file://` link to an `html htm svg pdf png jpg jpeg gif webp` file
  in a pane of a connected remote host. The file is copied with `scp` and shown in Tern's browser
  block through a short-lived loopback server (`serve.pl`).
- **Localhost links.** `http(s)://localhost|127.0.0.1|[::1]:PORT` links in a remote pane start an
  `ssh -L` forward and open in Tern's browser block.
- **OAuth loopback sign-ins.** A link whose `redirect_uri` is a loopback URL starts a forward for
  the callback port that closes by itself after ten minutes.
- Palette commands: **Remote Open: List forwards**, **Remote Open: Stop forwards**.
- `config.json`: `hosts` (the ssh target of a Tern host), `allowed_ports`, `control_dir`.
