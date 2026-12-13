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

# ReverseGeo is fork-only. Keep Core's header_info but supply the banner locally.
get_header() {
  cat <<'BANNER'
    ____                                ______
   / __ \___ _   _____  ______________ / ____/__  ____
  / /_/ / _ \ | / / _ \/ ___/ ___/ _ \/ / __/ _ \/ __ \
 / _, _/  __/ |/ /  __/ /  (__  )  __/ /_/ /  __/ /_/ /
/_/ |_|\___/|___/\___/_/  /____/\___/\____/\___/\____/
                                           for Immich
BANNER
}

header_info "$APP"
variables
color
catch_errors

msg_warn "Disable built-in Reverse Geocoding in the Immich instance before proceeding."
echo "Immich → Administration → Settings → Map & GPS Settings → Reverse Geocoding"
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

reversegeo_ready() {
  systemctl is-active --quiet "$APP" &&
    curl --noproxy '*' -fs --max-time 3 --retry 10 --retry-connrefused --retry-delay 1 \
      --retry-max-time 30 "$1/" -o /dev/null &&
    systemctl is-active --quiet "$APP"
}

function update_script() {
  header_info
  local dir="/opt/$APP" repo="immich-reversegeo/immich-reversegeo"
  local release=v0.1.0 commit=cfc50af803f35887c575db664628ae72691c9d5f
  # SHA-256 of the web ZIP verified against the upstream release workflow attestation.
  local digest=f38d1643ed342c2145872047d73a94e83899a8cc5944e827b963213b34be312f
  local archive=immich-reversegeo-web.zip current rc=0 url db

  if [[ ! -s "$dir/ImmichReverseGeo.Web.dll" || ! -s "$dir/release-build.json" ]]; then
    msg_error "No complete $APP installation found."
    exit 1
  fi
  exec 9>"/run/$APP.lock"
  flock -n 9 || { msg_error "Another $APP update is running."; exit 1; }

  # Earlier previews installed the data without the production lookup path.
  if [[ ! /app/bundled-data -ef "$dir/bundled-data" ]]; then
    test -s "$dir/bundled-data/iso3166.json"
    mkdir -p /app
    ln -sT "$dir/bundled-data" /app/bundled-data
    msg_warn "Linked bundled geodata. If no upgrade follows, restart $APP once when idle."
  fi

  current=$(jq -er '.version' "$dir/release-build.json")
  if ! dpkg --compare-versions "$current" le "${release#v}"; then
    msg_error "Cannot replace installed version $current with $release."
    exit 1
  fi
  check_for_gh_release "$APP" "$repo" "$release" "only reviewed ReverseGeo packages are enabled" || rc=$?
  if ((rc != 0)); then
    [[ $rc == 1 && "$current" == "${release#v}" && ! -e "$HOME/.$APP.pending" ]] && exit 0
    msg_error "Release check failed or the installed version differs from the Core record."
    exit 1
  fi

  # A single HTTP binding, as configured by the installer. Never source service.env as root.
  url=$(sed -n 's/^ASPNETCORE_URLS=//p' "/etc/$APP/service.env")
  url=${url/http:\/\/0.0.0.0:/http:\/\/127.0.0.1:}
  if [[ ! "$url" =~ ^http://(localhost|[0-9.]+):[0-9]+$ ]] || ! reversegeo_ready "$url"; then
    msg_error "Check the running service and its HTTP address in /etc/$APP/service.env."
    exit 1
  fi
  check_container_storage
  msg_info "Preparing ReverseGeo $release"
  rm -rf "${dir}.new"
  # Keep the ZIP until its digest is checked, then use Core's prebuild extractor.
  var_appversion="$release" USE_ORIGINAL_FILENAME=true fetch_and_deploy_gh_release \
    "$APP" "$repo" singlefile "$release" "$dir.new" "$archive"
  if ! printf '%s  %s\n' "$digest" "$dir.new/$archive" | sha256sum --check --status; then
    msg_error "Unexpected ReverseGeo ZIP digest. The running service was left in place."
    exit 1
  fi
  mkdir "$dir.new/.unpack"
  _deploy_unpacked_archive "$dir.new/$archive" "$dir.new" "$dir.new/.unpack"
  rm "$dir.new/$archive"
  rmdir "$dir.new/.unpack"
  jq -e --arg version "${release#v}" --arg commit "$commit" \
    '.version == $version and .sourceCommit == $commit' "$dir.new/release-build.json" >/dev/null
  test -s "$dir.new/ImmichReverseGeo.Web.dll"
  test -s "$dir.new/bundled-data/iso3166.json"
  for db in overture-airports.db overture-country-divisions.db; do
    cmp -s <(printf 'SQLite format 3\0') <(head -c 16 "$dir.new/bundled-data/defaults/$db")
  done

  msg_warn "Pause scheduling and wait for any active run to finish."
  if ! prompt_confirm "Is ReverseGeo idle and the database disconnected or verified compatible with $release?" "n"; then
    msg_warn "Update cancelled before stopping ReverseGeo."
    exit 1
  fi

  # Debian 13: exchange both directories in one rename, keeping the previous runtime.
  systemctl stop "$APP"
  if mv -T --exchange "$dir.new" "$dir"; then
    if systemctl start "$APP" && reversegeo_ready "$url"; then
      rm -rf "${dir}.old"
      mv -T "$dir.new" "$dir.old"
      msg_ok "Updated ReverseGeo to $release"
      exit 0
    fi
    msg_warn "Startup failed. Restoring the previous runtime."
    systemctl stop "$APP"
    mv -T --exchange "$dir.new" "$dir"
  else
    msg_warn "Could not switch runtime directories. Restarting the installed version."
  fi
  systemctl reset-failed "$APP" || true
  if systemctl start "$APP" && reversegeo_ready "$url"; then
    msg_error "Update failed. Previous runtime restored."
  else
    msg_error "Previous runtime restored but unavailable. Check journalctl -u $APP."
  fi
  exit 1
}

# Run inside the new LXC. Only the selected database settings arrive on stdin.
reversegeo_import_db() {
  set +x
  set -euo pipefail
  local env_file=/etc/immich-reversegeo/service.env config=/var/lib/immich-reversegeo/config/settings.json
  local tmp key line
  exec 9>/run/immich-reversegeo.lock
  flock -n 9 || return 1
  if grep -q '^DB_' "$env_file"; then
    echo "Database configuration already exists. Review service.env manually." >&2
    return 1
  fi
  tmp=$(mktemp "$env_file.XXXXXX")
  trap "rm -f -- '$tmp'" EXIT
  sed '/^# DB_/d' "$env_file" > "$tmp"
  printf 'DB_HOSTNAME=%s\n' "$1" >> "$tmp"
  while IFS= read -r line; do
    case "$line" in
      DB_USERNAME=* | DB_PASSWORD=* | DB_DATABASE_NAME=* | DB_PORT=*) printf '%s\n' "$line" >> "$tmp" ;;
      END) break ;;
      *) return 1 ;;
    esac
  done
  [[ "$line" == END ]] || return 1
  grep -q '^DB_PORT=' "$tmp" || echo 'DB_PORT=5432' >> "$tmp"
  for key in DB_USERNAME DB_PASSWORD DB_DATABASE_NAME DB_PORT; do
    [[ $(grep -c "^$key=" "$tmp") == 1 ]] || return 1
  done

  if ! command -v psql >/dev/null; then
    apt-get update -qq
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends postgresql-client
  fi
  # Let systemd parse the file exactly as it will for the service.
  systemd-run --quiet --wait --pipe --collect --expand-environment=no \
    -p User=immich-reversegeo -p "EnvironmentFile=$tmp" \
    bash -ec '
      : "${DB_USERNAME:?}" "${DB_DATABASE_NAME:?}" "${DB_PASSWORD:?}"
      [[ "$DB_PORT" =~ ^[0-9]{1,5}$ && "$DB_DATABASE_NAME" =~ ^[a-zA-Z0-9_.-]+$ ]]
      export PGPASSWORD="$DB_PASSWORD" PGCONNECT_TIMEOUT=5
      exec psql -Xqw -h "$DB_HOSTNAME" -p "$DB_PORT" -U "$DB_USERNAME" -d "$DB_DATABASE_NAME" \
        -c "SELECT 1 FROM public.asset a JOIN public.asset_exif e ON e.\"assetId\" = a.id LIMIT 0"
    ' >/dev/null

  # A fresh v0.1.0 instance schedules processing by default.
  if [[ ! -e "$config" ]]; then
    runuser -u immich-reversegeo -- bash -c 'set -C; echo "{\"schedule\":{\"enabled\":false}}" > "$1"' _ "$config"
  fi
  runuser -u immich-reversegeo -- jq -e '.schedule.enabled == false' "$config" >/dev/null || {
    echo "Disable Schedule in ReverseGeo before connecting." >&2
    return 1
  }

  ln "$env_file" "$tmp.original"
  if ! mv "$tmp" "$env_file"; then
    rm -f "$tmp.original"
    return 1
  fi
  if systemctl restart immich-reversegeo && reversegeo_ready "$2"; then
    rm -f "$tmp.original"
  else
    mv "$tmp.original" "$env_file"
    systemctl restart immich-reversegeo
    return 1
  fi
}

reversegeo_connect() {
  local source_id db_host
  source_id=$(prompt_input "Existing Immich LXC ID on this node:" "" 60)
  if [[ ! "$source_id" =~ ^[1-9][0-9]{2,8}$ || "$source_id" == "$CTID" ]] ||
    ! pct exec "$source_id" -- systemctl is-active --quiet immich-web; then
    msg_warn "Expected a running native Immich LXC on this node."
    return 1
  fi
  db_host=$(pct exec "$source_id" -- ip -4 -o addr show dev eth0 | awk -F '[ /]+' 'NR == 1 {print $4}') || return 1
  if [[ ! "$db_host" =~ ^(10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.)[0-9.]+$ ]] ||
    ! pct exec "$source_id" -- grep -Fxq -e DB_HOSTNAME=127.0.0.1 -e DB_HOSTNAME=localhost \
      -e "DB_HOSTNAME=$db_host" /opt/immich/.env; then
    msg_warn "Expected local PostgreSQL and a private IPv4 address on the Immich LXC."
    return 1
  fi

  msg_warn "The Immich login may be a PostgreSQL superuser. ReverseGeo has no web login."
  prompt_confirm "Is UI access restricted and should CT $CTID use the database login from CT $source_id ($db_host)?" "n" || return 0
  { pct exec "$source_id" -- grep -E '^DB_(USERNAME|PASSWORD|DATABASE_NAME|PORT)=' /opt/immich/.env && echo END; } |
    pct exec "$CTID" -- bash -c "$(declare -f reversegeo_ready reversegeo_import_db)
      APP=immich-reversegeo
      reversegeo_import_db \"\$@\"" _ "$db_host" "$ui_url" || return 1
  msg_ok "Immich database connection verified. Automatic processing is disabled."
}

start
build_container
description

msg_ok "Immich ReverseGeo installation completed."
ui_url=$(pct exec "$CTID" -- sed -n 's/^ASPNETCORE_URLS=//p' /etc/immich-reversegeo/service.env) || ui_url=""
if [[ "$ui_url" == "http://127.0.0.1:8080" ]]; then
  msg_warn "Local access only. No private IPv4 address was available on eth0 during setup."
elif [[ -n "${IP:-}" && "$ui_url" == "http://${IP}:8080" ]]; then
  if command -v pveversion >/dev/null && prompt_confirm "Connect to an existing Immich LXC on this node?" "n"; then
    reversegeo_connect || msg_warn "Automatic setup failed. Check PostgreSQL access and follow the manual connection guide."
  fi
  echo -e "${GATEWAY}${BGN}http://${IP}:8080${CL}"
else
  msg_warn "Could not confirm the browser URL. Check ASPNETCORE_URLS in /etc/immich-reversegeo/service.env."
fi
echo "See docs/immich-reversegeo/README.md in the installer repository for setup."
