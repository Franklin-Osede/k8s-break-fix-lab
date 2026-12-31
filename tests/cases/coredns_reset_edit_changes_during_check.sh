#!/usr/bin/env bash
# Lab 7: a working edit is changed again while reset checks the names. The new
# Corefile was never proven to work, so the saved original stays.
source "$(dirname "$0")/_lib.sh"
LAB="$R/scenarios/coredns-broken"
ORIG="$HOME/.k8s-break-fix/coredns-broken/Corefile.orig"
seed_corefile
"$LAB/inject.sh" >/dev/null 2>&1 || fail "inject failed"
sed -i 's/kubernets cluster/kubernetes cluster/; 1i # a comment of ours' "$MOCK_STATE/Corefile"
# A kubectl that adds a line to the Corefile right after the first name lookup.
mkdir "$MOCK_STATE/bin"
cat >"$MOCK_STATE/bin/kubectl" <<WRAP
#!/usr/bin/env bash
rc=0; "$R/tests/mocks/kubectl" "\$@" || rc=\$?
if [[ "\$*" == *nslookup* && ! -e "$MOCK_STATE/changed" ]]; then
  touch "$MOCK_STATE/changed"; echo "# later" >>"$MOCK_STATE/Corefile"
fi
exit "\$rc"
WRAP
chmod +x "$MOCK_STATE/bin/kubectl"
rc=0; out="$(PATH="$MOCK_STATE/bin:$PATH" "$LAB/reset.sh" 2>&1)" || rc=$?
expect_eq "$rc" 1 "reset does not finish: $out"
[[ -s "$ORIG" ]] || fail "the saved original is gone"
expect_eq "$(state_status)" active "still active"
"$LAB/reset.sh" >/dev/null 2>&1 || fail "the next reset failed"
expect_eq "$(state_status)" recovered "the next reset checks again and recovers"
expect_eq "$(tail -n 1 "$MOCK_STATE/Corefile")" "# later" "the change is kept"
