#!/usr/bin/env bash
# Derived from the Immich Tools CT script and Community Scripts.
# Copyright (c) 2021-2026 community-scripts ORG
# Author: MickLesk (CanbiZ)
# License: MIT | https://github.com/community-scripts/ProxmoxVE/raw/main/LICENSE
# Source: https://github.com/immich-reversegeo/immich-reversegeo

IMMICH_FORK="https://raw.githubusercontent.com/Tooelite/immich-lxc-installers/main"
export COMMUNITY_SCRIPTS_URL="${COMMUNITY_SCRIPTS_URL:-$IMMICH_FORK}"
# Keep explicit custom origins, but never let upstream main bypass this installer.
case "${COMMUNITY_SCRIPTS_URL%/}" in
  https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main)
    COMMUNITY_SCRIPTS_URL="$IMMICH_FORK"
    ;;
esac
# Pin the upstream Core (including misc/update.sh); advance only during manual maintenance.
export COMMUNITY_SCRIPTS_CORE_URL="https://raw.githubusercontent.com/community-scripts/core/12d3081e45f10ab2cf0d257d16c3e1c6ec0d3854"
# Do not let an unversioned local Core checkout override the pin.
unset COMMUNITY_SCRIPTS_CORE_DIR COMMUNITY_SCRIPTS_DIR
_cs_boot="$(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL}/core/build.func")" || exit 1
[[ -n "$_cs_boot" ]] || exit 1
source <(printf '%s\n' "$_cs_boot") || exit 1
unset _cs_boot

APP="immich-reversegeo"
var_tags="${var_tags:-photos}"
var_cpu="${var_cpu:-2}"
var_ram="${var_ram:-2048}"
var_disk="${var_disk:-16}"
var_os="${var_os:-debian}"
var_version="${var_version:-13}"
var_unprivileged="${var_unprivileged:-1}"

header_info "$APP"
variables
color
catch_errors

msg_warn "Disable built-in Reverse Geocoding in the Immich instance before proceeding."
echo "Immich → Administration → Settings → Reverse Geocoding"
echo "Immich and ReverseGeo can otherwise overwrite each other's location names."
if ! prompt_confirm "Have you disabled built-in Reverse Geocoding in Immich?" "n"; then
  msg_warn "Cancelled. Disable the Immich setting and rerun from an interactive console."
  exit 1
fi

# Refresh the installed updater before any application-update decision.
# On a host, or without this application's installation, leave it untouched.
case "$(detect_lxc_platform)" in
  container | incus-container)
    if ! command -v pveversion >/dev/null 2>&1 && [[ -d "/opt/$APP" ]] &&
       { ! grep -Fxq "export SCRIPT_SLUG=\"$APP\"" /usr/bin/update 2>/dev/null ||
         ! grep -Fxq "export UPDATE_SCRIPT_NAME=\"$APP\"" /usr/bin/update 2>/dev/null ||
         ! grep -Fxq "export COMMUNITY_SCRIPTS_URL=\"${COMMUNITY_SCRIPTS_URL%/}\"" /usr/bin/update 2>/dev/null ||
         ! grep -Fxq "export COMMUNITY_SCRIPTS_CORE_URL=\"$COMMUNITY_SCRIPTS_CORE_URL\"" /usr/bin/update 2>/dev/null ||
         ! grep -Fq '${COMMUNITY_SCRIPTS_CORE_URL}/misc/update.sh' /usr/bin/update 2>/dev/null; }; then
      write_update_entrypoint "$APP" "$APP" "$COMMUNITY_SCRIPTS_URL" || exit 1
      msg_ok "Refreshed pinned update entrypoint"
    fi
    ;;
esac

msg_warn "$(_cs_scripts_ref_line)"
# Compare the fork with its parent before running the native installer or updater.
immich_check_fork() {
  local comparison behind
  if ! comparison="$(_cs_curl_retry 'https://api.github.com/repos/community-scripts/ProxmoxVE/compare/main...Tooelite:main?per_page=1')" ||
    ! behind="$(jq -er '.behind_by | select(type == "number" and . >= 0 and . == floor)' <<<"$comparison" 2>/dev/null)"; then
    msg_warn "Could not check the installer fork against upstream"
  elif ((behind == 0)); then
    msg_ok "Installer fork is not behind community-scripts/ProxmoxVE"
    return 0
  else
    msg_warn "Installer fork is $behind commit(s) behind community-scripts/ProxmoxVE"
  fi
  prompt_confirm "Continue with the current installer fork?" "n"
}

immich_check_fork || exit 1

function update_script() {
  header_info
  if [[ ! -s /opt/immich-reversegeo/ImmichReverseGeo.Web.dll ]]; then
    msg_error "No ${APP} installation found."
    exit 1
  fi
  msg_ok "This installer preview uses the verified ReverseGeo v0.1.0 package."
  msg_info "Application upgrades will be enabled after the staged update path is verified."
  exit 0
}

start
build_container
description

msg_ok "Immich ReverseGeo installation completed."
echo "The UI listens on 127.0.0.1:8080 inside the LXC."
echo "See docs/immich-reversegeo/README.md in the installer repository for setup."
