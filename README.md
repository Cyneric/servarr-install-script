# Servarr Installation Script

Install one, several, or all supported applications as **native systemd services** or a **Docker Compose stack**. The installer manages downloads, accounts, dependencies, persistent data, startup checks, and backed-up reinstalls.

Written by Christian Blank ([Cyneric](https://github.com/Cyneric)), based on the community Servarr installation script by DoctorArr, Bakerboy448, and other Servarr contributors.

## Applications

| Application | Default host port | Native installation | Container image/channel |
| --- | --- | --- | --- |
| Lidarr | 8686 | Servarr master | `lscr.io/linuxserver/lidarr:latest` |
| Prowlarr | 9696 | Servarr master | `lscr.io/linuxserver/prowlarr:latest` |
| Radarr | 7878 | Servarr master | `lscr.io/linuxserver/radarr:latest` |
| Sonarr | 8989 | Sonarr v4 main | `lscr.io/linuxserver/sonarr:latest` |
| Whisparr v2 | 6969 | Stable v2 GitHub release | `ghcr.io/hotio/whisparr:v2` |
| Whisparr v3 | 6970 | Stable Whisparr-Eros v3 release | `ghcr.io/hotio/whisparr:v3` |
| Seerr | 5055 | Stable source build | `ghcr.io/seerr-team/seerr:latest` |
| qBittorrent | 8080, peer 6881 TCP/UDP | Static build from [qbittorrent-nox-static](https://github.com/userdocs/qbittorrent-nox-static) | `lscr.io/linuxserver/qbittorrent:latest` |
| SABnzbd | 8085 | Stable source release in an isolated Python environment | `lscr.io/linuxserver/sabnzbd:latest` |
| Jellyfin | 8096 | Stable server tarball with portable jellyfin-ffmpeg | `docker.io/jellyfin/jellyfin:latest` |

Whisparr v2 and v3 have independent services and data. Selecting v3 never upgrades or converts v2's database. Readarr has retired and is no longer offered for new installations; existing Readarr files and services are not touched.

## Requirements

- Debian 12/13 or Ubuntu 22.04/24.04, with systemd running.
- Root/sudo access, an interactive terminal, and an internet connection.
- Docker mode: amd64 or arm64. Docker Engine and the Compose plugin can be installed by the wizard.
- Native Arr applications and qBittorrent: amd64, arm64, or armhf where the upstream release provides an artifact. Native Seerr, SABnzbd and Jellyfin: amd64 or arm64.
- Native SABnzbd on Debian: the `non-free` component for `unrar` (Ubuntu ships it in multiverse, which is enabled by default).
- Native Seerr builds need at least 2 GiB available memory plus swap and 4 GiB free build space. Large hosts may still need more memory for current source builds. Docker avoids the local build.
- Space for downloaded/staged application files and full offline application-data backups.

Derivatives and other OS releases are not automatically configured. Rootless/remote Docker, custom native layouts, cross-mode migrations, and automatic Overseerr/Jellyseerr migrations are outside this release.

## Run

Download the script and run it from a terminal:

```bash
curl -fL https://raw.githubusercontent.com/Cyneric/servarr-install-script/main/servarr-install-script.sh -o servarr-install-script.sh
sudo bash servarr-install-script.sh
```

For a branch under review, download that branch's file instead of `main`.

The existing piped invocation is also supported when a controlling terminal is available:

```bash
curl -fsSL https://raw.githubusercontent.com/Cyneric/servarr-install-script/main/servarr-install-script.sh | sudo bash
```

The wizard asks for a deployment mode, applications, service identities, and host ports. Docker mode also asks for timezone and the common media/download directory. qBittorrent also asks for its peer port. In native mode, qBittorrent and SABnzbd ask for their download directory. Jellyfin asks about hardware transcoding when the host has a `/dev/dri` render device. Select applications by number or name, separated by spaces or commas; `all` selects every application. Nothing is installed until the summary is confirmed with `yes`.

After installation, open the printed host URLs and finish each application's setup, including authentication and connections to other services, through its web interface.

## Native mode

Existing applications retain the conventional paths:

| Application | Program directory | Data directory | systemd service |
| --- | --- | --- | --- |
| Lidarr / Prowlarr / Radarr / Sonarr | `/opt/<AppName>` | `/var/lib/<appname>` | `<appname>.service` |
| Whisparr v2 | `/opt/Whisparr` | `/var/lib/whisparr` | `whisparr.service` |
| Whisparr v3 | `/opt/Whisparr-v3` | `/var/lib/whisparr-v3` | `whisparr-v3.service` |
| Seerr | `/opt/Seerr` | `/var/lib/seerr` | `seerr.service` |
| qBittorrent | `/opt/qBittorrent` | `/var/lib/qbittorrent` | `qbittorrent.service` |
| SABnzbd | `/opt/SABnzbd` | `/var/lib/sabnzbd` | `sabnzbd.service` |
| Jellyfin | `/opt/Jellyfin` | `/var/lib/jellyfin` (cache in `/var/cache/jellyfin`) | `jellyfin.service` |

Arr, download client and Jellyfin identities default to the application user and `media` group. Seerr defaults to `seerr:seerr`. Existing service identities and configuration are preserved on reinstall.

Seerr uses an isolated Node.js/pnpm runtime under `/opt/servarr-runtime/seerr` and environment configuration at `/etc/seerr/seerr.conf`. The installer builds a stable source commit using a separate unprivileged build account; it does not replace system Node or install pnpm globally. If a later Seerr release changes its tool requirements, the installer stops before replacing the running installation until the reviewed tool pins are updated.

```bash
sudo systemctl status radarr.service
sudo journalctl -u radarr.service -n 100 --no-pager
```

### qBittorrent

The installer downloads the static `qbittorrent-nox` build for your architecture and checks it against the SHA-256 digest GitHub publishes for the release asset. Static builds behave the same on every supported distribution; the distribution packages range from 4.3 to 5.1. A `qbittorrent-nox@.service` from the Debian/Ubuntu package is never adopted.

On a fresh installation the installer writes a starting configuration with the web interface port, the peer port, the download directory, and the accepted legal notice. After that, qBittorrent owns its settings; reinstalls read the ports back from them. The service runs with `UMask=0002`, so completed downloads stay writable for the `media` group and the media managers can hardlink them. Keep the download directory and the media library on the same filesystem for that.

The web interface user is `admin`. Until you set a password in the web interface, each start logs a new temporary password; the installer prints the command to find it. Categories and the download client entries in Radarr, Sonarr and the other managers are not configured for you.

### SABnzbd

The installer downloads the stable source release, checks it against the SHA-256 digest GitHub publishes for it, and builds a Python virtual environment under `/opt/servarr-runtime/sabnzbd` with the unprivileged build account. System Python packages are not changed. `par2`, `7zip` and `unrar` come from the distribution. Debian ships `unrar` only in `non-free`; without it, SABnzbd cannot unpack downloads, so the installer stops and explains how to enable it instead of editing your apt sources.

A fresh installation gets a starting configuration with the port and `incomplete`/`complete` folders below the download directory. Open the web interface once to run SABnzbd's setup wizard and add your Usenet server; the media managers connect with its API key. After a distribution upgrade that replaces Python, rerun the installer for SABnzbd to rebuild its environment.

### Jellyfin

The installer downloads the stable server tarball from `repo.jellyfin.org` and the portable `jellyfin-ffmpeg` build from GitHub. The ffmpeg archive is checked against GitHub's published SHA-256 digest; repo.jellyfin.org publishes no checksum for the server tarball, so it is only protected by HTTPS, like the Arr downloads. ffmpeg lives under `/opt/servarr-runtime/jellyfin` and is staged, backed up and rolled back with the server. Packages from Jellyfin's apt repository are not adopted.

The cache (`/var/cache/jellyfin`, or `/var/cache/servarr/jellyfin` in Docker) is excluded from backups because Jellyfin rebuilds it. Open the web interface once to create the administrator and add libraries; library setup and the Seerr connection stay manual.

Hardware transcoding is optional. When you enable it, native mode adds the Jellyfin account to the group that owns the render device and installs the free Intel VA-API driver on amd64; Docker mode passes `/dev/dri` and that group into the container. Then select Intel QuickSync or VA-API under Dashboard > Playback > Transcoding. The device passthrough is tested; actual Quick Sync transcoding has not been tested on Intel hardware.

The native completion check requires sustained service activity and successful HTTP responses. Arr checks respect existing bind addresses and URL bases; Seerr uses its public settings endpoint.

## Docker mode

The generated stack is stored in `/opt/servarr-stack`; persistent configuration lives in `/var/lib/servarr/docker/<app>`. Images are resolved from the listed channels and pinned by digest, so an ordinary restart does not unexpectedly change versions.

The wizard can install Docker from its official apt repository. A working existing engine is reused. Conflicting container-runtime packages require manual resolution; the installer does not uninstall them. Published host ports default to all interfaces, and Docker manages its own networking rules.

### Media and downloads

Choose one common parent directory for media and downloads, for example:

```text
/data/
  downloads/
  media/
    movies/
    tv/
    music/
```

The selected root is mounted at the **same path** inside all media managers. A single mount preserves the possibility of hardlinks and atomic moves when downloads and media share a filesystem. External download clients must report consistent paths. Existing media ownership is never changed recursively; give the selected accounts/groups the required access first.

qBittorrent saves to `<root>/downloads/torrents` and SABnzbd to `<root>/downloads/usenet` by default. qBittorrent's peer port is published unchanged for TCP and UDP. Both web interfaces listen on container port 8080 whatever host port you choose, and SABnzbd's starting configuration accepts the `sabnzbd` service name, so the media managers can use `http://sabnzbd:8080`.

Jellyfin receives the root read-only, so it can play but never change the library.

Prowlarr and Seerr do not receive media mounts. Seerr uses its image's explicit user/group setting; LinuxServer and Hotio images use their supported PUID/PGID configuration.

### Connections and operations

Inside the stack, applications connect using service names and container ports:

```text
http://radarr:7878
http://sonarr:8989
http://prowlarr:9696
http://lidarr:8686
http://whisparr:6969
http://whisparr-v3:6969
http://qbittorrent:8080
http://sabnzbd:8080
http://jellyfin:8096
```

Whisparr v3's host port is 6970, but its container still listens on 6969. Host-port customization does not change container ports. Use host URLs from your browser; `localhost` inside a container refers to that container.

```bash
sudo docker compose --project-directory /opt/servarr-stack ps
sudo docker compose --project-directory /opt/servarr-stack logs --tail 100 radarr
sudo docker compose --project-directory /opt/servarr-stack restart radarr
```

Do not edit generated `compose.yaml`. Supported resource/logging adjustments can be placed in `compose.override.yaml`; overrides that redirect images, volumes, ports, identities, devices, supplementary groups, or networking are rejected during installer updates. The generated file uses JSON syntax, which is valid YAML and can be read directly by Compose.

## Add applications and update

Rerun the same script and select the applications to add or update. The saved installation mode is reused. Apps that are not selected remain installed and are not stopped by Docker updates. No automatic update scheduler is installed.

Native files are downloaded or built before the existing service is stopped. Docker images are pulled and validated before downtime. Offline backups are made before replacement. Fresh native services are enabled at boot; existing enablement settings are preserved.

A failed download/build leaves the existing application running. A failed backup prevents replacement. Before new code has launched, failures restore the prior installation and running state; after launch, the affected application is stopped and matching data/code backups are retained for manual recovery because the database may have migrated.

Backups accumulate under `/var/backups/servarr`. They are private, may contain API keys, and are not automatically expired. See [recovery instructions](docs/RECOVERY.md).

## Development and validation

```bash
docker build -t servarr-tests -f tests/Dockerfile .
docker run --rm -v "$PWD:/work:ro" servarr-tests
docker run --rm -v "$PWD:/work:ro" -w /work koalaman/shellcheck:v0.11.0 -x servarr-install-script.sh tests/*.sh
```

For live installation/update tests, use the guarded disposable-container harness:

```bash
bash tests/run-integration.sh native all debian:12
bash tests/run-integration.sh docker all debian:13
```

It creates its own privileged systemd container, with isolated Docker storage for nested stack tests, and removes that container afterward. Never run `native-smoke.sh` or `docker-smoke.sh` directly on a real server. GitHub Actions runs regression tests on all four OS versions; the manually dispatched integration workflow also covers amd64/arm64 runners.

See [validation evidence](docs/VALIDATION.md) for checks actually run, and [the changelog](CHANGELOG.md) for upstream provenance. A configured test matrix is not a claim that every live platform combination has already passed.

## License

[MIT](LICENSE).
