#!/usr/bin/env bash
# Copies this repository from the Mac into the control-plane VM, reproducibly.
# Run it ON THE MAC, from anywhere inside the repo. Works with macOS bash 3.2.
#
# One pipeline, no shared temporary file:
#   Mac:  pack the files git tracks (working-tree content, no macOS metadata)
#    |
#   VM:   1. take the lab lock (refuse if inject/reset/selftest holds it)
#         2. unpack the stream into a unique staging folder next to the lab
#         3. validate it: complete archive, bash -n on every script, required
#            files present and executable
#         4. only then swap it in; the previous copy is kept as <dir>.prev
#         5. record branch and revision in <dir>/.lab-revision (for selftest.sh)
#   Any failure before step 4 removes the staging folder and leaves the
#   current copy untouched.
#
# Usage: scripts/sync.sh [vm]        (default vm: controlplane)
# Env:   LAB_DIR  path in the VM     (default: /home/ubuntu/k8s-break-fix-lab)
# Exit:  0 synced | 2 error (nothing changed in the VM unless stated)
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
nfiles="$(git ls-files | wc -l | tr -d ' ')"

# The VM side. Reads the archive from stdin.
# Exit codes: 3 lock held | 4 validation failed | 5 swap failed | 6 bad archive
#             7 <dir>.prev was not made by this script.
read -r -d '' REMOTE <<'EOF' || true
set -euo pipefail
lab_dir="$1" branch="$2" revision="$3" expected="$4"
lock="$HOME/.k8s-break-fix/lock"

# 1. Lock first, before reading anything, and hold it until the swap is done.
mkdir -p "$(dirname "$lock")"
chmod 700 "$(dirname "$lock")"
exec 9>"$lock"
flock -n 9 || { echo "A lab operation is running (lock held); not syncing." >&2; exit 3; }

# 2. Unique staging folder on the same filesystem (so the swap is a rename).
stage="$(mktemp -d "${lab_dir}.new.XXXXXX")"
swapped=0
cleanup() { if ((swapped == 0)); then rm -rf "$stage"; fi; }
trap cleanup EXIT

tar -xf - -C "$stage" || { echo "Incomplete or corrupt archive." >&2; exit 6; }

# 3. Validate before touching the current copy.
fails=0
got="$(find "$stage" -type f | wc -l)"
if [[ "$got" != "$expected" ]]; then
  echo "archive has ${got} files, expected ${expected}" >&2
  fails=$((fails + 1))
fi
while IFS= read -r -d '' f; do
  bash -n "$f" 2>/dev/null || { echo "syntax error: ${f#"$stage"/}" >&2; fails=$((fails + 1)); }
done < <(find "$stage" -name '*.sh' -print0)
for need in scripts/lib.sh scripts/random.sh scripts/selftest.sh scripts/test/drill-lib.sh README.md; do
  [[ -f "$stage/$need" ]] || { echo "missing: $need" >&2; fails=$((fails + 1)); }
done
while IFS= read -r -d '' f; do
  [[ -x "$f" ]] || { echo "not executable: ${f#"$stage"/}" >&2; fails=$((fails + 1)); }
done < <(find "$stage/scripts" -maxdepth 1 -name '*.sh' ! -name lib.sh -print0
         find "$stage/scenarios" -mindepth 2 -maxdepth 2 \( -name inject.sh -o -name verify.sh -o -name reset.sh -o -name drill.sh \) -print0)
if ((fails > 0)); then
  echo "Validation failed (${fails} problem(s)); ${lab_dir} is unchanged." >&2
  exit 4
fi
printf 'branch=%s\nrevision=%s\nsynced=%s\n' "$branch" "$revision" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >"$stage/.lab-revision"

# 4. Swap. Keep one previous copy; put it back if the final rename fails. Only a
# copy made by this script (it has .lab-revision) is ever replaced.
if [[ -e "${lab_dir}.prev" && ! -f "${lab_dir}.prev/.lab-revision" ]]; then
  echo "${lab_dir}.prev was not made by sync.sh; not deleting it." >&2
  exit 7
fi
rm -rf "${lab_dir}.prev"
if [[ -d "$lab_dir" ]]; then
  mv "$lab_dir" "${lab_dir}.prev" || exit 5
fi
if ! mv "$stage" "$lab_dir"; then
  [[ -d "${lab_dir}.prev" ]] && mv "${lab_dir}.prev" "$lab_dir"
  exit 5
fi
swapped=1
echo "${got} files in ${lab_dir} (${branch} @ ${revision}); previous copy in ${lab_dir}.prev"
EOF

log "Syncing ${nfiles} tracked files from ${branch} @ ${revision} into ${VM}:${LAB_DIR}."
rc=0
git ls-files -z | COPYFILE_DISABLE=1 tar --null --no-xattrs -T - -cf - |
  multipass exec "$VM" -- bash -c "$REMOTE" sync "$LAB_DIR" "$branch" "$revision" "$nfiles" || rc=$?

case "$rc" in
  0) log "Done." ;;
  3) die "A lab operation is running in ${VM}. Wait for it to finish, then sync again." ;;
  4) die "The new copy failed validation; the VM copy was left unchanged." ;;
  7) die "${LAB_DIR}.prev in ${VM} was not made by this script. Move it away, then sync again; the VM copy was left unchanged." ;;
  6) die "The archive did not arrive complete; the VM copy was left unchanged." ;;
  *) die "Sync failed (exit ${rc}). Check ${VM}:${LAB_DIR} and ${LAB_DIR}.prev." ;;
esac
