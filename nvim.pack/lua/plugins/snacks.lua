-- snacks.nvim -- folke's collection (lazygit, terminal, bufdelete, dim, image, indent).

-- Shared dashboard action: :lcd + open snacks.picker.files for `dir`. The
-- isdirectory() stat is intentionally deferred to keypress time -- doing it
-- inside the dashboard section generators costs one NFS metadata round-trip
-- per row, and /project/* is on NFS, so it blocked the first paint for
-- seconds. (Symptom: blank screen for 2-4s; press any key -> instant render.)
local function dashboard_open_dir(label, dir)
   return function()
      if vim.fn.isdirectory(dir) == 0 then
         vim.notify(string.format('[%s] not a directory: %s', label, dir), vim.log.levels.WARN)
         return
      end
      vim.cmd.lcd(dir)
      require('snacks').picker.files({ cwd = dir, title = label .. ' files' })
   end
end

-- (Re)define the per-depth rainbow highlight groups used by snacks.indent.
-- Fired on ColorScheme so theme swaps (Telescope colorscheme previews etc.)
-- restore them, and called once immediately so they exist before snacks
-- first renders.
local function set_rainbow_hl()
   vim.api.nvim_set_hl(0, 'RainbowRed',    { fg = '#fb4934' }) -- gruvbox red
   vim.api.nvim_set_hl(0, 'RainbowYellow', { fg = '#fabd2f' }) -- gruvbox yellow
   vim.api.nvim_set_hl(0, 'RainbowBlue',   { fg = '#83a598' }) -- gruvbox blue
   vim.api.nvim_set_hl(0, 'RainbowOrange', { fg = '#fe8019' }) -- gruvbox orange
   vim.api.nvim_set_hl(0, 'RainbowGreen',  { fg = '#b8bb26' }) -- gruvbox green
   vim.api.nvim_set_hl(0, 'RainbowViolet', { fg = '#d3869b' }) -- gruvbox purple
   vim.api.nvim_set_hl(0, 'RainbowCyan',   { fg = '#8ec07c' }) -- gruvbox aqua
end
vim.api.nvim_create_autocmd('ColorScheme', { callback = set_rainbow_hl })
set_rainbow_hl()

-- Filetypes where indentation carries no structure, so the rainbow guides open
-- off. Not a filter exclusion -- that could not be overridden. The autocmd below
-- sets the per-buffer opt-out that snacks' stock filter already honours, so
-- <leader>vi can still switch them back on in any one of these buffers.
-- Only real-file types belong here; help/quickfix/terminal/dashboard are
-- already excluded by the filter's buftype check.
local indent_off_ft = {
   asciidoc  = true,
   csv       = true,
   gitcommit = true,
   gitrebase = true,
   log       = true,
   mail      = true,
   markdown  = true,
   rst       = true,
   text      = true,
   tsv       = true,
}
vim.api.nvim_create_autocmd('FileType', {
   pattern  = vim.tbl_keys(indent_off_ft),
   callback = function(ev) vim.b[ev.buf].snacks_indent = false end,
})

require('snacks').setup({
   -- snacks.bigfile: replaces the old `nvim.bare` wrapper trick. When a
   -- file's bytes >= `size` OR its average line length is "minified",
   -- snacks attaches a BufReadPre handler that disables treesitter, LSP
   -- attach, syntax sync, matchparen, and other O(N) features *for that
   -- buffer only*. 50-200 MB logs open in tens of ms instead of stalling.
   -- `notify=true` toasts once when triggered so we know we're in degraded
   -- mode. size = 10 MB catches sim logs / waveform dumps without false-
   -- positive on big source files.
   bigfile = {
      enabled     = true,
      notify      = true,
      size        = 10 * 1024 * 1024,
      line_length = 1000,
   },
   terminal = {
      -- Mid-size centered float: 75% editor width, 55% height, rounded border.
      -- Fractions 0-1 = fraction of editor; integers > 1 = absolute row/col.
      win = { style = 'float', border = 'rounded', width = 0.75, height = 0.55, position = 'float' },
   },
   lazygit = {
      -- $LG_CONFIG_FILE points at ~/dotfiles/initrc/lazygit.config.yml in
      -- shell rc; it's the single source of truth for our gruvbox theme,
      -- zvim editor, delta pager flags. configure=false stops snacks from
      -- generating a competing theme YAML.
      configure = false,
      win = { style = 'lazygit', border = 'rounded', width = 0.9, height = 0.9 },
   },
   -- Indent guides + current-scope line. Replaces lukas-reineke/indent-
   -- blankline.nvim. snacks rotates `indent.hl` per depth, so the 7
   -- Rainbow* groups (set above) produce the same gruvbox rainbow that
   -- ibl produced.
   indent = {
      enabled = true,
      indent  = {
         char = '│',
         hl   = {
            'RainbowRed', 'RainbowYellow', 'RainbowBlue', 'RainbowOrange',
            'RainbowGreen', 'RainbowViolet', 'RainbowCyan',
         },
      },
      scope   = { enabled = true },    -- highlight the cursor's scope line
      chunk   = { enabled = false },   -- skip the animated bracket
      animate = { enabled = false },   -- match ibl behavior, no animation
   },
   image = {
      enabled = true,
      -- Drop `pdf` from the default formats list. Snacks otherwise registers its
      -- own BufReadCmd for `*.pdf` and tries to render the first page via
      -- `magick`, which (a) fails noisily on this box where ImageMagick isn't
      -- installed and (b) collides with our `*.pdf` BufReadCmd in
      -- lua/autocmds.lua that hands PDFs to pdfcraft. Keep `pdf` out so PDFs flow
      -- cleanly through our autocmd. (Videos like mp4/mov/avi/mkv/webm are still
      -- here but `magick` can't render them without ffmpeg -- prune them too if
      -- you start seeing similar warnings on those.)
      formats = {
         'png', 'jpg', 'jpeg', 'gif', 'bmp', 'webp', 'tiff', 'heic', 'avif',
         'mp4', 'mov', 'avi', 'mkv', 'webm', 'icns',
      },
      doc     = { enabled = true, inline = true, float = true, max_width = 80, max_height = 40 },
      convert = { magick = { 'magick' } },
   },

   -- snacks.words: replaces the hand-rolled CursorHold/CursorMoved
   -- document_highlight autocmd we had in plugins/lspconfig.lua. snacks.words
   -- debounces the highlight call and adds ]] / [[ jumps between references.
   words = {
      enabled     = true,
      debounce    = 200,   -- ms; default 100. Gentler on big SV files.
      notify_jump = false,
      notify_end  = true,
   },

   -- snacks.notifier: replaces rcarriga/nvim-notify as noice's notification
   -- backend. Same top-right popup behavior; no NotifyBackground warning; one
   -- fewer dep. Style 'compact' is the closest visual to nvim-notify.
   notifier = {
      enabled  = true,
      style    = 'compact',
      top_down = false,
      margin   = { top = 0, right = 1, bottom = 0 },
      level    = vim.log.levels.TRACE,
      timeout  = 10000,
   },

   -- snacks.input: handles vim.ui.input AND vim.ui.select (when ui_select on
   -- the picker is true, below). Replaces telescope-ui-select.
   input = { enabled = true },

   -- snacks.picker: replaces telescope.nvim + ui-select + fzf-native + live-
   -- grep-args entirely. Keymaps follow this setup() call below.
   picker = {
      enabled   = true,
      ui_select = true,
      layout    = { preset = 'default', preview = true },
      win       = {
         input = {
            keys = {
               -- Close on <esc> in insert mode, matching old telescope behavior.
               ['<esc>'] = { 'close', mode = { 'n', 'i' } },
            },
         },
      },
      -- <leader>ee explorer sidebar: 25% of the editor width, floored at 40
      -- columns. The explorer source otherwise inherits snacks' `sidebar`
      -- preset, a fixed width = 40. A bare fraction (width = 0.25) also
      -- scales, but the layout box ignores `min_width` -- only standalone
      -- snacks.win honors it -- so the floor needs this function form.
      sources   = {
         explorer = {
            layout = {
               layout = {
                  width = function() return math.max(40, math.floor(vim.o.columns * 0.25)) end,
               },
            },
         },
      },
   },

   -- snacks.explorer: file tree, bound to <leader>ee below. Replaced neo-tree
   -- (which was too slow on /project NFS paths).
   explorer = { enabled = true },

   -- snacks.dashboard: the start page. Shows when nvim opens with no file
   -- argument (the user's `vi` function passes -O/-p only when files are
   -- given, so bare `vi` lands here).
   --
   -- The "Projects" section is env-var-driven: each entry below is only
   -- shown if the corresponding $VAR is set AND points at an existing
   -- directory. Unset / missing paths are silently skipped -- no broken-
   -- link rows. Pressing a project key :lcds into the dir AND opens
   -- snacks.picker.files scoped there.
   dashboard = {
      enabled = true,
      width   = 52, -- matches the PK Nvim ASCII header width; tighter column
      -- Left-align every line type within the dashboard column (defaults
      -- center the header/footer). With width=52 this gives a consistent
      -- vertical edge at the dashboard's left margin.
      formats = {
         header = { '%s', align = 'left' },
         footer = { '%s', align = 'left' },
      },
      preset = {
         -- "PK Nvim" ASCII art. Single-color (SnacksDashboardHeader -> Title).
         header = table.concat({
            '',
            '██████╗ ██╗  ██╗   ███╗   ██╗██╗   ██╗██╗███╗   ███╗',
            '██╔══██╗██║ ██╔╝   ████╗  ██║██║   ██║██║████╗ ████║',
            '██████╔╝█████╔╝    ██╔██╗ ██║██║   ██║██║██╔████╔██║',
            '██╔═══╝ ██╔═██╗    ██║╚██╗██║╚██╗ ██╔╝██║██║╚██╔╝██║',
            '██║     ██║  ██╗   ██║ ╚████║ ╚████╔╝ ██║██║ ╚═╝ ██║',
            '╚═╝     ╚═╝  ╚═╝   ╚═╝  ╚═══╝  ╚═══╝  ╚═╝╚═╝     ╚═╝',
            '            h j k l   —   no mouse required',
            '',
         }, '\n'),
         -- Slim action list: just the two the user reaches for daily.
         -- (Find File / Find Text / New File / Edit Config / Lazy were
         -- removed -- the picker keys <leader>ef/eg/eo cover them.)
         keys = {
            { icon = ' ', key = 'r', desc = 'Recent Files', action = function() require('snacks').picker.recent() end },
            { icon = ' ', key = 'q', desc = 'Quit',         action = ':qa' },
         },
      },
      sections = {
         { section = 'header' },

         -- Workspaces: site-specific roots come from the corp overlay
         -- (~/corp/nvim_workspaces.lua returns a list of {key,label,dir}), so
         -- no /project/bugatti paths are hardcoded in portable dotfiles.
         -- Absent on a non-corp box -> pcall falls back to {} and this section
         -- renders nothing. NO fs probe in the generator -- the dir check
         -- lives in dashboard_open_dir() at file scope; a missing workspace
         -- shows a "[label] not a directory" toast on keypress instead of
         -- blocking the first paint with an NFS stat.
         function()
            local ok, ws = pcall(dofile, vim.fn.expand('~/corp/nvim_workspaces.lua'))
            local workspaces = (ok and type(ws) == 'table') and ws or {}
            if #workspaces == 0 then
               return
            end
            local items = { title = 'Workspaces', padding = 1 }
            for i, w in ipairs(workspaces) do
               local item = {
                  icon = '󰉋 ', key = w.key, desc = w.label,
                  action = dashboard_open_dir(w.label, w.dir),
               }
               -- Blank line between groups: pad the last row of each group
               -- (i.e. when the next entry belongs to a different group).
               local nxt = workspaces[i + 1]
               if nxt and nxt.group ~= w.group then
                  item.padding = 1
               end
               table.insert(items, item)
            end
            return items
         end,

         -- Projects: env-var-driven shortcuts. We gate on env-var presence
         -- (free string check) but NOT on isdirectory(), same NFS-stat
         -- reason as Workspaces above.
         function()
            local projects = {
               { key = 'e', label = 'ETH_MAC',  env = 'ETH_MAC_DIR'  },
               { key = 'p', label = 'PCS100G',  env = 'PCS100G_DIR'  },
               { key = 'P', label = 'PCS800G',  env = 'PCS800G_DIR'  },
               { key = 'M', label = 'MAC100G',  env = 'MAC100G_DIR'  },
               { key = 's', label = 'SERDES',   env = 'PMD_RTL_DIR'  },
            }
            local items = { title = 'Projects', padding = 1 }
            for _, p in ipairs(projects) do
               local dir = vim.env[p.env]
               if dir and dir ~= '' then
                  table.insert(items, {
                     icon = '󰍛 ', key = p.key, desc = p.label,
                     action = dashboard_open_dir(p.label, dir),
                  })
               end
            end
            return #items > 0 and items or nil
         end,

         -- Documentation: reference material under $HOME/docs/. Same
         -- deferred-isdirectory pattern as Workspaces/Projects -- no NFS
         -- stat during render. Add more entries here as needed.
         function()
            local docs = {
               { key = 'd', label = 'Latest_docs', dir = vim.env.HOME .. '/docs/Latest_docs' },
            }
            local items = { title = 'Documentation', padding = 1 }
            for _, d in ipairs(docs) do
               table.insert(items, {
                  icon = '󰂺 ', key = d.key, desc = d.label,
                  action = dashboard_open_dir(d.label, d.dir),
               })
            end
            return items
         end,

         { section = 'keys', gap = 1, padding = 1 },

         -- Custom "startup" footer. The built-in `{ section = 'startup' }`
         -- snacks section requires lazy.nvim's `lazy.stats` module, which
         -- doesn't exist under vim.pack. Roll our own using vim.pack.get().
         -- pcall'd so a future API change doesn't crash the dashboard --
         -- the footer just disappears in that case.
         function()
            local ok, plugins = pcall(function() return vim.pack.get() end)
            if not ok or type(plugins) ~= 'table' then return nil end
            return {
               align = 'center',
               text = {
                  { '⚡ Neovim · ',                 hl = 'footer' },
                  { tostring(#plugins),             hl = 'special' },
                  { ' plugins (vim.pack)',          hl = 'footer' },
               },
            }
         end,
      },
   },
})

vim.keymap.set('n', '<leader>gF', function() require('snacks').lazygit.log_file() end, { desc = 'Snacks: Lazygit: log current [F]ile' })
vim.keymap.set('n', '<leader>gL', function() require('snacks').lazygit.log() end,      { desc = 'Snacks: Lazygit: repo [L]og' })
vim.keymap.set('n', '<leader>gl', function() require('snacks').lazygit() end,          { desc = 'Snacks: [l]azygit TUI' })
-- Lives under <leader>v* alongside other "vim utilities" -- moved off bare
-- <leader>T after the toggle family migrated to <leader>T*.
vim.keymap.set('n', '<leader>vt', function() require('snacks').terminal() end, { desc = 'Vim: floating [t]erminal (snacks)' })
-- Toggle indent guides for the CURRENT BUFFER. Not snacks.toggle.indent() --
-- that flips the global master switch, which cannot turn guides back on in a
-- buffer the FileType autocmd above opted out. Flipping vim.b instead is the
-- one knob that works both ways, in prose buffers and code buffers alike.
vim.keymap.set('n', '<leader>vi', function()
   local on = vim.b.snacks_indent ~= false
   vim.b.snacks_indent = not on
   vim.notify('Indent guides ' .. (on and 'off' or 'on') .. ' (buffer)')
   vim.cmd.redraw({ bang = true })
end, { desc = 'Vim: toggle [i]ndent lines (buffer)' })
-- (snacks.bufdelete moved to <leader>vd in keymaps.lua under the
--  <leader>v* "vim introspection / utilities" family.)

-- ---------- [e]xplorer / file pickers (was <leader>t* / lone <leader>e) ----------
vim.keymap.set('n', '<leader>ee', function()
   require('snacks').explorer({ cwd = vim.fn.getcwd() })
end, { desc = '[e]xplorer: file [e]browser (snacks tree)' })

vim.keymap.set('n', '<leader>eo', function()
   require('snacks').picker.recent({ title = 'Oldfiles (<esc> to quit)' })
end, { desc = '[e]xplorer: [o]ld files' })

vim.keymap.set('n', '<leader>ef', function()
   require('snacks').picker.files({ title = 'Find Files (<esc> to quit)' })
end, { desc = '[e]xplorer: [f]ind files' })

vim.keymap.set('n', '<leader>eF', function()
   require('snacks').picker.files({ title = 'Find Files - all', hidden = true, ignored = true })
end, { desc = '[e]xplorer: [F]ind files (hidden + ignored)' })

vim.keymap.set('n', '<leader>eg', function()
   local ext  = vim.fn.expand('%:e')
   local args = (ext ~= '' and { '-g', '*.' .. ext }) or nil
   require('snacks').picker.grep({
      title = 'Live Grep' .. (ext ~= '' and (' (-g *.' .. ext .. ')') or ''),
      args  = args,
   })
end, { desc = '[e]xplorer: live [g]rep (rg glob for current ext)' })

vim.keymap.set('n', '<leader>eb', function()
   require('snacks').picker.buffers({ title = 'Buffers (<esc> to quit)' })
end, { desc = '[e]xplorer: open [b]uffers' })

vim.keymap.set('n', '<leader>ed', function()
   require('utils.z_picker').open()
end, { desc = '[e]xplorer: z [d]irectories (frecency from ~/.z)' })

vim.keymap.set('n', '<leader>er', function()
   require('snacks').picker.resume()
end, { desc = '[e]xplorer: [r]esume last picker' })

vim.keymap.set('n', '<leader>co', function()
   require('snacks').picker.lsp_symbols({ title = 'Document Symbols' })
end, { desc = '[c]ode: [o]utline -- document symbols' })

-- ---------- dashboard reopener ----------
-- snacks.dashboard auto-opens when nvim launches with no file argument. This
-- binding re-opens it on demand (e.g. after :bd-ing all buffers you want to
-- land back on the project picker without restarting nvim).
vim.keymap.set('n', '<leader>D', function()
   require('snacks').dashboard()
end, { desc = 'Snacks: open [D]ashboard' })

-- vim: ts=3 sts=3 sw=3 et
