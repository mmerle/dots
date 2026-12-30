local NEW_BRANCH = ":new-branch"
local LIMIT = 2000

-- The Rex server starts with a bare PATH, so read the environment of the user's login shell once.
local login_env
local function env()
  if not login_env then
    local shell = os.getenv("SHELL") or "/bin/sh"
    local r = rex.exec({ shell, "-lc", 'printf "%s\\n%s" "$PATH" "$XDG_DATA_HOME"' })
    local path, data = (r and r.ok and r.stdout or ""):match("^([^\n]*)\n?(.*)$")
    login_env = { PATH = path ~= "" and path or os.getenv("PATH"), XDG_DATA_HOME = data ~= "" and data or nil }
  end
  return login_env
end

-- Runs argv and returns its output, or raises its error. Returns nil instead when allow_fail is set.
local function run(argv, cwd, allow_fail)
  local r, err = rex.exec(argv, { cwd = cwd, env = env() })
  if not r then error(err, 0) end
  if r.ok then return r.stdout end
  if allow_fail then return nil end
  local message = r.stderr:gsub("%s+$", "")
  error(message ~= "" and message or argv[1] .. " exited with status " .. r.code, 0)
end

-- Shows a picker or input, returning nil when cancelled.
local function ask(show, spec)
  local answer, reason, detail = show(spec)
  if answer == nil and reason ~= "cancelled" then error(spec.title .. ": " .. (detail or reason), 0) end
  return answer
end

local function basename(path)
  return path:match("([^/]+)/?$") or path
end

local function directories()
  local items = {}
  for path in run({ "zoxide", "query", "--list" }):gmatch("[^\n]+") do
    items[#items + 1] = { id = path, title = basename(path), subtitle = path, icon = "folder" }
    if #items == LIMIT then break end
  end
  return items
end

-- Returns the branch items with the current one first, and the current branch, or nil outside a repo.
local function branches(dir)
  local refs = run({ "git", "for-each-ref", "--sort=refname", "--format=%(HEAD) %(refname:lstrip=2)", "refs/heads/" }, dir, true)
  if not refs then return nil end

  local items, current = {}, nil
  for head, branch in refs:gmatch("([* ]) ([^\n]+)") do
    if #items == LIMIT then break end
    local item = { id = branch, title = branch, icon = "branch" }
    if head == "*" then
      current, item.detail = branch, "Current"
      table.insert(items, 1, item)
    else
      items[#items + 1] = item
    end
  end
  items[#items + 1] = { id = NEW_BRANCH, title = "New branch…", icon = "plus" }
  return items, current
end

-- Switches the checkout in place, creating the branch from HEAD when asked.
local function choose_branch(dir, name)
  local items, current = branches(dir)
  if not items then return true end

  local branch = ask(rex.ui.pick, { title = "Branch in " .. name, placeholder = "Switch this checkout in place", items = items })
  if branch == NEW_BRANCH then
    branch = ask(rex.ui.input, { title = "New branch in " .. name, placeholder = "Branch name (from current HEAD)", confirm = "Create branch" })
    if not branch then return false end
    run({ "git", "switch", "--no-overwrite-ignore", "--create", branch, "--" }, dir)
  elseif branch and branch ~= current then
    -- Skipping the current branch avoids running post-checkout hooks for nothing.
    run({ "git", "switch", "--no-guess", "--no-overwrite-ignore", "--", branch }, dir)
  end
  return branch ~= nil
end

rex.action{
  name = "new_project_session",
  title = "New Session in Project…",
  run = function(ctx)
    if not ctx.client_id then error("Run New Session in Project from a Rex app.", 0) end

    local dirs = directories()
    if #dirs == 0 then error("No zoxide directories yet.", 0) end
    local dir = ask(rex.ui.pick, { title = "New Session in Project", placeholder = "Filter zoxide directories", items = dirs })
    if not dir then return end

    local name = basename(dir)
    if not choose_branch(dir, name) then return end

    local session = assert(rex.call("session.create", {
      label = name,
      initial_windows = { {
        window_label = "shell",
        layout = rex.layout.block{ flavor = "com.superlogical.terminal.shell", options = { cwd = dir } },
      } },
    }))
    rex.client.queue("session.select", { session_id = session.session_id })
  end,
}

rex.bind("alt+cmd+n", "new_project_session")
