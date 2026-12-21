#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/../.." && pwd)"; unset _d
fi
# shellcheck source=../../install/lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"
# shellcheck source=windows-terminal.sh
source "$OMAWSL_ROOT_DIR/bin/omawsl-sub/windows-terminal.sh"
# shellcheck source=../../install/terminal/app-herdr.sh
source "$OMAWSL_ROOT_DIR/install/terminal/app-herdr.sh"
# shellcheck source=../../themes/set-vscode-theme.sh
source "$OMAWSL_ROOT_DIR/themes/set-vscode-theme.sh"

declare -ga OMAWSL_THEMES=(
  catppuccin dracula everforest gruvbox kanagawa matte-black
  nord one-dark osaka-jade ristretto rose-pine solarized tokyo-night
)

declare -gA _OMAWSL_OPENCODE_PRESET=(
  [tokyo-night]=tokyonight
  [everforest]=everforest
  [catppuccin]=catppuccin
  [gruvbox]=gruvbox
  [kanagawa]=kanagawa
  [nord]=nord
  [one-dark]=one-dark
)

omawsl_theme_names() {
  printf '%s\n' "${OMAWSL_THEMES[@]}"
}

# Drains omawsl_theme_names into a variable before checking (no grep, no SIGPIPE).
omawsl_theme_is_valid() {
  local target="$1" names
  names="$(omawsl_theme_names)"
  omawsl_lines_has "$names" "$target"
}

# Pure-bash Title Case ("rose-pine" -> "Rose Pine").
omawsl_theme_display_name() {
  local -a words=()
  local w out=""
  IFS='-' read -ra words <<< "$1"
  for w in "${words[@]}"; do
    out+="${out:+ }${w^}"
  done
  printf '%s\n' "$out"
}

# Pure-bash slugification ("Rose Pine" -> "rose-pine"); idempotent on folder form.
omawsl_theme_folder_name() {
  local lower="${1,,}"
  printf '%s\n' "${lower// /-}"
}

omawsl_theme_opencode_preset() {
  [[ -n "${_OMAWSL_OPENCODE_PRESET[$1]+x}" ]] || return 1
  printf '%s\n' "${_OMAWSL_OPENCODE_PRESET[$1]}"
}

omawsl_theme_apply_opencode() {
  local name="$1"
  command -v opencode &>/dev/null || return 0
  command -v jq &>/dev/null || return 0

  local preset
  preset="$(omawsl_theme_opencode_preset "$name")" || return 0

  local config_file="$HOME/.config/opencode/tui.json"
  mkdir -p "${config_file%/*}"
  [[ -f "$config_file" ]] || echo '{"$schema": "https://opencode.ai/tui.json"}' > "$config_file"

  local tmp
  tmp="$(mktemp)"
  jq --arg theme "$preset" '.theme = $theme' "$config_file" > "$tmp"
  mv "$tmp" "$config_file"
}

omawsl_theme_apply() {
  local name="$1"
  local theme_dir="$OMAWSL_ROOT_DIR/themes/$name"

  if ! omawsl_theme_is_valid "$name"; then
    echo "omawsl: unknown theme '$name'" >&2
    echo "Valid themes: ${OMAWSL_THEMES[*]}" >&2
    return 1
  fi

  mkdir -p "$HOME/.config/zellij/themes"
  cp "$theme_dir/zellij.kdl" "$HOME/.config/zellij/themes/$name.kdl"
  if [[ -f "$HOME/.config/zellij/config.kdl" ]]; then
    omawsl_sed_replace "$HOME/.config/zellij/config.kdl" "s/theme \".*\"/theme \"$name\"/g"
  fi

  if [[ -f "$HOME/.config/btop/btop.conf" ]]; then
    mkdir -p "$HOME/.config/btop/themes"
    cp "$theme_dir/btop.theme" "$HOME/.config/btop/themes/$name.theme"
    omawsl_sed_replace "$HOME/.config/btop/btop.conf" "s/color_theme = \".*\"/color_theme = \"$name\"/g"
  fi

  if [[ -d "$HOME/.config/nvim" ]]; then
    mkdir -p "$HOME/.config/nvim/lua/plugins"
    cp "$theme_dir/neovim.lua" "$HOME/.config/nvim/lua/plugins/theme.lua"
  fi

  mkdir -p "$HOME/.config"
  cp "$theme_dir/starship.toml" "$HOME/.config/starship.toml"
  cp "$theme_dir/starship-plain.toml" "$HOME/.config/starship-plain.toml"

  omawsl_theme_apply_vscode "$theme_dir"
  omawsl_theme_apply_opencode "$name"
  omawsl_herdr_apply_theme "$name"
  omawsl_theme_apply_windows_terminal "$theme_dir/windows-terminal-scheme.json"
}

omawsl_theme_command() {
  local input="${1:-}" name
  if [[ -z "$input" ]]; then
    local -a labels=() words=()
    local n w out
    for n in "${OMAWSL_THEMES[@]}"; do
      out=""
      IFS='-' read -ra words <<< "$n"
      for w in "${words[@]}"; do
        out+="${out:+ }${w^}"
      done
      labels+=("$out")
    done

    local choice
    choice="$(gum choose --header "Choose your theme" <<< "$(printf '%s\n' "${labels[@]}")")" || choice=""
    [[ -n "$choice" ]] || return 0
    name="$(omawsl_theme_folder_name "$choice")"
  else
    name="$(omawsl_theme_folder_name "$input")"
  fi

  omawsl_theme_apply "$name"
}
