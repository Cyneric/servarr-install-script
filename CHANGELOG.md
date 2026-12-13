# Changelog

## 4.3.0 - 2026-12-13

- Add Jellyfin as an optional application ([#8](https://github.com/Cyneric/servarr-install-script/issues/8)). Native mode installs the stable server tarball with the portable jellyfin-ffmpeg build (digest-checked) as its runtime; Docker mode uses the official `jellyfin/jellyfin` image with the configured user and group.
- Mount the shared root read-only for Jellyfin and keep its cache outside the backed-up data directory.
- Offer hardware transcoding through `/dev/dri` when a render device exists: render group access natively (plus the free Intel VA-API driver on amd64), device and group passthrough in Docker.
- Wait for Jellyfin's health endpoint to report `Healthy`; it answers 200 with `Degraded` while starting.
- Reject Compose overrides that add devices or supplementary groups.

## 4.2.0 - 2026-12-13

- Add SABnzbd as an optional application ([#7](https://github.com/Cyneric/servarr-install-script/issues/7)). Native mode builds the stable source release, checked against its published SHA-256 digest, into an isolated Python environment under `/opt/servarr-runtime/sabnzbd`; Docker mode uses `lscr.io/linuxserver/sabnzbd`.
- Install `par2`, `7zip` and `unrar` for native SABnzbd. On Debian without `non-free`, stop with instructions instead of changing apt sources.
- Seed a fresh SABnzbd configuration with the port and download folders under the shared root. In Docker, accept the `sabnzbd` service name so the media managers can connect.
- Generalize the isolated runtime handling (backup, promotion, rollback) that Seerr used, so SABnzbd's environment is staged and restored the same way.

## 4.1.0 - 2026-12-13

- Add qBittorrent as an optional application ([#6](https://github.com/Cyneric/servarr-install-script/issues/6)). Native mode installs the static [qbittorrent-nox-static](https://github.com/userdocs/qbittorrent-nox-static) build, checked against its published SHA-256 digest; Docker mode uses `lscr.io/linuxserver/qbittorrent`.
- Ask for a peer port and publish it for TCP and UDP. Port conflict checks now cover UDP and every port an application uses.
- Seed a fresh qBittorrent configuration with the chosen ports, the download directory under the shared root, and the accepted legal notice. Later changes in the web interface are kept.
- Accept menu numbers beyond 7. Existing numbers are unchanged.
- Reject system directories as media or download roots by path component, so `/library` is accepted and `/usr/share/media` is not.

## 4.0.1 - 2026-11-22

- Update native Seerr's bundled Node.js to [22.23.5](https://github.com/nodejs/node/releases/tag/v22.23.5) for security fixes. Rerun the installer and select Seerr in native mode to update an existing native installation.

## 4.0.0 - 2026-09-11

- Choose native systemd services or a Docker Compose stack, then one, several, or all applications.
- Add independent Whisparr v3 and native/container Seerr installation. Keep Radarr, Sonarr, Lidarr, Prowlarr, and Whisparr v2.
- Resolve native Whisparr releases from the respective GitHub repositories, filtering stable releases by major version.
- Remove retired Readarr from new installations. Existing Readarr data and services are untouched.
- Add system SQLite/ICU dependencies and the conditional glibc compatibility workaround. Preserve Sonarr's separate native download route.
- Fix empty menu input, interactive piped invocation, account/group creation, package-state checks, missing download dependencies, and unbounded startup waits.
- Stage native downloads and Seerr builds before downtime. Back up offline application data, binaries/runtime, and service configuration before replacement.
- Install Docker from its official apt repository when requested. Pin deployed container digests; update selected services without deleting unrelated services or volumes.
- Add automated regression checks and opt-in live installation/update tests across Debian 12/13 and Ubuntu 22.04/24.04.

### Upstream provenance

Compared with the November 2024 Cyneric snapshot, upstream added Whisparr v3 in December 2024, removed Readarr in September 2025, corrected SQLite loading in October 2025, and added ICU dependencies and a startup timeout in September 2026. The reviewed installer baseline is [Servarr/Wiki at 57803a80](https://github.com/Servarr/Wiki/blob/57803a80a5177334e346979944ac4bcd65e59044/servarr/servarr-install-script.sh).

Upstream's later removal of the old Whisparr v3 download route is not a reason to remove native v3 support: the [Whisparr-Eros repository](https://github.com/Whisparr/Whisparr-Eros/releases) currently publishes native binaries. This installer uses those releases directly.

The fork remains independent and retains Christian Blank's authorship and the original community credits: DoctorArr, Bakerboy448, and the Servarr community.
