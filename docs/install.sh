#!/bin/sh
# Installs Microcyte from its latest release on GitHub:
#
#   curl -fsSL https://filipecabaco.github.io/microcyte/install.sh | sh
#
# MICROCYTE_INSTALL  the folder it goes to (default: ~/.local/bin)
# MICROCYTE_VERSION  a certain release, such as v0.0.1 (default: the latest)
set -eu

fail() { echo "microcyte: $1" >&2; exit 1; }

checksum() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d ' ' -f 1
}

# Everything is in a function, so that a download that breaks off runs nothing.
main() {
  for tool in curl tar; do command -v "$tool" >/dev/null 2>&1 || fail "this needs $tool"; done

  system=$(uname -s)
  machine=$(uname -m)
  # A shell that runs under Rosetta says that the machine is an Intel one.
  if [ "$system" = Darwin ] && [ "$(sysctl -n hw.optional.arm64 2>/dev/null || true)" = 1 ]; then machine=arm64; fi
  case "$system" in
    Darwin) system=macos ;;
    Linux) system=linux ;;
    *) fail "there is no release for $system. On Windows it runs inside of WSL." ;;
  esac
  case "$machine" in
    arm64 | aarch64) machine=arm64 ;;
    x86_64 | amd64) machine=x86_64 ;;
    *) fail "there is no release for $machine" ;;
  esac

  file="microcyte-$system-$machine.tar.gz"
  version=${MICROCYTE_VERSION:-latest}
  if [ "$version" = latest ]; then
    from="https://github.com/filipecabaco/microcyte/releases/latest/download"
  else
    from="https://github.com/filipecabaco/microcyte/releases/download/$version"
  fi
  to=${MICROCYTE_INSTALL:-$HOME/.local/bin}

  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT
  echo "Downloading $file"
  curl -fsSL --proto '=https' "$from/$file" -o "$work/$file" || fail "could not download $from/$file"
  curl -fsSL --proto '=https' "$from/SHA256SUMS" -o "$work/SHA256SUMS" || fail "could not download the checksums"

  want=$(grep " $file\$" "$work/SHA256SUMS" | cut -d ' ' -f 1)
  [ -n "$want" ] || fail "the release has no checksum for $file"
  [ "$(checksum "$work/$file")" = "$want" ] || fail "the checksum of $file is wrong, so nothing was installed"

  tar -xzf "$work/$file" -C "$work" microcyte
  "$work/microcyte" --version >/dev/null 2>&1 || fail "the program does not run on this system"
  mkdir -p "$to"
  # Moved into its place at once, so that one that is running goes on with the old file.
  cp "$work/microcyte" "$to/.microcyte.new"
  chmod 755 "$to/.microcyte.new"
  mv -f "$to/.microcyte.new" "$to/microcyte"

  echo "Installed $("$to/microcyte" --version) to $to/microcyte"
  echo
  case ":$PATH:" in
    *":$to:"*) start=microcyte ;;
    *)
      start="$to/microcyte"
      echo "$to is not in your PATH. To change that:"
      echo "  export PATH=\"$to:\$PATH\""
      echo
      ;;
  esac
  echo "Start it, and connect from another terminal:"
  echo "  $start --dir ./data --port 5433"
  echo "  psql -h 127.0.0.1 -p 5433 postgres"
}

main "$@"
