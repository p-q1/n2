#!/bin/bash
# Модуль 2 (+ опциональный Reverse Proxy & Basic Auth на ISP) — ALT Linux
# Рекомендуемый запуск: source <(curl -sL clck.ru/3X9Hae)

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    echo "Launch error / Oshibka zapuska: use source <(curl -sL clck.ru/3X9Hae)"
    return 1 2>/dev/null || exit 1
fi

mod2_main() {
    set -u
    trap 'set +u' RETURN

    if [ "$EUID" -ne 0 ]; then
        echo "Root privileges required / Nuzhny prava root (su - / sudo -i)"
        return 1
    fi

    local LANG_STATE_FILE="/root/.twks_lang"
    local SCRIPT_LANG="en"

    check_and_setup_russian() {
        if [ -f "$LANG_STATE_FILE" ] && [ "$(cat "$LANG_STATE_FILE" 2>/dev/null)" = "ru" ]; then
            SCRIPT_LANG="ru"
            export LANG="ru_RU.UTF-8"
            export LC_ALL="ru_RU.UTF-8"
            return 0
        fi
        if locale -a 2>/dev/null | grep -qiE '^ru_RU\.(utf8|utf-8)$'; then
            SCRIPT_LANG="ru"
            export LANG="ru_RU.UTF-8"
            export LC_ALL="ru_RU.UTF-8"
            echo "ru" > "$LANG_STATE_FILE"
            return 0
        fi
        echo "Russian locale not found. Install Russian without reboot? [y/N]:"
        local ans=""
        read -r ans || true
        case "${ans,,}" in
            y|yes|д|да)
                apt-get update -y >/dev/null 2>&1 || true
                apt-get install -y glibc-locales console-scripts kbd fonts-bitmap-cyrillic >/dev/null 2>&1 || \
                apt-get install -y glibc-locales console-scripts kbd >/dev/null 2>&1 || true
                command -v localedef >/dev/null 2>&1 && localedef -c -i ru_RU -f UTF-8 ru_RU.UTF-8 >/dev/null 2>&1 || true
                mkdir -p /etc/sysconfig
                printf 'LANG=ru_RU.UTF-8\nLC_ALL=ru_RU.UTF-8\n' > /etc/locale.conf
                printf 'LANG=ru_RU.UTF-8\nSYSFONT=UniCyr_8x16\n' > /etc/sysconfig/i18n
                printf 'SYSFONT=UniCyr_8x16\nUNIMAP=koi2alt\n' > /etc/sysconfig/consolefont
                export LANG="ru_RU.UTF-8"
                export LC_ALL="ru_RU.UTF-8"
                command -v unicode_start >/dev/null 2>&1 && unicode_start >/dev/null 2>&1 || true
                local fnt=""
                for fnt in UniCyr_8x16 cyr-sun16 ter-v16n; do
                    setfont "$fnt" >/dev/null 2>&1 && break
                done
                SCRIPT_LANG="ru"
                echo "ru" > "$LANG_STATE_FILE"
                echo "Русский язык установлен без перезагрузки."
                ;;
            *)
                SCRIPT_LANG="en"
                echo "en" > "$LANG_STATE_FILE"
                echo "Using simple English mode."
                ;;
        esac
    }

    check_and_setup_russian

    local SCRIPT_SELF_PATH="${BASH_SOURCE[0]:-$0}"
    local SCRIPT_SELF_NAME=""
    [ -n "$SCRIPT_SELF_PATH" ] && SCRIPT_SELF_NAME="$(basename "$SCRIPT_SELF_PATH")"
    local INVOCATION_CMD=""
    INVOCATION_CMD="$(fc -ln -1 2>/dev/null | sed 's/^[[:space:]]*//' || true)"
    local ENV_FILE="/root/.mod2_profile.env"

    # Параметры по умолчанию (перезаписываются профилем, автодетектом и вводом)
    local DOMAIN="au-team.irpo" AD_REALM="AU-TEAM.IRPO" AD_DOMAIN="AU-TEAM" DC_SHORT="br-srv"
    local AD_ADMIN_USER="Administrator" AD_ADMIN_PASS="P@ssw0rd"
    local HQ_GROUP="hq" HQ_USER_PREFIX="hquser" HQ_USER_START="1" HQ_USER_COUNT="5" HQ_USER_PASS="P@ssw0rd"
    local PWD_MIN_LEN="8" PWD_LOCKOUT_THRESHOLD="5" PWD_LOCKOUT_DURATION="30" PWD_LOCKOUT_RESET="30"
    local SUDO_CMDS="cat,grep,id" SUDO_NOPASSWD="n"

    local ISP_NTP_IP="172.16.1.1" ISP_STRATUM="5" ISP_NTP_ALLOW="0/0"
    local PROXY_AUTH_ENABLED="y" PROXY_AUTH_USER="WEB" PROXY_AUTH_PASS="P@ssw0rd"

    local HQ_RTR_EXT_IF="ens19" HQ_RTR_EXT_IP="172.16.1.2" HQ_RTR_DNAT_WEB_PORT="8080"
    local BR_RTR_EXT_IF="ens19" BR_RTR_EXT_IP="172.16.2.2" BR_RTR_DNAT_DOCKER_PORT="8080"

    local HQ_SRV_IP="192.168.100.2" BR_SRV_IP="192.168.0.2"
    local HQ_CLI_IP="192.168.200.2" HQ_CLI_NET="192.168.200.0/28"

    local SSH_PORT_HQ_SRV="2027" SSH_PORT_BR_SRV="2027"
    local SSH_PORT_HQ_RTR="22" SSH_PORT_BR_RTR="22" SSH_PORT_HQ_CLI="22" SSH_PORT_ISP="22"
    local USER_HQ_SRV="sshuser" USER_BR_SRV="sshuser" USER_HQ_CLI="hq-cli"
    local USER_HQ_RTR="net_admin" USER_BR_RTR="net_admin" USER_ISP="net_admin"
    local ANSIBLE_DIR="/etc/ansible" ANSIBLE_KEY="/root/.ssh/ansible" ANSIBLE_SSH_PASS="P@ssw0rd"

    local RAID_DEV="/dev/md0" RAID_LEVEL="0" RAID_FS="ext4" RAID_MOUNT="/raid"
    local NFS_EXPORT_DIR="/raid/nfs" NFS_EXPORT_OPTS="rw,no_root_squash,sync,no_subtree_check,insecure"
    local CLI_NFS_MOUNT="/mnt/nfs"

    local DOCKER_PROJECT="testapp" DOCKER_DIR="/root/testapp" DOCKER_PORT="8080"
    local DOCKER_DB_NAME="testdb1" DOCKER_DB_USER="test1c"

    local WEB_DB_HOST="localhost" WEB_DB_NAME="webdb" WEB_DB_USER="web" WEB_DB_PASS="P@ssw0rd"
    local WEB_ROOT="/var/www/html" WEB_PORT="80"

    local BROWSER_PKG="yandex-browser" ISO_DEV="/dev/sr0" ISO_MOUNT="/mnt/iso"

    local ISO_FOUND_COMPOSE="" ISO_FOUND_INDEX="" ISO_FOUND_DUMP="" ISO_FOUND_LOGO=""
    local ISO_ALLOW_AUTOGEN_COMPOSE=0 APT_UPDATED=0 DETECTED_ROLE="" LOG_CTX="INIT"
    local -a MDB_CONN_ARGS=(-u root) HIST_LOG=()
    local -A LAST_STATUS=()

    local -a PROFILE_VARS=(
        DOMAIN AD_REALM AD_DOMAIN DC_SHORT AD_ADMIN_USER
        HQ_GROUP HQ_USER_PREFIX HQ_USER_START HQ_USER_COUNT
        PWD_MIN_LEN PWD_LOCKOUT_THRESHOLD PWD_LOCKOUT_DURATION PWD_LOCKOUT_RESET
        SUDO_CMDS SUDO_NOPASSWD ISP_NTP_IP ISP_STRATUM ISP_NTP_ALLOW
        PROXY_AUTH_ENABLED PROXY_AUTH_USER PROXY_AUTH_PASS
        HQ_RTR_EXT_IF HQ_RTR_EXT_IP HQ_RTR_DNAT_WEB_PORT
        BR_RTR_EXT_IF BR_RTR_EXT_IP BR_RTR_DNAT_DOCKER_PORT
        HQ_SRV_IP BR_SRV_IP HQ_CLI_IP HQ_CLI_NET
        SSH_PORT_HQ_SRV SSH_PORT_BR_SRV SSH_PORT_HQ_RTR SSH_PORT_BR_RTR SSH_PORT_HQ_CLI SSH_PORT_ISP
        USER_HQ_SRV USER_BR_SRV USER_HQ_CLI USER_HQ_RTR USER_BR_RTR USER_ISP
        ANSIBLE_DIR ANSIBLE_KEY RAID_DEV RAID_LEVEL RAID_FS RAID_MOUNT
        NFS_EXPORT_DIR NFS_EXPORT_OPTS CLI_NFS_MOUNT
        DOCKER_PROJECT DOCKER_DIR DOCKER_PORT DOCKER_DB_NAME DOCKER_DB_USER
        WEB_DB_HOST WEB_DB_NAME WEB_DB_USER WEB_DB_PASS WEB_ROOT WEB_PORT
        BROWSER_PKG ISO_DEV ISO_MOUNT
    )

    # --- Логирование и итоги ---
    set_ctx() { LOG_CTX="$1"; }
    log()  { printf '\n\033[1;32m[%s] [%s] %s\033[0m\n' "$(date '+%H:%M:%S')" "$LOG_CTX" "$*"; }
    info() { printf '\033[1;36m[%s] [%s] %s\033[0m\n' "$(date '+%H:%M:%S')" "$LOG_CTX" "$*"; }
    hint() { printf '\033[0;37m  -> Подсказка: %s\033[0m\n' "$*"; }
    warn() { printf '\033[1;33m[%s] [%s] [WARN] %s\033[0m\n' "$(date '+%H:%M:%S')" "$LOG_CTX" "$*"; }
    err()  { printf '\033[1;31m[%s] [%s] [ERR] %s\033[0m\n' "$(date '+%H:%M:%S')" "$LOG_CTX" "$*"; }

    print_summary() {
        local machine="$1"; shift
        local joined="" item idx=0
        for item in "$@"; do
            [ "$idx" -eq 0 ] && joined="$item" || joined="${joined}, ${item}"
            idx=$((idx + 1))
        done
        LAST_STATUS["$machine"]="$joined"
        printf '\n\033[1;37m=== [%s] ИТОГИ: %s ===\033[0m\n\n' "$machine" "$joined"
    }

    print_client_cheatsheet() {
        local idx_end=$((HQ_USER_START + HQ_USER_COUNT - 1))
        printf '\033[1;36m=== ПАМЯТКА ДЛЯ КЛИЕНТА (HQ-CLI): САЙТЫ И УЧЁТНЫЕ ЗАПИСИ ===\033[0m\n'
        echo "  [1. Сайты и ресурсы (IP + домены)]"
        echo "    * Сайт HQ-SRV (Apache + MariaDB):"
        echo "        - Домен (ISP + вход): http://web.${DOMAIN}  (Basic Auth: логин=${PROXY_AUTH_USER}, пароль=${PROXY_AUTH_PASS})"
        echo "        - Домен напрямую:     http://hq-srv.${DOMAIN}  |  http://hq-srv"
        echo "        - IP напрямую/DNAT:   http://${HQ_SRV_IP}:${WEB_PORT}  |  http://${HQ_RTR_EXT_IP}:${HQ_RTR_DNAT_WEB_PORT}"
        echo "    * Docker testapp (BR-SRV):"
        echo "        - Домен (ISP):        http://docker.${DOMAIN}  (без пароля по заданию)"
        echo "        - Домен напрямую:     http://br-srv.${DOMAIN}:${DOCKER_PORT}  |  http://br-srv:${DOCKER_PORT}"
        echo "        - IP напрямую/DNAT:   http://${BR_SRV_IP}:${DOCKER_PORT}  |  http://${BR_RTR_EXT_IP}:${BR_RTR_DNAT_DOCKER_PORT}"
        echo "    * NFS-шара (HQ-SRV):"
        echo "        - Сеть (проводник):   nfs://hq-srv.${DOMAIN}${NFS_EXPORT_DIR}  |  nfs://${HQ_SRV_IP}${NFS_EXPORT_DIR}"
        echo "        - Локальная папка:    ${CLI_NFS_MOUNT}"
        echo "    * Сервисы Модуля 3 (после настройки Модуля 3):"
        echo "        - CUPS: http://hq-srv.${DOMAIN}:631  |  CyberBackup: https://hq-srv.${DOMAIN}:9877 (irpoadmin / P@ssw0rd)"
        echo ""
        echo "  [2. Учётные записи на стенде]"
        echo "    * Web Basic Auth (ISP): логин=${PROXY_AUTH_USER}  |  пароль=${PROXY_AUTH_PASS} (только для web.${DOMAIN})"
        echo "    * Локальные HQ-CLI:     root  |  ${USER_HQ_CLI} (используется для Ansible)"
        echo "    * Доменные AD (${AD_REALM}, группа '${HQ_GROUP}'):"
        echo "        - Логины: ${HQ_USER_PREFIX}${HQ_USER_START} .. ${HQ_USER_PREFIX}${idx_end} (именно с цифрой, НЕ 'hquser'!)"
        echo "        - Sudo:   ${SUDO_CMDS} (NOPASSWD=${SUDO_NOPASSWD})"
        echo "        - Проверка из root: su - ${HQ_USER_PREFIX}${HQ_USER_START} (БЕЗ флага -i)"
        echo "    * Администратор AD:     ${AD_ADMIN_USER}@${AD_REALM}"
        echo "    * SSH узлов:"
        echo "        - HQ-SRV: ${USER_HQ_SRV}@${HQ_SRV_IP}:${SSH_PORT_HQ_SRV}  |  BR-SRV: ${USER_BR_SRV}@${BR_SRV_IP}:${SSH_PORT_BR_SRV}"
        echo "        - HQ-RTR: ${USER_HQ_RTR}@${HQ_RTR_EXT_IP}:${SSH_PORT_HQ_RTR}  |  BR-RTR: ${USER_BR_RTR}@${BR_RTR_EXT_IP}:${SSH_PORT_BR_RTR}"
        echo "    * Базы данных:"
        echo "        - HQ-SRV: БД=${WEB_DB_NAME}, логин=${WEB_DB_USER}  |  Docker: БД=${DOCKER_DB_NAME}, логин=${DOCKER_DB_USER}"
        echo ""
    }

    # --- История команд ---
    hist() { [ -n "${1:-}" ] && HIST_LOG+=("$1"); }

    flush_clean_history() {
        local hist_file="${HISTFILE:-$HOME/.bash_history}"
        mkdir -p "$(dirname "$hist_file")" 2>/dev/null || true
        touch "$hist_file" 2>/dev/null || true
        history -a 2>/dev/null || true
        local tmp1 tmp2; tmp1="$(mktemp)"; tmp2="$(mktemp)"
        grep -vE '^[[:space:]]*(source|\.)[[:space:]]+|^[[:space:]]*(bash|sh)[[:space:]]+|curl[[:space:]].*\|[[:space:]]*(bash|sh)|wget[[:space:]]|clck\.ru|githubusercontent|mod2\.sh|script1for|sh\.sh|t\.sh|k\.sh|f\.sh' "$hist_file" > "$tmp1" 2>/dev/null || true
        awk -v inv="$INVOCATION_CMD" -v sp="$SCRIPT_SELF_PATH" -v sn="$SCRIPT_SELF_NAME" '{
            if (inv != "" && $0 == inv) next
            if (sp != "" && index($0, sp) > 0) next
            if (sn != "" && sn != "bash" && sn != "-bash" && index($0, sn) > 0) next
            print $0
        }' "$tmp1" > "$tmp2" 2>/dev/null || command cp -f "$tmp1" "$tmp2"
        if [ "${#HIST_LOG[@]}" -gt 0 ]; then
            local cmd
            for cmd in "${HIST_LOG[@]}"; do
                grep -qxF "$cmd" "$tmp2" 2>/dev/null || echo "$cmd" >> "$tmp2"
            done
        fi
        command mv -f "$tmp2" "$hist_file"
        command rm -f "$tmp1" 2>/dev/null || true
        history -c 2>/dev/null || true
        history -r "$hist_file" 2>/dev/null || true
    }

    # --- Ввод и валидация ---
    ask() { local v=""; read -r -p "$1 [$2]: " v; echo "${v:-$2}"; }
    ask_secret() { local v=""; read -r -s -p "$1 [Enter = оставить текущее]: " v; echo "" >&2; echo "${v:-$2}"; }
    ask_yn() {
        local v=""
        while true; do
            read -r -p "$1 [$2]: " v; v="${v:-$2}"
            case "${v,,}" in
                y|yes|д|да) echo "y"; return 0 ;;
                n|no|н|нет) echo "n"; return 0 ;;
                *) echo "Введите 'д' (да) или 'н' (нет)." >&2 ;;
            esac
        done
    }

    validate_ip() {
        local ip="$1" o1 o2 o3 o4 o
        [[ "$ip" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || return 1
        IFS='.' read -r o1 o2 o3 o4 <<< "$ip"
        for o in "$o1" "$o2" "$o3" "$o4"; do
            [ "${#o}" -gt 1 ] && [[ "$o" == 0* ]] && return 1
            [ "$((10#$o))" -le 255 ] || return 1
        done
    }
    validate_cidr() {
        [[ "$1" == */* ]] || return 1
        local ip="${1%/*}" pref="${1#*/}"
        validate_ip "$ip" && [[ "$pref" =~ ^[0-9]+$ ]] && [ "$((10#$pref))" -ge 0 ] && [ "$((10#$pref))" -le 32 ]
    }
    validate_port() { [[ "$1" =~ ^[0-9]+$ ]] && [ "$((10#$1))" -ge 1 ] && [ "$((10#$1))" -le 65535 ]; }
    validate_domain() {
        [ "${#1}" -le 253 ] && [[ "$1" =~ ^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?(\.[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?)+$ ]]
    }

    ask_ip() { local v; while true; do v="$(ask "$1" "$2")"; validate_ip "$v" && { echo "$v"; return 0; }; err "Некорректный IPv4: '$v' (пример: 192.168.100.2)." >&2; done; }
    ask_cidr() { local v; while true; do v="$(ask "$1" "$2")"; validate_cidr "$v" && { echo "$v"; return 0; }; err "Некорректный CIDR: '$v' (пример: 192.168.200.0/28)." >&2; done; }
    ask_port() { local v; while true; do v="$(ask "$1" "$2")"; validate_port "$v" && { echo "$v"; return 0; }; err "Некорректный порт: '$v' (1-65535)." >&2; done; }
    ask_domain() { local v; while true; do v="$(ask "$1" "$2")"; validate_domain "$v" && { echo "$v"; return 0; }; err "Некорректный домен: '$v' (пример: au-team.irpo)." >&2; done; }
    ask_int_range() {
        local v
        while true; do
            v="$(ask "$1" "$2")"
            if [[ "$v" =~ ^[0-9]+$ ]] && [ "$((10#$v))" -ge "$3" ] && [ "$((10#$v))" -le "$4" ]; then echo "$((10#$v))"; return 0; fi
            err "Введите целое число от $3 до $4." >&2
        done
    }
    ask_raid_level() {
        local v
        while true; do
            v="$(ask "Уровень RAID (0 / 1 / 5 / 6 / 10)" "$1")"
            case "$v" in 0|1|5|6|10) echo "$v"; return 0 ;; *) err "Допустимы только: 0, 1, 5, 6, 10." >&2 ;; esac
        done
    }

    # --- Единая проверка установки браузера (включая yandex-browser-stable) ---
    is_browser_installed() {
        local pkg="${1:-$BROWSER_PKG}"
        rpm -q "$pkg" >/dev/null 2>&1 && return 0
        rpm -q --whatprovides "$pkg" >/dev/null 2>&1 && return 0
        rpm -q yandex-browser-stable >/dev/null 2>&1 && return 0
        [ -n "$(type -P "$pkg" 2>/dev/null || true)" ] && return 0
        [ -n "$(type -P yandex-browser-stable 2>/dev/null || true)" ] && return 0
        return 1
    }

    save_profile() {
        local v
        : > "$ENV_FILE"
        for v in "${PROFILE_VARS[@]}"; do
            printf '%s=%q\n' "$v" "${!v}" >> "$ENV_FILE"
        done
        chmod 600 "$ENV_FILE"
    }

    # --- Автодетект среды ---
    resolve_host_ip() {
        local res=""
        res="$(getent ahostsv4 "$1" 2>/dev/null | awk '{print $1; exit}')"
        [ -z "$res" ] && res="$(getent ahostsv4 "${1}.${DOMAIN}" 2>/dev/null | awk '{print $1; exit}')"
        [ -n "$res" ] && validate_ip "$res" && echo "$res" || echo "$2"
    }

    probe_ssh_port() {
        local ip="$1" pref="$2" p
        local -a order=("$pref")
        [ "$pref" != "22" ] && order+=("22")
        [ "$pref" != "2027" ] && order+=("2027")
        for p in "${order[@]}"; do
            if timeout 1 bash -c "exec 3<>/dev/tcp/${ip}/${p}" 2>/dev/null; then
                exec 3<&- 3>&- 2>/dev/null || true; echo "$p"; return 0
            fi
        done
        echo "$pref"
    }

    detect_local_ssh_port() {
        local cfg="/etc/openssh/sshd_config" p=""
        [ -f "$cfg" ] || cfg="/etc/ssh/sshd_config"
        [ -f "$cfg" ] && p="$(awk 'tolower($1)=="port"{print $2; exit}' "$cfg" 2>/dev/null || true)"
        echo "${p:-22}"
    }

    detect_local_cli_user() {
        if id hq-cli >/dev/null 2>&1; then echo "hq-cli"
        elif id user >/dev/null 2>&1; then echo "user"
        else
            local u; u="$(awk -F: '$3>=500 && $3<60000 && $7!~/nologin|false/{print $1; exit}' /etc/passwd 2>/dev/null || true)"
            echo "${u:-user}"
        fi
    }

    detect_iso_device() {
        local sr lbl best_sr="" best_size=0 sz
        for sr in /dev/sr*; do
            [ -b "$sr" ] || continue
            lbl="$(blkid -s LABEL -o value "$sr" 2>/dev/null || lsblk -no LABEL "$sr" 2>/dev/null | head -n 1 || true)"
            [[ "${lbl,,}" == *additional* ]] && { echo "$sr"; return 0; }
        done
        for sr in /dev/sr*; do
            [ -b "$sr" ] || continue
            sz="$(blockdev --getsize64 "$sr" 2>/dev/null || echo 0)"
            if [ "${sz:-0}" -gt 0 ] && { [ -z "$best_sr" ] || [ "$sz" -lt "$best_size" ]; }; then
                best_sr="$sr"; best_size="$sz"
            fi
        done
        echo "${best_sr:-$ISO_DEV}"
    }

    detect_environment() {
        # shellcheck disable=SC1090
        [ -f "$ENV_FILE" ] && source "$ENV_FILE" 2>/dev/null || true

        local cur_fqdn cur_short
        cur_fqdn="$(hostname -f 2>/dev/null || hostname)"
        cur_short="$(hostname -s 2>/dev/null || hostname)"
        if [[ "$cur_fqdn" == *.* ]] && validate_domain "${cur_fqdn#*.}"; then
            DOMAIN="${cur_fqdn#*.}"; AD_REALM="${DOMAIN^^}"; AD_DOMAIN="${AD_REALM%%.*}"
        fi
        case "${cur_short,,}" in
            *isp*) DETECTED_ROLE="ISP" ;; *hq-rtr*) DETECTED_ROLE="HQ-RTR" ;;
            *br-rtr*) DETECTED_ROLE="BR-RTR" ;; *hq-srv*) DETECTED_ROLE="HQ-SRV" ;;
            *br-srv*) DETECTED_ROLE="BR-SRV" ;; *hq-cli*) DETECTED_ROLE="HQ-CLI" ;;
            *) DETECTED_ROLE="" ;;
        esac

        local def_route def_gw def_if def_ip=""
        def_route="$(ip -4 route show default 2>/dev/null | head -n 1 || true)"
        def_gw="$(awk '{for(i=1;i<=NF;i++) if($i=="via") print $(i+1)}' <<< "$def_route")"
        def_if="$(awk '{for(i=1;i<=NF;i++) if($i=="dev") print $(i+1)}' <<< "$def_route")"
        [ -n "${def_if:-}" ] && def_ip="$(ip -o -4 addr show dev "$def_if" scope global 2>/dev/null | awk '{split($4,a,"/"); print a[1]; exit}')"

        case "$DETECTED_ROLE" in
            ISP)
                SSH_PORT_ISP="$(detect_local_ssh_port)"
                local ip20 ip21
                ip20="$(ip -o -4 addr show dev ens20 scope global 2>/dev/null | awk '{split($4,a,"/"); print a[1]; exit}' || true)"
                ip21="$(ip -o -4 addr show dev ens21 scope global 2>/dev/null | awk '{split($4,a,"/"); print a[1]; exit}' || true)"
                if [ -n "${ip20:-}" ] && validate_ip "$ip20"; then ISP_NTP_IP="$ip20"; HQ_RTR_EXT_IP="${ip20%.*}.$((${ip20##*.}+1))"; fi
                if [ -n "${ip21:-}" ] && validate_ip "$ip21"; then BR_RTR_EXT_IP="${ip21%.*}.$((${ip21##*.}+1))"; fi
                ;;
            HQ-RTR)
                [ -n "${def_if:-}" ] && HQ_RTR_EXT_IF="$def_if"
                [ -n "${def_ip:-}" ] && validate_ip "$def_ip" && HQ_RTR_EXT_IP="$def_ip"
                [ -n "${def_gw:-}" ] && validate_ip "$def_gw" && ISP_NTP_IP="$def_gw"
                ;;
            BR-RTR)
                [ -n "${def_if:-}" ] && BR_RTR_EXT_IF="$def_if"
                [ -n "${def_ip:-}" ] && validate_ip "$def_ip" && BR_RTR_EXT_IP="$def_ip"
                [ -n "${def_gw:-}" ] && validate_ip "$def_gw" && ISP_NTP_IP="$def_gw"
                ;;
            HQ-SRV) [ -n "${def_ip:-}" ] && validate_ip "$def_ip" && HQ_SRV_IP="$def_ip"; SSH_PORT_HQ_SRV="$(detect_local_ssh_port)" ;;
            BR-SRV) [ -n "${def_ip:-}" ] && validate_ip "$def_ip" && BR_SRV_IP="$def_ip"; SSH_PORT_BR_SRV="$(detect_local_ssh_port)" ;;
            HQ-CLI) [ -n "${def_ip:-}" ] && validate_ip "$def_ip" && HQ_CLI_IP="$def_ip"; SSH_PORT_HQ_CLI="$(detect_local_ssh_port)"; USER_HQ_CLI="$(detect_local_cli_user)" ;;
        esac

        if [ "$DETECTED_ROLE" != "ISP" ]; then
            HQ_SRV_IP="$(resolve_host_ip "hq-srv" "$HQ_SRV_IP")"
            BR_SRV_IP="$(resolve_host_ip "br-srv" "$BR_SRV_IP")"
            HQ_CLI_IP="$(resolve_host_ip "hq-cli" "$HQ_CLI_IP")"
            if [ "$DETECTED_ROLE" != "HQ-RTR" ] && [ "$DETECTED_ROLE" != "BR-RTR" ]; then
                local d_isp d_web
                d_isp="$(getent ahostsv4 "docker.${DOMAIN}" 2>/dev/null | awk '{print $1; exit}')"
                d_web="$(getent ahostsv4 "web.${DOMAIN}" 2>/dev/null | awk '{print $1; exit}')"
                [ -z "$d_isp" ] && d_isp="$d_web"
                [ -z "$d_isp" ] && d_isp="$(getent ahostsv4 "isp.${DOMAIN}" 2>/dev/null | awk '{print $1; exit}')"
                if [ -n "${d_isp:-}" ] && validate_ip "$d_isp"; then ISP_NTP_IP="$d_isp"; HQ_RTR_EXT_IP="${d_isp%.*}.$((${d_isp##*.}+1))"; fi
                if [ -n "${d_web:-}" ] && validate_ip "$d_web"; then BR_RTR_EXT_IP="${d_web%.*}.$((${d_web##*.}+1))"; fi
            fi
        fi
        if [ "$DETECTED_ROLE" = "HQ-SRV" ] && validate_ip "$HQ_CLI_IP"; then
            local pfx="${HQ_CLI_IP%.*}"
            [[ "$HQ_CLI_NET" != "${pfx}."* ]] && HQ_CLI_NET="${pfx}.0/28"
        fi
        ISO_DEV="$(detect_iso_device)"
    }

    # --- Базовые системные помощники ---
    apt_install() {
        if [ "$APT_UPDATED" -eq 0 ]; then
            info "Обновление списков пакетов (apt-get update)..."
            apt-get update -y || warn "apt-get update вернул предупреждение"
            hist "apt-get update"; APT_UPDATED=1
        fi
        hist "apt-get install -y $*"
        apt-get install -y "$@"
    }

    # Предварительная установка всех пакетов Модуля 2 согласно п.11 (после проверки русского языка)
    install_mod2_base_packages() {
        local -a pkgs=(sshpass chrony nginx openssl iptables mdadm nfs-server nfs-utils nfs-clients rpcbind apache2 apache2-mod_php8.3 php8.3-mysqlnd-mysqli mariadb-server task-samba-dc ansible docker-engine docker-compose-v2 task-auth-ad-sssd)
        if [ "${DETECTED_ROLE:-}" = "HQ-CLI" ]; then
            pkgs+=(yandex-browser)
        fi
        info "Проверка и установка пакетов Модуля 2..."
        if [ "$APT_UPDATED" -eq 0 ]; then
            apt-get update -y >/dev/null 2>&1 || true
            hist "apt-get update"
            APT_UPDATED=1
        fi
        if ! apt-get install -y "${pkgs[@]}" >/dev/null 2>&1; then
            local p
            for p in "${pkgs[@]}"; do
                apt-get install -y "$p" >/dev/null 2>&1 || true
            done
        fi
        hist "apt-get install -y ${pkgs[*]}"
    }

    fix_boot_hang() {
        if systemctl is-enabled systemd-networkd-wait-online.service >/dev/null 2>&1; then
            systemctl disable --now systemd-networkd-wait-online.service >/dev/null 2>&1 || true
            systemctl mask systemd-networkd-wait-online.service >/dev/null 2>&1 || true
            info "Замаскирован systemd-networkd-wait-online.service."
        fi
    }

    apply_etcnet_dns() {
        local ns1="$1" ns2="${2:-}" tif="${3:-}" content
        [ -z "$tif" ] && tif="$(ip -4 route show default 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="dev") print $(i+1); exit}')"
        if [ -n "$ns2" ] && [ "$ns2" != "$ns1" ]; then
            content="$(printf 'search %s\nnameserver %s\nnameserver %s\n' "$DOMAIN" "$ns1" "$ns2")"
        else
            content="$(printf 'search %s\nnameserver %s\n' "$DOMAIN" "$ns1")"
        fi
        if [ -n "${tif:-}" ] && [ -d "/etc/net/ifaces/${tif}" ]; then
            printf '%s\n' "$content" > "/etc/net/ifaces/${tif}/resolv.conf"
            hist "nano /etc/net/ifaces/${tif}/resolv.conf"
        fi
        chattr -i /etc/resolv.conf 2>/dev/null || true
        printf '%s\n' "$content" > /etc/resolv.conf
        hist "nano /etc/resolv.conf"
    }

    disable_krb5_popup() {
        local f
        for f in /etc/xdg/autostart/*krb5*.desktop /usr/share/autostart/*krb5*.desktop /home/*/.config/autostart/*krb5*.desktop; do
            [ -f "$f" ] && { grep -q '^Hidden=true' "$f" || echo "Hidden=true" >> "$f"; }
        done
        killall krb5-ticket-watcher krb5-auth-dialog 2>/dev/null || true
        if rpm -q krb5-ticket-watcher >/dev/null 2>&1; then
            apt-get remove -y krb5-ticket-watcher >/dev/null 2>&1 || true
            info "Удалён GUI-апплет krb5-ticket-watcher (окно 'Новый билет')."
        fi
    }

    # --- Проверка наличия PAM-модуля в системе ---
    has_pam_so() {
        local mod="$1"
        [ -f "/lib64/security/${mod}" ] || [ -f "/lib/security/${mod}" ] || [ -f "/usr/lib64/security/${mod}" ] || [ -f "/usr/lib/security/${mod}" ]
    }

    # --- Принудительная сборка чистого PAM-стека под Winbind ---
    switch_pam_to_winbind() {
        if ! has_pam_so "pam_winbind.so"; then
            info "Модуль pam_winbind.so не найден — устанавливаю через apt-get..."
            apt_install /lib64/security/pam_winbind.so >/dev/null 2>&1 || \
            apt_install samba-winbind-clients samba-winbind task-auth-ad-winbind >/dev/null 2>&1 || true
        fi
        if ! has_pam_so "pam_winbind.so"; then
            err "Критический сбой: файл pam_winbind.so отсутствует в /lib64/security!"
            return 1
        fi

        mkdir -p /etc/security
        cat > /etc/security/pam_winbind.conf <<'WBCONF'
[global]
debug = no
cached_login = yes
krb5_auth = no
mkhomedir = yes
WBCONF
        hist "nano /etc/security/pam_winbind.conf"

        [ -f /etc/pam.d/system-auth-winbind ] && [ ! -f /etc/pam.d/system-auth-winbind.orig ] && \
            command cp -f /etc/pam.d/system-auth-winbind /etc/pam.d/system-auth-winbind.orig
        [ -f /etc/pam.d/system-auth-use_first_pass-winbind ] && [ ! -f /etc/pam.d/system-auth-use_first_pass-winbind.orig ] && \
            command cp -f /etc/pam.d/system-auth-use_first_pass-winbind /etc/pam.d/system-auth-use_first_pass-winbind.orig

        local sess_lines=""
        has_pam_so "pam_limits.so"    && sess_lines+=$'session     required      pam_limits.so\n'
        has_pam_so "pam_mkhomedir.so" && sess_lines+=$'session     required      pam_mkhomedir.so skel=/etc/skel umask=0022\n'
        sess_lines+=$'session     optional      pam_winbind.so\n'
        has_pam_so "pam_systemd.so"   && sess_lines+=$'session     optional      pam_systemd.so\n'
        sess_lines+=$'session     required      pam_permit.so\n'

        local env_line=""
        has_pam_so "pam_env.so" && env_line=$'auth        required      pam_env.so\n'

        cat > /etc/pam.d/system-auth-winbind <<EOF
#%PAM-1.0
${env_line}auth        sufficient    pam_tcb.so shadow fork nullok
auth        sufficient    pam_winbind.so try_first_pass
auth        required      pam_deny.so

account     sufficient    pam_tcb.so shadow fork
account     sufficient    pam_winbind.so
account     required      pam_deny.so

password    sufficient    pam_winbind.so try_first_pass
password    sufficient    pam_tcb.so use_authtok shadow fork prefix=\$2y\$ count=8 write_to=tcb
password    required      pam_deny.so

${sess_lines}
EOF

        cat > /etc/pam.d/system-auth-use_first_pass-winbind <<EOF
#%PAM-1.0
${env_line}auth        sufficient    pam_tcb.so shadow fork nullok try_first_pass
auth        sufficient    pam_winbind.so try_first_pass
auth        required      pam_deny.so

account     sufficient    pam_tcb.so shadow fork
account     sufficient    pam_winbind.so
account     required      pam_deny.so

password    sufficient    pam_winbind.so try_first_pass
password    sufficient    pam_tcb.so use_authtok shadow fork prefix=\$2y\$ count=8 write_to=tcb
password    required      pam_deny.so

${sess_lines}
EOF

        ln -sf system-auth-winbind /etc/pam.d/system-auth
        ln -sf system-auth-use_first_pass-winbind /etc/pam.d/system-auth-use_first_pass
        local p_link p_tgt p_new
        for p_link in /etc/pam.d/system-auth*; do
            [ -L "$p_link" ] || continue
            p_tgt="$(readlink "$p_link" 2>/dev/null || true)"
            if [[ "$p_tgt" == *-sss* ]]; then
                p_new="${p_tgt//-sss/-winbind}"
                [ -f "/etc/pam.d/${p_new}" ] && ln -sf "$p_new" "$p_link"
            fi
        done

        command -v control >/dev/null 2>&1 && control pam_mkhomedir enabled >/dev/null 2>&1 || true
        hist "nano /etc/pam.d/system-auth-winbind && ln -sf system-auth-winbind /etc/pam.d/system-auth"
        return 0
    }

    # --- Гарантированный запуск доменной аутентификации (SSSD -> полный Winbind+PAM фолбэк) ---
    ensure_ad_daemon_ready() {
        local sample_user="${1:-${HQ_USER_PREFIX}${HQ_USER_START}}"
        local prev_ctx="$LOG_CTX"
        set_ctx "${prev_ctx}:AD-AUTH"

        if (systemctl is-active --quiet sssd 2>/dev/null || systemctl is-active --quiet winbind 2>/dev/null) \
            && id "$sample_user" >/dev/null 2>&1 \
            && [ "$(su - "$sample_user" -c 'whoami' 2>/dev/null || true)" = "$sample_user" ]; then
            log "Доменная аутентификация (NSS + PAM) уже работает для '${sample_user}'."
            set_ctx "$prev_ctx"; return 0
        fi

        if [ ! -s /etc/krb5.keytab ] && net ads testjoin >/dev/null 2>&1; then
            warn "/etc/krb5.keytab отсутствует или пуст — создаю..."
            net ads keytab create -U "${AD_ADMIN_USER}%${AD_ADMIN_PASS}" >/dev/null 2>&1 || true
            hist "net ads keytab create -U ${AD_ADMIN_USER}"
        fi
        if [ ! -s /etc/krb5.conf ] || ! grep -q "$AD_REALM" /etc/krb5.conf 2>/dev/null; then
            cat > /etc/krb5.conf <<EOF
[libdefaults]
    default_realm = ${AD_REALM}
    dns_lookup_realm = false
    dns_lookup_kdc = true
    ticket_lifetime = 24h
    renew_lifetime = 7d
    forwardable = true

[realms]
    ${AD_REALM} = {
        kdc = ${DC_SHORT}.${DOMAIN}
        admin_server = ${DC_SHORT}.${DOMAIN}
    }

[domain_realm]
    .${DOMAIN} = ${AD_REALM}
    ${DOMAIN} = ${AD_REALM}
EOF
            hist "nano /etc/krb5.conf"
        fi

        apt-get install -y sssd sssd-ad sssd-krb5 sssd-tools >/dev/null 2>&1 || true
        command rm -f /etc/systemd/system/sssd.service.d/ldb.conf 2>/dev/null || true
        local ldb_mod="" ldb_dir=""
        ldb_mod="$(find /usr/lib64/ldb /usr/lib/ldb /usr/lib64/sssd /usr/lib/sssd -maxdepth 4 -name 'memberof.so' 2>/dev/null | head -n 1 || true)"
        if [ -n "$ldb_mod" ]; then
            ldb_dir="$(dirname "$ldb_mod")"
            mkdir -p /etc/systemd/system/sssd.service.d
            printf '[Service]\nEnvironment=LDB_MODULES_PATH=%s\n' "$ldb_dir" > /etc/systemd/system/sssd.service.d/ldb.conf
        fi
        systemctl daemon-reload 2>/dev/null || true

        systemctl disable --now winbind >/dev/null 2>&1 || true
        local sock
        for sock in sssd-nss.socket sssd-pam.socket sssd-pam-priv.socket sssd-pac.socket sssd-autofs.socket sssd-sudo.socket sssd-ssh.socket sssd-ifp.socket; do
            systemctl stop "$sock" 2>/dev/null || true
            systemctl disable "$sock" 2>/dev/null || true
        done
        systemctl stop sssd 2>/dev/null || true

        mkdir -p /etc/sssd /etc/sssd/conf.d /var/lib/sss/db /var/lib/sss/pipes /var/log/sssd
        command rm -f /etc/sssd/conf.d/* 2>/dev/null || true
        command rm -rf /var/lib/sss/db/* 2>/dev/null || true

        local cli_fqdn
        cli_fqdn="$(hostname -f 2>/dev/null || echo "hq-cli.${DOMAIN}")"
        cat > /etc/sssd/sssd.conf <<EOF
[sssd]
domains = ${DOMAIN}
config_file_version = 2
services = nss, pam

[domain/${DOMAIN}]
ad_domain = ${DOMAIN}
krb5_realm = ${AD_REALM}
ad_server = ${DC_SHORT}.${DOMAIN}
ad_hostname = ${cli_fqdn}
id_provider = ad
auth_provider = ad
access_provider = ad
chpass_provider = ad
krb5_validate = false
ad_gpo_access_control = permissive
dyndns_update = false
ldap_id_mapping = True
use_fully_qualified_names = False
fallback_homedir = /home/%u
default_shell = /bin/bash
cache_credentials = True
EOF
        chmod 600 /etc/sssd/sssd.conf
        chown root:root /etc/sssd/sssd.conf 2>/dev/null || true
        id _sssd >/dev/null 2>&1 && chown -R _sssd:_sssd /var/lib/sss /var/log/sssd 2>/dev/null || true

        if [ -f /etc/nsswitch.conf ]; then
            sed -i -E '/^(passwd|group|shadow):/s/[[:space:]]+winbind//g' /etc/nsswitch.conf
            sed -i -E '/^(passwd|group|shadow):/{/sss/!s/$/ sss/}' /etc/nsswitch.conf
        fi
        [ -f /etc/pam.d/system-auth-sss ] && ln -sf system-auth-sss /etc/pam.d/system-auth
        [ -f /etc/pam.d/system-auth-use_first_pass-sss ] && ln -sf system-auth-use_first_pass-sss /etc/pam.d/system-auth-use_first_pass

        systemctl enable --now sssd >/dev/null 2>&1 || true
        systemctl restart sssd >/dev/null 2>&1 || true

        local w=0
        while [ "$w" -lt 6 ]; do
            if systemctl is-active --quiet sssd 2>/dev/null \
                && id "$sample_user" >/dev/null 2>&1 \
                && [ "$(su - "$sample_user" -c 'whoami' 2>/dev/null || true)" = "$sample_user" ]; then
                log "SSSD активен: id и вход 'su - ${sample_user}' работают!"
                hist "systemctl enable --now sssd"
                set_ctx "$prev_ctx"; return 0
            fi
            sleep 1; w=$((w + 1))
        done

        warn "SSSD не запустился — переключаю NSS и PAM на чистый Samba Winbind (RID)..."
        systemctl disable --now sssd >/dev/null 2>&1 || true
        apt-get install -y samba-winbind samba-winbind-clients >/dev/null 2>&1 || true

        mkdir -p /etc/samba
        cat > /etc/samba/smb.conf <<EOF
[global]
   workgroup = ${AD_DOMAIN}
   realm = ${AD_REALM}
   security = ads
   kerberos method = secrets and keytab
   winbind use default domain = yes
   winbind enum users = yes
   winbind enum groups = yes
   winbind refresh tickets = yes
   winbind offline logon = yes
   template shell = /bin/bash
   template homedir = /home/%U
   idmap config * : backend = tdb
   idmap config * : range = 3000-7999
   idmap config ${AD_DOMAIN} : backend = rid
   idmap config ${AD_DOMAIN} : range = 10000-999999
EOF
        hist "nano /etc/samba/smb.conf"

        if [ -f /etc/nsswitch.conf ]; then
            sed -i -E '/^(passwd|group|shadow):/s/[[:space:]]+sss//g' /etc/nsswitch.conf
            sed -i -E '/^(passwd|group|shadow):/{/winbind/!s/$/ winbind/}' /etc/nsswitch.conf
            hist "nano /etc/nsswitch.conf"
        fi

        switch_pam_to_winbind || { set_ctx "$prev_ctx"; return 1; }

        systemctl enable --now winbind >/dev/null 2>&1 || true
        systemctl restart winbind >/dev/null 2>&1 || true
        hist "systemctl enable --now winbind && systemctl restart winbind"

        w=0
        while [ "$w" -lt 10 ]; do
            if systemctl is-active --quiet winbind 2>/dev/null \
                && id "$sample_user" >/dev/null 2>&1 \
                && [ "$(su - "$sample_user" -c 'whoami' 2>/dev/null || true)" = "$sample_user" ]; then
                log "Winbind + чистый PAM работают! Вход 'su - ${sample_user}' и графический логин готовы:"
                id "$sample_user"
                set_ctx "$prev_ctx"; return 0
            fi
            sleep 1; w=$((w + 1))
        done

        err "Проверка входа 'su - ${sample_user}' не прошла. Диагностика:"
        id "$sample_user" 2>&1 || true
        su - "$sample_user" -c 'whoami' 2>&1 || true
        wbinfo -t 2>&1 || true
        journalctl -n 12 --no-pager 2>/dev/null | grep -iE 'pam|winbind|su' || true
        set_ctx "$prev_ctx"
        return 1
    }

    # --- Точная проверка SSH (п.3: Port, AllowUsers, id, пароль P@ssw0rd, права, служба) ---
    check_ssh_configured() {
        local ssh_user="$1" ssh_port="$2" ssh_pass="${3:-$ANSIBLE_SSH_PASS}" role="${4:-NODE}"
        local cfg="/etc/openssh/sshd_config"
        [ -f "$cfg" ] || cfg="/etc/ssh/sshd_config"
        [ -f "$cfg" ] || return 1

        grep -Eq "^[[:space:]]*Port[[:space:]]+${ssh_port}\b" "$cfg" || return 1
        if grep -Eq '^[[:space:]]*AllowUsers[[:space:]]+' "$cfg"; then
            grep -Eq "^[[:space:]]*AllowUsers[[:space:]].*\b${ssh_user}\b" "$cfg" || return 1
        fi
        id "$ssh_user" >/dev/null 2>&1 || return 1

        if [ "$role" != "HQ-CLI" ]; then
            if ! id -nG "$ssh_user" 2>/dev/null | grep -qw wheel && \
               [ ! -f "/etc/sudoers.d/${ssh_user}" ] && \
               [ ! -f "/etc/sudoers.d/90-${ssh_user}-nopasswd" ]; then
                return 1
            fi
        fi

        if command -v python3 >/dev/null 2>&1; then
            python3 - "$ssh_user" "$ssh_pass" <<'PYEOF' || return 1
import crypt, os, sys
u, pw = sys.argv[1], sys.argv[2]
for p in (f"/etc/tcb/{u}/shadow", "/etc/shadow"):
    if os.path.isfile(p):
        try:
            with open(p, "r", encoding="utf-8", errors="replace") as f:
                for line in f:
                    if line.startswith(u + ":"):
                        h = line.split(":")[1]
                        if h and h not in ("*", "!", "!!") and crypt.crypt(pw, h) == h:
                            sys.exit(0)
        except Exception:
            pass
sys.exit(1)
PYEOF
        fi

        (systemctl is-active --quiet sshd 2>/dev/null || systemctl is-active --quiet ssh 2>/dev/null) || return 1
        ss -tln 2>/dev/null | grep -Eq "[:.]${ssh_port}[[:space:]]" || return 1
        return 0
    }

    # --- ШАГ 1 НА КАЖДОЙ МАШИНЕ: SSH-доступ для Ansible ---
    ensure_local_ssh_access() {
        local role="${1:-${DETECTED_ROLE:-NODE}}" prev_ctx="$LOG_CTX"
        set_ctx "${role}:SSH"

        local def_user="net_admin" def_port="22" def_uid=""
        case "$role" in
            HQ-SRV) def_user="$USER_HQ_SRV"; def_port="$SSH_PORT_HQ_SRV"; def_uid="2027" ;;
            BR-SRV) def_user="$USER_BR_SRV"; def_port="$SSH_PORT_BR_SRV"; def_uid="2027" ;;
            HQ-RTR) def_user="$USER_HQ_RTR"; def_port="22" ;;
            BR-RTR) def_user="$USER_BR_RTR"; def_port="22" ;;
            HQ-CLI) def_user="$(detect_local_cli_user)"; def_port="$SSH_PORT_HQ_CLI" ;;
            ISP)    def_user="$USER_ISP";    def_port="$SSH_PORT_ISP" ;;
        esac

        if check_ssh_configured "$def_user" "$def_port" "$ANSIBLE_SSH_PASS" "$role"; then
            log "[SKIP] SSH на ${role} уже полностью настроен (Port=${def_port}, user=${def_user}, пароль=${ANSIBLE_SSH_PASS}, права и служба OK)."
            set_ctx "$prev_ctx"
            return 0
        fi

        local cur_port; cur_port="$(detect_local_ssh_port)"
        if { [ "$role" = "HQ-RTR" ] || [ "$role" = "BR-RTR" ]; } && [ "$cur_port" = "2027" ]; then
            warn "Сейчас sshd на роутере $role слушает порт 2027 — конфликт с DNAT 2027! Рекомендуется порт 22."
        fi
        [ "$(ask_yn "Проверить/настроить SSH-пользователя для Ansible на $role? (д/н)" "д")" != "y" ] && { set_ctx "$prev_ctx"; return 2; }

        local ssh_user ssh_port ssh_pass
        ssh_user=$(ask "Логин SSH-пользователя на $role" "$def_user")
        ssh_port=$(ask_port "Порт SSH на $role" "$def_port")
        if { [ "$role" = "HQ-RTR" ] || [ "$role" = "BR-RTR" ]; } && [ "$ssh_port" = "2027" ]; then
            warn "Порт 2027 на роутере конфликтует с DNAT на сервер!"
            [ "$(ask_yn "Поменять порт SSH роутера на безопасный 22? (д/н)" "д")" = "y" ] && ssh_port="22"
        fi

        case "$role" in
            HQ-SRV) USER_HQ_SRV="$ssh_user"; SSH_PORT_HQ_SRV="$ssh_port" ;;
            BR-SRV) USER_BR_SRV="$ssh_user"; SSH_PORT_BR_SRV="$ssh_port" ;;
            HQ-RTR) USER_HQ_RTR="$ssh_user"; SSH_PORT_HQ_RTR="$ssh_port" ;;
            BR-RTR) USER_BR_RTR="$ssh_user"; SSH_PORT_BR_RTR="$ssh_port" ;;
            HQ-CLI) USER_HQ_CLI="$ssh_user"; SSH_PORT_HQ_CLI="$ssh_port" ;;
            ISP)    USER_ISP="$ssh_user";    SSH_PORT_ISP="$ssh_port" ;;
        esac

        if ! command -v sshd >/dev/null 2>&1 || ! command -v python3 >/dev/null 2>&1; then
            apt_install openssh-server python3 || { err "Не удалось установить openssh-server/python3"; set_ctx "$prev_ctx"; return 1; }
        fi

        local need_pass="n"
        if ! id "$ssh_user" >/dev/null 2>&1; then
            if [ -n "$def_uid" ] && ! getent passwd "$def_uid" >/dev/null 2>&1; then
                useradd -u "$def_uid" -m -s /bin/bash "$ssh_user"; hist "useradd -u $def_uid -m -s /bin/bash $ssh_user"
            else
                useradd -m -s /bin/bash "$ssh_user"; hist "useradd -m -s /bin/bash $ssh_user"
            fi
            need_pass="y"
        else
            usermod -U "$ssh_user" 2>/dev/null || true
            case "$(getent passwd "$ssh_user" | cut -d: -f7)" in */nologin|*/false|"") usermod -s /bin/bash "$ssh_user" 2>/dev/null || true ;; esac
            need_pass=$(ask_yn "Задать/обновить пароль для '$ssh_user' (чтобы точно совпал с Ansible)? (д/н)" "н")
        fi

        if [ "$need_pass" = "y" ]; then
            ssh_pass=$(ask_secret "Пароль для SSH-пользователя '$ssh_user'" "$ANSIBLE_SSH_PASS")
            echo "${ssh_user}:${ssh_pass}" | chpasswd; ANSIBLE_SSH_PASS="$ssh_pass"; hist "passwd $ssh_user"
        fi

        local u_home; u_home="$(getent passwd "$ssh_user" | cut -d: -f6)"; [ -z "$u_home" ] && u_home="/home/${ssh_user}"
        mkdir -p "${u_home}/.ssh" && chmod 700 "${u_home}/.ssh"
        touch "${u_home}/.ssh/authorized_keys" && chmod 600 "${u_home}/.ssh/authorized_keys"
        chown -R "${ssh_user}:${ssh_user}" "${u_home}/.ssh" 2>/dev/null || true

        if [ "$role" != "HQ-CLI" ]; then
            getent group wheel >/dev/null 2>&1 && usermod -aG wheel "$ssh_user" 2>/dev/null || true
            if [ ! -f "/etc/sudoers.d/${ssh_user}" ] && [ ! -f "/etc/sudoers.d/90-${ssh_user}-nopasswd" ]; then
                printf '%s ALL=(ALL) NOPASSWD: ALL\n' "$ssh_user" > "/etc/sudoers.d/90-${ssh_user}-nopasswd"
                chmod 0440 "/etc/sudoers.d/90-${ssh_user}-nopasswd"
            fi
        fi

        local sshd_cfg="/etc/openssh/sshd_config"; [ -f "$sshd_cfg" ] || sshd_cfg="/etc/ssh/sshd_config"
        if [ -f "$sshd_cfg" ]; then
            grep -Eq '^[[:space:]]*#?[[:space:]]*Port[[:space:]]+' "$sshd_cfg" \
                && sed -i -E "s/^[[:space:]]*#?[[:space:]]*Port[[:space:]].*/Port ${ssh_port}/" "$sshd_cfg" \
                || echo "Port ${ssh_port}" >> "$sshd_cfg"
            grep -Eq '^[[:space:]]*#?[[:space:]]*PubkeyAuthentication[[:space:]]+' "$sshd_cfg" \
                && sed -i -E 's/^[[:space:]]*#?[[:space:]]*PubkeyAuthentication[[:space:]].*/PubkeyAuthentication yes/' "$sshd_cfg" \
                || echo "PubkeyAuthentication yes" >> "$sshd_cfg"
            grep -Eq '^[[:space:]]*#?[[:space:]]*PasswordAuthentication[[:space:]]+' "$sshd_cfg" \
                && sed -i -E 's/^[[:space:]]*#?[[:space:]]*PasswordAuthentication[[:space:]].*/PasswordAuthentication yes/' "$sshd_cfg" \
                || echo "PasswordAuthentication yes" >> "$sshd_cfg"
            if grep -Eq '^[[:space:]]*AllowUsers[[:space:]]+' "$sshd_cfg" && ! grep -Eq "^[[:space:]]*AllowUsers[[:space:]].*\b${ssh_user}\b" "$sshd_cfg"; then
                sed -i -E "s/^([[:space:]]*AllowUsers[[:space:]]+.*)/\1 ${ssh_user}/" "$sshd_cfg"
            fi
            hist "nano $sshd_cfg"
        fi

        if sshd -t 2>/tmp/sshd_check_err; then
            systemctl enable --now sshd 2>/dev/null || systemctl enable --now ssh 2>/dev/null || true
            systemctl restart sshd 2>/dev/null || systemctl restart ssh 2>/dev/null || true
            hist "systemctl enable --now sshd && systemctl restart sshd"
        else
            err "Ошибка sshd_config: $(cat /tmp/sshd_check_err)"; set_ctx "$prev_ctx"; return 1
        fi

        sleep 1
        if (systemctl is-active --quiet sshd 2>/dev/null || systemctl is-active --quiet ssh 2>/dev/null) \
            && ss -tln 2>/dev/null | grep -Eq "[:.]${ssh_port}[[:space:]]"; then
            log "SSH готов: '${ssh_user}', порт ${ssh_port} слушается."; set_ctx "$prev_ctx"; return 0
        fi
        err "Служба sshd не слушает порт ${ssh_port}!"; set_ctx "$prev_ctx"; return 1
    }

    # --- Безопасный поиск свободных дисков ---
    detect_free_disks() {
        local excluded=" " mnt src base_disk md_dev slave disk
        for mnt in / /boot /boot/efi; do
            src="$(findmnt -no SOURCE "$mnt" 2>/dev/null || true)"; [ -n "$src" ] || continue
            while read -r base_disk; do [ -n "$base_disk" ] && excluded+="${base_disk} "; done < <(lsblk -s -no NAME,TYPE "$src" 2>/dev/null | awk '$2=="disk"{print $1}')
        done
        if command -v mdadm >/dev/null 2>&1; then
            while read -r md_dev; do
                [ -n "$md_dev" ] || continue
                while read -r base_disk; do [ -n "$base_disk" ] && excluded+="${base_disk} "; done < <(lsblk -s -no NAME,TYPE "$md_dev" 2>/dev/null | awk '$2=="disk"{print $1}')
            done < <(mdadm --detail --scan 2>/dev/null | awk '/^ARRAY/{print $2}')
        fi
        for slave in /sys/block/md*/slaves/*; do
            [ -e "$slave" ] || continue
            while read -r base_disk; do [ -n "$base_disk" ] && excluded+="${base_disk} "; done < <(lsblk -s -no NAME,TYPE "/dev/$(basename "$slave")" 2>/dev/null | awk '$2=="disk"{print $1}')
        done
        while read -r disk; do
            [ -n "$disk" ] || continue
            [[ "$excluded" == *" ${disk} "* ]] && continue
            grep -q "/dev/${disk}" /proc/swaps 2>/dev/null && continue
            local busy=0 lt lf lm
            while read -r _ lt lf lm; do
                case "$lt" in crypt|lvm|raid*|linear|multipath) busy=1; break ;; esac
                case "$lf" in swap|crypto_LUKS|LVM2_member|linux_raid_member) busy=1; break ;; esac
                [ -n "${lm:-}" ] && { busy=1; break; }
            done < <(lsblk -nr -o NAME,TYPE,FSTYPE,MOUNTPOINTS "/dev/${disk}" 2>/dev/null)
            [ "$busy" -eq 0 ] && echo "/dev/${disk}"
        done < <(lsblk -dn -o NAME,TYPE 2>/dev/null | awk '$2=="disk"{print $1}')
    }

    # --- Монтирование и Preflight ISO ---
    mount_iso_source() {
        local src="$1"
        mkdir -p "$ISO_MOUNT"
        mountpoint -q "$ISO_MOUNT" && umount "$ISO_MOUNT" 2>/dev/null || true
        if [ -b "$src" ]; then mount -o ro "$src" "$ISO_MOUNT" || return 1; hist "mkdir -p $ISO_MOUNT && mount -o ro $src $ISO_MOUNT"
        elif [ -f "$src" ]; then mount -o loop,ro "$src" "$ISO_MOUNT" || return 1; hist "mkdir -p $ISO_MOUNT && mount -o loop,ro $src $ISO_MOUNT"
        elif [ -d "$src" ]; then mount --bind "$src" "$ISO_MOUNT" || return 1
        else return 1; fi
        mountpoint -q "$ISO_MOUNT"
    }

    find_compose_in_iso() {
        local f cand
        f="$(find "$ISO_MOUNT" -maxdepth 6 -type f \( -iname 'compose.y*' -o -iname 'docker-compose.y*' -o -iname 'compos*.y*' -o -iname 'docker~*.y*' \) 2>/dev/null | head -n 1 || true)"
        [ -n "$f" ] && { echo "$f"; return 0; }
        while read -r cand; do
            [ -f "$cand" ] && grep -Eq '^[[:space:]]*services[[:space:]]*:' "$cand" 2>/dev/null && { echo "$cand"; return 0; }
        done < <(find "$ISO_MOUNT" -maxdepth 6 -type f \( -iname '*.yml' -o -iname '*.yaml' -o -iname '*.yam' \) 2>/dev/null)
        return 1
    }

    preflight_iso_check() {
        local mode="${1:-all}" prev_ctx="$LOG_CTX"
        set_ctx "${prev_ctx}:ISO"
        ISO_FOUND_COMPOSE=""; ISO_FOUND_INDEX=""; ISO_FOUND_DUMP=""; ISO_FOUND_LOGO=""; ISO_ALLOW_AUTOGEN_COMPOSE=0

        while true; do
            if ! mountpoint -q "$ISO_MOUNT"; then
                info "Доступные приводы:"
                lsblk -o NAME,SIZE,TYPE,LABEL,MOUNTPOINTS 2>/dev/null || lsblk
                ISO_DEV=$(ask "Устройство (/dev/sr*), файл .iso или папка Additional" "$ISO_DEV")
                if ! mount_iso_source "$ISO_DEV"; then
                    err "Не удалось смонтировать '$ISO_DEV' в $ISO_MOUNT"
                    [ "$(ask_yn "Указать другой путь и повторить? (д/н)" "д")" = "y" ] && continue
                    set_ctx "$prev_ctx"; return 1
                fi
            fi

            local has_web=0 has_dock=0 tar_cnt=0 critical_fail=0
            [ -n "$(find "$ISO_MOUNT" -maxdepth 3 -type d -iname 'web*' 2>/dev/null | head -n 1)" ] && has_web=1
            [ -n "$(find "$ISO_MOUNT" -maxdepth 3 -type d -iname 'dock*' 2>/dev/null | head -n 1)" ] && has_dock=1
            tar_cnt="$(find "$ISO_MOUNT" -maxdepth 6 -type f \( -iname '*.tar' -o -iname '*.tar.gz' -o -iname '*.tgz' -o -iname '*.ta' \) 2>/dev/null | wc -l)"
            [ "$has_web" -eq 0 ] && [ "$has_dock" -eq 0 ] && [ "$tar_cnt" -eq 0 ] && { err "Нет маркеров Additional.iso (web/, docker/, *.tar)."; critical_fail=1; }

            if [ "$critical_fail" -eq 0 ] && { [ "$mode" = "web" ] || [ "$mode" = "all" ]; }; then
                ISO_FOUND_INDEX="$(find "$ISO_MOUNT" -maxdepth 6 -type f \( -iname 'index.php' -o -iname 'index.ph*' \) 2>/dev/null | head -n 1 || true)"
                ISO_FOUND_DUMP="$(find "$ISO_MOUNT" -maxdepth 6 -type f \( -iname '*.sql' -o -iname '*.sq*' \) 2>/dev/null | head -n 1 || true)"
                ISO_FOUND_LOGO="$(find "$ISO_MOUNT" -maxdepth 6 -type f \( -iname 'logo.png' -o -iname 'logo.pn*' \) 2>/dev/null | head -n 1 || true)"
                [ -z "$ISO_FOUND_INDEX" ] && { err "Preflight [web]: не найден index.php"; critical_fail=1; }
                [ -z "$ISO_FOUND_DUMP" ]  && { err "Preflight [web]: не найден *.sql"; critical_fail=1; }
                [ -z "$ISO_FOUND_LOGO" ]  && warn "Preflight [web]: logo.png не найден (некритично)"
            fi

            if [ "$critical_fail" -eq 0 ] && { [ "$mode" = "docker" ] || [ "$mode" = "all" ]; }; then
                ISO_FOUND_COMPOSE="$(find_compose_in_iso || true)"
                [ "$tar_cnt" -lt 1 ] && { err "Preflight [docker]: не найдено образов *.tar"; critical_fail=1; }
                if [ -z "$ISO_FOUND_COMPOSE" ] && [ "$critical_fail" -eq 0 ]; then
                    warn "Preflight [docker]: compose.yaml не найден в $ISO_MOUNT."
                    find "$ISO_MOUNT" -maxdepth 4 2>/dev/null | sed 's/^/  /'
                    local custom_comp; custom_comp=$(ask "Путь к compose-файлу (или Enter для автогенерации)" "")
                    if [ -n "$custom_comp" ] && [ -f "$custom_comp" ]; then ISO_FOUND_COMPOSE="$custom_comp"
                    elif [ "$(ask_yn "Сгенерировать compose.yaml автоматически с анализом db.py? (д/н)" "д")" = "y" ]; then ISO_ALLOW_AUTOGEN_COMPOSE=1
                    else critical_fail=1; fi
                fi
            fi

            if [ "$critical_fail" -eq 0 ]; then
                log "Preflight ISO ($mode) пройден: $ISO_MOUNT"
                set_ctx "$prev_ctx"; return 0
            fi

            if [ "$(ask_yn "Указать другой ISO/привод и повторить? (д/н)" "д")" = "y" ]; then
                umount "$ISO_MOUNT" 2>/dev/null || true
                ISO_DEV=$(ask "Новый путь к ISO / устройству / папке" "$ISO_DEV")
                mount_iso_source "$ISO_DEV" || err "Не удалось смонтировать '$ISO_DEV'"
            else
                set_ctx "$prev_ctx"; return 1
            fi
        done
    }

    # --- Запуск MariaDB ---
    ensure_mariadb_running() {
        local prev_ctx="$LOG_CTX" waited=0 sock_path=""
        set_ctx "${prev_ctx}:MARIADB"
        MDB_CONN_ARGS=(-u root)

        if [ ! -d /var/lib/mysql/mysql ]; then
            mkdir -p /var/lib/mysql
            command -v mariadb-install-db >/dev/null 2>&1 && mariadb-install-db --user=mysql --datadir=/var/lib/mysql >/dev/null 2>&1 || \
            command -v mysql_install_db >/dev/null 2>&1 && mysql_install_db --user=mysql --datadir=/var/lib/mysql >/dev/null 2>&1 || true
        fi
        mkdir -p /var/lib/mysql /var/run/mysqld /var/log/mysqld
        chown -R mysql:mysql /var/lib/mysql /var/run/mysqld /var/log/mysqld 2>/dev/null || true
        systemctl enable --now mysqld >/dev/null 2>&1 || systemctl enable --now mariadb >/dev/null 2>&1 || true
        systemctl restart mysqld >/dev/null 2>&1 || systemctl restart mariadb >/dev/null 2>&1 || true
        hist "systemctl enable --now mysqld"

        while [ "$waited" -lt 20 ]; do
            if mariadb-admin -u root ping >/dev/null 2>&1 || mysqladmin -u root ping >/dev/null 2>&1; then
                MDB_CONN_ARGS=(-u root); log "MariaDB отвечает через локальный сокет."; set_ctx "$prev_ctx"; return 0
            fi
            for sock_path in /var/lib/mysql/mysql.sock /var/run/mysqld/mysqld.sock /run/mysqld/mysqld.sock /tmp/mysql.sock; do
                if [ -S "$sock_path" ] && mariadb-admin -u root --socket="$sock_path" ping >/dev/null 2>&1; then
                    MDB_CONN_ARGS=(-u root "--socket=${sock_path}")
                    [ "$sock_path" != "/var/lib/mysql/mysql.sock" ] && [ ! -e /var/lib/mysql/mysql.sock ] && ln -sf "$sock_path" /var/lib/mysql/mysql.sock 2>/dev/null || true
                    log "MariaDB отвечает через сокет $sock_path."; set_ctx "$prev_ctx"; return 0
                fi
            done
            if mariadb-admin -u root -h 127.0.0.1 --protocol=tcp ping >/dev/null 2>&1; then
                MDB_CONN_ARGS=(-u root -h 127.0.0.1 --protocol=tcp); log "MariaDB отвечает по TCP 127.0.0.1:3306."; set_ctx "$prev_ctx"; return 0
            fi
            sleep 1; waited=$((waited + 1))
        done
        err "MariaDB не ответила за 20 сек."; systemctl status mysqld mariadb --no-pager -l 2>/dev/null | head -n 15 || true
        set_ctx "$prev_ctx"; return 1
    }

    # --- Chrony-клиент ---
    setup_chrony_client() {
        local ntp_ip="$1" prev_ctx="$LOG_CTX"
        set_ctx "${prev_ctx}:CHRONY"
        local conf="/etc/chrony.conf"; [ -f /etc/chrony/chrony.conf ] && conf="/etc/chrony/chrony.conf"
        if (systemctl is-active --quiet chronyd 2>/dev/null || systemctl is-active --quiet chrony 2>/dev/null) && \
           grep -qF "server ${ntp_ip}" "$conf" 2>/dev/null && \
           chronyc -n tracking 2>/dev/null | grep -qiE 'Leap status[[:space:]]*:[[:space:]]*Normal'; then
            log "[SKIP] Chrony уже синхронизирован с $ntp_ip."
            set_ctx "$prev_ctx"; return 0
        fi
        systemctl stop systemd-timesyncd ntpd ntp 2>/dev/null || true
        systemctl disable systemd-timesyncd ntpd ntp 2>/dev/null || true
        apt_install chrony || { err "Не удалось установить chrony"; set_ctx "$prev_ctx"; return 1; }

        cat > "$conf" <<EOF
server ${ntp_ip} iburst prefer
driftfile /var/lib/chrony/drift
makestep 1.0 3
rtcsync
EOF
        hist "nano $conf"
        systemctl enable --now chronyd 2>/dev/null || systemctl enable --now chrony 2>/dev/null || true
        systemctl restart chronyd 2>/dev/null || systemctl restart chrony 2>/dev/null || true
        hist "systemctl enable --now chronyd && systemctl restart chronyd"

        local waited=0 synced=0 seen=0 trk=""
        while [ "$waited" -lt 15 ]; do
            if chronyc -n sources 2>/dev/null | grep -qF "$ntp_ip"; then
                seen=1; trk="$(chronyc -n tracking 2>/dev/null || true)"
                grep -qiE 'Leap status[[:space:]]*:[[:space:]]*Normal' <<< "$trk" && { synced=1; break; }
                if [ "$waited" -eq 4 ] || [ "$waited" -eq 9 ]; then chronyc makestep >/dev/null 2>&1 || true; fi
            fi
            sleep 1; waited=$((waited + 1))
        done
        chronyc -n sources 2>/dev/null || true; chronyc -n tracking 2>/dev/null || true
        hist "chronyc -n sources && chronyc -n tracking"

        if [ "$synced" -eq 1 ]; then log "Chrony синхронизирован с $ntp_ip."; set_ctx "$prev_ctx"; return 0
        elif [ "$seen" -eq 1 ]; then err "Chrony видит $ntp_ip, но Not synchronised (проверьте ISP stratum 5)."; set_ctx "$prev_ctx"; return 1
        else err "Chrony не видит $ntp_ip."; set_ctx "$prev_ctx"; return 1; fi
    }

    # --- Интерактивный DNAT ---
    setup_router_dnat_interactive() {
        local ext_if="$1" ext_ip="$2"; shift 2
        local -a rules=("$@")
        local max_rules=20 prev_ctx="$LOG_CTX"
        set_ctx "${prev_ctx}:DNAT"

        for f in /etc/net/sysctl.conf /etc/sysctl.conf; do
            if [ -f "$f" ] && grep -q '^[[:space:]]*net\.ipv4\.ip_forward' "$f"; then
                sed -i -E 's/^[[:space:]]*net\.ipv4\.ip_forward.*/net.ipv4.ip_forward = 1/' "$f"
            elif [ -f "$f" ]; then echo 'net.ipv4.ip_forward = 1' >> "$f"; fi
        done
        sysctl -w net.ipv4.ip_forward=1 >/dev/null 2>&1 || true
        hist "nano /etc/net/sysctl.conf && sysctl -p"

        while true; do
            printf '\n\033[1;36mПравила DNAT (%d/%d) для %s:\033[0m\n' "${#rules[@]}" "$max_rules" "$ext_ip"
            local idx=0 r pr ep di dp
            for r in "${rules[@]}"; do
                IFS=':' read -r pr ep di dp <<< "$r"
                printf '  [%d] %s:%s  -->  %s:%s\n' "$((idx+1))" "$pr" "$ep" "$di" "$dp"
                idx=$((idx+1))
            done
            echo "  [Enter/1] Применить | [2] Добавить | [3] Удалить"
            local act=""; read -r -p "Действие [1]: " act; act="${act:-1}"
            case "$act" in
                1) [ "${#rules[@]}" -gt 0 ] && break || warn "Список пуст." ;;
                2)
                    [ "${#rules[@]}" -ge "$max_rules" ] && { err "Лимит $max_rules правил."; continue; }
                    local np="" nep ndip ndp
                    while true; do np="$(ask "Протокол (tcp/udp)" "tcp")"; np="${np,,}"; [ "$np" = "tcp" ] || [ "$np" = "udp" ] && break; err "Только tcp/udp"; done
                    nep="$(ask_port "Внешний порт" "8080")"; ndip="$(ask_ip "Внутренний IP" "$HQ_SRV_IP")"; ndp="$(ask_port "Внутренний порт" "80")"
                    local nr="${np}:${nep}:${ndip}:${ndp}" dup=0 cidx=-1; idx=0
                    for r in "${rules[@]}"; do
                        [ "$r" = "$nr" ] && { dup=1; break; }
                        IFS=':' read -r pr ep _ _ <<< "$r"
                        [ "$pr" = "$np" ] && [ "$ep" = "$nep" ] && cidx="$idx"
                        idx=$((idx+1))
                    done
                    if [ "$dup" -eq 1 ]; then warn "Дубликат отклонён."
                    elif [ "$cidx" -ge 0 ]; then
                        warn "Порт ${np}/${nep} занят: ${rules[$cidx]}"
                        [ "$(ask_yn "Заменить на $nr? (д/н)" "н")" = "y" ] && rules[$cidx]="$nr"
                    else rules+=("$nr"); fi
                    ;;
                3)
                    [ "${#rules[@]}" -eq 0 ] && continue
                    local dn i=0; dn="$(ask_int_range "Номер для удаления" "1" 1 "${#rules[@]}")"
                    local -a na=()
                    for r in "${rules[@]}"; do [ "$i" -ne $((dn-1)) ] && na+=("$r"); i=$((i+1)); done
                    rules=("${na[@]}")
                    ;;
                *) err "Введите 1, 2 или 3." ;;
            esac
        done

        local proto eport dip dport all_ok=0
        for r in "${rules[@]}"; do
            IFS=':' read -r proto eport dip dport <<< "$r"
            iptables -t nat -D PREROUTING -p "$proto" --dport "$eport" -j DNAT --to-destination "${dip}:${dport}" 2>/dev/null || true
            iptables -t nat -D PREROUTING -i "$ext_if" -d "$ext_ip" -p "$proto" --dport "$eport" -j DNAT --to-destination "${dip}:${dport}" 2>/dev/null || true
            iptables -t nat -C PREROUTING -d "$ext_ip" -p "$proto" --dport "$eport" -j DNAT --to-destination "${dip}:${dport}" 2>/dev/null || \
                iptables -t nat -I PREROUTING 1 -d "$ext_ip" -p "$proto" --dport "$eport" -j DNAT --to-destination "${dip}:${dport}"
            hist "iptables -t nat -I PREROUTING 1 -d $ext_ip -p $proto --dport $eport -j DNAT --to-destination ${dip}:${dport}"
        done
        iptables -t nat -C POSTROUTING -o "$ext_if" -j MASQUERADE 2>/dev/null || iptables -t nat -A POSTROUTING -o "$ext_if" -j MASQUERADE
        iptables -P FORWARD ACCEPT
        mkdir -p /etc/sysconfig && iptables-save > /etc/sysconfig/iptables
        hist "iptables-save > /etc/sysconfig/iptables"
        systemctl enable --now iptables >/dev/null 2>&1 || true

        for r in "${rules[@]}"; do
            IFS=':' read -r proto eport dip dport <<< "$r"
            iptables -t nat -C PREROUTING -d "$ext_ip" -p "$proto" --dport "$eport" -j DNAT --to-destination "${dip}:${dport}" 2>/dev/null || { err "DNAT не подтверждён: $r"; all_ok=1; }
        done
        iptables -t nat -L PREROUTING -n -v --line-numbers
        set_ctx "$prev_ctx"; return "$all_ok"
    }

    # --- Выбор конкретного задания/сервиса перед запуском роли (п.10) ---
    select_role_subtask() {
        local m="$1" sub="0"
        echo ""
        printf '\033[1;36mВыберите задание/сервис для настройки на %s:\033[0m\n' "$m"
        case "$m" in
            ISP)
                echo "  0 - Все задания ISP (SSH + Chrony Stratum + Nginx Reverse Proxy)"
                echo "  1 - Только SSH-доступ для Ansible"
                echo "  2 - Только NTP-сервер Chrony (local stratum)"
                echo "  3 - Только Nginx Reverse Proxy (web.$DOMAIN + docker.$DOMAIN + Basic Auth)"
                ;;
            HQ-RTR)
                echo "  0 - Все задания HQ-RTR (SSH + DNS + DNAT + опц. Chrony)"
                echo "  1 - Только SSH-доступ для Ansible"
                echo "  2 - Только DNS-резолвер (на HQ-SRV)"
                echo "  3 - Только DNAT (проброс портов веб и SSH)"
                echo "  4 - Только Chrony-клиент"
                ;;
            BR-RTR)
                echo "  0 - Все задания BR-RTR (SSH + DNS + Chrony + DNAT)"
                echo "  1 - Только SSH-доступ для Ansible"
                echo "  2 - Только DNS-резолвер (на HQ-SRV)"
                echo "  3 - Только Chrony-клиент"
                echo "  4 - Только DNAT (проброс портов Docker и SSH)"
                ;;
            HQ-SRV)
                echo "  0 - Все задания HQ-SRV (SSH + DNS SRV + RAID + NFS + Chrony + Web)"
                echo "  1 - Только SSH-доступ для Ansible"
                echo "  2 - Только DNS SRV/TXT записи для домена AD"
                echo "  3 - Только RAID-массив (mdadm)"
                echo "  4 - Только NFS-сервер"
                echo "  5 - Только Chrony-клиент"
                echo "  6 - Только Веб-приложение (Apache2 + MariaDB из Additional.iso)"
                ;;
            BR-SRV)
                echo "  0 - Все задания BR-SRV (SSH + Samba DC + Chrony + Docker + Ansible)"
                echo "  1 - Только SSH-доступ для Ansible"
                echo "  2 - Только Samba AD DC (политика паролей, группа hq, hquser1..5)"
                echo "  3 - Только Chrony-клиент"
                echo "  4 - Только Docker-приложение (из Additional.iso + fallback compose.yaml)"
                echo "  5 - Только Ansible (инвентарь и рассылка ключей)"
                ;;
            HQ-CLI)
                echo "  0 - Все задания HQ-CLI (SSH + Chrony + NFS + Браузер + Домен AD + Sudoers)"
                echo "  1 - Только SSH-доступ для Ansible"
                echo "  2 - Только Chrony-клиент"
                echo "  3 - Только NFS-клиент (/mnt/nfs + закладка nfs://)"
                echo "  4 - Только Яндекс Браузер"
                echo "  5 - Только ввод в домен AD (SSSD / Winbind + PAM)"
                echo "  6 - Только Sudoers для доменной группы"
                ;;
            *) echo "0"; return 0 ;;
        esac
        sub=$(ask "Номер задания/сервиса" "0")
        echo "$sub"
    }

    preview_machine() {
        local m="$1"
        printf '\n\033[1;35m=== ПЛАН НАСТРОЙКИ: %s ===\033[0m\n' "$m"
        case "$m" in
            ISP)
                echo "  • SSH (${USER_ISP}:${SSH_PORT_ISP}) + Chrony (чистый local stratum ${ISP_STRATUM})"
                echo "  • Nginx Reverse Proxy: web.${DOMAIN} (Basic Auth ${PROXY_AUTH_USER}/${PROXY_AUTH_PASS}) -> ${HQ_RTR_EXT_IP}:${HQ_RTR_DNAT_WEB_PORT}, docker.${DOMAIN} -> ${BR_RTR_EXT_IP}:${BR_RTR_DNAT_DOCKER_PORT}"
                ;;
            HQ-RTR) echo "  • SSH (${USER_HQ_RTR}:22) + DNS -> ${HQ_SRV_IP} + DNAT ${HQ_RTR_EXT_IP}:${HQ_RTR_DNAT_WEB_PORT}/${SSH_PORT_HQ_SRV} -> ${HQ_SRV_IP}" ;;
            BR-RTR) echo "  • SSH (${USER_BR_RTR}:22) + DNS -> ${HQ_SRV_IP} + Chrony -> ${ISP_NTP_IP} + DNAT ${BR_RTR_EXT_IP}:${BR_RTR_DNAT_DOCKER_PORT}/${SSH_PORT_BR_SRV} -> ${BR_SRV_IP}" ;;
            HQ-SRV) echo "  • SSH (${USER_HQ_SRV}:${SSH_PORT_HQ_SRV}) + DNS SRV + RAID ${RAID_DEV} (${RAID_LEVEL}/${RAID_FS}->${RAID_MOUNT}) + NFS (${NFS_EXPORT_DIR}->${HQ_CLI_NET}) + Chrony + Web (${WEB_DB_NAME}/${WEB_DB_USER})" ;;
            BR-SRV) echo "  • SSH (${USER_BR_SRV}:${SSH_PORT_BR_SRV}) + Samba DC (${DOMAIN}, ${HQ_GROUP}, ${HQ_USER_PREFIX}${HQ_USER_START}..$((HQ_USER_START+HQ_USER_COUNT-1))) + Chrony + Docker (${DOCKER_PROJECT}:${DOCKER_PORT}) + Ansible (4 узла)" ;;
            HQ-CLI) echo "  • SSH (${USER_HQ_CLI}:${SSH_PORT_HQ_CLI}) + Chrony + NFS (${CLI_NFS_MOUNT} + nfs://) + ${BROWSER_PKG} + Домен ${DOMAIN} (SSSD/Winbind + чистый PAM) + Sudoers (${SUDO_CMDS})" ;;
            HQ-CLI-SUDO) echo "  • Восстановление SSSD/Winbind + чистый PAM + Sudoers для '${HQ_GROUP}' (${SUDO_CMDS}) + Памятка" ;;
        esac
        hint "Enter принимает значение в [скобках]."; echo ""
    }

    # --- 1. ISP ---
    setup_isp() {
        local sub="${1:-0}"
        set_ctx "ISP"; fix_boot_hang
        local st_ssh="skip" st_chrony="skip" st_nginx="skip"

        if [ "$sub" = "0" ] || [ "$sub" = "1" ]; then
            ensure_local_ssh_access "ISP"; case $? in 0) st_ssh="yes" ;; 1) st_ssh="no" ;; esac
        fi

        if [ "$sub" = "0" ] || [ "$sub" = "2" ]; then
            set_ctx "ISP:CHRONY"
            local conf="/etc/chrony.conf"; [ -f /etc/chrony/chrony.conf ] && conf="/etc/chrony/chrony.conf"
            if (systemctl is-active --quiet chronyd 2>/dev/null || systemctl is-active --quiet chrony 2>/dev/null) && \
               grep -qE "^[[:space:]]*local stratum[[:space:]]+${ISP_STRATUM}\b" "$conf" 2>/dev/null && \
               chronyc -n tracking 2>/dev/null | grep -qiE 'Leap status[[:space:]]*:[[:space:]]*Normal'; then
                log "[SKIP] Chrony сервер на ISP уже настроен (stratum=${ISP_STRATUM})."
                st_chrony="yes(stratum=${ISP_STRATUM})"
            else
                st_chrony="no"
                ISP_STRATUM=$(ask_int_range "Stratum сервера chrony на ISP" "$ISP_STRATUM" 1 15)
                ISP_NTP_ALLOW=$(ask "Разрешённые подсети (allow)" "$ISP_NTP_ALLOW")
                local use_up; use_up=$(ask_yn "Подключить внешний upstream pool (перекроет stratum ${ISP_STRATUM})? (д/н)" "н")
                local up_pool="pool.ntp.org"; [ "$use_up" = "y" ] && up_pool=$(ask "Upstream NTP" "$up_pool")

                systemctl stop systemd-timesyncd ntpd ntp 2>/dev/null || true
                systemctl disable systemd-timesyncd ntpd ntp 2>/dev/null || true
                if apt_install chrony; then
                    {
                        [ "$use_up" = "y" ] && echo "pool ${up_pool} iburst" || echo "#pool ${up_pool} iburst"
                        printf 'driftfile /var/lib/chrony/drift\nmakestep 1.0 3\nrtcsync\nallow %s\nlocal stratum %s\n' "$ISP_NTP_ALLOW" "$ISP_STRATUM"
                    } > "$conf"
                    hist "nano $conf"
                    systemctl enable --now chronyd 2>/dev/null || systemctl enable --now chrony 2>/dev/null || true
                    systemctl restart chronyd 2>/dev/null || systemctl restart chrony 2>/dev/null || true
                    hist "systemctl enable --now chronyd && systemctl restart chronyd"
                    sleep 3
                    local trk; trk="$(chronyc -n tracking 2>/dev/null || true)"; printf '%s\n' "$trk"; hist "chronyc -n tracking"
                    grep -qiE 'Leap status[[:space:]]*:[[:space:]]*Normal' <<< "$trk" && st_chrony="yes(stratum=${ISP_STRATUM})" || err "Chrony не перешёл в Normal!"
                fi
            fi
        fi

        if [ "$sub" = "0" ] || [ "$sub" = "3" ]; then
            set_ctx "ISP:NGINX"
            if [ "$sub" = "3" ] || [ "$(ask_yn "Настроить Nginx reverse proxy на ISP для web.${DOMAIN} и docker.${DOMAIN}? (д/н)" "д")" = "y" ]; then
                # Проверка конфликта на порту 80
                if systemctl is-active --quiet httpd2 2>/dev/null; then
                    warn "На ISP запущен httpd2 на порту 80 — останавливаю во избежание конфликта с Nginx."
                    systemctl disable --now httpd2 2>/dev/null || true
                fi
                st_nginx="no"
                DOMAIN=$(ask_domain "Домен сайтов" "$DOMAIN")
                HQ_RTR_EXT_IP=$(ask_ip "Внешний IP HQ-RTR (для web.${DOMAIN})" "$HQ_RTR_EXT_IP")
                HQ_RTR_DNAT_WEB_PORT=$(ask_port "DNAT-порт веб-сайта на HQ-RTR" "$HQ_RTR_DNAT_WEB_PORT")
                BR_RTR_EXT_IP=$(ask_ip "Внешний IP BR-RTR (для docker.${DOMAIN})" "$BR_RTR_EXT_IP")
                BR_RTR_DNAT_DOCKER_PORT=$(ask_port "DNAT-порт Docker на BR-RTR" "$BR_RTR_DNAT_DOCKER_PORT")
                PROXY_AUTH_ENABLED=$(ask_yn "Включить Basic Auth (логин/пароль) для web.${DOMAIN} (WEB / P@ssw0rd)? (д/н)" "$PROXY_AUTH_ENABLED")
                if [ "$PROXY_AUTH_ENABLED" = "y" ]; then
                    PROXY_AUTH_USER=$(ask "Логин Basic Auth для web.${DOMAIN}" "$PROXY_AUTH_USER")
                    PROXY_AUTH_PASS=$(ask_secret "Пароль Basic Auth для ${PROXY_AUTH_USER}" "$PROXY_AUTH_PASS")
                fi

                if apt_install nginx; then
                    local auth_block=""
                    if [ "$PROXY_AUTH_ENABLED" = "y" ]; then
                        apt_install apache2-htpasswd >/dev/null 2>&1 || true
                        if command -v htpasswd >/dev/null 2>&1; then
                            htpasswd -bc /etc/nginx/.htpasswd "$PROXY_AUTH_USER" "$PROXY_AUTH_PASS" >/dev/null 2>&1
                            hist "htpasswd -c /etc/nginx/.htpasswd $PROXY_AUTH_USER"
                        else
                            python3 -c 'import crypt, sys; print(sys.argv[1] + ":" + crypt.crypt(sys.argv[2], crypt.mksalt(crypt.METHOD_SHA512)))' "$PROXY_AUTH_USER" "$PROXY_AUTH_PASS" > /etc/nginx/.htpasswd
                        fi
                        chown root:_nginx /etc/nginx/.htpasswd 2>/dev/null || chown root:nginx /etc/nginx/.htpasswd 2>/dev/null || true
                        chmod 640 /etc/nginx/.htpasswd
                        hist "chown root:_nginx /etc/nginx/.htpasswd && chmod 640 /etc/nginx/.htpasswd"
                        auth_block=$'    auth_basic "Restricted Access";\n    auth_basic_user_file /etc/nginx/.htpasswd;'
                    fi

                    mkdir -p /etc/nginx/sites-available.d /etc/nginx/sites-enabled.d
                    cat > /etc/nginx/sites-available.d/proxy.conf <<EOF
server {
    listen 80;
    server_name web.${DOMAIN};
${auth_block}

    location / {
        proxy_pass http://${HQ_RTR_EXT_IP}:${HQ_RTR_DNAT_WEB_PORT};
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
    }
}

server {
    listen 80;
    server_name docker.${DOMAIN};

    location / {
        proxy_pass http://${BR_RTR_EXT_IP}:${BR_RTR_DNAT_DOCKER_PORT};
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
    }
}
EOF
                    ln -sf /etc/nginx/sites-available.d/proxy.conf /etc/nginx/sites-enabled.d/proxy.conf
                    [ -f /etc/nginx/nginx.conf ] && ! grep -q 'sites-enabled\.d' /etc/nginx/nginx.conf && \
                        sed -i '/http[[:space:]]*{/a \    include /etc/nginx/sites-enabled.d/*.conf;' /etc/nginx/nginx.conf
                    hist "nano /etc/nginx/sites-available.d/proxy.conf"

                    if nginx -t; then
                        systemctl enable --now nginx >/dev/null 2>&1 || true
                        systemctl restart nginx >/dev/null 2>&1 || true
                        hist "nginx -t && systemctl enable --now nginx && systemctl restart nginx"
                        sleep 1
                        if systemctl is-active --quiet nginx && ss -tln 2>/dev/null | grep -Eq '[:.]80[[:space:]]'; then
                            if [ "$PROXY_AUTH_ENABLED" = "y" ]; then
                                local c_noauth c_auth
                                c_noauth="$(curl -s -o /dev/null -w '%{http_code}' -H "Host: web.${DOMAIN}" http://127.0.0.1 || echo 000)"
                                c_auth="$(curl -s -o /dev/null -w '%{http_code}' -u "${PROXY_AUTH_USER}:${PROXY_AUTH_PASS}" -H "Host: web.${DOMAIN}" http://127.0.0.1 || echo 000)"
                                if [ "$c_noauth" = "401" ] && [ "$c_auth" != "401" ] && [ "$c_auth" != "500" ]; then
                                    log "Nginx + Basic Auth OK (без пароля=${c_noauth}, с ${PROXY_AUTH_USER}=${c_auth})"
                                    st_nginx="yes(auth=${PROXY_AUTH_USER})"
                                else
                                    err "Basic Auth FAIL: без пароля=${c_noauth}, с паролем=${c_auth}"
                                fi
                            else
                                log "Nginx reverse proxy активен на порту 80."
                                st_nginx="yes"
                            fi
                        else
                            err "Nginx не слушает порт 80"
                        fi
                    else
                        err "Ошибка nginx -t"
                    fi
                fi
            fi
        fi

        save_profile; flush_clean_history
        print_summary "ISP" "SSH=${st_ssh}" "chrony=${st_chrony}" "nginx=${st_nginx}"
    }

    # --- 2. HQ-RTR ---
    setup_hq_rtr() {
        local sub="${1:-0}"
        set_ctx "HQ-RTR"; fix_boot_hang
        local st_ssh="skip" st_dns="skip" st_dnat="skip" st_chrony="skip"

        if [ "$sub" = "0" ] || [ "$sub" = "1" ]; then
            ensure_local_ssh_access "HQ-RTR"; case $? in 0) st_ssh="yes" ;; 1) st_ssh="no" ;; esac
        fi

        if [ "$sub" != "1" ]; then
            ip -br -4 a
            HQ_RTR_EXT_IF=$(ask "Внешний интерфейс HQ-RTR (->ISP)" "$HQ_RTR_EXT_IF")
            HQ_RTR_EXT_IP=$(ask_ip "Внешний IP HQ-RTR" "$HQ_RTR_EXT_IP")
            HQ_SRV_IP=$(ask_ip "IP-адрес HQ-SRV" "$HQ_SRV_IP")
        fi

        if [ "$sub" = "0" ] || [ "$sub" = "2" ]; then
            set_ctx "HQ-RTR:DNS"
            apply_etcnet_dns "$HQ_SRV_IP" "77.88.8.7" "$HQ_RTR_EXT_IF"
            getent ahostsv4 "hq-srv.${DOMAIN}" >/dev/null 2>&1 && st_dns="yes" || st_dns="no"
        fi

        if [ "$sub" = "0" ] || [ "$sub" = "3" ]; then
            set_ctx "HQ-RTR"
            st_dnat="no"
            local ext_ssh
            HQ_RTR_DNAT_WEB_PORT=$(ask_port "Внешний DNAT-порт веб-сайта HQ-SRV" "$HQ_RTR_DNAT_WEB_PORT")
            WEB_PORT=$(ask_port "Внутренний порт Apache на HQ-SRV" "$WEB_PORT")
            ext_ssh=$(ask_port "Внешний DNAT-порт SSH HQ-SRV" "$SSH_PORT_HQ_SRV")
            SSH_PORT_HQ_SRV=$(ask_port "Внутренний порт SSH HQ-SRV" "$SSH_PORT_HQ_SRV")

            setup_router_dnat_interactive "$HQ_RTR_EXT_IF" "$HQ_RTR_EXT_IP" \
                "tcp:${HQ_RTR_DNAT_WEB_PORT}:${HQ_SRV_IP}:${WEB_PORT}" \
                "tcp:${ext_ssh}:${HQ_SRV_IP}:${SSH_PORT_HQ_SRV}" && st_dnat="yes"
        fi

        if [ "$sub" = "4" ] || { [ "$sub" = "0" ] && [ "$(ask_yn "Настроить chrony-клиент на HQ-RTR? (д/н)" "н")" = "y" ]; }; then
            ISP_NTP_IP=$(ask_ip "IP NTP-сервера ISP" "$ISP_NTP_IP")
            setup_chrony_client "$ISP_NTP_IP" && st_chrony="yes" || st_chrony="no"
        fi

        save_profile; flush_clean_history
        print_summary "HQ-RTR" "SSH=${st_ssh}" "DNS=${st_dns}" "DNAT=${st_dnat}" "chrony=${st_chrony}"
    }

    # --- 3. BR-RTR ---
    setup_br_rtr() {
        local sub="${1:-0}"
        set_ctx "BR-RTR"; fix_boot_hang
        local st_ssh="skip" st_dns="skip" st_chrony="skip" st_dnat="skip"

        if [ "$sub" = "0" ] || [ "$sub" = "1" ]; then
            ensure_local_ssh_access "BR-RTR"; case $? in 0) st_ssh="yes" ;; 1) st_ssh="no" ;; esac
        fi

        if [ "$sub" != "1" ]; then
            ip -br -4 a
            ISP_NTP_IP=$(ask_ip "IP NTP-сервера ISP" "$ISP_NTP_IP")
            BR_RTR_EXT_IF=$(ask "Внешний интерфейс BR-RTR (->ISP)" "$BR_RTR_EXT_IF")
            BR_RTR_EXT_IP=$(ask_ip "Внешний IP BR-RTR" "$BR_RTR_EXT_IP")
            HQ_SRV_IP=$(ask_ip "IP-адрес HQ-SRV (для DNS)" "$HQ_SRV_IP")
            BR_SRV_IP=$(ask_ip "IP-адрес BR-SRV" "$BR_SRV_IP")
        fi

        if [ "$sub" = "0" ] || [ "$sub" = "2" ]; then
            set_ctx "BR-RTR:DNS"
            apply_etcnet_dns "$HQ_SRV_IP" "77.88.8.7" "$BR_RTR_EXT_IF"
            getent ahostsv4 "hq-srv.${DOMAIN}" >/dev/null 2>&1 && st_dns="yes" || st_dns="no"
        fi

        if [ "$sub" = "0" ] || [ "$sub" = "3" ]; then
            setup_chrony_client "$ISP_NTP_IP" && st_chrony="yes" || st_chrony="no"
        fi

        if [ "$sub" = "0" ] || [ "$sub" = "4" ]; then
            set_ctx "BR-RTR"
            st_dnat="no"
            local ext_ssh
            BR_RTR_DNAT_DOCKER_PORT=$(ask_port "Внешний DNAT-порт Docker BR-SRV" "$BR_RTR_DNAT_DOCKER_PORT")
            DOCKER_PORT=$(ask_port "Внутренний порт Docker на BR-SRV" "$DOCKER_PORT")
            ext_ssh=$(ask_port "Внешний DNAT-порт SSH BR-SRV" "$SSH_PORT_BR_SRV")
            SSH_PORT_BR_SRV=$(ask_port "Внутренний порт SSH BR-SRV" "$SSH_PORT_BR_SRV")

            setup_router_dnat_interactive "$BR_RTR_EXT_IF" "$BR_RTR_EXT_IP" \
                "tcp:${BR_RTR_DNAT_DOCKER_PORT}:${BR_SRV_IP}:${DOCKER_PORT}" \
                "tcp:${ext_ssh}:${BR_SRV_IP}:${SSH_PORT_BR_SRV}" && st_dnat="yes"
        fi

        save_profile; flush_clean_history
        print_summary "BR-RTR" "SSH=${st_ssh}" "DNS=${st_dns}" "chrony=${st_chrony}" "DNAT=${st_dnat}"
    }

    # --- 4. HQ-SRV ---
    setup_hq_srv() {
        local sub="${1:-0}"
        set_ctx "HQ-SRV"; fix_boot_hang
        local st_ssh="skip" st_srv="skip" st_raid="skip" st_nfs="skip" st_chrony="skip" st_web="skip"

        if [ "$sub" = "0" ] || [ "$sub" = "1" ]; then
            ensure_local_ssh_access "HQ-SRV"; case $? in 0) st_ssh="yes" ;; 1) st_ssh="no" ;; esac
        fi

        if [ "$sub" != "1" ]; then
            DOMAIN=$(ask_domain "Домен организации" "$DOMAIN"); AD_REALM="${DOMAIN^^}"
            DC_SHORT=$(ask "Короткое имя DC" "$DC_SHORT")
        fi

        # 4.1 DNS SRV без дублей
        if [ "$sub" = "0" ] || [ "$sub" = "2" ]; then
            set_ctx "HQ-SRV:DNS"
            apply_etcnet_dns "127.0.0.1" "77.88.8.7" ""
            local -a zfiles=()
            local zf
            for zf in "/etc/bind/zone/${DOMAIN}" "/var/lib/bind/etc/bind/zone/${DOMAIN}"; do [ -f "$zf" ] && zfiles+=("$zf"); done
            if [ "${#zfiles[@]}" -eq 0 ] && [ -d /etc/bind/zone ]; then
                local azf; azf="$(find /etc/bind/zone -maxdepth 1 -type f -name "*${DOMAIN}*" 2>/dev/null | head -n 1 || true)"
                [ -n "$azf" ] && zfiles+=("$azf")
            fi
            if [ "${#zfiles[@]}" -gt 0 ] && { [ "$sub" = "2" ] || [ "$(ask_yn "Проверить/добавить SRV/TXT-записи для ${DC_SHORT}.${DOMAIN} в BIND? (д/н)" "д")" = "y" ]; }; then
                local -a entries=(
                    "_ldap._tcp.dc._msdcs.${DOMAIN}.|IN SRV 0 100 389 ${DC_SHORT}.${DOMAIN}."
                    "_ldap._tcp.${DOMAIN}.|IN SRV 0 100 389 ${DC_SHORT}.${DOMAIN}."
                    "_kerberos._tcp.${DOMAIN}.|IN SRV 0 100 88 ${DC_SHORT}.${DOMAIN}."
                    "_kerberos._udp.${DOMAIN}.|IN SRV 0 100 88 ${DC_SHORT}.${DOMAIN}."
                    "_kerberos.${DOMAIN}.|IN TXT \"${AD_REALM}\""
                )
                local added=0 e rk rv
                for zf in "${zfiles[@]}"; do
                    for e in "${entries[@]}"; do
                        IFS='|' read -r rk rv <<< "$e"
                        grep -qF "$rk" "$zf" && info "Уже есть: $rk" || { printf '%-34s %s\n' "$rk" "$rv" >> "$zf"; added=$((added+1)); }
                    done
                    hist "nano $zf"
                done
                systemctl restart bind 2>/dev/null || systemctl restart named 2>/dev/null || true
                hist "systemctl restart bind"; sleep 1
                host -t SRV "_ldap._tcp.${DOMAIN}" 127.0.0.1 >/dev/null 2>&1 && st_srv="yes(+${added})" || { err "DNS SRV не резолвится"; st_srv="no"; }
            fi
        fi

        # 4.2 RAID (Задание 2)
        if [ "$sub" = "0" ] || [ "$sub" = "3" ]; then
            set_ctx "HQ-SRV:RAID"
            if mountpoint -q "$RAID_MOUNT" 2>/dev/null && mdadm --detail "$RAID_DEV" >/dev/null 2>&1; then
                log "[SKIP] RAID $RAID_DEV уже собран и смонтирован в $RAID_MOUNT."
                st_raid="yes(existing)"
            elif [ "$sub" = "3" ] || [ "$(ask_yn "Настроить RAID-массив (Задание 2)? (д/н)" "д")" = "y" ]; then
                st_raid="no"; lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINTS 2>/dev/null || lsblk; hist "lsblk"
                local -a free_disks=()
                mapfile -t free_disks < <(detect_free_disks)
                local fcnt="${#free_disks[@]}"
                if [ "$fcnt" -gt 0 ]; then
                    info "Безопасные свободные диски (${fcnt} шт.):"
                    local fd; for fd in "${free_disks[@]}"; do echo "  - $fd ($(lsblk -dn -o SIZE,MODEL "$fd" 2>/dev/null | xargs))"; done
                else warn "Свободные диски не найдены."; fi

                RAID_LEVEL=$(ask_raid_level "$RAID_LEVEL")
                local min_d=2; case "$RAID_LEVEL" in 5) min_d=3 ;; 6|10) min_d=4 ;; esac
                local def_c="$fcnt"; [ "$def_c" -lt "$min_d" ] && def_c="$min_d"
                [ "$RAID_LEVEL" = "10" ] && [ $((def_c % 2)) -ne 0 ] && def_c=$((def_c+1))

                local dcnt scnt
                while true; do
                    dcnt=$(ask_int_range "Количество активных дисков (мин. ${min_d}, свободно: ${fcnt})" "$def_c" "$min_d" 16)
                    [ "$RAID_LEVEL" = "10" ] && [ $((dcnt % 2)) -ne 0 ] && { err "Для RAID 10 нужно чётное число."; continue; }
                    if [ "$fcnt" -gt 0 ] && [ "$dcnt" -gt "$fcnt" ]; then
                        warn "Указано $dcnt, свободно $fcnt!"; [ "$(ask_yn "Ввести другое число? (д/н)" "д")" = "y" ] && continue
                    fi
                    break
                done
                scnt=$(ask_int_range "Резервных (spare) дисков" "0" 0 4)

                local tot=$((dcnt+scnt)) idx=1 def_d d_in r_ok=1
                local -a rdisks=()
                while [ "$idx" -le "$tot" ]; do
                    def_d="${free_disks[$((idx-1))]:-}"
                    while true; do
                        [ "$idx" -le "$dcnt" ] && d_in=$(ask "Активный диск #${idx} ('q'=отмена)" "$def_d") || d_in=$(ask "Spare диск #$((idx-dcnt)) ('q'=отмена)" "$def_d")
                        d_in="${d_in//[[:space:]]/}"
                        [ "${d_in,,}" = "q" ] && { r_ok=0; break 2; }
                        [ -z "$d_in" ] && { err "Пустое имя диска!"; continue; }
                        [[ "$d_in" != /dev/* ]] && d_in="/dev/$d_in"
                        [ -b "$d_in" ] || { err "Устройство '$d_in' не найдено!"; continue; }
                        local dup=0 pd
                        if [ "${#rdisks[@]}" -gt 0 ]; then for pd in "${rdisks[@]}"; do [ "$pd" = "$d_in" ] && dup=1; done; fi
                        [ "$dup" -eq 1 ] && { err "Диск $d_in уже выбран!"; continue; }
                        local safe=0 sf
                        if [ "$fcnt" -gt 0 ]; then for sf in "${free_disks[@]}"; do [ "$sf" = "$d_in" ] && safe=1; done; fi
                        if [ "$safe" -eq 0 ]; then
                            warn "$d_in НЕ в списке свободных!"; [ "$(ask_yn "Точно использовать $d_in? (д/н)" "н")" != "y" ] && continue
                        fi
                        rdisks+=("$d_in"); break
                    done
                    idx=$((idx+1))
                done

                if [ "$r_ok" -eq 1 ]; then
                    RAID_DEV=$(ask "Имя RAID-устройства" "$RAID_DEV")
                    while true; do RAID_FS=$(ask "ФС (ext4/xfs/btrfs)" "$RAID_FS"); RAID_FS="${RAID_FS,,}"; case "$RAID_FS" in ext4|xfs|btrfs) break ;; *) err "Только ext4/xfs/btrfs" ;; esac; done
                    RAID_MOUNT=$(ask "Точка монтирования" "$RAID_MOUNT")

                    local ex=0 dc
                    [ -b "$RAID_DEV" ] || mountpoint -q "$RAID_MOUNT" 2>/dev/null && ex=1
                    for dc in "${rdisks[@]}"; do blkid "$dc" >/dev/null 2>&1 || mdadm --examine "$dc" >/dev/null 2>&1 && ex=1; done
                    [ "$ex" -eq 1 ] && { warn "На RAID/дисках есть данные!"; [ "$(ask_yn "Пересоздать с потерей данных? (д/н)" "н")" != "y" ] && r_ok=0; }
                fi
                if [ "$r_ok" -eq 1 ]; then
                    warn "Будут ОЧИЩЕНЫ диски:"; lsblk -d -o NAME,SIZE,MODEL,FSTYPE "${rdisks[@]}" 2>/dev/null || printf '  %s\n' "${rdisks[@]}"
                    [ "$(ask_yn "Подтвердить очистку и сборку $RAID_DEV? (д/н)" "н")" != "y" ] && r_ok=0
                fi
                if [ "$r_ok" -eq 1 ]; then
                    apt_install mdadm e2fsprogs || true
                    [ "$RAID_FS" = "xfs" ] && apt_install xfsprogs || true
                    [ "$RAID_FS" = "btrfs" ] && { apt_install btrfs-progs 2>/dev/null || apt_install btrfsprogs 2>/dev/null || true; }
                    modprobe md_mod raid0 raid1 raid456 raid10 2>/dev/null || true
                    umount -f "$RAID_MOUNT" 2>/dev/null || true
                    mdadm --stop "$RAID_DEV" 2>/dev/null || true
                    mdadm --zero-superblock --force "${rdisks[@]}" 2>/dev/null || true
                    wipefs --all --force "${rdisks[@]}" 2>/dev/null || true
                    hist "mdadm --zero-superblock --force ${rdisks[*]} && wipefs --all --force ${rdisks[*]}"

                    local -a md_cmd=(mdadm --create "$RAID_DEV" --level="$RAID_LEVEL" --raid-devices="$dcnt")
                    [ "$scnt" -gt 0 ] && md_cmd+=(--spare-devices="$scnt")
                    md_cmd+=("${rdisks[@]}" --force)
                    if printf 'y\n' | "${md_cmd[@]}"; then
                        hist "${md_cmd[*]}"
                        mkdir -p /etc/mdadm
                        { echo "DEVICE partitions"; mdadm --detail --scan | awk '/^ARRAY/'; } > /etc/mdadm.conf
                        command cp -f /etc/mdadm.conf /etc/mdadm/mdadm.conf; hist "nano /etc/mdadm.conf"
                        local mk_ok=0
                        case "$RAID_FS" in xfs) mkfs.xfs -f "$RAID_DEV" && mk_ok=1 ;; btrfs) mkfs.btrfs -f "$RAID_DEV" && mk_ok=1 ;; *) mkfs.ext4 -F "$RAID_DEV" && mk_ok=1 ;; esac
                        hist "mkfs.${RAID_FS} ${RAID_DEV}"
                        if [ "$mk_ok" -eq 1 ]; then
                            mkdir -p "$RAID_MOUNT"
                            sed -i "\|[[:space:]]${RAID_MOUNT}[[:space:]]|d" /etc/fstab
                            echo "${RAID_DEV} ${RAID_MOUNT} ${RAID_FS} defaults 0 0" >> /etc/fstab
                            hist "mkdir -p $RAID_MOUNT && nano /etc/fstab && mount -a"
                            mount -a || true; chmod 755 "$RAID_MOUNT" 2>/dev/null || true
                            local ms; ms="$(mdadm --detail "$RAID_DEV" 2>/dev/null | awk -F':' '/State[[:space:]]*:/{gsub(/^[[:space:]]+/,"",$2); print $2; exit}')"
                            if mountpoint -q "$RAID_MOUNT" && [[ "${ms,,}" == *clean* || "${ms,,}" == *active* ]]; then
                                log "RAID $RAID_DEV смонтирован ($ms)"; st_raid="yes(${RAID_LEVEL}/${RAID_FS})"
                            else err "RAID проверка провалена (state='${ms:-нет}')"; fi
                        fi
                    else err "Ошибка mdadm --create"; fi
                fi
            fi
        fi

        # 4.3 NFS-сервер (Задание 3)
        if [ "$sub" = "0" ] || [ "$sub" = "4" ]; then
            set_ctx "HQ-SRV:NFS"
            if exportfs -s 2>/dev/null | grep -qF "${RAID_MOUNT}/nfs"; then
                log "[SKIP] NFS экспорт ${RAID_MOUNT}/nfs уже настроен."
                st_nfs="yes"
            elif [ "$sub" = "4" ] || [ "$(ask_yn "Настроить NFS-сервер (Задание 3)? (д/н)" "д")" = "y" ]; then
                if ! mountpoint -q "$RAID_MOUNT" 2>/dev/null; then
                    warn "Раздел $RAID_MOUNT не смонтирован! Сначала соберите RAID (пункт 3) или каталог создастся на корневом диске."
                fi
                st_nfs="no"
                NFS_EXPORT_DIR=$(ask "Каталог экспорта NFS" "${RAID_MOUNT}/nfs")
                HQ_CLI_NET=$(ask_cidr "Разрешённая подсеть HQ-CLI (CIDR)" "$HQ_CLI_NET")
                NFS_EXPORT_OPTS=$(ask "Опции экспорта NFS (с insecure для проводника)" "$NFS_EXPORT_OPTS")
                if apt_install nfs-server nfs-utils rpcbind; then
                    chmod 755 "$RAID_MOUNT" 2>/dev/null || true
                    mkdir -p "$NFS_EXPORT_DIR" && chmod 777 "$NFS_EXPORT_DIR"
                    touch /etc/exports; sed -i "\|^${NFS_EXPORT_DIR}[[:space:]]|d" /etc/exports
                    echo "${NFS_EXPORT_DIR} ${HQ_CLI_NET}(${NFS_EXPORT_OPTS})" >> /etc/exports; hist "nano /etc/exports"
                    control rpcbind server 2>/dev/null || true
                    systemctl enable --now rpcbind nfs-server >/dev/null 2>&1 || true
                    exportfs -arv; systemctl restart nfs-server; hist "exportfs -arv && systemctl enable --now nfs-server"
                    exportfs -s 2>/dev/null | grep -qF "$NFS_EXPORT_DIR" && st_nfs="yes" || err "Экспорт $NFS_EXPORT_DIR отсутствует"
                fi
            fi
        fi

        # 4.4 Chrony (Задание 4)
        if [ "$sub" = "0" ] || [ "$sub" = "5" ]; then
            set_ctx "HQ-SRV"
            if [ "$sub" = "5" ] || [ "$(ask_yn "Настроить chrony-клиент на HQ-SRV (Задание 4)? (д/н)" "д")" = "y" ]; then
                ISP_NTP_IP=$(ask_ip "IP NTP-сервера ISP" "$ISP_NTP_IP")
                setup_chrony_client "$ISP_NTP_IP" && st_chrony="yes" || st_chrony="no"
            fi
        fi

        # 4.5 Веб-приложение (Задание 7)
        if [ "$sub" = "0" ] || [ "$sub" = "6" ]; then
            set_ctx "HQ-SRV:WEB"
            if systemctl is-active --quiet httpd2 2>/dev/null && [ -f "${WEB_ROOT}/index.php" ] && \
               curl -fsS -m 3 "http://127.0.0.1:${WEB_PORT}/" >/dev/null 2>&1; then
                log "[SKIP] Веб-приложение Apache2 + MariaDB уже развёрнуто и отвечает."
                st_web="yes"
            elif [ "$sub" = "6" ] || [ "$(ask_yn "Развернуть веб-приложение из Additional.iso (Задание 7)? (д/н)" "д")" = "y" ]; then
                # Проверка конфликта порта 80
                if systemctl is-active --quiet nginx 2>/dev/null; then
                    warn "Останавливаю nginx на HQ-SRV во избежание конфликта с Apache2 на порту 80."
                    systemctl disable --now nginx 2>/dev/null || true
                fi
                st_web="no"
                if preflight_iso_check web; then
                    local web_src; web_src="$(dirname "$ISO_FOUND_INDEX")"
                    WEB_DB_NAME=$(ask "Имя БД" "$WEB_DB_NAME"); WEB_DB_USER=$(ask "Пользователь БД" "$WEB_DB_USER")
                    WEB_DB_PASS=$(ask_secret "Пароль БД ($WEB_DB_USER)" "$WEB_DB_PASS")
                    WEB_DB_HOST=$(ask "Хост БД" "$WEB_DB_HOST"); WEB_ROOT=$(ask "Корень сайта" "$WEB_ROOT"); WEB_PORT=$(ask_port "Порт Apache" "$WEB_PORT")

                    local wok=1 php_ok=0 ps
                    apt_install apache2 mariadb-server || wok=0
                    if [ "$wok" -eq 1 ]; then
                        for ps in "apache2-mod_php8.3 php8.3-mysqlnd-mysqli" "apache2-mod_php8.2 php8.2-mysqlnd-mysqli" "apache2-mod_php8.1 php8.1-mysqlnd-mysqli" "apache2-mod_php8 php8-mysqlnd-mysqli"; do
                            apt-get install -y $ps >/dev/null 2>&1 && { hist "apt-get install -y $ps"; php_ok=1; break; }
                        done
                        [ "$php_ok" -eq 0 ] && { err "Не удалось установить mod_php8"; wok=0; }
                    fi
                    [ "$wok" -eq 1 ] && { ensure_mariadb_running || wok=0; }

                    if [ "$wok" -eq 1 ]; then
                        local sp="${WEB_DB_PASS//\'/\'\'}"
                        mariadb "${MDB_CONN_ARGS[@]}" <<SQL
CREATE DATABASE IF NOT EXISTS \`${WEB_DB_NAME}\`;
CREATE USER IF NOT EXISTS '${WEB_DB_USER}'@'${WEB_DB_HOST}' IDENTIFIED BY '${sp}';
ALTER USER '${WEB_DB_USER}'@'${WEB_DB_HOST}' IDENTIFIED BY '${sp}';
GRANT ALL PRIVILEGES ON \`${WEB_DB_NAME}\`.* TO '${WEB_DB_USER}'@'${WEB_DB_HOST}';
CREATE USER IF NOT EXISTS '${WEB_DB_USER}'@'127.0.0.1' IDENTIFIED BY '${sp}';
ALTER USER '${WEB_DB_USER}'@'127.0.0.1' IDENTIFIED BY '${sp}';
GRANT ALL PRIVILEGES ON \`${WEB_DB_NAME}\`.* TO '${WEB_DB_USER}'@'127.0.0.1';
FLUSH PRIVILEGES;
SQL
                        local cdump; cdump="$(mktemp /tmp/mod2_dump_XXXXXX.sql)"
                        sed -E -e '1s/^\xEF\xBB\xBF//' -e 's/\r$//' -e '/^[[:space:]]*CREATE[[:space:]]+DATABASE[[:space:]]+/Id' -e '/^[[:space:]]*USE[[:space:]]+`?[a-zA-Z0-9_-]+`?[[:space:]]*;/Id' "$ISO_FOUND_DUMP" > "$cdump"
                        mariadb "${MDB_CONN_ARGS[@]}" "$WEB_DB_NAME" < "$cdump" || err "Ошибка импорта SQL"
                        command rm -f "$cdump"; hist "mariadb -u root $WEB_DB_NAME < $ISO_FOUND_DUMP"
                        local tc; tc="$(mariadb "${MDB_CONN_ARGS[@]}" -Nse "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='${WEB_DB_NAME}';" 2>/dev/null || echo 0)"
                        [[ "$tc" =~ ^[0-9]+$ ]] && [ "$tc" -gt 0 ] && log "БД '${WEB_DB_NAME}': таблиц = $tc" || { err "БД '${WEB_DB_NAME}' пуста (таблиц: $tc)"; wok=0; }
                    fi

                    if [ "$wok" -eq 1 ]; then
                        mkdir -p "$WEB_ROOT"; command rm -f "${WEB_ROOT}/index.html"
                        local wf; while read -r wf; do [ -f "$wf" ] && command cp -f "$wf" "${WEB_ROOT}/"; done < <(find "$web_src" -maxdepth 1 -type f ! -iname '*.sq*')
                        command cp -f "$ISO_FOUND_INDEX" "${WEB_ROOT}/index.php"
                        [ -n "$ISO_FOUND_LOGO" ] && command cp -f "$ISO_FOUND_LOGO" "${WEB_ROOT}/logo.png"
                        chmod 644 "${WEB_ROOT}/"* 2>/dev/null || true
                        command cp -f "${WEB_ROOT}/index.php" "${WEB_ROOT}/index.php.bak"
                        local py_out chg
                        py_out="$(python3 - "${WEB_ROOT}/index.php" "$WEB_DB_HOST" "$WEB_DB_NAME" "$WEB_DB_USER" "$WEB_DB_PASS" <<'PYEOF'
import re, sys
p, h, d, u, pw = sys.argv[1:6]
txt = open(p, 'r', encoding='utf-8', errors='replace').read()
sq = lambda v: "'" + v.replace("\\", "\\\\").replace("'", "\\'") + "'"
pats = [
    (r"(?m)^([ \t]*\$(?:servername|server|host|db_?host)[ \t]*=[ \t]*)(['\"]).*?\2([ \t]*;)", sq(h)),
    (r"(?m)^([ \t]*\$(?:dbname|db_?name|database)[ \t]*=[ \t]*)(['\"]).*?\2([ \t]*;)", sq(d)),
    (r"(?m)^([ \t]*\$(?:username|user|db_?user)[ \t]*=[ \t]*)(['\"]).*?\2([ \t]*;)", sq(u)),
    (r"(?m)^([ \t]*\$(?:password|pass|db_?pass)[ \t]*=[ \t]*)(['\"]).*?\2([ \t]*;)", sq(pw)),
]
c = 0
for pat, val in pats:
    txt, n = re.subn(pat, lambda m: m.group(1) + val + m.group(3), txt); c += n
open(p, 'w', encoding='utf-8').write(txt)
print(f"CHANGED={c}")
PYEOF
)"
                        hist "nano ${WEB_ROOT}/index.php"
                        chg="$(awk -F'=' '/^CHANGED=/{print $2}' <<< "$py_out")"
                        [[ "$chg" =~ ^[0-9]+$ ]] && [ "$chg" -gt 0 ] || { err "Не обновлены параметры в index.php"; wok=0; }
                    fi

                    if [ "$wok" -eq 1 ]; then
                        systemctl enable --now httpd2 >/dev/null 2>&1 || true; systemctl restart httpd2 >/dev/null 2>&1 || true
                        hist "systemctl enable --now httpd2 && systemctl restart httpd2"; sleep 1
                        [ -f "${WEB_ROOT}/index.php" ] && curl -fsS -m 5 "http://127.0.0.1:${WEB_PORT}/" >/dev/null 2>&1 && st_web="yes" || err "Apache2 не отвечает"
                    fi
                fi
            fi
        fi

        save_profile; flush_clean_history
        print_summary "HQ-SRV" "SSH=${st_ssh}" "SRV=${st_srv}" "RAID=${st_raid}" "NFS=${st_nfs}" "chrony=${st_chrony}" "web=${st_web}"
    }

    # --- 5. BR-SRV ---
    setup_br_srv() {
        local sub="${1:-0}"
        set_ctx "BR-SRV"; fix_boot_hang
        local st_ssh="skip" st_samba="skip" st_chrony="skip" st_docker="skip" st_ansible="skip"

        if [ "$sub" = "0" ] || [ "$sub" = "1" ]; then
            ensure_local_ssh_access "BR-SRV"; case $? in 0) st_ssh="yes" ;; 1) st_ssh="no" ;; esac
        fi

        if [ "$sub" != "1" ]; then
            DOMAIN=$(ask_domain "Домен AD" "$DOMAIN"); AD_REALM="${DOMAIN^^}"
            AD_DOMAIN=$(ask "NetBIOS имя (Workgroup)" "$AD_DOMAIN")
            DC_SHORT="$(hostname -s 2>/dev/null || echo "$DC_SHORT")"
            HQ_SRV_IP=$(ask_ip "IP HQ-SRV (DNS-форвардер)" "$HQ_SRV_IP")
        fi

        # 5.1 Samba DC
        if [ "$sub" = "0" ] || [ "$sub" = "2" ]; then
            set_ctx "BR-SRV:SAMBA"
            if [ "$sub" = "2" ] || [ "$(ask_yn "Настроить Samba DC (политика паролей, группа, пользователи)? (д/н)" "д")" = "y" ]; then
                st_samba="no"; local sr=1
                if [ ! -f /var/lib/samba/private/sam.ldb ]; then
                    warn "sam.ldb не найден."
                    if [ "$(ask_yn "ВНИМАНИЕ: provision УНИЧТОЖИТ /etc/samba/smb.conf и /var/lib/samba! Продолжить? (д/н)" "н")" = "y" ]; then
                        AD_ADMIN_PASS=$(ask_secret "Пароль $AD_ADMIN_USER" "$AD_ADMIN_PASS")
                        hostnamectl set-hostname "${DC_SHORT}.${DOMAIN}"; echo "nameserver ${HQ_SRV_IP}" > /etc/resolv.conf
                        if apt_install task-samba-dc; then
                            systemctl stop samba smb nmb winbind bind named systemd-resolved 2>/dev/null || true
                            command rm -f /etc/samba/smb.conf; command rm -rf /var/lib/samba /var/cache/samba; mkdir -p /var/lib/samba/sysvol
                            if samba-tool domain provision --use-rfc2307 --realm="$AD_REALM" --domain="$AD_DOMAIN" --adminpass="$AD_ADMIN_PASS" --dns-backend=SAMBA_INTERNAL --server-role=dc --option="dns forwarder = ${HQ_SRV_IP}"; then
                                command cp -f /var/lib/samba/private/krb5.conf /etc/krb5.conf
                                apply_etcnet_dns "127.0.0.1" "$HQ_SRV_IP" ""
                                systemctl enable --now samba; sleep 3
                                hist "samba-tool domain provision --use-rfc2307 --interactive && systemctl enable --now samba"
                            else err "Ошибка provision"; sr=0; fi
                        else sr=0; fi
                    else sr=0; fi
                else
                    if [ -f /etc/samba/smb.conf ]; then
                        grep -Eq '^[[:space:]]*dns forwarder' /etc/samba/smb.conf \
                            && sed -i -E "s/^[[:space:]]*dns forwarder.*/\tdns forwarder = ${HQ_SRV_IP}/" /etc/samba/smb.conf \
                            || sed -i "/\[global\]/a \\\tdns forwarder = ${HQ_SRV_IP}" /etc/samba/smb.conf
                    fi
                    systemctl stop bind named systemd-resolved 2>/dev/null || true
                    systemctl enable --now samba 2>/dev/null || true; systemctl restart samba 2>/dev/null || true; sleep 2
                fi

                if [ "$sr" -eq 1 ] && [ -f /var/lib/samba/private/sam.ldb ]; then
                    PWD_MIN_LEN=$(ask_int_range "Мин. длина пароля" "$PWD_MIN_LEN" 1 64)
                    PWD_LOCKOUT_THRESHOLD=$(ask_int_range "Порог блокировки" "$PWD_LOCKOUT_THRESHOLD" 0 100)
                    PWD_LOCKOUT_DURATION=$(ask_int_range "Время блокировки (мин)" "$PWD_LOCKOUT_DURATION" 1 1440)
                    PWD_LOCKOUT_RESET=$(ask_int_range "Сброс счётчика (мин)" "$PWD_LOCKOUT_RESET" 1 1440)
                    HQ_GROUP=$(ask "Имя группы AD" "$HQ_GROUP")
                    HQ_USER_PREFIX=$(ask "Префикс пользователей" "$HQ_USER_PREFIX")
                    HQ_USER_START=$(ask_int_range "Начальный номер" "$HQ_USER_START" 0 1000)
                    HQ_USER_COUNT=$(ask_int_range "Количество пользователей" "$HQ_USER_COUNT" 1 100)
                    HQ_USER_PASS=$(ask_secret "Пароль пользователей" "$HQ_USER_PASS")

                    samba-tool domain passwordsettings set --min-pwd-length="$PWD_MIN_LEN" --account-lockout-threshold="$PWD_LOCKOUT_THRESHOLD" --account-lockout-duration="$PWD_LOCKOUT_DURATION" --reset-account-lockout-after="$PWD_LOCKOUT_RESET" || err "Ошибка политики паролей"
                    samba-tool group list 2>/dev/null | grep -qx "$HQ_GROUP" || samba-tool group add "$HQ_GROUP"
                    hist "samba-tool group add $HQ_GROUP"

                    local idx="$HQ_USER_START" end_i=$((HQ_USER_START+HQ_USER_COUNT-1)) un
                    while [ "$idx" -le "$end_i" ]; do
                        un="${HQ_USER_PREFIX}${idx}"
                        samba-tool user show "$un" >/dev/null 2>&1 || { samba-tool user create "$un" "$HQ_USER_PASS" || err "Не создан $un"; hist "samba-tool user create $un"; }
                        samba-tool user enable "$un" >/dev/null 2>&1 || true
                        samba-tool user setexpiry "$un" --noexpiry >/dev/null 2>&1 || true
                        samba-tool group addmembers "$HQ_GROUP" "$un" >/dev/null 2>&1 || true
                        idx=$((idx+1))
                    done

                    apply_etcnet_dns "127.0.0.1" "$HQ_SRV_IP" ""
                    host -t A "hq-srv.${DOMAIN}" 127.0.0.1 >/dev/null 2>&1 || samba-tool dns add 127.0.0.1 "$DOMAIN" hq-srv A "$HQ_SRV_IP" -U "${AD_ADMIN_USER}%${AD_ADMIN_PASS}" >/dev/null 2>&1 || true

                    local mems; mems="$(samba-tool group listmembers "$HQ_GROUP" 2>/dev/null || true)"
                    local -a miss=()
                    idx="$HQ_USER_START"
                    while [ "$idx" -le "$end_i" ]; do un="${HQ_USER_PREFIX}${idx}"; grep -qx "$un" <<< "$mems" || miss+=("$un"); idx=$((idx+1)); done
                    [ "${#miss[@]}" -eq 0 ] && { log "Пользователи подтверждены в '$HQ_GROUP'"; st_samba="yes"; } || err "Отсутствуют в '$HQ_GROUP': ${miss[*]}"
                fi
            fi
        fi

        # 5.2 Chrony
        if [ "$sub" = "0" ] || [ "$sub" = "3" ]; then
            set_ctx "BR-SRV"
            if [ "$sub" = "3" ] || [ "$(ask_yn "Настроить chrony-клиент на BR-SRV (Задание 4)? (д/н)" "д")" = "y" ]; then
                ISP_NTP_IP=$(ask_ip "IP NTP-сервера ISP" "$ISP_NTP_IP")
                setup_chrony_client "$ISP_NTP_IP" && st_chrony="yes" || st_chrony="no"
            fi
        fi

        # 5.3 Docker (Задание 6 + полный fallback генерации compose.yaml)
        if [ "$sub" = "0" ] || [ "$sub" = "4" ]; then
            set_ctx "BR-SRV:DOCKER"
            if curl -fsS -m 3 "http://127.0.0.1:${DOCKER_PORT}" >/dev/null 2>&1 && \
               docker ps --format '{{.Names}}' 2>/dev/null | grep -q .; then
                log "[SKIP] Docker-приложение уже запущено и отвечает на порту ${DOCKER_PORT}."
                st_docker="yes"
            elif [ "$sub" = "4" ] || [ "$(ask_yn "Развернуть Docker-приложение из Additional.iso (Задание 6)? (д/н)" "д")" = "y" ]; then
                st_docker="no"
                if preflight_iso_check docker; then
                    DOCKER_PROJECT=$(ask "Имя проекта Docker" "$DOCKER_PROJECT")
                    DOCKER_DIR=$(ask "Каталог Docker" "/root/${DOCKER_PROJECT}")
                    DOCKER_PORT=$(ask_port "Внешний порт приложения" "$DOCKER_PORT")
                    local dok=1; local -a limgs=()
                    apt_install docker-engine docker-compose-v2 || dok=0
                    [ "$dok" -eq 1 ] && { systemctl enable --now docker || dok=0; hist "systemctl enable --now docker"; }
                    if [ "$dok" -eq 1 ]; then
                        mkdir -p "$DOCKER_DIR"; [ -d "${ISO_MOUNT}/docker" ] && command cp -a "${ISO_MOUNT}/docker/." "$DOCKER_DIR/"
                        local -a ftars=(); local tf lo iname
                        mapfile -t ftars < <(find "$ISO_MOUNT" -maxdepth 6 -type f \( -iname '*.tar' -o -iname '*.tar.gz' -o -iname '*.tgz' -o -iname '*.ta' \) 2>/dev/null)
                        for tf in "${ftars[@]}"; do
                            if lo="$(docker load -i "$tf" 2>&1)"; then
                                echo "$lo"; iname="$(awk '/Loaded image:/{print $3}' <<< "$lo")"; [ -n "$iname" ] && limgs+=("$iname")
                                hist "docker load -i $(basename "$tf")"
                            else err "Ошибка docker load $tf"; dok=0; break; fi
                        done
                    fi

                    if [ "$dok" -eq 1 ]; then
                        if [ -n "$ISO_FOUND_COMPOSE" ] && [ -f "$ISO_FOUND_COMPOSE" ]; then
                            command cp -f "$ISO_FOUND_COMPOSE" "${DOCKER_DIR}/compose.yaml"; hist "cp $ISO_FOUND_COMPOSE ${DOCKER_DIR}/compose.yaml"
                        elif [ "$ISO_ALLOW_AUTOGEN_COMPOSE" -eq 1 ]; then
                            local img_s="" img_d="" im
                            if [ "${#limgs[@]}" -gt 0 ]; then
                                for im in "${limgs[@]}"; do
                                    case "${im,,}" in *maria*|*mysql*|*postgres*) [ -z "$img_d" ] && img_d="$im" ;; *) img_s="$im" ;; esac
                                done
                            fi
                            docker images
                            img_s=$(ask "Образ веб-приложения" "${img_s:-site:latest}")
                            local smeta iprt="80" acfg ddbt="postgres" dp
                            smeta="$(docker image inspect "$img_s" --format 'PORTS={{json .Config.ExposedPorts}} CMD={{json .Config.Cmd}}' 2>/dev/null || true)"
                            dp="$(docker image inspect "$img_s" --format '{{range $k,$v := .Config.ExposedPorts}}{{$k}} {{end}}' 2>/dev/null | awk '{sub(/\/.*/,"",$1); print $1}' || true)"
                            [[ "$dp" =~ ^[0-9]+$ ]] && iprt="$dp" || { grep -qi 'uvicorn\|fastapi\|8000' <<< "$smeta" && iprt="8000"; }

                            acfg="$(docker run --rm --entrypoint sh "$img_s" -c 'for p in /app/app/core/config/db.py /app/app/core/config/settings.py /app/config.py; do [ -f "$p" ] && echo "=== $p ===" && cat "$p"; done' 2>/dev/null || true)"
                            if [ -n "$acfg" ]; then
                                info "Конфиг БД из $img_s:"
                                printf '%s\n' "$acfg" | grep -nE '===|DB_TYPE|==|postgres|mariadb|mysql|8000' | head -n 20 || true
                                local parsed_dbt=""
                                parsed_dbt="$(python3 -c '
import re, sys
txt = sys.stdin.read()
for m in re.finditer(r"DB_TYPE[^=\n]*==\s*[\x27\"]([a-zA-Z0-9_-]+)[\x27\"]", txt):
    print(m.group(1)); break
' <<< "$acfg" 2>/dev/null || true)"
                                if [ -n "$parsed_dbt" ]; then ddbt="$parsed_dbt"
                                elif grep -qi "['\"]postgres['\"]" <<< "$acfg"; then ddbt="postgres"
                                elif grep -qi "['\"]postgresql['\"]" <<< "$acfg"; then ddbt="postgresql"
                                elif grep -qi "['\"]mariadb['\"]" <<< "$acfg"; then ddbt="mariadb"
                                elif grep -qi "['\"]mysql['\"]" <<< "$acfg"; then ddbt="mysql"
                                fi
                                [ "$iprt" = "80" ] && grep -q '8000' <<< "$acfg" && iprt="8000"
                            fi

                            iprt=$(ask_port "Внутренний порт контейнера (для Uvicorn обычно 8000)" "$iprt")
                            local dbt dpw dbp="3306"
                            dbt=$(ask "DB_TYPE для $img_s (postgres / postgresql / mariadb / mysql)" "$ddbt")
                            if [[ "${dbt,,}" == *postgres* ]]; then
                                dbp="5432"; if [ "${#limgs[@]}" -gt 0 ]; then for im in "${limgs[@]}"; do [[ "${im,,}" == *postgres* ]] && img_d="$im"; done; fi
                            else
                                if [ "${#limgs[@]}" -gt 0 ]; then for im in "${limgs[@]}"; do [[ "${im,,}" == *maria* || "${im,,}" == *mysql* ]] && img_d="$im"; done; fi
                            fi
                            img_d=$(ask "Образ БД (пусто = без БД)" "${img_d:-}")
                            DOCKER_DB_NAME=$(ask "Имя БД Docker" "$DOCKER_DB_NAME"); DOCKER_DB_USER=$(ask "Юзер БД Docker" "$DOCKER_DB_USER")
                            dpw=$(ask_secret "Пароль БД Docker" "$WEB_DB_PASS")

                            if [[ "${img_d,,}" == *postgres* ]]; then
                                cat > "${DOCKER_DIR}/compose.yaml" <<EOF
services:
  db:
    image: ${img_d}
    restart: unless-stopped
    environment:
      POSTGRES_DB: ${DOCKER_DB_NAME}
      POSTGRES_USER: ${DOCKER_DB_USER}
      POSTGRES_PASSWORD: ${dpw}
    volumes: [db_data:/var/lib/postgresql/data]
  site:
    image: ${img_s}
    restart: unless-stopped
    depends_on: [db]
    environment:
      DB_TYPE: ${dbt}
      DB_HOST: db
      DB_PORT: "${dbp}"
      DB_NAME: ${DOCKER_DB_NAME}
      DB_USER: ${DOCKER_DB_USER}
      DB_PASS: ${dpw}
      DB_PASSWORD: ${dpw}
      POSTGRES_HOST: db
      POSTGRES_PORT: "${dbp}"
      POSTGRES_DB: ${DOCKER_DB_NAME}
      POSTGRES_USER: ${DOCKER_DB_USER}
      POSTGRES_PASSWORD: ${dpw}
    ports: ["${DOCKER_PORT}:${iprt}"]
volumes: {db_data: {}}
EOF
                            elif [ -n "$img_d" ]; then
                                cat > "${DOCKER_DIR}/compose.yaml" <<EOF
services:
  db:
    image: ${img_d}
    restart: unless-stopped
    environment:
      MARIADB_ROOT_PASSWORD: ${dpw}
      MARIADB_DATABASE: ${DOCKER_DB_NAME}
      MARIADB_USER: ${DOCKER_DB_USER}
      MARIADB_PASSWORD: ${dpw}
    volumes: [db_data:/var/lib/mysql]
  site:
    image: ${img_s}
    restart: unless-stopped
    depends_on: [db]
    environment:
      DB_TYPE: ${dbt}
      DB_HOST: db
      DB_PORT: "${dbp}"
      DB_NAME: ${DOCKER_DB_NAME}
      DB_USER: ${DOCKER_DB_USER}
      DB_PASS: ${dpw}
      DB_PASSWORD: ${dpw}
    ports: ["${DOCKER_PORT}:${iprt}"]
volumes: {db_data: {}}
EOF
                            else
                                printf 'services:\n  site:\n    image: %s\n    restart: unless-stopped\n    ports: ["%s:%s"]\n' "$img_s" "$DOCKER_PORT" "$iprt" > "${DOCKER_DIR}/compose.yaml"
                            fi
                            hist "nano ${DOCKER_DIR}/compose.yaml"
                        else dok=0; fi
                    fi

                    if [ "$dok" -eq 1 ]; then
                        local -a rimgs=(); local im
                        mapfile -t rimgs < <(awk '/^[[:space:]]*image:[[:space:]]*/{sub(/^[[:space:]]*image:[[:space:]]*/,""); sub(/[[:space:]]+#.*$/,""); gsub(/^["'\'']|["'\'']$/,""); gsub(/[[:space:]]+$/,""); if(length>0) print}' "${DOCKER_DIR}/compose.yaml")
                        for im in "${rimgs[@]}"; do docker image inspect "$im" >/dev/null 2>&1 || { err "Нет образа '$im'"; dok=0; }; done
                    fi

                    if [ "$dok" -eq 1 ]; then
                        if (cd "$DOCKER_DIR" && docker compose -f compose.yaml -p "$DOCKER_PROJECT" up -d --force-recreate); then
                            hist "cd $DOCKER_DIR && docker compose -p $DOCKER_PROJECT up -d"
                            local ws=0 cok=0 pok=0 es rs bad_s retried_dbt=0
                            while [ "$ws" -lt 24 ]; do
                                es="$(cd "$DOCKER_DIR" && docker compose -f compose.yaml -p "$DOCKER_PROJECT" config --services 2>/dev/null | sort)"
                                rs="$(cd "$DOCKER_DIR" && docker compose -f compose.yaml -p "$DOCKER_PROJECT" ps --status running --services 2>/dev/null | sort)"
                                bad_s="$(cd "$DOCKER_DIR" && docker compose -f compose.yaml -p "$DOCKER_PROJECT" ps --format '{{.State}}' 2>/dev/null | grep -vi '^running$' || true)"
                                [ -n "$es" ] && [ "$es" = "$rs" ] && [ -z "$bad_s" ] && pok=1 || pok=0
                                curl -fsS -m 3 "http://127.0.0.1:${DOCKER_PORT}" >/dev/null 2>&1 && cok=1 || cok=0
                                [ "$pok" -eq 1 ] && [ "$cok" -eq 1 ] && break

                                if [ "$retried_dbt" -eq 0 ] && [ "$ws" -ge 6 ] && [ "$cok" -eq 0 ]; then
                                    local dlogs; dlogs="$(cd "$DOCKER_DIR" && docker compose -f compose.yaml -p "$DOCKER_PROJECT" logs --tail 25 2>&1 || true)"
                                    if grep -qi 'Unsupported DB_TYPE' <<< "$dlogs"; then
                                        retried_dbt=1
                                        local cur_t alt_t=""
                                        cur_t="$(awk '/DB_TYPE:/{print $2; exit}' "${DOCKER_DIR}/compose.yaml" | tr -d "\"'")"
                                        case "${cur_t,,}" in
                                            postgresql) alt_t="postgres" ;; postgres) alt_t="postgresql" ;;
                                            mariadb)    alt_t="mysql" ;;    mysql)    alt_t="mariadb" ;;
                                        esac
                                        if [ -n "$alt_t" ]; then
                                            warn "Обнаружено 'Unsupported DB_TYPE' (${cur_t}) — переключаю на DB_TYPE=${alt_t}..."
                                            sed -i -E "s/^([[:space:]]*DB_TYPE:[[:space:]]*).*/\1${alt_t}/" "${DOCKER_DIR}/compose.yaml"
                                            (cd "$DOCKER_DIR" && docker compose -f compose.yaml -p "$DOCKER_PROJECT" up -d --force-recreate) >/dev/null 2>&1 || true
                                        fi
                                    fi
                                fi
                                sleep 2; ws=$((ws+2))
                            done

                            if [ "$pok" -eq 1 ] && [ "$cok" -eq 0 ]; then
                                local lp; lp="$(cd "$DOCKER_DIR" && docker compose -f compose.yaml -p "$DOCKER_PROJECT" logs --tail 40 2>/dev/null | grep -oE 'http://0\.0\.0\.0:[0-9]+' | tail -n 1 | awk -F':' '{print $NF}' || true)"
                                if [ -n "$lp" ] && validate_port "$lp" && ! grep -q "${DOCKER_PORT}:${lp}" "${DOCKER_DIR}/compose.yaml"; then
                                    warn "Найден реальный порт приложения ${lp} — обновляю проброс ${DOCKER_PORT}:${lp}..."
                                    sed -i -E "s/([\"']?${DOCKER_PORT}):[0-9]+([\"']?)/\1:${lp}\2/g" "${DOCKER_DIR}/compose.yaml"
                                    (cd "$DOCKER_DIR" && docker compose -f compose.yaml -p "$DOCKER_PROJECT" up -d --force-recreate) >/dev/null 2>&1 || true
                                    sleep 4; curl -fsS -m 3 "http://127.0.0.1:${DOCKER_PORT}" >/dev/null 2>&1 && cok=1 || cok=0
                                fi
                            fi

                            (cd "$DOCKER_DIR" && docker compose -f compose.yaml -p "$DOCKER_PROJECT" ps)
                            [ "$pok" -eq 1 ] && [ "$cok" -eq 1 ] && st_docker="yes" || { err "Docker FAIL: up=${pok}, curl=${cok}"; (cd "$DOCKER_DIR" && docker compose -f compose.yaml -p "$DOCKER_PROJECT" logs --tail 20) || true; }
                        else err "Ошибка docker compose up"; fi
                    fi
                fi
            fi
        fi

        # 5.4 Ansible (Задание 5)
        if [ "$sub" = "0" ] || [ "$sub" = "5" ]; then
            set_ctx "BR-SRV:ANSIBLE"
            if [ "$sub" = "5" ] || [ "$(ask_yn "Настроить Ansible (Задание 5)? (д/н)" "д")" = "y" ]; then
                st_ansible="no"
                ANSIBLE_DIR=$(ask "Каталог Ansible" "$ANSIBLE_DIR"); ANSIBLE_KEY=$(ask "SSH-ключ Ansible" "$ANSIBLE_KEY")
                HQ_RTR_EXT_IP="$(resolve_host_ip "hq-rtr" "$HQ_RTR_EXT_IP")"; BR_RTR_EXT_IP="$(resolve_host_ip "br-rtr" "$BR_RTR_EXT_IP")"

                HQ_SRV_IP=$(ask_ip "IP HQ-SRV" "$HQ_SRV_IP"); SSH_PORT_HQ_SRV="$(probe_ssh_port "$HQ_SRV_IP" "$SSH_PORT_HQ_SRV")"
                USER_HQ_SRV=$(ask "SSH-юзер HQ-SRV" "$USER_HQ_SRV"); SSH_PORT_HQ_SRV=$(ask_port "SSH-порт HQ-SRV" "$SSH_PORT_HQ_SRV")

                HQ_CLI_IP=$(ask_ip "IP HQ-CLI" "$HQ_CLI_IP"); SSH_PORT_HQ_CLI="$(probe_ssh_port "$HQ_CLI_IP" "22")"
                USER_HQ_CLI=$(ask "SSH-юзер HQ-CLI" "$USER_HQ_CLI"); SSH_PORT_HQ_CLI=$(ask_port "SSH-порт HQ-CLI" "$SSH_PORT_HQ_CLI")

                HQ_RTR_EXT_IP=$(ask_ip "IP HQ-RTR" "$HQ_RTR_EXT_IP"); SSH_PORT_HQ_RTR="$(probe_ssh_port "$HQ_RTR_EXT_IP" "22")"
                USER_HQ_RTR=$(ask "SSH-юзер HQ-RTR" "$USER_HQ_RTR"); SSH_PORT_HQ_RTR=$(ask_port "SSH-порт HQ-RTR (22)" "$SSH_PORT_HQ_RTR")

                BR_RTR_EXT_IP=$(ask_ip "IP BR-RTR" "$BR_RTR_EXT_IP"); SSH_PORT_BR_RTR="$(probe_ssh_port "$BR_RTR_EXT_IP" "22")"
                USER_BR_RTR=$(ask "SSH-юзер BR-RTR" "$USER_BR_RTR"); SSH_PORT_BR_RTR=$(ask_port "SSH-порт BR-RTR (22)" "$SSH_PORT_BR_RTR")

                local -a inv=(
                    "servers|hq-srv|${HQ_SRV_IP}|${USER_HQ_SRV}|${SSH_PORT_HQ_SRV}"
                    "clients|hq-cli|${HQ_CLI_IP}|${USER_HQ_CLI}|${SSH_PORT_HQ_CLI}"
                    "routers|hq-rtr|${HQ_RTR_EXT_IP}|${USER_HQ_RTR}|${SSH_PORT_HQ_RTR}"
                    "routers|br-rtr|${BR_RTR_EXT_IP}|${USER_BR_RTR}|${SSH_PORT_BR_RTR}"
                )
                while [ "$(ask_yn "Добавить ещё узел в Ansible? (д/н)" "н")" = "y" ]; do
                    local eg ea ei eu ep
                    eg=$(ask "Группа" "other"); ea=$(ask "Имя" "br-fw"); ei=$(ask_ip "IP" "192.168.30.2")
                    ep="$(probe_ssh_port "$ei" "22")"; eu=$(ask "Юзер" "net_admin"); ep=$(ask_port "Порт" "$ep")
                    inv+=("${eg}|${ea}|${ei}|${eu}|${ep}")
                done

                if apt_install ansible openssh-clients sshpass; then
                    mkdir -p "$(dirname "$ANSIBLE_KEY")" "$ANSIBLE_DIR"; chmod 700 "$(dirname "$ANSIBLE_KEY")"
                    [ -f "$ANSIBLE_KEY" ] || { ssh-keygen -t ed25519 -f "$ANSIBLE_KEY" -N ""; hist "ssh-keygen -t ed25519 -f $ANSIBLE_KEY -N \"\""; }
                    cat > "${ANSIBLE_DIR}/ansible.cfg" <<EOF
[defaults]
inventory = ${ANSIBLE_DIR}/hosts
host_key_checking = False
interpreter_python = /usr/bin/python3
deprecation_warnings = False
[ssh_connection]
ssh_args = -o IdentitiesOnly=yes -o StrictHostKeyChecking=no
EOF
                    {
                        local grp line g a i u p
                        for grp in servers clients routers other; do
                            local hg=0
                            for line in "${inv[@]}"; do IFS='|' read -r g _ _ _ _ <<< "$line"; [ "$g" = "$grp" ] && hg=1; done
                            if [ "$hg" -eq 1 ]; then
                                echo "[${grp}]"
                                for line in "${inv[@]}"; do IFS='|' read -r g a i u p <<< "$line"; [ "$g" = "$grp" ] && echo "${a} ansible_host=${i} ansible_user=${u} ansible_port=${p}"; done
                                echo ""
                            fi
                        done
                        printf '[all:vars]\nansible_python_interpreter=/usr/bin/python3\nansible_ssh_private_key_file=%s\n' "$ANSIBLE_KEY"
                    } > "${ANSIBLE_DIR}/hosts"
                    hist "nano ${ANSIBLE_DIR}/hosts"

                    if [ "$(ask_yn "Разослать ключ ${ANSIBLE_KEY}.pub сейчас? (д/н)" "д")" = "y" ]; then
                        ANSIBLE_SSH_PASS=$(ask_secret "Основной SSH-пароль узлов" "$ANSIBLE_SSH_PASS")
                        local line g a i u p
                        for line in "${inv[@]}"; do
                            IFS='|' read -r g a i u p <<< "$line"
                            info "Ключ -> ${a} (${u}@${i}:${p})"
                            if ! sshpass -p "$ANSIBLE_SSH_PASS" ssh-copy-id -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5 -o IdentitiesOnly=yes -o PreferredAuthentications=password -o PubkeyAuthentication=no -i "${ANSIBLE_KEY}.pub" -p "$p" "${u}@${i}" 2>/dev/null; then
                                ssh-copy-id -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5 -o IdentitiesOnly=yes -o PreferredAuthentications=password -o PubkeyAuthentication=no -i "${ANSIBLE_KEY}.pub" -p "$p" "${u}@${i}" || err "Не доставлен ключ на ${a}"
                            fi
                            hist "ssh-copy-id -i ${ANSIBLE_KEY}.pub -p $p ${u}@${i}"
                        done
                    fi

                    local pout; pout="$(cd "$ANSIBLE_DIR" && ansible -o all -m ping 2>&1 || true)"
                    hist "cd $ANSIBLE_DIR && ansible all -m ping"; printf '%s\n' "$pout"
                    local -a fh=()
                    local line g a i u p
                    for line in "${inv[@]}"; do
                        IFS='|' read -r g a i u p <<< "$line"
                        grep -Eq "^${a}[[:space:]]*\|[[:space:]]*SUCCESS.*pong" <<< "$pout" || fh+=("${a}(${u}@${i}:${p})")
                    done
                    [ "${#fh[@]}" -eq 0 ] && st_ansible="yes" || err "Не ответили pong: ${fh[*]}"
                fi
            fi
        fi

        save_profile; flush_clean_history
        print_summary "BR-SRV" "SSH=${st_ssh}" "Samba=${st_samba}" "chrony=${st_chrony}" "docker=${st_docker}" "ansible=${st_ansible}"
    }

    # --- 6. Sudoers на HQ-CLI ---
    setup_hq_cli_sudo() {
        local standalone="${1:-1}" st_sudo="no"
        set_ctx "HQ-CLI:SUDO"
        HQ_GROUP=$(ask "Доменная группа для sudo" "$HQ_GROUP")
        local sample_u; sample_u=$(ask "Пример пользователя из '$HQ_GROUP'" "${HQ_USER_PREFIX}${HQ_USER_START}")
        SUDO_CMDS=$(ask "Разрешённые команды (через запятую)" "$SUDO_CMDS")
        SUDO_NOPASSWD=$(ask_yn "Разрешить без пароля (NOPASSWD)? (д/н)" "$SUDO_NOPASSWD")

        if ! id "$sample_u" >/dev/null 2>&1 || [ "$(su - "$sample_u" -c 'whoami' 2>/dev/null || true)" != "$sample_u" ]; then
            ensure_ad_daemon_ready "$sample_u" || true
        fi
        disable_krb5_popup
        control sudo public 2>/dev/null || true; hist "control sudo public"

        local hq_gid=""
        hq_gid="$(getent group "$HQ_GROUP" 2>/dev/null | cut -d: -f3 || true)"
        [ -z "$hq_gid" ] && hq_gid="$(getent group "${HQ_GROUP}@${DOMAIN}" 2>/dev/null | cut -d: -f3 || true)"
        if [ -z "$hq_gid" ] && id "$sample_u" >/dev/null 2>&1; then
            local pg ag g; pg="$(id -g "$sample_u")"; ag="$(id -G "$sample_u")"
            for g in $ag; do [ "$g" != "$pg" ] && { hq_gid="$g"; break; }; done
        fi
        if [ -z "$hq_gid" ]; then
            warn "GID группы '$HQ_GROUP' не найден."
            local mg; mg=$(ask "Ввести GID вручную (или Enter для выхода)" "")
            [ -z "$mg" ] && { [ "$standalone" -eq 1 ] && print_summary "HQ-CLI-SUDO" "sudo=no"; return 1; }
            hq_gid="$mg"
        fi

        local -a rcmds=(); local rc cc fp
        IFS=',' read -ra carr <<< "$SUDO_CMDS"
        for rc in "${carr[@]}"; do
            cc="$(echo "$rc" | xargs)"; [ -z "$cc" ] && continue
            if [[ "$cc" == /* ]]; then
                fp="$cc"
            else
                fp="$(type -P "$cc" 2>/dev/null || true)"
                [ -z "$fp" ] && [ -x "/usr/bin/${cc}" ] && fp="/usr/bin/${cc}"
                [ -z "$fp" ] && [ -x "/bin/${cc}" ] && fp="/bin/${cc}"
                [ -z "$fp" ] && fp="/usr/bin/${cc}"
            fi
            rcmds+=("$fp")
        done
        local cspec="" np="" idx=0 item
        for item in "${rcmds[@]}"; do
            [ "$idx" -eq 0 ] && cspec="$item" || cspec="${cspec}, ${item}"
            idx=$((idx+1))
        done
        [ "$SUDO_NOPASSWD" = "y" ] && np="NOPASSWD: "
        local sf="/etc/sudoers.d/hq_restricted"
        printf '%%#%s ALL=(root) %s%s\n' "$hq_gid" "$np" "$cspec" > "$sf"; chmod 0440 "$sf"; hist "EDITOR=nano visudo -f $sf"
        if visudo -cf "$sf"; then
            log "Применено ($sf):"; cat "$sf"; st_sudo="yes(GID=${hq_gid})"; save_profile
            if [ "$standalone" -eq 1 ]; then flush_clean_history; print_summary "HQ-CLI-SUDO" "sudo=${st_sudo}"; print_client_cheatsheet; fi
            return 0
        fi
        err "Ошибка синтаксиса $sf — файл удалён"; command rm -f "$sf"
        [ "$standalone" -eq 1 ] && print_summary "HQ-CLI-SUDO" "sudo=no"
        return 1
    }

    # --- 7. HQ-CLI ---
    setup_hq_cli() {
        local sub="${1:-0}"
        set_ctx "HQ-CLI"; fix_boot_hang
        local st_ssh="skip" st_chrony="skip" st_nfs="skip" st_browser="skip" st_ad="skip" st_sudo="skip"

        if [ "$sub" = "0" ] || [ "$sub" = "1" ]; then
            ensure_local_ssh_access "HQ-CLI"; case $? in 0) st_ssh="yes" ;; 1) st_ssh="no" ;; esac
        fi

        if [ "$sub" != "1" ]; then
            DOMAIN=$(ask_domain "Домен AD" "$DOMAIN"); AD_REALM="${DOMAIN^^}"
            AD_DOMAIN=$(ask "NetBIOS имя (Workgroup)" "$AD_DOMAIN")
            HQ_SRV_IP=$(ask_ip "IP HQ-SRV (DNS/NFS)" "$HQ_SRV_IP")
            BR_SRV_IP=$(ask_ip "IP BR-SRV (DC)" "$BR_SRV_IP")
            ISP_NTP_IP=$(ask_ip "IP ISP (NTP)" "$ISP_NTP_IP")
        fi

        if [ "$sub" = "0" ] || [ "$sub" = "2" ]; then
            if [ "$sub" = "2" ] || [ "$(ask_yn "Настроить chrony-клиент на HQ-CLI (Задание 4)? (д/н)" "д")" = "y" ]; then
                setup_chrony_client "$ISP_NTP_IP" && st_chrony="yes" || st_chrony="no"
            fi
        fi

        if [ "$sub" = "0" ] || [ "$sub" = "3" ]; then
            set_ctx "HQ-CLI:NFS"
            if mountpoint -q "$CLI_NFS_MOUNT" 2>/dev/null; then
                log "[SKIP] NFS уже смонтирован в $CLI_NFS_MOUNT."
                st_nfs="yes"
            elif [ "$sub" = "3" ] || [ "$(ask_yn "Настроить автомонтирование NFS и закладку nfs:// (Задание 3)? (д/н)" "д")" = "y" ]; then
                st_nfs="no"
                NFS_EXPORT_DIR=$(ask "Папка NFS на HQ-SRV" "$NFS_EXPORT_DIR")
                CLI_NFS_MOUNT=$(ask "Точка монтирования на HQ-CLI" "$CLI_NFS_MOUNT")
                if apt_install nfs-utils nfs-clients; then
                    apt-get install -y gvfs-backend-nfs gvfs-backends >/dev/null 2>&1 || apt-get install -y gvfs-nfs >/dev/null 2>&1 || true
                    mkdir -p "$CLI_NFS_MOUNT" && chmod 777 "$CLI_NFS_MOUNT"
                    sed -i "\|[[:space:]]${CLI_NFS_MOUNT}[[:space:]]|d" /etc/fstab
                    echo "${HQ_SRV_IP}:${NFS_EXPORT_DIR} ${CLI_NFS_MOUNT} nfs defaults,_netdev 0 0" >> /etc/fstab
                    hist "mkdir -p $CLI_NFS_MOUNT && nano /etc/fstab && mount -a"; mount -a || true

                    local bm="nfs://${HQ_SRV_IP}${NFS_EXPORT_DIR} NFS_HQ_SRV" uh
                    mkdir -p /etc/skel/.config/gtk-3.0; touch /etc/skel/.config/gtk-3.0/bookmarks
                    grep -qxF "$bm" /etc/skel/.config/gtk-3.0/bookmarks || echo "$bm" >> /etc/skel/.config/gtk-3.0/bookmarks
                    for uh in /home/*; do
                        [ -d "$uh" ] || continue
                        mkdir -p "${uh}/.config/gtk-3.0"; touch "${uh}/.config/gtk-3.0/bookmarks"
                        grep -qxF "$bm" "${uh}/.config/gtk-3.0/bookmarks" || echo "$bm" >> "${uh}/.config/gtk-3.0/bookmarks"
                        chown -R "$(stat -c '%u:%g' "$uh")" "${uh}/.config/gtk-3.0" 2>/dev/null || true
                    done
                    if mountpoint -q "$CLI_NFS_MOUNT" && touch "${CLI_NFS_MOUNT}/.rw_t" 2>/dev/null && command rm -f "${CLI_NFS_MOUNT}/.rw_t" 2>/dev/null; then
                        log "NFS смонтирован в $CLI_NFS_MOUNT (rw OK)"; st_nfs="yes(rw)"
                    else err "NFS не смонтирован или нет прав записи"; fi
                fi
            fi
        fi

        if [ "$sub" = "0" ] || [ "$sub" = "4" ]; then
            set_ctx "HQ-CLI:BROWSER"
            if is_browser_installed "$BROWSER_PKG"; then
                log "[SKIP] Браузер '$BROWSER_PKG' уже установлен."
                st_browser="yes"
            elif [ "$sub" = "4" ] || [ "$(ask_yn "Установить браузер на HQ-CLI (Задание 9)? (д/н)" "д")" = "y" ]; then
                st_browser="no"; BROWSER_PKG=$(ask "Пакет браузера" "$BROWSER_PKG")
                apt_install "$BROWSER_PKG" || apt_install yandex-browser-stable 2>/dev/null || true
                is_browser_installed "$BROWSER_PKG" && st_browser="yes" || err "Браузер '$BROWSER_PKG' не установлен"
            fi
        fi

        if [ "$sub" = "0" ] || [ "$sub" = "5" ]; then
            set_ctx "HQ-CLI:AD"
            if [ "$sub" = "5" ] || [ "$(ask_yn "Ввести HQ-CLI в домен $DOMAIN (Задание 1)? (д/н)" "д")" = "y" ]; then
                st_ad="no"
                local cname; cname="$(ask "Имя компьютера в домене" "$(hostname -s 2>/dev/null || echo hq-cli)")"
                AD_ADMIN_USER=$(ask "Админ домена" "$AD_ADMIN_USER"); AD_ADMIN_PASS=$(ask_secret "Пароль $AD_ADMIN_USER" "$AD_ADMIN_PASS")
                chronyc makestep >/dev/null 2>&1 || true

                local cdns="$HQ_SRV_IP" bdns="$BR_SRV_IP"
                if command -v host >/dev/null 2>&1; then
                    host -t SRV "_ldap._tcp.${DOMAIN}" "$HQ_SRV_IP" >/dev/null 2>&1 || { host -t SRV "_ldap._tcp.${DOMAIN}" "$BR_SRV_IP" >/dev/null 2>&1 && { cdns="$BR_SRV_IP"; bdns="$HQ_SRV_IP"; }; }
                fi
                apply_etcnet_dns "$cdns" "$bdns" ""
                grep -q "${DC_SHORT}.${DOMAIN}" /etc/hosts 2>/dev/null || echo "${BR_SRV_IP} ${DC_SHORT}.${DOMAIN} ${DC_SHORT}" >> /etc/hosts
                hostnamectl set-hostname "${cname}.${DOMAIN}" 2>/dev/null || true

                if apt_install task-auth-ad-sssd; then
                    if net ads testjoin >/dev/null 2>&1; then
                        log "Машина уже в домене (Join is OK)"; st_ad="yes"
                    else
                        local jout tout
                        jout="$(system-auth write ad "$DOMAIN" "$cname" "$AD_DOMAIN" "$AD_ADMIN_USER" "$AD_ADMIN_PASS" 2>&1 || true)"
                        hist "system-auth write ad $DOMAIN $cname $AD_DOMAIN $AD_ADMIN_USER '***'"
                        tout="$(net ads testjoin 2>&1 || true)"; hist "net ads testjoin"
                        if grep -qi "Join is OK" <<< "$tout"; then st_ad="yes"
                        else
                            mkdir -p /etc/samba
                            printf '[global]\n   workgroup = %s\n   realm = %s\n   security = ads\n   kerberos method = secrets and keytab\n' "$AD_DOMAIN" "$AD_REALM" > /etc/samba/smb.conf
                            net ads join -U "${AD_ADMIN_USER}%${AD_ADMIN_PASS}" -S "${DC_SHORT}.${DOMAIN}" || true
                            tout="$(net ads testjoin 2>&1 || true)"
                            grep -qi "Join is OK" <<< "$tout" && st_ad="yes" || { err "Ввод в домен FAIL: $tout"; err "$(tail -n 2 <<< "$jout")"; }
                        fi
                    fi
                    ensure_ad_daemon_ready "${HQ_USER_PREFIX}${HQ_USER_START}" || true
                    disable_krb5_popup
                fi

                save_profile
                if [ "$st_ad" = "yes" ] && [ "$sub" = "0" ]; then
                    if setup_hq_cli_sudo 0; then st_sudo="yes"
                    else
                        st_sudo="pending_reboot"
                        if [ "$(ask_yn "Перезагрузить HQ-CLI сейчас (после ребута запустите HQ-CLI-SUDO)? (д/н)" "д")" = "y" ]; then
                            flush_clean_history; print_summary "HQ-CLI" "SSH=${st_ssh}" "chrony=${st_chrony}" "NFS=${st_nfs}" "browser=${st_browser}" "AD=${st_ad}" "sudo=${st_sudo}"
                            print_client_cheatsheet; sync; sleep 2; reboot
                        fi
                    fi
                fi
            fi
        fi

        if [ "$sub" = "6" ]; then
            setup_hq_cli_sudo 0 && st_sudo="yes" || st_sudo="no"
        fi

        save_profile; flush_clean_history
        print_summary "HQ-CLI" "SSH=${st_ssh}" "chrony=${st_chrony}" "NFS=${st_nfs}" "browser=${st_browser}" "AD=${st_ad}" "sudo=${st_sudo}"
        print_client_cheatsheet
    }

    # --- Сервисные пункты ---
    show_parameters() {
        printf '\n\033[1;36m=== Текущие параметры ===\033[0m\n'
        echo "  AD:       DOMAIN=$DOMAIN | REALM=$AD_REALM | WG=$AD_DOMAIN | DC=$DC_SHORT | GRP=$HQ_GROUP | ${HQ_USER_PREFIX}${HQ_USER_START}..$((HQ_USER_START+HQ_USER_COUNT-1))"
        echo "  ISP/Auth: NTP=$ISP_NTP_IP (stratum=$ISP_STRATUM) | BasicAuth=$PROXY_AUTH_ENABLED ($PROXY_AUTH_USER)"
        echo "  RTR:      HQ-RTR=$HQ_RTR_EXT_IF/$HQ_RTR_EXT_IP (dnat:$HQ_RTR_DNAT_WEB_PORT) | BR-RTR=$BR_RTR_EXT_IF/$BR_RTR_EXT_IP (dnat:$BR_RTR_DNAT_DOCKER_PORT)"
        echo "  SRV/CLI:  HQ-SRV=$HQ_SRV_IP | BR-SRV=$BR_SRV_IP | HQ-CLI=$HQ_CLI_IP ($HQ_CLI_NET)"
        echo "  RAID/NFS: $RAID_DEV ($RAID_LEVEL/$RAID_FS)->$RAID_MOUNT | NFS=$NFS_EXPORT_DIR->$CLI_NFS_MOUNT"
        echo "  Web/Dock: Web=$WEB_DB_NAME/$WEB_DB_USER(:$WEB_PORT) | Docker=$DOCKER_PROJECT(:$DOCKER_PORT) | ISO=$ISO_DEV"
        echo ""
    }

    edit_parameters() {
        DOMAIN=$(ask_domain "Домен" "$DOMAIN"); AD_REALM="${DOMAIN^^}"; AD_DOMAIN=$(ask "Workgroup" "$AD_DOMAIN")
        ISP_NTP_IP=$(ask_ip "IP ISP NTP" "$ISP_NTP_IP"); HQ_RTR_EXT_IP=$(ask_ip "IP HQ-RTR" "$HQ_RTR_EXT_IP"); BR_RTR_EXT_IP=$(ask_ip "IP BR-RTR" "$BR_RTR_EXT_IP")
        HQ_SRV_IP=$(ask_ip "IP HQ-SRV" "$HQ_SRV_IP"); BR_SRV_IP=$(ask_ip "IP BR-SRV" "$BR_SRV_IP"); HQ_CLI_IP=$(ask_ip "IP HQ-CLI" "$HQ_CLI_IP")
        HQ_CLI_NET=$(ask_cidr "Подсеть HQ-CLI" "$HQ_CLI_NET")
        PROXY_AUTH_USER=$(ask "Логин Basic Auth (web.$DOMAIN)" "$PROXY_AUTH_USER"); PROXY_AUTH_PASS=$(ask_secret "Пароль Basic Auth" "$PROXY_AUTH_PASS")
        RAID_LEVEL=$(ask_raid_level "$RAID_LEVEL"); WEB_DB_NAME=$(ask "БД HQ-SRV" "$WEB_DB_NAME"); WEB_DB_USER=$(ask "Юзер БД" "$WEB_DB_USER"); WEB_DB_PASS=$(ask_secret "Пароль БД" "$WEB_DB_PASS")
        DOCKER_PORT=$(ask_port "Порт Docker" "$DOCKER_PORT"); ISO_DEV=$(ask "ISO" "$ISO_DEV")
        save_profile; log "Параметры сохранены."
    }

    check_parameters() {
        set_ctx "CHECK"; local issues=0
        _ok()   { printf '  \033[1;32m[ OK ]\033[0m %s\n' "$*"; }
        _fail() { printf '  \033[1;31m[FAIL]\033[0m %s\n' "$*"; issues=$((issues+1)); }
        _inf()  { printf '  \033[1;33m[INFO]\033[0m %s\n' "$*"; }

        printf '\n\033[1;36m=== 1. Сеть, DNS и SSH (%s) ===\033[0m\n' "${DETECTED_ROLE:-UNKNOWN}"
        if [ "$DETECTED_ROLE" = "ISP" ]; then
            ping -c 1 -W 2 "$HQ_RTR_EXT_IP" >/dev/null 2>&1 && _ok "Ping HQ-RTR ($HQ_RTR_EXT_IP)" || _fail "Нет ping HQ-RTR"
            ping -c 1 -W 2 "$BR_RTR_EXT_IP" >/dev/null 2>&1 && _ok "Ping BR-RTR ($BR_RTR_EXT_IP)" || _fail "Нет ping BR-RTR"
        else
            ping -c 1 -W 2 "$ISP_NTP_IP" >/dev/null 2>&1 && _ok "Ping ISP ($ISP_NTP_IP)" || _fail "Нет ping ISP"
            ping -c 1 -W 2 "$HQ_SRV_IP" >/dev/null 2>&1 && _ok "Ping HQ-SRV ($HQ_SRV_IP)" || _fail "Нет ping HQ-SRV"
            ping -c 1 -W 2 "$BR_SRV_IP" >/dev/null 2>&1 && _ok "Ping BR-SRV ($BR_SRV_IP)" || _fail "Нет ping BR-SRV"
            if command -v host >/dev/null 2>&1; then
                host -t A "hq-srv.${DOMAIN}" >/dev/null 2>&1 && _ok "DNS A hq-srv.${DOMAIN}" || _fail "DNS A hq-srv.${DOMAIN}"
                host -t SRV "_ldap._tcp.${DOMAIN}" >/dev/null 2>&1 && _ok "DNS SRV _ldap._tcp.${DOMAIN}" || _fail "DNS SRV _ldap._tcp.${DOMAIN}"
            fi
        fi
        local sp; sp="$(detect_local_ssh_port)"
        (systemctl is-active --quiet sshd 2>/dev/null || systemctl is-active --quiet ssh 2>/dev/null) && _ok "SSH активен (порт $sp)" || _fail "SSH остановлен"

        printf '\n\033[1;36m=== 2. Сервисы ===\033[0m\n'
        if [ "$DETECTED_ROLE" != "HQ-RTR" ]; then
            local ct; ct="$(chronyc -n tracking 2>/dev/null || true)"
            grep -qiE 'Leap status[[:space:]]*:[[:space:]]*Normal' <<< "$ct" && _ok "Chrony синхронизирован (Leap=Normal)" || _fail "Chrony Not synchronised"
        fi

        case "$DETECTED_ROLE" in
            ISP)
                if systemctl is-active --quiet nginx 2>/dev/null; then
                    local c1; c1="$(curl -s -o /dev/null -w '%{http_code}' -H "Host: web.${DOMAIN}" http://127.0.0.1 || echo 000)"
                    [ "$c1" = "401" ] && _ok "Nginx активен, web.${DOMAIN} требует Basic Auth (401)" || _inf "Nginx активен (код web.${DOMAIN}: $c1)"
                else _inf "Nginx на ISP не запущен"; fi
                ;;
            HQ-RTR|BR-RTR)
                [ "$(sysctl -n net.ipv4.ip_forward 2>/dev/null || echo 0)" = "1" ] && _ok "ip_forward=1" || _fail "ip_forward=0"
                local dc; dc="$(iptables -t nat -S PREROUTING 2>/dev/null | grep -c 'DNAT' || echo 0)"
                [ "$dc" -ge 2 ] && _ok "DNAT правил: $dc" || _fail "DNAT правил: $dc"
                [ "$sp" = "2027" ] && _fail "SSH роутера на 2027 (конфликт с DNAT!)"
                ;;
            HQ-SRV)
                local ms; ms="$(mdadm --detail "$RAID_DEV" 2>/dev/null | awk -F':' '/State[[:space:]]*:/{gsub(/^[[:space:]]+/,"",$2); print $2; exit}')"
                mountpoint -q "$RAID_MOUNT" && [[ "${ms,,}" == *clean* || "${ms,,}" == *active* ]] && _ok "RAID $RAID_DEV -> $RAID_MOUNT ($ms)" || _fail "RAID не готов"
                exportfs -s 2>/dev/null | grep -qF "$NFS_EXPORT_DIR" && _ok "NFS экспорт $NFS_EXPORT_DIR OK" || _fail "NFS экспорт отсутствует"
                local tc; tc="$(mariadb -u root -Nse "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='${WEB_DB_NAME}';" 2>/dev/null || echo 0)"
                [[ "$tc" =~ ^[0-9]+$ ]] && [ "$tc" -gt 0 ] && _ok "MariaDB '${WEB_DB_NAME}': таблиц=$tc" || _fail "MariaDB '${WEB_DB_NAME}' пуста"
                systemctl is-active --quiet httpd2 2>/dev/null && curl -fsS -m 3 "http://127.0.0.1:${WEB_PORT}/" >/dev/null 2>&1 && _ok "Apache2 :${WEB_PORT} OK" || _fail "Apache2 не отвечает"
                ;;
            BR-SRV)
                local mc; mc="$(samba-tool group listmembers "$HQ_GROUP" 2>/dev/null | wc -l || echo 0)"
                [ -f /var/lib/samba/private/sam.ldb ] && [ "$mc" -ge "$HQ_USER_COUNT" ] && _ok "Samba DC OK (в '$HQ_GROUP': $mc)" || _fail "Samba DC / '$HQ_GROUP' ($mc)"
                curl -fsS -m 3 "http://127.0.0.1:${DOCKER_PORT}" >/dev/null 2>&1 && _ok "Docker :${DOCKER_PORT} OK" || _fail "Docker :${DOCKER_PORT} FAIL"
                local ao; ao="$(cd "$ANSIBLE_DIR" 2>/dev/null && ansible -o all -m ping 2>&1 || true)"
                ! grep -q 'UNREACHABLE\|FAILED' <<< "$ao" && grep -q 'pong' <<< "$ao" && _ok "Ansible all -m ping OK" || _fail "Ansible ping FAIL"
                ;;
            HQ-CLI)
                mountpoint -q "$CLI_NFS_MOUNT" && touch "${CLI_NFS_MOUNT}/.c" 2>/dev/null && command rm -f "${CLI_NFS_MOUNT}/.c" 2>/dev/null && _ok "NFS $CLI_NFS_MOUNT (rw OK)" || _fail "NFS $CLI_NFS_MOUNT FAIL"
                is_browser_installed "$BROWSER_PKG" && _ok "Браузер '$BROWSER_PKG' установлен" || _fail "Браузер отсутствует"
                net ads testjoin >/dev/null 2>&1 && _ok "AD Join OK" || _fail "AD testjoin FAIL"
                (systemctl is-active --quiet sssd 2>/dev/null && _ok "Служба sssd активна") || (systemctl is-active --quiet winbind 2>/dev/null && _ok "Служба winbind активна") || _fail "Нет активной службы SSSD/Winbind"
                local tu="${HQ_USER_PREFIX}${HQ_USER_START}"
                id "$tu" >/dev/null 2>&1 && _ok "Доменный юзер '$tu' виден ($(id -u "$tu"))" || _fail "Юзер '$tu' не найден"
                [ "$(su - "$tu" -c 'whoami' 2>/dev/null || true)" = "$tu" ] && _ok "Вход PAM 'su - $tu' OK" || _fail "Вход PAM 'su - $tu' FAIL"
                [ -f /etc/sudoers.d/hq_restricted ] && visudo -cf /etc/sudoers.d/hq_restricted >/dev/null 2>&1 && _ok "Sudoers валиден" || _fail "Sudoers не настроен"
                curl -fsS -m 3 "http://hq-srv.${DOMAIN}:${WEB_PORT}" >/dev/null 2>&1 && _ok "http://hq-srv.${DOMAIN} OK" || _fail "http://hq-srv.${DOMAIN} FAIL"
                curl -fsS -m 3 "http://br-srv.${DOMAIN}:${DOCKER_PORT}" >/dev/null 2>&1 && _ok "http://br-srv.${DOMAIN}:${DOCKER_PORT} OK" || _fail "http://br-srv.${DOMAIN}:${DOCKER_PORT} FAIL"
                local wc1 wc2
                wc1="$(curl -s -m 3 -o /dev/null -w '%{http_code}' "http://web.${DOMAIN}" || echo 000)"
                wc2="$(curl -s -m 3 -o /dev/null -w '%{http_code}' -u "${PROXY_AUTH_USER}:${PROXY_AUTH_PASS}" "http://web.${DOMAIN}" || echo 000)"
                if [ "$wc1" = "401" ] && [ "$wc2" = "200" ]; then _ok "http://web.${DOMAIN} OK (Basic Auth 401 -> 200)"
                elif [ "$wc1" = "200" ]; then _inf "http://web.${DOMAIN} открыт без пароля (включите Basic Auth на ISP)"
                else _fail "http://web.${DOMAIN} FAIL (коды: $wc1 / $wc2)"; fi
                curl -fsS -m 3 "http://docker.${DOMAIN}" >/dev/null 2>&1 && _ok "http://docker.${DOMAIN} OK" || _inf "http://docker.${DOMAIN} недоступен"
                ;;
        esac

        [ "$issues" -eq 0 ] && log "Диагностика: 0 проблем." || err "Найдено проблем: $issues."
        [ "$DETECTED_ROLE" = "HQ-CLI" ] && print_client_cheatsheet
    }

    reset_parameters() {
        if [ "$(ask_yn "Удалить $ENV_FILE и перечитать среду? (д/н)" "н")" = "y" ]; then
            command rm -f "$ENV_FILE"; detect_environment; log "Профиль сброшен."
        fi
    }

    cleanup_mod2_junk() {
        command rm -f /root/report_*.txt /tmp/sshd_check_err /tmp/sshd_err /tmp/mod2_dump_*.sql 2>/dev/null || true
        apt-get clean >/dev/null 2>&1 || true
    }

    run_machine_role() {
        preview_machine "$1"
        [ "$(ask_yn "Выполнить настройку для ${1}? (д/н)" "н")" != "y" ] && return 0
        local sub_choice="0"
        if [ "$1" != "HQ-CLI-SUDO" ]; then
            sub_choice="$(select_role_subtask "$1")"
        fi
        case "$1" in
            ISP)         setup_isp "$sub_choice" ;;
            HQ-RTR)      setup_hq_rtr "$sub_choice" ;;
            BR-RTR)      setup_br_rtr "$sub_choice" ;;
            HQ-SRV)      setup_hq_srv "$sub_choice" ;;
            BR-SRV)      setup_br_srv "$sub_choice" ;;
            HQ-CLI)      setup_hq_cli "$sub_choice" ;;
            HQ-CLI-SUDO) setup_hq_cli_sudo 1 ;;
        esac
    }

    # --- Точка входа ---
    detect_environment
    install_mod2_base_packages
    set_ctx "MENU"; clear
    echo "================================================================"
    echo "   МОДУЛЬ 2 (ALT Linux) — финальный адаптивный скрипт"
    echo "   Порядок: 1.ISP -> 2.HQ-RTR/BR-RTR -> 3.HQ-SRV -> 4.BR-SRV -> 5.HQ-CLI -> 6.HQ-CLI-SUDO"
    echo "================================================================"
    info "Хост: $(hostname -f 2>/dev/null || hostname) | Домен: $DOMAIN | Роль: ${DETECTED_ROLE:-не определена}"
    info "Автодетект: HQ-SRV=$HQ_SRV_IP, BR-SRV=$BR_SRV_IP, HQ-CLI=$HQ_CLI_IP, ISP/NTP=$ISP_NTP_IP, ISO=$ISO_DEV"
    echo ""

    if [ -n "$DETECTED_ROLE" ] && [ "$(ask_yn "Запустить настройку для автоопределённой роли '$DETECTED_ROLE'? (д/н)" "д")" = "y" ]; then
        run_machine_role "$DETECTED_ROLE"
    fi

    while true; do
        set_ctx "MENU"
        echo "=== Главное меню Модуля 2 ==="
        local choice=""
        select choice in \
            "ISP" "HQ-RTR" "BR-RTR" "HQ-SRV" "BR-SRV" "HQ-CLI" "HQ-CLI-SUDO" \
            "SSH-подготовка (для Ansible)" \
            "Показать параметры" "Изменить параметры" "Проверить параметры и сервисы" "Памятка клиента (сайты и учётки)" "Сбросить параметры" \
            "Выход"
        do [ -n "$choice" ] && break; done

        case "$choice" in
            ISP|HQ-RTR|BR-RTR|HQ-SRV|BR-SRV|HQ-CLI|HQ-CLI-SUDO) run_machine_role "$choice" ;;
            "SSH-подготовка (для Ansible)") ensure_local_ssh_access "${DETECTED_ROLE:-NODE}"; save_profile; flush_clean_history ;;
            "Показать параметры")               show_parameters ;;
            "Изменить параметры")               edit_parameters ;;
            "Проверить параметры и сервисы")    check_parameters ;;
            "Памятка клиента (сайты и учётки)") print_client_cheatsheet ;;
            "Сбросить параметры")               reset_parameters ;;
            "Выход")
                cleanup_mod2_junk
                flush_clean_history
                log "Временные логи/дампы удалены, история обновлена. Для ручной проверки: ls -la /root /tmp && history | tail -n 20"
                break
                ;;
        esac
    done
}

mod2_main "$@"
