return {
   { -- Autoformat
      'stevearc/conform.nvim',
      event = { 'BufReadPre', 'BufNewFile' },
      keys = {
         {
            '<leader>cf',
            function()
               require('conform').format({ async = true, lsp_format = 'fallback', timeout_ms = 1800 })
            end,
            mode = { 'n', 'v' },
            desc = '[c]ode: format file (conform; LSP fallback)',
         },
      },
      config = function()
         require('conform').setup({
            formatters = {
               clang_format = {
                  command = 'clang-format',
                  args = { '--style=file:' .. vim.fn.expand('$HOME') .. '/dotfiles/formatters/clang-format' },
               },
               -- Flags live in the shared flagfile (single source of truth, also
               -- used by ~/dotfiles/scripts/fmt.sh). Edit that file, not here.
               verible_verilog_format = {
                  command = 'verible-verilog-format',
                  args = {
                     '--flagfile=' .. vim.fn.expand('$HOME') .. '/dotfiles/formatters/verible-format.flagfile',
                     '$FILENAME'
                  },
               },
               black = {
                  command = 'black',
                  args = {
                     '--config',
                     vim.fn.expand('$HOME') .. '/dotfiles/formatters/py-format.toml',
                     '--quiet',
                     '-',
                  },
                  stdin = true,
               },
               semiforefmt = {
                  command = vim.fn.expand("$HOME") .. "/dotfiles/formatters/semifore.py",
                  stdin = true,
               },
               shfmt = {
                  command = 'shfmt',
                  -- -i 3   : 3-space indent (matches house style)
                  -- -ci    : indent switch cases
                  -- -bn    : binary ops at start of line (better diff readability)
                  -- -sr    : redirect operators followed by a space
                  -- (no -ln flag: defaults to -ln=auto, which detects bash/zsh/posix from shebang)
                  args = { '-i', '3', '-ci', '-bn', '-sr' },
                  stdin = true,
               },
               shfmt_zsh = {
                  -- Same shfmt, but force zsh dialect for buffers that nvim
                  -- detects as ft=zsh (which usually lack a #!/bin/zsh shebang
                  -- because they're sourced rcfiles, not standalone scripts).
                  command = 'shfmt',
                  args = { '-ln', 'zsh', '-i', '3', '-ci', '-bn', '-sr' },
                  stdin = true,
               },
               tclfmt = {
                  command = 'tclfmt',
                  -- -c is the same config tclsp gets (see lspconfig.lua); without
                  -- it tclfmt wraps at its default 100 and fights the linter's 200.
                  -- Trailing '-' reads from stdin, writes to stdout.
                  args = { '-c', vim.fn.expand('$HOME') .. '/dotfiles/formatters/tclint.toml', '-' },
                  stdin = true,
               },
               mbake = {
                  -- Makefile formatter. Knobs live in the shared config (single
                  -- source of truth, also used by ~/dotfiles/scripts/fmt.sh).
                  command = 'mbake',
                  args = {
                     'format',
                     '--stdin',
                     '--config',
                     vim.fn.expand('$HOME') .. '/dotfiles/formatters/mbake.toml',
                  },
                  stdin = true,
               },
            },
            formatters_by_ft = {
               -- HEADS UP: stylua normalises `=` to a single space, so
               -- <leader>cf on a file in this config strips the column
               -- alignment it is written with, and explodes one-line
               -- `function() ... end` arguments. It wants to rewrite ~66 of
               -- the 85 lua files here, and no setting avoids it.
               -- Deliberate: format lua by hand, per file, when you want it.
               lua = { 'stylua' },                                   -- install/stylua_local_install.sh
               json = { 'prettier' },                                -- npm install prettier
               python = { 'black' },                                 -- pip install black
               c = { 'clang_format' },                               -- gcc13 + clang11
               cpp = { 'clang_format' },                             -- gcc13 + clang11
               -- verible strips trailing whitespace on code lines but leaves comment
               -- interiors untouched by design, and there is no flag for it -- so run
               -- conform's builtin trim pass after it. NOT applied to markdown, where
               -- two trailing spaces are a hard line break.
               sv = { 'verible_verilog_format', 'trim_whitespace' },  -- https://github.com/chipsalliance/verible/releases
               semifore = { 'semiforefmt' },
               sh = { 'shfmt' },                                     -- mason: shfmt
               bash = { 'shfmt' },                                   -- shebang-detected #!/bin/bash buffers
               zsh = { 'shfmt_zsh' },                                -- forces -ln=zsh; auto-detect can't tell rc-style files
               tcl = { 'tclfmt' },                                   -- mason: tclint (provides tclfmt)
               make = { 'mbake' },                                   -- pip3 install --user mbake
            },
            notify_on_error = true, -- intentional: silent failures cost real time once. Flip to false if popups become annoying.
         })

         -- :FormatAllSV is registered in lua/user_commands.lua; the actual
         -- recursive-format logic lives in lua/utils/format_sv.lua.
      end,
   },
}
-- vim: ts=3 sts=3 sw=3 et
