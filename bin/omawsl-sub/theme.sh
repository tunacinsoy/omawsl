#!/usr/bin/env bash
set -euo pipefail

[[ -n "${_OMAWSL_THEME_SOURCED:-}" ]] && return 0
_OMAWSL_THEME_SOURCED=1

_OMAWSL_THEME_SUB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OMAWSL_ROOT_DIR="$(cd "$_OMAWSL_THEME_SUB_DIR/../.." && pwd)"
# shellcheck source=../../install/lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"
# shellcheck source=windows-terminal.sh
source "$_OMAWSL_THEME_SUB_DIR/windows-terminal.sh"
# shellcheck source=../../install/terminal/app-herdr.sh
source "$OMAWSL_ROOT_DIR/install/terminal/app-herdr.sh"
# shellcheck source=../../themes/set-vscode-theme.sh
source "$OMAWSL_ROOT_DIR/themes/set-vscode-theme.sh"

declare -ga _OMAWSL_THEMES=(
  catppuccin
  dracula
  everforest
  gruvbox
  kanagawa
  matte-black
  nord
  one-dark
  osaka-jade
  ristretto
  rose-pine
  solarized
  tokyo-night
)

# Themes that map to a built-in opencode preset (opencode.ai/docs/themes/).
declare -gA _OMAWSL_OPENCODE_PRESET=(
  [tokyo-night]=tokyonight
  [everforest]=everforest
  [catppuccin]=catppuccin
  [gruvbox]=gruvbox
  [kanagawa]=kanagawa
  [nord]=nord
  [one-dark]=one-dark
)

# omawsl_theme_names
omawsl_theme_names() {
  printf '%s\n' "${_OMAWSL_THEMES[@]}"
}

# omawsl_theme_is_valid <folder_name>
# Captures omawsl_theme_names into a string (avoiding SIGPIPE under pipefail)
# and checks membership in pure bash with zero external forks.
omawsl_theme_is_valid() {
  local name="$1"
  [[ -n "$name" ]] || return 1
  local names
  names="$(omawsl_theme_names)"
  [[ $'\n'"$names"$'\n' == *$'\n'"$name"$'\n'* ]]
}

# omawsl_theme_display_name <folder_name>
# Title-cases a hyphenated theme folder name (e.g. "rose-pine" -> "Rose Pine").
omawsl_theme_display_name() {
  local IFS='-' word result=""
  local -a words=()
  read -ra words <<< "$1"
  for word in "${words[@]}"; do
    result+="${result:+ }${word^}"
  done
  printf '%s\n' "$result"
}

# omawsl_theme_folder_name <name>
# Lowercases and hyphenates a theme name (idempotent on folder form).
omawsl_theme_folder_name() {
  local lower="${1,,}"
  printf '%s\n' "${lower// /-}"
}

# omawsl_theme_opencode_preset <folder_name>
omawsl_theme_opencode_preset() {
  local name="${1:-}"
  [[ -n "$name" ]] || return 1
  local preset="${_OMAWSL_OPENCODE_PRESET[$name]:-}"
  [[ -n "$preset" ]] || return 1
  printf '%s\n' "$preset"
}

# omawsl_theme_apply_opencode <folder_name>
omawsl_theme_apply_opencode() {
  local name="$1"
  command -v opencode &>/dev/null || return 0
  command -v jq &>/dev/null || return 0

  local preset
  preset="$(omawsl_theme_opencode_preset "$name")" || return 0

  local config_file="$HOME/.config/opencode/tui.json"
  mkdir -p "$(dirname "$config_file")"
  if [[ ! -f "$config_file" ]]; then
    # shellcheck disable=SC2016
    printf '{"$schema": "https://opencode.ai/tui.json"}\n' > "$config_file"
  fi

  local tmp
  tmp="$(mktemp)"
  jq --arg theme "$preset" '.theme = $theme' "$config_file" > "$tmp"
  mv "$tmp" "$config_file"
}

# _omawsl_sed_replace_in_file <file> <sed_expr>
# Portable atomic in-place sed replacement (works on both GNU and BSD sed).
_omawsl_sed_replace_in_file() {
  local file="$1" expr="$2"
  local tmp
  tmp="$(mktemp)"
  sed "$expr" "$file" > "$tmp"
  mv "$tmp" "$file"
}

# omawsl_theme_apply <folder_name>
# Applies one theme across zellij, btop, Neovim, starship, VS Code/Cursor,
# opencode, Herdr, and Windows Terminal.
omawsl_theme_apply() {
  local name="$1"
  local theme_dir="$OMAWSL_ROOT_DIR/themes/$name"

  if ! omawsl_theme_is_valid "$name"; then
    printf "omawsl: unknown theme '%s'\n" "$name" >&2
    printf 'Valid themes: %s\n' "${_OMAWSL_THEMES[*]}" >&2
    return 1
  fi

  mkdir -p "$HOME/.config/zellij/themes"
  cp "$theme_dir/zellij.kdl" "$HOME/.config/zellij/themes/$name.kdl"
  if [[ -f "$HOME/.config/zellij/config.kdl" ]]; then
    _omawsl_sed_replace_in_file "$HOME/.config/zellij/config.kdl" "s/theme \".*\"/theme \"$name\"/g"
  fi

  if [[ -f "$HOME/.config/btop/btop.conf" ]]; then
    mkdir -p "$HOME/.config/btop/themes"
    cp "$theme_dir/btop.theme" "$HOME/.config/btop/themes/$name.theme"
    _omawsl_sed_replace_in_file "$HOME/.config/btop/btop.conf" "s/color_theme = \".*\"/color_theme = \"$name\"/g"
  fi

  if [[ -d "$HOME/.config/nvim" ]]; then
    mkdir -p "$HOME/.config/nvim/lua/plugins"
    cp "$theme_dir/neovim.lua" "$HOME/.config/nvim/lua/plugins/theme.lua"
  fi

  cp "$theme_dir/starship.toml" "$HOME/.config/starship.toml"
  cp "$theme_dir/starship-plain.toml" "$HOME/.config/starship-plain.toml"

  omawsl_theme_apply_vscode "$theme_dir"
  omawsl_theme_apply_opencode "$name"
  omawsl_herdr_apply_theme "$name"
  omawsl_theme_apply_windows_terminal "$theme_dir/windows-terminal-scheme.json"
}

# omawsl_theme_command [name]
omawsl_theme_command() {
  local input="${1:-}" name

  if [[ -z "$input" ]]; then
    local -a labels=()
    local n
    while IFS= read -r n; do
      [[ -z "$n" ]] && continue
      labels+=("$(omawsl_theme_display_name "$n")")
    done < <(omawsl_theme_names)

    local choice
    choice="$(printf '%s\n' "${labels[@]}" | gum choose --header "Choose your theme")" || choice=""
    [[ -n "$choice" ]] || return 0
    name="$(omawsl_theme_folder_name "$choice")"
  else
    name="$(omawsl_theme_folder_name "$input")"
  fi

  omawsl_theme_apply "$name"
}
