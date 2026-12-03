-- conform.nvim -- format on demand (no on-save by design).
-- Trigger via <leader>cf; the recursive `:FormatAllSV` user command lives
-- in lua/user_commands.lua and delegates to lua/utils/format_sv.lua.
require('conform').setup({
   formatters = {
      clang_format = {
         command = 'clang-format',
         args    = { '--style=file:' .. vim.fn.expand('$HOME') .. '/dotfiles/formatters/clang-format' },
      },
      -- Flags live in the shared flagfile (single source of truth, also used by
      -- ~/dotfiles/scripts/fmt.sh). Edit that file, not here.
      verible_verilog_format = {
         command = 'verible-verilog-format',
         args    = {
            '--flagfile=' .. vim.fn.expand('$HOME') .. '/dotfiles/formatters/verible-format.flagfile',
            '$FILENAME',
         },
      },
      black = {
         command = 'black',
         args    = { '--config', vim.fn.expand('$HOME') .. '/dotfiles/formatters/py-format.toml', '--quiet', '-' },
         stdin   = true,
      },
      semiforefmt = {
         command = vim.fn.expand('$HOME') .. '/dotfiles/formatters/semifore.py',
         stdin   = true,
      },
      shfmt = {
         -- -i 3 -ci -bn -sr   3-space indent, indent switch cases, binary
         --                    ops at SOL, redirects followed by space.
         -- (no -ln: defaults to auto-detect from shebang)
         command = 'shfmt',
         args    = { '-i', '3', '-ci', '-bn', '-sr' },
         stdin   = true,
      },
      shfmt_zsh = {
         -- Force zsh dialect for ft=zsh buffers (rcfiles usually lack a shebang).
         command = 'shfmt',
         args    = { '-ln', 'zsh', '-i', '3', '-ci', '-bn', '-sr' },
         stdin   = true,
      },
      tclfmt = {
         command = 'tclfmt',
         -- Same config tclsp gets (see lspconfig.lua); without -c, tclfmt would
         -- wrap at its default 100 and fight the linter's 200.
         args    = { '-c', vim.fn.expand('$HOME') .. '/dotfiles/formatters/tclint.toml', '-' },
         stdin   = true,
      },
      mbake = {
         -- Makefile formatter. Knobs live in the shared config (single source of
         -- truth, also used by ~/dotfiles/scripts/fmt.sh). Edit that file, not here.
         command = 'mbake',
         args    = {
            'format', '--stdin',
            '--config', vim.fn.expand('$HOME') .. '/dotfiles/formatters/mbake.toml',
         },
         stdin   = true,
      },
   },
   formatters_by_ft = {
      -- HEADS UP: stylua normalises `=` to a single space, so <leader>cf on a
      -- file in this config strips the column alignment it is written with,
      -- and explodes one-line `function() ... end` arguments. It wants to
      -- rewrite ~66 of the 85 lua files here. No setting avoids it --
      -- collapse_simple_statement makes no practical difference. Deliberate:
      -- format lua by hand, per file, when you actually want stylua's shape.
      lua      = { 'stylua' },
      json     = { 'prettier' },
      python   = { 'black' },
      c        = { 'clang_format' },
      cpp      = { 'clang_format' },
      -- verible strips trailing whitespace on code lines but leaves comment
      -- interiors untouched by design, and there is no flag for it -- so run
      -- conform's builtin trim pass after it. NOT applied to markdown, where
      -- two trailing spaces are a hard line break.
      sv       = { 'verible_verilog_format', 'trim_whitespace' },
      semifore = { 'semiforefmt' },
      sh       = { 'shfmt' },
      bash     = { 'shfmt' },
      zsh      = { 'shfmt_zsh' },
      tcl      = { 'tclfmt' },
      make     = { 'mbake' },
   },
   notify_on_error = true,
})

vim.keymap.set({ 'n', 'v' }, '<leader>cf', function()
   require('conform').format({ async = true, lsp_format = 'fallback', timeout_ms = 1800 })
end, { desc = '[c]ode: format file (conform; LSP fallback)' })

-- vim: ts=3 sts=3 sw=3 et
