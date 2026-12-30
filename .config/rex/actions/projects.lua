local NEW_BRANCH = ":new-branch"

local function exec(argv, opts)
  local result, err = rex.exec(argv, opts)
  if not result then error(err, 0) end
  return result
end

local function output(result, command)
  if result.ok then return result.stdout end
  local message = result.stderr:gsub("%s+$", "")
  if message == "" then message = command .. " exited with status " .. result.code end
  error(message, 0)
end

local function prompt(show, spec)
  local answer, reason, detail = show(spec)
  if answer == nil and reason ~= "cancelled" then
    error(spec.title .. ": " .. (detail or reason), 0)
  end
  return answer
end

local function basename(path)
  return path:match("([^/]+)/?$") or path
end

local function directories()
  local items = {}
  local opts = { env = { XDG_DATA_HOME = os.getenv("XDG_DATA_HOME") or os.getenv("HOME") .. "/.local/share" } }
  local result, err = rex.exec({ "zoxide", "query", "--list" }, opts)
  -- The macOS Rex server can start without the Homebrew path that Fish adds.
  if not result then result, err = rex.exec({ "/opt/homebrew/bin/zoxide", "query", "--list" }, opts) end
  if not result then error(err, 0) end
  local paths = output(result, "zoxide query")
  for path in paths:gmatch("[^\n]+") do
    items[#items + 1] = { id = path, title = basename(path), subtitle = path, icon = "folder" }
    if #items == 2000 then break end
  end
  return items
end

local function branches(dir)
  local probe = exec({ "git", "rev-parse", "--is-inside-work-tree" }, { cwd = dir, env = { LC_ALL = "C" } })
  if not probe.ok and probe.stderr:find("fatal: not a git repository", 1, true) then return nil end
  if not output(probe, "git rev-parse"):match("^true%s*$") then return nil end

  local refs = output(exec({
    "git", "for-each-ref", "--sort=refname", "--format=%(HEAD) %(refname:lstrip=2)", "refs/heads/",
  }, { cwd = dir }), "git for-each-ref")
  local items = {}
  for head, branch in refs:gmatch("([* ]) ([^\n]+)") do
    local item = { id = branch, title = branch, icon = "branch" }
    if head == "*" then
      item.detail = "Current"
      table.insert(items, 1, item)
    else
      items[#items + 1] = item
    end
  end
  for i = #items, 2000, -1 do items[i] = nil end
  items[#items + 1] = { id = NEW_BRANCH, title = "New branch…", icon = "plus" }
  return items
end

local function switch_branch(dir, branch)
  local opts = { cwd = dir }
  local head = exec({ "git", "symbolic-ref", "--quiet", "HEAD" }, opts)
  -- Git runs post-checkout hooks even when switching to the current branch.
  if head.code ~= 1 then
    local ref = output(head, "git symbolic-ref"):gsub("\n$", "")
    if ref == "refs/heads/" .. branch then return end
  end
  output(exec({ "git", "switch", "--no-guess", "--no-overwrite-ignore", "--", branch }, opts), "git switch")
end

rex.action{
  name = "new_project_session",
  title = "New Session in Project…",
  run = function(ctx)
    if not (rex.ui and rex.ui.pick) then error("Project picker requires a newer Rex server.", 0) end
    if not ctx.client_id then error("Run New Session in Project from a Rex app.", 0) end

    local dirs = directories()
    if #dirs == 0 then error("No zoxide directories yet. Visit a directory in Fish first.", 0) end
    local dir = prompt(rex.ui.pick, { title = "New Session in Project", placeholder = "Filter zoxide directories", items = dirs })
    if not dir then return end

    local name = basename(dir)
    local refs = branches(dir)
    if refs then
      local branch = prompt(rex.ui.pick, {
        title = "Branch in " .. name,
        placeholder = "Switch this checkout in place",
        items = refs,
      })
      if not branch then return end
      if branch == NEW_BRANCH then
        local new_branch = prompt(rex.ui.input, {
          title = "New branch in " .. name,
          placeholder = "Branch name (from current HEAD)",
          confirm = "Create branch",
        })
        if new_branch == nil then return end
        output(exec({ "git", "switch", "--no-overwrite-ignore", "--create", new_branch, "--" }, { cwd = dir }), "git switch")
      else
        switch_branch(dir, branch)
      end
    end

    local session = assert(rex.call("session.create", {
      label = name,
      initial_windows = { {
        window_label = "shell",
        layout = rex.layout.block{
          flavor = "com.superlogical.terminal.shell",
          options = { cwd = dir },
        },
      } },
    }))
    rex.client.queue("session.select", { session_id = session.session_id })
  end,
}

rex.bind("alt+cmd+n", "new_project_session")
