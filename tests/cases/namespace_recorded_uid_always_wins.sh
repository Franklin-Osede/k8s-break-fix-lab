#!/usr/bin/env bash
# The UID recorded at creation always wins over anything read later. Removing
# the pending file fails (a fake rm), somebody replaces the namespace by one with
# the same annotation and another UID, and reset runs: it must keep both the
# namespace and the record. Regression: the pending mark made reset record the
# new UID over the original one and delete the namespace (found by Codex's
# review of b6afdb2).
source "$(dirname "$0")/_lib.sh"
lab="$R/scenarios/service-no-endpoints"; dir="$HOME/.k8s-break-fix"
mkdir -p "$MOCK_STATE/bin"
cat >"$MOCK_STATE/bin/rm" <<'SH'
#!/usr/bin/env bash
for f in "$@"; do
  [[ "$f" != */namespace-pending || ! -e "$f" ]] || { echo "rm: cannot remove '$f': Operation not permitted" >&2; exit 1; }
done
exec /bin/rm "$@"
SH
chmod 755 "$MOCK_STATE/bin/rm"
kept() { # <label>: two resets, both must keep namespace and record
  local n rc before
  before="$(cat "$dir/namespace-record")"
  printf 'uid-of-somebody-else' >"$MOCK_STATE/ns-uid"
  for n in 1 2; do
    rc=0; "$lab/reset.sh" >/dev/null 2>&1 || rc=$?
    [[ -e "$MOCK_STATE/ns" ]] || fail "$1: reset $n deleted the replacement"
    expect_eq "$rc" 2 "$1: reset $n stops"
    expect_eq "$(cat "$dir/namespace-record" 2>/dev/null)" "$before" "$1: reset $n keeps the original record"
  done
}
# A. The pending file cannot be removed while inject and reset run.
export PATH="$MOCK_STATE/bin:$PATH"
"$lab/inject.sh" >/dev/null 2>&1 || true
[[ -s "$dir/namespace-record" ]] || fail "test setup: no record"
kept "rm fails"
# B. Both files exist with the same mark, and rm works again.
export PATH="${PATH#"$MOCK_STATE/bin:"}"
cut -d' ' -f1 "$dir/namespace-record" >"$dir/namespace-pending"
kept "leftover pending mark"
# C. A pending creation whose UID was already known needs that UID too.
mv "$dir/namespace-record" "$dir/namespace-pending"
rc=0; "$lab/reset.sh" >/dev/null 2>&1 || rc=$?
[[ -e "$MOCK_STATE/ns" ]] || fail "known UID, not yet recorded: reset deleted the replacement"
expect_eq "$rc" 2 "known UID, not yet recorded: reset stops"
