#!/usr/bin/env bash
# Runs the private project. This log is public: print fixed messages and totals
# only. All tool output goes to a file that ends up in the private repository.
set -euo pipefail
umask 077

: "${PRIVATE_REPO:?secret PRIVATE_REPO is not set}"
: "${PRIVATE_REPO_SSH_KEY:?secret PRIVATE_REPO_SSH_KEY is not set}"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
log="$work/run.log"
: > "$log"

printf '%s\n' "$PRIVATE_REPO_SSH_KEY" > "$work/key"
unset PRIVATE_REPO_SSH_KEY
printf '%s\n' 'github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl' > "$work/known_hosts"
export GIT_SSH_COMMAND="ssh -i $work/key -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile=$work/known_hosts"

remote="git@github.com:${PRIVATE_REPO}.git"
branch=monitor-state
app="$work/app"
state="$work/state"

die() { echo "::error::stage failed: $1"; exit 1; }

git clone --quiet --depth 1 "$remote" "$app" >>"$log" 2>&1 || die "fetch project"

# ls-remote --exit-code: 0 = branch exists, 2 = no such branch, else error.
found=0
git ls-remote --exit-code --heads "$remote" "$branch" >>"$log" 2>&1 || found=$?
case "$found" in
  0) git clone --quiet --depth 1 --branch "$branch" "$remote" "$state" >>"$log" 2>&1 || die "fetch state" ;;
  2) { git init --quiet --initial-branch="$branch" "$state" &&
       git -C "$state" remote add origin "$remote"; } >>"$log" 2>&1 || die "create state" ;;
  *) die "look up state" ;;
esac

mkdir -p "$state/data" "$state/logs"
rm -rf "$app/data"
ln -s "$state/data" "$app/data"

python -m pip install --quiet -r "$app/requirements.txt" >>"$log" 2>&1 || die "install"
python -m playwright install --with-deps chromium >>"$log" 2>&1 || die "install browser"

status=0
# Stop a bit before the job limit so the crawl can checkpoint and resume.
(cd "$app" && CRAWL_BUDGET_SECONDS=18000 timeout 320m python -m competitor_monitor crawl) >"$work/crawl.log" 2>&1 || status=$?

grep -E '^(competitors=[0-9]+ pages=[0-9]+ changes=[0-9]+ errors=[0-9]+|incomplete competitors=[0-9]+ done=[0-9]+)$' "$work/crawl.log" | tail -n 1 ||
  echo "no totals reported"
cat "$work/crawl.log" >>"$log"
cp "$log" "$state/logs/last-run.log"

# Files are replaced atomically, so whatever a failed run managed to store is
# worth keeping. Only a run that never started (2, 3) has nothing to save.
paths=(logs)
if [ "$status" -ne 2 ] && [ "$status" -ne 3 ]; then
  paths+=(data)
fi

# The state branch holds one commit with the current state. Daily commits of the
# whole archive would grow the private repository by hundreds of MB a day.
{
  git -C "$state" add -- "${paths[@]}" &&
  if ! git -C "$state" diff --cached --quiet; then
    tree=$(git -C "$state" write-tree) &&
    commit=$(git -C "$state" -c user.name=site-watch -c user.email=site-watch@users.noreply.github.com \
      commit-tree "$tree" -m "state $(date -u +%F)") &&
    git -C "$state" push --quiet --force origin "${commit}:refs/heads/${branch}"
  fi
} >>"$log" 2>&1 || die "save state"

if [ "$status" -eq 75 ] || [ "$status" -eq 124 ]; then
  : "${GH_TOKEN:?GH_TOKEN is not set}"
  gh workflow run watch.yml -R "${GITHUB_REPOSITORY}" >>"$log" 2>&1 || die "continue run"
  echo "continued"
  exit 0
fi

if [ "$status" -ne 0 ]; then die "run (exit $status; details are in the private log)"; fi
echo "done"
