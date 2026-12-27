#!/usr/bin/env bash
# Labs 6, 8 and 9: the object changes right before the drill's F01 patch. The
# patch tests the injected value, so it is rejected, the change stays and the
# drill stops there. Regression: F01 replaced the value unconditionally (found by Codex's review of e2cb3d9).
source "$(dirname "$0")/_lib.sh"
for lab in service-no-endpoints service-wrong-targetport readiness-probe-failing; do
  rm -rf "$MOCK_STATE"/ns* "$MOCK_STATE"/svc-* "$MOCK_STATE"/probe-path "$HOME/.k8s-break-fix" "${MOCK_STATE:?}/run"
  "$R/scenarios/$lab/inject.sh" >/dev/null 2>&1 || fail "$lab: inject failed"
  export RUN_DIR="$MOCK_STATE/run"; mkdir -p "$RUN_DIR"
  rc=0; MOCK_SVC_CONCURRENT=1 MOCK_DEPLOY_CONCURRENT=1 "$R/scenarios/$lab/drill.sh" fix node01 >/dev/null 2>&1 || rc=$?
  expect_ne "$rc" 0 "$lab: the drill's fix fails"
  case "$lab" in
    readiness-probe-failing) expect_eq "$(cat "$MOCK_STATE/probe-path")" /index.html "$lab: the change is kept" ;;
    *) expect_eq "$(cat "$MOCK_STATE/svc-selector")/$(cat "$MOCK_STATE/svc-target")" "other/9090" "$lab: the change is kept" ;;
  esac
  ! grep -q '### F02' "$RUN_DIR/transcript.md" || fail "$lab: the drill went on after a rejected patch"
  ok "$lab: the drill stops at F01"
done
