#!/bin/bash
# Discovers Swift declarations, focused XCTest classes, and window-using test files.
# Exports discovery functions sourced by verify-tier.sh.
# Dependencies: macOS awk, grep, sort, git, and the caller's root/temp paths.

swift_symbols() {
    local mode=$1
    shift
    awk -v mode="$mode" '
        function emit() {
            # The preceding newline also covers a declaration at the start of the file.
            # Never parse the end of backingScaleFactor as an actor declaration.
            pattern = "[^[:alnum:]_](struct|class|enum|actor|protocol|extension)"
            pattern = pattern "[[:space:]]+[A-Za-z_][A-Za-z_0-9]*"
            while (match(text, pattern)) {
                declaration = substr(text, RSTART + 1)
                token = substr(text, RSTART + 1, RLENGTH - 1)
                split(token, words, /[[:space:]]+/)
                name = words[2]
                prefix = substr(text, 1, RSTART)
                text = substr(text, RSTART + RLENGTH)
                if (mode == "helpers" && words[1] != "extension" &&
                    prefix ~ /(^|[[:space:]])(fileprivate|private)[[:space:]]+(final[[:space:]]+)?$/) continue
                if (name ~ /^(func|var|let|subscript)$/) continue
                sub(/\{.*/, "", declaration)
                if (mode == "types" || mode == "helpers") print name
                if (mode == "classes" && words[1] == "class" &&
                    declaration ~ /:[[:space:]]*(XCTest\.)?XCTestCase([^A-Za-z_0-9]|$)/) print name
                if (mode == "view" && declaration ~ /:/ &&
                    declaration ~ /([^A-Za-z_0-9]|^)View([^A-Za-z_0-9]|$)/) print name
            }
        }
        FNR == 1 { emit(); text = "" }
        { sub(/\/\/.*$/, ""); text = text "\n" $0 }
        END { emit() }
    ' "$@" | LC_ALL=C sort -u
}

# Batch the file search. Empty matches are normal. A failed read must stop planning.
matching_files() {
    local file status=0
    local -a paths=()
    while IFS= read -r file; do paths+=("$file"); done < "$1"
    [ "${#paths[@]}" -gt 0 ] || return 0
    shift
    LC_ALL=C grep -l "$@" "${paths[@]}" || status=$?
    [ "$status" -le 1 ] || return "$status"
}

source_content() {
    if [ -f "$root/$1" ]; then
        cat "$root/$1"
    elif [ "$explicit" = true ]; then
        return 0
    elif git -C "$root" cat-file -e "HEAD:$1" 2>/dev/null; then
        git -C "$root" show "HEAD:$1"
    elif git -C "$root" cat-file -e "$base:$1" 2>/dev/null; then
        git -C "$root" show "$base:$1"
    fi
}

discover_windows() {
    local file
    local -a batch
    local markers='NSWindow|NSPanel|NSHostingView|NSHostingController|orderFront|makeKeyAndOrderFront'
    markers="$markers|screencapture|IslandPanelController"
    : > "$temp/window-files"
    matching_files "$temp/mac-tests" -E "$markers" > "$temp/new-windows"
    # Follow each newly discovered helper once, including wrappers around other helpers.
    while [ -s "$temp/new-windows" ]; do
        batch=()
        while IFS= read -r file; do
            batch+=("$file")
        done < "$temp/new-windows"
        swift_symbols helpers "${batch[@]}" > "$temp/window-symbols"
        cat "$temp/new-windows" >> "$temp/window-files"
        [ -s "$temp/window-symbols" ] || break
        LC_ALL=C sort -u -o "$temp/window-files" "$temp/window-files"
        LC_ALL=C comm -23 "$temp/mac-tests" "$temp/window-files" > "$temp/unclassified"
        matching_files "$temp/unclassified" -F -w -f "$temp/window-symbols" > "$temp/new-windows"
    done
}

select_classes() {
    local file classes destination
    [ -s "$temp/names" ] || return 0
    matching_files "$temp/$1-tests" -F -w -f "$temp/names" > "$temp/matches"
    while IFS= read -r file; do
        classes=$(swift_symbols classes "$file")
        [ -n "$classes" ] || continue
        matched=true
        destination="$temp/logic"
        if [ "$1" = kit ]; then
            destination="$temp/kit"
        elif grep -F -x -q "$file" "$temp/window-files"; then
            destination="$temp/windows"
        fi
        printf '%s\n' "$classes" >> "$destination"
    done < "$temp/matches"
}

discover_source() {
    local name
    source_content "$1" > "$temp/source"
    swift_symbols types "$temp/source" > "$temp/names"
    name=${1##*/}
    printf '%s\n' "${name%.swift}" >> "$temp/names"
    [ -z "$(swift_symbols view "$temp/source")" ] || views=true
    matched=false
    select_classes mac
    case "$1" in HibossKit/*) select_classes kit ;; esac
    if [ "$matched" = false ]; then
        printf 'warning: no test references %s; add a focused test\n' "$1" >> "$temp/warnings"
    fi
}
