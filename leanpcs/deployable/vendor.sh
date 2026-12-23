#!/bin/sh
# Fetches leanPCS at the commit the prototype pins (leanpcs/Cargo.toml) into vendor/leanPCS and
# applies leanpcs-52-byte-key.patch. Run it before cargo; it does nothing once the current patch is
# applied. LEANPCS_URL overrides where leanPCS is fetched from (a local clone, for instance).
set -eu
cd "$(dirname "$0")"
REV=f1c94d54f19892d6104e1f7f48e5723d6e5d1af2
URL=${LEANPCS_URL:-https://github.com/leanEthereum/leanPCS}
DIR=vendor/leanPCS
PATCH=$PWD/leanpcs-52-byte-key.patch
STAMP=vendor/applied

if [ ! -e "$DIR/.git" ]; then
    rm -rf "$DIR"
    git init -q --object-format=sha1 "$DIR"
    git -C "$DIR" fetch -q --depth 1 "$URL" "$REV"
    git -C "$DIR" -c advice.detachedHead=false checkout -q FETCH_HEAD
fi
if [ "$(git -C "$DIR" rev-parse HEAD)" != "$REV" ]; then
    echo "vendor.sh: $DIR is not at $REV; remove it and run again" >&2
    exit 1
fi
want=$(git hash-object "$PATCH")
if [ -f "$STAMP" ] && [ "$(cat "$STAMP")" = "$want" ]; then
    exit 0
fi
# A pristine tree, then the patch.
git -C "$DIR" checkout -q -- .
git -C "$DIR" clean -fdq
git -C "$DIR" apply "$PATCH"
echo "$want" >"$STAMP"
echo "vendor.sh: leanPCS $REV, patched with $(basename "$PATCH")"
