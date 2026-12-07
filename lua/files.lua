-- Project files and Git changes in the Rex command palette.
--
-- Two actions, both scoped to the Git repository the focused terminal is in:
--
--   files_changes  changed files (staged, worktree, untracked), then diff or edit
--   files_open     any tracked or untracked-but-not-ignored file, then edit
--
--   require("files")
--   rex.bind("cmd+alt+1", "files_open")
--   rex.bind("cmd+alt+4", "files_changes")
--
-- Files open in a new tab with your $EDITOR, through your login shell.
-- Diff and view tabs stay open after the pager exits, so a short diff that
-- fits on one screen (less -F) is still there to read; close them yourself.

local u = require("rawr_util")

local LIMIT = 2000 -- rex.ui.pick shows at most 2,000 items

local function split_nul(s)
  local out = {}
  for part in s:gmatch("([^%z]+)") do
    out[#out + 1] = part
  end
  return out
end

local function edit(ctx, root, path)
  return u.shell_window(ctx, "Edit " .. path, 'eval "exec ${EDITOR:-vi} -- \\"\\$1\\""', { path }, root, true)
end

local function diff(ctx, root, path, staged)
  local script = staged and 'git diff --cached -- "$1"' or 'git diff -- "$1"'
  return u.shell_window(ctx, (staged and "Staged diff " or "Diff ") .. path, script, { path }, root)
end

local function page(ctx, root, path)
  return u.shell_window(ctx, "View " .. path, 'eval "exec ${PAGER:-less} -- \\"\\$1\\""', { path }, root)
end

local function what_to_do(ctx, root, path, choices, preset)
  local action = preset
  if not action then
    action = rex.ui.pick { title = path, items = choices }
    if not action then
      return nil
    end
  end
  if action == "edit" then
    return edit(ctx, root, path)
  elseif action == "view" then
    return page(ctx, root, path)
  elseif action == "diff" then
    return diff(ctx, root, path, false)
  elseif action == "staged" then
    return diff(ctx, root, path, true)
  elseif action == "system" then
    u.open(root .. "/" .. path)
    return nil
  end
  error("unknown action " .. tostring(action))
end

rex.action {
  name = "files_changes",
  title = "Files: Changed Files…",
  category = "Files",
  keywords = "git status changes diff staged untracked modified",
  args = { path = "string?", action = "string?" },
  run = function(ctx, args)
    args = args or {}
    local root = u.git_root(ctx)
    local out = u.run({ u.tool("git"), "-C", root, "status", "--porcelain=v1", "-z", "--untracked-files=all" },
      { timeout = 10 }, "git status")

    -- Each record is "XY path"; a rename or copy is followed by its old path.
    local records, items, info = split_nul(out), {}, {}
    local i = 1
    while i <= #records do
      local record = records[i]
      local x, y, path = record:sub(1, 1), record:sub(2, 2), record:sub(4)
      if x == "R" or x == "C" then
        i = i + 1 -- skip the original name
      end
      local untracked = x == "?"
      local staged = not untracked and x ~= " "
      local worktree = not untracked and y ~= " "
      local where = untracked and "untracked" or (staged and worktree and "staged + worktree")
        or (staged and "staged") or "worktree"
      info[path] = { staged = staged, worktree = worktree, untracked = untracked,
        deleted = (x == "D" or y == "D") }
      if #items < LIMIT then
        items[#items + 1] = { id = path, title = path, subtitle = where, detail = x .. y, icon = "document" }
      end
      i = i + 1
    end

    local path = args.path
    if not path then
      if #items == 0 then
        error("No changes in " .. root)
      end
      path = rex.ui.pick { title = "Changed files", placeholder = "Filter " .. #items .. " changed files", items = items }
      if not path then
        return nil
      end
    end
    local file = info[path]
    if not file then
      error(path .. " has no changes")
    end

    local choices = {}
    if file.worktree then
      choices[#choices + 1] = { id = "diff", title = "Diff (worktree)", icon = "code" }
    end
    if file.staged then
      choices[#choices + 1] = { id = "staged", title = "Diff (staged)", icon = "code" }
    end
    if not file.deleted then
      u.append(choices, {
        { id = "edit", title = "Edit", icon = "document" },
        { id = "view", title = "View", icon = "document" },
        { id = "system", title = "Open with the system app", icon = "link" },
      })
    end
    return what_to_do(ctx, root, path, choices, args.action)
  end,
}

rex.action {
  name = "files_open",
  title = "Files: Open File…",
  category = "Files",
  keywords = "file open edit find project",
  args = { path = "string?", action = "string?" },
  run = function(ctx, args)
    args = args or {}
    local root = u.git_root(ctx)
    local out = u.run({ u.tool("git"), "-C", root, "ls-files", "-z", "--cached", "--others", "--exclude-standard" },
      { timeout = 10 }, "git ls-files")
    -- Tracked files deleted from the worktree are still listed; leave them out.
    local gone = {}
    local deleted = u.run({ u.tool("git"), "-C", root, "ls-files", "-z", "--deleted" }, { timeout = 10 },
      "git ls-files --deleted")
    for _, path in ipairs(split_nul(deleted)) do
      gone[path] = true
    end
    local paths, items, seen = split_nul(out), {}, {}
    for _, path in ipairs(paths) do
      if not seen[path] and not gone[path] then
        seen[path] = true
        if #items < LIMIT then
          local dir, name = path:match("^(.*)/([^/]+)$")
          items[#items + 1] = { id = path, title = name or path, subtitle = dir, icon = "document" }
        end
      end
    end

    local path = args.path
    if not path then
      if #items == 0 then
        error("No files in " .. root)
      end
      local title = "Open file"
      if #paths > LIMIT then
        title = "Open file (first " .. LIMIT .. " of " .. #paths .. ")"
      end
      path = rex.ui.pick { title = title, placeholder = "Filter by name or directory", items = items }
      if not path then
        return nil
      end
    end
    -- Only paths Git lists, so a crafted argument cannot reach outside the repo.
    if not seen[path] then
      error(path .. " is not in " .. root)
    end
    return what_to_do(ctx, root, path, {
      { id = "edit", title = "Edit", icon = "document" },
      { id = "view", title = "View", icon = "document" },
      { id = "system", title = "Open with the system app", icon = "link" },
    }, args.action)
  end,
}
