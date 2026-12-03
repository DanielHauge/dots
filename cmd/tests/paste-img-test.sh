#!/usr/bin/env bash
# Mock-only regression checks. Usage: bash cmd/tests/paste-img-test.sh
set -euo pipefail

source_file=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../bin" && pwd)/paste-img
bash_path=$(command -v bash)
work=$(mktemp -d /tmp/opencode/paste-img-test.XXXXXX)
trap 'rm -rf -- "$work"' EXIT
mkdir "$work/bin" "$work/output"
export PASTE_IMG_TEST_WORK="$work"
for utility in mktemp rm ln; do
    ln -s "$(command -v "$utility")" "$work/bin/$utility"
done

cat >"$work/bin/date" <<'MOCK'
#!/bin/bash
[[ $# = 1 && $1 = +%Y-%m-%d_%H-%M-%S ]] || exit 91
printf '2026-12-03_12-34-56\n'
MOCK
cat >"$work/bin/wl-paste" <<'MOCK'
#!/bin/bash
set -euo pipefail
if [[ $# = 1 && $1 = --list-types ]]; then
    /bin/cat "$PASTE_IMG_TEST_WORK/types"
    exit "${LIST_EXIT:-0}"
fi
[[ $# = 3 && $1 = --no-newline && $2 = --type ]] || exit 92
printf '%s\n' "$3" >"$PASTE_IMG_TEST_WORK/requested-type"
if [[ ${RACE_PATH:-} ]]; then
    printf 'racing file' >"$RACE_PATH"
fi
/bin/cat "$PASTE_IMG_TEST_WORK/bytes"
exit "${READ_EXIT:-0}"
MOCK
chmod +x "$work/bin/date" "$work/bin/wl-paste"

fail() { printf 'FAIL (%s): %s\n' "$case_name" "$*" >&2; exit 1; }
equal() { [[ $1 = "$2" ]] || fail "expected [$2], got [$1]"; }
reset_case() {
    case_name=$1
    rm -rf -- "$work/output"
    mkdir "$work/output"
    rm -f -- "$work/requested-type"
    printf 'image/png\n' >"$work/types"
    printf '\211PNG\r\n\032\n\000image bytes\n' >"$work/bytes"
    export LIST_EXIT=0 READ_EXIT=0 RACE_PATH=
}
run_command() {
    result=0
    (cd -- "$work/output" && PATH="$work/bin" "$bash_path" "$source_file" "$@") \
        >"$work/stdout" 2>"$work/stderr" || result=$?
    if compgen -G "$work/output/.paste-img.*" >/dev/null; then
        fail 'temporary file left behind'
    fi
}
failed() {
    [[ $result != 0 ]] || fail 'expected failure'
    [[ ! -s $work/stdout ]] || fail 'unexpected success output'
    [[ -s $work/stderr ]] || fail 'missing error message'
}
empty_output() {
    local entries=("$work/output/"*)
    [[ ! -e ${entries[0]} && ! -L ${entries[0]} ]] || fail 'destination left behind'
}
check_bytes() {
    cmp -s "$work/bytes" "$work/output/$1" || fail 'image bytes changed'
}

reset_case 'default filename prefers PNG'
printf 'text/plain\nimage/jpeg\nimage/png\nimage/webp\n' >"$work/types"
run_command
equal "$result" 0
equal "$(<"$work/stdout")" '2026-12-03_12-34-56.png'
equal "$(<"$work/requested-type")" image/png
check_bytes '2026-12-03_12-34-56.png'

reset_case 'explicit path with spaces is literal'
run_command 'my picture.not-png'
equal "$result" 0
equal "$(<"$work/stdout")" 'my picture.not-png'
check_bytes 'my picture.not-png'

reset_case 'absolute path'
run_command "$work/output/absolute.png"
equal "$result" 0
equal "$(<"$work/stdout")" "$work/output/absolute.png"
check_bytes absolute.png

for entry in 'image/jpeg jpg' 'image/webp webp' 'image/svg+xml svg'; do
    read -r type extension <<<"$entry"
    reset_case "non-PNG $type uses first usable image"
    printf 'text/plain\nimage/\nimage/*\n%s\nimage/gif\n' "$type" >"$work/types"
    run_command
    equal "$result" 0
    equal "$(<"$work/requested-type")" "$type"
    equal "$(<"$work/stdout")" "2026-12-03_12-34-56.$extension"
    check_bytes "2026-12-03_12-34-56.$extension"
done

for types in text/plain ''; do
    reset_case "no image [$types]"
    printf '%s\n' "$types" >"$work/types"
    run_command
    failed
    grep -q 'no usable image' "$work/stderr"
    empty_output
    [[ ! -e $work/requested-type ]] || fail 'image read attempted'
done

reset_case 'listing failure rejects partial types'
export LIST_EXIT=1
run_command
failed
grep -q 'could not read clipboard types' "$work/stderr"
empty_output

reset_case 'read failure removes partial image'
export READ_EXIT=1
run_command partial.png
failed
grep -q 'could not read clipboard image' "$work/stderr"
empty_output

reset_case 'empty image read'
: >"$work/bytes"
run_command empty.png
failed
grep -q 'image is empty' "$work/stderr"
empty_output

for kind in file directory symlink dangling; do
    reset_case "existing $kind is protected"
    case $kind in
        file) printf 'original' >"$work/output/existing" ;;
        directory) mkdir "$work/output/existing" ;;
        symlink)
            printf 'original' >"$work/target"
            ln -s "$work/target" "$work/output/existing"
            ;;
        dangling) ln -s "$work/missing" "$work/output/existing" ;;
    esac
    run_command existing
    failed
    grep -q 'already exists' "$work/stderr"
    case $kind in
        file) equal "$(<"$work/output/existing")" original ;;
        directory) [[ -d $work/output/existing ]] || fail 'directory replaced' ;;
        symlink)
            [[ -L $work/output/existing ]] || fail 'symlink replaced'
            equal "$(<"$work/target")" original
            ;;
        dangling)
            [[ -L $work/output/existing && ! -e $work/missing ]] || fail 'dangling symlink replaced'
            ;;
    esac
done

reset_case 'destination created during read is protected'
export RACE_PATH="$work/output/race.png"
run_command race.png
failed
equal "$(<"$work/output/race.png")" 'racing file'

reset_case 'help works without clipboard dependency'
mv "$work/bin/wl-paste" "$work/wl-paste.saved"
run_command --help
equal "$result" 0
grep -q 'Usage: paste-img' "$work/stdout"
empty_output
run_command
failed
grep -q 'wl-paste is required' "$work/stderr"
empty_output
mv "$work/wl-paste.saved" "$work/bin/wl-paste"

for argument in '' --unknown -x; do
    reset_case "invalid argument [$argument]"
    run_command "$argument"
    failed
    grep -q 'Usage: paste-img' "$work/stderr"
    empty_output
done
reset_case 'too many arguments'
run_command one two
failed
grep -q 'Usage: paste-img' "$work/stderr"
empty_output

for path in missing/file.png missing/; do
    reset_case "invalid path [$path]"
    run_command "$path"
    failed
    empty_output
done

printf 'paste-img mock regressions passed\n'
