#!/usr/bin/env bash
set -euo pipefail

release_endpoint="repos/$GITHUB_REPOSITORY/releases/$RELEASE_ID"
archive="dist/$PACKAGE_NAME"
test -s "$archive"

if ! release=$(gh api "$release_endpoint"); then
  printf 'Could not access Release %s for %s.\n' "$RELEASE_ID" "$PACKAGE_NAME" >&2
  exit 1
fi
if [[ "$DELIVERY" == draft ]] && ! jq -e '.draft == true' <<< "$release" > /dev/null; then
  printf 'Release %s is no longer a draft.\n' "$RELEASE_ID" >&2
  exit 1
fi

upload_url=$(jq -er '.upload_url | strings | split("{")[0]' <<< "$release")
if [[ "$upload_url" != "https://uploads.github.com/$release_endpoint/assets" ]]; then
  printf 'Unexpected asset upload URL for Release %s.\n' "$RELEASE_ID" >&2
  exit 1
fi

asset_id=$(gh api --paginate --slurp "$release_endpoint/assets?per_page=100" |
  jq -r --arg name "$PACKAGE_NAME" 'first(.[][] | select(.name == $name) | .id) // empty')
if [[ -n "$asset_id" ]]; then
  gh api --method DELETE "repos/$GITHUB_REPOSITORY/releases/assets/$asset_id"
fi

if ! result=$(curl --fail-with-body --silent --show-error --request POST \
  --header "Authorization: Bearer $GH_TOKEN" --header 'Content-Type: application/zip' \
  --url-query "name=$PACKAGE_NAME" --data-binary "@$archive" "$upload_url"); then
  printf 'Could not upload %s to Release %s.\n%s\n' "$PACKAGE_NAME" "$RELEASE_ID" "$result" >&2
  exit 1
fi
jq -er 'select(.state == "uploaded" and .size > 0) | "Uploaded \(.name)"' <<< "$result"
