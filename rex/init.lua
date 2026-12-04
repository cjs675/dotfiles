-- ============================================================================
-- Rex Configuration (~/.config/rex/init.lua)
-- ============================================================================

local home = os.getenv("HOME")

-- Helper to scan directories for projects/workspaces
local function scan_dirs(base_path, category, icon)
  local items = {}
  local res = rex.exec({"find", base_path, "-mindepth", "1", "-maxdepth", "1", "-type", "d"})
  if res and res.ok then
    for path in res.stdout:gmatch("[^\r\n]+") do
      local name = path:match("([^/]+)$")
      if name and not name:match("^%.") then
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

    -- Scan ~/Environment/projects and ~/Environment/repos
    local project_items = scan_dirs(home .. "/Environment/projects", "project", "code")
    local repo_items    = scan_dirs(home .. "/Environment/repos", "repo", "folder")

    for _, it in ipairs(project_items) do table.insert(items, it) end
    for _, it in ipairs(repo_items)    do table.insert(items, it) end

    -- Sort alphabetically
    table.sort(items, function(a, b) return a.title:lower() < b.title:lower() end)

    if #items == 0 then
      rex.log("warn", "No workspace directories found in ~/Environment")
      return
    end

    -- Prompt user with the interactive picker in Rex command palette
    local chosen_dir, why = rex.ui.pick{
      title       = "Select Workspace",
      placeholder = "Filter projects or repos (e.g. ActorModel, gorex, rams-braun)…",
      items       = items,
    }

    -- If cancelled or escaped
    if not chosen_dir then return end

    local project_name = chosen_dir:match("([^/]+)$") or "project"

    -- Create a new window in the active session
    -- Arranged with Neovim on top (75%) and an interactive shell on the bottom (25%)
    local win, err = rex.session.new_window{
      window_label = project_name,
      layout = rex.layout.vertical(0.75,
        rex.layout.block{
          flavor  = "com.superlogical.terminal.shell",
          options = { cwd = chosen_dir, command = { "nvim" } },
        },
        rex.layout.block{
          flavor  = "com.superlogical.terminal.shell",
          options = { cwd = chosen_dir },
        }
      ),
    }

    if err then
      rex.log("error", "Failed to create project window: " .. tostring(err))
    end
  end,
}

require("plugins.rex-file-picker").setup({
  roots = {
    { kind = "pwd" },
    { label = "git", cmd = "git rev-parse --show-toplevel" },
  },
  profiles = { dirs = { mode = "dirs" } },
})

local prefix = "ctrl+b" -- the key that starts the group; use your own if you have one
rex.bind(prefix .. ">f>f", "pick_file") -- files
rex.bind(prefix .. ">f>z", "pick_zoxide_dir") -- zoxide directories
rex.bind(prefix .. ">f>d", "pick_file_dirs") -- directories only 

-- Bindings:
-- Cmd+O for "Open Project Workspace"
-- Alt+P (Option+P) as a quick alternate
rex.bind("cmd+o", "open_project")
rex.bind("alt+p", "open_project")
