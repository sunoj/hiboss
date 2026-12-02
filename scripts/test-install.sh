#!/bin/sh
# Exercise the installer against local release fixtures and a stub downloader.
# No network requests or Rust compilation are performed.
set -eu
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' 0
mkdir -p "$work/bin" "$work/release" "$work/payload"
cat > "$work/bin/curl" <<'STUB'
#!/bin/sh
set -eu
if [ "$2" = 'https://api.github.com/repos/sunoj/hiboss/releases?per_page=100' ]; then
    echo '[{"tag_name":"ios-v9"},{"tag_name":"cli-v1.13.0"}]'
else
    cp "$FIXTURES/${2#https://github.com/sunoj/hiboss/releases/download/}" "$4"
fi
STUB
cat > "$work/bin/uname" <<'STUB'
#!/bin/sh
case $1 in -s) echo "$TEST_OS" ;; -m) echo "$TEST_ARCH" ;; esac
STUB
chmod +x "$work/bin/curl" "$work/bin/uname"
export FIXTURES="$work/release"
export PATH="$work/bin:$PATH"

make_release_asset() {
    release="$FIXTURES/cli-v$1"
    archive="$release/hiboss-$1-$2.tar.gz"
    mkdir -p "$release"
    printf '#!/bin/sh\necho %s\n' "$3" > "$work/payload/hiboss"
    tar -czf "$archive" -C "$work/payload" hiboss
    shasum -a 256 "$archive" > "$archive.sha256"
}

while read -r TEST_OS TEST_ARCH target; do
    export TEST_OS TEST_ARCH
    make_release_asset 1.13.0 "$target" "$target"
    HIBOSS_INSTALL_DIR="$work/install" SHELL=/bin/zsh sh "$root/scripts/install.sh" > "$work/output"
    installed=$("$work/install/hiboss")
    if [ "$installed" != "$target" ]; then
        echo "FAIL $TEST_OS $TEST_ARCH installed $installed, expected $target" >&2
        exit 1
    fi
    grep -q 'hiboss setup --server' "$work/output"
    grep -q '~/.zshrc' "$work/output"
    printf 'PASS install %s %s\n' "$TEST_OS" "$TEST_ARCH"
done <<'PLATFORMS'
Darwin arm64 aarch64-apple-darwin
Darwin x86_64 x86_64-apple-darwin
Linux x86_64 x86_64-unknown-linux-musl
Linux aarch64 aarch64-unknown-linux-musl
PLATFORMS
export TEST_OS=Linux TEST_ARCH=aarch64
PATH="$work/install:$PATH" HIBOSS_VERSION=cli-v1.13.0 HIBOSS_INSTALL_DIR="$work/install" \
    sh "$root/scripts/install.sh" > "$work/on-path"
grep -q 'hiboss setup --server' "$work/on-path"
if grep -q 'not on your PATH' "$work/on-path"; then
    echo 'FAIL warned about PATH when install dir is already on PATH' >&2
    exit 1
fi
echo 'PASS PATH check omits warning when already on PATH'
make_release_asset 1.12.0 aarch64-unknown-linux-musl 1.12.0
HIBOSS_VERSION=cli-v1.12.0 HIBOSS_INSTALL_DIR="$work/pinned" sh "$root/scripts/install.sh" > "$work/output"
test "$("$work/pinned/hiboss")" = 1.12.0
echo 'PASS pinned version installs the requested release'
printf '%064d\n' 0 > "$FIXTURES/cli-v1.13.0/hiboss-1.13.0-aarch64-unknown-linux-musl.tar.gz.sha256"
if HIBOSS_VERSION=1.13.0 HIBOSS_INSTALL_DIR="$work/rejected" \
    sh "$root/scripts/install.sh" > "$work/output" 2>&1; then
    echo 'FAIL checksum mismatch accepted' >&2
    exit 1
fi
grep -q 'checksum mismatch' "$work/output"
test ! -e "$work/rejected/hiboss"
echo 'PASS checksum mismatch aborts before installation'
