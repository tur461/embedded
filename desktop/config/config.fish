set -g fish_greeting

# PATH
fish_add_path -g $HOME/.local/bin $HOME/.cargo/bin $HOME/go/bin $HOME/.pyenv/bin $HOME/.pyenv/shims

# Environment
set -gx EDITOR nvim
set -gx VISUAL nvim
set -gx PAGER less
set -gx MANPAGER "nvim +Man!"
set -gx TERMINAL kitty
set -gx BROWSER brave
set -gx ELECTRON_OZONE_PLATFORM_HINT wayland
set -gx MOZ_ENABLE_WAYLAND 1
set -gx QT_QPA_PLATFORM "wayland;xcb"
set -gx PYENV_ROOT $HOME/.pyenv
set -gx BOOST_ROOT /usr/local
set -gx LD_LIBRARY_PATH /usr/local/lib $LD_LIBRARY_PATH
set -gx CPLUS_INCLUDE_PATH /usr/local/include $CPLUS_INCLUDE_PATH

# nvm: put the newest node on PATH without sourcing the bash-only nvm.sh
set -l node_dir (ls -d $HOME/.nvm/versions/node/* 2>/dev/null | sort -V | tail -1)
test -n "$node_dir"; and fish_add_path -g $node_dir/bin

# Start sway on tty1 (login shell only); falls back to the shell if sway exits
if status is-login; and test -z "$WAYLAND_DISPLAY" -a "$XDG_VTNR" = 1; and not test -f ~/.config/fish/no-autosway
    # Hyprland if ~/.config/fish/use-hyprland exists; if it fails/exits, sway starts as the fallback
    if test -f ~/.config/fish/use-hyprland; and command -q start-hyprland
        start-hyprland
    end
    sway
end

if status is-interactive
    alias kal kalibrate-rtlsdr
    alias scrt 'swaymsg output DP-1 transform'

    if command -q eza
        alias ls 'eza --icons --group-directories-first'
        alias ll 'eza -lah --icons --git --group-directories-first'
        alias lt 'eza --tree --level=2 --icons'
    end
    command -q bat; and alias cat 'bat --paging=never --style=plain'
    command -q btop; and alias top btop

    abbr -a gs 'git status -sb'
    abbr -a ga 'git add'
    abbr -a gc 'git commit'
    abbr -a gp 'git push'
    abbr -a gd 'git diff'
    abbr -a gl 'git log --oneline --graph --decorate -20'
    abbr -a lg lazygit
    abbr -a v nvim
    abbr -a d docker
    abbr -a dc 'docker compose'
    abbr -a up 'sudo pacman -Syu'
    abbr -a ..  'cd ..'
    abbr -a ... 'cd ../..'

    command -q zoxide; and zoxide init fish | source
    command -q fzf; and fzf --fish | source
    command -q starship; and starship init fish | source
end
