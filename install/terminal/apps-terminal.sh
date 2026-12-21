#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/../.." && pwd)"; unset _d
fi
# shellcheck source=../lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"

# Always-on terminal tooling across the Ubuntu 24.04+ floor.
# fastfetch and lazygit are installed from GitHub releases because Ubuntu's
# universe packages only exist on 25.04+/25.10+.
omawsl_install_terminal_apps() {
  omawsl_apt_update_once
  sudo apt-get install -y fzf ripgrep bat eza zoxide plocate apache2-utils fd-find gh btop jq bash-completion netcat-openbsd

  omawsl_install_lazydocker
  omawsl_install_zellij
  omawsl_install_lazygit
  omawsl_install_fastfetch
  omawsl_install_starship
  omawsl_install_zellij_config
  omawsl_install_btop_config
  omawsl_install_starship_config
  omawsl_install_cli
}

# omawsl_github_binary_install <url> <binary>
omawsl_github_binary_install() {
  local url="$1" binary="$2"
  curl -fsSL "$url" | tar -xz -C /tmp "$binary"
  sudo install -m 0755 "/tmp/$binary" "/usr/local/bin/$binary"
  rm -f "/tmp/$binary"
}

_omawsl_dpkg_arch_x86_or_arm64() {
  case "$(dpkg --print-architecture)" in
    arm64) echo "arm64" ;;
    *) echo "x86_64" ;;
  esac
}

omawsl_lazydocker_arch() { _omawsl_dpkg_arch_x86_or_arm64; }
omawsl_lazygit_arch()    { _omawsl_dpkg_arch_x86_or_arm64; }

omawsl_fastfetch_arch() {
  case "$(dpkg --print-architecture)" in
    arm64) echo "aarch64" ;;
    *) echo "amd64" ;;
  esac
}

# starship publishes a glibc build for x86_64 and musl-only for aarch64.
omawsl_starship_asset() {
  case "$(uname -m)" in
    aarch64) echo "starship-aarch64-unknown-linux-musl.tar.gz" ;;
    *) echo "starship-x86_64-unknown-linux-gnu.tar.gz" ;;
  esac
}

# Unguarded *_install_steps functions are reused directly by `omawsl update`
# (orphan-tools.sh) so updating an existing binary bypasses the command -v guard.

omawsl_lazydocker_install_steps() {
  local version arch
  version="$(omawsl_github_latest_tag jesseduffield/lazydocker)"
  [[ -n "$version" ]] || return 1
  arch="$(omawsl_lazydocker_arch)"
  omawsl_github_binary_install \
    "https://github.com/jesseduffield/lazydocker/releases/download/v${version}/lazydocker_${version}_Linux_${arch}.tar.gz" \
    lazydocker
}

omawsl_install_lazydocker() {
  command -v lazydocker &>/dev/null && return 0
  omawsl_lazydocker_install_steps
}

omawsl_zellij_install_steps() {
  local arch
  arch="$(uname -m)"
  omawsl_github_binary_install \
    "https://github.com/zellij-org/zellij/releases/latest/download/zellij-${arch}-unknown-linux-musl.tar.gz" \
    zellij
}

omawsl_install_zellij() {
  command -v zellij &>/dev/null && return 0
  omawsl_zellij_install_steps
}

omawsl_lazygit_install_steps() {
  local version arch
  version="$(omawsl_github_latest_tag jesseduffield/lazygit)"
  [[ -n "$version" ]] || return 1
  arch="$(omawsl_lazygit_arch)"
  omawsl_github_binary_install \
    "https://github.com/jesseduffield/lazygit/releases/download/v${version}/lazygit_${version}_linux_${arch}.tar.gz" \
    lazygit
}

omawsl_install_lazygit() {
  command -v lazygit &>/dev/null && return 0
  omawsl_lazygit_install_steps
}

omawsl_fastfetch_install_steps() {
  local arch tmp_deb
  arch="$(omawsl_fastfetch_arch)"
  tmp_deb="$(mktemp --suffix=.deb)"
  curl -fsSL -o "$tmp_deb" \
    "https://github.com/fastfetch-cli/fastfetch/releases/latest/download/fastfetch-linux-${arch}.deb"
  sudo apt-get install -y "$tmp_deb"
  rm -f "$tmp_deb"
}

omawsl_install_fastfetch() {
  command -v fastfetch &>/dev/null && return 0
  omawsl_fastfetch_install_steps
}

omawsl_starship_install_steps() {
  local asset
  asset="$(omawsl_starship_asset)"
  omawsl_github_binary_install \
    "https://github.com/starship/starship/releases/latest/download/${asset}" \
    starship
}

omawsl_install_starship() {
  command -v starship &>/dev/null && return 0
  omawsl_starship_install_steps
}

omawsl_install_starship_config() {
  omawsl_copy_config_if_absent \
    "$OMAWSL_ROOT_DIR/configs/starship-plain.toml" \
    "$HOME/.config/starship-plain.toml"
}

omawsl_install_btop_config() {
  omawsl_copy_config_if_absent \
    "$OMAWSL_ROOT_DIR/configs/btop.conf" \
    "$HOME/.config/btop/btop.conf"
}

# Re-pins pane_frame_style "full" if missing (zellij 0.45+ defaults to "titles"
# and rewrites config.kdl on schema bumps). Content-checked and idempotent.
omawsl_zellij_ensure_pane_frame_style() {
  local config_file="$HOME/.config/zellij/config.kdl" line
  [[ -f "$config_file" ]] || return 0
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ "$line" =~ ^[[:space:]]*pane_frame_style([[:space:]]|$) ]] && return 0
  done < "$config_file"
  cat >> "$config_file" <<'EOF'

// omawsl: pin the classic full-box pane frame - zellij's own default changed
// to "titles" in 0.45.0, and zellij regenerates config.kdl on schema bumps.
pane_frame_style "full"
EOF
  echo "omawsl: added pane_frame_style \"full\" to $config_file (missing - possibly reset by zellij's own config auto-migration, or predating this setting)."
}

omawsl_install_zellij_config() {
  local config_file="$HOME/.config/zellij/config.kdl"
  if [[ -f "$config_file" ]]; then
    omawsl_zellij_ensure_pane_frame_style
    return 0
  fi
  omawsl_copy_config_if_absent "$OMAWSL_ROOT_DIR/configs/zellij.kdl" "$config_file"
}

# Thin wrapper in ~/.local/bin/omawsl invoking `bash` explicitly so git
# checkouts authored on Windows without +x still execute cleanly.
omawsl_install_cli() {
  mkdir -p "$HOME/.local/bin"
  cat > "$HOME/.local/bin/omawsl" <<EOF
#!/usr/bin/env bash
exec bash "$OMAWSL_ROOT_DIR/bin/omawsl" "\$@"
EOF
  chmod +x "$HOME/.local/bin/omawsl"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  omawsl_install_terminal_apps
fi
