# baretail.nvim

Real-time file tailing with pattern highlighting for Neovim. Inspired by the [BareTail](https://www.baremetalsoft.com/baretail/) log viewer.

**Requires Neovim 0.10+**

## Features

- **Pattern highlighting** with automatic color assignment
- **Real-time file tailing** in a floating window (event-driven, not polling)
- **Buffer-local state** - watch multiple files simultaneously
- **Pattern persistence** - save patterns across sessions
- **Extmark-based highlighting** - survives window changes

## Installation

### lazy.nvim

```lua
{
  "robcsi/baretail.vim",
  opts = {},
}
```

### With custom options

```lua
{
  "robcsi/baretail.vim",
  opts = {
    float_width = 0.8,        -- 80% of screen width
    float_height = 0.4,       -- 40% of screen height
    float_border = "rounded", -- border style
    persist = true,           -- save patterns across sessions
    notify = true,            -- show notifications
    keys = {
      highlight = "<C-m>",    -- highlight word under cursor
      remove = "<C-S-m>",     -- remove word from highlights
      toggle = "<C-n>",       -- toggle all highlights
      tail = "<leader>bt",    -- toggle tailing
    },
  },
}
```

### Local development

```lua
{
  dir = "~/projects/baretail.vim",
  opts = {},
}
```

## Commands

| Command | Description |
|---------|-------------|
| `:BareTailHighlight <patterns>` | Add highlight patterns (space-separated) |
| `:BareTailRemove <pattern>` | Remove a single pattern (with tab completion) |
| `:BareTailToggle` | Toggle highlighting on/off |
| `:BareTailClear` | Clear all patterns for current buffer |
| `:BareTailList` | List current patterns |
| `:BareTailStart` | Start tailing current file in floating window |
| `:BareTailStop` | Stop tailing |
| `:BareTailFocus` | Focus the tail floating window |
| `:BareTailDeletePersistence` | Delete the persistence file |

## Default Keymaps

| Key | Action |
|-----|--------|
| `<C-m>` | Highlight word under cursor |
| `<C-S-m>` | Remove word from highlights |
| `<C-n>` | Toggle highlighting |
| `<leader>bt` | Toggle tailing |

### In floating tail window

| Key | Action |
|-----|--------|
| `q` | Close tail window |
| `<Esc>` | Return to previous window |

## Usage

### Basic highlighting

```vim
" Open a log file
:e /var/log/pacman.log

" Add patterns to highlight
:BareTailHighlight error warning upgraded

" Toggle highlights off/on
:BareTailToggle

" Remove a specific pattern
:BareTailRemove warning

" Clear all patterns
:BareTailClear
```

### File tailing

```vim
" Open a log file
:e /var/log/myapp.log

" Add patterns (optional)
:BareTailHighlight ERROR WARN

" Start tailing - opens floating window
:BareTailStart

" The floating window auto-scrolls as file changes
" Press 'q' to close or '<Esc>' to return to main buffer
```

### Live tailing example

```bash
# Terminal 1: Open Neovim
nvim /tmp/test.log

# In Neovim:
# :BareTailHighlight ERROR INFO
# :BareTailStart

# Terminal 2: Append to the log
echo "INFO: Service started" >> /tmp/test.log
echo "ERROR: Connection failed" >> /tmp/test.log
```

## Configuration Options

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `float_width` | number | 0.8 | Float width (0-1 for percentage, >1 for columns) |
| `float_height` | number | 0.4 | Float height (0-1 for percentage, >1 for rows) |
| `float_border` | string | "rounded" | Border style ("none", "single", "double", "rounded", etc.) |
| `colors` | string[] | 12 colors | Background colors for pattern highlighting |
| `keys` | table/false | see above | Keymaps, or `false` to disable all |
| `notify` | boolean | true | Show notifications |
| `persist` | boolean | false | Persist patterns to disk |
| `persist_path` | string | `stdpath("data")/baretail_patterns.json` | Persistence file location |

## How it works

- **Highlighting**: Uses Neovim extmarks (`nvim_buf_set_extmark`) which are buffer-local and survive window changes
- **File watching**: Uses libuv's `fs_event` for instant, event-driven updates (no polling)
- **Colors**: Auto-generates contrasting foreground (black/white) based on background luminance
- **State**: Each buffer maintains independent patterns and watcher

## License

MIT
