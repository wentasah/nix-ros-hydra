#!/usr/bin/env bash

# Fetch (or update) the nix-ros-overlay repository and write the date of one
# of its pinned flake inputs (nixpkgs by default, or e.g. rosdistro) to a JSON
# file in the shields.io endpoint badge format:
# https://shields.io/badges/endpoint-badge
#
# Environment variables:
#   INPUT     flake input whose date to report (default: nixpkgs)
#   BRANCH    nix-ros-overlay branch to inspect (default: develop)
#   REPO_DIR  where to keep the nix-ros-overlay checkout
#   OUT       output file (default: <INPUT>-date-badge.json)
#   NO_FETCH  if non-empty, don't fetch; reuse the existing checkout

set -euo pipefail

repo_url=https://github.com/lopsided98/nix-ros-overlay
repo_dir=${REPO_DIR:-nix-ros-overlay}
branch=${BRANCH:-develop}
input=${INPUT:-nixpkgs}
out=${OUT:-${input}-date-badge.json}

# Clone on first run, otherwise update the existing checkout.
if [ -n "${NO_FETCH:-}" ] && [ -d "$repo_dir/.git" ]; then
    :
elif [ -d "$repo_dir/.git" ]; then
    git -C "$repo_dir" fetch --depth 1 origin
    git -C "$repo_dir" reset --hard origin/master
else
    git clone "$repo_url" "$repo_dir"
fi

# flake.lock stores each input's date as a Unix timestamp in
# nodes.<input>.locked.lastModified.
last_modified=$(git -C "$repo_dir" cat-file -p "refs/remotes/origin/${branch}:flake.lock" \
                    | jq -r --arg input "$input" '.nodes[$input].locked.lastModified')

if [ -z "$last_modified" ] || [ "$last_modified" = null ]; then
    echo >&2 "Could not find $input lastModified in flake.lock of branch $branch"
    exit 1
fi

date=$(date -u -d "@$last_modified" +%Y-%m-%d)

# Color the badge by how stale the pin is.
age_days=$(( ( $(date -u +%s) - last_modified ) / 86400 ))
if   [ "$age_days" -le 14 ]; then color=brightgreen
elif [ "$age_days" -le 45 ]; then color=green
elif [ "$age_days" -le 90 ]; then color=yellow
else                              color=red
fi

jq -n \
   --arg message "$date" \
   --arg color "$color" \
   --arg label "$input" \
   '{schemaVersion: 1, label: $label, message: $message, color: $color}' \
   > "$out"

echo "Wrote $out ($input from $date, $age_days days old)"
