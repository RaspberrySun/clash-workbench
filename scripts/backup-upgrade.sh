#!/bin/bash
# Local read-only snapshot. No elevated privileges, service changes or downloads.
set -euo pipefail
umask 077
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
if [[ "$(uname -s)" != Darwin || "$EUID" == 0 || "$#" -gt 2 ]]; then
    echo 'Usage on macOS as your login user: bash scripts/backup-upgrade.sh ["/path/Old.app" ["profile path"]]' >&2
    exit 2
fi
if [[ "$#" -gt 0 && ( "$1" != /*.app || ! -f "$1/Contents/Info.plist" ) ]]; then
    echo 'Supply the absolute path to the installed app.' >&2
    exit 2
fi
if [[ "$#" -gt 1 && ( "$2" != /* || ! -e "$2" || -L "$2" ) ]]; then
    echo 'Supply an existing absolute profile path. Resolve symbolic links first.' >&2
    exit 2
fi

root="$HOME/Library/Application Support/Clash Workbench/Backups"
mkdir -p "$root"
dest=$(mktemp -d "$root/$(date +%Y%m%d-%H%M%S).XXXXXX")
echo "$dest"
trap 'echo "Incomplete backup. Keep the old client running." >&2' ERR
cd "$dest"
dest=$(pwd -P)
archive() {
    local src="$1" zip="$2"
    if [[ -d "$src" && ! -L "$src" ]]; then
        src=$(cd "$src" && pwd -P)
    fi
    if [[ "$dest/" == "$src/"* || "$src" == "/" || -L "$src" ]]; then
        echo "Choose only the app or its dedicated configuration, outside the backup." >&2
        return 1
    fi
    ditto -c -k --keepParent "$src" "$zip"
    unzip -tq "$zip" >/dev/null
}
preferences() {
    local domain="$1"
    if defaults read "$domain" >/dev/null 2>&1; then
        defaults export "$domain" "$domain.plist"
        plutil -lint "$domain.plist" >/dev/null
    fi
}

wb=io.github.raspberrysun.clashworkbench
if [[ "$#" -gt 0 ]]; then
    identifier=$(plutil -extract CFBundleIdentifier raw -o - "$1/Contents/Info.plist")
    [[ "$identifier" =~ ^[[:alnum:]][[:alnum:]._-]+$ ]]
    printf '%s\n' "$1" > original-app.txt
    archive "$1" original-app.zip
    if [[ "$identifier" != "$wb" ]]; then preferences "$identifier"; fi
fi
preferences "$wb"
preferences "$wb.profiles"
config="$HOME/.config/clashwb"
if [[ -d "$config" ]]; then archive "$config" workbench-config.zip; fi
if [[ "$#" -gt 1 && "$2" != "$config" ]]; then
    printf '%s\n' "$2" > original-profile.txt
    archive "$2" original-profile.zip
fi

scutil --proxy > proxy.txt
scutil --dns > dns.txt
netstat -rn > routes.txt
networksetup -listallnetworkservices > services.txt
i=0
while IFS= read -r service; do
    service=${service#\*}
    [[ -n "$service" ]] || continue
    i=$((i+1))
    {
        printf '%s\n' "$service"
        for op in webproxy securewebproxy socksfirewallproxy proxybypassdomains autoproxyurl proxyautodiscovery dnsservers searchdomains; do
            printf '\n[%s]\n' "$op"
            networksetup "-get$op" "$service"
        done
    } > "service-$i.txt"
done < <(tail -n +2 services.txt)
[[ "$i" -gt 0 ]]
shasum -a 256 ./* > .checksums
mv .checksums SHA256SUMS
shasum -a 256 -c SHA256SUMS >/dev/null
printf 'Backup verified. Do not share its contents.\n'
