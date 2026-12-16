# Kitty keymaps

`kitty_mod` = `Ctrl+Shift`. Layouts enabled: `splits` (default), `stack`, `tall`.
⚙ = custom binding from `~/.config/kitty/kitty.conf`; others are kitty defaults.

## OS windows
| Keys | Action |
|---|---|
| `Ctrl+Shift+N` ⚙ | New OS window (same cwd) |
| `Ctrl+Shift+F11` | Toggle fullscreen |
| `Ctrl+Shift+F10` | Toggle maximized |

## Panes (kitty calls these "windows" inside a tab)
| Keys | Action |
|---|---|
| `Ctrl+Shift+\` ⚙ | Split side-by-side (vsplit), same cwd |
| `Ctrl+Shift+Enter` ⚙ | Split stacked (hsplit), same cwd |
| `Ctrl+Shift+←/→/↑/↓` ⚙ | Focus neighboring pane |
| `Ctrl+Shift+]` / `[` | Next / previous pane |
| `Ctrl+Shift+1…0` | Focus pane N |
| `Ctrl+Shift+F7` | Visual pane picker (focus) |
| `Ctrl+Shift+F8` | Visual pane picker (swap with) |
| `Ctrl+Alt+←/→/↑/↓` ⚙ | Resize pane |
| `Ctrl+Shift+R` | Interactive resize mode (`Esc` to exit) |
| `Ctrl+Shift+Z` ⚙ | Zoom pane (toggle stack layout) |
| `Ctrl+Shift+F` / `B` | Move pane forward / backward |
| `Ctrl+Shift+\`` | Move pane to top |
| `Ctrl+Shift+L` | Cycle layouts |
| `Ctrl+Shift+W` | Close pane |

## Tabs
| Keys | Action |
|---|---|
| `Ctrl+Shift+T` ⚙ | New tab (same cwd) |
| `Ctrl+Tab` | Next tab |
| `Ctrl+Shift+Tab` | Previous tab |
| `Ctrl+Alt+1…9` | Go to tab N |
| `Ctrl+Shift+.` / `,` | Move tab forward / backward |
| `Ctrl+Shift+Alt+T` ⚙ | Rename tab |
| `Ctrl+Shift+Q` | Close tab |

Note: the default `Ctrl+Shift+←/→` (prev/next tab) is overridden by pane focus ⚙; use `Ctrl+Tab` / `Ctrl+Shift+Tab` for tabs.

## Misc
| Keys | Action |
|---|---|
| `Ctrl+Shift+C` / `V` | Copy / paste (`copy_on_select` is on) |
| `Ctrl+Shift+F5` ⚙ | Reload config |
| `Ctrl+Shift+F9` ⚙ | Theme picker |
| `Ctrl+Shift+=` ⚙ / `-` | Font size up / down (`Ctrl+Shift+Backspace` resets) |
| `Ctrl+Shift+H` | Scrollback in pager |
| `Ctrl+Shift+Page Up/Down` | Scroll by page |
| `Ctrl+Shift+Delete` | Clear terminal |
| `Ctrl+Shift+F2` | Edit kitty.conf |
