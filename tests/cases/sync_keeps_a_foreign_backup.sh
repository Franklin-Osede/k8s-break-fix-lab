#!/usr/bin/env bash
# sync.sh replaces <dir>.prev only if it made it. Regression: any directory with that
# name was deleted.
source "$(dirname "$0")/_lib.sh"
repo="$HOME/repo" vm="$HOME/vm"
mkdir -p "$HOME/bin" "$vm" "$repo"
cp -R "$R/." "$repo/"
rm -rf "$repo/.git"
git -C "$repo" init -q
git -C "$repo" add -A
git -C "$repo" -c user.name=test -c user.email=test@example.invalid commit -qm test
printf '#!/bin/bash\nshift 3\nexec "$@"\n' >"$HOME/bin/multipass"   # exec <vm> --
chmod +x "$HOME/bin/multipass"
sync() { rc=0; out="$(cd "$repo" && PATH="$HOME/bin:$PATH" LAB_DIR="$vm/lab" scripts/sync.sh 2>&1)" || rc=$?; }
mkdir "$vm/lab.prev"; echo mine >"$vm/lab.prev/notes"
sync; expect_eq "$rc" 2 "sync refuses: $out"
expect_eq "$(cat "$vm/lab.prev/notes")" mine "the other directory is kept"
[[ ! -e "$vm/lab" ]] || fail "something was synced"
rm -r "$vm/lab.prev"
for n in 1 2 3; do sync; expect_eq "$rc" 0 "sync $n, with its own copies: $out"; done
[[ -f "$vm/lab/.lab-revision" && -f "$vm/lab.prev/.lab-revision" ]] || fail "no previous copy kept"
expect_eq "$(find "$vm" -maxdepth 1 -name 'lab.new.*' | wc -l | tr -d ' ')" 0 "no staging folder left"
