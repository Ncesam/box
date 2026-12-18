#!/usr/bin/env bash
# Установка go-task (https://taskfile.dev) на Linux.
#
# Использование:
#   ./scripts/install_task.sh [--version v3.54.0|latest] [--dir /usr/local/bin] [--force]
#
# Переменные окружения:
#   TASK_VERSION      Версия go-task (по умолчанию v3.54.0; можно указать latest)
#   TASK_INSTALL_DIR  Каталог установки (по умолчанию /usr/local/bin)
set -Eeuo pipefail

DEFAULT_VERSION="v3.54.0"
VERSION="${TASK_VERSION:-$DEFAULT_VERSION}"
INSTALL_DIR="${TASK_INSTALL_DIR:-/usr/local/bin}"
FORCE=0

usage() {
  cat <<'EOF'
Установка go-task на Linux.

Использование:
  install_task.sh [опции]

Опции:
  -v, --version <ver>   Версия для установки (по умолчанию v3.54.0, или latest)
  -d, --dir <path>      Каталог установки бинарника (по умолчанию /usr/local/bin)
  -f, --force           Переустановить, даже если нужная версия уже установлена
  -h, --help            Показать эту справку
EOF
}

die() {
  printf 'install_task: ошибка: %s\n' "$*" >&2
  exit 1
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    -v|--version)
      [ "$#" -ge 2 ] || die "ключ $1 требует аргумент"
      VERSION="$2"
      shift 2
      ;;
    -d|--dir)
      [ "$#" -ge 2 ] || die "ключ $1 требует аргумент"
      INSTALL_DIR="$2"
      shift 2
      ;;
    -f|--force)
      FORCE=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      die "неизвестный аргумент: $1 (см. --help)"
      ;;
  esac
done

os="$(uname -s)"
if [ "$os" != "Linux" ]; then
  die "поддерживается только Linux (обнаружено: $os)"
fi

machine="$(uname -m)"
case "$machine" in
  x86_64|amd64)   arch="amd64" ;;
  aarch64|arm64)  arch="arm64" ;;
  armv7l|armv7*)  arch="arm" ;;
  i386|i686)      arch="386" ;;
  *)              die "неподдерживаемая архитектура: $machine" ;;
esac

for cmd in curl tar sha256sum install; do
  command -v "$cmd" >/dev/null 2>&1 || die "не найдена обязательная утилита: $cmd"
done

if [ "$VERSION" = "latest" ]; then
  VERSION="$(
    curl -fsSL "https://api.github.com/repos/go-task/task/releases/latest" \
      | sed -nE 's/^[[:space:]]*"tag_name":[[:space:]]*"([^"]+)".*/\1/p' \
      | head -n1
  )"
  [ -n "$VERSION" ] || die "не удалось определить последнюю версию через GitHub API"
fi

case "$VERSION" in
  v*) ;;
  *)  VERSION="v$VERSION" ;;
esac

target_bin="$INSTALL_DIR/task"
if [ "$FORCE" -eq 0 ] && [ -x "$target_bin" ]; then
  installed_ver="$("$target_bin" --version 2>/dev/null | sed -nE 's/.*([0-9]+\.[0-9]+\.[0-9]+).*/v\1/p' | head -n1 || true)"
  if [ -n "$installed_ver" ] && [ "$installed_ver" = "$VERSION" ]; then
    printf 'install_task: task %s уже установлен в %s\n' "$VERSION" "$target_bin"
    exit 0
  fi
fi

tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT

archive="task_linux_${arch}.tar.gz"
base_url="https://github.com/go-task/task/releases/download/${VERSION}"

printf 'install_task: загрузка %s (%s)...\n' "$VERSION" "$arch"
curl -fsSL -o "$tmp_dir/$archive" "$base_url/$archive"
curl -fsSL -o "$tmp_dir/checksums.txt" "$base_url/task_checksums.txt"

expected_sha="$(awk -v file="$archive" '$2 == file { print $1; exit }' "$tmp_dir/checksums.txt")"
[ -n "$expected_sha" ] || die "не найдена контрольная сумма для $archive"

actual_sha="$(sha256sum "$tmp_dir/$archive" | awk '{ print $1 }')"
if [ "$expected_sha" != "$actual_sha" ]; then
  die "контрольная сумма не совпала (ожидалось $expected_sha, получено $actual_sha)"
fi

tar -xzf "$tmp_dir/$archive" -C "$tmp_dir" task
[ -f "$tmp_dir/task" ] || die "бинарник task не найден в архиве"

run_install() {
  "$@" mkdir -p "$INSTALL_DIR"
  "$@" install -m 0755 "$tmp_dir/task" "$target_bin"
}

if [ -d "$INSTALL_DIR" ] && [ -w "$INSTALL_DIR" ]; then
  run_install
elif [ ! -d "$INSTALL_DIR" ] && [ -w "$(dirname "$INSTALL_DIR")" ]; then
  run_install
elif [ "${EUID:-$(id -u)}" -eq 0 ]; then
  run_install
elif command -v sudo >/dev/null 2>&1; then
  printf 'install_task: требуются права root для записи в %s (используется sudo)\n' "$INSTALL_DIR"
  run_install sudo
else
  die "нет прав на запись в $INSTALL_DIR и не найден sudo; укажите --dir \"\$HOME/.local/bin\""
fi

printf 'install_task: установлено %s (%s)\n' "$target_bin" "$("$target_bin" --version)"

case ":$PATH:" in
  *":$INSTALL_DIR:"*) ;;
  *)
    printf 'install_task: предупреждение: %s отсутствует в PATH\n' "$INSTALL_DIR" >&2
    ;;
esac
