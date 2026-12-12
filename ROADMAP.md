# Roadmap

## Immich ReverseGeo (v0.1)

**Status:** Upstream review started. Native build, database compatibility, and installer behavior remain unverified.

**Goal:** Add Immich ReverseGeo to this repository as an independent native Proxmox LXC using the existing Community Scripts conventions. The first implementation should establish whether a pinned upstream release can be packaged without maintaining changes to the application source. Release, runtime packaging and database privileges remain open.

### Upstream findings

- ReverseGeo connects directly to Immich's PostgreSQL database and writes location fields. Upstream calls for taking a database backup and disabling Immich's own reverse geocoding before using ReverseGeo to avoid competing writes. [Upstream README](https://github.com/immich-reversegeo/immich-reversegeo/blob/master/README.md)
- Upstream builds a framework-dependent .NET 10 application for Linux x64 and arm64. Its container runs as an unprivileged user, listens on port 8080, bundles geographic data, and persists data and configuration separately. This provides a reference for a native service. [Dockerfile](https://github.com/immich-reversegeo/immich-reversegeo/blob/master/src/ImmichReverseGeo.Web/Dockerfile)
- The app uses process environment variables for PostgreSQL and can optionally use the Immich HTTP API for photo previews. Downloaded geographic datasets affect storage sizing. [Compose example](https://github.com/immich-reversegeo/immich-reversegeo/blob/master/docker-compose.yml)
- Upstream is licensed under AGPL-3.0. Review the distribution and source obligations for the chosen packaging approach before publishing. [Upstream license](https://github.com/immich-reversegeo/immich-reversegeo/blob/master/LICENSE)

### Remaining work

- [ ] Select an upstream release and confirm its .NET runtime, native libraries and bundled-data requirements on the target Debian LXC.
- [ ] Inspect the database queries and supported Immich schemas. Determine the minimum PostgreSQL privileges, then verify read and write behavior against a disposable database before any use with a live Immich instance.
- [ ] Verify a non-root systemd service with persistent data, settings and key material, protected database credentials and a UI reachable only from the intended network.
- [ ] Reuse the repository's pinned Community Scripts Core and installer/update conventions. Verify a fresh install and an update that preserves settings, data, and credentials. Document installation and updates after verification.

**Change log:** v0.1 records the initial upstream review and verification plan.
