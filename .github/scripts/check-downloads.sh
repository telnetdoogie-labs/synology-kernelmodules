#!/bin/bash
# Checks that Synology's server sends real .txz files for a platform's toolchain and kernel source.
# It sometimes answers with a web page instead, and its CDN can keep serving that for a long time.
# Only the first bytes are fetched; entrypoint.sh still checks the whole archives.
#
# Usage: check-downloads.sh <platforms.json> <platform>
# Exits 0 if both are fine, 3 if one is broken after 3 tries, or anything else if the check itself failed.
set -euo pipefail

json_file=$1
platform=$2
xz_magic=fd377a585a00

is_xz() {
  local start
  start=$(curl -fsSL --connect-timeout 15 --max-time 60 -r 0-5 "$1" 2>/dev/null | head -c 6 | od -An -tx1 | tr -d ' \n' || true)
  [ "$start" = "$xz_magic" ]
}

broken=0
for source in toolchain kernel; do
  url=$(jq -er --arg p "$platform" --arg s "$source" '.[$p][$s]' "$json_file") || exit 1
  for try in 1 2 3; do
    if is_xz "$url"; then
      echo "OK  $source: $url"
      continue 2
    fi
    [ "$try" = 3 ] || sleep $((try * 10))
  done
  echo "No working $source download: $url"
  broken=1
done

[ "$broken" = 0 ] || exit 3
