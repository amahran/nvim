-- =========================================
-- Call hierarchy tree (lspsaga)
-- =========================================
-- lspsaga is used only for its expandable call tree (callers of callers...);
-- its other features are switched off. Keymaps (<leader>ci / <leader>co) are
-- set in LspAttach in config/lsp.lua.
--
-- In the tree:  u = expand/collapse (asks the server for the next level)
--               <CR>/o/e = jump, s = vsplit, i = split, t = tab, q = close
--
-- Stock lspsaga jumps to (and previews) the caller's *name*. For incoming
-- calls the patch below goes to the call site instead (the `fromRanges` of
-- the LSP CallHierarchyIncomingCall), like Eclipse's Call Hierarchy. It hooks
-- lspsaga's internal `keymap` / `peek_view` methods, so if a lspsaga update
-- changes them this may need adjusting.

require('lspsaga').setup({
    lightbulb = { enable = false },
    symbol_in_winbar = { enable = false },
    beacon = { enable = false },
    callhierarchy = {
        keys = { toggle_or_req = 'u' },
    },
})

local api = vim.api
local ch = getmetatable(require('lspsaga.callhierarchy'))
local slist = require('lspsaga.slist')
local INCOMING = 'callHierarchy/incomingCalls'
-- Same name as lspsaga's namespace, so its cleanup clears our highlights too.
local ns = api.nvim_create_namespace('SagaCallhierarchy')

-- Where a tree node leads: for incoming calls, the call sites inside the
-- caller; for outgoing calls, the callee's name (stock behaviour).
local function targets(self, node)
    local v = node.value
    if self.method == INCOMING then
        local ranges = v.fromRanges
        if not ranges or #ranges == 0 then
            ranges = { v.from.selectionRange }
        end
        return v.from.uri, ranges
    end
    return v.to.uri, { v.to.selectionRange }
end

local function byte_col(bufnr, pos, encoding)
    return vim.lsp.util._get_line_byte_from_position(bufnr, pos, encoding)
end

local orig_keymap = ch.keymap
function ch:keymap()
    orig_keymap(self)

    local actions = { ['<CR>'] = 'edit', o = 'edit', e = 'edit', s = 'vsplit', i = 'split', t = 'tabe' }
    for lhs, cmd in pairs(actions) do
        vim.keymap.set('n', lhs, function()
            local node = slist.find_node(self.list, api.nvim_win_get_cursor(0)[1])
            if not node then
                return
            end
            local client = vim.lsp.get_client_by_id(node.value.client_id)
            if not client then
                return
            end
            local uri, ranges = targets(self, node)
            local start = ranges[1].start
            self:clean()
            local restore = require('lspsaga.window'):minimal_restore()
            if cmd ~= 'edit' then
                vim.cmd(cmd)
            end
            vim.lsp.util.show_document(
                { uri = uri, range = { start = start, ['end'] = start } },
                client.offset_encoding,
                { focus = true }
            )
            restore()
        end, { buffer = self.left_bufnr, nowait = true })
    end
end

local orig_peek_view = ch.peek_view
function ch:peek_view()
    orig_peek_view(self)
    if self.method ~= INCOMING then
        return
    end

    -- Runs after lspsaga's own preview autocmd (created later), then moves the
    -- preview to the first call site and highlights every call site.
    api.nvim_create_autocmd('CursorMoved', {
        group = api.nvim_create_augroup('SagaCallhierarchyCallSite', { clear = true }),
        buffer = self.left_bufnr,
        callback = function()
            if not (self.right_winid and api.nvim_win_is_valid(self.right_winid)) then
                return
            end
            local node = slist.find_node(self.list, api.nvim_win_get_cursor(self.left_winid)[1])
            if not node then
                return
            end
            local client = vim.lsp.get_client_by_id(node.value.client_id)
            if not client then
                return
            end
            local bufnr = api.nvim_win_get_buf(self.right_winid)
            local _, ranges = targets(self, node)
            local enc = client.offset_encoding
            local nlines = api.nvim_buf_line_count(bufnr)

            api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
            for _, r in ipairs(ranges) do
                if r.start.line < nlines and r['end'].line < nlines then
                    api.nvim_buf_set_extmark(bufnr, ns, r.start.line, byte_col(bufnr, r.start, enc), {
                        end_row = r['end'].line,
                        end_col = byte_col(bufnr, r['end'], enc),
                        hl_group = 'SagaSearch',
                    })
                end
            end
            local first = ranges[1].start
            if first.line < nlines then
                api.nvim_win_set_cursor(self.right_winid, { first.line + 1, byte_col(bufnr, first, enc) })
            end
        end,
        desc = 'Call hierarchy: preview call site',
    })
end
