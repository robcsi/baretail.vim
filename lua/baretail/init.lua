-- baretail.nvim - Real-time file tailing with pattern highlighting for Neovim
-- Requires Neovim 0.10+

local M = {}

---@class BareTailPattern
---@field pattern string The regex pattern
---@field hl_group string Highlight group name
---@field color? string Custom background color

---@class BareTailConfig
---@field float_width? number Float window width (0-1 for %, >1 for cols)
---@field float_height? number Float window height (0-1 for %, >1 for rows)
---@field float_border? string|string[] Border style
---@field colors? string[] Background colors for auto-assignment
---@field keys? BareTailKeys|false Keymaps config, false to disable
---@field notify? boolean Show notifications (default: true)
---@field persist? boolean Persist patterns across sessions (default: false)
---@field persist_path? string Path for persistence file

---@class BareTailKeys
---@field highlight? string Key to highlight word under cursor
---@field remove? string Key to remove word under cursor from highlights
---@field toggle? string Key to toggle highlighting
---@field tail? string Key to toggle tailing current file

---@type BareTailConfig
local defaults = {
  float_width = 0.8,
  float_height = 0.4,
  float_border = "rounded",
  colors = {
    -- Semantic colors with good contrast
    "#a07041", "#4070a1", "#40a071", "#70a041",
    "#0070e1", "#007021", "#d4a00d", "#06287e",
    "#5b3675", "#4c8f2f", "#1060a1", "#a0b0c1",
  },
  keys = {
    highlight = "<C-m>",
    remove = "<C-S-m>",
    toggle = "<C-n>",
    tail = "<leader>bt",
  },
  notify = true,
  persist = false,
  persist_path = vim.fn.stdpath("data") .. "/baretail_patterns.json",
}

---@type BareTailConfig
M.config = vim.deepcopy(defaults)

-- Global state
local ns = vim.api.nvim_create_namespace("baretail")
local setup_done = false
local pattern_id = 0

---@class BareTailBufferState
---@field patterns table<string, BareTailPattern> pattern_text => pattern info
---@field enabled boolean
---@field watcher uv_fs_event_t|nil
---@field float_win integer|nil
---@field float_buf integer|nil

---@type table<integer, BareTailBufferState>
local buf_states = {}

-- Helpers

---@param msg string
---@param level? integer
local function notify(msg, level)
  if M.config.notify then
    vim.notify(msg, level or vim.log.levels.INFO, { title = "BareTail" })
  end
end

---@param color string hex color
---@return string "black" or "white"
local function contrast_fg(color)
  local hex = color:gsub("#", "")
  local r = tonumber(hex:sub(1, 2), 16) or 0
  local g = tonumber(hex:sub(3, 4), 16) or 0
  local b = tonumber(hex:sub(5, 6), 16) or 0
  -- Relative luminance
  local luminance = (0.299 * r + 0.587 * g + 0.114 * b) / 255
  return luminance > 0.5 and "black" or "white"
end

---@param bufnr integer
---@return BareTailBufferState
local function get_buf_state(bufnr)
  if not buf_states[bufnr] then
    buf_states[bufnr] = {
      patterns = {},
      enabled = true,
      watcher = nil,
      float_win = nil,
      float_buf = nil,
    }
  end
  return buf_states[bufnr]
end

---@return string
local function next_hl_group()
  pattern_id = pattern_id + 1
  return "BareTailHl" .. pattern_id
end

---@param bufnr integer
---@return string
local function next_color(bufnr)
  local state = get_buf_state(bufnr)
  local count = vim.tbl_count(state.patterns)
  local idx = (count % #M.config.colors) + 1
  return M.config.colors[idx]
end

-- Extmark-based highlighting

---@param bufnr integer
local function clear_extmarks(bufnr)
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return
  end
  vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
end

---@param bufnr integer
local function apply_extmarks(bufnr)
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return
  end

  local state = get_buf_state(bufnr)
  if not state.enabled or vim.tbl_isempty(state.patterns) then
    return
  end

  clear_extmarks(bufnr)

  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)

  for _, pat_info in pairs(state.patterns) do
    -- Ensure highlight group exists
    local bg = pat_info.color or M.config.colors[1]
    vim.api.nvim_set_hl(0, pat_info.hl_group, {
      fg = contrast_fg(bg),
      bg = bg,
      bold = true,
    })

    -- Find matches and add extmarks
    for lnum, line in ipairs(lines) do
      local start_idx = 1
      while true do
        local s, e = line:find(pat_info.pattern, start_idx)
        if not s then
          break
        end
        pcall(vim.api.nvim_buf_set_extmark, bufnr, ns, lnum - 1, s - 1, {
          end_col = e,
          hl_group = pat_info.hl_group,
          priority = 1000,
        })
        start_idx = e + 1
      end
    end
  end
end

-- Pattern management

---@param bufnr? integer
---@param pattern string
---@param color? string
function M.highlight(bufnr, pattern, color)
  bufnr = bufnr or vim.api.nvim_get_current_buf()

  if type(pattern) ~= "string" or pattern == "" then
    return
  end

  local state = get_buf_state(bufnr)

  -- Already exists?
  if state.patterns[pattern] then
    return
  end

  local hl_group = next_hl_group()
  local bg = color or next_color(bufnr)

  state.patterns[pattern] = {
    pattern = pattern,
    hl_group = hl_group,
    color = bg,
  }

  apply_extmarks(bufnr)

  if M.config.persist then
    M.save_patterns()
  end
end

---@param bufnr? integer
---@param pattern string
function M.remove(bufnr, pattern)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local state = get_buf_state(bufnr)

  local pat_info = state.patterns[pattern]
  if not pat_info then
    notify("Pattern not found: " .. pattern, vim.log.levels.WARN)
    return
  end

  -- Clear highlight group
  vim.api.nvim_set_hl(0, pat_info.hl_group, {})
  state.patterns[pattern] = nil

  apply_extmarks(bufnr)

  if M.config.persist then
    M.save_patterns()
  end
end

---@param bufnr? integer
function M.toggle(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local state = get_buf_state(bufnr)

  if vim.tbl_isempty(state.patterns) then
    notify("No patterns to toggle")
    return
  end

  state.enabled = not state.enabled

  if state.enabled then
    apply_extmarks(bufnr)
  else
    clear_extmarks(bufnr)
  end
end

---@param bufnr? integer
function M.clear(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local state = get_buf_state(bufnr)

  for _, pat_info in pairs(state.patterns) do
    vim.api.nvim_set_hl(0, pat_info.hl_group, {})
  end

  state.patterns = {}
  clear_extmarks(bufnr)

  if M.config.persist then
    M.save_patterns()
  end
end

---@param bufnr? integer
---@return string[]
function M.list(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local state = get_buf_state(bufnr)
  return vim.tbl_keys(state.patterns)
end

-- Persistence

function M.save_patterns()
  local data = {}
  for bufnr, state in pairs(buf_states) do
    if vim.api.nvim_buf_is_valid(bufnr) then
      local file = vim.api.nvim_buf_get_name(bufnr)
      if file ~= "" and not vim.tbl_isempty(state.patterns) then
        data[file] = {}
        for pattern, info in pairs(state.patterns) do
          table.insert(data[file], { pattern = pattern, color = info.color })
        end
      end
    end
  end

  local json = vim.json.encode(data)
  local f = io.open(M.config.persist_path, "w")
  if f then
    f:write(json)
    f:close()
  end
end

function M.load_patterns()
  local f = io.open(M.config.persist_path, "r")
  if not f then
    return
  end

  local content = f:read("*a")
  f:close()

  local ok, data = pcall(vim.json.decode, content)
  if not ok or type(data) ~= "table" then
    return
  end

  -- Store for later application when buffers are opened
  M._persisted_patterns = data
end

function M.delete_persistence()
  local path = M.config.persist_path
  if vim.uv.fs_stat(path) then
    os.remove(path)
    M._persisted_patterns = nil
    notify("Deleted " .. path)
  else
    notify("No persistence file found", vim.log.levels.WARN)
  end
end

---@param bufnr integer
local function apply_persisted_patterns(bufnr)
  if not M._persisted_patterns then
    return
  end

  local file = vim.api.nvim_buf_get_name(bufnr)
  local patterns = M._persisted_patterns[file]
  if not patterns then
    return
  end

  for _, p in ipairs(patterns) do
    M.highlight(bufnr, p.pattern, p.color)
  end
end

-- Floating window tail

---@param bufnr integer
---@return integer win, integer buf
local function create_float(bufnr)
  local width = M.config.float_width
  local height = M.config.float_height

  local screen_w = vim.o.columns
  local screen_h = vim.o.lines

  local win_w = width <= 1 and math.floor(screen_w * width) or width
  local win_h = height <= 1 and math.floor(screen_h * height) or height

  local row = screen_h - win_h - 3
  local col = math.floor((screen_w - win_w) / 2)

  local file = vim.api.nvim_buf_get_name(bufnr)
  local float_buf = vim.api.nvim_create_buf(false, true)

  vim.api.nvim_buf_set_name(float_buf, "baretail://" .. vim.fs.basename(file))
  vim.bo[float_buf].buftype = "nofile"
  vim.bo[float_buf].bufhidden = "wipe"
  vim.bo[float_buf].filetype = vim.bo[bufnr].filetype

  local float_win = vim.api.nvim_open_win(float_buf, true, {
    relative = "editor",
    width = win_w,
    height = win_h,
    row = row,
    col = col,
    style = "minimal",
    border = M.config.float_border,
    title = " BareTail: " .. vim.fs.basename(file) .. " ",
    title_pos = "center",
    focusable = true,
  })

  vim.wo[float_win].wrap = false
  vim.wo[float_win].cursorline = true

  -- Keymaps for float buffer
  vim.keymap.set("n", "q", function()
    M.stop_tail(bufnr)
  end, { buffer = float_buf, desc = "Close tail window" })

  vim.keymap.set("n", "<Esc>", function()
    vim.api.nvim_set_current_win(vim.fn.win_getid(vim.fn.winnr("#")))
  end, { buffer = float_buf, desc = "Return to previous window" })

  return float_win, float_buf
end

---@param bufnr integer
local function update_float(bufnr)
  local state = get_buf_state(bufnr)
  if not state.float_win or not vim.api.nvim_win_is_valid(state.float_win) then
    return
  end

  local file = vim.api.nvim_buf_get_name(bufnr)
  local lines = vim.fn.readfile(file)

  if state.float_buf and vim.api.nvim_buf_is_valid(state.float_buf) then
    vim.api.nvim_buf_set_lines(state.float_buf, 0, -1, false, lines)

    -- Apply patterns to float buffer
    if state.enabled and not vim.tbl_isempty(state.patterns) then
      vim.api.nvim_buf_clear_namespace(state.float_buf, ns, 0, -1)
      for _, pat_info in pairs(state.patterns) do
        for lnum, line in ipairs(lines) do
          local start_idx = 1
          while true do
            local s, e = line:find(pat_info.pattern, start_idx)
            if not s then
              break
            end
            pcall(vim.api.nvim_buf_set_extmark, state.float_buf, ns, lnum - 1, s - 1, {
              end_col = e,
              hl_group = pat_info.hl_group,
              priority = 1000,
            })
            start_idx = e + 1
          end
        end
      end
    end

    -- Scroll to bottom
    local line_count = vim.api.nvim_buf_line_count(state.float_buf)
    vim.api.nvim_win_set_cursor(state.float_win, { line_count, 0 })
  end
end

-- File watching with fs_event

---@param bufnr integer
local function start_watcher(bufnr)
  local state = get_buf_state(bufnr)
  local file = vim.api.nvim_buf_get_name(bufnr)

  if file == "" then
    notify("No file in buffer", vim.log.levels.WARN)
    return
  end

  -- Stop existing watcher
  if state.watcher then
    state.watcher:stop()
    state.watcher = nil
  end

  -- Create float
  state.float_win, state.float_buf = create_float(bufnr)
  update_float(bufnr)

  -- Start fs_event watcher
  state.watcher = vim.uv.new_fs_event()
  local flags = { watch_entry = false, stat = false, recursive = false }

  state.watcher:start(file, flags, vim.schedule_wrap(function(err, _, events)
    if err then
      notify("Watch error: " .. err, vim.log.levels.ERROR)
      M.stop_tail(bufnr)
      return
    end

    if events and (events.change or events.rename) then
      -- Check if file still exists
      if not vim.uv.fs_stat(file) then
        notify("File deleted: " .. vim.fs.basename(file), vim.log.levels.WARN)
        M.stop_tail(bufnr)
        return
      end
      update_float(bufnr)
    end
  end))

  notify("Tailing " .. vim.fs.basename(file))
end

---@param bufnr? integer
function M.start_tail(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  start_watcher(bufnr)
end

---@param bufnr? integer
function M.stop_tail(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local state = get_buf_state(bufnr)

  if state.watcher then
    state.watcher:stop()
    state.watcher = nil
  end

  if state.float_win and vim.api.nvim_win_is_valid(state.float_win) then
    vim.api.nvim_win_close(state.float_win, true)
  end
  state.float_win = nil
  state.float_buf = nil

  notify("Stopped tailing")
end

---@param bufnr? integer
function M.toggle_tail(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local state = get_buf_state(bufnr)

  if state.watcher then
    M.stop_tail(bufnr)
  else
    M.start_tail(bufnr)
  end
end

---@param bufnr? integer
---@return boolean
function M.is_tailing(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local state = buf_states[bufnr]
  return state ~= nil and state.watcher ~= nil
end

---@param bufnr? integer
function M.focus_tail(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local state = buf_states[bufnr]
  if state and state.float_win and vim.api.nvim_win_is_valid(state.float_win) then
    vim.api.nvim_set_current_win(state.float_win)
  else
    notify("No tail window open", vim.log.levels.WARN)
  end
end

---@param bufnr? integer
---@return table
function M.get_state(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local state = buf_states[bufnr]
  if not state then
    return { patterns = {}, enabled = false, tailing = false }
  end
  return {
    patterns = vim.tbl_keys(state.patterns),
    enabled = state.enabled,
    tailing = state.watcher ~= nil,
  }
end

-- Commands

local function create_commands()
  vim.api.nvim_create_user_command("BareTailHighlight", function(opts)
    for _, pattern in ipairs(opts.fargs) do
      M.highlight(nil, pattern)
    end
  end, {
    nargs = "+",
    desc = "Add highlight patterns",
  })

  vim.api.nvim_create_user_command("BareTailRemove", function(opts)
    M.remove(nil, opts.args)
  end, {
    nargs = 1,
    desc = "Remove a highlight pattern",
    complete = function()
      return M.list()
    end,
  })

  vim.api.nvim_create_user_command("BareTailToggle", function()
    M.toggle()
  end, { desc = "Toggle highlighting" })

  vim.api.nvim_create_user_command("BareTailClear", function()
    M.clear()
  end, { desc = "Clear all patterns" })

  vim.api.nvim_create_user_command("BareTailList", function()
    local patterns = M.list()
    if #patterns == 0 then
      notify("No patterns")
    else
      notify("Patterns: " .. table.concat(patterns, ", "))
    end
  end, { desc = "List all patterns" })

  vim.api.nvim_create_user_command("BareTailStart", function()
    M.start_tail()
  end, { desc = "Start tailing current file" })

  vim.api.nvim_create_user_command("BareTailStop", function()
    M.stop_tail()
  end, { desc = "Stop tailing" })

  vim.api.nvim_create_user_command("BareTailFocus", function()
    M.focus_tail()
  end, { desc = "Focus tail window" })

  vim.api.nvim_create_user_command("BareTailDeletePersistence", function()
    M.delete_persistence()
  end, { desc = "Delete persistence file" })
end

-- Keymaps

local function create_keymaps()
  local keys = M.config.keys
  if not keys then
    return
  end

  if keys.highlight then
    vim.keymap.set("n", keys.highlight, function()
      local word = vim.fn.expand("<cword>")
      if word ~= "" then
        M.highlight(nil, word)
      end
    end, { desc = "BareTail: Highlight word under cursor" })
  end

  if keys.remove then
    vim.keymap.set("n", keys.remove, function()
      local word = vim.fn.expand("<cword>")
      if word ~= "" then
        M.remove(nil, word)
      end
    end, { desc = "BareTail: Remove word from highlights" })
  end

  if keys.toggle then
    vim.keymap.set("n", keys.toggle, M.toggle, {
      silent = true,
      desc = "BareTail: Toggle highlighting",
    })
  end

  if keys.tail then
    vim.keymap.set("n", keys.tail, M.toggle_tail, {
      silent = true,
      desc = "BareTail: Toggle tailing",
    })
  end
end

-- Autocmds

local function create_autocmds()
  local group = vim.api.nvim_create_augroup("BareTail", { clear = true })

  -- Re-apply extmarks after buffer changes
  vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI" }, {
    group = group,
    callback = function(ev)
      local state = buf_states[ev.buf]
      if state and state.enabled and not vim.tbl_isempty(state.patterns) then
        vim.schedule(function()
          apply_extmarks(ev.buf)
        end)
      end
    end,
  })

  -- Apply persisted patterns when buffer is read
  vim.api.nvim_create_autocmd("BufReadPost", {
    group = group,
    callback = function(ev)
      if M.config.persist then
        apply_persisted_patterns(ev.buf)
      end
    end,
  })

  -- Cleanup on buffer delete
  vim.api.nvim_create_autocmd("BufDelete", {
    group = group,
    callback = function(ev)
      local state = buf_states[ev.buf]
      if state then
        if state.watcher then
          state.watcher:stop()
        end
        buf_states[ev.buf] = nil
      end
    end,
  })
end

---@param opts? BareTailConfig
function M.setup(opts)
  if setup_done then
    return
  end

  M.config = vim.tbl_deep_extend("force", defaults, opts or {})

  create_commands()
  create_keymaps()
  create_autocmds()

  if M.config.persist then
    M.load_patterns()
  end

  vim.g.baretail_configured = true
  setup_done = true
end

return M
