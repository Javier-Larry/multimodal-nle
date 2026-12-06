#!/bin/sh
# System-level Python migration: install python.org 3.12.10, back up and remove 3.11.
# Run with administrator privileges. The backup and package stay inside this repo.
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PKG="${CUTPRO_PKG:-$ROOT/tools/.toolchain/downloads/python-3.12.10-macos11.pkg}"
BACKUP="${CUTPRO_BACKUP:-$ROOT/tools/.backup}"
FRAMEWORK="/Library/Frameworks/Python.framework/Versions"
OLD="$FRAMEWORK/3.11"
NEW="$FRAMEWORK/3.12"
OLD_APP="/Applications/Python 3.11"
BIN="/usr/local/bin"

if [ "$(id -u)" -ne 0 ]; then
  echo "system-python-migrate: run as root" >&2
  exit 1
fi

if [ ! -f "$PKG" ]; then
  echo "system-python-migrate: missing $PKG" >&2
  exit 1
fi

mkdir -p "$BACKUP"

if [ -d "$OLD" ]; then
  echo "backing up Python 3.11 framework..."
  tar -czf "$BACKUP/python-3.11-framework.tar.gz" -C "$FRAMEWORK" 3.11
fi

if [ -d "$OLD_APP" ]; then
  echo "backing up Python 3.11 app..."
  tar -czf "$BACKUP/python-3.11-app.tar.gz" -C /Applications "Python 3.11"
fi

if [ -d "$BIN" ]; then
  ls -l "$BIN" | awk '/Python.framework\/Versions\/3.11/ {print}' > "$BACKUP/python-3.11-symlinks.txt" || true
fi
ls -la "$FRAMEWORK" > "$BACKUP/python-framework-versions.txt" || true

echo "installing Python 3.12.10..."
xattr -dr com.apple.quarantine "$PKG" 2>/dev/null || true
installer -pkg "$PKG" -target /

if [ ! -x "$NEW/bin/python3.12" ]; then
  echo "system-python-migrate: 3.12 install not found; keeping 3.11" >&2
  exit 1
fi

if [ -L "$FRAMEWORK/Current" ] || [ ! -e "$FRAMEWORK/Current" ]; then
  ln -sfn 3.12 "$FRAMEWORK/Current"
fi

echo "removing Python 3.11..."
rm -rf "$OLD"
rm -rf "$OLD_APP"

# Remove old version-specific symlinks; keep generic ones for the new version.
for name in 2to3-3.11 idle3.11 pip3.11 pydoc3.11 python3.11 python3.11-config python3.11-intel64 python3-intel64; do
  if [ -L "$BIN/$name" ]; then
    target="$(readlink "$BIN/$name" || true)"
    case "$target" in
      *3.11*) rm -f "$BIN/$name" ;;
    esac
  fi
done

# Remove the old package receipts.
for pkgid in \
  org.python.Python.PythonFramework-3.11 \
  org.python.Python.PythonDocumentation-3.11 \
  org.python.Python.PythonApplications-3.11 \
  org.python.Python.PythonUnixTools-3.11
do
  pkgutil --forget "$pkgid" >/dev/null 2>&1 || true
done

# Make sure the generic commands point at 3.12.
link_if_present() {
  name="$1"
  target="$2"
  if [ -e "$NEW/bin/$target" ]; then
    ln -sfn "$NEW/bin/$target" "$BIN/$name"
  fi
}
link_if_present python3 python3.12
link_if_present python3.12 python3.12
link_if_present python3-config python3.12-config
link_if_present python3.12-config python3.12-config
link_if_present pip3 pip3.12
link_if_present pip3.12 pip3.12
link_if_present idle3 idle3.12
link_if_present pydoc3 pydoc3.12
link_if_present 2to3 2to3-3.12

hash -r 2>/dev/null || true

echo "done"
"$BIN/python3" --version
"$BIN/python3" -c 'import sys; print(sys.executable); print(sys.prefix)'
