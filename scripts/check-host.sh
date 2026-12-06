#!/usr/bin/env bash
# check-host.sh: checks one Org A or Org B server against standards/server-baseline.md. Read-only: it changes
# nothing and never prints a secret (it reads file modes, never file contents). Run it ON the server, as a person.
#
# Usage (from the folder you copied it to, or any folder with a full path):
#   bash check-host.sh [--versions versions.json | --newest-php 8.5] [--org orga|orgb]
#                      [--host NAME ...] [--secrets PATH ...] [--web-root PATH ...] [--warn-days 21]
#   --versions    a copy of the playbook's standards/versions.json (gives the PHP minimum and newest release)
#   --newest-php  the newest PHP release (MAJOR.MINOR), if you did not copy versions.json
#   --org         orga (Ubuntu 24.04, AppArmor) or orgb (Oracle Linux 9, SELinux); default: from the OS
#   --host        a public name whose TLS certificate expiry is checked (repeat for each name)
#   --secrets     a secrets file or folder whose files must be mode 600 or 640 (repeat)
#   --web-root    a web root that must not hold a .env file (repeat); nginx "root" lines are added automatically
#   --warn-days   warn when a certificate expires within this many days (default 21)
# An organization playbook adds its own checks in check-host-org.sh: put it next to this file (or leave it in the
# playbook's org/ folder). It sets ORG, ORG_NAME, ORG_OS_ID, ORG_OS_VERSION, ORG_OS_NAME and ORG_MAC (SELinux or
# AppArmor), and may define org_checks, which runs after the other checks.
# Some checks need root (nginx -t, AppArmor profile counts). Run with sudo for the full result; without it those
# checks say SKIP or WARN instead of guessing.
# Output: one line per check, PASS / WARN / FAIL / SKIP. Exit code 0 only when nothing FAILs.

set -u
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH

VERSIONS=''; NEWEST=''; MINIMUM='8.4'; MAXBEHIND=2; ORG=''; WARN_DAYS=21
HOSTS=(); SECRETS=(); WEBROOTS=()
FAILS=0; WARNS=0; PASSES=0; SKIPS=0

usage() { sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//'; exit 2; }
while [ $# -gt 0 ]; do
    case "$1" in
        --versions)   VERSIONS="${2:-}"; shift 2 ;;
        --newest-php) NEWEST="${2:-}"; shift 2 ;;
        --org)        ORG="${2:-}"; shift 2 ;;
        --host)       HOSTS+=("${2:-}"); shift 2 ;;
        --secrets)    SECRETS+=("${2:-}"); shift 2 ;;
        --web-root)   WEBROOTS+=("${2:-}"); shift 2 ;;
        --warn-days)  WARN_DAYS="${2:-21}"; shift 2 ;;
        -h|--help)    usage ;;
        *) echo "Unknown option: $1"; usage ;;
    esac
done

out() {  # status id message
    printf '%-4s  %-22s %s\n' "$1" "$2" "$3"
    case "$1" in FAIL) FAILS=$((FAILS+1)) ;; WARN) WARNS=$((WARNS+1)) ;; PASS) PASSES=$((PASSES+1)) ;; SKIP) SKIPS=$((SKIPS+1)) ;; esac
}
have() { command -v "$1" >/dev/null 2>&1; }
IS_ROOT=0; [ "$(id -u)" -eq 0 ] && IS_ROOT=1
IN_CONTAINER=0; { [ -f /.dockerenv ] || [ -f /run/.containerenv ] || grep -qaE '(docker|containerd|kubepods|lxc)' /proc/1/cgroup 2>/dev/null; } && IN_CONTAINER=1

# versions.json without jq: pull the few values we need.
json_value() {  # file key  -> first "key": "value" (string) or number
    grep -o "\"$2\"[[:space:]]*:[[:space:]]*\"\{0,1\}[0-9.]*" "$1" 2>/dev/null | head -1 | sed 's/.*:[[:space:]]*"\{0,1\}//'
}
# An organization playbook's own server rules (see the header).
HERE=$(cd "$(dirname "$0")" && pwd)
for f in "$HERE/check-host-org.sh" "$HERE/../org/check-host-org.sh"; do
    [ -r "$f" ] || continue
    # Load it only if this user or root owns it and nobody else can change it: the script often runs with sudo.
    owner=$(stat -c '%u' "$f" 2>/dev/null); perm=$(stat -c '%A' "$f" 2>/dev/null)
    others_write=0
    case "$perm" in ?????w????|????????w?) others_write=1 ;; esac
    if [ -z "$owner" ] || [ -z "$perm" ] || { [ "$owner" != "0" ] && [ "$owner" != "$(id -u)" ]; } || [ "$others_write" = 1 ]; then
        out FAIL org.hook "$f is not loaded: another user owns it or can change it (chown it to root, chmod 644)"
        break
    fi
    # shellcheck disable=SC1090
    . "$f"; break
done

if [ -n "$VERSIONS" ]; then
    if [ -r "$VERSIONS" ]; then
        v=$(json_value "$VERSIONS" newestRelease); [ -n "$NEWEST" ] || NEWEST="$v"
        v=$(json_value "$VERSIONS" minimum); [ -n "$v" ] && MINIMUM="$v"
        v=$(json_value "$VERSIONS" maxMinorsBehindNewest); [ -n "$v" ] && MAXBEHIND="$v"
        REVIEWED=$(grep -o '"reviewed"[[:space:]]*:[[:space:]]*"[^"]*"' "$VERSIONS" | head -1 | sed 's/.*"\([^"]*\)"$/\1/')
    else
        echo "Cannot read $VERSIONS"; exit 2
    fi
fi

echo "check-host: $(hostname 2>/dev/null || echo unknown) ($( [ $IS_ROOT -eq 1 ] && echo root || echo 'not root: some checks limited'))"
[ -n "${REVIEWED:-}" ] && echo "versions.json reviewed ${REVIEWED}"
[ $IN_CONTAINER -eq 1 ] && echo "Running inside a container: kernel and service checks are skipped."
echo

# ---------- OS ----------
OS_ID=''; OS_VER=''; OS_NAME='unknown'
if [ -r /etc/os-release ]; then
    # shellcheck disable=SC1091
    OS_ID=$(. /etc/os-release; echo "${ID:-}"); OS_VER=$(. /etc/os-release; echo "${VERSION_ID:-}"); OS_NAME=$(. /etc/os-release; echo "${PRETTY_NAME:-$ID}")
fi
if [ -n "${ORG_OS_ID:-}" ]; then
    # One organization (an organization playbook): its own baseline OS. A version of 9 matches 9.x.
    if [ "$OS_ID" = "$ORG_OS_ID" ] && { [ "$OS_VER" = "$ORG_OS_VERSION" ] || [ "${OS_VER%%.*}" = "$ORG_OS_VERSION" ]; }; then
        out PASS os.version "$OS_NAME (${ORG_NAME:-$ORG} baseline: $ORG_OS_NAME $ORG_OS_VERSION)"
    else
        out FAIL os.version "$OS_NAME: ${ORG_NAME:-$ORG} servers run $ORG_OS_NAME $ORG_OS_VERSION (a new major release needs a written decision)"
    fi
else
if [ -z "$ORG" ]; then
    case "$OS_ID" in ubuntu) ORG=orga ;; ol|rhel|almalinux|rocky) ORG=orgb ;; esac
fi
case "$ORG:$OS_ID" in
    orga:ubuntu) if [ "$OS_VER" = "24.04" ]; then out PASS os.version "$OS_NAME (Org A baseline: Ubuntu 24.04 LTS)"; else out FAIL os.version "$OS_NAME: Org A servers run Ubuntu 24.04 LTS (a new major release needs a written decision)"; fi ;;
    orgb:ol)        if [ "${OS_VER%%.*}" = "9" ]; then out PASS os.version "$OS_NAME (Org B baseline: Oracle Linux 9)"; else out FAIL os.version "$OS_NAME: Org B servers run Oracle Linux 9 (a new major release needs a written decision)"; fi ;;
    *)              out FAIL os.version "$OS_NAME is not a baseline OS for ${ORG:-either organization} (Org A: Ubuntu 24.04; Org B: Oracle Linux 9)" ;;
esac
fi

# ---------- SELinux / AppArmor ----------
if [ $IN_CONTAINER -eq 1 ]; then
    out SKIP mac.enforcing "Inside a container: SELinux/AppArmor belong to the host kernel"
elif [ "${ORG_MAC:-}" = "SELinux" ] || { [ "${ORG_MAC:-}" != "AppArmor" ] && { [ "$OS_ID" = "ol" ] || [ "$ORG" = "orgb" ]; }; }; then
    if have getenforce; then
        mode=$(getenforce 2>/dev/null)
        if [ "$mode" = "Enforcing" ]; then out PASS mac.enforcing "SELinux is enforcing"
        else out FAIL mac.enforcing "SELinux is ${mode:-unknown}: it must stay enforcing (fix the policy, never switch to permissive)"; fi
    else out FAIL mac.enforcing "getenforce not found: SELinux tools missing"; fi
else
    enabled=$(cat /sys/module/apparmor/parameters/enabled 2>/dev/null)
    if [ "$enabled" != "Y" ]; then
        out FAIL mac.enforcing "AppArmor is not enabled in the kernel"
    elif [ $IS_ROOT -eq 1 ] && have aa-status; then
        enforced=$(aa-status 2>/dev/null | sed -n 's/^\([0-9]\{1,\}\) profiles are in enforce mode.*/\1/p' | head -1)
        complain=$(aa-status 2>/dev/null | sed -n 's/^\([0-9]\{1,\}\) profiles are in complain mode.*/\1/p' | head -1)
        if [ "${enforced:-0}" -gt 0 ]; then
            if [ "${complain:-0}" -gt 0 ]; then out WARN mac.enforcing "AppArmor enabled, $enforced profiles enforcing, $complain in complain mode (check none are app services)"
            else out PASS mac.enforcing "AppArmor enabled, $enforced profiles enforcing"; fi
        else out FAIL mac.enforcing "AppArmor enabled but no profile is in enforce mode"; fi
    else
        out PASS mac.enforcing "AppArmor is enabled (run with sudo to count enforcing profiles)"
    fi
fi

# ---------- nginx ----------
if ! have nginx; then
    out SKIP nginx.test "nginx is not installed on this host"
else
    if [ $IS_ROOT -eq 1 ]; then res=$(nginx -t 2>&1); rc=$?
    elif sudo -n true 2>/dev/null; then res=$(sudo -n nginx -t 2>&1); rc=$?
    else res=''; rc=99; fi
    if [ $rc -eq 0 ]; then out PASS nginx.test "nginx -t: configuration test is successful"
    elif [ $rc -eq 99 ]; then out WARN nginx.test "nginx -t needs root: run this script with sudo"
    else out FAIL nginx.test "nginx -t failed: $(printf '%s' "$res" | grep -m1 -E 'emerg|error' | sed 's/^nginx: //' | cut -c1-160)"; fi
fi

# ---------- PHP ----------
php_rule() {  # MAJOR.MINOR -> sets RULE_STATUS and RULE_MSG
    local have_maj have_min min_maj min_min new_maj new_min
    have_maj=${1%%.*}; have_min=${1#*.}; min_maj=${MINIMUM%%.*}; min_min=${MINIMUM#*.}
    if [ $((have_maj*100+have_min)) -lt $((min_maj*100+min_min)) ]; then RULE_STATUS=FAIL; RULE_MSG="PHP $1 is below the $MINIMUM minimum"; return; fi
    if [ -z "$NEWEST" ]; then RULE_STATUS=WARN; RULE_MSG="PHP $1 meets the $MINIMUM minimum; pass --newest-php or --versions to check the two-versions rule"; return; fi
    new_maj=${NEWEST%%.*}; new_min=${NEWEST#*.}
    if [ $((have_maj*100+have_min)) -gt $((new_maj*100+new_min)) ]; then RULE_STATUS=WARN; RULE_MSG="PHP $1 is newer than the newest release given ($NEWEST): update versions.json"; return; fi
    if [ "$have_maj" != "$new_maj" ]; then RULE_STATUS=WARN; RULE_MSG="PHP $1 vs newest $NEWEST: different major versions, check the rule by hand"; return; fi
    if [ $((new_min-have_min)) -gt "$MAXBEHIND" ]; then RULE_STATUS=FAIL; RULE_MSG="PHP $1 is more than $MAXBEHIND minor versions behind the newest release ($NEWEST)"; return; fi
    RULE_STATUS=PASS; RULE_MSG="PHP $1 meets the rule ($MINIMUM or later, at most $MAXBEHIND behind $NEWEST)"
}
PHP_FOUND=0
if have php; then
    PHP_FOUND=1
    pv=$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;' 2>/dev/null)
    php_rule "$pv"; out "$RULE_STATUS" php.version "CLI: $RULE_MSG"
fi
# FPM builds installed side by side (Ubuntu: php8.4-fpm; Oracle Linux: php-fpm).
for fpm in /usr/sbin/php-fpm[0-9]* /usr/sbin/php-fpm; do
    [ -x "$fpm" ] || continue
    PHP_FOUND=1
    fv=$("$fpm" -v 2>/dev/null | head -1 | sed -n 's/^PHP \([0-9]\{1,\}\.[0-9]\{1,\}\).*/\1/p')
    [ -n "$fv" ] || continue
    php_rule "$fv"; out "$RULE_STATUS" php.fpm "$(basename "$fpm"): $RULE_MSG"
done
[ $PHP_FOUND -eq 0 ] && out SKIP php.version "PHP is not installed on this host"

if have php; then
    if php -m 2>/dev/null | grep -qi '^pdo_sqlsrv$'; then out PASS php.pdo_sqlsrv "pdo_sqlsrv is loaded (CLI)"
    else out FAIL php.pdo_sqlsrv "pdo_sqlsrv is not loaded: install it with Microsoft ODBC Driver 18"; fi
else
    out SKIP php.pdo_sqlsrv "PHP is not installed on this host"
fi

# ---------- TLS certificates ----------
if [ ${#HOSTS[@]} -eq 0 ]; then
    out SKIP tls.expiry "No --host given: pass each public name to check its certificate"
elif ! have openssl; then
    out SKIP tls.expiry "openssl is not installed"
else
    now=$(date +%s)
    for h in "${HOSTS[@]}"; do
        end=$(echo | timeout 10 openssl s_client -connect "$h:443" -servername "$h" 2>/dev/null | openssl x509 -noout -enddate 2>/dev/null | sed 's/^notAfter=//')
        if [ -z "$end" ]; then out FAIL tls.expiry "$h: no certificate received on port 443"; continue; fi
        endsec=$(date -d "$end" +%s 2>/dev/null || echo 0)
        days=$(( (endsec - now) / 86400 ))
        if [ "$days" -lt 0 ]; then out FAIL tls.expiry "$h: certificate expired $(( -days )) days ago"
        elif [ "$days" -lt "$WARN_DAYS" ]; then out WARN tls.expiry "$h: certificate expires in $days days"
        else out PASS tls.expiry "$h: certificate valid for $days more days"; fi
    done
fi

# ---------- secrets files ----------
if [ ${#SECRETS[@]} -eq 0 ]; then
    out SKIP secrets.modes "No --secrets given: pass each secrets file or folder (for example the app's /etc folder)"
else
    for s in "${SECRETS[@]}"; do
        if [ ! -e "$s" ]; then out FAIL secrets.modes "$s does not exist"; continue; fi
        found=0
        while IFS= read -r f; do
            found=1
            m=$(stat -c '%a' "$f" 2>/dev/null); o=$(stat -c '%U:%G' "$f" 2>/dev/null)
            case "$m" in
                600|640|400|440) out PASS secrets.modes "$f mode $m ($o)" ;;
                *[1-7]) out FAIL secrets.modes "$f mode $m ($o): readable by everyone; use 600 or 640" ;;
                *) out WARN secrets.modes "$f mode $m ($o): expected 600 or 640" ;;
            esac
        done < <(find "$s" -type f 2>/dev/null)
        [ $found -eq 0 ] && out WARN secrets.modes "$s holds no files (or they cannot be listed without sudo)"
    done
fi

# ---------- no .env inside a web root ----------
if [ -d /etc/nginx ]; then
    while IFS= read -r r; do WEBROOTS+=("$r"); done < <(grep -rhoE '^[[:space:]]*root[[:space:]]+[^;]+' /etc/nginx 2>/dev/null | awk '{print $2}' | tr -d '"'"'" | sort -u)
fi
for d in /var/www /usr/share/nginx/html; do [ -d "$d" ] && WEBROOTS+=("$d"); done
if [ ${#WEBROOTS[@]} -eq 0 ]; then
    out SKIP secrets.webroot "No web root found (no nginx root lines, no /var/www)"
else
    roots=$(printf '%s\n' "${WEBROOTS[@]}" | sort -u)
    hits=$(printf '%s\n' "$roots" | while IFS= read -r d; do [ -d "$d" ] && find "$d" \( -name '.env' -o -name '.env.*' \) ! -name '.env.example' -print 2>/dev/null; done | sort -u)
    if [ -n "$hits" ]; then out FAIL secrets.webroot ".env file inside a web root (move it outside every web root): $(echo "$hits" | head -3 | tr '\n' ' ')"
    else out PASS secrets.webroot "No .env files inside web roots ($(echo "$roots" | grep -c .) checked)"; fi
fi

# ---------- scheduled purge ----------
if have systemctl && [ -d /run/systemd/system ]; then
    t=$(systemctl list-timers --all --no-legend 2>/dev/null | grep -i purge | awk '{for(i=1;i<=NF;i++) if ($i ~ /\.timer$/) print $i}' | head -3 | tr '\n' ' ')
    c=$(grep -lisE '^[^#]*purge' /etc/cron.d/* /etc/crontab 2>/dev/null | head -3 | tr '\n' ' ')
    if [ -n "$t" ]; then out PASS purge.timer "Purge timer present: $t"
    elif [ -n "$c" ]; then out PASS purge.timer "Purge scheduled by cron: $c"
    else out FAIL purge.timer "No purge timer or cron job: every data type needs a scheduled purge"; fi
else
    c=$(grep -lisE '^[^#]*purge' /etc/cron.d/* /etc/crontab 2>/dev/null | head -3 | tr '\n' ' ')
    if [ -n "$c" ]; then out PASS purge.timer "Purge scheduled by cron: $c"
    else out SKIP purge.timer "systemd is not running here (container?): cannot list timers"; fi
fi

# ---------- Docker is for local development only ----------
if have docker || [ -S /var/run/docker.sock ] || have containerd; then
    out WARN docker.absent "Docker or containerd is installed: servers run native packages (Docker is for local development only)"
else
    out PASS docker.absent "No Docker on this host"
fi

# ---------- the organization's own checks ----------
if command -v org_checks >/dev/null 2>&1; then org_checks; fi

echo
if [ $FAILS -gt 0 ]; then res=FAIL; elif [ $WARNS -gt 0 ]; then res='PASS with warnings'; else res=PASS; fi
echo "Result: $res ($PASSES pass, $WARNS warn, $FAILS fail, $SKIPS skip)"
[ $FAILS -eq 0 ]
