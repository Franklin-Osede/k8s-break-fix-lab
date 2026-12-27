#!/usr/bin/env bash
# inject creates the namespace but cannot record its UID: a fake mv fails, or
# namespace-uid is a directory (a plain mv would move the file into it and
# succeed). It must fail and delete the namespace at once, by the UID it just
# got. Regression: with the directory inject went active without a usable record
# (found by Codex's review of ec82645). If the API's answer is lost, the UID was never known: reset stops.
source "$(dirname "$0")/_lib.sh"
lab="$R/scenarios/service-no-endpoints"
mkdir -p "$MOCK_STATE/bin"
cat >"$MOCK_STATE/bin/mv" <<'SH'
#!/usr/bin/env bash
[[ "$*" != *namespace-* ]] || { echo "mv: cannot move: No space left on device" >&2; exit 1; }
exec /bin/mv "$@"
SH
chmod 755 "$MOCK_STATE/bin/mv"
undone() { # <label>: the last inject really created a namespace and deleted that one
  local uid
  expect_ne "$rc" 0 "$1: inject fails"
  uid="$(sed -n 's/^created //p' "$MOCK_STATE/log-ns" 2>/dev/null)"
  [[ -n "$uid" ]] || fail "$1: test setup: no namespace was ever created: $out"
  expect_eq "$(cat "$MOCK_STATE/log-ns")" "created $uid"$'\n'"deleted $uid by uid" "$1: created, then deleted by that UID"
  expect_ne "$(state_status)" active "$1: state is not active"
  rm -f "$MOCK_STATE/log-ns"
}
rc=0; out="$(PATH="$MOCK_STATE/bin:$PATH" "$lab/inject.sh" 2>&1)" || rc=$?
undone "mv fails"
"$lab/reset.sh" >/dev/null 2>&1 || fail "reset failed"
expect_eq "$(state_status)" recovered "nothing left to undo"
mkdir "$HOME/.k8s-break-fix/namespace-uid"
rc=0; out="$("$lab/inject.sh" 2>&1)" || rc=$?
undone "namespace-uid is a directory"
rm -rf "$HOME/.k8s-break-fix/namespace-uid"
"$lab/reset.sh" >/dev/null 2>&1 || fail "reset failed"
rc=0; MOCK_NS_CREATE_LOST=1 "$lab/inject.sh" >/dev/null 2>&1 || rc=$?
expect_ne "$rc" 0 "lost answer: inject fails"
rc=0; "$lab/reset.sh" >/dev/null 2>&1 || rc=$?
expect_eq "$rc" 2 "lost answer: reset stops"
[[ -e "$MOCK_STATE/ns" ]] || fail "lost answer: reset deleted a namespace it cannot prove"
ok "lost answer: the namespace is kept"
