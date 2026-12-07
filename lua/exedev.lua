-- exe.dev VM picker for the Rex command palette.
--
-- List your exe.dev VMs, pick one, then pick what to do with it: SSH in a
-- new tab, or open one of its web URLs. It runs `ssh exe.dev ls --json`
-- with rex.exec and asks with rex.ui.pick.
--
--   require("exedev")
--   rex.bind("cmd+alt+3", "exedev_pick")
--
-- It honours EXE_HOST and EXE_SSH_KEY, read from the Rex server's
-- environment rather than your shell's.

local u = require("rawr_util")
local append = u.append
local SSH = "/usr/bin/ssh"

local VM_NAME = "^[a-z0-9][a-z0-9%-]*$"
local DESTINATION = "^[%w_][%w_%.%+@:%[%]%-]*$"

local function ssh_options()
  local options = { "-o", "ConnectTimeout=15" }
  local key = os.getenv("EXE_SSH_KEY")
  if key and key ~= "" then
    local home = os.getenv("HOME") or ""
    if key == "~" then
      key = home
    elseif key:sub(1, 2) == "~/" then
      key = home .. key:sub(2)
    end
    for _, v in ipairs({ "-i", key, "-o", "IdentitiesOnly=yes" }) do
      options[#options + 1] = v
    end
  end
  return options
end

local function list_vms()
  local host = os.getenv("EXE_HOST")
  if not host or host == "" then
    host = "exe.dev"
  end
  if not host:match(DESTINATION) then
    error("EXE_HOST is not a valid SSH destination")
  end
  local argv = append(append({ SSH, "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=accept-new" }, ssh_options()), { host, "ls", "--json" })
  local result, err = rex.exec(argv, { timeout = 25 })
  if not result then
    error("cannot run ssh: " .. tostring(err))
  end
  if result.timed_out then
    error("exe.dev did not answer within 25 seconds")
  end
  if not result.ok then
    error("cannot reach exe.dev; check the SSH key or agent (ssh-add). " .. (result.stderr or ""))
  end
  local decoded = rex.json.decode(result.stdout)
  if type(decoded) ~= "table" then
    error("exe.dev ls returned an unexpected response; expected an object with vms")
  end
  if decoded.error and decoded.error ~= "" and decoded.error ~= false then
    error("exe.dev rejected the request: " .. tostring(decoded.error))
  end
  if type(decoded.vms) ~= "table" then
    error("exe.dev ls returned an unexpected response; expected a vms array")
  end
  local vms, seen = {}, {}
  for _, vm in ipairs(decoded.vms) do
    local name = vm.vm_name
    if type(name) ~= "string" or not name:match(VM_NAME) then
      error("exe.dev ls returned an invalid VM name")
    end
    if seen[name] then
      error("exe.dev ls returned duplicate VM names")
    end
    seen[name] = true
    vms[#vms + 1] = vm
  end
  return vms
end

local function ssh_window(ctx, vm)
  local destination = vm.ssh_dest
  if not destination or destination == "" then
    destination = vm.vm_name .. ".exe.xyz"
  end
  if not destination:match(DESTINATION) then
    error("exe.dev returned an invalid SSH destination for " .. vm.vm_name)
  end
  local argv = append(append({ SSH, "-o", "StrictHostKeyChecking=accept-new" }, ssh_options()), { destination })
  return u.window(ctx, "VM · " .. vm.vm_name, argv)
end

rex.action {
  name = "exedev_pick",
  title = "exe.dev: Open VM…",
  category = "exe.dev",
  keywords = "exe exedev vm ssh machine shelley",
  args = { vm = "string?", action = "string?" },
  run = function(ctx, args)
    local vms = list_vms()
    local by_name = {}
    for _, vm in ipairs(vms) do
      by_name[vm.vm_name] = vm
    end

    local name = args and args.vm
    if not name then
      local items = {}
      for _, vm in ipairs(vms) do
        items[#items + 1] = {
          id = vm.vm_name,
          title = vm.vm_name,
          subtitle = vm.ssh_dest,
          detail = vm.status,
          icon = "server",
        }
      end
      if #items == 0 then
        error("No exe.dev VMs found")
      end
      name = rex.ui.pick { title = "exe.dev VM", placeholder = "Filter VMs", items = items }
      if not name then
        return nil -- cancelled, timed out or no app to ask: nothing to do
      end
    end
    local vm = by_name[name]
    if not vm then
      error("VM " .. tostring(name) .. " was not found")
    end

    local choices = { { id = "ssh", title = "SSH in a new tab", icon = "terminal", detail = vm.ssh_dest } }
    local urls = { web = vm.https_url, shelley = vm.shelley_url, terminal = vm.terminal_url }
    if urls.web and urls.web ~= "" then
      choices[#choices + 1] = { id = "web", title = "Open website", icon = "globe", detail = urls.web }
    end
    if urls.shelley and urls.shelley ~= "" then
      choices[#choices + 1] = { id = "shelley", title = "Open Shelley", icon = "code", detail = urls.shelley }
    end
    if urls.terminal and urls.terminal ~= "" then
      choices[#choices + 1] = { id = "terminal", title = "Open web terminal", icon = "link", detail = urls.terminal }
    end

    local action = args and args.action
    if not action then
      action = rex.ui.pick { title = vm.vm_name, placeholder = vm.status, items = choices }
      if not action then
        return nil
      end
    end
    if action == "ssh" then
      return ssh_window(ctx, vm)
    end
    if urls[action] and urls[action] ~= "" then
      u.open_url(urls[action])
      return nil
    end
    error("unknown action " .. tostring(action) .. "; use ssh, web, shelley or terminal")
  end,
}
