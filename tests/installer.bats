#!/usr/bin/env bats

setup() {
    source "$BATS_TEST_DIRNAME/../servarr-install-script.sh"
    WORK=$(mktemp -d /tmp/servarr-test.XXXXXXXX)
    STATE_DIR="$WORK/state"
    STACK_DIR="$WORK/stack"
    DOCKER_DATA="$WORK/docker-data"
    BACKUP_ROOT="$WORK/backups"
    mkdir -p "$STATE_DIR/apps"
    MODE=native ARCH=amd64
}

teardown() {
    if [[ ${WORK:-} == /tmp/servarr-test.* ]]; then rm -rf -- "$WORK"; fi
}

@test "sourcing the installer does not create installation state" {
    [ ! -e "$STATE_DIR/mode" ]
    [ "${#APP_IDS[@]}" -eq 10 ]
    ! valid_app readarr
}

@test "selection supports names, numbers, commas and deduplication" {
    parse_selection '3, sonarr 3 whisparr-v3'
    [ "${SELECTED[*]}" = 'radarr sonarr whisparr-v3' ]
    parse_selection all
    [ "${#SELECTED[@]}" -eq 10 ]
    parse_selection '8 9 10'
    [ "${SELECTED[*]}" = 'qbittorrent sabnzbd jellyfin' ]
}

@test "invalid and empty selection never index an empty associative key" {
    for answer in '' '0' '11' '99' '08' 'radarr nonsense' ';touch /tmp/unwanted' '$(false)'; do
        run parse_selection "$answer"
        [ "$status" -ne 0 ]
        [[ "$output" != *'bad array subscript'* ]]
    done
}

@test "prompt assigns the caller variable and handles defaults" {
    local answer=''
    exec {PROMPT_FD}<<<'docker'
    prompt answer 'Mode'
    [ "$answer" = docker ]
    exec {PROMPT_FD}<<<''
    prompt answer 'Mode' native
    [ "$answer" = native ]
}

@test "closed prompt input exits with a helpful error" {
    exec {PROMPT_FD}</dev/null
    run prompt answer 'Mode'
    [ "$status" -ne 0 ]
    [[ "$output" == *'Input closed'* ]]
}

@test "accounts and paths reject root, injection and traversal" {
    valid_account whisparr-v3
    ! valid_account root
    ! valid_account '-r'
    valid_path /srv/media-data
    ! valid_path /srv/../etc
    ! valid_path '/srv/$(id)'
    ! valid_path /
}

@test "port validation rejects arithmetic injection and out of range values" {
    valid_port 5055
    valid_port 65535
    ! valid_port 65536
    ! valid_port 0
    ! valid_port '1+2'
    ! valid_port 05055
}

@test "architecture checks retain armhf Arr support but reject Seerr and Docker" {
    ARCH=armhf
    check_architecture radarr
    check_architecture qbittorrent
    run check_architecture seerr
    [ "$status" -ne 0 ]
    run check_architecture sabnzbd
    [ "$status" -ne 0 ]
    run check_architecture jellyfin
    [ "$status" -ne 0 ]
    MODE=docker
    run check_architecture radarr
    [ "$status" -ne 0 ]
}

@test "archive validation rejects traversal, absolute paths, links and wrong roots" {
    python3 - "$WORK" <<'PY'
import io, sys, tarfile
for kind, name in [('traversal','App/../../outside'), ('absolute','/outside'), ('link','App/link'), ('wrong','Wrong/file')]:
    with tarfile.open(sys.argv[1]+'/'+kind+'.tar.gz','w:gz') as t:
        m=tarfile.TarInfo(name)
        if kind=='link': m.type=tarfile.SYMTYPE; m.linkname='/etc'
        t.addfile(m,io.BytesIO())
PY
    mkdir "$WORK/extract"
    for kind in traversal absolute link wrong; do
        run extract_archive "$WORK/$kind.tar.gz" "$WORK/extract" App
        [ "$status" -ne 0 ]
    done
    [ ! -e "$WORK/outside" ]
}

@test "valid application archives extract only after validation" {
    mkdir -p "$WORK/input/App" "$WORK/extract"
    printf payload > "$WORK/input/App/file"
    tar -czf "$WORK/app.tar.gz" -C "$WORK/input" App
    run extract_archive "$WORK/app.tar.gz" "$WORK/extract" App
    [ "$status" -eq 0 ]
    [ "$(cat "$WORK/extract/App/file")" = payload ]
}

@test "release asset resolution is architecture specific and excludes musl" {
    cat > "$WORK/release.json" <<'JSON'
{"assets":[{"name":"Whisparr.3.linux-x64.tar.gz","browser_download_url":"https://example.org/right"},{"name":"Whisparr.3.linux-musl-x64.tar.gz","browser_download_url":"https://example.org/wrong"}]}
JSON
    [ "$(release_asset_url "$WORK/release.json" x64)" = https://example.org/right ]
    run release_asset_url "$WORK/release.json" arm64
    [ "$status" -ne 0 ]
}

@test "release resolution excludes drafts prereleases and another major" {
    fetch() {
        cat > "$2" <<'JSON'
[{"tag_name":"v4.0.0","draft":false,"prerelease":false,"published_at":"2026-09-11"},{"tag_name":"v3.9.0","draft":false,"prerelease":true,"published_at":"2026-09-10"},{"tag_name":"v3.1.0","draft":false,"prerelease":false,"published_at":"2026-09-09"}]
JSON
    }
    resolve_github_release owner/repo 3 "$WORK/release.json"
    [ "$(jq -r .tag_name "$WORK/release.json")" = v3.1.0 ]
}

@test "missing group is created even when username matches it" {
    getent() { return 2; }
    groupadd() { printf 'group %s\n' "$*" >> "$WORK/calls"; }
    useradd() { printf 'user %s\n' "$*" >> "$WORK/calls"; }
    id() { case $1 in -u) echo 900;; -G) echo 900;; esac; }
    usermod() { :; }
    # Group lookup must resolve after creation.
    getent() { if [[ $1 == group && -f $WORK/calls ]]; then echo 'seerr:x:900:'; else return 2; fi; }
    ensure_account seerr seerr
    grep -q 'group --system seerr' "$WORK/calls"
    grep -q 'user --system' "$WORK/calls"
}

@test "SQLite workaround is skipped when the bundled file is absent" {
    mkdir "$WORK/app"
    getconf() { return 99; }
    sqlite_compatibility "$WORK/app"
}

@test "SQLite workaround preserves a modern glibc bundle" {
    mkdir "$WORK/app"
    echo bundled > "$WORK/app/libe_sqlite3.so"
    getconf() { echo 'glibc 2.39'; }
    sqlite_compatibility "$WORK/app"
    [ ! -L "$WORK/app/libe_sqlite3.so" ]
}

@test "state is data not sourced shell and rejects mode changes" {
    ACCOUNT[radarr]=radarr GROUP[radarr]=media PORT[radarr]=7878
    write_state radarr 'https://example.org/a?x=1' v1 abc
    [ "$(jq -r .mode "$(state_file radarr)")" = native ]
    MODE=docker
    run read_saved_app radarr
    [ "$status" -ne 0 ]
    [[ "$output" == *'cross-mode migration'* ]]
}

make_records() {
    local app
    MODE=docker MEDIA_ROOT=/data TIMEZONE=Etc/UTC
    mkdir -p "$WORK/records"
    for app in "${APP_IDS[@]}"; do
        ACCOUNT[$app]=$app GROUP[$app]=media PORT[$app]=${DEFAULT_PORT[$app]} PEER_PORT[$app]=${DEFAULT_PEER_PORT[$app]:-}
        write_state "$app" "${IMAGE[$app]}" v1 "${IMAGE[$app]%:*}@sha256:$(printf 'a%.0s' {1..64})" "$WORK/records/$app.json"
        jq '.+{uid:"1001",gid:"1002"}' "$WORK/records/$app.json" > "$WORK/r.tmp"
        mv "$WORK/r.tmp" "$WORK/records/$app.json"
    done
}

@test "Compose uses independent Whisparr configs and fixed container ports" {
    make_records
    jq '.port=8888' "$WORK/records/radarr.json" > "$WORK/r.tmp"
    mv "$WORK/r.tmp" "$WORK/records/radarr.json"
    render_compose "$WORK/records" "$WORK/compose.yaml"
    jq -e '.services.radarr.ports[0] | .published=="8888" and .target==7878' "$WORK/compose.yaml"
    jq -e '.services["whisparr-v3"].ports[0] | .published=="6970" and .target==6969' "$WORK/compose.yaml"
    jq -e '.services.whisparr.volumes[0].source != .services["whisparr-v3"].volumes[0].source' "$WORK/compose.yaml"
}

@test "Compose preserves shared data paths and Seerr identity conventions" {
    make_records
    MEDIA_ROOT=/srv/library
    render_compose "$WORK/records" "$WORK/compose.yaml"
    jq -e '.services.radarr.volumes[1] | .source=="/srv/library" and .target=="/srv/library"' "$WORK/compose.yaml"
    jq -e '.services.seerr | .user=="1001:1002" and (.environment|has("PUID")|not) and (.volumes|length)==1' "$WORK/compose.yaml"
    jq -e '.services.prowlarr.volumes|length==1' "$WORK/compose.yaml"
}

@test "Compose publishes qBittorrent peer ports for TCP and UDP without moving the WebUI" {
    make_records
    jq '.port=8090 | .peer_port=51413' "$WORK/records/qbittorrent.json" > "$WORK/r.tmp"
    mv "$WORK/r.tmp" "$WORK/records/qbittorrent.json"
    render_compose "$WORK/records" "$WORK/compose.yaml"
    jq -e '.services.qbittorrent.ports == [
        {target:8080,published:"8090",host_ip:"0.0.0.0",protocol:"tcp"},
        {target:51413,published:"51413",host_ip:"0.0.0.0",protocol:"tcp"},
        {target:51413,published:"51413",host_ip:"0.0.0.0",protocol:"udp"}]' "$WORK/compose.yaml"
    jq -e '.services.qbittorrent.environment | .WEBUI_PORT=="8080" and .TORRENTING_PORT=="51413" and .PUID=="1001"' "$WORK/compose.yaml"
    jq -e '.services.qbittorrent.volumes[1].target=="/data"' "$WORK/compose.yaml"
    jq -e '(.services.radarr.ports|length)==1 and (.services.radarr.environment|has("TORRENTING_PORT")|not)' "$WORK/compose.yaml"
}

@test "peer port is saved and required only for download clients" {
    ACCOUNT[qbittorrent]=qbittorrent GROUP[qbittorrent]=media PORT[qbittorrent]=8080 PEER_PORT[qbittorrent]=6881
    write_state qbittorrent https://example.org/q 5.3.1 abc
    [ "$(jq -r .peer_port "$(state_file qbittorrent)")" = 6881 ]
    PEER_PORT=()
    read_saved_app qbittorrent
    [ "${PEER_PORT[qbittorrent]}" = 6881 ]
    ACCOUNT[radarr]=radarr GROUP[radarr]=media PORT[radarr]=7878
    write_state radarr https://example.org/r v1 abc
    jq -e 'has("peer_port")|not' "$(state_file radarr)"
    jq 'del(.peer_port)' "$(state_file qbittorrent)" > "$WORK/r.tmp"
    mv "$WORK/r.tmp" "$(state_file qbittorrent)"
    run read_saved_app qbittorrent
    [ "$status" -ne 0 ]
}

@test "qBittorrent settings are read from both the 5.3 and the older layout" {
    printf '%s\n' '[BitTorrent]' 'Session\Port=51413' '[WebUI]' 'Port=8090' 'Address=::' 'HTTPS\Enabled=true' > "$WORK/new.conf"
    [ "$(qbt_read "$WORK/new.conf")" = '8090 51413 :: https' ]
    printf '%s\n' '[Preferences]' 'Connection\PortRangeMin=6881' 'WebUI\Port=8085' > "$WORK/old.conf"
    [ "$(qbt_read "$WORK/old.conf")" = '8085 6881 * http' ]
    printf '%s\n' '[Preferences]' 'WebUI\Port=8085' > "$WORK/nopeer.conf"
    [ "$(qbt_read "$WORK/nopeer.conf")" = '8085 - * http' ]
}

@test "seeded qBittorrent config accepts the notice and keeps the WebUI port inside Docker" {
    ACCOUNT[qbittorrent]=$(id -un) GROUP[qbittorrent]=$(id -gn) PORT[qbittorrent]=8090 PEER_PORT[qbittorrent]=51413
    MODE=docker DOCKER_DATA="$WORK/docker-data"
    mkdir -p "$DOCKER_DATA/qbittorrent"
    seed_qbittorrent_config "$(qbt_config)" /data/downloads/torrents
    [ "$(qbt_config)" = "$WORK/docker-data/qbittorrent/qBittorrent/qBittorrent.conf" ]
    [ "$(qbt_read "$(qbt_config)")" = '8080 51413 * http' ]
    grep -qx 'Accepted=true' "$(qbt_config)"
    grep -qx 'Session\\DefaultSavePath=/data/downloads/torrents' "$(qbt_config)"
    grep -qx 'Connection\\UPnP=false' "$(qbt_config)"
}

@test "qBittorrent native unit uses the managed profile and a group-writable umask" {
    ACCOUNT[qbittorrent]=qbittorrent GROUP[qbittorrent]=media
    write_native_unit qbittorrent "$WORK/unit"
    grep -qx 'ExecStart=/opt/qBittorrent/qbittorrent-nox --profile=/var/lib/qbittorrent' "$WORK/unit"
    grep -qx 'UMask=0002' "$WORK/unit"
}

@test "qBittorrent probe uses the login page, bind address and scheme" {
    data_dir() { printf '%s' "$WORK"; }
    PORT[qbittorrent]=8090
    mkdir -p "$WORK/qBittorrent/config"
    printf '%s\n' '[WebUI]' 'Address=*' > "$WORK/qBittorrent/config/qBittorrent.conf"
    [ "$(native_probe_url qbittorrent)" = 'http://127.0.0.1:8090/' ]
    printf '%s\n' '[WebUI]' 'Address=::' 'HTTPS\Enabled=true' > "$WORK/qBittorrent/config/qBittorrent.conf"
    [ "$(native_probe_url qbittorrent)" = 'https://[::1]:8090/' ]
}

@test "qBittorrent download is pinned to the published asset digest" {
    ACCOUNT[qbittorrent]=$(id -un) GROUP[qbittorrent]=$(id -gn)
    printf payload > "$WORK/payload"
    sum=$(sha256sum "$WORK/payload" | cut -d' ' -f1)
    resolve_github_release() {
        jq -n --arg digest "sha256:$DIGEST" '{tag_name:"release-5.3.1_v2.1.3",assets:[
            {name:"x86_64-qbittorrent-nox",browser_download_url:"https://example.org/q",digest:$digest},
            {name:"aarch64-qbittorrent-nox",browser_download_url:"https://example.org/wrong",digest:$digest}]}' > "$3"
    }
    fetch() { cp "$WORK/payload" "$2"; }
    mkdir "$WORK/good" "$WORK/bad"
    DIGEST=$sum prepare_qbittorrent "$WORK/good"
    [ "$VERSION" = 5.3.1_v2.1.3 ] && [ "$SOURCE" = https://example.org/q ]
    [ -x "$WORK/good/application/qbittorrent-nox" ]
    DIGEST=$(printf 'b%.0s' {1..64}) run prepare_qbittorrent "$WORK/bad"
    [ "$status" -ne 0 ]
    [[ "$output" == *'does not match'* ]]
}

@test "Compose runs SABnzbd on its container port with the shared root and no peer ports" {
    make_records
    jq '.port=8095' "$WORK/records/sabnzbd.json" > "$WORK/r.tmp"
    mv "$WORK/r.tmp" "$WORK/records/sabnzbd.json"
    render_compose "$WORK/records" "$WORK/compose.yaml"
    jq -e '.services.sabnzbd.ports == [{target:8080,published:"8095",host_ip:"0.0.0.0",protocol:"tcp"}]' "$WORK/compose.yaml"
    jq -e '.services.sabnzbd.volumes[1].target=="/data" and (.services.sabnzbd.environment|has("TORRENTING_PORT")|not)' "$WORK/compose.yaml"
}

@test "SABnzbd settings give the probe port, address, URL base and scheme" {
    printf '%s\n' '__version__ = 19' '__encoding__ = utf-8' '[misc]' 'host = ::' 'port = 8095' 'url_base = /sabnzbd/' '[servers]' '[[news.example.org]]' 'port = 563' > "$WORK/a.ini"
    [ "$(sab_read "$WORK/a.ini")" = '8095 :: /sabnzbd http' ]
    printf '%s\n' '[misc]' 'port = 8085' 'url_base = ""' 'enable_https = 1' > "$WORK/b.ini"
    [ "$(sab_read "$WORK/b.ini")" = '8085 127.0.0.1 - https' ]
    printf '%s\n' '[misc]' 'port = 8085' 'enable_https = 1' 'https_port = 9095' > "$WORK/c.ini"
    [ "$(sab_read "$WORK/c.ini")" = '8085 127.0.0.1 - http' ]
    data_dir() { printf '%s' "$WORK"; }
    PORT[sabnzbd]=8095
    cp "$WORK/a.ini" "$WORK/sabnzbd.ini"
    [ "$(native_probe_url sabnzbd)" = 'http://[::1]:8095/sabnzbd/api?mode=version' ]
}

@test "seeded SABnzbd config splits downloads and trusts the service name only in Docker" {
    ACCOUNT[sabnzbd]=$(id -un) GROUP[sabnzbd]=$(id -gn) PORT[sabnzbd]=8095 SAVE_PATH[sabnzbd]="$WORK/dl/usenet"
    runuser() { shift 5; "$@"; }
    mkdir -p "$WORK/docker-data/sabnzbd"
    MODE=docker DOCKER_DATA="$WORK/docker-data"
    seed_download_client sabnzbd
    [ "$(sab_read "$(sab_config)")" = '8080 0.0.0.0 - http' ]
    grep -qx "complete_dir = $WORK/dl/usenet/complete" "$(sab_config)"
    grep -qx 'host_whitelist = sabnzbd,' "$(sab_config)"
    [ -d "$WORK/dl/usenet" ]
    rm "$(sab_config)"
    MODE=native
    data_dir() { printf '%s/native' "$WORK"; }
    mkdir -p "$WORK/native"
    seed_download_client sabnzbd
    [ "$(sab_read "$(sab_config)")" = '8095 0.0.0.0 - http' ]
    ! grep -q host_whitelist "$(sab_config)"
}

@test "SABnzbd unit runs the managed venv against the managed config" {
    ACCOUNT[sabnzbd]=sabnzbd GROUP[sabnzbd]=media
    write_native_unit sabnzbd "$WORK/unit"
    grep -qx 'ExecStart=/opt/servarr-runtime/sabnzbd/bin/python -OO /opt/SABnzbd/SABnzbd.py --browser 0 --config-file /var/lib/sabnzbd/sabnzbd.ini' "$WORK/unit"
    grep -qx 'UMask=0002' "$WORK/unit"
}

@test "missing unrar stops with non-free instructions instead of changing apt sources" {
    dpkg-query() { return 1; }
    apt-get() { printf '%s\n' "$*" >> "$WORK/apt"; }
    apt-cache() { printf 'unrar:\n  Installed: (none)\n  Candidate: (none)\n'; }
    run require_unrar
    [ "$status" -ne 0 ]
    [[ "$output" == *non-free* ]]
    ! grep -q install "$WORK/apt"
    apt-cache() { printf 'unrar:\n  Installed: (none)\n  Candidate: 1:7.0.7-1\n'; }
    ensure_packages() { printf 'ensure %s\n' "$*" >> "$WORK/apt"; }
    require_unrar
    grep -qx 'ensure unrar' "$WORK/apt"
}

@test "Compose gives Jellyfin a read-only library, a separate cache and no devices by default" {
    make_records
    render_compose "$WORK/records" "$WORK/compose.yaml"
    jq -e '.services.jellyfin | .user=="1001:1002" and (.environment|has("PUID")|not)
        and .ports[0].target==8096 and (has("devices")|not) and (has("group_add")|not)' "$WORK/compose.yaml"
    jq -e '.services.jellyfin.volumes == [
        {type:"bind",source:"'"$WORK"'/docker-data/jellyfin",target:"/config",bind:{create_host_path:false}},
        {type:"bind",source:"/var/cache/servarr/jellyfin",target:"/cache",bind:{create_host_path:false}},
        {type:"bind",source:"/data",target:"/data",bind:{create_host_path:false},read_only:true}]' "$WORK/compose.yaml"
    jq -e '.services.radarr.volumes[1] | has("read_only") | not' "$WORK/compose.yaml"
}

@test "Compose passes /dev/dri and the render group only with hardware transcoding" {
    make_records
    jq '.hwaccel=true | .render_gid="992"' "$WORK/records/jellyfin.json" > "$WORK/r.tmp"
    mv "$WORK/r.tmp" "$WORK/records/jellyfin.json"
    render_compose "$WORK/records" "$WORK/compose.yaml"
    jq -e '.services.jellyfin | .devices==[{source:"/dev/dri",target:"/dev/dri",permissions:"rwm"}] and .group_add==["992"]' "$WORK/compose.yaml"
    jq -e '[.services | to_entries[] | select(.key != "jellyfin") | .value | has("devices")] | any | not' "$WORK/compose.yaml"
}

@test "hardware transcoding is saved for Jellyfin only and must be a boolean" {
    ACCOUNT[jellyfin]=jellyfin GROUP[jellyfin]=media PORT[jellyfin]=8096 HWACCEL[jellyfin]=true
    write_state jellyfin https://example.org/j 12.4 abc
    [ "$(jq -r .hwaccel "$(state_file jellyfin)")" = true ]
    HWACCEL[jellyfin]=''
    read_saved_app jellyfin
    [ "${HWACCEL[jellyfin]}" = true ]
    ACCOUNT[radarr]=radarr GROUP[radarr]=media PORT[radarr]=7878 HWACCEL[radarr]=true
    write_state radarr https://example.org/r v1 abc
    jq -e 'has("hwaccel")|not' "$(state_file radarr)"
    HWACCEL[jellyfin]='true,"x":1'
    run write_state jellyfin https://example.org/j 12.4 abc
    [ "$status" -ne 0 ]
}

@test "Jellyfin network settings, seeding and health probe" {
    data_dir() { printf '%s' "$WORK"; }
    [ "$(jf_read "$WORK/missing.xml")" = '8096 -' ]
    ACCOUNT[jellyfin]=$(id -un) GROUP[jellyfin]=$(id -gn) PORT[jellyfin]=8097
    seed_jellyfin_network
    [ "$(jf_read "$(jf_network)")" = '8097 -' ]
    printf '%s\n' '<?xml version="1.0"?>' '<NetworkConfiguration><BaseUrl>jf/</BaseUrl><InternalHttpPort>8099</InternalHttpPort></NetworkConfiguration>' > "$(jf_network)"
    seed_jellyfin_network
    [ "$(jf_read "$(jf_network)")" = '8099 /jf' ]
    PORT[jellyfin]=8099
    [ "$(native_probe_url jellyfin)" = 'http://127.0.0.1:8099/jf/health' ]
}

@test "readiness waits for a healthy body, not just HTTP 200" {
    native_probe_url() { echo http://example.invalid/health; }
    systemctl() { return 0; }
    sleep() { SECONDS=$((SECONDS+30)); }
    curl() { echo Degraded; }
    run native_ready jellyfin
    [ "$status" -ne 0 ]
    curl() { echo Healthy; }
    sleep() { :; }
    native_ready jellyfin
    curl() { echo Degraded; }
    native_ready radarr
}

@test "Jellyfin unit points at the managed data, cache, web client and ffmpeg" {
    ACCOUNT[jellyfin]=jellyfin GROUP[jellyfin]=media
    write_native_unit jellyfin "$WORK/unit"
    grep -qx 'ExecStart=/opt/Jellyfin/jellyfin --datadir /var/lib/jellyfin --cachedir /var/cache/jellyfin --webdir /opt/Jellyfin/jellyfin-web --ffmpeg /opt/servarr-runtime/jellyfin/ffmpeg' "$WORK/unit"
}

@test "media and download directories reject system locations by path component" {
    dedicated_path /data
    dedicated_path /library
    dedicated_path /srv/downloads
    ! dedicated_path /var/lib/media
    ! dedicated_path /opt
    ! dedicated_path /usr/share/media
}

@test "backup data can be restored including its contents" {
    mkdir "$WORK/data" "$WORK/restored"
    echo important > "$WORK/data/database"
    backup_data "$WORK/data" "$WORK/data.tar"
    tar -xf "$WORK/data.tar" -C "$WORK/restored"
    cmp "$WORK/data/database" "$WORK/restored/database"
}

@test "native unit uses explicit v3 executable and separate data" {
    ACCOUNT[whisparr-v3]=whisparr-v3 GROUP[whisparr-v3]=media
    write_native_unit whisparr-v3 "$WORK/unit"
    grep -q '/opt/Whisparr-v3/Whisparr -nobrowser -data=/var/lib/whisparr-v3' "$WORK/unit"
}

@test "Seerr unit uses isolated runtime and persistent config" {
    ACCOUNT[seerr]=seerr GROUP[seerr]=seerr
    write_native_unit seerr "$WORK/unit"
    grep -q 'ExecStart=/opt/servarr-runtime/seerr/bin/node /opt/Seerr/dist/index.js' "$WORK/unit"
    grep -q 'User=seerr' "$WORK/unit"
    grep -q 'EnvironmentFile=/etc/seerr/seerr.conf' "$WORK/unit"
}

@test "native readiness times out instead of hanging" {
    systemctl() { return 1; }
    sleep() { SECONDS=$((SECONDS+30)); }
    run native_ready radarr
    [ "$status" -ne 0 ]
}

@test "native readiness rejects an active service without HTTP" {
    systemctl() { return 0; }
    curl() { return 1; }
    sleep() { SECONDS=$((SECONDS+30)); }
    run native_ready radarr
    [ "$status" -ne 0 ]
}

@test "native HTTP probe respects existing bind address and URL base" {
    data_dir() { printf '%s' "$WORK"; }
    PORT[radarr]=7878
    printf '%s' '<Config><BindAddress>::</BindAddress><UrlBase>/radarr/</UrlBase></Config>' > "$WORK/config.xml"
    [ "$(native_probe_url radarr)" = 'http://[::1]:7878/radarr/ping' ]
}

@test "Docker readiness requires HTTP not just a running container" {
    PORT[radarr]=7878
    container_for() { echo example; }
    docker() { echo running; }
    curl() { return 22; }
    sleep() { SECONDS=$((SECONDS+60)); }
    run docker_ready radarr
    [ "$status" -ne 0 ]
}

@test "failed staging does not stop an existing service or modify its files" {
    run bash "$BATS_TEST_DIRNAME/transaction-fixture.sh" "$WORK" download
    [ "$status" -ne 0 ]
    [ "$(cat "$WORK/bin/Radarr")" = old-binary ]
    [ "$(cat "$WORK/data/db")" = important-data ]
    ! grep -q '^stop ' "$WORK/calls"
}

@test "backup failure restarts the old service without replacement" {
    run bash "$BATS_TEST_DIRNAME/transaction-fixture.sh" "$WORK" backup
    [ "$status" -ne 0 ]
    [ "$(cat "$WORK/bin/Radarr")" = old-binary ]
    [ "$(jq -r .version "$WORK/state/apps/radarr.json")" = old ]
    grep -q '^stop radarr.service' "$WORK/calls"
    grep -q '^start radarr.service' "$WORK/calls"
}

@test "pre-launch promotion failure restores old binaries unit and installer state" {
    run bash "$BATS_TEST_DIRNAME/transaction-fixture.sh" "$WORK" promote
    [ "$status" -ne 0 ]
    [ "$(cat "$WORK/bin/Radarr")" = old-binary ]
    [ "$(cat "$WORK/units/radarr.service")" = old-unit ]
    [ "$(jq -r .version "$WORK/state/apps/radarr.json")" = old ]
    grep -q '^start radarr.service' "$WORK/calls"
}

@test "post-launch failure retains matching backup and stops failed app" {
    run bash "$BATS_TEST_DIRNAME/transaction-fixture.sh" "$WORK" start
    [ "$status" -ne 0 ]
    [ "$(cat "$WORK/bin/Radarr")" = new-binary ]
    [ "$(cat "$WORK/data/db")" = important-data ]
    [ "$(find "$WORK/backups" -name data.tar | wc -l)" -eq 1 ]
    [ "$(find "$WORK/backups" -name RECOVERY.txt | wc -l)" -eq 1 ]
    [ "$(tail -n 2 "$WORK/calls" | head -n 1)" = 'stop radarr.service' ]
}

@test "artifact version is read from headers without retaining signed redirect tokens" {
    printf 'HTTP/2 200\ncontent-disposition: attachment; filename=Radarr.master.6.3.0.10514.linux-core-x64.tar.gz\n' > "$WORK/headers"
    [ "$(artifact_version "$WORK/headers" abc)" = 6.3.0.10514 ]
}
