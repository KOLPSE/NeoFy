#!/usr/bin/env bash
set -euo pipefail

source /etc/os-release
if [ "${ID:-}" != arch ]; then
  echo 'Este script requiere la VM Arch Linux.' >&2
  exit 1
fi

packages=(
  clang cmake ninja pkgconf gcc git curl unzip zip xz file python rust \
  gtk3 mesa libepoxy libayatana-appindicator ayatana-ido webkit2gtk-4.1 libsecret \
  libpulse openssl xorg-server-xvfb xorg-xauth dbus
)

tools="$CI_PROJECT_DIR/.ci-tools"
sdk="$tools/flutter-3.44.6"
mkdir -p "$tools"

pacman_log="$tools/pacman.log"
if ! sudo -n pacman -S --needed --noconfirm "${packages[@]}" 2>&1 | tee "$pacman_log"; then
  # Conserva el plan de versiones del índice instalado cuando un mirror lo rota.
  mapfile -t missing < <(sed -n "s/.*failed retrieving file '\([^']*\)'.*404.*/\1/p" "$pacman_log" | sort -u)
  if [ "${#missing[@]}" -eq 0 ]; then
    exit 1
  fi
  archive_cache="$tools/arch-package-cache"
  mkdir -p "$archive_cache"
  plan="$(pacman -Sp --needed --print-format '%n %f' "${packages[@]}")"
  for file in "${missing[@]}"; do
    name="$(awk -v file="$file" '$2 == file { print $1; exit }' <<< "$plan")"
    if [[ ! "$name" =~ ^[a-z0-9@._+-]+$ || ! "$file" =~ ^[a-zA-Z0-9@._:+-]+\.pkg\.tar\.zst$ ]]; then
      echo "No se pudo identificar en el índice el paquete $file." >&2
      exit 1
    fi
    url="https://archive.archlinux.org/packages/${name:0:1}/$name/${file//:/%3A}"
    curl -fsSL --retry 2 -o "$archive_cache/$file" "$url"
    curl -fsSL --retry 2 -o "$archive_cache/$file.sig" "$url.sig"
  done
  sudo -n pacman -S --needed --noconfirm --cachedir /var/cache/pacman/pkg \
    --cachedir "$archive_cache" "${packages[@]}"
fi

if [ ! -x "$sdk/bin/flutter" ]; then
  git clone --depth 1 --branch 3.44.6 https://github.com/flutter/flutter.git "$sdk"
fi

export PATH="$sdk/bin:$PATH"
# Los compiladores de Flutter pueden agotar la cuota de /tmp en la VM.
export TMPDIR="$CI_PROJECT_DIR/.tmp-flutter"
mkdir -p "$TMPDIR"
export PUB_CACHE="$tools/pub-cache"
export CARGO_HOME="$tools/cargo"
export XDG_CACHE_HOME="$tools/cache"
export CMAKE_BUILD_PARALLEL_LEVEL=2
# CMake 4 requiere declarar el mínimo para plugins Flutter antiguos.
export CMAKE_POLICY_VERSION_MINIMUM=3.5
flutter --version
cargo --version
