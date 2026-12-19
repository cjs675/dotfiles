require("mason").setup()
vim.keymap.set('n', 'gd', vim.lsp.buf.definition, { desc = "Go to definition" })
vim.keymap.set("n", "<leader>f", vim.lsp.buf.format, { desc = "Format local buffer" })
vim.keymap.set("n", "<leader>df", vim.diagnostic.open_float, { desc = "Show line diagnostics" })

vim.diagnostic.config({
    virtual_text = true,
    update_on_insert = true,
})

local capabilities = vim.lsp.protocol.make_client_capabilities()
capabilities = vim.tbl_deep_extend("force", capabilities, require("mini.completion").get_lsp_capabilities())

vim.lsp.config("*", { capabilities = capabilities })

vim.lsp.config("lua_ls", {
    settings = {
        Lua = {
            diagnostics = { globals = {"vim"}},
        },
    },
})

vim.lsp.enable({
    "lua_ls",
    "gopls",
    "ts_ls"
})

local clangd_caps = vim.tbl_deep_extend('force', vim.lsp.protocol.make_client_capabilities(), {
    offsetEncoding = { 'utf-16' },
})

vim.lsp.config('clangd', {
    cmd = {
        'clangd',
        '--background-index',
        '--clang-tidy',
        '--header-insertion=iwyu',
        '--completion-style=detailed',
        '--function-arg-placeholders=1',
    },
    capabilities = clangd_caps,
})

vim.lsp.enable('clangd')
