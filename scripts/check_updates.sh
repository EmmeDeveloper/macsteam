#!/bin/bash
# Opens an issue for each change that needs a maintainer: a new Steam client build,
# or recent upstream activity. An existing issue with the same title (open or
# closed) suppresses it, so closing an issue acknowledges it.
# DRY_RUN=1 only prints the titles. SINCE_DAYS widens the upstream window.
set -euo pipefail
cd "$(dirname "$0")/.."

REPO="${GITHUB_REPOSITORY:-EmmeDeveloper/macsteam}"
UPSTREAM=crghofficial/macsteam
since=$(( $(date +%s) - ${SINCE_DAYS:-7} * 86400 ))

known=$(gh issue list -R "$REPO" --state all --limit 500 --json title --jq '.[].title')

report() { # title body
    if grep -qxF -- "$1" <<<"$known"; then return; fi
    echo "NEW: $1"
    if [ -z "${DRY_RUN:-}" ]; then gh issue create -R "$REPO" --title "$1" --body "$2" --assignee "${REPO%%/*}"; fi
}

valve_build() {
    curl -fsS --retry 3 "https://client-update.steamstatic.com/$1" |
        awk -F'"' '$2 == "version" && !v { v = $4 } END { if (v !~ /^[0-9]+$/) exit 1; print v }'
}

for channel in stable:steam_client_osx beta:steam_client_publicbeta_osx; do
    name=${channel%%:*}
    build=$(valve_build "${channel#*:}")
    echo "Steam $name: $build"
    if [ ! -f "signatures/macos.arm64/$build.json" ]; then
        report "Steam $name build $build has no signature file" \
            "Valve's $name channel serves build $build. See CONTRIBUTING.md, \"Supporting a new Steam build\"."
    fi
done

# Upstream text is untrusted: it only ever travels as an argument. "@" is removed
# so titles cannot notify anyone, and redirect.github.com avoids back-references.
recent() { # api-path jq-filter
    gh api "repos/$UPSTREAM/$1" --jq "$2 | select((.at | fromdateiso8601) > $since)
        | .title + \"\t\" + (.url | sub(\"//github.com\"; \"//redirect.github.com\"))"
}

releases=$(recent releases '.[] | {at: .published_at, title: ("Upstream release " + .tag_name), url: .html_url}')
items=$(recent 'issues?state=all&sort=created&per_page=50' '.[] | {at: .created_at,
    title: ("Upstream " + (if .pull_request then "PR" else "issue" end) + " #\(.number): " + (.title | gsub("[@\t\n]"; ""))),
    url: .html_url}')

while IFS=$'\t' read -r title url; do
    if [ -n "$title" ]; then report "$title" "$url"; fi
done <<<"$releases"$'\n'"$items"
