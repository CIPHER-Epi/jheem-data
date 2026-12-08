#!/usr/bin/env bash
# Fetch the recorded inputs and comparison releases for the November 5 census build.
set -euo pipefail

if [[ $# -ne 1 || -z "$1" ]]; then
    echo "Usage: bash scripts/fetch-census-reference.sh OUTPUT_DIRECTORY" >&2
    exit 2
fi

script_dir=$(cd "$(dirname "$0")" && pwd)
manifest="$script_dir/../census/reference/2026-11-05.tsv"
release_url="https://github.com/tfojo1/jheem_analyses/releases/download"
output_dir=$1
awk -F '\t' '
    NF != 3 || length($1) != 64 || $1 !~ /^[0-9a-f]+$/ { exit 1 }
    $3 ~ /^sections\/census\.manager_section[123]\.rdata$/ && $2 == "census-sections-v2026.11.05" { seen[$3]++; next }
    $3 == "baseline/census.manager.rdata" && $2 == "census-manager-v2026.11.04" { seen[$3]++; next }
    $3 == "expected/census.manager.rdata" && $2 == "census-manager-v2026.11.05" { seen[$3]++; next }
    { exit 1 }
    END { if (NR != 5 || length(seen) != 5) exit 1 }
' "$manifest" || { echo "Invalid census reference manifest" >&2; exit 1; }
mkdir -p "$output_dir"
temporary=$(mktemp "$output_dir/.census-download.XXXXXX")
trap 'rm -f "$temporary"' EXIT

matches_digest() {
    local actual
    actual=$(shasum -a 256 < "$1")
    [[ ${actual%% *} == "$2" ]]
}

while IFS=$'\t' read -r digest tag relative_path; do
    destination="$output_dir/$relative_path"
    if [[ -f "$destination" ]] && matches_digest "$destination" "$digest"; then
        echo "Verified existing $relative_path ($tag)"
        continue
    fi

    mkdir -p "$(dirname "$destination")"
    curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
        --retry 3 --output "$temporary" "$release_url/$tag/${relative_path##*/}"
    if ! matches_digest "$temporary" "$digest"; then
        echo "Checksum mismatch for $relative_path ($tag)" >&2
        exit 1
    fi
    mv -f "$temporary" "$destination"
    temporary=$(mktemp "$output_dir/.census-download.XXXXXX")
    echo "Verified download $relative_path ($tag)"
done < "$manifest"
