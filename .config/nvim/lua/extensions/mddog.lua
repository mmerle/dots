-- Toggle an mddog preview split beside Neovim, in Rex or Ghostty.
local M = {}

local function run(cmd)
  local result = vim.system(cmd, { text = true }):wait()
  assert(result.code == 0, vim.trim(result.stderr))
  return vim.trim(result.stdout)
end

-- Ghostty has no CLI for splits, so it goes through AppleScript. argv keeps the command unquoted.
local function osascript(script, ...)
  return run({ 'osascript', '-e', 'on run argv\n' .. script .. '\nend run', ... })
end

local ghostty_split = [[
tell application "Ghostty"
  set t to focused terminal of selected tab of front window
  set c to new surface configuration
  set command of c to item 1 of argv
  set p to split t direction right with configuration c
  focus t
  return id of p
end tell]]

local ghostty_close = [[
tell application "Ghostty" to close (first terminal whose id is item 1 of argv)]]

-- open(file) returns a pane id; close(id) errors if the pane is already gone.
local terminals = {
  rex = {
    open = function(file)
      return run({ 'rex', 'split', '-b', vim.env.REX_BLOCK, '--focus=false', '--', 'mdd', file })
    end,
    close = function(id) run({ 'rex', 'block', 'close', id }) end,
  },
  ghostty = {
    open = function(file) return osascript(ghostty_split, 'mdd ' .. vim.fn.shellescape(file)) end,
    close = function(id) osascript(ghostty_close, id) end,
  },
}

local function terminal()
  if vim.env.REX_BLOCK then return terminals.rex end
  if vim.env.TERM_PROGRAM == 'ghostty' and not vim.env.TMUX then return terminals.ghostty end
end

local preview

function M.toggle()
  local file = vim.api.nvim_buf_get_name(0)
  local term = terminal()
  if file == '' or not term then
    return vim.notify('mddog: needs a saved file, in Rex or Ghostty', vim.log.levels.WARN)
  end

  local last = preview
  preview = nil
  if last and pcall(term.close, last.id) and last.file == file then return end

  vim.cmd('silent! update')
  local ok, id = pcall(term.open, file)
  if not ok then return vim.notify('mddog: ' .. id, vim.log.levels.ERROR) end
  preview = { id = id, file = file }
end

return M
