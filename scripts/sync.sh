#!/usr/bin/env bash
# Copies this repository from the Mac into the control-plane VM, reproducibly.
# Run it ON THE MAC, from anywhere inside the repo. Works with macOS bash 3.2.
#
# Steps:
#   1. Pack only the files git tracks (no stale or untracked files), with the
#      working-tree content, so uncommitted edits are tested too.
#   2. Take the lab lock in the VM; refuse if inject/reset/selftest holds it.
#   3. Unpack into a fresh staging folder in the VM and validate it
#      (bash -n on every script, required files present).
#   4. Only then swap it in. The previous copy is kept as <dir>.prev.
#   5. Record the revision in <dir>/.lab-revision (read by selftest.sh).
#
# Usage: scripts/sync.sh [vm]        (default vm: controlplane)
# Env:   LAB_DIR  path in the VM     (default: /home/ubuntu/k8s-break-fix-lab)
set -euo pipefail

VM="${1:-controlplane}"
LAB_DIR="${LAB_DIR:-/home/ubuntu/k8s-break-fix-lab}"

die() {
  printf '[sync] ERROR: %s\n' "$*" >&2
  exit 2
}
log() { printf '[sync] %s\n' "$*" >&2; }

command -v multipass >/dev/null 2>&1 || die "multipass not found. Run this on the Mac, not inside a VM."
cd "$(git rev-parse --show-toplevel 2>/dev/null)" || die "Not inside the k8s-break-fix-lab git repository."
[[ -f scripts/lib.sh && -d scenarios ]] || die "This does not look like the k8s-break-fix-lab repository."

multipass exec "$VM" -- true 2>/dev/null || die "Cannot reach VM '${VM}' (multipass list, then multipass start ${VM})."

revision="$(git rev-parse --short HEAD)"
branch="$(git rev-parse --abbrev-ref HEAD)"
if [[ -n "$(git status --porcelain --untracked-files=no)" ]]; then
  revision="${revision}-dirty"
  log "Uncommitted changes in tracked files are included (revision ${revision})."
fi

tmp_tar="/tmp/k8s-break-fix-lab-sync.tar"

# 1. Pack tracked files only; no macOS metadata.
log "Packing $(git ls-files | wc -l | tr -d ' ') tracked files from ${branch} @ ${revision}."
git ls-files -z | COPYFILE_DISABLE=1 tar --null --no-xattrs -T - -cf - |
  multipass exec "$VM" -- bash -c "cat > ${tmp_tar}" ||
  die "Could not copy the archive into ${VM}."

# 2-5. In the VM: lock check, staged unpack, validation, swap.
# Remote exit codes: 3 lock held | 4 validation failed | 5 swap failed.
rc=0
multipass exec "$VM" -- bash -s -- "$LAB_DIR" "$tmp_tar" "$branch" "$revision" <<'REMOTE' || rc=$?
set -euo pipefail
lab_dir="$1" tar_file="$2" branch="$3" revision="$4"
stage="${lab_dir}.new"
lock="$HOME/.k8s-break-fix/lock"

# Hold the lab lock for the whole swap, so no inject/reset/selftest can start
# halfway through it.
mkdir -p "$(dirname "$lock")"
chmod 700 "$(dirname "$lock")"
exec 9>"$lock"
if ! flock -n 9; then
  echo "A lab operation is running (lock held); not syncing." >&2
  exit 3
fi

rm -rf "$stage"
mkdir -p "$stage"
tar -xf "$tar_file" -C "$stage"
rm -f "$tar_file"

# Validate before touching the current copy.
fails=0
while IFS= read -r -d '' f; do
  bash -n "$f" 2>/dev/null || { echo "syntax error: ${f#"$stage"/}" >&2; fails=$((fails + 1)); }
done < <(find "$stage" -name '*.sh' -print0)
for need in scripts/lib.sh scripts/random.sh README.md; do
  [[ -f "$stage/$need" ]] || { echo "missing: $need" >&2; fails=$((fails + 1)); }
done
if ((fails > 0)); then
  echo "Validation failed; the current copy in ${lab_dir} is unchanged." >&2
  exit 4
fi
printf 'branch=%s\nrevision=%s\nsynced=%s\n' "$branch" "$revision" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >"$stage/.lab-revision"

# Swap: keep one previous copy for rollback.
rm -rf "${lab_dir}.prev"
if [[ -d "$lab_dir" ]]; then
  mv "$lab_dir" "${lab_dir}.prev" || exit 5
fi
mv "$stage" "$lab_dir" || { [[ -d "${lab_dir}.prev" ]] && mv "${lab_dir}.prev" "$lab_dir"; exit 5; }
echo "$(find "$lab_dir" -type f | wc -l) files in ${lab_dir} (${branch} @ ${revision}); previous copy in ${lab_dir}.prev"
REMOTE

case "$rc" in
  0) log "Done." ;;
  3) die "A lab operation is running in ${VM}. Wait for it to finish, then sync again." ;;
  4) die "The new copy failed validation; the VM copy was left unchanged." ;;
  *) die "Sync failed in ${VM} (exit ${rc}). Check ${LAB_DIR} and ${LAB_DIR}.prev." ;;
esac
