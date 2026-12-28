#!/usr/bin/env bash
# Lab 11: changes somebody else makes during inject are kept: an edit of the
# manifest stops the swap, and a scaled Deployment rejects the patch.
source "$(dirname "$0")/_lib.sh"
seed_scheduler_manifest
mkdir -p "$HOME/bin"
printf '#!/bin/bash\necho "# edited by somebody else" >>"%s"\nexec /usr/bin/sha256sum "$@"\n' "$SCHEDULER_MANIFEST" >"$HOME/bin/sha256sum"
chmod +x "$HOME/bin/sha256sum"
# Only the call on the new manifest edits: the identity checks read stdin.
sed -i '2s/^/[[ "${1:-}" != *k8s-break-fix-new ]] || /' "$HOME/bin/sha256sum"
rc=0; out="$(PATH="$HOME/bin:$PATH" "$LAB11/inject.sh" controlplane 2>&1)" || rc=$?
expect_eq "$rc" 2 "inject stops: $out"
grep -q "changed meanwhile" <<<"$out" || fail "unexpected output: $out"
expect_eq "$(tail -n 1 "$SCHEDULER_MANIFEST")" "# edited by somebody else" "the other edit is kept"
grep -q 'kube-scheduler\.conf' "$SCHEDULER_MANIFEST" && fail "the manifest was broken all the same"
expect_eq "$(lab11_records)" "" "no records left"
"$LAB11/reset.sh" controlplane >/dev/null 2>&1 || fail "reset failed"
rc=0; out="$(MOCK_REPLICAS_CONCURRENT=1 "$LAB11/inject.sh" controlplane 2>&1)" || rc=$?
expect_eq "$rc" 2 "a rejected patch stops inject: $out"
expect_eq "$(cat "$MOCK_STATE/web-replicas")" 3 "the other scale is kept"
expect_ne "$(state_status)" active "state is not active"
"$LAB11/reset.sh" controlplane >/dev/null 2>&1 || fail "second reset failed"
