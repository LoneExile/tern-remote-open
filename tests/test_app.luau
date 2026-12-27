--!nocheck
-- The whole plugin against a stubbed `tern`: install it, click links, answer
-- the processes it starts, and look at what it asked Tern to do.

local h = require("./harness")
local app = require("../lib/app")
local argv = require("../lib/argv")
local classify = require("../lib/classify")
local serve = require("../lib/serve")
local fakes = require("./fakes")

h.group("app")

local KEYCLOAK = "https://auth.example.com/realms/dev/protocol/openid-connect/auth?client_id=bao&redirect_uri=http%3A%2F%2Flocalhost%3A8250%2Foidc%2Fcallback&state=abc"
local UUID = "3F2504E0-4F89-11D3-9A0C-0305E82C3301\n"
local TOKEN = "3f2504e04f8911d39a0c0305e82c3301"
local ALLOWED_BINARIES = {
	["/usr/bin/ssh"] = true, ["/usr/bin/scp"] = true, ["/usr/bin/nc"] = true,
	["/usr/bin/open"] = true, ["/usr/bin/find"] = true,
	["/usr/bin/perl"] = true, ["/usr/bin/uuidgen"] = true,
}

-- Luau seeds every VM by itself. The plugin once seeded from the clock, which overflowed to one
-- constant: every window, on every Mac, then tried the same ports in the same order.
h.test("env: ports come from the VM's own random sequence, never a reseeded one", function()
	math.randomseed(7)
	local want = math.random(1, 1000000)
	math.randomseed(7)
	local env = app.make_env({ plugin = { data = "/data" } })
	h.eq(env.random(1, 1000000), want)
end)

-- Builds a stub `tern`, installs the plugin, and returns the tools to drive it.
local function setup(opts)
	opts = opts or {}
	local s = {
		t = {},
		toasts = {},
		opened = {},
		procs = {},
		timers = {},
		warns = {},
		files = opts.files or {},
		dirs = {},
		removed = {},
		kv_data = {},
		ran = {},
		held = {},
	}
	local t = s.t
	t.route = {
		link = function(fn)
			s.link = fn
		end,
		open = function(fn)
			s.open = fn
		end,
	}
	local env = opts.env or { HOME = "/Users/you" }
	t.getenv = function(name)
		return env[name]
	end
	s.commands = {}
	t.command = function(def)
		s.commands[def.id] = def
	end
	t.plugin = { data = "/data", dir = "/plugin", id = "remote-open", name = "Remote Open" }
	t.process = {
		run = function(cmd, popts, cb)
			if opts.spawn_fails and fakes.kind(cmd) == opts.spawn_fails then
				error("No such file or directory (os error 2)")
			end
			table.insert(s.procs, { argv = cmd, opts = popts, cb = cb })
		end,
	}
	t.timer = function(ms, fn)
		table.insert(s.timers, { ms = ms, fn = fn })
	end
	t.kv = {
		get = function(key)
			return s.kv_data[key]
		end,
		set = function(key, value)
			s.kv_data[key] = value
		end,
	}
	t.fs = {
		exists = function(path)
			return s.files[path] ~= nil or s.dirs[path] == true
		end,
		read = function(path)
			return s.files[path]
		end,
		list = function(path)
			local out = {}
			local prefix = path .. "/"
			for p in s.files do
				if string.sub(p, 1, #prefix) == prefix then
					table.insert(out, string.sub(p, #prefix + 1))
				end
			end
			table.sort(out)
			return out
		end,
		remove = function(path)
			s.files[path] = nil
			table.insert(s.removed, path)
		end,
		mkdir = function(path)
			s.dirs[path] = true
		end,
	}
	t.json = {
		decode = function(text)
			if text == "BROKEN" then
				error("expected value")
			end
			return opts.config
		end,
	}
	t.log = {
		warn = function(...)
			table.insert(s.warns, table.concat({ ... }, " "))
		end,
	}
	if opts.config ~= nil or opts.broken_config then
		s.files["/data/config.json"] = if opts.broken_config then "BROKEN" else "{}"
	end

	s.hosts = opts.hosts or { fakes.host() }
	-- The pane in focus (`opts.focused`, false for none). A test moves it with `s.focus = …`.
	s.focus = if opts.focused == nil then 41 else (opts.focused or nil)
	s.focus_moves = 0
	s.opened_at = {}
	local cx_n = 0
	function s.new_cx()
		cx_n += 1
		local cx = { n = cx_n }
		cx.hosts = {
			list = function()
				return s.hosts
			end,
		}
		-- The focused pane and the panes it can look up: `s.focus`, `opts.panes`.
		cx.session = {
			focused = function()
				return s.focus
			end,
			pane = function(_, id)
				return (opts.panes or {})[id]
			end,
		}
		-- As Tern does: any pane of any host, and nothing at all for a pane that is gone.
		cx.layout = {
			focus = function(_, id)
				for _, host in s.hosts do
					if table.find(host.panes, id) then
						s.focus = id
						s.focus_moves += 1
					end
				end
			end,
		}
		-- Tern's settings: `opts.remote_localhost` and `opts.link_target`, else Tern's
		-- defaults; "raises" for a Tern that does not know the key.
		cx.settings = {
			get = function(_, key)
				local defaults = { remote_localhost = "host", link_target = "Tern" }
				h.truthy(defaults[key], "unexpected setting " .. tostring(key))
				if opts[key] == "raises" then
					error("unknown setting")
				end
				return opts[key] or defaults[key]
			end,
		}
		function cx.toast(_, level, title, sub)
			table.insert(s.toasts, { level = level, title = title, sub = sub })
		end
		function cx.open(_, target)
			if opts.open_raises then
				error("cannot open")
			end
			table.insert(s.opened, target)
			table.insert(s.opened_at, s.focus or 0)
		end
		-- No `browser`: a call to it would raise and fail the test.
		return cx
	end

	app.install(t)

	-- Click `url` in a pane; returns the decision.
	function s.click(url, copts)
		return s.link(fakes.link(url, copts), s.new_cx())
	end

	-- A file open of `path` on host `host` (default: the fake remote host).
	function s.open_file(path, oopts)
		oopts = oopts or {}
		return s.open({
			path = path,
			host = oopts.host or "devbox",
			how = "default",
			origin = oopts.origin or "link",
		}, s.new_cx())
	end

	-- Runs Render in browser on the focused pane.
	function s.render()
		s.commands.render.run(s.new_cx())
	end

	-- Answers every pending process and timer until quiet. `responses` maps a
	-- command kind to a result or a function(argv, n). A server process is held
	-- (it runs until idle) unless the test gives it a result.
	function s.drain(responses)
		responses = responses or {}
		local counts = {}
		local guard = 0
		while #s.procs > 0 or #s.timers > 0 do
			guard += 1
			if guard > 600 then
				error("drain: runaway")
			end
			if #s.procs > 0 then
				local p = table.remove(s.procs, 1)
				h.truthy(ALLOWED_BINARIES[p.argv[1]], "unexpected binary " .. tostring(p.argv[1]))
				for _, a in p.argv do
					h.eq(type(a), "string")
				end
				table.insert(s.ran, p.argv)
				local kind = fakes.kind(p.argv)
				counts[kind] = (counts[kind] or 0) + 1
				local r = responses[kind]
				if type(r) == "function" then
					r = r(p.argv, counts[kind])
				end
				if r == nil and kind == "uuidgen" then
					r = fakes.ok({ stdout = UUID })
				end
				if r == nil and kind == "serve" then
					r = fakes.HOLD
				end
				if r == fakes.HOLD then
					table.insert(s.held, p)
				else
					p.cb(r or fakes.ok(), s.new_cx())
				end
			else
				local tm = table.remove(s.timers, 1)
				tm.fn(s.new_cx())
			end
		end
	end

	function s.kinds()
		local out = {}
		for _, a in s.ran do
			table.insert(out, fakes.kind(a))
		end
		return out
	end

	return s
end

local FREE = { status = 1, stdout = "", stderr = "", timed_out = false }
local DEAD = { status = 255, stdout = "", stderr = "no master", timed_out = false }

-- A serve.pl command line without its tunnel, and the tunnel's command (or nil).
local function served(cmd)
	if cmd[3] ~= "--tunnel" then
		return cmd, nil
	end
	local count = tonumber(cmd[5])
	local rest = { cmd[1], cmd[2] }
	table.move(cmd, 6 + count, #cmd, 3, rest)
	return rest, table.move(cmd, 6, 5 + count, 1, {})
end

h.test("install registers a link route, an open route and the three commands, and touches no process on an empty state", function()
	local s = setup()
	h.truthy(s.link, "route.link handler")
	h.truthy(s.open, "route.open handler")
	h.eq(s.commands.stop.title, "Remote Open: Stop forwards")
	h.eq(s.commands.list.title, "Remote Open: List forwards")
	h.eq(s.commands.render.title, "Remote Open: Render in browser")
	h.eq(#s.procs, 0)
end)

h.test("install ages out old cached copies, only when the cache exists", function()
	local s = setup()
	h.eq(#s.procs, 0)
	local s2 = setup({})
	s2.dirs["/data/cache"] = true
	app.install(s2.t)
	h.eq(s2.procs[1].argv, argv.find_old("/data/cache", 7))
end)

h.test("install forgets recorded forwards that are no longer alive", function()
	local s = setup()
	s.kv_data.forwards = {
		{ port = 8250, host = "devbox", target = "you@devbox", remote_host = "localhost", socket = "/data/cm/8250.sock", started = 1 },
	}
	app.install(s.t)
	h.eq(s.kinds(), {})
	s.drain({ ssh_check = DEAD })
	h.eq(s.kinds(), { "ssh_check" })
	h.eq(s.kv_data.forwards, nil)
end)

h.test("file: the handler claims the click at once; scp, then a local server, then Tern's own open", function()
	local s = setup()
	local decision = s.click("file:///home/you/out/report.html")
	h.eq(decision, { handled = true })
	h.eq(#s.procs, 1, "scp started, nothing else yet")
	h.eq(s.toasts[1].level, "info")
	h.eq(s.toasts[1].title, "Fetching report.html…")
	local plan = classify.plan(fakes.link("file:///home/you/out/report.html"), s.hosts, { hosts = {} })
	local dest = "/data/cache/" .. plan.cache_name
	h.truthy(s.dirs["/data/cache"])
	h.eq(s.procs[1].argv, argv.scp("you@devbox", "/home/you/out/report.html", dest))
	h.eq(s.procs[1].opts.timeout_ms, 120000)
	s.drain()
	h.eq(s.kinds(), { "scp", "uuidgen", "serve", "nc" })
	local port = tonumber((served(s.ran[3]))[3])
	h.truthy(port >= 49152 and port <= 65535, "a random high port")
	h.eq(s.ran[3], argv.serve({
		script = "/plugin/serve.pl", port = port, token = TOKEN, file = dest, name = "report.html",
		content_type = "text/html; charset=utf-8", idle = 600, tunnel = "you@devbox", tunnel_wait = 20,
	}))
	h.eq(s.opened, { serve.url(port, TOKEN, "report.html") })
	h.eq(#s.held, 1, "the server keeps running")
end)

h.test("file: the copy answers on the remote host too, at the port in the page's address", function()
	-- Tern loads 127.0.0.1 from the pane's host (its default since 0.9.16).
	for _, click in {
		function(s) s.click("file:///home/you/report.html") end,
		function(s) s.click("file:///home/you/diagram.png") end,
		function(s) s.open_file("/home/you/diagram.png") end,
	} do
		local s = setup()
		click(s)
		s.drain()
		local rest, tunnel = served(s.ran[3])
		h.eq(tunnel, argv.preview_tunnel("you@devbox", tonumber(rest[3])))
		h.truthy(string.find(s.opened[1], "http://127.0.0.1:" .. rest[3] .. "/", 1, true) == 1, s.opened[1])
	end
end)

h.test("file: no tunnel when Tern loads localhost from the Mac", function()
	local s = setup({ remote_localhost = "this_machine" })
	s.click("file:///home/you/report.html")
	s.drain()
	local _, tunnel = served(s.ran[3])
	h.eq(tunnel, nil)
	h.eq(#s.opened, 1)
end)

h.test("file: a Tern without that setting still gets the tunnel", function()
	local s = setup({ remote_localhost = "raises" })
	s.click("file:///home/you/report.html")
	s.drain()
	local _, tunnel = served(s.ran[3])
	h.truthy(tunnel)
	h.eq(#s.opened, 1)
end)

h.test("file: a tunnel that fails sends the copy to the default browser, with the reason logged", function()
	local s = setup()
	s.click("file:///home/you/a.pdf")
	s.drain({
		serve = { status = 67, stdout = "", stderr = "Error: remote port forwarding failed for listen port 50000\n", timed_out = false },
		nc = FREE,
	})
	h.eq(s.kinds(), { "scp", "uuidgen", "serve", "nc", "open" })
	h.eq(s.opened, {})
	h.truthy(string.find(s.toasts[#s.toasts].title, "default browser", 1, true))
	h.truthy(string.find(s.warns[1], "remote port forwarding failed", 1, true))
end)

h.test("file: the served name is the cleaned file name", function()
	local s = setup()
	s.click("file:///home/you/my%20report%20(1).html")
	s.drain()
	local port = tonumber((served(s.ran[3]))[3])
	h.eq(s.opened, { serve.url(port, TOKEN, "my_report__1_.html") })
end)

h.test("file: every file type is served with its content type", function()
	local cases = { svg = "image/svg+xml", pdf = "application/pdf", png = "image/png", jpeg = "image/jpeg", webp = "image/webp" }
	for ext, ctype in cases do
		local s = setup()
		s.click("file:///home/you/x." .. ext)
		s.drain()
		h.eq((served(s.ran[3]))[7], ctype, ext)
		h.eq(#s.opened, 1, ext)
	end
end)

h.test("file: when the server cannot start, the default browser is used and the toast says so", function()
	local s = setup()
	s.click("file:///home/you/a.pdf")
	s.drain({ serve = { status = 255, stdout = "", stderr = "perl: not found", timed_out = false }, nc = FREE })
	h.eq(s.kinds(), { "scp", "uuidgen", "serve", "nc", "open" })
	h.eq(s.ran[5][1], "/usr/bin/open")
	h.eq(s.opened, {})
	local last = s.toasts[#s.toasts]
	h.eq(last.level, "info")
	h.truthy(string.find(last.title, "default browser", 1, true), last.title)
	h.truthy(string.find(last.sub, "browser block was unavailable", 1, true))
	h.truthy(string.find(s.warns[1], "perl: not found", 1, true), "the reason is logged")
end)

h.test("file: if even the default browser cannot open it, that is an error toast", function()
	local s = setup()
	s.click("file:///home/you/a.pdf")
	s.drain({ uuidgen = { status = 1, stdout = "", stderr = "", timed_out = false }, open = { status = 1, stdout = "", stderr = "The file does not exist.\n", timed_out = false } })
	local last = s.toasts[#s.toasts]
	h.eq(last.level, "error")
	h.eq(last.title, "Could not open a.pdf")
	h.eq(last.sub, "The file does not exist.")
end)

h.test("file: Tern's open raising falls back the same way", function()
	local s = setup({ open_raises = true })
	s.click("file:///home/you/a.svg")
	s.drain()
	h.eq(s.kinds(), { "scp", "uuidgen", "serve", "nc", "open" })
end)

h.test("file: a failed fetch is an error toast and nothing is served", function()
	local s = setup()
	s.click("file:///home/you/a.html")
	s.drain({ scp = { status = 1, stdout = "", stderr = "scp: /home/you/a.html: No such file or directory\n", timed_out = false } })
	local last = s.toasts[#s.toasts]
	h.eq(last.level, "error")
	h.eq(last.title, "Could not fetch a.html")
	h.eq(last.sub, "scp: /home/you/a.html: No such file or directory")
	h.eq(s.kinds(), { "scp" })
	h.eq(s.opened, {})
end)

h.test("file: a fetch timeout says so", function()
	local s = setup()
	s.click("file:///home/you/a.html")
	s.drain({ scp = { status = -1, stdout = "", stderr = "", timed_out = true } })
	h.eq(s.toasts[#s.toasts].sub, "timed out")
end)

h.test("file: scp that cannot start is an error toast, not a crash", function()
	local s = setup({ spawn_fails = "scp" })
	h.eq(s.click("file:///home/you/a.html"), { handled = true })
	local last = s.toasts[#s.toasts]
	h.eq(last.level, "error")
	h.eq(last.title, "Could not fetch a.html")
end)

h.test("file: other extensions go to Tern untouched", function()
	local s = setup()
	h.eq(s.click("file:///home/you/notes.txt"), nil)
	h.eq(#s.toasts, 0)
	h.eq(#s.procs, 0)
end)

local COPIER = { "/usr/bin/osascript", "-l", "JavaScript", "/plugin/copy-image.js" }

-- The tail serve.pl gets for the viewer, or nil when it was started without one.
local function viewer_args(cmd)
	local serve_argv = served(cmd)
	if #serve_argv == 8 then
		return nil
	end
	return table.move(serve_argv, 9, #serve_argv, 1, {})
end

h.test("image: served in the viewer, Save into ~/Downloads, Copy by copy-image.js; the page opens as before", function()
	local s = setup()
	h.eq(s.click("file:///home/you/out/diagram.png"), { handled = true })
	s.drain()
	h.eq(s.kinds(), { "scp", "uuidgen", "serve", "nc" })
	h.eq(viewer_args(s.ran[3]), { "/Users/you/Downloads", table.unpack(COPIER) })
	local port = tonumber((served(s.ran[3]))[3])
	h.eq(s.opened, { serve.url(port, TOKEN, "diagram.png") })
end)

h.test("image: every raster type gets the viewer; pages, svg and pdf do not", function()
	for _, ext in { "png", "jpg", "jpeg", "gif", "webp" } do
		local s = setup()
		s.click("file:///home/you/x." .. ext)
		s.drain()
		h.eq(viewer_args(s.ran[3]), { "/Users/you/Downloads", table.unpack(COPIER) }, ext)
	end
	for _, ext in { "html", "svg", "pdf" } do
		local s = setup()
		s.click("file:///home/you/x." .. ext)
		s.drain()
		h.eq(viewer_args(s.ran[3]), nil, ext)
	end
end)

h.test("image: no usable HOME, no Downloads: the bare image, as before", function()
	for _, env in { {}, { HOME = "relative" }, { HOME = "/Users/a\nb" } } do
		local s = setup({ env = env })
		s.click("file:///home/you/x.png")
		s.drain()
		h.eq(viewer_args(s.ran[3]), nil, tostring(env.HOME))
		h.eq(#s.opened, 1)
	end
end)

h.test("open: an image path clicked in a remote pane is fetched and shown in the viewer", function()
	local s = setup()
	h.eq(s.open_file("/home/you/out/diagram.png"), { handled = true })
	h.eq(s.toasts[1].title, "Fetching diagram.png…")
	local plan = classify.plan(fakes.link("file:///home/you/out/diagram.png"), s.hosts, { hosts = {} })
	h.eq(s.procs[1].argv, argv.scp("you@devbox", "/home/you/out/diagram.png", "/data/cache/" .. plan.cache_name))
	s.drain()
	h.eq(s.kinds(), { "scp", "uuidgen", "serve", "nc" })
	h.eq(viewer_args(s.ran[3]), { "/Users/you/Downloads", table.unpack(COPIER) })
	h.eq(#s.opened, 1)
end)

h.test("open: other opens are Tern's, untouched", function()
	local s = setup()
	h.eq(s.open_file("/home/you/a.png", { origin = "palette" }), nil)
	h.eq(s.open_file("/home/you/a.html"), nil)
	h.eq(s.open_file("/home/you/a.png", { host = "Local" }), nil)
	h.eq(#s.toasts, 0)
	h.eq(#s.procs, 0)
end)

h.test("open: no usable ssh target is a toast, then Tern's own open", function()
	local s = setup({ hosts = { fakes.host({ address = "you@devbox:8376" }) } })
	h.eq(s.open_file("/home/you/a.png"), nil)
	h.eq(s.toasts[1].level, "error")
	h.eq(s.toasts[1].title, "No SSH target for devbox")
	h.eq(#s.procs, 0)
end)

-- A file block showing `path`, as `cx.session:pane` describes it.
local function file_pane(path, pane)
	return { pane = pane or 41, kind = "file", path = path, title = "x", cwd = "" }
end

h.test("render: an HTML file of a remote host is fetched and shown, as a clicked file:// link is", function()
	local path = "/home/you/.answer-me-with-html/pages/report.html"
	local s = setup({ focused = 41, panes = { [41] = file_pane(path) } })
	s.render()
	h.eq(s.toasts[1].title, "Fetching report.html…")
	local plan = classify.plan(fakes.link("file://" .. path), s.hosts, { hosts = {} })
	local dest = "/data/cache/" .. plan.cache_name
	h.eq(s.procs[1].argv, argv.scp("you@devbox", path, dest))
	s.drain()
	h.eq(s.kinds(), { "scp", "uuidgen", "serve", "nc" })
	local cmd, tunnel = served(s.ran[3])
	h.eq(cmd[5], dest, "the fetched copy is served")
	h.eq(cmd[7], "text/html; charset=utf-8")
	h.eq(tunnel, argv.preview_tunnel("you@devbox", tonumber(cmd[3])))
	h.eq(s.opened, { serve.url(tonumber(cmd[3]), TOKEN, "report.html") })
end)

h.test("render: an HTML file on the Mac is served where it is, with no copy", function()
	local path = "/Users/you/site/My Page.htm"
	local s = setup({
		hosts = { fakes.host({ id = 0, name = "you", kind = "local", address = false, panes = { 41 } }) },
		focused = 41,
		panes = { [41] = file_pane(path) },
	})
	s.render()
	s.drain()
	h.eq(s.kinds(), { "uuidgen", "serve", "nc" })
	h.eq(select(2, served(s.ran[2])), nil, "nothing to tunnel to")
	h.eq(s.ran[2][5], path)
	h.eq(s.opened, { serve.url(tonumber(s.ran[2][3]), TOKEN, "My_Page.htm") })
	h.eq(#s.toasts, 0)
end)

h.test("render: other files, other blocks and no focus are refused with a toast and start nothing", function()
	local cases = {
		{ focused = 41, panes = { [41] = file_pane("/home/you/notes.md") } },
		{ focused = 41, panes = { [41] = file_pane("/home/you/logo.svg") } },
		{ focused = 41, panes = { [41] = { pane = 41, kind = "git", path = "/home/you/site.html", title = "g", cwd = "" } } },
		{ focused = 41, panes = { [41] = { pane = 41, kind = "terminal", title = "zsh", cwd = "/home/you" } } },
		{ focused = false, panes = {} },
	}
	for i, c in cases do
		local s = setup(c)
		s.render()
		s.drain()
		h.eq(#s.toasts, 1, "case " .. i)
		h.eq(s.toasts[1].level, "error", "case " .. i)
		h.eq(s.toasts[1].title, "Not an HTML file", "case " .. i)
		h.eq(#s.ran, 0, "case " .. i)
		h.eq(#s.opened, 0, "case " .. i)
	end
end)

h.test("render: a disconnected host, an unlisted pane and no ssh target are each a toast and start nothing", function()
	local html = { [41] = file_pane("/home/you/a.html") }
	local cases = {
		{ hosts = { fakes.host({ state = "reconnecting" }) }, title = "devbox is not connected" },
		{ hosts = { fakes.host({ panes = { 7 } }) }, title = "Cannot tell which machine holds this file" },
		{ hosts = { fakes.host({ address = "you@devbox:8376" }) }, title = "No SSH target for devbox" },
	}
	for _, c in cases do
		local s = setup({ hosts = c.hosts, focused = 41, panes = html })
		s.render()
		s.drain()
		h.eq(s.toasts[1].level, "error", c.title)
		h.eq(s.toasts[1].title, c.title)
		h.eq(#s.ran, 0, c.title)
		h.eq(#s.opened, 0, c.title)
	end
end)

h.test("render: the command shows in the palette only on an HTML file block", function()
	local function shown(opts)
		local s = setup(opts)
		return s.commands.render.available(s.new_cx())
	end
	h.eq(shown({ focused = 41, panes = { [41] = file_pane("/home/you/INDEX.HTML") } }), true)
	h.eq(shown({ focused = 41, panes = { [41] = file_pane("/home/you/notes.md") } }), false)
	h.eq(shown({ focused = 41, panes = { [41] = { pane = 41, kind = "browser", url = "http://x/a.html", title = "b", cwd = "" } } }), false)
	h.eq(shown({ focused = false }), false)
end)

-- Tern opens a page beside the pane in focus, and loads the page's localhost from that
-- pane's host. Fetching and forwarding take seconds, in which the user can go anywhere.
local HOST_A, HOST_A2, HOST_B, ON_MAC = 41, 42, 51, 7
local function two_hosts(opts)
	opts = opts or {}
	opts.hosts = {
		fakes.host({ id = 0, name = "you", kind = "local", address = false, panes = { ON_MAC } }),
		fakes.host({ id = 1, panes = { HOST_A, HOST_A2 } }),
		fakes.host({ id = 2, name = "other", address = "you@other", panes = { HOST_B } }),
	}
	opts.panes = opts.panes or { [HOST_A] = file_pane("/home/you/a.html") }
	return setup(opts)
end
local function port_answers(_, n)
	return if n == 1 then FREE else fakes.ok()
end
local WAYS = {
	{ name = "a file link", go = function(s) s.click("file:///home/you/report.html") end, file = true },
	{ name = "an image path", go = function(s) s.open_file("/home/you/a.png") end, file = true },
	{ name = "Render in browser", go = function(s) s.render() end, file = true },
	{ name = "a localhost link", go = function(s) s.click("http://localhost:8765/") end, nc = port_answers },
	{ name = "a sign-in link", go = function(s) s.click(KEYCLOAK) end, nc = FREE },
}

h.test("focus: every page opens beside the pane it was asked for in, wherever the focus went", function()
	for _, way in WAYS do
		for _, elsewhere in { HOST_B, HOST_A2, ON_MAC } do
			local s = two_hosts()
			way.go(s)
			s.focus = elsewhere
			s.drain({ nc = way.nc })
			h.eq(s.opened_at, { HOST_A }, way.name .. ", focus on " .. elsewhere)
		end
	end
end)

h.test("focus: a page of a file on the Mac opens beside its block, not on a remote host", function()
	local s = two_hosts({ focused = ON_MAC, panes = { [ON_MAC] = file_pane("/Users/you/a.html", ON_MAC) } })
	s.render()
	s.focus = HOST_B
	s.drain()
	h.eq(s.opened_at, { ON_MAC })
end)

h.test("focus: it is left alone when the user stayed", function()
	for _, way in WAYS do
		local s = two_hosts()
		way.go(s)
		s.drain({ nc = way.nc })
		h.eq(s.opened_at, { HOST_A }, way.name)
		h.eq(s.focus_moves, 0, way.name)
	end
end)

h.test("focus: when the pane was closed, nothing opens on another host", function()
	for _, way in WAYS do
		local s = two_hosts()
		way.go(s)
		s.hosts[2].panes = { HOST_A2 }
		s.focus = HOST_B
		s.drain({ nc = way.nc })
		h.eq(s.opened, {}, way.name)
		h.eq(s.focus, HOST_B, way.name)
		local last = s.toasts[#s.toasts]
		if way.file then
			h.eq(s.kinds()[#s.ran], "open", way.name .. ": the copy goes to the default browser")
			h.truthy(string.find(last.title, "default browser", 1, true), last.title)
		else
			h.eq(last.level, "error", way.name)
			h.eq(last.title, "The pane you clicked in is closed", way.name)
		end
	end
end)

h.test("focus: when the pane was closed but its host is in focus, the page opens there", function()
	for _, way in WAYS do
		local s = two_hosts()
		way.go(s)
		s.hosts[2].panes = { HOST_A2 }
		s.focus = HOST_A2
		s.drain({ nc = way.nc })
		h.eq(s.opened_at, { HOST_A2 }, way.name)
	end
end)

h.test("focus: when Tern opens web links in the default browser, the user is not moved", function()
	for _, way in WAYS do
		local s = two_hosts({ link_target = "Browser" })
		way.go(s)
		s.focus = HOST_B
		s.drain({ nc = way.nc })
		h.eq(#s.opened, 1, way.name)
		h.eq(s.focus, HOST_B, way.name)
	end
end)

h.test("focus: a Tern without the link_target setting is treated as opening links itself", function()
	local s = two_hosts({ link_target = "raises" })
	s.click("file:///home/you/report.html")
	s.focus = HOST_B
	s.drain()
	h.eq(s.opened_at, { HOST_A })
end)

h.test("local: forward, wait for the port, then Tern opens the link", function()
	local s = setup()
	h.eq(s.click("http://localhost:8765/index.html"), { handled = true })
	h.eq(#s.toasts, 0, "no toast until ssh has the forward")
	s.drain({ nc = function(_, n)
		if n == 1 then
			return FREE -- nothing on the Mac's port yet
		end
		return fakes.ok() -- then the forward answers
	end })
	h.eq(s.kinds(), { "nc", "ssh_forward", "ssh_check", "nc" })
	h.eq(s.ran[2], argv.ssh_forward({ target = "you@devbox", socket = "/data/cm/8765.sock", port = 8765, remote_host = "localhost" }))
	h.eq(s.toasts[1].level, "success")
	h.eq(s.toasts[1].title, "Forwarding 127.0.0.1:8765 from devbox")
	h.eq(s.opened, { "http://localhost:8765/index.html" })
	h.eq(s.kv_data.forwards[1].port, 8765)
	h.eq(s.kv_data.forwards[1].expires, nil)
end)

h.test("local: the port is polled until it answers, without blocking", function()
	local s = setup()
	s.click("http://localhost:8765/")
	s.drain({ nc = function(_, n)
		if n <= 3 then
			return FREE
		end
		return fakes.ok()
	end })
	h.eq(s.kinds(), { "nc", "ssh_forward", "ssh_check", "nc", "nc", "nc" })
	h.eq(#s.opened, 1)
end)

h.test("local: a port that never answers is reported and nothing opens", function()
	local s = setup()
	s.click("http://localhost:8765/")
	s.drain({ nc = FREE })
	local last = s.toasts[#s.toasts]
	h.eq(last.level, "error")
	h.eq(last.title, "Port 8765 did not answer")
	h.eq(s.opened, {})
end)

h.test("local: an [::1] link is opened as localhost and forwarded from [::1]", function()
	-- The forward listens on the Mac's 127.0.0.1; a server on the remote host may
	-- listen on ::1 alone. `localhost` reaches it from either machine.
	local s = setup()
	s.click("http://[::1]:5173/app")
	s.drain({ nc = function(_, n)
		if n == 1 then
			return FREE
		end
		return fakes.ok()
	end })
	h.truthy(table.find(s.ran[2], "127.0.0.1:5173:[::1]:5173"))
	h.eq(s.opened, { "http://localhost:5173/app" })
end)

h.test("local: a forward that is already ours is reused with no new toast", function()
	local s = setup()
	s.kv_data.forwards = {
		{ port = 3000, host = "devbox", target = "you@devbox", remote_host = "localhost", socket = "/data/cm/3000.sock", started = 1 },
	}
	s.click("http://localhost:3000/")
	s.drain()
	h.eq(s.kinds(), { "ssh_check", "nc" })
	h.eq(#s.toasts, 0)
	h.eq(#s.opened, 1)
end)

h.test("local: a port in use on the Mac is refused with a toast naming it", function()
	local s = setup()
	h.eq(s.click("http://localhost:3000/"), { handled = true })
	s.drain({ nc = fakes.ok() })
	h.eq(s.kinds(), { "nc" })
	local last = s.toasts[#s.toasts]
	h.eq(last.level, "error")
	h.truthy(string.find(last.title, "3000", 1, true), last.title)
	h.eq(s.opened, {})
end)

h.test("local: an ssh failure is an error toast and nothing opens", function()
	local s = setup()
	s.click("http://localhost:3000/")
	s.drain({ nc = FREE, ssh_check = DEAD, ssh_forward = { status = 255, stdout = "", stderr = "you@devbox: Permission denied (publickey).", timed_out = false } })
	local last = s.toasts[#s.toasts]
	h.eq(last.title, "Could not forward port 3000 from devbox")
	h.eq(last.sub, "you@devbox: Permission denied (publickey).")
	h.eq(s.opened, {})
end)

h.test("local: allowed_ports refuses the others with a toast and claims the click", function()
	local s = setup({ config = { allowed_ports = { 3000 } } })
	h.eq(s.click("http://localhost:4000/"), { handled = true })
	h.eq(s.toasts[1].level, "error")
	h.truthy(string.find(s.toasts[1].title, "4000", 1, true))
	h.eq(#s.procs, 0)
	h.truthy(s.click("http://localhost:3000/"))
	h.eq(#s.procs, 1)
end)

h.test("oauth: forward for ten minutes, then open the sign-in page as clicked", function()
	local s = setup()
	h.eq(s.click(KEYCLOAK), { handled = true })
	s.drain({
		-- ssh stays up for the ten minutes: its process does not finish
		ssh_forward = fakes.HOLD,
		nc = function(_, n)
			if n == 1 then
				return FREE
			end
			return fakes.ok()
		end,
	})
	local forward_cmd = s.ran[2]
	h.eq(forward_cmd[#forward_cmd - 1], "sleep")
	h.eq(forward_cmd[#forward_cmd], "600")
	h.falsy(table.find(forward_cmd, "-N"))
	h.truthy(table.find(forward_cmd, "127.0.0.1:8250:localhost:8250"))
	h.eq(s.toasts[1].title, "Forwarding 127.0.0.1:8250 from devbox")
	h.truthy(string.find(s.toasts[1].sub, "10 min", 1, true), s.toasts[1].sub)
	h.eq(s.opened, { KEYCLOAK })
	h.eq(s.kv_data.forwards[1].expires - s.kv_data.forwards[1].started, 600)
	h.eq(#s.held, 1, "the forward's ssh keeps running")
end)

h.test("oauth: nothing connects through the forward before the sign-in page opens", function()
	-- A one-shot callback server on the remote side must not mistake a probe for the callback.
	local s = setup()
	s.click(KEYCLOAK)
	s.drain({
		ssh_forward = fakes.HOLD,
		nc = function(_, n)
			if n == 1 then
				return FREE
			end
			error("an nc probe ran after the forward started")
		end,
	})
	h.eq(s.kinds(), { "nc", "ssh_forward", "ssh_check" })
	h.eq(s.opened, { KEYCLOAK })
end)

h.test("oauth: if the forward fails, the sign-in page is not opened", function()
	local s = setup()
	s.click(KEYCLOAK)
	s.drain({ nc = fakes.ok() }) -- port 8250 is busy on the Mac
	h.eq(s.opened, {})
	h.eq(s.toasts[#s.toasts].level, "error")
end)

h.test("holding alt leaves every kind of link to Tern", function()
	local s = setup()
	for _, url in { "file:///home/you/a.html", "http://localhost:3000/", KEYCLOAK } do
		h.eq(s.click(url, { alt = true }), nil, url)
	end
	h.eq(#s.procs, 0)
	h.eq(#s.toasts, 0)
end)

h.test("links from no pane, local panes and disconnected hosts are left to Tern", function()
	local s = setup()
	h.eq(s.click("file:///home/you/a.html", { pane = false }), nil)
	s.hosts = { fakes.host({ state = "reconnecting" }) }
	h.eq(s.click("file:///home/you/a.html"), nil)
	s.hosts = { fakes.host({ kind = "local", name = "local" }) }
	h.eq(s.click("http://localhost:3000/"), nil)
	h.eq(#s.procs, 0)
	h.eq(#s.toasts, 0)
end)

h.test("unrelated links are left to Tern", function()
	local s = setup()
	for _, url in { "https://example.com/", "mailto:you@devbox", "http://localhost/", "file:///home/you/a.txt" } do
		h.eq(s.click(url), nil, url)
	end
	h.eq(#s.toasts, 0)
end)

h.test("no usable ssh target: a toast, then Tern's own handling", function()
	local s = setup({ hosts = { fakes.host({ address = "you@devbox:8376" }) } })
	h.eq(s.click("file:///home/you/a.html"), nil)
	h.eq(s.toasts[1].level, "error")
	h.eq(s.toasts[1].title, "No SSH target for devbox")
	h.eq(#s.procs, 0)
end)

h.test("config.json maps an unusable address to an ssh target", function()
	local s = setup({
		hosts = { fakes.host({ address = "you@devbox:8376" }) },
		config = { hosts = { devbox = "me@devbox.lan" } },
	})
	h.eq(s.click("file:///home/you/a.html"), { handled = true })
	h.eq(s.procs[1].argv[#s.procs[1].argv - 1], "me@devbox.lan:/home/you/a.html")
end)

h.test("a broken config.json is ignored with a warning, never a crash", function()
	local s = setup({ broken_config = true })
	h.eq(s.click("file:///home/you/a.html"), { handled = true })
	h.truthy(string.find(s.warns[1], "not valid JSON", 1, true), s.warns[1])
	local s2 = setup({ config = { hosts = { bad = "-oFoo" }, allowed_ports = "x" } })
	s2.click("http://localhost:3000/")
	h.eq(#s2.warns, 2)
end)

h.test("config.json is re-read on every click, with no reload", function()
	local s = setup({ config = { allowed_ports = { 3000 } } })
	h.eq(s.click("http://localhost:4000/"), { handled = true })
	h.eq(#s.procs, 0)
	s.t.json.decode = function()
		return { allowed_ports = { 4000 } }
	end
	s.click("http://localhost:4000/")
	h.eq(#s.procs, 1)
end)

h.test("a handler only starts work: no process has finished when it returns", function()
	local s = setup()
	local before = #s.procs
	s.click("file:///home/you/a.html")
	h.eq(#s.procs - before, 1)
	h.eq(#s.opened, 0)
end)

h.test("Stop forwards ends ours, names the ports, and clears the record", function()
	local s = setup()
	s.kv_data.forwards = {
		{ port = 8250, host = "devbox", target = "you@devbox", remote_host = "localhost", socket = "/data/cm/8250.sock", started = 1 },
	}
	s.files["/data/cm/8250.sock"] = "x"
	s.files["/data/cm/9001.sock"] = "x"
	s.commands.stop.run(s.new_cx())
	s.drain()
	h.eq(#s.ran, 2)
	for _, cmd in s.ran do
		h.eq(fakes.kind(cmd), "ssh_exit")
	end
	h.eq(s.toasts[1].level, "success")
	h.eq(s.toasts[1].title, "Stopped 2 forwards")
	h.eq(s.toasts[1].sub, "8250, 9001")
	h.eq(s.kv_data.forwards, nil)
end)

h.test("Stop forwards with nothing running says so", function()
	local s = setup()
	s.commands.stop.run(s.new_cx())
	s.drain()
	h.eq(s.toasts[1].title, "No forwards to stop")
end)

h.test("List forwards shows live forwards, with time left on timed ones", function()
	local s = setup()
	local now = os.time()
	s.kv_data.forwards = {
		{ port = 3000, host = "devbox", target = "you@devbox", remote_host = "localhost", socket = "/data/cm/3000.sock", started = now },
		{ port = 8250, host = "devbox", target = "you@devbox", remote_host = "localhost", socket = "/data/cm/8250.sock", started = now, expires = now + 540 },
		{ port = 9000, host = "gone", target = "you@gone", remote_host = "localhost", socket = "/data/cm/9000.sock", started = now },
	}
	s.commands.list.run(s.new_cx())
	s.drain({ ssh_check = function(cmd)
		if table.find(cmd, "/data/cm/9000.sock") then
			return DEAD
		end
		return fakes.ok()
	end })
	h.eq(s.toasts[1].title, "Remote Open: 2 forwards")
	h.eq(s.toasts[1].sub, "3000 ← devbox; 8250 ← devbox (9 min left)")
	h.eq(#s.kv_data.forwards, 2, "the dead one was dropped")
	local s2 = setup()
	s2.commands.list.run(s2.new_cx())
	s2.drain()
	h.eq(s2.toasts[1].title, "No forwards running")
end)

h.test("no process the plugin runs goes through a shell", function()
	local s = setup()
	s.click("file:///home/you/a b; rm -rf ~.html")
	s.click("http://localhost:3000/")
	s.click(KEYCLOAK)
	s.drain({ nc = FREE })
	for _, cmd in s.ran do
		h.truthy(ALLOWED_BINARIES[cmd[1]], cmd[1])
		for _, a in cmd do
			h.falsy(a == "sh" or a == "bash" or a == "-c", "no shell: " .. a)
		end
	end
end)

return {}
