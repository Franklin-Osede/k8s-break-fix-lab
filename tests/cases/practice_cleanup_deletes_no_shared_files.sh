#!/usr/bin/env bash
# The shared cleanup of the timed tasks deletes no files, and a page removes ~/$NS only
# if it created that folder without mkdir -p, so never one that was already there.
# Regression: it ran rm -rf on ~/cka-<lab> for every lab.
source "$(dirname "$0")/_lib.sh"
! grep -nE '\brm -' "$R/practice/README.md" || fail "the shared cleanup deletes files"
found=0
for page in "$R"/practice/[0-9]*.md; do
  grep -qE '^rm -r' "$page" || continue
  found=$((found + 1))
  grep -qE '^mkdir ~/"\$NS"' "$page" || fail "$(basename "$page") deletes a folder it did not create"
done
expect_eq "$found" 3 "pages that remove their own folder"
