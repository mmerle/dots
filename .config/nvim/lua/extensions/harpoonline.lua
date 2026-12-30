-- ported from https://github.com/abeldekat/harpoonline (unmaintained), with the same options and formatters

---@class HarpoonlineData
---@field list_name string|nil the name of the current list, nil for the default list
---@field items HarpoonItem[] the items of the current list
---@field active_idx number|nil the mark of the current buffer

---@alias HarpoonlineFormatter fun(data: HarpoonlineData, opts: HarpoonlineConfig): string

local M = {}

---@class HarpoonlineConfig
local defaults = {
  icon = '󰛢', -- an empty string hides the icon
  default_list_name = '', -- display name for the default list
  ---@type 'default'|'short'
  formatter = 'default',
  formatter_opts = {
    default = {
      inactive = ' %s ',
      active = '[%s]',
      max_slots = 4, -- as many as there are select keymaps
      more = '…', -- shown when there are more marks than slots, empty to hide
    },
    short = {
      inner_separator = '|',
    },
  },
  ---@type HarpoonlineFormatter|nil
  custom_formatter = nil, -- replaces the builtin formatter
  ---@type fun()|nil
  on_update = nil, -- called when the line may have changed, e.g. to redraw the statusline
}

local config = vim.deepcopy(defaults)
local harpoon, list_name

local function header(data)
  local name = data.list_name or config.default_list_name
  return config.icon .. ((config.icon ~= '' and name ~= '') and ' ' or '') .. name
end

M.formatters = {
  -- "󰛢 [1] 2  3 …"
  default = function(data, opts)
    local o = opts.formatter_opts.default
    local fmt = function(idx) return data.active_idx == idx and o.active or o.inactive end
    local slots = {}
    for idx = 1, math.min(o.max_slots, #data.items) do
      slots[idx] = fmt(idx):format(idx)
    end
    if #data.items > o.max_slots and o.more ~= '' then
      local more = (data.active_idx or 0) > o.max_slots and o.active or o.inactive
      slots[#slots + 1] = more:format(o.more)
    end
    local head = header(data)
    return head .. (head == '' and '' or ' ') .. table.concat(slots)
  end,

  -- "󰛢 [2|5]": the current mark and the number of marks
  short = function(data, opts)
    local active = data.active_idx and (data.active_idx .. opts.formatter_opts.short.inner_separator) or ''
    return ('%s%s%s[%s%d]'):format(config.icon, config.icon == '' and '' or ' ', data.list_name or config.default_list_name, active, #data.items)
  end,
}

-- Items can contain holes after a removal (harpoon#555), so walk by index rather than ipairs.
local function active_idx(items)
  if vim.bo.buftype ~= '' then return end
  local file = vim.fn.expand('%:p:.')
  for idx = 1, #items do
    if items[idx] and items[idx].value == file then return idx end
  end
end

local function data()
  local items = harpoon:list(list_name).items
  return { list_name = list_name, items = items, active_idx = active_idx(items) }
end

---@param opts? HarpoonlineConfig
function M.setup(opts)
  vim.validate('opts', opts, 'table', true)
  local new = vim.tbl_deep_extend('force', vim.deepcopy(defaults), opts or {})
  vim.validate('icon', new.icon, 'string')
  vim.validate('default_list_name', new.default_list_name, 'string')
  vim.validate('formatter', new.formatter, function(v) return M.formatters[v] ~= nil end, "'default' or 'short'")
  vim.validate('custom_formatter', new.custom_formatter, 'function', true)
  vim.validate('on_update', new.on_update, 'function', true)
  config = new

  -- Calling setup again only changes the config.
  if harpoon then return end
  harpoon = require('harpoon')
  local update = function() if config.on_update then config.on_update() end end

  -- Marks can change without leaving the buffer, so listen for every kind of list change.
  local events = require('harpoon.extensions').event_names
  local handlers = {}
  for _, event in ipairs({ 'ADD', 'REMOVE', 'REPLACE', 'REORDER', 'LIST_CHANGE' }) do
    handlers[events[event]] = update
  end
  harpoon:extend(handlers)

  vim.api.nvim_create_autocmd('User', {
    group = vim.api.nvim_create_augroup('Harpoonline', {}),
    pattern = 'HarpoonSwitchedList',
    desc = 'Show the list that was switched to',
    callback = function(event)
      list_name = event.data
      update()
    end,
  })
end

-- Whether the current buffer has a mark, e.g. for extra highlighting
function M.is_buffer_harpooned()
  return harpoon ~= nil and active_idx(harpoon:list(list_name).items) ~= nil
end

---@return string
function M.format()
  if not harpoon then return '' end
  local formatter = config.custom_formatter or M.formatters[config.formatter]
  return formatter(data(), config)
end

return M
