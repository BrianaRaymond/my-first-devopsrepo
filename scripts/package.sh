#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(sed -n 's/^const Version = "\([0-9][0-9.]*\)"$/\1/p' main.go)
test -n "$version"
dpkg --validate-version "$version"
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
chmod 0755 "$root"
mkdir -p "$root/DEBIAN" "$root/usr/bin" dist
install -m 0755 dist/syspulse "$root/usr/bin/syspulse"
cat > "$root/DEBIAN/control" <<EOF
Package: syspulse
Version: ${version}
Section: utils
Priority: optional
Architecture: amd64
Maintainer: DevOps Team <devops@example.com>
Description: Lightweight CLI tool for a system health snapshot
 Reads /proc and reports uptime, load average and memory info.
EOF
deb="dist/syspulse_${version}_amd64.deb"
dpkg-deb --build --root-owner-group "$root" "$deb"
dpkg-deb --info "$deb" | tee dist/package-info.txt
dpkg-deb --contents "$deb"
if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  printf 'pkg_ver=%s\ndeb_path=%s\n' "$version" "$deb" >> "$GITHUB_OUTPUT"
fi
