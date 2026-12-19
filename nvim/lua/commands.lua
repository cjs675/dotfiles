vim.api.nvim_create_user_command("PackAdd", function(opts)
    vim.pack.add(opts.fargs)
end, { nargs = "+", desc = "Add plugins (:PackAdd user/repo user/repo2)" }) 

vim.api.nvim_create_user_command("PackDel", function(opts)
    vim.pack.del(opts.fargs)
end, { nargs = "+", desc = "Delete plugins (:PackDel plugin1 plugin2)" })

vim.api.nvim_create_user_command("PackUpdate", function(opts)
    -- check if any arg is passed 
    if opts.args:match("%S") then
        -- update specific plugins 
        local plugins = vim.split(opts.args, "%s+", { trimempty = true })
        -- update only specified plugins 
        vim.pack.update(plugins)
    else 
        -- update all
        vim.pack.update() 
    end
end, { nargs = "*", desc = "Update all plugins or specified ones" })

vim.api.nvim_create_user_command("Cppman", function(opts)
    local bin = vim.fn.exepath("cppman")
    if bin == "" then
        bin = vim.fn.expand("~/.local/bin/cppman")
    end
    if vim.fn.executable(bin) == 0 then
        vim.notify("cppman not found. Install with: uv tool install --python 3.13 cppman", vim.log.levels.ERROR)
        return
    end

    local query = vim.trim(opts.args)
    if query == "" then
        local cword = vim.fn.expand("<cWORD>")
        query = cword:match("[%w_:]+") or vim.fn.expand("<cword>")
    end
    if query == "" then
        vim.notify("Cppman: no symbol specified or under cursor", vim.log.levels.WARN)
        return
    end

    local cache_dir = vim.fn.expand("~/.cache/cppman/cppreference.com")
    local function find_cached(q)
        local candidates = { q }
        if not q:match("^std::") then
            table.insert(candidates, 1, "std::" .. q)
        end
        for _, name in ipairs(candidates) do
            local path = cache_dir .. "/" .. name .. ".3.gz"
            if vim.fn.filereadable(path) == 1 then
                return path
            end
        end
        return nil
    end

    local page = find_cached(query)
    if not page then
        -- cppman fetches & caches the .3.gz page even when groff is absent
        vim.fn.system({ bin, query })
        page = find_cached(query)
    end
    if not page then
        vim.notify("Cppman: no page found for '" .. query .. "'", vim.log.levels.WARN)
        return
    end

    local lines = vim.fn.systemlist({
        "sh", "-c", 'gzip -dc "$1" | mandoc -T utf8 | col -bx', "sh", page,
    })
    if vim.v.shell_error ~= 0 or #lines == 0 then
        vim.notify("Cppman: failed to render " .. page, vim.log.levels.ERROR)
        return
    end

    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].buftype = "nofile"
    vim.bo[buf].bufhidden = "wipe"
    vim.bo[buf].modifiable = false
    vim.bo[buf].filetype = "man"
    vim.keymap.set("n", "q", "<cmd>close<cr>", { buffer = buf, silent = true, desc = "Close cppman buffer" })

    vim.cmd("botright vsplit")
    vim.api.nvim_win_set_buf(0, buf)
end, { nargs = "?", desc = "Open cppman (cppreference) docs for symbol under cursor or given query" })
