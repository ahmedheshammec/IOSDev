#!/bin/zsh

set -euo pipefail

SCRIPT_DIR="${0:A:h}"
BUILD_ROOT="${BUILD_ROOT:-${TMPDIR:-/tmp}/ios-refresh}"
DEFAULT_DEVICE_ID="00008130-001C74D22620001C"

APPS=(
  "Concat|$SCRIPT_DIR/Challenge 3/Concat/Concat.xcodeproj|Concat"
  "ByteRaptor|$SCRIPT_DIR/Challenge 5/ByteRaptor/ByteRaptor.xcodeproj|ByteRaptor"
  "GhostNode|$SCRIPT_DIR/Challenge 6/GhostNode/GhostNode.xcodeproj|GhostNode"
)

usage() {
  cat <<'EOF'
Usage:
  ./refresh-iphone-apps.sh
  ./refresh-iphone-apps.sh --device-id <UDID>
  DEVICE_ID=<UDID> ./refresh-iphone-apps.sh

What it does:
  1. Detects a connected iPhone from Xcode destinations
  2. Builds Concat, ByteRaptor, and GhostNode for iphoneos
  3. Installs each .app to the selected device with Apple's devicectl

Requirements:
  - Xcode installed and selected
  - Xcode command line tools available via xcrun
  - iPhone visible to Xcode, either by USB or paired wireless debugging
  - Developer Mode enabled on the iPhone
  - Signing already working in Xcode for each project
EOF
}

log() {
  printf '\n[%s] %s\n' "$(date '+%H:%M:%S')" "$*"
}

fail() {
  printf '\nError: %s\n' "$*" >&2
  exit 1
}

require_command() {
  command -v "$1" >/dev/null 2>&1 || fail "Missing required command: $1"
}

DEVICE_ID="${DEVICE_ID:-}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --device-id)
      [[ $# -ge 2 ]] || fail "--device-id requires a value"
      DEVICE_ID="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      fail "Unknown argument: $1"
      ;;
  esac
done

detect_iphone() {
  local probe_project="$SCRIPT_DIR/Challenge 3/Concat/Concat.xcodeproj"
  local probe_scheme="Concat"
  local destinations count line id name
  local -a matches=()

  destinations="$(xcodebuild -project "$probe_project" -scheme "$probe_scheme" -showdestinations 2>/dev/null)"

  while IFS= read -r line; do
    [[ "$line" == *"platform:iOS"* ]] || continue
    [[ "$line" == *"placeholder"* ]] && continue
    [[ "$line" == *"name:Any iOS Device"* ]] && continue

    id="${line#*id:}"
    id="${id%%,*}"
    id="${id##[[:space:]]##}"
    id="${id%%[[:space:]]##}"

    name="${line#*name:}"
    name="${name%\}*}"
    name="${name##[[:space:]]##}"
    name="${name%%[[:space:]]##}"

    [[ -n "$id" && -n "$name" ]] && matches+=("$id"$'\t'"$name")
  done <<< "$destinations"

  count="${#matches[@]}"

  if [[ "$count" -eq 0 ]]; then
    fail "No iOS device found. Make sure the iPhone is connected or paired for wireless debugging, unlocked, trusted, and visible in Xcode > Window > Devices and Simulators."
  fi

  if [[ "$count" -gt 1 ]]; then
    printf 'Multiple iOS devices detected:\n' >&2
    printf '  %s\n' "${matches[@]}" >&2
    fail "Run again with --device-id <UDID> to choose one."
  fi

  printf '%s\n' "${matches[1]%%$'\t'*}"
}

find_built_app() {
  local derived_data_path="$1"
  local scheme="$2"
  local app_path=""

  if [[ -d "$derived_data_path/Build/Products/Debug-iphoneos/$scheme.app" ]]; then
    app_path="$derived_data_path/Build/Products/Debug-iphoneos/$scheme.app"
  else
    app_path="$(find "$derived_data_path/Build/Products" -path '*/Debug-iphoneos/*.app' -type d | head -n 1)"
  fi

  [[ -n "$app_path" ]] || fail "Built app bundle not found for $scheme"
  printf '%s\n' "$app_path"
}

build_and_install() {
  local app_name="$1"
  local project_path="$2"
  local scheme="$3"
  local derived_data_path="$BUILD_ROOT/$scheme"
  local app_bundle

  mkdir -p "$derived_data_path"

  log "Building $app_name"
  xcodebuild \
    -project "$project_path" \
    -scheme "$scheme" \
    -configuration Debug \
    -destination 'generic/platform=iOS' \
    -derivedDataPath "$derived_data_path" \
    -allowProvisioningUpdates \
    clean build

  app_bundle="$(find_built_app "$derived_data_path" "$scheme")"

  log "Installing $app_name to device $DEVICE_ID"
  xcrun devicectl device install app --device "$DEVICE_ID" "$app_bundle"
}

main() {
  local entry app_name project_path scheme

  require_command xcodebuild
  require_command xcrun

  mkdir -p "$BUILD_ROOT"

  if [[ -z "$DEVICE_ID" ]]; then
    DEVICE_ID="$DEFAULT_DEVICE_ID"
  fi

  if ! xcodebuild -project "$SCRIPT_DIR/Challenge 3/Concat/Concat.xcodeproj" -scheme "Concat" -showdestinations 2>/dev/null | grep -F "id:$DEVICE_ID" >/dev/null; then
    if [[ "$DEVICE_ID" == "$DEFAULT_DEVICE_ID" ]]; then
      log "Default device $DEVICE_ID not currently visible to Xcode, falling back to auto-detection"
      DEVICE_ID="$(detect_iphone)"
    else
      fail "Specified device $DEVICE_ID is not currently visible to Xcode"
    fi
  fi

  log "Using device identifier: $DEVICE_ID"
  log "Using build root: $BUILD_ROOT"

  for entry in "${APPS[@]}"; do
    app_name="${entry%%|*}"
    project_path="${${entry#*|}%%|*}"
    scheme="${entry##*|}"
    build_and_install "$app_name" "$project_path" "$scheme"
  done

  log "All three apps were rebuilt and installed."
}

main "$@"
