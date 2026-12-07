-- GitHub pull requests and issues in the Rex command palette.
--
-- Pick an open PR or issue of the repository the focused terminal is in,
-- then pick what to do with it. Needs `gh` signed in.
--
--   require("github")
--   rex.bind("cmd+alt+2", "github_pick")

local u = require("rawr_util")

local function gh(root, args, what)
  local out = u.run(u.append({ u.tool("gh") }, args), { cwd = root, timeout = 10 }, what)
  local decoded = rex.json.decode(out)
  if type(decoded) ~= "table" then
    error(what .. " returned malformed JSON")
  end
  return decoded
end

local function checkout(ctx, root, number)
  local dirty = u.run({ u.tool("git"), "-C", root, "status", "--porcelain", "--untracked-files=no" },
    { timeout = 5 }, "git status")
  if dirty ~= "" then
    error("The worktree has uncommitted changes; commit or stash them before checking out PR #" .. number)
  end
  -- In a tab rather than here: a fetch can outlast the action's 30 seconds,
  -- and gh's own messages are worth seeing.
  return u.window(ctx, "Checkout #" .. number, { u.tool("gh"), "pr", "checkout", tostring(number) }, root, true)
end

local function act(ctx, root, item, action)
  local n = tostring(item.number)
  if action == "web" then
    u.open_url(item.url)
  elseif action == "checkout" then
    return checkout(ctx, root, item.number)
  elseif action == "checks" then
    return u.window(ctx, "Checks #" .. n, { u.tool("gh"), "pr", "checks", n, "--watch" }, root)
  elseif action == "diff" then
    -- Diff and view tabs stay open after the pager exits (less -F quits at
    -- once on a short one), so there is always something to read.
    return u.shell_window(ctx, "Diff #" .. n, 'gh pr diff "$1"', { n }, root)
  elseif action == "view" then
    local kind = item.is_pr and "pr" or "issue"
    return u.shell_window(ctx, "#" .. n .. " " .. item.title, 'gh "$1" view "$2" --comments | eval "${PAGER:-less -R}"',
      { kind, n }, root)
  else
    error("unknown action " .. tostring(action) .. "; use web, view, checkout, checks or diff")
  end
end

rex.action {
  name = "github_pick",
  title = "GitHub: Pull Requests and Issues…",
  category = "GitHub",
  keywords = "github gh pr pull request issue checkout checks diff",
  args = { number = "string?", action = "string?" },
  run = function(ctx, args)
    args = args or {}
    local root = u.git_root(ctx)
    local prs = gh(root, { "pr", "list", "--limit", "200", "--json", "number,title,headRefName,author,isDraft,url" },
      "gh pr list")
    -- A repository with issues turned off fails this; still show its PRs.
    local ok, issues = pcall(gh, root, { "issue", "list", "--limit", "200", "--json", "number,title,author,labels,url" },
      "gh issue list")
    if not ok then
      issues = {}
    end

    local by_id, items = {}, {}
    for _, pr in ipairs(prs) do
      local id = tostring(pr.number)
      pr.is_pr = true
      by_id[id] = pr
      local who = pr.author and pr.author.login or ""
      items[#items + 1] = {
        id = id,
        title = "#" .. id .. " " .. pr.title,
        subtitle = (pr.isDraft and "draft · " or "") .. pr.headRefName .. " · " .. who,
        detail = "PR",
        icon = "branch",
      }
    end
    for _, issue in ipairs(issues) do
      local id = tostring(issue.number)
      by_id[id] = issue
      local labels = {}
      for _, l in ipairs(issue.labels or {}) do
        labels[#labels + 1] = l.name
      end
      local who = issue.author and issue.author.login or ""
      items[#items + 1] = {
        id = id,
        title = "#" .. id .. " " .. issue.title,
        subtitle = who .. (#labels > 0 and (" · " .. table.concat(labels, ", ")) or ""),
        detail = "Issue",
        icon = "tag",
      }
    end

    local id = args.number
    if not id then
      if #items == 0 then
        error("No open pull requests or issues in " .. root)
      end
      id = rex.ui.pick { title = "Pull requests and issues", placeholder = "Filter by number, title, branch or author",
        items = items }
      if not id then
        return nil
      end
    end
    local item = by_id[id]
    if not item then
      error("#" .. tostring(id) .. " is not an open pull request or issue")
    end

    local action = args.action
    if not action then
      local choices = {
        { id = "web", title = "Open in browser", icon = "globe", detail = item.url },
        { id = "view", title = "Read with comments", icon = "document" },
      }
      if item.is_pr then
        u.append(choices, {
          { id = "checkout", title = "Check out", icon = "branch", detail = "gh pr checkout " .. id },
          { id = "checks", title = "Watch checks", icon = "clock" },
          { id = "diff", title = "Show diff", icon = "code" },
        })
      end
      action = rex.ui.pick { title = "#" .. id .. " " .. item.title, items = choices }
      if not action then
        return nil
      end
    end
    return act(ctx, root, item, action)
  end,
}
