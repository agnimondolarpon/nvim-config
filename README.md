<div align="center">

# nvim-config

**A fast, stable and modular Neovim 0.11+ setup for Termux (Android) and every major Linux distro.**

Tokyo Night · LSP for 11 languages · Google-style C/C++ formatting · fuzzy finder · git signs ·
one-command installer

[![CI](https://github.com/agnimondolarpon/nvim-config/actions/workflows/ci.yml/badge.svg)](https://github.com/agnimondolarpon/nvim-config/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-green.svg)](LICENSE)
![Neovim](https://img.shields.io/badge/Neovim-0.11%2B-57A143?logo=neovim&logoColor=white)
![Platforms](https://img.shields.io/badge/platform-Termux%20%7C%20Linux-blue)
![Lua](https://img.shields.io/badge/made%20with-Lua-2C2D72?logo=lua&logoColor=white)

</div>

> Built for working on a phone: touch-keyboard friendly, light on memory, and nothing breaks
> when an optional tool is missing.

## Contents

- [Quick start](#quick-start)
- [Features](#features)
- [Requirements](#requirements)
- [Installation](#installation)
- [First start](#first-start)
- [Key bindings](#key-bindings)
- [Commands](#commands)
- [Languages](#languages)
- [Project layout](#project-layout)
- [Customize](#customize)
- [Updating](#updating)
- [Platform notes](#platform-notes)
- [Troubleshooting](#troubleshooting)
- [FAQ](#faq)
- [Uninstall](#uninstall)
- [Contributing](#contributing)
- [Credits](#credits)
- [License](#license)

## Quick start

```sh
git clone https://github.com/agnimondolarpon/nvim-config.git
cd nvim-config
bash install.sh
```

Then open `nvim`, wait for the plugins to finish, and run `:checkhealth`.

On Termux, get `git` first with `pkg install git`.

## Features

- **Modular** - one small file per concern (`lua/config`) and one per plugin (`lua/plugins`).
- **Safe by design** - a broken module or a missing tool is reported, never fatal.
- **LSP** for C/C++, Python, JavaScript/TypeScript, HTML, CSS, JSON, Lua, Bash, YAML, Go and
  Rust. A server is enabled only when its program is installed (`:LspServers` shows the status).
- **Formatting on save** with [conform.nvim](https://github.com/stevearc/conform.nvim). C and
  C++ share the **Google C++ style** (clang-format); Python, web, Lua, shell, Go and Rust are
  covered too.
- **Completion** ([nvim-cmp](https://github.com/hrsh7th/nvim-cmp)), **file explorer**
  ([nvim-tree](https://github.com/nvim-tree/nvim-tree.lua)) with per-language icons,
  **fuzzy finder** ([telescope](https://github.com/nvim-telescope/telescope.nvim)),
  **treesitter** highlighting, **git signs**, **auto pairs**, **key hints** and **sessions**.
- **Insert mode only with `i`** - `a`, `o`, `s`, `c`... are disabled so accidental key
  combinations on a touch keyboard never start typing (`:InsertGuard` turns it off).
- **Run files with `<F5>`** - C, C++, Python, JS/TS, Lua, Shell, Go, Rust, Java, Ruby, PHP, Perl.
- **Crash-safe** - swap files stay on, so work survives when Android kills Termux.
- **A resilient installer** - works on Termux and most Linux distros, skips what fails, never
  deletes your old config, and is safe to run again.

## Requirements

| Tool | Why |
|------|-----|
| Neovim **0.11 or newer** | the config uses the built-in LSP API |
| `git` | plugin manager |
| `curl` (or `wget`), `tar`, `unzip` | downloads |
| C compiler (`clang`) | treesitter parsers, running C/C++ with `<F5>` |
| `ripgrep`, `fd` | Telescope search |
| A [Nerd Font](https://www.nerdfonts.com/) | file icons |

You do not need to install these by hand. `install.sh` does it.

## Installation

### Automatic (recommended)

```sh
git clone https://github.com/agnimondolarpon/nvim-config.git
cd nvim-config
bash install.sh
```

`bash install.sh`, `./install.sh`, `zsh install.sh` and `sh install.sh` all work: the script
restarts itself under bash when needed. If `./install.sh` says *permission denied*, run
`chmod +x install.sh` first, or just use `bash install.sh`.

**Supported systems**

| System | Package manager |
|--------|-----------------|
| Termux (Android) | `pkg` |
| Debian, Ubuntu, Mint, Pop!_OS, Kali, WSL | `apt` |
| Fedora, RHEL family | `dnf` |
| Arch, Manjaro, EndeavourOS | `pacman` |
| openSUSE | `zypper` |
| Alpine | `apk` |
| Void | `xbps` |
| Anything else | the user-level steps still run (Neovim, npm tools, tree-sitter, font, config, plugins) |

**What the installer does**

1. Installs the system packages one by one. An unknown package is skipped, not fatal, and
   packages you already have are not reinstalled.
2. Makes sure Neovim is new enough. On Linux it downloads the official build into
   `~/.local/opt` if your distro ships an older one, then checks that it actually runs.
3. Installs language servers and prettier through npm (into `~/.local` on Linux, so no `sudo`).
4. Gets the tree-sitter CLI and stylua when your distro does not package them.
5. Installs JetBrainsMono Nerd Font (Termux: `~/.termux/font.ttf`).
6. Links the repository to `~/.config/nvim`. **An existing config is backed up** to
   `~/.config/nvim.bak.<date>`, never deleted.
7. Downloads all plugins.

It also handles the usual traps for you:

- No `/tmp` (Termux): a working temporary directory is found automatically.
- Debian and Ubuntu name the finder `fdfind`: it is linked as `fd`.
- `~/.local/bin` missing from `PATH`: the installer offers to add it to your shell profile
  (bash, zsh or fish).
- No root or `sudo`: system packages are skipped, everything user-level still installs.
- No internet, low disk space or an old Node.js: you get a clear warning instead of a crash.
- A failed step never stops the others. A summary at the end lists what needs attention.

**Options**

```text
./install.sh --dry-run    show what would happen, change nothing
./install.sh --yes        no questions
./install.sh --extra      also install Go, Rust and Java toolchains
./install.sh --copy       copy the config instead of linking it
./install.sh --no-font    skip the font
./install.sh --no-npm     skip language servers installed with npm
./install.sh --no-deps    skip system packages
./install.sh --no-path    do not edit your shell profile
./install.sh --uninstall  remove the link and restore your old config
```

Because the config is **linked**, `git pull` inside the repository updates it. Keep the folder
where it is. If you want to delete it afterwards, install with `--copy`.

### Manual

```sh
git clone https://github.com/agnimondolarpon/nvim-config.git ~/.config/nvim
nvim
```

You then install Neovim 0.11+, the tools from [Requirements](#requirements) and the language
servers you need yourself.

## First start

1. Wait while the plugins download.
2. `:checkhealth` - look for problems.
3. `:LspServers` - see which language servers are active.
4. `:TSInstallMine` - compile the treesitter parsers (needs the `tree-sitter` CLI 0.26.1 or
   newer; takes a few minutes on a phone).
5. Commit the generated `lazy-lock.json` if you changed plugins (see [Updating](#updating)).

## Key bindings

`<leader>` is the **Space** key. Press it and wait a moment: **which-key** lists everything
that is available.

### General

| Key | Action |
|-----|--------|
| `<C-s>` | Save (normal, insert, visual) |
| `<C-q>` | Quit |
| `<C-x>` | Save and quit |
| `<C-n>` | **Quit without saving** |
| `<C-d>` | **Delete all text in the file** |
| `<C-a>` | Select all |
| `<leader>q` / `<leader>wq` | Quit / save and quit |
| `<Esc>` | Clear search highlight |
| `<C-h/j/k/l>` | Move between windows |
| `J` / `K` (visual) | Move selected lines down / up |
| `<C-u>` | Half page up, cursor stays centered |
| `n` / `N` | Next / previous match, cursor stays centered |
| `<F5>` | Run the current file |
| `<Esc>` (terminal) | Leave terminal mode |

> **Careful:** `<C-n>` and `<C-d>` can destroy work. Remove or change them in
> `lua/config/keymaps.lua` if you press them by accident.

### Insert mode

| Key | Action |
|-----|--------|
| `i` | The **only** key that starts insert mode |
| `:InsertGuard` | Turn the protection off / on |

Because `c` is disabled, change text with `d` and then `i`.

### Files and search

| Key | Action |
|-----|--------|
| `<leader>e` | Toggle file explorer |
| `<leader>E` | Show the current file in the explorer |
| `<leader>ff` | Find files |
| `<leader>fg` | Search text in all files |
| `<leader>fb` | Open buffers |
| `<leader>fr` | Recent files |
| `<leader>fd` | Diagnostics |
| `<leader>fh` | Help pages |

In the explorer: `<CR>` open, `a` new file (end with `/` for a folder), `d` delete,
`r` rename, `c` copy, `x` cut, `p` paste, `?` all keys.
In Telescope: `<C-n>`/`<C-p>` move, `<CR>` open, `<C-v>`/`<C-x>` open in a split, `<Esc>` close.

### Code

| Key | Action |
|-----|--------|
| `K` | Documentation under the cursor |
| `gd` | Go to definition |
| `gr` | Find references |
| `<leader>r` | Rename symbol |
| `<leader>d` | Show diagnostic |
| `[d` / `]d` | Previous / next diagnostic |
| `<leader>=` | Format buffer (or selection in visual mode) |
| `gcc` / `gc` | Comment line / selection (built into Neovim) |

Completion (insert mode): `<Tab>`/`<S-Tab>` or `<C-n>`/`<C-p>` select, `<CR>` confirm,
`<C-Space>` open, `<C-e>` close.

### Git

| Key | Action |
|-----|--------|
| `]h` / `[h` | Next / previous changed hunk |
| `<leader>hp` | Preview hunk |
| `<leader>hs` / `<leader>hr` | Stage / reset hunk |
| `<leader>hb` | Blame line |
| `<leader>hB` | Toggle inline blame |
| `<leader>hd` | Diff this file |

### Sessions

| Key | Action |
|-----|--------|
| `<leader>ss` | Restore the session of the current folder |
| `<leader>sl` | Restore the last session |
| `<leader>sd` | Do not save this session |

## Commands

| Command | Action |
|---------|--------|
| `:LspServers` | Language servers: enabled / not installed |
| `:TSInstallMine` | Install treesitter parsers |
| `:FormatToggle` | Format on save on / off |
| `:ConformInfo` | Formatter status for the current file |
| `:InsertGuard` | Insert-only-with-`i` on / off |
| `:Lazy` | Plugin manager |

## Languages

| Language | Server | Formatter | `<F5>` | Indent |
|----------|--------|-----------|--------|--------|
| C | clangd | clang-format (Google) | clang | 2 |
| C++ | clangd | clang-format (Google) | clang++ | 2 |
| Python | pyright | ruff or black | python | 4 |
| JavaScript / TypeScript | typescript-language-server | prettier | node | 2 |
| HTML / CSS / JSON | vscode-langservers-extracted | prettier | - | 2 |
| YAML | yaml-language-server | prettier | - | 2 |
| Lua | lua-language-server | stylua | nvim -l | 2 |
| Bash | bash-language-server | shfmt | bash | 4 |
| Go | gopls | gofmt | go run | tabs |
| Rust | rust-analyzer | rustfmt | rustc | 4 |
| Java / Ruby / PHP / Perl | - | - | yes | - |

A formatter or server that is not installed is skipped silently. Install it and it starts
working, no config change needed.

### Google C++ style for C and C++

Google has no separate C style guide, so C files use the same clang-format style as C++.
If a project has its own `.clang-format`, that file wins. Without one, Google style is used.
To pin Google style inside a project:

```sh
clang-format --style=Google -dump-config > .clang-format
```

## Project layout

```text
nvim-config/
├── init.lua                 entry point
├── install.sh               installer (Termux + Linux)
├── lua/
│   ├── config/              core settings
│   │   ├── init.lua         loads every module (with error isolation)
│   │   ├── options.lua      editor options
│   │   ├── lazy.lua         plugin manager bootstrap
│   │   ├── colors.lua       highlight tweaks
│   │   ├── autocmds.lua     indentation rules and helpers
│   │   ├── keymaps.lua      global keymaps
│   │   ├── insert_guard.lua insert mode only with "i"
│   │   ├── diagnostics.lua  diagnostic display
│   │   ├── statusline.lua   statusline with error counters
│   │   ├── lsp.lua          language servers and LSP keys
│   │   └── run.lua          <F5> runner
│   └── plugins/             one file per plugin (loaded by lazy.nvim)
├── lazy-lock.json           pinned plugin versions
├── .github/workflows/       CI (installer syntax check and dry run)
├── .editorconfig
├── .stylua.toml
├── CHANGELOG.md
└── LICENSE
```

## Customize

| I want to... | Edit |
|--------------|------|
| Add a language server | add `name = "program"` to the `servers` table in `lua/config/lsp.lua` |
| Add a formatter | add the filetype to `formatters_by_ft` in `lua/plugins/formatting.lua` |
| Add a plugin | create `lua/plugins/<name>.lua` that returns a lazy.nvim spec |
| Change indentation | `lua/config/autocmds.lua` |
| Run another language with `<F5>` | add an entry to `runners` in `lua/config/run.lua` |
| Change or remove a keymap | `lua/config/keymaps.lua` |
| Slow down or speed up `<leader>` keys | `timeoutlen` in `lua/config/options.lua` (default 400) |
| Switch the color scheme | `lua/plugins/colorscheme.lua` |

Format Lua files with `stylua .` (settings in `.stylua.toml`).

## Updating

**The config itself**

```sh
cd ~/nvim-config && git pull
```

**Plugins**

```vim
:Lazy update     " update everything
:Lazy restore    " go back to the versions in lazy-lock.json
```

`lazy-lock.json` pins every plugin to an exact commit. Commit it, and run `:Lazy restore`
if an update ever breaks something.

**Tools**: run `bash install.sh` again. It skips what is installed and updates the rest.

## Platform notes

### Termux

- **Icons show as boxes:** the terminal needs a Nerd Font. `install.sh` installs one; restart
  Termux afterwards. Manual way: copy a `*NerdFont*-Regular.ttf` to `~/.termux/font.ttf`
  and run `termux-reload-settings`.
- **Clipboard:** install the *Termux:API* app and `pkg install termux-api`.
- **Treesitter parsers do not install:** `tree-sitter --version` must be 0.26.1 or newer.
  Everything else still works without it (regex highlighting).
- **Termux was killed and you lost your place:** open the file again and choose **R**ecover
  at the swap file prompt, then restore your files with `<leader>sl`.
- **Downloads fail or are very slow:** run `termux-change-repo` and pick another mirror.
- **Mason is not used:** most of its downloads are built for glibc and do not run on Termux.
  Install tools with `pkg` or `npm` instead (the installer does it for you).

### Linux

- **`nvim: command not found` after install:** open a new terminal, or run
  `export PATH="$HOME/.local/bin:$PATH"`. The installer offers to make this permanent.
- **Old Neovim in the distro repo** (common on Ubuntu LTS and Debian): the installer downloads
  the official build to `~/.local/opt` and links it as `~/.local/bin/nvim`.
- **Alpine (musl):** official Neovim binaries do not run on musl. Use the `neovim` package
  from the Alpine repositories (edge/community if the stable one is too old).
- **WSL:** install the Nerd Font on Windows and select it in Windows Terminal. The installer
  skips the font inside WSL.
- **SSH / headless server:** the font belongs on the machine you connect from, so the
  installer skips it there.
- **Read-only or immutable systems** (Silverblue, SteamOS, NixOS): system packages cannot be
  installed. Use `--no-deps` and provide the tools through the system's own mechanism.

## Troubleshooting

| Problem | Fix |
|---------|-----|
| Something looks wrong | `:checkhealth`, then `:messages` |
| A plugin broke after an update | `:Lazy restore` |
| No completion or hover for a language | `:LspServers`, install the missing server |
| Format on save does nothing | `:ConformInfo`, install the formatter |
| Want to start fresh | `rm -rf ~/.local/share/nvim ~/.local/state/nvim ~/.cache/nvim` |
| `./install.sh: permission denied` | `chmod +x install.sh`, or `bash install.sh` |
| `bad interpreter` or `\r: command not found` | Windows line endings: `sed -i 's/\r$//' install.sh` |
| Installer prints `needs attention: ...` | fix the cause (usually network or disk space) and run it again; it is safe to repeat |
| `cannot reach github.com` | check your connection or proxy; plugins, Neovim and the font all come from GitHub |
| Plugins did not download | open `nvim` and run `:Lazy sync` |
| `:TSInstallMine` refuses to run | `tree-sitter --version` must be 0.26.1 or newer; run `bash install.sh` again |
| Check a modified `install.sh` | `bash -n install.sh && echo OK` |

## FAQ

**Will it overwrite my current Neovim config?**
No. An existing `~/.config/nvim` is moved to `~/.config/nvim.bak.<date>`. `--uninstall`
restores the newest backup.

**Can I run the installer more than once?**
Yes. Installed packages are skipped and an already-linked config is left alone.

**Why can I not press `a` or `o` to start typing?**
That is the insert guard, made for touch keyboards. Use `i`, or run `:InsertGuard` to turn it
off for the session. To disable it for good, remove its line from `lua/config/init.lua`.

**Why does a language have no completion?**
Its server is not installed. `:LspServers` lists what is missing.

**Does it need a Nerd Font?**
Only for icons. Without one you will see boxes, but everything else works.

**Can I use it without the installer?**
Yes, see [Manual](#manual).

**Does it work on macOS?**
Not officially: the installer supports Termux and Linux. The config itself is plain Lua and
should work wherever Neovim 0.11+ runs.

## Uninstall

```sh
bash install.sh --uninstall
```

removes the link and restores the newest backup of your previous config. Plugins and caches
are kept; the command prints how to remove them too.

## Contributing

Issues and pull requests are welcome. Before opening one:

```sh
bash -n install.sh                          # syntax check
./install.sh --dry-run --yes --no-font      # what CI runs
stylua --check .                            # Lua formatting
```

GitHub Actions runs the installer checks on every push and pull request. Keep the installer
executable in git: `git update-index --chmod=+x install.sh`.

## Credits

Built on the work of these projects:
[lazy.nvim](https://github.com/folke/lazy.nvim),
[tokyonight.nvim](https://github.com/folke/tokyonight.nvim),
[nvim-lspconfig](https://github.com/neovim/nvim-lspconfig),
[nvim-cmp](https://github.com/hrsh7th/nvim-cmp),
[nvim-treesitter](https://github.com/nvim-treesitter/nvim-treesitter),
[telescope.nvim](https://github.com/nvim-telescope/telescope.nvim),
[nvim-tree.lua](https://github.com/nvim-tree/nvim-tree.lua),
[conform.nvim](https://github.com/stevearc/conform.nvim),
[gitsigns.nvim](https://github.com/lewis6991/gitsigns.nvim),
[which-key.nvim](https://github.com/folke/which-key.nvim),
[persistence.nvim](https://github.com/folke/persistence.nvim),
[nvim-autopairs](https://github.com/windwp/nvim-autopairs),
[indent-blankline.nvim](https://github.com/lukas-reineke/indent-blankline.nvim),
[nvim-web-devicons](https://github.com/nvim-tree/nvim-web-devicons) and
[JetBrains Mono](https://www.jetbrains.com/lp/mono/) via
[Nerd Fonts](https://www.nerdfonts.com/).

## License

[MIT](LICENSE)


