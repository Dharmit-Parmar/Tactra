#!/bin/bash
set -euo pipefail
export PATH="$HOME/.cargo/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
export GIT_TERMINAL_PROMPT=0
repo=https://github.com/Dharmit-Parmar/Tactra.git
fail() { echo "$1"; exit 1; }
[[ -d .git && -d build/Tactra.app ]] || fail "Open Tactra from the build folder in your Git checkout."
[[ $(git branch --show-current) == main ]] || fail "Switch to the main branch to update."
head=$(git rev-parse HEAD)
if [[ $1 == check ]]; then
  ref=$(git -c http.lowSpeedLimit=100 -c http.lowSpeedTime=12 ls-remote --exit-code "$repo" refs/heads/main) || fail "Couldn’t reach GitHub. Check your connection and try again."
  latest=${ref%%[[:space:]]*}
  if [[ $latest == "$2" ]]; then echo current
  elif git merge-base --is-ancestor "$latest" "$head" 2>/dev/null && [[ $latest != "$head" ]]; then echo ahead
  else echo "$latest"; fi
  exit 0
fi
[[ $1 == install && $2 =~ ^[0-9a-f]{40}$ ]] || fail "Check for updates again."
clean() {
  local changes
  changes=$(git status --porcelain --untracked-files=normal) || fail "Couldn’t read the checkout."
  [[ -z $changes && $(git rev-parse HEAD) == "$head" && $(git branch --show-current) == main ]] || fail "Save or stash local changes on main before updating."
}
clean
git -c http.lowSpeedLimit=100 -c http.lowSpeedTime=20 fetch --no-tags "$repo" refs/heads/main >&2 || fail "Couldn’t download the update."
[[ $(git rev-parse FETCH_HEAD) == "$2" ]] || fail "GitHub changed. Check again for the latest update."
git merge-base --is-ancestor "$head" "$2" || fail "Local history differs from GitHub. Resolve it in Git first."
stage=$(mktemp -d "$PWD/build/.update.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
git archive "$2" | tar -xf - -C "$stage"
(cd "$stage" && TACTRA_COMMIT="$2" ./build.sh) >&2 || fail "Build failed. Check Rust and the Xcode command line tools."
app="$stage/build/Tactra.app"
codesign --verify --strict "$app" || fail "The new build failed verification."
clean
git merge --ff-only --no-overwrite-ignore "$2" >&2 || fail "Git could not fast-forward main."
# Keep the previous bundle outside the temporary directory until launch succeeds.
backup="$stage.app"
mv build/Tactra.app "$backup"
if ! mv "$app" build/Tactra.app || ! open -n build/Tactra.app; then
  mv build/Tactra.app "$stage/failed.app" 2>/dev/null || true
  mv "$backup" build/Tactra.app
  fail "Couldn’t reopen Tactra. The previous app was restored."
fi
rm -rf "$backup"
echo installed
