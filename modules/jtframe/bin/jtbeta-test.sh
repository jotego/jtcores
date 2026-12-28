#!/usr/bin/env bash
set -euo pipefail

main() {
    setup
    test_new_key
    test_publish
    test_publish_twice
    test_bad_arguments
    test_no_login
    test_secret_fails
    test_mixed_keys
    test_release_check
    echo PASS
}

setup() {
    script_dir=$(cd -- "$(dirname -- "$0")" && pwd)
    work=$(mktemp -d)
    trap 'rm -rf -- "$work"' EXIT
    export GIT_CONFIG_GLOBAL=$work/gitconfig GIT_CONFIG_NOSYSTEM=1
    git config --global user.name test
    git config --global user.email test@example.invalid
    git config --global init.defaultBranch master
    export JTUTIL=$work/jtutil GH_LOG=$work/gh.log GH_FAIL=
    make_stub
    printf '\1\2\3\4' > "$work/beta.bin"
    make_repo jtutil beta.bin
    printf '*.zip\n' > "$JTUTIL/.gitignore"
    make_repo jtbeta README.md
    echo draft > "$work/jtbeta/post.md"
    export PATH=$work/stub:$PATH
}

make_stub() {
    mkdir -p "$work/stub"
    cat > "$work/stub/gh" <<'STUB_END'
#!/usr/bin/env bash
if [ "$1" = "$GH_FAIL" ]; then exit 1; fi
if [ "$1" = secret ]; then
    echo "$*" > "$GH_LOG"
    cat > "$GH_LOG.key"
fi
STUB_END
    chmod +x "$work/stub/gh"
}

make_repo() {
    git init -q --bare "$work/$1.git"
    git clone -q "$work/$1.git" "$work/$1" 2> /dev/null
    if [ -e "$work/$2" ]; then cp "$work/$2" "$work/$1"; else echo "$1" > "$work/$1/$2"; fi
    git -C "$work/$1" add "$2"
    git -C "$work/$1" commit -q -m init
    git -C "$work/$1" push -q origin master
}

run() {
    "$script_dir/jtbeta" "$@" > "$work/log" 2>&1
}

commits() {
    git -C "$work/$1" rev-list --count HEAD
}

unpushed() {
    git -C "$work/$1" rev-list --count origin/master..HEAD
}

test_new_key() {
    run || fail "new key"
    [ "$(stat -c %s "$JTUTIL/beta.bin")" = 32 ] || fail "key length"
    [ "$(cat "$GH_LOG")" = "secret set BETAKEY -R jotego/jtcores" ] || fail "gh arguments"
    xxd -r -p "$GH_LOG.key" | cmp - "$JTUTIL/beta.bin" || fail "the secret is not the key"
    [ "$(wc -c < "$GH_LOG.key")" = 64 ] || fail "secret length"
    unzip -p "$JTUTIL/jtbeta.zip" beta.bin | cmp - "$JTUTIL/beta.bin" || fail "zip contents"
    [ "$(unpushed jtutil)" = 1 ] || fail "key commit in jtutil"
    [ "$(commits jtbeta)" = 1 ] || fail "a new key must not reach the supporters"
}

test_publish() {
    run --publish || fail "publish"
    cmp "$work/jtbeta/jtbeta.zip" "$JTUTIL/jtbeta.zip" || fail "published zip"
    cmp "$work/jtbeta/mister/games/mame/jtbeta.zip" "$JTUTIL/jtbeta.zip" || fail "MiSTer zip"
    cmp "$work/jtbeta/pocket/Assets/jtpatreon/common/beta.bin" "$JTUTIL/beta.bin" || fail "Pocket key"
    [ "$(unpushed jtbeta)" = 1 ] || fail "publish commits without pushing"
    [ "$(git -C "$work/jtbeta" status --short)" = "?? post.md" ] || fail "other files committed"
}

test_publish_twice() {
    run --publish || fail "second publish"
    [ "$(commits jtbeta)" = 2 ] || fail "empty commit"
}

test_bad_arguments() {
    if run --publsh; then fail "unknown argument accepted"; fi
    if JTUTIL=$work/none run; then fail "missing folder accepted"; fi
}

test_no_login() {
    expect_no_change auth
}

test_secret_fails() {
    expect_no_change secret
}

expect_no_change() {
    local before
    before=$(md5sum < "$JTUTIL/beta.bin")
    if GH_FAIL=$1 run; then fail "gh $1 failure ignored"; fi
    [ "$(md5sum < "$JTUTIL/beta.bin")" = "$before" ] || fail "key changed after a gh $1 failure"
    [ "$(commits jtutil)" = 2 ] || fail "commit after a gh $1 failure"
}

test_mixed_keys() {
    cp "$JTUTIL/beta.bin" "$work/good.bin"
    head -c 32 /dev/zero > "$JTUTIL/beta.bin"
    if run --publish; then fail "published a zip with another key"; fi
    cp "$work/good.bin" "$JTUTIL/beta.bin"
}

test_release_check() {
    local assets=$work/build/release/pocket/raw/Assets/jtaaa
    (source "$script_dir/jtrelease-funcs"; mkdir "$work/empty"; check_beta_key "$work/empty") 2> /dev/null | grep -q Warning || fail "build without key data"
    mkdir -p "$assets"
    release_mra "$(md5sum < "$JTUTIL/beta.bin" | cut -d' ' -f1)" > "$assets/a.mra"
    (source "$script_dir/jtrelease-funcs"; check_beta_key "$work/build") || fail "good build refused"
    release_mra 0123456789abcdef0123456789abcdef > "$assets/b.mra"
    if (source "$script_dir/jtrelease-funcs"; check_beta_key "$work/build") 2> /dev/null; then fail "build with another key accepted"; fi
}

release_mra() {
    echo "    <rom index=\"17\" zip=\"jtbeta.zip\" md5=\"None\" asm_md5=\"$1\">"
}

fail() {
    echo "FAIL: $*" >&2
    if [ -e "$work/log" ]; then cat "$work/log" >&2; fi
    exit 1
}

main "$@"
