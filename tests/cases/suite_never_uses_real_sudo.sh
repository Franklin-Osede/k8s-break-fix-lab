#!/usr/bin/env bash
# The suite must not touch the machine it runs on. Regression: on a VM called
# controlplane, lab_on_node ran "sudo -n bash -s" for real (Labs 4 and 11).
source "$(dirname "$0")/_lib.sh"
for tool in kubectl ssh sudo hostname; do
  expect_eq "$(command -v "$tool")" "$R/tests/mocks/$tool" "$tool is the fake one"
done
rc=0; sudo -n true 2>/dev/null || rc=$?
expect_ne "$rc" 0 "the fake sudo always refuses"
source "$R/scripts/lib.sh"
for node in controlplane node01; do
  rc=0; lab_on_node "$node" 'sudo -n bash -s' <<<'echo real' >/dev/null 2>&1 || rc=$?
  expect_eq "$rc" 10 "$node is reached through the fake ssh"
done
