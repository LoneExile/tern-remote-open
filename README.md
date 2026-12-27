# Remote Open

**Click a link in a remote pane, and see the page on your Mac.**

You are in [Tern](https://stencil.so), connected to a remote host. A program there prints a link: a
report it wrote, a web server it started, a page to sign in on. ⌘-click it, and it opens beside your
terminal.

![You ⌘-click a link in a remote pane of Tern. Remote Open gets the file, web server or sign-in from the remote host over your own ssh, and the page opens beside your pane.](docs/overview.svg)

Remote Open is a Tern plugin for macOS. It uses the ssh access you already have, and there is
nothing to install on the remote host.

[Get started](#get-started) · [Use it](#use-it) · [Settings](#settings) ·
[Troubleshooting](#troubleshooting) · [Limitations](#limitations) · [Security](#security)

## What you can open

| ⌘-click this | And you get |
| --- | --- |
| **A page or document**<br>`file:///home/you/report.html` | The page as it is meant to look, not its source code. PDF and SVG files work too. |
| **An image**<br>`/home/you/plot.png` | A viewer with **Copy image** and **Save to Downloads** buttons. |
| **A web server**<br>`http://localhost:8765` | The site running on the remote host, in Tern or in your default browser. |
| **A sign-in link**<br>from a tool's `login` command | The sign-in page. When you finish, the answer finds its way back to the tool on the remote host. |

Already have an HTML file open in Tern? **Render in browser** shows it as a page, next to its source.
That works for files on your Mac as well.

### Doesn't Tern do this by itself?

Partly. Since version 0.9.16, Tern's own browser block can load a remote host's `localhost`. Remote
Open adds the rest: HTML files open as pages instead of source code, images get copy and save
buttons, and web servers and sign-ins also work in your default browser.

## Get started

### 1. Check your ssh

Remote Open runs `ssh` in the background, where it cannot ask you anything. In a terminal **on your
Mac**, try this with your own host:

```sh
ssh -o BatchMode=yes -o StrictHostKeyChecking=yes you@devbox true && echo ready
```

If it prints `ready`, go on to step 2. If not:

- **Host key verification failed**: your Mac does not know this host yet. Run `ssh you@devbox` once
  and accept its key.
- **Permission denied**: your key needs its passphrase, or is not on the host. Run `ssh-add` to
  unlock it until you log out. To keep it unlocked, add `AddKeysToAgent yes` and `UseKeychain yes` to
  `~/.ssh/config`.

### 2. Install the plugin

```sh
tern plugin install github.com/LoneExile/tern-remote-open
```

Do this on each Mac you use Tern on. `tern plugin list` should now show `remote-open` as `ready`.

<details>
<summary>Other ways: a fixed release, or Home Manager</summary>

The command above installs the latest `main`. For a **fixed version**, download
`remote-open-X.Y.Z.tar.gz` from the
[latest release](https://github.com/LoneExile/tern-remote-open/releases/latest), then:

```sh
tar -xzf remote-open-X.Y.Z.tar.gz
tern plugin install ./remote-open-X.Y.Z
```

With **Home Manager**, pinned to a release tag:

```nix
{ pkgs, ... }: {
  home.file."Library/Application Support/Tern/plugins/remote-open".source = pkgs.fetchFromGitHub {
    owner = "LoneExile";
    repo = "tern-remote-open";
    rev = "v0.3.4";
    hash = "";   # build once; Nix prints the hash to put here
  };
}
```

</details>

### 3. Try it

In a pane of your **remote host**, make a small page and print a link to it:

```sh
echo '<h1>Hello from the remote host</h1>' > ~/hello.html
echo "file://$HOME/hello.html"
```

⌘-click the link. The page opens beside your pane. If it does not, see
[Troubleshooting](#troubleshooting).

**To update**, run the install command again with `--force` at the end. **To remove it**, run
`tern plugin remove remote-open`.

## Use it

### Links

⌘-click a link in a pane of a connected remote host. A plain click works too, unless you turned that
off in Tern (**Settings › General › Links › Open links with**). Only an image path without `file://`
always needs the ⌘.

| Link | Details |
| --- | --- |
| **Files** | `file://` links to `html`, `htm`, `svg` and `pdf` files. |
| **Images** | `png`, `jpg`, `jpeg`, `gif` and `webp`, as a `file://` link or as a plain path. |
| **Web servers** | `http` or `https` links to `localhost`, `127.0.0.1` or `[::1]`, with a port. |
| **Sign-ins** | OAuth links whose `redirect_uri` is `http://localhost:PORT/…`. You have **10 minutes** to finish signing in. |

- **Where pages open.** In Tern, beside the pane you clicked in. If you moved to another pane while
  the page was loading, Tern takes you back to the one you clicked in. To use your default browser
  instead, change **Open web links in**, in the same place in Tern's settings.
- **To skip Remote Open**, hold **⌥** while you click. Tern then does what it does without the plugin:
  an HTML file opens as source code, and a web link opens in your default browser (or in Tern, if
  your links normally go to the browser). An image path without `file://` always opens in the viewer.
- Links in panes on your Mac, and on hosts that are not connected, are left to Tern.

### Images

- **Copy image** puts the image on the clipboard, ready to paste into Slack, Mail, Notes and other
  apps.
- **Save to Downloads** saves the original file. It never overwrites one you have: a second
  `plot.png` becomes `plot (2).png`.
- Click the image to switch between fit-to-window and actual size.

### Render in browser

Tern shows an `.html` file as source code. To see the page, click into the file, open the command
palette and run **Remote Open: Render in browser**. The file stays open beside it, so you can keep
editing.

It shows the file **as saved**, so save first, then run the command again to see your changes. Each
run opens a new browser block.

If you use it often, give it a key under `keybinds` in Tern's `settings.json`:

```json
{ "keybinds": { "ctrl+a>v": "plugin.remote-open.render" } }
```

### Other commands

To show a web server or a sign-in, Remote Open forwards a port from your Mac to the remote host. Two
more commands in the palette look after those forwards:

- **Remote Open: List forwards** shows what is running, and the time left for sign-ins.
- **Remote Open: Stop forwards** ends all of them. It touches only what Remote Open started.

## Settings

You can skip this section unless something above did not work. The settings file is
`~/Library/Application Support/Tern/plugin-data/remote-open/config.json`; create it if you need it.
Changes apply on your next click.

```json
{
  "hosts": { "devbox": "you@devbox.lan" },
  "allowed_ports": [3000, 5173, 8765],
  "control_dir": "/Users/you/.cache/remote-open"
}
```

| Setting | When you need it |
| --- | --- |
| `hosts` | Tern reaches the host in a way plain `ssh` cannot copy, such as a Tern port, an iroh endpoint id or a proxy. Map the host's name or address in Tern to `user@host`, or to a `Host` from your `~/.ssh/config`. |
| `allowed_ports` | You want `localhost` links to work for these ports only. Files and sign-ins are not affected. If an entry is invalid, every port is refused. |
| `control_dir` | Remote Open says its data directory path is too long for ssh. Give it a shorter folder (macOS allows about 100 characters). |

## Troubleshooting

### Nothing happens at all

If a click shows no message and the palette has no **Remote Open** commands, Tern has probably
switched the plugin off because it took too long to load. This can happen when your Mac is very busy,
for example while you log in.

**Run Reload plugins from the command palette**, or restart Tern.

To confirm it, look for `load exceeded … ms` in Tern's log:

```sh
grep remote-open ~/Library/Logs/Tern/tern.log | tail -3
```

`tern plugin list` does not help here: it says `ready` even then, because it does not ask the window.

### Messages

| Message | What to do |
| --- | --- |
| **No SSH target for devbox** | Tell Remote Open how to reach this host: add it under `hosts` in [Settings](#settings). |
| **Timed out connecting to devbox**<br>**Could not fetch …**<br>**Could not forward port …** | Run the [ssh check](#1-check-your-ssh) again. |
| **Port 8765 is already in use on this Mac** | Another program on your Mac uses that port. Stop it, then click the link again. |
| **Port 8765 did not answer** | Nothing answers on that port of the remote host. Is the server running? |
| **Port 8765 is already forwarded from devbox** | The same port of another host is still open. Run **Remote Open: Stop forwards**, then click the link again. |
| **Port 8765 is not allowed** | Add the port to `allowed_ports` in [Settings](#settings). |
| **The pane you clicked in is closed** | The page belongs beside that pane, so nothing opened. Click the link again in an open pane. |
| **Opened … in the default browser** | Tern could not show the page. For a remote file, the usual cause is an ssh server that forbids port forwarding (`AllowTcpForwarding no` or `local`). To see the reason: `grep "preview server unavailable" ~/Library/Logs/Tern/tern.log` |
| **Data directory path is too long for ssh** | Set `control_dir` in [Settings](#settings) to a shorter path. |
| **Not an HTML file** | Click into an `.html` or `.htm` file first, then run **Render in browser**. |
| **devbox is not connected** | Reconnect the host in Tern, then try again. |
| **Cannot tell which machine holds this file** | Please [open an issue](https://github.com/LoneExile/tern-remote-open/issues) and include your Tern version. |

Something else? [Open an issue](https://github.com/LoneExile/tern-remote-open/issues).

## Limitations

- **macOS only.** The remote host can be anything with an ssh server.
- **A page is a single file.** If it loads images, styles or scripts from other files, they are
  missing. Serve the whole folder on the remote host instead, and click the `localhost` link:

  ```sh
  npx http-server ~/site -p 8080        # the folder, not the .html file
  echo http://127.0.0.1:8080/page.html  # ⌘-click this
  ```

- **File and image previews expire** 10 minutes after you last used them, or when the ssh connection
  drops. Click the link again to get a new one.
- **Very long sign-in links** that wrap over several lines may reach Tern cut short.
- After **Stop forwards**, a sign-in leaves a harmless `sleep` on the remote host. It ends by itself
  within 10 minutes.

## Security

Tern plugins run with your full user rights, so here is what this one does:

- It acts only when you click a link or run a command.
- It never types into a pane, and never logs URLs.
- It runs no shell commands on your Mac, only fixed programs from `/usr/bin`, and checks every value
  first.
- Forwarded ports are open to your own Mac only, not to your network. Other programs on your Mac can
  use them while they are open. That is why sign-in ports close after 10 minutes, and why you can
  limit the rest with `allowed_ports`.
- A preview of a remote file can also be reached on the remote host itself while it is open, but only
  at a long random address.

The code is small enough to read: see `lib/`. The details are in
[How it works](docs/how-it-works.md#security).

## Contributing

Ideas, bug reports and pull requests are welcome. [CONTRIBUTING.md](CONTRIBUTING.md) covers building,
testing and releasing, [docs/how-it-works.md](docs/how-it-works.md) explains the internals, and
[CHANGELOG.md](CHANGELOG.md) lists what changed.

## License

[MIT](LICENSE)
