#!/usr/bin/env bash
set -euo pipefail

fail() {
  printf '%s\n' "$1" >&2
  exit 1
}

case "$DELIVERY" in
  draft|release|artifacts) ;;
  *) fail "ASEPRITE_DELIVERY must be draft, release, or artifacts." ;;
esac

release_endpoint=latest
if [[ -n "$REQUESTED_TAG" ]]; then
  [[ "$REQUESTED_TAG" =~ ^v[0-9][0-9A-Za-z.+-]*$ ]] || fail "Invalid Aseprite tag: $REQUESTED_TAG"
  release_endpoint="tags/$REQUESTED_TAG"
fi

upstream=$(gh api "repos/aseprite/aseprite/releases/$release_endpoint")
tag=$(jq -er '.tag_name' <<< "$upstream")
[[ "$tag" =~ ^v[0-9][0-9A-Za-z.+-]*$ ]] || fail "Unexpected Aseprite tag: $tag"

source_name="Aseprite-$tag-Source.zip"
source_url="https://github.com/aseprite/aseprite/releases/download/$tag/$source_name"
source_asset=$(jq -ce --arg url "$source_url" --arg name "$source_name" '
  .assets[] | select(.name == $name and .browser_download_url == $url
                     and .state == "uploaded" and .size > 0)' <<< "$upstream") ||
  fail "The upstream release $tag has no $source_name asset."
source_digest=$(jq -r '.digest // ""' <<< "$source_asset")
if [[ -n "$source_digest" && ! "$source_digest" =~ ^sha256:[0-9a-f]{64}$ ]]; then
  fail "Unexpected source ZIP digest: $source_digest"
fi

targets=$(jq -cn --arg platforms "$PLATFORMS" --arg tag "$tag" '
  {
    "windows-x64": {"image": "windows-2022", "arch": "x64"},
    "linux-x64":   {"image": "ubuntu-24.04",  "arch": "x64"},
    "macos-arm64": {"image": "macos-15",      "arch": "arm64"},
    "macos-x64":   {"image": "macos-15-intel","arch": "x64"}
  } as $targets
  | ($platforms | gsub("\\s"; "") | ascii_downcase) as $selection
  | (if $selection == "all" then $targets | keys else $selection | split(",") | unique end)
  | map(. as $platform
        | ($targets[.] // error("Unknown platform: " + .))
          + {platform: $platform, package: ("Aseprite-" + $tag + "-" + $platform + ".zip")})')
expected=$(jq -c '[.[].package]' <<< "$targets")

release_id=
release_tag=
publish=false
matrix='[]'

if [[ "$DELIVERY" == artifacts ]]; then
  # Query by exact filename so expired artifacts do not suppress future builds.
  while IFS= read -r target; do
    package=$(jq -r '.package' <<< "$target")
    available=false
    if [[ "$FORCE_REBUILD" != true ]]; then
      available=$(gh api --method GET --paginate --slurp "repos/$GITHUB_REPOSITORY/actions/artifacts" \
        -f "name=$package" -F per_page=100 |
        jq 'any(.[].artifacts[]; .expired == false and .size_in_bytes > 0)')
    fi
    if [[ "$available" != true ]]; then
      matrix=$(jq -c --argjson target "$target" '. + [$target]' <<< "$matrix")
    fi
  done < <(jq -c '.[]' <<< "$targets")
else
  release_tag=$tag
  if [[ "$DELIVERY" == draft ]]; then
    # Legacy workflows used the upstream tag for public releases.
    release_tag="aseprite-draft-$tag"
  fi

  release=$(gh api --paginate --slurp "repos/$GITHUB_REPOSITORY/releases?per_page=100" |
    jq -c --arg tag "$release_tag" 'first(.[][] | select(.tag_name == $tag)) // null')
  if [[ "$release" == null ]]; then
    notes="$RUNNER_TEMP/aseprite-release.md"
    jq -r '.body // ""' <<< "$upstream" > "$notes"
    printf '\n\n---\n\n' >> "$notes"
    cat release.md >> "$notes"
    prerelease=()
    if [[ $(jq -r '.prerelease' <<< "$upstream") == true ]]; then
      prerelease=(--prerelease)
    fi
    gh release create "$release_tag" --repo "$GITHUB_REPOSITORY" \
      --draft "${prerelease[@]}" --target "$GITHUB_SHA" \
      --title "Aseprite $tag" --notes-file "$notes"
    release=$(gh api --paginate --slurp "repos/$GITHUB_REPOSITORY/releases?per_page=100" |
      jq -ce --arg tag "$release_tag" 'first(.[][] | select(.tag_name == $tag))')
  fi

  release_id=$(jq -er '.id' <<< "$release")
  is_draft=$(jq -r '.draft' <<< "$release")
  if [[ "$DELIVERY" == draft && "$is_draft" != true ]]; then
    fail "Release $release_tag has already been published. Draft delivery requires a draft Release."
  fi
  if [[ "$DELIVERY" == release && "$is_draft" == true ]]; then
    publish=true
  fi

  if [[ "$FORCE_REBUILD" == true ]]; then
    matrix=$targets
  else
    uploaded=$(gh api --paginate --slurp "repos/$GITHUB_REPOSITORY/releases/$release_id/assets?per_page=100" |
      jq -c '[.[][] | select(.state == "uploaded" and .size > 0) | .name]')
    matrix=$(jq -c --argjson uploaded "$uploaded" 'map(select(.package as $p | $uploaded | index($p) | not))' \
      <<< "$targets")
  fi
fi

printf '%s\n' \
  "source_url=$source_url" "source_sha256=${source_digest#sha256:}" \
  "delivery=$DELIVERY" "release_tag=$release_tag" "release_id=$release_id" \
  "matrix=$matrix" "expected=$expected" "publish=$publish" >> "$GITHUB_OUTPUT"

{
  printf '### Aseprite %s\n\nDelivery: `%s`\n\n' "$tag" "$DELIVERY"
  if [[ "$matrix" == '[]' ]]; then
    printf 'All selected ZIP files are already available.\n'
  else
    jq -r '.[] | "- Build `" + .platform + "`"' <<< "$matrix"
  fi
} >> "$GITHUB_STEP_SUMMARY"
