-- ============================================================================
-- Rex Configuration (~/.config/rex/init.lua -> ~/Dotfiles/rex/init.lua)
-- ============================================================================

local home = os.getenv("HOME") or ""
local scratchpad_default_dir = home .. "/Environment"

-- ============================================================================
-- Helpers
-- ============================================================================

local function scan_dirs(base_path, category, icon, seen)
  local items = {}
  local res = rex.exec({ "find", base_path, "-mindepth", "1", "-maxdepth", "1", "-type", "d" }, { stderr = false })
  if res and res.ok then
    for path in res.stdout:gmatch("[^\r\n]+") do
      local name = path:match("([^/]+)$")
      if name and not name:match("^%.") and not seen[path] then
        seen[path] = true
        local short_path = path:gsub("^" .. home, "~")
        table.insert(items, {
          id       = path,
          title    = name,
          subtitle = short_path,
          icon     = icon or "code",
          detail   = category,
        })
      end
    end
  end
  return items
end

local function active_window_view(session_id)
  local view, err = rex.session.view{ session_id = session_id }
  if not view then return nil, nil, err end
  for _, win in ipairs(view.windows or {}) do
    if win.window_id == view.active_window_id then
      return view, win, nil
    end
  end
  return view, (view.windows or {})[1], nil
end

local function floating_layers(win)
  local layers = {}
  for _, layer in ipairs((win and win.layers) or {}) do
    if layer.kind == "floating" then
      table.insert(layers, layer)
    end
  end
  return layers
end

local function layer_summary(layer)
  local names = {}
  for _, blk in ipairs(layer.blocks or {}) do
    table.insert(names, blk.label or blk.flavor or "pane")
  end
  if #names == 0 then return "empty layer" end
  return table.concat(names, " + ")
end

local function format_bounds(b)
  if type(b) ~= "table" then return "" end
  local x = b[1] or b.x or 0
  local y = b[2] or b.y or 0
  local w = b[3] or b.w or 0
  local h = b[4] or b.h or 0
  return string.format("%.0f%%×%.0f%% @ (%.0f%%,%.0f%%)", w * 100, h * 100, x * 100, y * 100)
end

local function pane_cwd(block_id)
  if block_id then
    local proc = rex.block.call("com.superlogical.terminal", "process", { block_id = block_id })
    if proc and proc.foreground and proc.foreground.cwd then
      return proc.foreground.cwd
    end
    local pwd_res = rex.block.call("com.superlogical.terminal", "pwd", { block_id = block_id })
    if pwd_res and pwd_res.pwd and not pwd_res.pwd:match("^file://") then
      return pwd_res.pwd
    end
  end
  return home
end

local function layer_has_block_label(layer, target_label)
  for _, blk in ipairs(layer.blocks or {}) do
    if blk.label == target_label then return true end
  end
  return false
end

local BOUNDS_PRESETS = {
  { id = "center", title = "Center Focus",     subtitle = "Balanced floating workspace",       icon = "terminal", detail = "76%×76%", bounds = { 0.12, 0.12, 0.76, 0.76 } },
  { id = "pip",    title = "Top-Right PiP",    subtitle = "Compact corner monitor / logs",     icon = "clock",    detail = "44%×42%", bounds = { 0.54, 0.04, 0.44, 0.42 } },
  { id = "drawer", title = "Bottom Drawer",    subtitle = "Full-width bottom command drawer",  icon = "terminal", detail = "92%×40%", bounds = { 0.04, 0.56, 0.92, 0.40 } },
  { id = "left",   title = "Left Half Float",  subtitle = "Left overlay column",               icon = "folder",   detail = "47%×92%", bounds = { 0.02, 0.04, 0.47, 0.92 } },
  { id = "right",  title = "Right Half Float", subtitle = "Right overlay column",              icon = "code",     detail = "47%×92%", bounds = { 0.51, 0.04, 0.47, 0.92 } },
  { id = "wide",   title = "Wide Banner",      subtitle = "Centered wide strip",               icon = "globe",    detail = "84%×60%", bounds = { 0.08, 0.20, 0.84, 0.60 } },
}

local function find_preset(id)
  for _, p in ipairs(BOUNDS_PRESETS) do
    if p.id == id then return p end
  end
  return nil
end

-- ============================================================================
-- 1. Project Switcher (rex.ui.pick + Neovim / Shell Split)
-- ============================================================================
rex.action{
  name        = "open_project",
  title       = "Projects: Switch Workspace",
  description = "Fuzzy-search projects in ~/Environment and open Neovim + Terminal split",
  category    = "Workspaces",
  run         = function(ctx, args)
    local items = {}
    local seen = {}
    local roots = {
      { path = home .. "/Environment/projects",     cat = "project", icon = "code" },
      { path = home .. "/Environment/dev/projects", cat = "project", icon = "code" },
      { path = home .. "/Environment/repos",        cat = "repo",    icon = "folder" },
    }

    for _, root in ipairs(roots) do
      for _, it in ipairs(scan_dirs(root.path, root.cat, root.icon, seen)) do
        table.insert(items, it)
      end
    end

    table.sort(items, function(a, b) return a.title:lower() < b.title:lower() end)

    if #items == 0 then
      rex.log("warn", "No workspace directories found in ~/Environment")
      return
    end

    local chosen_dir = rex.ui.pick{
      title       = "Select Workspace",
      placeholder = "Filter projects or repos…",
      items       = items,
    }
    if not chosen_dir then return end

    local project_name = chosen_dir:match("([^/]+)$") or "project"
    local _, err = rex.session.new_window{
      window_label = project_name,
      layout = rex.layout.vertical(0.75,
        rex.layout.block{
          flavor  = "com.superlogical.terminal.shell",
          options = { cwd = chosen_dir, command = { "nvim" } },
        },
        rex.layout.block{
          flavor  = "com.superlogical.terminal.shell",
          options = { cwd = chosen_dir, env = { REX_NO_TMUX = "1" } },
        }
      ),
    }
    if err then
      rex.log("error", "Failed to create project window: " .. tostring(err))
    end
  end,
}

-- ============================================================================
-- 2. Floating Layers: Scratchpad Toggle
-- ============================================================================
rex.action{
  name        = "toggle_scratchpad",
  title       = "Floating: Toggle Scratchpad",
  description = "Show, hide, or create a persistent floating shell in the active tab",
  category    = "Floating",
  run         = function(ctx, args)
    local _, win, err = active_window_view(ctx.session_id)
    if not win then
      rex.log("warn", "toggle_scratchpad: " .. tostring(err))
      return
    end

    for _, layer in ipairs(floating_layers(win)) do
      if layer_has_block_label(layer, "scratchpad") then
        if layer.state == "minimized" then
          rex.session.set_layer_state{
            session_id = ctx.session_id,
            layer_id   = layer.layer_id,
            state      = "normal",
            focus      = true,
          }
        else
          rex.session.set_layer_state{
            session_id = ctx.session_id,
            layer_id   = layer.layer_id,
            state      = "minimized",
          }
        end
        return
      end
    end

    local cwd = home
    local dir_check = rex.exec({ "test", "-d", scratchpad_default_dir })
    if dir_check and dir_check.ok then
      cwd = scratchpad_default_dir
    end
    local _, create_err = rex.session.new_layer{
      session_id = ctx.session_id,
      window_id  = win.window_id,
      bounds     = { 0.12, 0.12, 0.76, 0.72 },
      focus      = true,
      layout     = rex.layout.block{
        flavor  = "com.superlogical.terminal.shell",
        label   = "scratchpad",
        options = {
          cwd = cwd,
          env = { REX_NO_TMUX = "1" },
        },
      },
    }
    if create_err then
      rex.log("error", "toggle_scratchpad: " .. tostring(create_err))
    end
  end,
}

-- ============================================================================
-- 3. Floating Layers + Custom UI: Launch Tool or Any Command
-- ============================================================================
rex.action{
  name        = "floating_launcher",
  title       = "Floating: Launch Tool or Command…",
  description = "Pick a tool or type any shell command to run in a floating pane",
  category    = "Floating",
  run         = function(ctx, args)
    local _, win = active_window_view(ctx.session_id)
    if not win then return end
    local cwd = pane_cwd(ctx.block_id or win.focused_block_id)

    local choice = rex.ui.pick{
      title       = "Launch in Floating Layer",
      placeholder = "Pick a preset or type any command (e.g. htop, python3, git log)…",
      allow_other = true,
      items       = {
        { id = "shell",   title = "Floating Shell",       subtitle = cwd,                                    icon = "terminal", detail = "zsh" },
        { id = "lazygit", title = "Lazygit",              subtitle = "Git TUI in current directory",         icon = "branch",   detail = "lazygit" },
        { id = "btop",    title = "System Monitor",       subtitle = "CPU, memory & process monitor",        icon = "gear",     detail = "btop" },
        { id = "nvim",    title = "Neovim",               subtitle = "Floating editor in current directory", icon = "code",     detail = "nvim" },
        { id = "split",   title = "Floating Split",       subtitle = "Neovim (top) + Shell (bottom)",        icon = "package",  detail = "2 panes" },
      },
    }
    if not choice then return end

    local layout
    local bounds = { 0.10, 0.10, 0.80, 0.78 }

    if type(choice) == "table" and choice.text and choice.text ~= "" then
      local cmd_text = choice.text
      layout = rex.layout.block{
        flavor  = "com.superlogical.terminal.shell",
        label   = cmd_text,
        options = {
          cwd           = cwd,
          env           = { REX_NO_TMUX = "1" },
          initial_input = cmd_text .. "\r",
        },
      }
    elseif choice == "shell" then
      layout = rex.layout.block{
        flavor  = "com.superlogical.terminal.shell",
        label   = "float-shell",
        options = { cwd = cwd, env = { REX_NO_TMUX = "1" } },
      }
    elseif choice == "lazygit" then
      layout = rex.layout.block{
        flavor  = "com.superlogical.terminal.shell",
        label   = "lazygit",
        options = { cwd = cwd, command = { "lazygit" } },
      }
    elseif choice == "btop" then
      layout = rex.layout.block{
        flavor  = "com.superlogical.terminal.shell",
        label   = "btop",
        options = { cwd = cwd, command = { "btop" } },
      }
    elseif choice == "nvim" then
      layout = rex.layout.block{
        flavor  = "com.superlogical.terminal.shell",
        label   = "nvim",
        options = { cwd = cwd, command = { "nvim" } },
      }
    elseif choice == "split" then
      layout = rex.layout.vertical(0.70,
        rex.layout.block{
          flavor  = "com.superlogical.terminal.shell",
          label   = "nvim",
          options = { cwd = cwd, command = { "nvim" } },
        },
        rex.layout.block{
          flavor  = "com.superlogical.terminal.shell",
          label   = "shell",
          options = { cwd = cwd, env = { REX_NO_TMUX = "1" } },
        }
      )
    else
      return
    end

    local _, err = rex.session.new_layer{
      session_id = ctx.session_id,
      window_id  = win.window_id,
      bounds     = bounds,
      focus      = true,
      layout     = layout,
    }
    if err then
      rex.log("error", "floating_launcher: " .. tostring(err))
    end
  end,
}

-- ============================================================================
-- 4. Floating Layers: Snap / Resize Preset
-- ============================================================================
rex.action{
  name        = "floating_snap",
  title       = "Floating: Snap / Resize Layer…",
  description = "Move and resize a floating layer (or float the focused pane) to a preset",
  category    = "Floating",
  run         = function(ctx, args)
    local _, win = active_window_view(ctx.session_id)
    if not win then return end

    local focused_id = ctx.block_id or win.focused_block_id
    local target_layer_id = nil
    local floats = floating_layers(win)

    for _, layer in ipairs(floats) do
      for _, blk in ipairs(layer.blocks or {}) do
        if blk.block_id == focused_id then
          target_layer_id = layer.layer_id
          break
        end
      end
      if target_layer_id then break end
    end

    if not target_layer_id and #floats == 1 then
      target_layer_id = floats[1].layer_id
    elseif not target_layer_id and #floats > 1 then
      local layer_items = {}
      if focused_id then
        table.insert(layer_items, {
          id       = "__float_focused__",
          title    = "Float Current Focused Pane",
          subtitle = "Pop focused tiled pane into a floating layer",
          icon     = "plus",
        })
      end
      for _, layer in ipairs(floats) do
        table.insert(layer_items, {
          id       = layer.layer_id,
          title    = layer_summary(layer),
          subtitle = format_bounds(layer.bounds),
          icon     = "terminal",
          detail   = layer.state == "minimized" and "minimized" or "visible",
        })
      end
      local picked = rex.ui.pick{ title = "Choose Layer to Snap", items = layer_items }
      if not picked then return end
      if picked ~= "__float_focused__" then
        target_layer_id = picked
      end
    end

    local preset_id = rex.ui.pick{
      title       = "Snap Floating Layer",
      placeholder = "Choose position & size…",
      items       = BOUNDS_PRESETS,
    }
    if not preset_id then return end
    local preset = find_preset(preset_id)
    if not preset then return end

    if not target_layer_id then
      if not focused_id then return end
      local res, err = rex.session.float_block{
        session_id = ctx.session_id,
        block_id   = focused_id,
        bounds     = preset.bounds,
      }
      if not res then
        rex.log("error", "floating_snap float_block: " .. tostring(err))
      end
      return
    end

    rex.session.resize_layer{
      session_id = ctx.session_id,
      layer_id   = target_layer_id,
      bounds     = preset.bounds,
    }
    rex.session.set_layer_state{
      session_id = ctx.session_id,
      layer_id   = target_layer_id,
      state      = "normal",
      focus      = true,
    }
  end,
}

-- ============================================================================
-- 5. Floating Layers: Switcher & Multi-Select Close
-- ============================================================================
rex.action{
  name        = "floating_manager",
  title       = "Floating: Manage / Close Layers…",
  description = "Focus, restore, minimize, or multi-select close floating layers",
  category    = "Floating",
  run         = function(ctx, args)
    local _, win = active_window_view(ctx.session_id)
    if not win then return end

    local floats = floating_layers(win)
    local items = {}
    for _, layer in ipairs(floats) do
      local status = (layer.state == "minimized") and "minimized" or "visible"
      table.insert(items, {
        id       = layer.layer_id,
        title    = layer_summary(layer),
        subtitle = format_bounds(layer.bounds),
        icon     = "terminal",
        detail   = status,
      })
    end

    table.insert(items, { id = "__new__",   title = "New Floating Shell",       subtitle = "Open a new floating terminal",            icon = "plus" })
    if #floats > 0 then
      table.insert(items, { id = "__min__",   title = "Minimize All Floating",    subtitle = "Hide all floating layers in this tab",    icon = "clock" })
      table.insert(items, { id = "__close__", title = "Close Floating Layers…",   subtitle = "Multi-select layers to close",            icon = "gear", detail = tostring(#floats) })
    end

    local chosen = rex.ui.pick{
      title       = "Floating Layers",
      placeholder = "Focus a floating layer or pick an action…",
      items       = items,
    }
    if not chosen then return end

    if chosen == "__new__" then
      local cwd = pane_cwd(ctx.block_id or win.focused_block_id)
      rex.session.new_layer{
        session_id = ctx.session_id,
        window_id  = win.window_id,
        bounds     = { 0.14, 0.14, 0.72, 0.70 },
        focus      = true,
        layout     = rex.layout.block{
          flavor  = "com.superlogical.terminal.shell",
          label   = "float",
          options = { cwd = cwd },
        },
      }
    elseif chosen == "__min__" then
      rex.client.queue("pane.minimize_all_floating")
    elseif chosen == "__close__" then
      local close_items = {}
      for _, layer in ipairs(floats) do
        table.insert(close_items, {
          id       = layer.layer_id,
          title    = layer_summary(layer),
          subtitle = format_bounds(layer.bounds),
          icon     = "terminal",
          detail   = (layer.state == "minimized") and "minimized" or "visible",
        })
      end
      local to_close = rex.ui.pick{
        title       = "Select Floating Layers to Close",
        placeholder = "Space/click to tick, Cmd+Return to close…",
        multiple    = true,
        confirm     = "Close Selected",
        items       = close_items,
      }
      if to_close then
        for _, lid in ipairs(to_close) do
          rex.session.close_layer{ session_id = ctx.session_id, layer_id = lid }
        end
      end
    else
      rex.session.set_layer_state{
        session_id = ctx.session_id,
        layer_id   = chosen,
        state      = "normal",
        focus      = true,
      }
    end
  end,
}

-- ============================================================================
-- 6. Custom UI (multiple = true): Inspect / Stop Listening Ports in Tab
-- ============================================================================
rex.action{
  name        = "port_inspector",
  title       = "Terminal: Inspect / Stop Listening Ports…",
  description = "List TCP ports listening inside this tab and optionally stop processes",
  category    = "Terminal",
  run         = function(ctx, args)
    local _, win = active_window_view(ctx.session_id)
    if not win then return end

    local items = {}
    local pid_by_item = {}

    for _, layer in ipairs(win.layers or {}) do
      for _, blk in ipairs(layer.blocks or {}) do
        if blk.creator_name == "com.superlogical.terminal" then
          local res = rex.block.call("com.superlogical.terminal", "ports", { block_id = blk.block_id })
          if res and res.ports then
            local procs = {}
            for _, p in ipairs(res.processes or {}) do
              procs[p.pid] = p
            end
            for _, entry in ipairs(res.ports) do
              local proc = entry.pid and procs[entry.pid] or nil
              local pname = proc and (proc.script or proc.argv0 or proc.name) or "unknown"
              local item_id = string.format("%s:%d:%s", tostring(entry.pid or "nopid"), entry.port, entry.address)
              if not pid_by_item[item_id] then
                pid_by_item[item_id] = entry.pid
                table.insert(items, {
                  id       = item_id,
                  title    = string.format(":%d  (%s)", entry.port, pname),
                  subtitle = string.format("%s  •  pane: %s", entry.address, blk.label or "shell"),
                  icon     = "server",
                  detail   = entry.pid and ("pid " .. tostring(entry.pid)) or "no pid",
                })
              end
            end
          end
        end
      end
    end

    if #items == 0 then
      rex.ui.pick{
        title = "No Listening TCP Ports in Active Tab",
        items = { { id = "none", title = "Nothing is currently listening", icon = "server" } },
      }
      return
    end

    local selected = rex.ui.pick{
      title       = "Listening Ports in Active Tab",
      placeholder = "Tick processes to SIGTERM (Cmd+Return to confirm)…",
      multiple    = true,
      confirm     = "Stop Selected",
      items       = items,
    }
    if not selected or #selected == 0 then return end

    local killed = {}
    for _, id in ipairs(selected) do
      local pid = pid_by_item[id]
      if pid and not killed[pid] then
        killed[pid] = true
        rex.exec({ "kill", "-TERM", tostring(pid) })
      end
    end
  end,
}

-- ============================================================================
-- Plugins & Keybindings
-- ============================================================================
local prefix = "ctrl+b"

local ok_picker, file_picker = pcall(require, "plugins.rex-file-picker")
if ok_picker and type(file_picker) == "table" and type(file_picker.setup) == "function" then
  file_picker.setup({
    roots = {
      { kind = "pwd" },
      { label = "git", cmd = "git rev-parse --show-toplevel" },
    },
    profiles = { dirs = { mode = "dirs" } },
  })
  rex.bind(prefix .. ">f>f", "pick_file")       -- files
  rex.bind(prefix .. ">f>z", "pick_zoxide_dir") -- zoxide directories
  rex.bind(prefix .. ">f>d", "pick_file_dirs")  -- directories only
else
  rex.log("warn", "plugins.rex-file-picker not found; skipping file-picker bindings")
end

-- Workspaces
rex.bind("cmd+o", "open_project")
rex.bind("alt+p", "open_project")

-- Floating Layers & Richer UI
rex.bind(prefix .. ">s", "toggle_scratchpad")
rex.bind("alt+cmd+s",    "toggle_scratchpad")

rex.bind(prefix .. ">t", "floating_launcher")
rex.bind("alt+cmd+t",    "floating_launcher")

rex.bind(prefix .. ">r", "floating_snap")
rex.bind(prefix .. ">l", "floating_manager")
rex.bind(prefix .. ">p", "port_inspector")
