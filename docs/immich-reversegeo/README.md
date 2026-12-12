# Immich ReverseGeo LXC installer preview

The installer deploys the upstream v0.1.0 native release to a separate unprivileged Debian 13 LXC. Default resources are 2 vCPUs, 2 GiB RAM and 16 GiB disk. These are starting values for an installation test. Downloaded geodata can require more disk space.

## Install on Proxmox

First disable **Immich’s built-in Reverse Geocoding** in the Immich instance under **Administration → Settings → Reverse Geocoding**. The installer asks you to confirm this in the console, and the same confirmation is required for `update`. Answer **yes** only after changing the setting. The default is **no**. Cancelled or unattended runs stop before provisioning or application updates. The script does not change Immich settings.

```bash
curl -fsSLo /tmp/immich-reversegeo-ct.sh https://raw.githubusercontent.com/Tooelite/immich-lxc-installers/main/ct/immich-reversegeo.sh &&
  bash /tmp/immich-reversegeo-ct.sh
```

Choose an unused container ID. From the new LXC console:

```bash
systemctl status immich-reversegeo --no-pager
curl -fSs -o /dev/null -w '%{http_code}\n' http://127.0.0.1:8080/
```

The service starts without Immich credentials. Configuration and data persist under `/var/lib/immich-reversegeo`. The UI listens on loopback. For LAN access, set `ASPNETCORE_URLS` to an address on the trusted network in `/etc/immich-reversegeo/service.env` and restart the service. Follow the [upstream network guidance](https://github.com/immich-reversegeo/immich-reversegeo#important-notes).

## Database integration

Before connecting a test Immich database, disable built-in Reverse Geocoding in that Immich instance. ReverseGeo writes location names directly to PostgreSQL. Supply database settings through the root-owned service environment file and restart the service. Use a disposable Immich database for validating permissions and writes. The installer does not change the Immich server or create database roles.

## Updates

The generated `update` entry point uses this repository and the shared pinned Community Scripts Core. Application upgrades are pending staged update verification. See the [roadmap](../../ROADMAP-immich-reversegeo.md).
