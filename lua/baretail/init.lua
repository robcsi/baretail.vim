-- baretail.nvim - Real-time file tailing with pattern highlighting for Neovim
-- Requires Neovim 0.10+

local M = {}

---@class BareTailConfig
---@field poll_interval? integer Polling interval in ms (default: 1000)
---@field fg_colors? string[] Foreground colors for highlights
---@field bg_colors? string[] Background colors for highlights
---@field keys? BareTailKeys|false Keymaps config, false to disable
---@field notify? boolean Show notifications (default: true)

---@class BareTailKeys
---@field highlight? string Key to highlight word under cursor
---@field toggle? string Key to toggle highlighting

---@type BareTailConfig
local defaults = {
  poll_interval = 1000,
  fg_colors = {
    "white", "white", "white", "white", "white", "white",
    "white", "white", "white", "white", "white", "white",
  },
  bg_colors = {
    "#a07041", "#4070a1", "#40a071", "#70a041", "#0070e1", "#007021",
    "#d4a00d", "#06287e", "#5b3675", "#4c8f2f", "#1060a1", "#a0b0c1",
  },
  keys = {
    highlight = "<C-m>",
    toggle = "<C-n>",
  },
  notify = true,
}

---@type BareTailConfig
M.config = vim.deepcopy(defaults)

---@class BareTailState
---@field patterns table<string, string> id => pattern mapping
---@field match_ids table<integer, integer[]> winid => match_id list
---@field highlights_enabled boolean
---@field current_id integer
---@field timer uv_timer_t|nil
---@field file_size integer|nil
---@field watched_file string|nil
---@field watched_bufnr integer|nil
---@field setup_done boolean

---@type BareTailState
local state = {
  patterns = {},
  match_ids = {},
  highlights_enabled = false,
  current_id = 0,
  timer = nil,
  file_size = nil,
  watched_file = nil,
  watched_bufnr = nil,
  setup_done = false,
}

---@return string
local function generate_id()
  state.current_id = state.current_id + 1
  return "BareTailHl" .. state.current_id
end

---@param msg string
---@param level? integer
local function notify(msg, level)
  if M.config.notify then
    vim.notify(msg, level or vim.log.levels.INFO, { title = "BareTail" })
  end
end

---@param path string
---@return integer|nil size in bytes, nil if file doesn't exist
local function get_file_size(path)
  local stat = vim.uv.fs_stat(path)
  return stat and stat.size or nil
end

---@param winid integer
local function clear_window_matches(winid)
  if not vim.api.nvim_win_is_valid(winid) then
    state.match_ids[winid] = nil
    return
  end

  local ids = state.match_ids[winid]
  if not ids then
    return
  end

  vim.api.nvim_win_call(winid, function()
    for _, id in ipairs(ids) do
      pcall(vim.fn.matchdelete, id)
    end
  end)
  state.match_ids[winid] = nil
end

local function clear_all_matches()
  for winid in pairs(state.match_ids) do
    clear_window_matches(winid)
  end
  state.match_ids = {}
end

---@param winid integer
local function apply_highlights_to_window(winid)
  if not vim.api.nvim_win_is_valid(winid) then
    return
  end

  clear_window_matches(winid)

  if vim.tbl_isempty(state.patterns) then
    return
  end

  local ids = {}
  local i = 0

  vim.api.nvim_win_call(winid, function()
    for hl_group, pattern in pairs(state.patterns) do
      local fg_idx = (i % #M.config.fg_colors) + 1
      local bg_idx = (i % #M.config.bg_colors) + 1

      -- Create highlight group
      vim.api.nvim_set_hl(0, hl_group, {
        fg = M.config.fg_colors[fg_idx],
        bg = M.config.bg_colors[bg_idx],
      })

      -- Add match (matchadd is window-local)
      local ok, match_id = pcall(vim.fn.matchadd, hl_group, pattern)
      if ok and match_id >= 0 then
        table.insert(ids, match_id)
      end
      i = i + 1
    end
  end)

  state.match_ids[winid] = ids
end

local function apply_highlights_to_all_windows()
  for _, winid in ipairs(vim.api.nvim_list_wins()) do
    apply_highlights_to_window(winid)
  end
end

---@param patterns string|string[]
function M.highlight(patterns)
  if type(patterns) == "string" then
    patterns = { patterns }
  end

  vim.validate({ patterns = { patterns, "table" } })

  local current_patterns = vim.tbl_values(state.patterns)

  for _, pattern in ipairs(patterns) do
    if type(pattern) == "string" and pattern ~= "" then
      if not vim.tbl_contains(current_patterns, pattern) then
        local id = generate_id()
        state.patterns[id] = pattern
      end
    end
  end

  apply_highlights_to_all_windows()
  state.highlights_enabled = true
end

function M.toggle()
  if vim.tbl_isempty(state.patterns) then
    notify("No patterns to toggle")
    return
  end

  if state.highlights_enabled then
    clear_all_matches()
    state.highlights_enabled = false
  else
    apply_highlights_to_all_windows()
    state.highlights_enabled = true
  end
end

local function update_preview()
  local file = state.watched_file
  if not file then
    return
  end

  -- Reload buffer if it exists
  local bufnr = state.watched_bufnr
  if bufnr and vim.api.nvim_buf_is_valid(bufnr) then
    vim.api.nvim_buf_call(bufnr, function()
      vim.cmd.edit({ bang = true })
    end)
  end

  -- Open in preview window
  vim.cmd.pedit(vim.fn.fnameescape(file))

  -- Navigate to end in preview window
  for _, winid in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_is_valid(winid) then
      local ok, is_preview = pcall(vim.api.nvim_get_option_value, "previewwindow", { win = winid })
      if ok and is_preview then
        vim.api.nvim_win_call(winid, function()
          vim.cmd.normal({ "G", bang = true })
          vim.cmd.normal({ "zz", bang = true })
        end)
        -- Apply highlights to preview window
        if state.highlights_enabled then
          apply_highlights_to_window(winid)
        end
        break
      end
    end
  end
end

local function on_timer()
  local file = state.watched_file
  if not file then
    return
  end

  local size = get_file_size(file)
  if not size then
    notify("Watched file no longer exists", vim.log.levels.WARN)
    M.stop()
    return
  end

  if size ~= state.file_size then
    state.file_size = size
    update_preview()
  end
end

function M.start()
  local bufnr = vim.api.nvim_get_current_buf()
  local file = vim.api.nvim_buf_get_name(bufnr)

  if file == "" then
    notify("No file in current buffer", vim.log.levels.WARN)
    return
  end

  -- Stop existing watch
  if state.timer then
    M.stop()
  end

  local size = get_file_size(file)
  if not size then
    notify("Cannot read file", vim.log.levels.ERROR)
    return
  end

  state.watched_file = file
  state.watched_bufnr = bufnr
  state.file_size = size

  state.timer = vim.uv.new_timer()
  state.timer:start(0, M.config.poll_interval, vim.schedule_wrap(on_timer))

  update_preview()

  local basename = vim.fs.basename(file)
  notify("Started watching " .. basename)
end

function M.stop()
  if not state.timer then
    return
  end

  state.timer:stop()
  state.timer:close()
  state.timer = nil
  state.file_size = nil

  local basename = state.watched_file and vim.fs.basename(state.watched_file) or "file"
  state.watched_file = nil
  state.watched_bufnr = nil

  notify("Stopped watching " .. basename)
end

---@return boolean
function M.is_watching()
  return state.timer ~= nil
end

function M.clear()
  clear_all_matches()
  -- Clear highlight groups
  for hl_group in pairs(state.patterns) do
    vim.api.nvim_set_hl(0, hl_group, {})
  end
  state.patterns = {}
  state.highlights_enabled = false
  state.current_id = 0
end

---@return table
function M.get_state()
  return vim.deepcopy({
    patterns = state.patterns,
    highlights_enabled = state.highlights_enabled,
    timer_active = state.timer ~= nil,
    watched_file = state.watched_file,
  })
end

local function create_commands()
  vim.api.nvim_create_user_command("BareTailHighlight", function(opts)
    M.highlight(opts.fargs)
  end, {
    nargs = "+",
    desc = "Highlight patterns in buffer",
  })

  vim.api.nvim_create_user_command("BareTailToggle", M.toggle, {
    desc = "Toggle BareTail highlighting",
  })

  vim.api.nvim_create_user_command("BareTailStart", M.start, {
    desc = "Start watching current file",
  })

  vim.api.nvim_create_user_command("BareTailStop", M.stop, {
    desc = "Stop watching file",
  })

  vim.api.nvim_create_user_command("BareTailClear", M.clear, {
    desc = "Clear all BareTail patterns",
  })
end

local function create_keymaps()
  local keys = M.config.keys
  if not keys then
    return
  end

  if keys.highlight then
    vim.keymap.set("n", keys.highlight, function()
      local word = vim.fn.expand("<cword>")
      if word ~= "" then
        M.highlight(word)
      end
    end, { desc = "BareTail: Highlight word under cursor" })
  end

  if keys.toggle then
    vim.keymap.set("n", keys.toggle, M.toggle, {
      silent = true,
      desc = "BareTail: Toggle highlighting",
    })
  end
end

local function create_autocmds()
  local group = vim.api.nvim_create_augroup("BareTail", { clear = true })

  -- Apply highlights to new windows
  vim.api.nvim_create_autocmd("WinNew", {
    group = group,
    callback = function()
      if state.highlights_enabled and not vim.tbl_isempty(state.patterns) then
        vim.schedule(function()
          local winid = vim.api.nvim_get_current_win()
          apply_highlights_to_window(winid)
        end)
      end
    end,
  })

  -- Clean up when windows close
  vim.api.nvim_create_autocmd("WinClosed", {
    group = group,
    callback = function(ev)
      local winid = tonumber(ev.match)
      if winid then
        state.match_ids[winid] = nil
      end
    end,
  })
end

---@param opts? BareTailConfig
function M.setup(opts)
  if state.setup_done then
    return
  end

  M.config = vim.tbl_deep_extend("force", defaults, opts or {})

  create_commands()
  create_keymaps()
  create_autocmds()

  vim.g.baretail_configured = true
  state.setup_done = true
end

return M
