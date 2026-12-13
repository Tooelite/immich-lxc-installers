# Immich ReverseGeo LXC - RC1

## Scope and decisions

- Port Immich ReverseGeo to an independent, unprivileged Proxmox LXC using the existing Community Scripts installer contract. Use the same immutable Core pin as Immich and Immich Tools, currently `12d3081e45f10ab2cf0d257d16c3e1c6ec0d3854`.
- Reuse the pinned Core for provisioning, release handling and the generated updater wherever it supplies the required behavior. Reuse existing installer patterns from `ct/immich-tools.sh` and `install/immich-tools-install.sh`. Add ReverseGeo-specific code only for gaps demonstrated by inspecting the available helpers and app requirements.
- Entry points: `ct/immich-reversegeo.sh` and `install/immich-reversegeo-install.sh`. Deploy the verified upstream web release package natively, using Core archive extraction. Application changes require a demonstrated gap.
- **Required before operation:** Disable Immich's built-in Reverse Geocoding in the Immich instance through Administration → Settings → Map & GPS Settings → Reverse Geocoding before running ReverseGeo. ReverseGeo uses existing GPS coordinates. This upstream prerequisite requires explicit operator confirmation at the shared CT entry point before each install or update. The Core prompt defaults to no and stops unattended runs. The installer leaves Immich settings under the operator's control. [Upstream prerequisite](https://github.com/immich-reversegeo/immich-reversegeo#important-notes) · [Immich settings reference](https://docs.immich.app/administration/system-settings/#reverse-geocoding-settings)
- [Installer v0.1.0-rc1](https://github.com/Tooelite/immich-lxc-installers/releases/tag/immich-reversegeo-v0.1.0-rc1) is published. The application remains pinned to v0.1.0. Startup and restart passed in a Debian 13 amd64 shell (IRG-008). Fresh Proxmox installation, resource sizing under load, database integration and an actual LXC upgrade remain open.

## M0 - Evidence

- [x] IRG-001 Review the [upstream Dockerfile](https://github.com/immich-reversegeo/immich-reversegeo/blob/master/src/ImmichReverseGeo.Web/Dockerfile) (blob `287cc84`), [Compose file](https://github.com/immich-reversegeo/immich-reversegeo/blob/master/docker-compose.yml) (blob `9b6be7e`) and [web project](https://github.com/immich-reversegeo/immich-reversegeo/blob/master/src/ImmichReverseGeo.Web/ImmichReverseGeo.Web.csproj) (blob `73bcbe2`). The image uses .NET 10, framework-dependent publish for Linux x64 and arm64, a separate bundled-data copy, and a non-root runtime. Dependencies include DuckDB, SQLite and Npgsql. Compose provides persistent paths and process environment variables. Upstream is [AGPL-3.0](https://github.com/immich-reversegeo/immich-reversegeo/blob/master/LICENSE).
- [x] IRG-002 Review the [Immich Tools roadmap](ROADMAP-immich-tools.md), [CT script](ct/immich-tools.sh) and [install script](install/immich-tools-install.sh). The existing patterns cover independent provisioning, pinned Core, canonical fork origin, the generated updater and staged builds.
- [x] IRG-003 Identify reusable .NET and release helpers. The exact [Core pin](https://github.com/community-scripts/core/blob/12d3081e45f10ab2cf0d257d16c3e1c6ec0d3854/lib/runtime.func) includes `setup_dotnet`; `DOTNET_VERSION=10 DOTNET_TYPE=sdk setup_dotnet` covers the build toolchain. The pinned [forge helpers](https://github.com/community-scripts/core/blob/12d3081e45f10ab2cf0d257d16c3e1c6ec0d3854/lib/forge.func) provide GitHub release checking and deployment to a staging target. The [Lingarr installer](https://github.com/community-scripts/ProxmoxVE/blob/4f806a036f307eab0ce112eb6403895f5dd44d78/install/lingarr-install.sh) is a native precedent for .NET 10 setup, GitHub source acquisition, framework-dependent publish and systemd. The standard path leaves ReverseGeo-specific build and data validation to the installer.
- [x] IRG-004 Verify the initial [published release](https://github.com/immich-reversegeo/immich-reversegeo/releases/tag/v0.1.0): `v0.1.0` points to `cfc50af803f35887c575db664628ae72691c9d5f` and was the latest published release returned by GitHub. Downloaded `immich-reversegeo-web.zip`, checked its ZIP integrity, matched embedded source metadata against the tag and matched SHA-256 `f38d1643ed342c2145872047d73a94e83899a8cc5944e827b963213b34be312f` against both the release API asset digest and `SHA256SUMS`. The package contains the DLL, ASP.NET Core 10 runtime metadata, static asset metadata, and Linux x64 and arm64 native DuckDB/SQLite libraries. Both bundled databases have valid SQLite headers and hash to their tagged Git LFS object IDs. Native startup verification is recorded under IRG-008.
- [ ] IRG-005 Finish auditing SQL reads, updates and reset operations against the selected tag. Initial v0.1.0 review found reads from `asset` and `asset_exif`, plus updates and bulk resets of `asset_exif.city/state/country`. Verify the minimum permissions against a real matching schema, including `RETURNING` and reset scopes. Record supported Immich schemas, minimum candidate privileges and any statements that require broader rights. Upstream writes location fields directly and calls for disabling Immich reverse geocoding before use to avoid competing writes. Verify permissions and behavior with a disposable Immich database before enabling writes on a deployed instance.

## M1 - Native installation

Requires IRG-003 and IRG-004.

| Upstream image step | Native LXC equivalent |
| --- | --- |
| .NET 10 build and ASP.NET runtime images | Install only the required ASP.NET Core 10 runtime with `DOTNET_VERSION=10 DOTNET_TYPE=aspnetcore setup_dotnet`. Verify native library loading on the target Debian template. |
| Restore and publish | For installation use the pinned Core GitHub release helper in `prebuild` mode with the exact `immich-reversegeo-web.zip` asset name. Stage extraction and validate release identity and required files before activation. Follow the [Shoko native installer](https://github.com/community-scripts/ProxmoxVE/blob/4f806a036f307eab0ce112eb6403895f5dd44d78/install/shoko-install.sh) for the runtime-plus-prebuilt-ZIP pattern. |
| Separate copy of `bundled-data` | Link the native package’s bundled data to the [production lookup path](https://github.com/immich-reversegeo/immich-reversegeo/blob/cfc50af803f35887c575db664628ae72691c9d5f/src/ImmichReverseGeo.Web/Program.cs#L25-L27) at `/app/bundled-data`. Check the ISO catalog and SQLite headers. No SDK, Git LFS checkout, Docker image or second install path is required for this package. |
| Non-root user, port 8080, `/config` and `/data` | Use a non-root systemd service running `dotnet ImmichReverseGeo.Web.dll`. Preserve the two writable paths through `CONFIG_DIR` and `DATA_DIR`, including Data Protection keys and cache state. Pass protected database settings as process environment and document network exposure. |

- [x] IRG-006 Add the two installer entry points with existing Core provisioning, canonical installer origin, shared Core pin and generated `update`. Keep shared Core unmodified.
- [x] IRG-007 Implement initial prebuilt package deployment and the native service. Release files and writable state use separate paths. Use provisional defaults of 2 vCPUs, 2 GiB RAM and 16 GiB disk for the fresh LXC test. Measure workload use before treating these as sizing recommendations.
- [ ] IRG-008 Verify install, startup, HTTP response and restart in a fresh LXC using the normal installer entry point. Check bundled lookups and persistent paths. The pinned Core archive extraction and package checks passed. Shell syntax passed for both scripts. The native package returned HTTP 200 on two starts without database credentials and persisted its Data Protection key in a Debian 13 amd64 shell environment with ASP.NET Core 10.0.16. Proxmox provisioning, systemd execution and the generated updater still need a real LXC test.

## M2 - Immich integration

Requires IRG-005 and IRG-008.

- [ ] IRG-009 Verify connectivity to a separate Immich database, then exercise a preview and a selected write on disposable data. Verify which fields change and how to recover them. Keep database-role creation and changes to Immich settings out of installer provisioning.
- [ ] IRG-010 PostgreSQL setup, scheduling and optional Caddy HTTPS are documented. v0.1.0 uses direct PostgreSQL access. Verify connection permissions and document dataset storage requirements.
- [ ] IRG-014 Evaluate password protection before access to the ReverseGeo web UI. Version 0.1.0 has no built-in sign-in. Check that unauthenticated users cannot open the dashboard or deep links, trigger processing or reset location data, including through direct access to port 8080. Evaluate encrypted credential transport and document the recommended approach and trade-offs.

- [ ] IRG-015 Verify the optional same-node Immich CTID connection on a fresh PVE install. Check cancellation, database denial, existing settings, service recovery, disabled scheduling and credential preservation on update. Use a disposable database. Verify reuse of existing access, confirmed per-client SCRAM rules and rollback after a failed retry.

## M3 - Update and release readiness

- [x] IRG-011 Stage the approved web ZIP with Core `singlefile`, check its SHA-256 before Core extraction, validate the package and exchange runtime directories on Debian 13. Check systemd and HTTP readiness and restore the previous runtime on startup failure. [Operator instructions](docs/immich-reversegeo/README.md#updates).
  - Community Scripts reference at `bbbcf060`: [Ollama staging](https://github.com/community-scripts/ProxmoxVE/blob/bbbcf0609c798e222f43ed19c7b3c29102568803/ct/ollama.sh), [Shoko ZIP](https://github.com/community-scripts/ProxmoxVE/blob/bbbcf0609c798e222f43ed19c7b3c29102568803/ct/shoko.sh) and [iVentoy readiness](https://github.com/community-scripts/ProxmoxVE/blob/bbbcf0609c798e222f43ed19c7b3c29102568803/ct/iventoy.sh).
  - Verified v0.1.0 provenance against `immich-reversegeo/immich-reversegeo/.github/workflows/release.yml` and the IRG-004 source commit. The installer retains a manual version pin. Worker and schema confirmation remains manual.
- [ ] IRG-012 Verify updater origin and pin, restart, no-new-release behavior, failed update and one version upgrade through the normal `update` entry point. Review the installer diff and check the published installation instructions against the verified behavior.

- [ ] IRG-013 Implement and verify stable release selection, asset digest and signed provenance checks against the expected upstream release workflow, package identity, supported database schema and idle worker checks. Exercise rejection paths before enabling unpinned application updates. Activation remains operator-invoked and depends on IRG-009/011/012.

## Collision review (v0.3)

Static review of upstream `398de97` and the existing installer contracts. Live compatibility is still open.

| Area | Finding and verification |
| --- | --- |
| Immich metadata writes | **Confirmed overlap.** ReverseGeo updates `asset_exif.city/state/country`, and its reset can clear these fields in bulk. Upstream explicitly warns that Immich's own reverse geocoding can overwrite the same fields. Selected corrections lock and recheck their reviewed rows, but those locks only cover the transaction. Test an Immich metadata refresh and a manual location change on disposable data (IRG-005/009). Disable Immich's built-in Reverse Geocoding before any ReverseGeo run, as required by upstream. Verify the supported workflow with that setting disabled. |
| ReverseGeo jobs | A process-local semaphore coordinates runs inside one instance. This is not a cross-LXC lock. Verify the initial scheduling state and test with one active ReverseGeo worker per Immich database. Review reset and retry behavior before any overlapping run or migration (IRG-009). |
| Immich Tools and database load | The existing Tools audit recorded read-only PostgreSQL operations for its reviewed release. No direct SQL write collision was identified there. API-triggered Immich jobs can still overlap, and all services can compete for DB connections, CPU and I/O. Review relevant Tools API actions and test concurrent reads during a small ReverseGeo batch (IRG-009). |
| Service and network | ReverseGeo's upstream HTTP port is 8080, Tools defaults to 8001, and independent LXCs have separate listeners. Verify unique proxy routing and access control. Upstream advises against public exposure of the ReverseGeo UI; confirm the selected release's authentication behavior before exposing it beyond the intended network (IRG-008/010). |
| Resources and storage | A separate LXC isolates service limits, while the Proxmox host and storage remain shared. Check startup, geodata downloads and cache growth during Immich import/ML activity before setting resource defaults. Keep ReverseGeo state and cache on its own volume paths (IRG-007/008). |
| Installer and updates | Use a separate slug, service, configuration, state and release tracking. Verify the generated updater targets only ReverseGeo and uses the existing shared Core pin. Check database compatibility across independently scheduled Immich and ReverseGeo updates, including pending runs at upgrade time (IRG-011/012). |

Source review: [database writes and resets](https://github.com/immich-reversegeo/immich-reversegeo/blob/398de97f457a41594e7cd38436fe93d21035df08/src/ImmichReverseGeo.Web/Services/ImmichDbRepository.cs), [background processing](https://github.com/immich-reversegeo/immich-reversegeo/blob/398de97f457a41594e7cd38436fe93d21035df08/src/ImmichReverseGeo.Web/Services/ProcessingBackgroundService.cs), and [Immich Tools audit](ROADMAP-immich-tools.md).

## Ongoing maintenance

The shared manual, agent-assisted maintenance cycle applies to this installer. New ReverseGeo application releases require individual approval until staged updates and database integration pass LXC verification. After the gates in IRG-013 have passed, an operator-invoked `update` may select a newer stable upstream release without an application pin or manual approval per release. The common Core pin remains unchanged by application updates. See [AGENTS.md](AGENTS.md#immich-reversegeo---standalone-native-release-package).

## Change log

- v0.16 - Distinguished the published installer RC1 from pending LXC and database checks.
- v0.15 - Shared PostgreSQL access setup and deferred commands with Immich Tools.
- v0.14 - Added optional native database connection by Immich container ID (IRG-015).
- v0.13 - Added evaluation of password protection for the web UI (IRG-014).
- v0.12 - Prepared installer v0.1.0-rc1 for LXC and database integration testing.

- v0.11 - Implemented staged updates for the approved release with HTTP startup verification and runtime recovery. Added the production geodata path and documented PostgreSQL and optional HTTPS configuration.

- v0.10 - Added required interactive confirmation of the Immich Reverse Geocoding setting before installation or update.

- v0.9 - Defined the operator-invoked update target and the gates required before ending interim per-release approval.

- v0.8 - Established the maintenance cycle and interim release policy.

- v0.7 - Added the native installer preview, usage instructions and Debian smoke-test results. The generated update entry point reports the pinned preview version while staged application upgrades remain open.

- v0.6 - Verified the published v0.1.0 native package and bundled databases, selected the existing Core prebuild path, and recorded initial SQL findings.
- v0.5 - Verified .NET 10 and GitHub release helpers at the shared Core pin, identified Lingarr as a native precedent, and recorded the unresolved release reference.
- v0.4 - Made disabling Immich's built-in Reverse Geocoding an explicit upstream prerequisite before operation.
- v0.3 - Recorded collision findings and linked the remaining checks to installer milestones.
- v0.2 - Added Community Scripts reuse requirements, the Docker-to-native build mapping, ordered milestones and verification criteria.
- v0.1 - Recorded the initial upstream review and integration scope.
