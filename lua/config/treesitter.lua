-- nvim-treesitter main branch: no more require('nvim-treesitter.configs')
-- The plugin manages parsers/queries; we enable features via Neovim APIs.

local ts = require('nvim-treesitter')

-- Minimal setup (uses default install_dir)
ts.setup({})

-- Install parsers (only installs missing ones, safe to call every startup)
local parsers = {
    -- core
    "c", "lua", "vim", "vimdoc", "query", "markdown", "markdown_inline", "bash",
    -- project-specific
    "cpp", "asm", "cmake", "make", "meson", "ninja",
}

local installed = require('nvim-treesitter.config').get_installed()
local to_install = vim.iter(parsers)
    :filter(function(p) return not vim.tbl_contains(installed, p) end)
    :totable()

if #to_install > 0 then
    ts.install(to_install)
end

-- Enable treesitter highlighting + indentation via FileType autocmd
vim.api.nvim_create_autocmd('FileType', {
    callback = function(args)
        local max_filesize = 100 * 1024 -- 100 KB
        local ok, stats = pcall(vim.uv.fs_stat, vim.api.nvim_buf_get_name(args.buf))
        if ok and stats and stats.size > max_filesize then
            return -- skip large files
        end
        -- Enable treesitter highlighting (pcall in case no parser exists)
        pcall(vim.treesitter.start)
        -- Enable treesitter-based indentation
        vim.bo.indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
    end,
})

-- nvim-treesitter-textobjects (also needs the main branch)
require('nvim-treesitter-textobjects').setup({
    select = {
        lookahead = true,
        selection_modes = {
            ['@parameter.outer'] = 'v',
            ['@function.outer'] = 'V',
            ['@class.outer'] = '<c-v>',
        },
        include_surrounding_whitespace = true,
    },
})

-- Textobject keymaps
local ts_select = require('nvim-treesitter-textobjects.select')
vim.keymap.set({ 'x', 'o' }, 'af', function() ts_select.select_textobject('@function.outer', 'textobjects') end)
vim.keymap.set({ 'x', 'o' }, 'if', function() ts_select.select_textobject('@function.inner', 'textobjects') end)
vim.keymap.set({ 'x', 'o' }, 'ac', function() ts_select.select_textobject('@class.outer', 'textobjects') end)
vim.keymap.set({ 'x', 'o' }, 'ic', function() ts_select.select_textobject('@class.inner', 'textobjects') end)

-- Jump between function starts (jumps are added to the jumplist, so <C-o> goes back)
local ts_move = require('nvim-treesitter-textobjects.move')
vim.keymap.set({ 'n', 'x', 'o' }, ']f', function() ts_move.goto_next_start('@function.outer', 'textobjects') end, { desc = 'Next function start' })
vim.keymap.set({ 'n', 'x', 'o' }, '[f', function() ts_move.goto_previous_start('@function.outer', 'textobjects') end, { desc = 'Previous function start' })

-- nvim-treesitter-context: sticky header showing the enclosing function/class
require('treesitter-context').setup({
    max_lines = 1,          -- cap the header height (0 = no limit)
    multiline_threshold = 1, -- collapse multi-line signatures to one line each
    trim_scope = 'inner',   -- drop inner scopes (loops/ifs) first so the function name stays
    mode = 'cursor',        -- context follows the cursor ('topline' follows the window top)
})

-- Jump up to the start of the current context; [c keeps its diff meaning in diff mode
vim.keymap.set('n', '[c', function()
    if vim.wo.diff then return '[c' end
    vim.schedule(function() require('treesitter-context').go_to_context(vim.v.count1) end)
    return '<Ignore>'
end, { expr = true, desc = 'Jump to treesitter context' })
vim.keymap.set('n', '<leader>tc', '<cmd>TSContext toggle<cr>', { desc = 'Toggle treesitter context' })
