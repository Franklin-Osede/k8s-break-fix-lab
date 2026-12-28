#!/usr/bin/env bash
# The namespace is ours only if its UID is the recorded one. With any doubt about
# the record (missing, unreadable, empty, malformed, another UID) or leftovers
# next to it, reset must stop, keep the namespace and leave every file as it is.
# Regressions (found by Codex's reviews of b6afdb2 and 16fd91e): ownership was
# deduced from a mark on the namespace when the record was unreadable or a
# rename had failed, so a namespace that copied the mark was deleted; and a
# stale pending file replaced the valid record; and a NUL byte, which Bash drops,
# went unnoticed (review of ec82645).
source "$(dirname "$0")/_lib.sh"
lab="$R/scenarios/service-no-endpoints"; dir="$HOME/.k8s-break-fix"; rec="$dir/namespace-uid"
# Checksums, not contents: $(...) drops NUL bytes and final newlines.
snapshot() { (cd "$dir" && find . -name 'namespace-*' | sort | while read -r f; do echo "$f"; sha256sum "$f" 2>/dev/null || true; done); }
stops() { # <label>
  local n rc out before
  before="$(snapshot)"
  for n in 1 2; do
    rc=0; out="$("$lab/reset.sh" 2>&1)" || rc=$?
    [[ -e "$MOCK_STATE/ns" ]] || fail "$1: reset $n deleted the namespace"
    expect_eq "$rc" 2 "$1: reset $n stops"
    grep -q "kubectl delete namespace break-fix-app" <<<"$out" || fail "$1: no way out offered: $out"
    expect_eq "$(snapshot)" "$before" "$1: reset $n leaves the files as they are"
    expect_ne "$(state_status)" recovered "$1: reset $n: state not recovered"
  done
}
"$lab/inject.sh" >/dev/null 2>&1 || fail "inject failed"
uid="$(cat "$rec" 2>/dev/null)" || fail "inject recorded no UID"
mark="$(cat "$MOCK_STATE/ns-mark")"
expect_eq "$uid" "$(cat "$MOCK_STATE/ns-uid")" "inject records the UID the API returned"

rm -f "$rec"; stops "missing"
mkdir "$rec"; stops "unreadable"; rmdir "$rec"
: >"$rec"; stops "empty"
echo 'x|y; z' >"$rec"; stops "malformed"
printf '%s\0%s\n' "${uid:0:4}" "${uid:4}" >"$rec"; stops "NUL byte inside the right UID"
printf '%s' "$uid" >"$rec"; stops "cut short (no final newline)"
printf '%s\n%s\n' "$uid" "$uid" >"$rec"; stops "two lines"
echo "uid-of-an-older-one" >"$rec"; stops "another UID"
# A failed rename: the right UID is only in the temporary file.
rm -f "$rec"; echo "$uid" >"$rec.tmp"; stops "only the temporary file"
# Leftovers of older versions of this lab, all with the right values.
echo "$mark" >"$dir/namespace-pending"; echo "$mark $uid" >"$dir/namespace-record"; stops "files of older versions"
# With the valid record, leftovers change nothing.
echo "20260101T000000Z-1-1 uid-old" >"$dir/namespace-pending"; echo "$uid" >"$rec"
"$lab/reset.sh" >/dev/null 2>&1 || fail "reset failed with the valid record"
[[ ! -e "$MOCK_STATE/ns" ]] || fail "namespace left"
expect_eq "$(state_status)" recovered "with the valid record reset finishes, whatever is next to it"
