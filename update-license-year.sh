#!/usr/bin/env bash
#
# Update the copyright year in the license files of all my public GitHub
# repos (no forks, no archived ones). Works via API, so nothing is cloned.
#
# Only touches lines that contain "copyright", a year and one of my names.
# For ranges the end year is updated: 2014-2025 becomes 2014-2026.
#
# Usage:
#   update-license-year.sh                      preview all repos
#   update-license-year.sh --apply              commit to the default branches
#   update-license-year.sh --year 2027          use another year
#   update-license-year.sh [options] owner/repo ...   only these repos
#
# Requires jq and gh with write access to the contents of the repos.

set -euo pipefail

HOLDER="Stefan Herold|Blackjacx"
AUTHOR_NAME="Stefan Herold"
AUTHOR_EMAIL="794372+Blackjacx@users.noreply.github.com"

die() {
    echo >&2 "🚨 $1"
    exit 1
}

year=$(date +%Y)
apply=false
repos=()

while (($#)); do
    case $1 in
        --apply) apply=true ;;
        --year) (($# > 1)) || die "--year needs a value."; year=$2; shift ;;
        -h | --help) sed -n '3,/^$/s/^# \{0,1\}//p' "$0"; exit 0 ;;
        -*) die "Unknown option '$1'." ;;
        */*) repos+=("$1") ;;
        *) die "'$1' is not in the form owner/repo." ;;
    esac
    shift
done

[[ $year =~ ^[0-9]{4}$ ]] || die "--year needs a 4-digit year."
for cmd in gh jq; do
    command -v "$cmd" >/dev/null || die "$cmd missing - install using: brew install $cmd"
done

if ((${#repos[@]} == 0)); then
    list=$(gh api --paginate "user/repos?affiliation=owner&visibility=public&per_page=100" \
        --jq '.[] | select((.fork or .archived) | not) | .full_name') ||
        die "Could not list your repos."
    while IFS= read -r repo; do
        [[ -z $repo ]] || repos+=("$repo")
    done <<<"$list"
    ((${#repos[@]})) || die "No repos found."
fi

# Turns the license API response into the body of the update request plus
# the changed lines. Runs completely in jq to keep trailing newlines.
# shellcheck disable=SC2016
transform='
def bump:
    if test($holder; "i") then
        sub("(?<head>copyright\\D*(\\d{4}\\D{1,3})*)(?<year>\\d{4})";
            .head + (if (.year | tonumber) < ($year | tonumber) then $year else .year end); "i")
    else . end;
(.content | gsub("\n"; "") | @base64d | split("\n")) as $old
| ($old | map(bump)) as $new
| {
    path,
    diff: [range($old | length) | select($old[.] != $new[.]) | "   - \($old[.])", "   + \($new[.])"],
    body: {
        message: "chore: update copyright year to \($year)",
        content: ($new | join("\n") | @base64),
        sha,
        author: {name: $name, email: $email},
        committer: {name: $name, email: $email}
    }
}'

changed=0
failed=0

for repo in "${repos[@]}"; do
    if ! response=$(gh api "repos/$repo/license" 2>&1); then
        if [[ $response == *"HTTP 404"* ]]; then
            echo "⚪️ $repo: no license found"
        else
            echo "🚨 $repo: $response"
            failed=$((failed + 1))
        fi
        continue
    fi

    result=$(jq --arg year "$year" --arg holder "$HOLDER" \
        --arg name "$AUTHOR_NAME" --arg email "$AUTHOR_EMAIL" "$transform" <<<"$response")

    if [[ $(jq '.diff | length' <<<"$result") == 0 ]]; then
        echo "⚪️ $repo: nothing to update"
        continue
    fi

    path=$(jq -r .path <<<"$result")
    if $apply && ! error=$(jq .body <<<"$result" |
        gh api -X PUT "repos/$repo/contents/$path" --input - 2>&1 >/dev/null); then
        echo "🚨 $repo: $error"
        failed=$((failed + 1))
        continue
    fi

    changed=$((changed + 1))
    if $apply; then echo "✅ $repo: $path"; else echo "📝 $repo: $path"; fi
    jq -r '.diff[]' <<<"$result"
done

echo
if $apply; then
    echo "$changed updated, $failed failed."
else
    echo "$changed to update, $failed failed. Run again with --apply to commit."
fi
((failed == 0))
