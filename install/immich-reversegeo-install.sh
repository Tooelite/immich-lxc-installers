#!/usr/bin/env bash

# Derived from Community Scripts' Shoko installer and the Immich Tools installer.
# Copyright (c) 2021-2026 community-scripts ORG
# License: MIT | https://github.com/community-scripts/ProxmoxVE/raw/main/LICENSE
# Source: https://github.com/immich-reversegeo/immich-reversegeo

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

case "$(dpkg --print-architecture)" in
  amd64 | arm64) ;;
  *)
    msg_error "Immich ReverseGeo requires amd64 or arm64."
    exit 1
    ;;
esac

DOTNET_VERSION="10" DOTNET_TYPE="aspnetcore" setup_dotnet
app_dir=/opt/immich-reversegeo
state_dir=/var/lib/immich-reversegeo
fetch_and_deploy_gh_release "immich-reversegeo" "immich-reversegeo/immich-reversegeo" \
  "prebuild" "v0.1.0" "$app_dir" "immich-reversegeo-web.zip"

msg_info "Validating Immich ReverseGeo package"
jq -e '.version == "0.1.0" and .sourceCommit == "cfc50af803f35887c575db664628ae72691c9d5f"' \
  "$app_dir/release-build.json" >/dev/null
test -s "$app_dir/ImmichReverseGeo.Web.dll"
for db in overture-airports.db overture-country-divisions.db; do
  cmp -s <(printf 'SQLite format 3\0') <(head -c 16 "$app_dir/bundled-data/defaults/$db")
done
# The production build reads /app/bundled-data even outside Docker.
test -s "$app_dir/bundled-data/iso3166.json"
mkdir -p /app
if [[ ! /app/bundled-data -ef "$app_dir/bundled-data" ]]; then
  ln -sT "$app_dir/bundled-data" /app/bundled-data
fi
msg_ok "Validated Immich ReverseGeo package"

msg_info "Configuring Immich ReverseGeo service"
useradd --system --user-group --no-create-home --home-dir "$state_dir" \
  --shell /usr/sbin/nologin immich-reversegeo
install -d -o immich-reversegeo -g immich-reversegeo -m 0750 "$state_dir" "$state_dir/config" "$state_dir/data"
install -d -m 0750 /etc/immich-reversegeo
install -m 0600 /dev/null /etc/immich-reversegeo/service.env
# Match the PVE Core's primary eth0 address. Only expose the UI on a private LAN.
ui_ip=$(ip -4 -o addr show dev eth0 2>/dev/null | awk -F '[ /]+' 'NR == 1 {print $4}' || true)
case "$ui_ip" in
  10.* | 172.1[6-9].* | 172.2[0-9].* | 172.3[01].* | 192.168.*) ;;
  *) ui_ip=127.0.0.1 ;;
esac
ui_url="http://$ui_ip:8080"
cat <<CONFIG >/etc/immich-reversegeo/service.env
ASPNETCORE_URLS=$ui_url
# Keep the Immich database disconnected until ready to test integration.
# DB_HOSTNAME=
# DB_PORT=5432
# DB_DATABASE_NAME=immich
# DB_USERNAME=
# DB_PASSWORD=
CONFIG

cat <<'UNIT' >/etc/systemd/system/immich-reversegeo.service
[Unit]
Description=Immich ReverseGeo
Wants=network-online.target
After=network-online.target

[Service]
Type=simple
User=immich-reversegeo
WorkingDirectory=/opt/immich-reversegeo
Environment=HOME=/var/lib/immich-reversegeo
Environment=CONFIG_DIR=/var/lib/immich-reversegeo/config
Environment=DATA_DIR=/var/lib/immich-reversegeo/data
EnvironmentFile=/etc/immich-reversegeo/service.env
ExecStart=/usr/bin/dotnet /opt/immich-reversegeo/ImmichReverseGeo.Web.dll
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
UNIT
systemctl enable -q --now immich-reversegeo
if ! curl --noproxy '*' -fs --max-time 3 --retry 10 --retry-connrefused --retry-delay 1 \
  --retry-max-time 30 "$ui_url/" -o /dev/null; then
  msg_error "ReverseGeo did not respond at $ui_url. Check journalctl -u immich-reversegeo."
  exit 1
fi
msg_ok "Configured Immich ReverseGeo service"

motd_ssh
customize
cleanup_lxc
