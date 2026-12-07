-- Shared helpers for the rawr palette actions (files, github, exedev).

local M = {}

function M.append(list, more)
  for _, v in ipairs(more) do
    list[#list + 1] = v
  end
  return list
end

-- GUI-launched Rex has a minimal PATH, so look tools up in the usual places.
local SEARCH = { "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin" }
local found = {}
function M.tool(name)
  if found[name] then
    return found[name]
  end
  for _, dir in ipairs(SEARCH) do
    local path = dir .. "/" .. name
    local f = io.open(path, "r")
    if f then
      f:close()
      found[name] = path
      return path
    end
  end
  error(name .. " was not found in " .. table.concat(SEARCH, ", "))
end

-- Run argv and return stdout, or raise with stderr.
function M.run(argv, opts, what)
  opts = opts or {}
  opts.timeout = opts.timeout or 20
  local result, err = rex.exec(argv, opts)
  if not result then
    error("cannot run " .. argv[1] .. ": " .. tostring(err))
  end
  if result.timed_out then
    error((what or argv[1]) .. " did not finish within " .. opts.timeout .. " seconds")
  end
  if not result.ok then
    local detail = result.stderr
    if not detail or detail == "" then
      detail = result.stdout
    end
    error((what or argv[1]) .. " failed: " .. (detail or ""))
  end
  return result.stdout
end

local function unescape(s)
  return (s:gsub("%%(%x%x)", function(h)
    return string.char(tonumber(h, 16))
  end))
end

-- The working directory of a process, read with lsof (macOS and Linux).
local function process_cwd(pid)
  local result = rex.exec({ M.tool("lsof"), "-a", "-p", tostring(pid), "-d", "cwd", "-Fn" }, { timeout = 3 })
  if result and result.ok then
    return result.stdout:match("\nn([^\n]+)")
  end
end

-- The focused terminal's directory. Prefers what the shell reported with
-- OSC 7; otherwise asks Rex where the terminal's processes are. On macOS the
-- terminal's child is a root-owned login(1), whose cwd Rex cannot read, so
-- as a last resort it finds the shell login started and asks lsof.
function M.pane_dir(ctx)
  if not ctx.block_id then
    error("Run this from a terminal pane so it knows which project you are in")
  end
  local reply = rex.block.call("com.superlogical.terminal", "pwd", { block_id = ctx.block_id })
  if type(reply) == "table" and type(reply.pwd) == "string" and reply.pwd ~= "" then
    local dir = reply.pwd
    if dir:sub(1, 7) == "file://" then
      dir = unescape((dir:gsub("^file://[^/]*", "")))
    end
    return dir
  end

  local proc = rex.block.call("com.superlogical.terminal", "process", { block_id = ctx.block_id })
  if type(proc) == "table" then
    for _, p in ipairs({ proc.foreground, proc.child }) do
      if type(p) == "table" and p.cwd then
        return p.cwd
      end
    end
    for _, key in ipairs({ "ancestors" }) do
      for _, p in ipairs(type(proc[key]) == "table" and proc[key] or {}) do
        if type(p) == "table" and p.cwd then
          return p.cwd
        end
      end
    end
    local child = proc.child
    if type(child) == "table" and child.pid then
      local kids = rex.exec({ M.tool("pgrep"), "-P", tostring(child.pid) }, { timeout = 3 })
      for pid in (kids and kids.stdout or ""):gmatch("%d+") do
        local dir = process_cwd(pid)
        if dir then
          return dir
        end
      end
    end
  end
  error("Cannot tell which directory the focused terminal is in; have your shell report it with OSC 7")
end

-- The Git worktree root containing the focused terminal's directory.
function M.git_root(ctx)
  local dir = M.pane_dir(ctx)
  local out = M.run({ M.tool("git"), "-C", dir, "rev-parse", "--show-toplevel" }, { timeout = 5 },
    "git rev-parse in " .. dir)
  return (out:gsub("%s+$", ""))
end

-- Rex labels hold 128 bytes. Cut on a UTF-8 character boundary.
local function label(text)
  if #text > 128 then
    local cut = 125
    while cut > 0 and text:byte(cut + 1) and text:byte(cut + 1) >= 0x80 and text:byte(cut + 1) < 0xC0 do
      cut = cut - 1
    end
    text = text:sub(1, cut) .. "..."
  end
  return text
end

-- Open argv in a new tab of the current session. With close, the tab goes away
-- when the program exits successfully.
function M.window(ctx, title, argv, cwd, close)
  if not ctx.session_id then
    error("Run this from a Rex session so the new tab has somewhere to open")
  end
  local options = { shell = "none", login = false, command = argv }
  if cwd then
    options.cwd = cwd
  end
  if close then
    options.exit = { on_completion = true }
  end
  local created, err = rex.session.new_window {
    session_id = ctx.session_id,
    window_label = label(title),
    focus = true,
    layout = { block = { flavor = "com.superlogical.terminal.shell", label = label(title), options = options } },
  }
  if not created then
    error(err)
  end
  return created
end

-- Run a shell snippet in a new tab through the user's login shell, so EDITOR,
-- PAGER and PATH come from their own setup. Extra values arrive as $1, $2...
-- Snippets that run $EDITOR or $PAGER go through eval, because zsh does not
-- split an unquoted variable into words, and EDITOR="code -w" is common.
function M.shell_window(ctx, title, script, values, cwd, close)
  local shell = os.getenv("SHELL")
  if not shell or shell == "" then
    shell = "/bin/sh"
  end
  return M.window(ctx, title, M.append({ shell, "-l", "-c", script, "rawr" }, values or {}), cwd, close)
end

local opener
function M.open(target)
  if not opener then
    local uname = rex.exec({ "/usr/bin/uname", "-s" }, { timeout = 3 })
    if uname and uname.ok and uname.stdout:match("^Darwin") then
      opener = "/usr/bin/open"
    else
      opener = M.tool("xdg-open")
    end
  end
  M.run({ opener, target }, { timeout = 10 }, "open")
end

function M.open_url(url)
  if type(url) ~= "string" or not url:match("^https?://[^%s]+$") then
    error("not an HTTP(S) URL: " .. tostring(url))
  end
  M.open(url)
end

return M
