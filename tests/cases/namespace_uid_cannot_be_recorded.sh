#!/usr/bin/env bash
# inject creates the namespace but cannot record its UID (a fake mv fails). It
# must fail and delete the namespace at once, while the UID is known for
# certain. If the API's answer is lost, the UID was never known: reset stops.
source "$(dirname "$0")/_lib.sh"
lab="$R/scenarios/service-no-endpoints"
mkdir -p "$MOCK_STATE/bin"
cat >"$MOCK_STATE/bin/mv" <<'SH'
#!/usr/bin/env bash
[[ "$*" != *namespace-* ]] || { echo "mv: cannot move: No space left on device" >&2; exit 1; }
exec /bin/mv "$@"
SH
chmod 755 "$MOCK_STATE/bin/mv"
rc=0; out="$(PATH="$MOCK_STATE/bin:$PATH" "$lab/inject.sh" 2>&1)" || rc=$?
expect_ne "$rc" 0 "inject fails"
[[ ! -e "$MOCK_STATE/ns" ]] || fail "namespace left without a record: $out"
ok "the namespace is deleted at once"
"$lab/reset.sh" >/dev/null 2>&1 || fail "reset failed"
expect_eq "$(state_status)" recovered "nothing left to undo"
rc=0; MOCK_NS_CREATE_LOST=1 "$lab/inject.sh" >/dev/null 2>&1 || rc=$?
expect_ne "$rc" 0 "lost answer: inject fails"
rc=0; "$lab/reset.sh" >/dev/null 2>&1 || rc=$?
expect_eq "$rc" 2 "lost answer: reset stops"
[[ -e "$MOCK_STATE/ns" ]] || fail "lost answer: reset deleted a namespace it cannot prove"
ok "lost answer: the namespace is kept"
