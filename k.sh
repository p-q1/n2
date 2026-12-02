#!/bin/bash
# Модуль 2 — финальный адаптивный скрипт (ALT Linux, Задания 1-9)
# Рекомендуемый запуск (для мгновенного обновления history): source mod2.sh

mod2_main() {
    set -u
    trap 'set +u' RETURN

    if [ "$EUID" -ne 0 ]; then
        echo "Ошибка: требуются права root. Выполните 'su -' и запустите скрипт снова."
        return 1
    fi

    local SCRIPT_SELF_PATH="${BASH_SOURCE[0]:-$0}"
    local SCRIPT_SELF_NAME=""
    [ -n "$SCRIPT_SELF_PATH" ] && SCRIPT_SELF_NAME="$(basename "$SCRIPT_SELF_PATH")"
    local INVOCATION_CMD=""
    INVOCATION_CMD="$(fc -ln -1 2>/dev/null | sed 's/^[[:space:]]*//' || true)"

    local ENV_FILE="/root/.mod2_profile.env"

    # Параметры по умолчанию (перезаписываются профилем, автодетектом и вводом)
    local DOMAIN="au-team.irpo"
    local AD_REALM="AU-TEAM.IRPO"
    local AD_DOMAIN="AU-TEAM"
    local DC_SHORT="br-srv"
    local AD_ADMIN_USER="Administrator"
    local AD_ADMIN_PASS="P@ssw0rd"
    local HQ_GROUP="hq"
    local HQ_USER_PREFIX="hquser"
    local HQ_USER_START="1"
    local HQ_USER_COUNT="5"
    local HQ_USER_PASS="P@ssw0rd"
    local PWD_MIN_LEN="8"
    local PWD_LOCKOUT_THRESHOLD="5"
    local PWD_LOCKOUT_DURATION="30"
    local PWD_LOCKOUT_RESET="30"
    local SUDO_CMDS="cat,grep,id"
    local SUDO_NOPASSWD="n"

    local ISP_NTP_IP="172.16.1.1"
    local ISP_STRATUM="5"
    local ISP_NTP_ALLOW="0/0"

    local HQ_RTR_EXT_IF="ens19"
    local HQ_RTR_EXT_IP="172.16.1.2"
    local BR_RTR_EXT_IF="ens19"
    local BR_RTR_EXT_IP="172.16.2.2"
    local HQ_RTR_DNAT_WEB_PORT="8080"
    local BR_RTR_DNAT_DOCKER_PORT="8080"

    local HQ_SRV_IP="192.168.100.2"
    local BR_SRV_IP="192.168.0.2"
    local HQ_CLI_IP="192.168.200.2"
    local HQ_CLI_NET="192.168.200.0/28"

    local SSH_PORT_HQ_SRV="2027"
    local SSH_PORT_BR_SRV="2027"
    local SSH_PORT_HQ_RTR="22"
    local SSH_PORT_BR_RTR="22"
    local SSH_PORT_HQ_CLI="22"
    local SSH_PORT_ISP="22"

    local USER_HQ_SRV="sshuser"
    local USER_BR_SRV="sshuser"
    local USER_HQ_CLI="hq-cli"
    local USER_HQ_RTR="net_admin"
    local USER_BR_RTR="net_admin"
    local USER_ISP="net_admin"
    local ANSIBLE_DIR="/etc/ansible"
    local ANSIBLE_KEY="/root/.ssh/ansible"
    local ANSIBLE_SSH_PASS="P@ssw0rd"

    local RAID_DEV="/dev/md0"
    local RAID_LEVEL="0"
    local RAID_FS="ext4"
    local RAID_MOUNT="/raid"
    local NFS_EXPORT_DIR="/raid/nfs"
    local NFS_EXPORT_OPTS="rw,no_root_squash,sync,no_subtree_check,insecure"
    local CLI_NFS_MOUNT="/mnt/nfs"

    local DOCKER_PROJECT="testapp"
    local DOCKER_DIR="/root/testapp"
    local DOCKER_PORT="8080"
    local DOCKER_DB_NAME="testdb1"
    local DOCKER_DB_USER="test1c"

    local WEB_DB_HOST="localhost"
    local WEB_DB_NAME="webdb"
    local WEB_DB_USER="web"
    local WEB_DB_PASS="P@ssw0rd"
    local WEB_ROOT="/var/www/html"
    local WEB_PORT="80"

    local BROWSER_PKG="yandex-browser"
    local ISO_DEV="/dev/sr0"
    local ISO_MOUNT="/mnt/iso"

    # Служебное состояние текущей сессии
    local ISO_FOUND_COMPOSE=""
    local ISO_FOUND_INDEX=""
    local ISO_FOUND_DUMP=""
    local ISO_FOUND_LOGO=""
    local ISO_ALLOW_AUTOGEN_COMPOSE=0
    local -a MDB_CONN_ARGS=(-u root)

    local APT_UPDATED=0
    local DETECTED_ROLE=""
    local LOG_CTX="INIT"
    local -a HIST_LOG=()
    local -A LAST_STATUS=()

    # --- Контекстное логирование и итоги ---
    set_ctx() { LOG_CTX="$1"; }
    log()  { printf '\n\033[1;32m[%s] [%s] %s\033[0m\n' "$(date '+%H:%M:%S')" "$LOG_CTX" "$*"; }
    info() { printf '\033[1;36m[%s] [%s] %s\033[0m\n' "$(date '+%H:%M:%S')" "$LOG_CTX" "$*"; }
    hint() { printf '\033[0;37m  -> Подсказка: %s\033[0m\n' "$*"; }
    warn() { printf '\033[1;33m[%s] [%s] [WARN] %s\033[0m\n' "$(date '+%H:%M:%S')" "$LOG_CTX" "$*"; }
    err()  { printf '\033[1;31m[%s] [%s] [ERR] %s\033[0m\n' "$(date '+%H:%M:%S')" "$LOG_CTX" "$*"; }

    print_summary() {
        local machine="$1"
        shift
        local joined="" item idx=0
        for item in "$@"; do
            [ "$idx" -eq 0 ] && joined="$item" || joined="${joined}, ${item}"
            idx=$((idx + 1))
        done
        LAST_STATUS["$machine"]="$joined"
        printf '\n\033[1;37m=== [%s] ИТОГИ: %s ===\033[0m\n\n' "$machine" "$joined"
    }

    # --- Памятка по сайтам (IP + домены) и учётным записям для HQ-CLI ---
    print_client_cheatsheet() {
        local idx_end=$((HQ_USER_START + HQ_USER_COUNT - 1))
        printf '\033[1;36m=== ПАМЯТКА ДЛЯ КЛИЕНТА (HQ-CLI): САЙТЫ И УЧЁТНЫЕ ЗАПИСИ ===\033[0m\n'
        echo "  [1. Сайты и ресурсы (IP + домены)]"
        echo "    * Сайт HQ-SRV (Apache + MariaDB):"
        echo "        - Домен напрямую:  http://hq-srv.${DOMAIN}  |  http://hq-srv"
        echo "        - Домен (ISP):     http://web.${DOMAIN}  (при включённом Nginx на ISP)"
        echo "        - IP напрямую:     http://${HQ_SRV_IP}:${WEB_PORT}"
        echo "        - IP через DNAT:   http://${HQ_RTR_EXT_IP}:${HQ_RTR_DNAT_WEB_PORT}"
        echo "    * Docker testapp (BR-SRV):"
        echo "        - Домен напрямую:  http://br-srv.${DOMAIN}:${DOCKER_PORT}  |  http://br-srv:${DOCKER_PORT}"
        echo "        - Домен (ISP):     http://docker.${DOMAIN}  (при включённом Nginx на ISP)"
        echo "        - IP напрямую:     http://${BR_SRV_IP}:${DOCKER_PORT}"
        echo "        - IP через DNAT:   http://${BR_RTR_EXT_IP}:${BR_RTR_DNAT_DOCKER_PORT}"
        echo "    * NFS-шара (HQ-SRV):"
        echo "        - Сеть (проводник): nfs://hq-srv.${DOMAIN}${NFS_EXPORT_DIR}  |  nfs://${HQ_SRV_IP}${NFS_EXPORT_DIR}"
        echo "        - Локальная папка:  ${CLI_NFS_MOUNT}"
        echo "    * Сервисы Модуля 3 (появятся в Модуле 3):"
        echo "        - CUPS: http://hq-srv.${DOMAIN}:631  |  CyberBackup: https://hq-srv.${DOMAIN}:9877"
        echo ""
        echo "  [2. Учётные записи на стенде]"
        echo "    * Локальные HQ-CLI:     root  |  ${USER_HQ_CLI} (используется для Ansible)"
        echo "    * Доменные AD (${AD_REALM}, группа '${HQ_GROUP}'):"
        echo "        - Логины: ${HQ_USER_PREFIX}${HQ_USER_START} .. ${HQ_USER_PREFIX}${idx_end} (пароль по умолчанию: P@ssw0rd)"
        echo "        - Sudo:   ${SUDO_CMDS} (NOPASSWD=${SUDO_NOPASSWD})"
        echo "        - Проверка из root: su - ${HQ_USER_PREFIX}${HQ_USER_START} (БЕЗ флага -i)"
        echo "    * Администратор AD:     ${AD_ADMIN_USER}@${AD_REALM}"
        echo "    * SSH узлов:"
        echo "        - HQ-SRV: ${USER_HQ_SRV}@${HQ_SRV_IP}:${SSH_PORT_HQ_SRV}  |  BR-SRV: ${USER_BR_SRV}@${BR_SRV_IP}:${SSH_PORT_BR_SRV}"
        echo "        - HQ-RTR: ${USER_HQ_RTR}@${HQ_RTR_EXT_IP}:${SSH_PORT_HQ_RTR}  |  BR-RTR: ${USER_BR_RTR}@${BR_RTR_EXT_IP}:${SSH_PORT_BR_RTR}"
        echo "    * Базы данных:"
        echo "        - HQ-SRV: БД=${WEB_DB_NAME}, логин=${WEB_DB_USER}"
        echo "        - Docker: БД=${DOCKER_DB_NAME}, логин=${DOCKER_DB_USER}"
        echo ""
    }

    # --- История команд (перезапись с удалением вызова скрипта и вставкой реальных команд) ---
    hist() {
        local cmd="$1"
        [ -n "$cmd" ] || return 0
        HIST_LOG+=("$cmd")
    }

    flush_clean_history() {
        local hist_file="${HISTFILE:-$HOME/.bash_history}"
        mkdir -p "$(dirname "$hist_file")" 2>/dev/null || true
        touch "$hist_file" 2>/dev/null || true
        history -a 2>/dev/null || true

        local tmp1 tmp2
        tmp1="$(mktemp)"
        tmp2="$(mktemp)"

        grep -vE '^[[:space:]]*(source|\.)[[:space:]]+|^[[:space:]]*(bash|sh)[[:space:]]+|curl[[:space:]].*\|[[:space:]]*(bash|sh)|wget[[:space:]]|clck\.ru|githubusercontent|mod2\.sh|script1for' "$hist_file" > "$tmp1" 2>/dev/null || true

        awk -v inv="$INVOCATION_CMD" -v sp="$SCRIPT_SELF_PATH" -v sn="$SCRIPT_SELF_NAME" '
            {
                if (inv != "" && $0 == inv) next
                if (sp != "" && index($0, sp) > 0) next
                if (sn != "" && sn != "bash" && sn != "-bash" && index($0, sn) > 0) next
                print $0
            }
        ' "$tmp1" > "$tmp2" 2>/dev/null || command cp -f "$tmp1" "$tmp2"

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

    # --- Ввод и строгая валидация ---
    ask() {
        local p="$1" d="$2" v=""
        read -r -p "$p [$d]: " v
        echo "${v:-$d}"
    }

    ask_secret() {
        local p="$1" d="$2" v=""
        read -r -s -p "$p [Enter = оставить текущее]: " v
        echo "" >&2
        echo "${v:-$d}"
    }

    ask_yn() {
        local p="$1" d="$2" v=""
        while true; do
            read -r -p "$p [$d]: " v
            v="${v:-$d}"
            case "${v,,}" in
                y|yes|д|да) echo "y"; return 0 ;;
                n|no|н|нет) echo "n"; return 0 ;;
                *) echo "Введите 'д' (да) или 'н' (нет)." >&2 ;;
            esac
        done
    }

    validate_ip() {
        local ip="$1"
        [[ "$ip" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || return 1
        local o1 o2 o3 o4 o
        IFS='.' read -r o1 o2 o3 o4 <<< "$ip"
        for o in "$o1" "$o2" "$o3" "$o4"; do
            if [ "${#o}" -gt 1 ] && [[ "$o" == 0* ]]; then return 1; fi
            [ "$((10#$o))" -le 255 ] || return 1
        done
        return 0
    }

    validate_cidr() {
        local cidr="$1"
        [[ "$cidr" == */* ]] || return 1
        local ip="${cidr%/*}" pref="${cidr#*/}"
        validate_ip "$ip" || return 1
        [[ "$pref" =~ ^[0-9]+$ ]] || return 1
        [ "$((10#$pref))" -ge 0 ] && [ "$((10#$pref))" -le 32 ]
    }

    validate_port() {
        local port="$1"
        [[ "$port" =~ ^[0-9]+$ ]] || return 1
        local n=$((10#$port))
        [ "$n" -ge 1 ] && [ "$n" -le 65535 ]
    }

    validate_domain() {
        local dom="$1"
        [ "${#dom}" -le 253 ] || return 1
        [[ "$dom" =~ ^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?(\.[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?)+$ ]]
    }

    ask_ip() {
        local p="$1" d="$2" v=""
        while true; do
            v="$(ask "$p" "$d")"
            validate_ip "$v" && { echo "$v"; return 0; }
            err "Некорректный IPv4: '$v'. Пример: 192.168.100.2 (без маски)." >&2
        done
    }

    ask_cidr() {
        local p="$1" d="$2" v=""
        while true; do
            v="$(ask "$p" "$d")"
            validate_cidr "$v" && { echo "$v"; return 0; }
            err "Некорректный CIDR: '$v'. Пример: 192.168.200.0/28." >&2
        done
    }

    ask_port() {
        local p="$1" d="$2" v=""
        while true; do
            v="$(ask "$p" "$d")"
            validate_port "$v" && { echo "$v"; return 0; }
            err "Некорректный порт: '$v'. Допустимо 1-65535." >&2
        done
    }

    ask_domain() {
        local p="$1" d="$2" v=""
        while true; do
            v="$(ask "$p" "$d")"
            validate_domain "$v" && { echo "$v"; return 0; }
            err "Некорректный домен: '$v'. Пример: au-team.irpo." >&2
        done
    }

    ask_int_range() {
        local p="$1" d="$2" min_v="$3" max_v="$4" v=""
        while true; do
            v="$(ask "$p" "$d")"
            if [[ "$v" =~ ^[0-9]+$ ]] && [ "$((10#$v))" -ge "$min_v" ] && [ "$((10#$v))" -le "$max_v" ]; then
                echo "$((10#$v))"
                return 0
            fi
            err "Введите целое число от ${min_v} до ${max_v}." >&2
        done
    }

    ask_raid_level() {
        local d="$1" v=""
        while true; do
            v="$(ask "Уровень RAID (0 / 1 / 5 / 6 / 10)" "$d")"
            case "$v" in
                0|1|5|6|10) echo "$v"; return 0 ;;
                *) err "Допустимы только уровни RAID: 0, 1, 5, 6, 10." >&2 ;;
            esac
        done
    }

    # --- Сохранение профиля ---
    save_profile() {
        cat > "$ENV_FILE" <<EOF
DOMAIN=$(printf '%q' "$DOMAIN")
AD_REALM=$(printf '%q' "$AD_REALM")
AD_DOMAIN=$(printf '%q' "$AD_DOMAIN")
DC_SHORT=$(printf '%q' "$DC_SHORT")
AD_ADMIN_USER=$(printf '%q' "$AD_ADMIN_USER")
HQ_GROUP=$(printf '%q' "$HQ_GROUP")
HQ_USER_PREFIX=$(printf '%q' "$HQ_USER_PREFIX")
HQ_USER_START=$(printf '%q' "$HQ_USER_START")
HQ_USER_COUNT=$(printf '%q' "$HQ_USER_COUNT")
PWD_MIN_LEN=$(printf '%q' "$PWD_MIN_LEN")
PWD_LOCKOUT_THRESHOLD=$(printf '%q' "$PWD_LOCKOUT_THRESHOLD")
PWD_LOCKOUT_DURATION=$(printf '%q' "$PWD_LOCKOUT_DURATION")
PWD_LOCKOUT_RESET=$(printf '%q' "$PWD_LOCKOUT_RESET")
SUDO_CMDS=$(printf '%q' "$SUDO_CMDS")
SUDO_NOPASSWD=$(printf '%q' "$SUDO_NOPASSWD")
ISP_NTP_IP=$(printf '%q' "$ISP_NTP_IP")
ISP_STRATUM=$(printf '%q' "$ISP_STRATUM")
ISP_NTP_ALLOW=$(printf '%q' "$ISP_NTP_ALLOW")
HQ_RTR_EXT_IF=$(printf '%q' "$HQ_RTR_EXT_IF")
HQ_RTR_EXT_IP=$(printf '%q' "$HQ_RTR_EXT_IP")
BR_RTR_EXT_IF=$(printf '%q' "$BR_RTR_EXT_IF")
BR_RTR_EXT_IP=$(printf '%q' "$BR_RTR_EXT_IP")
HQ_RTR_DNAT_WEB_PORT=$(printf '%q' "$HQ_RTR_DNAT_WEB_PORT")
BR_RTR_DNAT_DOCKER_PORT=$(printf '%q' "$BR_RTR_DNAT_DOCKER_PORT")
HQ_SRV_IP=$(printf '%q' "$HQ_SRV_IP")
BR_SRV_IP=$(printf '%q' "$BR_SRV_IP")
HQ_CLI_IP=$(printf '%q' "$HQ_CLI_IP")
HQ_CLI_NET=$(printf '%q' "$HQ_CLI_NET")
SSH_PORT_HQ_SRV=$(printf '%q' "$SSH_PORT_HQ_SRV")
SSH_PORT_BR_SRV=$(printf '%q' "$SSH_PORT_BR_SRV")
SSH_PORT_HQ_RTR=$(printf '%q' "$SSH_PORT_HQ_RTR")
SSH_PORT_BR_RTR=$(printf '%q' "$SSH_PORT_BR_RTR")
SSH_PORT_HQ_CLI=$(printf '%q' "$SSH_PORT_HQ_CLI")
SSH_PORT_ISP=$(printf '%q' "$SSH_PORT_ISP")
USER_HQ_SRV=$(printf '%q' "$USER_HQ_SRV")
USER_BR_SRV=$(printf '%q' "$USER_BR_SRV")
USER_HQ_CLI=$(printf '%q' "$USER_HQ_CLI")
USER_HQ_RTR=$(printf '%q' "$USER_HQ_RTR")
USER_BR_RTR=$(printf '%q' "$USER_BR_RTR")
USER_ISP=$(printf '%q' "$USER_ISP")
ANSIBLE_DIR=$(printf '%q' "$ANSIBLE_DIR")
ANSIBLE_KEY=$(printf '%q' "$ANSIBLE_KEY")
RAID_DEV=$(printf '%q' "$RAID_DEV")
RAID_LEVEL=$(printf '%q' "$RAID_LEVEL")
RAID_FS=$(printf '%q' "$RAID_FS")
RAID_MOUNT=$(printf '%q' "$RAID_MOUNT")
NFS_EXPORT_DIR=$(printf '%q' "$NFS_EXPORT_DIR")
NFS_EXPORT_OPTS=$(printf '%q' "$NFS_EXPORT_OPTS")
CLI_NFS_MOUNT=$(printf '%q' "$CLI_NFS_MOUNT")
DOCKER_PROJECT=$(printf '%q' "$DOCKER_PROJECT")
DOCKER_DIR=$(printf '%q' "$DOCKER_DIR")
DOCKER_PORT=$(printf '%q' "$DOCKER_PORT")
DOCKER_DB_NAME=$(printf '%q' "$DOCKER_DB_NAME")
DOCKER_DB_USER=$(printf '%q' "$DOCKER_DB_USER")
WEB_DB_HOST=$(printf '%q' "$WEB_DB_HOST")
WEB_DB_NAME=$(printf '%q' "$WEB_DB_NAME")
WEB_DB_USER=$(printf '%q' "$WEB_DB_USER")
WEB_DB_PASS=$(printf '%q' "$WEB_DB_PASS")
WEB_ROOT=$(printf '%q' "$WEB_ROOT")
WEB_PORT=$(printf '%q' "$WEB_PORT")
BROWSER_PKG=$(printf '%q' "$BROWSER_PKG")
ISO_DEV=$(printf '%q' "$ISO_DEV")
ISO_MOUNT=$(printf '%q' "$ISO_MOUNT")
EOF
        chmod 600 "$ENV_FILE"
    }

    # --- Автодетект среды ---
    resolve_host_ip() {
        local target="$1" fallback="$2" res=""
        res="$(getent ahostsv4 "$target" 2>/dev/null | awk '{print $1; exit}')"
        [ -z "$res" ] && res="$(getent ahostsv4 "${target}.${DOMAIN}" 2>/dev/null | awk '{print $1; exit}')"
        if [ -n "$res" ] && validate_ip "$res"; then
            echo "$res"
        else
            echo "$fallback"
        fi
    }

    probe_ssh_port() {
        local ip="$1" preferred="$2" p
        local -a order=("$preferred")
        [ "$preferred" != "22" ] && order+=("22")
        [ "$preferred" != "2027" ] && order+=("2027")
        for p in "${order[@]}"; do
            if timeout 1 bash -c "exec 3<>/dev/tcp/${ip}/${p}" 2>/dev/null; then
                exec 3<&- 3>&- 2>/dev/null || true
                echo "$p"
                return 0
            fi
        done
        echo "$preferred"
    }

    detect_local_ssh_port() {
        local cfg="/etc/openssh/sshd_config"
        [ -f "$cfg" ] || cfg="/etc/ssh/sshd_config"
        local p=""
        [ -f "$cfg" ] && p="$(awk 'tolower($1)=="port"{print $2; exit}' "$cfg" 2>/dev/null || true)"
        echo "${p:-22}"
    }

    detect_local_cli_user() {
        if id hq-cli >/dev/null 2>&1; then
            echo "hq-cli"
        elif id user >/dev/null 2>&1; then
            echo "user"
        else
            local u
            u="$(awk -F: '$3>=500 && $3<60000 && $7!~/nologin|false/{print $1; exit}' /etc/passwd 2>/dev/null || true)"
            echo "${u:-user}"
        fi
    }

    detect_iso_device() {
        local sr lbl
        for sr in /dev/sr*; do
            [ -b "$sr" ] || continue
            lbl="$(blkid -s LABEL -o value "$sr" 2>/dev/null || lsblk -no LABEL "$sr" 2>/dev/null | head -n 1 || true)"
            if [[ "${lbl,,}" == *additional* ]]; then
                echo "$sr"
                return 0
            fi
        done
        local best_sr="" best_size=0 sz
        for sr in /dev/sr*; do
            [ -b "$sr" ] || continue
            sz="$(blockdev --getsize64 "$sr" 2>/dev/null || echo 0)"
            if [ "${sz:-0}" -gt 0 ]; then
                if [ -z "$best_sr" ] || [ "$sz" -lt "$best_size" ]; then
                    best_sr="$sr"
                    best_size="$sz"
                fi
            fi
        done
        echo "${best_sr:-$ISO_DEV}"
    }

    detect_environment() {
        if [ -f "$ENV_FILE" ]; then
            # shellcheck disable=SC1090
            source "$ENV_FILE" 2>/dev/null || true
        fi

        local cur_fqdn cur_short
        cur_fqdn="$(hostname -f 2>/dev/null || hostname)"
        cur_short="$(hostname -s 2>/dev/null || hostname)"

        if [[ "$cur_fqdn" == *.* ]] && validate_domain "${cur_fqdn#*.}"; then
            DOMAIN="${cur_fqdn#*.}"
            AD_REALM="${DOMAIN^^}"
            AD_DOMAIN="${AD_REALM%%.*}"
        fi

        case "${cur_short,,}" in
            *isp*)    DETECTED_ROLE="ISP" ;;
            *hq-rtr*) DETECTED_ROLE="HQ-RTR" ;;
            *br-rtr*) DETECTED_ROLE="BR-RTR" ;;
            *hq-srv*) DETECTED_ROLE="HQ-SRV" ;;
            *br-srv*) DETECTED_ROLE="BR-SRV" ;;
            *hq-cli*) DETECTED_ROLE="HQ-CLI" ;;
            *)        DETECTED_ROLE="" ;;
        esac

        local def_route def_gw def_if def_ip
        def_route="$(ip -4 route show default 2>/dev/null | head -n 1 || true)"
        def_gw="$(awk '{for(i=1;i<=NF;i++) if($i=="via") print $(i+1)}' <<< "$def_route")"
        def_if="$(awk '{for(i=1;i<=NF;i++) if($i=="dev") print $(i+1)}' <<< "$def_route")"
        def_ip=""
        if [ -n "${def_if:-}" ]; then
            def_ip="$(ip -o -4 addr show dev "$def_if" scope global 2>/dev/null | awk '{split($4,a,"/"); print a[1]; exit}')"
        fi

        case "$DETECTED_ROLE" in
            ISP)
                SSH_PORT_ISP="$(detect_local_ssh_port)"
                local isp_hq_ip isp_br_ip
                isp_hq_ip="$(ip -o -4 addr show dev ens20 scope global 2>/dev/null | awk '{split($4,a,"/"); print a[1]; exit}' || true)"
                isp_br_ip="$(ip -o -4 addr show dev ens21 scope global 2>/dev/null | awk '{split($4,a,"/"); print a[1]; exit}' || true)"
                if [ -n "${isp_hq_ip:-}" ] && validate_ip "$isp_hq_ip"; then
                    ISP_NTP_IP="$isp_hq_ip"
                    # Автоподстановка HQ-RTR = +1 от ISP ens20 (например 172.16.1.1 -> 172.16.1.2 или 172.16.30.1 -> 172.16.30.2)
                    HQ_RTR_EXT_IP="${isp_hq_ip%.*}.$(( ${isp_hq_ip##*.} + 1 ))"
                fi
                if [ -n "${isp_br_ip:-}" ] && validate_ip "$isp_br_ip"; then
                    BR_RTR_EXT_IP="${isp_br_ip%.*}.$(( ${isp_br_ip##*.} + 1 ))"
                fi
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
            HQ-SRV)
                [ -n "${def_ip:-}" ] && validate_ip "$def_ip" && HQ_SRV_IP="$def_ip"
                SSH_PORT_HQ_SRV="$(detect_local_ssh_port)"
                ;;
            BR-SRV)
                [ -n "${def_ip:-}" ] && validate_ip "$def_ip" && BR_SRV_IP="$def_ip"
                SSH_PORT_BR_SRV="$(detect_local_ssh_port)"
                ;;
            HQ-CLI)
                [ -n "${def_ip:-}" ] && validate_ip "$def_ip" && HQ_CLI_IP="$def_ip"
                SSH_PORT_HQ_CLI="$(detect_local_ssh_port)"
                USER_HQ_CLI="$(detect_local_cli_user)"
                ;;
        esac

        if [ "$DETECTED_ROLE" != "ISP" ]; then
            HQ_SRV_IP="$(resolve_host_ip "hq-srv" "$HQ_SRV_IP")"
            BR_SRV_IP="$(resolve_host_ip "br-srv" "$BR_SRV_IP")"
            HQ_CLI_IP="$(resolve_host_ip "hq-cli" "$HQ_CLI_IP")"

            if [ "$DETECTED_ROLE" != "HQ-RTR" ] && [ "$DETECTED_ROLE" != "BR-RTR" ]; then
                local dns_isp="" dns_web=""
                dns_isp="$(getent ahostsv4 "docker.${DOMAIN}" 2>/dev/null | awk '{print $1; exit}')"
                dns_web="$(getent ahostsv4 "web.${DOMAIN}" 2>/dev/null | awk '{print $1; exit}')"
                [ -z "$dns_isp" ] && dns_isp="$dns_web"
                [ -z "$dns_isp" ] && dns_isp="$(getent ahostsv4 "isp.${DOMAIN}" 2>/dev/null | awk '{print $1; exit}')"
                if [ -n "${dns_isp:-}" ] && validate_ip "$dns_isp"; then
                    ISP_NTP_IP="$dns_isp"
                    HQ_RTR_EXT_IP="${dns_isp%.*}.$(( ${dns_isp##*.} + 1 ))"
                fi
                if [ -n "${dns_web:-}" ] && validate_ip "$dns_web"; then
                    BR_RTR_EXT_IP="${dns_web%.*}.$(( ${dns_web##*.} + 1 ))"
                fi
            fi
        fi

        if [ "$DETECTED_ROLE" = "HQ-SRV" ] && validate_ip "$HQ_CLI_IP"; then
            local cli_prefix="${HQ_CLI_IP%.*}"
            if [[ "$HQ_CLI_NET" != "${cli_prefix}."* ]]; then
                HQ_CLI_NET="${cli_prefix}.0/28"
            fi
        fi

        ISO_DEV="$(detect_iso_device)"
    }

    # --- Установка пакетов ALT Linux ---
    apt_install() {
        if [ "$APT_UPDATED" -eq 0 ]; then
            info "Обновление списков пакетов (apt-get update)..."
            apt-get update -y || warn "apt-get update вернул предупреждение"
            hist "apt-get update"
            APT_UPDATED=1
        fi
        hist "apt-get install -y $*"
        apt-get install -y "$@"
    }

    # --- Устранение зависания загрузки ALT (systemd-networkd-wait-online) ---
    fix_boot_hang() {
        if systemctl is-enabled systemd-networkd-wait-online.service >/dev/null 2>&1; then
            systemctl disable --now systemd-networkd-wait-online.service >/dev/null 2>&1 || true
            systemctl mask systemd-networkd-wait-online.service >/dev/null 2>&1 || true
            info "Замаскирован systemd-networkd-wait-online.service (убирает зависание при ребуте)."
        fi
    }

    # --- Закрепление DNS в etcnet + /etc/resolv.conf ---
    apply_etcnet_dns() {
        local primary_ns="$1"
        local secondary_ns="${2:-}"
        local target_if="${3:-}"

        if [ -z "$target_if" ]; then
            target_if="$(ip -4 route show default 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="dev") print $(i+1); exit}')"
        fi

        local content
        if [ -n "$secondary_ns" ] && [ "$secondary_ns" != "$primary_ns" ]; then
            content="$(printf 'search %s\nnameserver %s\nnameserver %s\n' "$DOMAIN" "$primary_ns" "$secondary_ns")"
        else
            content="$(printf 'search %s\nnameserver %s\n' "$DOMAIN" "$primary_ns")"
        fi

        if [ -n "${target_if:-}" ] && [ -d "/etc/net/ifaces/${target_if}" ]; then
            printf '%s\n' "$content" > "/etc/net/ifaces/${target_if}/resolv.conf"
            hist "nano /etc/net/ifaces/${target_if}/resolv.conf"
        fi
        chattr -i /etc/resolv.conf 2>/dev/null || true
        printf '%s\n' "$content" > /etc/resolv.conf
        hist "nano /etc/resolv.conf"
    }

    # --- Полное отключение окна Kerberos 'Новый билет' (krb5-ticket-watcher + krb5-auth-dialog) ---
    disable_krb5_popup() {
        local f
        for f in /etc/xdg/autostart/*krb5*.desktop /usr/share/autostart/*krb5*.desktop /home/*/.config/autostart/*krb5*.desktop; do
            if [ -f "$f" ]; then
                grep -q '^Hidden=true' "$f" || echo "Hidden=true" >> "$f"
                info "Отключён автозапуск: $f"
            fi
        done
        killall krb5-ticket-watcher krb5-auth-dialog 2>/dev/null || true
        if rpm -q krb5-ticket-watcher >/dev/null 2>&1; then
            apt-get remove -y krb5-ticket-watcher >/dev/null 2>&1 || true
            info "Удалён GUI-апплет krb5-ticket-watcher (окно 'Новый билет' больше не появится)."
        fi
    }

    # --- Гарантированное восстановление доменной аутентификации (keytab + чистый sssd.conf БЕЗ default_domain_suffix) ---
    ensure_ad_daemon_ready() {
        local sample_user="${1:-${HQ_USER_PREFIX}${HQ_USER_START}}"
        local prev_ctx="$LOG_CTX"
        set_ctx "${prev_ctx}:AD-AUTH"

        if (systemctl is-active --quiet sssd 2>/dev/null || systemctl is-active --quiet winbind 2>/dev/null) \
            && id "$sample_user" >/dev/null 2>&1; then
            log "Доменная служба активна, пользователь '${sample_user}' резолвится."
            set_ctx "$prev_ctx"
            return 0
        fi

        # Проверяем наличие /etc/krb5.keytab (необходим для SSSD AD)
        if [ ! -s /etc/krb5.keytab ] && net ads testjoin >/dev/null 2>&1; then
            warn "Файл /etc/krb5.keytab отсутствует или пуст — пересоздаю..."
            net ads keytab create -U "${AD_ADMIN_USER}%${AD_ADMIN_PASS}" >/dev/null 2>&1 || true
            hist "net ads keytab create -U ${AD_ADMIN_USER}"
        fi

        # Если nsswitch использует winbind — сначала пробуем штатно поднять winbind
        if grep -q '^passwd:.*winbind' /etc/nsswitch.conf 2>/dev/null; then
            info "Пробую штатный winbind из /etc/nsswitch.conf..."
            systemctl disable --now sssd >/dev/null 2>&1 || true
            if [ -f /etc/samba/smb.conf ]; then
                if grep -Eq '^[[:space:]]*winbind use default domain' /etc/samba/smb.conf; then
                    sed -i -E 's/^[[:space:]]*winbind use default domain.*/   winbind use default domain = yes/' /etc/samba/smb.conf
                else
                    sed -i '/\[global\]/a \   winbind use default domain = yes' /etc/samba/smb.conf
                fi
            fi
            systemctl enable --now winbind >/dev/null 2>&1 || true
            systemctl restart winbind >/dev/null 2>&1 || true
            sleep 3
            if systemctl is-active --quiet winbind 2>/dev/null && id "$sample_user" >/dev/null 2>&1; then
                log "Winbind активен, пользователь '${sample_user}' успешно виден."
                hist "systemctl enable --now winbind"
                set_ctx "$prev_ctx"
                return 0
            fi
            warn "Winbind не выдал '${sample_user}' — переключаюсь на чистый SSSD."
        fi

        # Чистая конфигурация SSSD (БЕЗ конфликтующей директивы default_domain_suffix!)
        systemctl disable --now winbind >/dev/null 2>&1 || true
        mkdir -p /etc/sssd
        [ -f /etc/sssd/sssd.conf ] && command cp -f /etc/sssd/sssd.conf /etc/sssd/sssd.conf.bak

        cat > /etc/sssd/sssd.conf <<EOF
[sssd]
domains = ${DOMAIN}
config_file_version = 2
services = nss, pam

[domain/${DOMAIN}]
ad_domain = ${DOMAIN}
krb5_realm = ${AD_REALM}
ad_server = ${DC_SHORT}.${DOMAIN}
id_provider = ad
auth_provider = ad
access_provider = ad
chpass_provider = ad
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
        hist "nano /etc/sssd/sssd.conf"

        if command -v sssctl >/dev/null 2>&1; then
            sssctl config-check || warn "sssctl config-check сообщил о предупреждениях"
            hist "sssctl config-check"
        fi

        if [ -f /etc/nsswitch.conf ]; then
            sed -i -E '/^(passwd|group|shadow):/s/[[:space:]]+winbind//g' /etc/nsswitch.conf
            sed -i -E '/^(passwd|group|shadow):/{/sss/!s/$/ sss/}' /etc/nsswitch.conf
            hist "nano /etc/nsswitch.conf"
        fi

        if command -v control >/dev/null 2>&1; then
            control pam_mkhomedir enabled >/dev/null 2>&1 || true
        fi

        systemctl stop sssd 2>/dev/null || true
        command rm -rf /var/lib/sss/db/* 2>/dev/null || true
        systemctl enable --now sssd >/dev/null 2>&1 || true
        systemctl restart sssd >/dev/null 2>&1 || true
        hist "systemctl enable --now sssd && systemctl restart sssd"

        local w=0
        while [ "$w" -lt 10 ]; do
            if systemctl is-active --quiet sssd 2>/dev/null; then
                if id "$sample_user" >/dev/null 2>&1 || id "${sample_user}@${DOMAIN}" >/dev/null 2>&1; then
                    log "SSSD активен, доменный пользователь '${sample_user}' успешно резолвится (id OK)."
                    set_ctx "$prev_ctx"
                    return 0
                fi
            fi
            sleep 1
            w=$((w + 1))
        done

        if systemctl is-active --quiet sssd 2>/dev/null; then
            warn "SSSD запущен, но '${sample_user}' пока не найден (проверьте связь с ${DC_SHORT}.${DOMAIN} и перезагрузите HQ-CLI)."
            set_ctx "$prev_ctx"
            return 2
        else
            err "Служба sssd.service не запустилась! Диагностика:"
            systemctl status sssd --no-pager -l 2>/dev/null | head -n 18 || true
            set_ctx "$prev_ctx"
            return 1
        fi
    }

    # --- ШАГ 1 НА КАЖДОЙ МАШИНЕ: SSH-доступ и пользователь для Ansible ---
    ensure_local_ssh_access() {
        local role="${1:-${DETECTED_ROLE:-NODE}}"
        local prev_ctx="$LOG_CTX"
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

        local cur_port
        cur_port="$(detect_local_ssh_port)"
        if { [ "$role" = "HQ-RTR" ] || [ "$role" = "BR-RTR" ]; } && [ "$cur_port" = "2027" ]; then
            warn "Сейчас sshd на роутере $role слушает порт 2027 — это конфликтует с DNAT 2027 -> сервер!"
            hint "Оставьте порт 22 по умолчанию, чтобы Ansible не улетал на сервер вместо роутера."
        fi

        if [ "$(ask_yn "Проверить/настроить SSH-пользователя для Ansible на $role? (д/н)" "д")" != "y" ]; then
            set_ctx "$prev_ctx"
            return 2
        fi

        local ssh_user ssh_port ssh_pass
        ssh_user=$(ask "Логин SSH-пользователя на $role" "$def_user")
        ssh_port=$(ask_port "Порт SSH на $role" "$def_port")

        if { [ "$role" = "HQ-RTR" ] || [ "$role" = "BR-RTR" ]; } && [ "$ssh_port" = "2027" ]; then
            warn "Порт 2027 на роутере конфликтует с DNAT на сервер!"
            if [ "$(ask_yn "Поменять порт SSH роутера на безопасный 22? (д/н)" "д")" = "y" ]; then
                ssh_port="22"
            fi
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
            info "Пользователь '$ssh_user' не найден — создаю..."
            if [ -n "$def_uid" ] && ! getent passwd "$def_uid" >/dev/null 2>&1; then
                useradd -u "$def_uid" -m -s /bin/bash "$ssh_user"
                hist "useradd -u $def_uid -m -s /bin/bash $ssh_user"
            else
                useradd -m -s /bin/bash "$ssh_user"
                hist "useradd -m -s /bin/bash $ssh_user"
            fi
            need_pass="y"
        else
            info "Пользователь '$ssh_user' уже существует."
            usermod -U "$ssh_user" 2>/dev/null || true
            local cur_sh
            cur_sh="$(getent passwd "$ssh_user" | cut -d: -f7)"
            case "$cur_sh" in
                */nologin|*/false|"") usermod -s /bin/bash "$ssh_user" 2>/dev/null || true ;;
            esac
            need_pass=$(ask_yn "Задать/обновить пароль для '$ssh_user' (чтобы точно совпал с Ansible)? (д/н)" "н")
        fi

        if [ "$need_pass" = "y" ]; then
            ssh_pass=$(ask_secret "Пароль для SSH-пользователя '$ssh_user'" "$ANSIBLE_SSH_PASS")
            echo "${ssh_user}:${ssh_pass}" | chpasswd
            ANSIBLE_SSH_PASS="$ssh_pass"
            hist "passwd $ssh_user"
        fi

        local u_home
        u_home="$(getent passwd "$ssh_user" | cut -d: -f6)"
        [ -z "$u_home" ] && u_home="/home/${ssh_user}"
        mkdir -p "${u_home}/.ssh"
        chmod 700 "${u_home}/.ssh"
        touch "${u_home}/.ssh/authorized_keys"
        chmod 600 "${u_home}/.ssh/authorized_keys"
        chown -R "${ssh_user}:${ssh_user}" "${u_home}/.ssh" 2>/dev/null || true

        if [ "$role" != "HQ-CLI" ]; then
            getent group wheel >/dev/null 2>&1 && usermod -aG wheel "$ssh_user" 2>/dev/null || true
            if [ ! -f "/etc/sudoers.d/${ssh_user}" ] && [ ! -f "/etc/sudoers.d/90-${ssh_user}-nopasswd" ]; then
                printf '%s ALL=(ALL) NOPASSWD: ALL\n' "$ssh_user" > "/etc/sudoers.d/90-${ssh_user}-nopasswd"
                chmod 0440 "/etc/sudoers.d/90-${ssh_user}-nopasswd"
                hist "EDITOR=nano visudo -f /etc/sudoers.d/90-${ssh_user}-nopasswd"
            fi
        fi

        local sshd_cfg="/etc/openssh/sshd_config"
        [ -f "$sshd_cfg" ] || sshd_cfg="/etc/ssh/sshd_config"
        if [ -f "$sshd_cfg" ]; then
            if grep -Eq '^[[:space:]]*#?[[:space:]]*Port[[:space:]]+' "$sshd_cfg"; then
                sed -i -E "s/^[[:space:]]*#?[[:space:]]*Port[[:space:]].*/Port ${ssh_port}/" "$sshd_cfg"
            else
                echo "Port ${ssh_port}" >> "$sshd_cfg"
            fi

            if grep -Eq '^[[:space:]]*#?[[:space:]]*PubkeyAuthentication[[:space:]]+' "$sshd_cfg"; then
                sed -i -E 's/^[[:space:]]*#?[[:space:]]*PubkeyAuthentication[[:space:]].*/PubkeyAuthentication yes/' "$sshd_cfg"
            else
                echo "PubkeyAuthentication yes" >> "$sshd_cfg"
            fi

            if grep -Eq '^[[:space:]]*#?[[:space:]]*PasswordAuthentication[[:space:]]+' "$sshd_cfg"; then
                sed -i -E 's/^[[:space:]]*#?[[:space:]]*PasswordAuthentication[[:space:]].*/PasswordAuthentication yes/' "$sshd_cfg"
            else
                echo "PasswordAuthentication yes" >> "$sshd_cfg"
            fi

            if grep -Eq '^[[:space:]]*AllowUsers[[:space:]]+' "$sshd_cfg"; then
                if ! grep -Eq "^[[:space:]]*AllowUsers[[:space:]].*\b${ssh_user}\b" "$sshd_cfg"; then
                    sed -i -E "s/^([[:space:]]*AllowUsers[[:space:]]+.*)/\1 ${ssh_user}/" "$sshd_cfg"
                fi
            fi
            hist "nano $sshd_cfg"
        fi

        if sshd -t 2>/tmp/sshd_check_err; then
            systemctl enable --now sshd 2>/dev/null || systemctl enable --now ssh 2>/dev/null || true
            systemctl restart sshd 2>/dev/null || systemctl restart ssh 2>/dev/null || true
            hist "systemctl enable --now sshd && systemctl restart sshd"
        else
            err "Ошибка конфигурации sshd: $(cat /tmp/sshd_check_err)"
            set_ctx "$prev_ctx"
            return 1
        fi

        sleep 1
        if (systemctl is-active --quiet sshd 2>/dev/null || systemctl is-active --quiet ssh 2>/dev/null) \
            && ss -tln 2>/dev/null | grep -Eq "[:.]${ssh_port}[[:space:]]"; then
            log "SSH готов: пользователь '${ssh_user}', порт ${ssh_port} слушается."
            set_ctx "$prev_ctx"
            return 0
        else
            err "Служба sshd не слушает порт ${ssh_port}!"
            set_ctx "$prev_ctx"
            return 1
        fi
    }

    # --- Безопасный поиск свободных дисков (исключает /, /boot, /boot/efi, swap, LUKS, LVM, mdadm) ---
    detect_free_disks() {
        local excluded=" " mnt src base_disk md_dev slave disk

        for mnt in / /boot /boot/efi; do
            src="$(findmnt -no SOURCE "$mnt" 2>/dev/null || true)"
            [ -n "$src" ] || continue
            while read -r base_disk; do
                [ -n "$base_disk" ] && excluded+="${base_disk} "
            done < <(lsblk -s -no NAME,TYPE "$src" 2>/dev/null | awk '$2=="disk"{print $1}')
        done

        if command -v mdadm >/dev/null 2>&1; then
            while read -r md_dev; do
                [ -n "$md_dev" ] || continue
                while read -r base_disk; do
                    [ -n "$base_disk" ] && excluded+="${base_disk} "
                done < <(lsblk -s -no NAME,TYPE "$md_dev" 2>/dev/null | awk '$2=="disk"{print $1}')
            done < <(mdadm --detail --scan 2>/dev/null | awk '/^ARRAY/{print $2}')
        fi
        for slave in /sys/block/md*/slaves/*; do
            [ -e "$slave" ] || continue
            src="/dev/$(basename "$slave")"
            while read -r base_disk; do
                [ -n "$base_disk" ] && excluded+="${base_disk} "
            done < <(lsblk -s -no NAME,TYPE "$src" 2>/dev/null | awk '$2=="disk"{print $1}')
        done

        while read -r disk; do
            [ -n "$disk" ] || continue
            [[ "$excluded" == *" ${disk} "* ]] && continue
            grep -q "/dev/${disk}" /proc/swaps 2>/dev/null && continue

            local busy=0 line_type line_fs line_mnt
            while read -r _ line_type line_fs line_mnt; do
                case "$line_type" in
                    crypt|lvm|raid*|linear|multipath) busy=1; break ;;
                esac
                case "$line_fs" in
                    swap|crypto_LUKS|LVM2_member|linux_raid_member) busy=1; break ;;
                esac
                [ -n "${line_mnt:-}" ] && { busy=1; break; }
            done < <(lsblk -nr -o NAME,TYPE,FSTYPE,MOUNTPOINTS "/dev/${disk}" 2>/dev/null)

            [ "$busy" -eq 0 ] && echo "/dev/${disk}"
        done < <(lsblk -dn -o NAME,TYPE 2>/dev/null | awk '$2=="disk"{print $1}')
    }

    # --- Монтирование и Preflight ISO (с поддержкой обрезанных 8.3 имён и урезанных образов) ---
    mount_iso_source() {
        local src="$1"
        mkdir -p "$ISO_MOUNT"
        if mountpoint -q "$ISO_MOUNT"; then
            umount "$ISO_MOUNT" 2>/dev/null || true
        fi

        if [ -b "$src" ]; then
            mount -o ro "$src" "$ISO_MOUNT" || return 1
            hist "mkdir -p $ISO_MOUNT && mount -o ro $src $ISO_MOUNT"
        elif [ -f "$src" ]; then
            mount -o loop,ro "$src" "$ISO_MOUNT" || return 1
            hist "mkdir -p $ISO_MOUNT && mount -o loop,ro $src $ISO_MOUNT"
        elif [ -d "$src" ]; then
            mount --bind "$src" "$ISO_MOUNT" || return 1
        else
            return 1
        fi
        mountpoint -q "$ISO_MOUNT"
    }

    find_compose_in_iso() {
        local f=""
        f="$(find "$ISO_MOUNT" -maxdepth 6 -type f \( -iname 'compose.y*' -o -iname 'docker-compose.y*' -o -iname 'compos*.y*' -o -iname 'docker~*.y*' \) 2>/dev/null | head -n 1 || true)"
        [ -n "$f" ] && { echo "$f"; return 0; }
        local cand
        while read -r cand; do
            [ -f "$cand" ] || continue
            grep -Eq '^[[:space:]]*services[[:space:]]*:' "$cand" 2>/dev/null && { echo "$cand"; return 0; }
        done < <(find "$ISO_MOUNT" -maxdepth 6 -type f \( -iname '*.yml' -o -iname '*.yaml' -o -iname '*.yam' \) 2>/dev/null)
        return 1
    }

    preflight_iso_check() {
        local mode="${1:-all}"
        local prev_ctx="$LOG_CTX"
        set_ctx "${prev_ctx}:ISO"

        ISO_FOUND_COMPOSE=""
        ISO_FOUND_INDEX=""
        ISO_FOUND_DUMP=""
        ISO_FOUND_LOGO=""
        ISO_ALLOW_AUTOGEN_COMPOSE=0

        while true; do
            if ! mountpoint -q "$ISO_MOUNT"; then
                info "Образ Additional.iso ещё не смонтирован. Подключённые приводы:"
                lsblk -o NAME,SIZE,TYPE,LABEL,MOUNTPOINTS 2>/dev/null || lsblk
                hint "Обычно это привод с меткой Additional (/dev/sr0 или /dev/sr1). Нажмите Enter, если подходит значение в скобках."
                ISO_DEV=$(ask "Устройство (/dev/sr*), файл .iso или папка Additional" "$ISO_DEV")
                if ! mount_iso_source "$ISO_DEV"; then
                    err "Не удалось смонтировать '$ISO_DEV' в $ISO_MOUNT"
                    [ "$(ask_yn "Указать другой путь и повторить? (д/н)" "д")" = "y" ] && continue
                    set_ctx "$prev_ctx"
                    return 1
                fi
            fi

            local has_web_dir=0 has_docker_dir=0 tar_count=0
            [ -n "$(find "$ISO_MOUNT" -maxdepth 3 -type d -iname 'web*' 2>/dev/null | head -n 1)" ] && has_web_dir=1
            [ -n "$(find "$ISO_MOUNT" -maxdepth 3 -type d -iname 'dock*' 2>/dev/null | head -n 1)" ] && has_docker_dir=1
            tar_count="$(find "$ISO_MOUNT" -maxdepth 6 -type f \( -iname '*.tar' -o -iname '*.tar.gz' -o -iname '*.tgz' -o -iname '*.ta' \) 2>/dev/null | wc -l)"

            local critical_fail=0
            if [ "$has_web_dir" -eq 0 ] && [ "$has_docker_dir" -eq 0 ] && [ "$tar_count" -eq 0 ]; then
                err "В $ISO_MOUNT нет маркеров Additional.iso (web/, docker/, *.tar). Похоже, смонтирован дистрибутив."
                critical_fail=1
            fi

            if [ "$critical_fail" -eq 0 ] && { [ "$mode" = "web" ] || [ "$mode" = "all" ]; }; then
                ISO_FOUND_INDEX="$(find "$ISO_MOUNT" -maxdepth 6 -type f \( -iname 'index.php' -o -iname 'index.ph*' \) 2>/dev/null | head -n 1 || true)"
                ISO_FOUND_DUMP="$(find "$ISO_MOUNT" -maxdepth 6 -type f \( -iname '*.sql' -o -iname '*.sq*' \) 2>/dev/null | head -n 1 || true)"
                ISO_FOUND_LOGO="$(find "$ISO_MOUNT" -maxdepth 6 -type f \( -iname 'logo.png' -o -iname 'logo.pn*' \) 2>/dev/null | head -n 1 || true)"
                [ -z "$ISO_FOUND_INDEX" ] && { err "Preflight [web]: не найден index.php"; critical_fail=1; }
                [ -z "$ISO_FOUND_DUMP" ]  && { err "Preflight [web]: не найден дамп *.sql"; critical_fail=1; }
                [ -z "$ISO_FOUND_LOGO" ]  && warn "Preflight [web]: файл logo.png не найден (некритично)"
            fi

            if [ "$critical_fail" -eq 0 ] && { [ "$mode" = "docker" ] || [ "$mode" = "all" ]; }; then
                ISO_FOUND_COMPOSE="$(find_compose_in_iso || true)"
                if [ "$tar_count" -lt 1 ]; then
                    err "Preflight [docker]: не найдено ни одного образа *.tar"
                    critical_fail=1
                fi
                if [ -z "$ISO_FOUND_COMPOSE" ] && [ "$critical_fail" -eq 0 ]; then
                    warn "Preflight [docker]: compose.yaml не найден в $ISO_MOUNT."
                    info "Фактическое содержимое $ISO_MOUNT:"
                    find "$ISO_MOUNT" -maxdepth 4 2>/dev/null | sed 's/^/  /'
                    local custom_comp
                    custom_comp=$(ask "Путь к compose-файлу вручную (или Enter для автогенерации из образов)" "")
                    if [ -n "$custom_comp" ] && [ -f "$custom_comp" ]; then
                        ISO_FOUND_COMPOSE="$custom_comp"
                    elif [ "$(ask_yn "Сгенерировать compose.yaml автоматически с автоанализом образа? (д/н)" "д")" = "y" ]; then
                        ISO_ALLOW_AUTOGEN_COMPOSE=1
                    else
                        critical_fail=1
                    fi
                fi
            fi

            if [ "$critical_fail" -eq 0 ]; then
                log "Preflight ISO ($mode) пройден: $ISO_MOUNT"
                [ -n "$ISO_FOUND_COMPOSE" ] && info "  compose: $ISO_FOUND_COMPOSE"
                [ "$ISO_ALLOW_AUTOGEN_COMPOSE" -eq 1 ] && info "  compose: автогенерация с анализом кода контейнера"
                [ -n "$ISO_FOUND_INDEX" ]   && info "  index:   $ISO_FOUND_INDEX"
                [ -n "$ISO_FOUND_DUMP" ]    && info "  dump:    $ISO_FOUND_DUMP"
                set_ctx "$prev_ctx"
                return 0
            fi

            info "Содержимое $ISO_MOUNT:"
            find "$ISO_MOUNT" -maxdepth 3 2>/dev/null | sed 's/^/  /'

            if [ "$(ask_yn "Указать другой ISO/привод/папку и повторить? (д/н)" "д")" = "y" ]; then
                umount "$ISO_MOUNT" 2>/dev/null || true
                lsblk -o NAME,SIZE,TYPE,LABEL,MOUNTPOINTS 2>/dev/null || lsblk
                ISO_DEV=$(ask "Новый путь к ISO / устройству / папке" "$ISO_DEV")
                mount_iso_source "$ISO_DEV" || err "Не удалось смонтировать '$ISO_DEV'"
            else
                set_ctx "$prev_ctx"
                return 1
            fi
        done
    }

    # --- Гарантированный запуск MariaDB на ALT Linux ---
    ensure_mariadb_running() {
        local prev_ctx="$LOG_CTX"
        set_ctx "${prev_ctx}:MARIADB"
        MDB_CONN_ARGS=(-u root)

        if [ ! -d /var/lib/mysql/mysql ]; then
            info "Инициализация системной БД MariaDB..."
            mkdir -p /var/lib/mysql
            if command -v mariadb-install-db >/dev/null 2>&1; then
                mariadb-install-db --user=mysql --datadir=/var/lib/mysql >/dev/null 2>&1 || true
            elif command -v mysql_install_db >/dev/null 2>&1; then
                mysql_install_db --user=mysql --datadir=/var/lib/mysql >/dev/null 2>&1 || true
            fi
        fi

        mkdir -p /var/lib/mysql /var/run/mysqld /var/log/mysqld
        chown -R mysql:mysql /var/lib/mysql /var/run/mysqld /var/log/mysqld 2>/dev/null || true

        systemctl enable --now mysqld >/dev/null 2>&1 || systemctl enable --now mariadb >/dev/null 2>&1 || true
        systemctl restart mysqld >/dev/null 2>&1 || systemctl restart mariadb >/dev/null 2>&1 || true
        hist "systemctl enable --now mysqld"

        local waited=0 sock_path=""
        while [ "$waited" -lt 20 ]; do
            if mariadb-admin -u root ping >/dev/null 2>&1 || mysqladmin -u root ping >/dev/null 2>&1; then
                MDB_CONN_ARGS=(-u root)
                log "MariaDB запущена и отвечает через локальный сокет."
                set_ctx "$prev_ctx"
                return 0
            fi

            for sock_path in /var/lib/mysql/mysql.sock /var/run/mysqld/mysqld.sock /run/mysqld/mysqld.sock /tmp/mysql.sock; do
                if [ -S "$sock_path" ] && mariadb-admin -u root --socket="$sock_path" ping >/dev/null 2>&1; then
                    MDB_CONN_ARGS=(-u root "--socket=${sock_path}")
                    if [ "$sock_path" != "/var/lib/mysql/mysql.sock" ] && [ ! -e /var/lib/mysql/mysql.sock ]; then
                        ln -sf "$sock_path" /var/lib/mysql/mysql.sock 2>/dev/null || true
                    fi
                    log "MariaDB отвечает через сокет $sock_path."
                    set_ctx "$prev_ctx"
                    return 0
                fi
            done

            if mariadb-admin -u root -h 127.0.0.1 --protocol=tcp ping >/dev/null 2>&1; then
                MDB_CONN_ARGS=(-u root -h 127.0.0.1 --protocol=tcp)
                log "MariaDB отвечает по TCP 127.0.0.1:3306."
                set_ctx "$prev_ctx"
                return 0
            fi

            sleep 1
            waited=$((waited + 1))
        done

        err "MariaDB не ответила за 20 секунд:"
        systemctl status mysqld mariadb --no-pager -l 2>/dev/null | head -n 18 || true
        set_ctx "$prev_ctx"
        return 1
    }

    # --- Chrony-клиент (с реальной проверкой Leap status = Normal) ---
    setup_chrony_client() {
        local ntp_ip="$1"
        local prev_ctx="$LOG_CTX"
        set_ctx "${prev_ctx}:CHRONY"

        log "Настройка клиента NTP (chrony -> $ntp_ip)"
        systemctl stop systemd-timesyncd ntpd ntp 2>/dev/null || true
        systemctl disable systemd-timesyncd ntpd ntp 2>/dev/null || true

        apt_install chrony || { err "Не удалось установить chrony"; set_ctx "$prev_ctx"; return 1; }

        local conf="/etc/chrony.conf"
        [ -f /etc/chrony/chrony.conf ] && conf="/etc/chrony/chrony.conf"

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
                seen=1
                trk="$(chronyc -n tracking 2>/dev/null || true)"
                if grep -qiE 'Leap status[[:space:]]*:[[:space:]]*Normal' <<< "$trk"; then
                    synced=1
                    break
                fi
                if [ "$waited" -eq 4 ] || [ "$waited" -eq 9 ]; then
                    chronyc makestep >/dev/null 2>&1 || true
                fi
            fi
            sleep 1
            waited=$((waited + 1))
        done

        chronyc -n sources 2>/dev/null || true
        chronyc -n tracking 2>/dev/null || true
        hist "chronyc -n sources && chronyc -n tracking"

        if [ "$synced" -eq 1 ]; then
            log "Chrony синхронизирован с $ntp_ip (Leap status: Normal)."
            set_ctx "$prev_ctx"
            return 0
        elif [ "$seen" -eq 1 ]; then
            err "Chrony видит $ntp_ip, но статус всё ещё Not synchronised! Убедитесь, что на ISP настроен чистый 'local stratum 5' без 'server 127.0.0.1'."
            set_ctx "$prev_ctx"
            return 1
        else
            err "Chrony не видит источник $ntp_ip."
            ping -c 1 -W 2 "$ntp_ip" >/dev/null 2>&1 || err "Нет ping до $ntp_ip!"
            set_ctx "$prev_ctx"
            return 1
        fi
    }

    # --- Интерактивный DNAT (БЕЗ ограничения -i ens19, строго по -d <ext_ip>, защита от спама/дублей) ---
    setup_router_dnat_interactive() {
        local ext_if="$1"
        local ext_ip="$2"
        shift 2
        local -a rules=("$@")
        local max_rules=20
        local prev_ctx="$LOG_CTX"
        set_ctx "${prev_ctx}:DNAT"

        log "Включение ip_forward и настройка DNAT для IP $ext_ip (доступен с ISP и с HQ-CLI)"
        for f in /etc/net/sysctl.conf /etc/sysctl.conf; do
            if [ -f "$f" ] && grep -q '^[[:space:]]*net\.ipv4\.ip_forward' "$f"; then
                sed -i -E 's/^[[:space:]]*net\.ipv4\.ip_forward.*/net.ipv4.ip_forward = 1/' "$f"
            elif [ -f "$f" ]; then
                echo 'net.ipv4.ip_forward = 1' >> "$f"
            fi
        done
        sysctl -w net.ipv4.ip_forward=1 >/dev/null 2>&1 || true
        hist "nano /etc/net/sysctl.conf && sysctl -p"

        while true; do
            printf '\n\033[1;36mСписок правил DNAT (%d/%d) для %s:\033[0m\n' "${#rules[@]}" "$max_rules" "$ext_ip"
            local idx=0 r p_r ep_r dip_r dp_r
            if [ "${#rules[@]}" -gt 0 ]; then
                for r in "${rules[@]}"; do
                    IFS=':' read -r p_r ep_r dip_r dp_r <<< "$r"
                    printf '  [%d] %s:%s  -->  %s:%s\n' "$((idx + 1))" "$p_r" "$ep_r" "$dip_r" "$dp_r"
                    idx=$((idx + 1))
                done
            fi
            echo "  Действия: [Enter/1] Применить | [2] Добавить правило | [3] Удалить правило"
            local act=""
            read -r -p "Выберите действие [1]: " act
            act="${act:-1}"

            case "$act" in
                1)
                    [ "${#rules[@]}" -eq 0 ] && { warn "Список правил пуст."; continue; }
                    break
                    ;;
                2)
                    if [ "${#rules[@]}" -ge "$max_rules" ]; then
                        err "Достигнут лимит ($max_rules правил)."
                        continue
                    fi
                    local n_proto="" n_eport n_dip n_dport
                    while true; do
                        n_proto="$(ask "Протокол (tcp/udp)" "tcp")"
                        n_proto="${n_proto,,}"
                        [ "$n_proto" = "tcp" ] || [ "$n_proto" = "udp" ] && break
                        err "Допустимы только tcp или udp"
                    done
                    n_eport="$(ask_port "Внешний порт на роутере" "8080")"
                    n_dip="$(ask_ip "Внутренний IP сервера" "$HQ_SRV_IP")"
                    n_dport="$(ask_port "Внутренний порт сервиса" "80")"
                    local new_rule="${n_proto}:${n_eport}:${n_dip}:${n_dport}"

                    local exact_dup=0 conflict_idx=-1
                    idx=0
                    if [ "${#rules[@]}" -gt 0 ]; then
                        for r in "${rules[@]}"; do
                            [ "$r" = "$new_rule" ] && { exact_dup=1; break; }
                            IFS=':' read -r p_r ep_r _ _ <<< "$r"
                            [ "$p_r" = "$n_proto" ] && [ "$ep_r" = "$n_eport" ] && conflict_idx="$idx"
                            idx=$((idx + 1))
                        done
                    fi

                    if [ "$exact_dup" -eq 1 ]; then
                        warn "Правило '$new_rule' уже есть — дубликат отклонён."
                    elif [ "$conflict_idx" -ge 0 ]; then
                        warn "Внешний порт ${n_proto}/${n_eport} уже занят правилом: ${rules[$conflict_idx]}"
                        if [ "$(ask_yn "Заменить существующее правило на $new_rule? (д/н)" "н")" = "y" ]; then
                            rules[$conflict_idx]="$new_rule"
                        fi
                    else
                        rules+=("$new_rule")
                    fi
                    ;;
                3)
                    [ "${#rules[@]}" -eq 0 ] && { warn "Список уже пуст."; continue; }
                    local del_n
                    del_n="$(ask_int_range "Номер правила для удаления" "1" 1 "${#rules[@]}")"
                    local -a new_arr=()
                    local i=0
                    for r in "${rules[@]}"; do
                        [ "$i" -ne $((del_n - 1)) ] && new_arr+=("$r")
                        i=$((i + 1))
                    done
                    rules=("${new_arr[@]}")
                    ;;
                *) err "Введите 1, 2 или 3." ;;
            esac
        done

        local proto eport dip dport
        for r in "${rules[@]}"; do
            IFS=':' read -r proto eport dip dport <<< "$r"
            # Чистим старые широкие правила (без -d) и старые правила с жёстким -i $ext_if
            iptables -t nat -D PREROUTING -p "$proto" --dport "$eport" -j DNAT --to-destination "${dip}:${dport}" 2>/dev/null || true
            iptables -t nat -D PREROUTING -i "$ext_if" -d "$ext_ip" -p "$proto" --dport "$eport" -j DNAT --to-destination "${dip}:${dport}" 2>/dev/null || true

            # Ставим точечный DNAT строго на внешний IP роутера (-d $ext_ip) — работает и с ISP, и с HQ-CLI
            if ! iptables -t nat -C PREROUTING -d "$ext_ip" -p "$proto" --dport "$eport" -j DNAT --to-destination "${dip}:${dport}" 2>/dev/null; then
                iptables -t nat -I PREROUTING 1 -d "$ext_ip" -p "$proto" --dport "$eport" -j DNAT --to-destination "${dip}:${dport}"
            fi
            hist "iptables -t nat -I PREROUTING 1 -d $ext_ip -p $proto --dport $eport -j DNAT --to-destination ${dip}:${dport}"
        done

        if ! iptables -t nat -C POSTROUTING -o "$ext_if" -j MASQUERADE 2>/dev/null; then
            iptables -t nat -A POSTROUTING -o "$ext_if" -j MASQUERADE
        fi
        iptables -P FORWARD ACCEPT

        mkdir -p /etc/sysconfig
        iptables-save > /etc/sysconfig/iptables
        hist "iptables-save > /etc/sysconfig/iptables"
        systemctl enable --now iptables >/dev/null 2>&1 || true

        local all_ok=0
        for r in "${rules[@]}"; do
            IFS=':' read -r proto eport dip dport <<< "$r"
            if ! iptables -t nat -C PREROUTING -d "$ext_ip" -p "$proto" --dport "$eport" -j DNAT --to-destination "${dip}:${dport}" 2>/dev/null; then
                err "Правило DNAT не подтверждено: -d $ext_ip $proto:$eport -> $dip:$dport"
                all_ok=1
            fi
        done

        iptables -t nat -L PREROUTING -n -v --line-numbers
        set_ctx "$prev_ctx"
        return "$all_ok"
    }

    # --- Preview ---
    preview_machine() {
        local m="$1"
        printf '\n\033[1;35m=== ПЛАН НАСТРОЙКИ: %s ===\033[0m\n' "$m"
        case "$m" in
            ISP)
                echo "  • Шаг 1: проверка SSH-доступа (${USER_ISP}, порт ${SSH_PORT_ISP})"
                echo "  • Шаг 2: Chrony NTP-сервер (чистый local stratum ${ISP_STRATUM}, без петли 127.0.0.1)"
                echo "  • Шаг 3: (опционально) Nginx reverse proxy для web.${DOMAIN} -> ${HQ_RTR_EXT_IP}:${HQ_RTR_DNAT_WEB_PORT} и docker.${DOMAIN} -> ${BR_RTR_EXT_IP}:${BR_RTR_DNAT_DOCKER_PORT}"
                ;;
            HQ-RTR)
                echo "  • Шаг 1: SSH-доступ для Ansible (${USER_HQ_RTR}, порт 22 — без конфликта с DNAT 2027)"
                echo "  • Шаг 2: DNS -> ${HQ_SRV_IP} в etcnet и resolv.conf"
                echo "  • Шаг 3: DNAT на ${HQ_RTR_EXT_IP} (доступно с ISP и HQ-CLI): ${HQ_RTR_DNAT_WEB_PORT} -> ${HQ_SRV_IP}:${WEB_PORT}, ${SSH_PORT_HQ_SRV} -> ${HQ_SRV_IP}:${SSH_PORT_HQ_SRV}"
                ;;
            BR-RTR)
                echo "  • Шаг 1: SSH-доступ для Ansible (${USER_BR_RTR}, порт 22)"
                echo "  • Шаг 2: DNS -> ${HQ_SRV_IP} в etcnet и resolv.conf"
                echo "  • Шаг 3: Chrony-клиент -> ${ISP_NTP_IP}"
                echo "  • Шаг 4: DNAT на ${BR_RTR_EXT_IP} (доступно с ISP и HQ-CLI): ${BR_RTR_DNAT_DOCKER_PORT} -> ${BR_SRV_IP}:${DOCKER_PORT}, ${SSH_PORT_BR_SRV} -> ${BR_SRV_IP}:${SSH_PORT_BR_SRV}"
                ;;
            HQ-SRV)
                echo "  • Шаг 1: SSH-доступ для Ansible (${USER_HQ_SRV}, порт ${SSH_PORT_HQ_SRV})"
                echo "  • Шаг 2: DNS (127.0.0.1 + SRV-записи ${DC_SHORT}.${DOMAIN})"
                echo "  • Шаг 3: RAID ${RAID_DEV} (уровень ${RAID_LEVEL}, ${RAID_FS}) -> ${RAID_MOUNT}"
                echo "  • Шаг 4: NFS-сервер ${NFS_EXPORT_DIR} -> ${HQ_CLI_NET} (с insecure и правами 777)"
                echo "  • Шаг 5: Chrony-клиент -> ${ISP_NTP_IP}"
                echo "  • Шаг 6: Web (Apache+PHP+MariaDB, БД=${WEB_DB_NAME}, юзер=${WEB_DB_USER}, порт=${WEB_PORT}, ISO=${ISO_DEV})"
                ;;
            BR-SRV)
                echo "  • Шаг 1: SSH-доступ (${USER_BR_SRV}, порт ${SSH_PORT_BR_SRV})"
                echo "  • Шаг 2: Samba DC (${DOMAIN}, группа=${HQ_GROUP}, юзеры=${HQ_USER_PREFIX}${HQ_USER_START}..$((HQ_USER_START+HQ_USER_COUNT-1)) + Samba DNS)"
                echo "  • Шаг 3: Chrony-клиент -> ${ISP_NTP_IP}"
                echo "  • Шаг 4: Docker (${DOCKER_PROJECT}, порт=${DOCKER_PORT}, автоанализ DB_TYPE и порта Uvicorn/8000, ISO=${ISO_DEV})"
                echo "  • Шаг 5: Ansible (${ANSIBLE_DIR}, 4 узла: hq-srv, hq-cli, hq-rtr, br-rtr)"
                ;;
            HQ-CLI)
                echo "  • Шаг 1: SSH-доступ для Ansible (${USER_HQ_CLI}, порт ${SSH_PORT_HQ_CLI})"
                echo "  • Шаг 2: Chrony-клиент -> ${ISP_NTP_IP}"
                echo "  • Шаг 3: NFS-клиент ${HQ_SRV_IP}:${NFS_EXPORT_DIR} -> ${CLI_NFS_MOUNT} + nfs:// закладка в проводнике"
                echo "  • Шаг 4: Браузер (${BROWSER_PKG})"
                echo "  • Шаг 5: Ввод в домен ${DOMAIN}, чистый SSSD (без default_domain_suffix) + keytab, удаление попапа 'Новый билет' + sudoers (${SUDO_CMDS}) + памятка"
                ;;
            HQ-CLI-SUDO)
                echo "  • Проверка/починка SSSD + настройка /etc/sudoers.d/hq_restricted для группы ${HQ_GROUP}: ${SUDO_CMDS} + памятка"
                ;;
        esac
        hint "Нажатие Enter принимает значение по умолчанию в [скобках]."
        echo ""
    }

    # --- 1. ISP (Chrony stratum 5 + опциональный Nginx reverse proxy для web/docker.${DOMAIN}) ---
    setup_isp() {
        set_ctx "ISP"
        fix_boot_hang
        local st_ssh="skip" st_chrony="no" st_nginx="skip"

        ensure_local_ssh_access "ISP"
        case $? in 0) st_ssh="yes" ;; 1) st_ssh="no" ;; esac

        ISP_STRATUM=$(ask_int_range "Stratum сервера chrony на ISP" "$ISP_STRATUM" 1 15)
        ISP_NTP_ALLOW=$(ask "Разрешённые подсети (allow)" "$ISP_NTP_ALLOW")
        hint "Чтобы ISP гарантированно отдавал ровно Stratum ${ISP_STRATUM} и клиенты синхронизировались мгновенно — выберите 'н'."
        local use_upstream
        use_upstream=$(ask_yn "Подключить внешний upstream pool (перекроет stratum ${ISP_STRATUM} при наличии интернета)? (д/н)" "н")
        local upstream_pool="pool.ntp.org"
        [ "$use_upstream" = "y" ] && upstream_pool=$(ask "Вышестоящий NTP pool/server" "$upstream_pool")

        set_ctx "ISP:CHRONY"
        systemctl stop systemd-timesyncd ntpd ntp 2>/dev/null || true
        systemctl disable systemd-timesyncd ntpd ntp 2>/dev/null || true

        if apt_install chrony; then
            local conf="/etc/chrony.conf"
            [ -f /etc/chrony/chrony.conf ] && conf="/etc/chrony/chrony.conf"
            {
                if [ "$use_upstream" = "y" ]; then
                    echo "pool ${upstream_pool} iburst"
                else
                    echo "#pool ${upstream_pool} iburst"
                fi
                cat <<EOF
driftfile /var/lib/chrony/drift
makestep 1.0 3
rtcsync
allow ${ISP_NTP_ALLOW}
local stratum ${ISP_STRATUM}
EOF
            } > "$conf"
            hist "nano $conf"

            systemctl enable --now chronyd 2>/dev/null || systemctl enable --now chrony 2>/dev/null || true
            systemctl restart chronyd 2>/dev/null || systemctl restart chrony 2>/dev/null || true
            hist "systemctl enable --now chronyd && systemctl restart chronyd"
            sleep 3

            local trk=""
            trk="$(chronyc -n tracking 2>/dev/null || true)"
            printf '%s\n' "$trk"
            hist "chronyc -n tracking"

            if (systemctl is-active --quiet chronyd 2>/dev/null || systemctl is-active --quiet chrony 2>/dev/null) \
                && grep -qiE 'Leap status[[:space:]]*:[[:space:]]*Normal' <<< "$trk"; then
                log "Chrony на ISP готов и раздаёт время (Leap status: Normal)."
                st_chrony="yes(stratum=${ISP_STRATUM})"
            else
                err "Chrony на ISP не перешёл в статус Normal!"
            fi
        else
            err "Не удалось установить chrony"
        fi

        # Опциональный Nginx Reverse Proxy на ISP (чтобы web.au-team.irpo и docker.au-team.irpo открывались уже сейчас)
        set_ctx "ISP:NGINX"
        hint "По экзамену обратный прокси Nginx относится к Модулю 3, но включение здесь откроет доступ по доменам web.${DOMAIN} и docker.${DOMAIN} уже сейчас."
        if [ "$(ask_yn "Поднять Nginx reverse proxy на ISP для web.${DOMAIN} и docker.${DOMAIN}? (д/н)" "д")" = "y" ]; then
            st_nginx="no"
            DOMAIN=$(ask_domain "Домен сайтов" "$DOMAIN")
            HQ_RTR_EXT_IP=$(ask_ip "Внешний IP HQ-RTR (для web.${DOMAIN})" "$HQ_RTR_EXT_IP")
            HQ_RTR_DNAT_WEB_PORT=$(ask_port "DNAT-порт веб-сайта на HQ-RTR" "$HQ_RTR_DNAT_WEB_PORT")
            BR_RTR_EXT_IP=$(ask_ip "Внешний IP BR-RTR (для docker.${DOMAIN})" "$BR_RTR_EXT_IP")
            BR_RTR_DNAT_DOCKER_PORT=$(ask_port "DNAT-порт Docker на BR-RTR" "$BR_RTR_DNAT_DOCKER_PORT")

            if apt_install nginx; then
                mkdir -p /etc/nginx/sites-available.d /etc/nginx/sites-enabled.d
                cat > /etc/nginx/sites-available.d/proxy.conf <<EOF
server {
    listen 80;
    server_name web.${DOMAIN};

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
                if [ -f /etc/nginx/nginx.conf ] && ! grep -q 'sites-enabled\.d' /etc/nginx/nginx.conf; then
                    sed -i '/http[[:space:]]*{/a \    include /etc/nginx/sites-enabled.d/*.conf;' /etc/nginx/nginx.conf
                fi
                hist "nano /etc/nginx/sites-available.d/proxy.conf"

                if nginx -t; then
                    systemctl enable --now nginx >/dev/null 2>&1 || true
                    systemctl restart nginx >/dev/null 2>&1 || true
                    hist "nginx -t && systemctl enable --now nginx && systemctl restart nginx"
                    sleep 1
                    if systemctl is-active --quiet nginx && ss -tln 2>/dev/null | grep -Eq '[:.]80[[:space:]]'; then
                        log "Nginx reverse proxy запущен: web.${DOMAIN} -> ${HQ_RTR_EXT_IP}:${HQ_RTR_DNAT_WEB_PORT}, docker.${DOMAIN} -> ${BR_RTR_EXT_IP}:${BR_RTR_DNAT_DOCKER_PORT}"
                        st_nginx="yes"
                    else
                        err "Nginx не слушает порт 80"
                    fi
                else
                    err "Ошибка конфигурации nginx -t"
                fi
            else
                err "Не удалось установить nginx"
            fi
        fi

        save_profile
        flush_clean_history
        print_summary "ISP" "SSH=${st_ssh}" "chrony=${st_chrony}" "nginx=${st_nginx}"
    }

    # --- 2. HQ-RTR ---
    setup_hq_rtr() {
        set_ctx "HQ-RTR"
        fix_boot_hang
        local st_ssh="skip" st_dns="skip" st_dnat="no" st_chrony="skip"

        ensure_local_ssh_access "HQ-RTR"
        case $? in 0) st_ssh="yes" ;; 1) st_ssh="no" ;; esac

        info "Текущие сетевые интерфейсы:"
        ip -br -4 a
        HQ_RTR_EXT_IF=$(ask "Внешний интерфейс HQ-RTR (->ISP)" "$HQ_RTR_EXT_IF")
        HQ_RTR_EXT_IP=$(ask_ip "Внешний IP HQ-RTR (без маски)" "$HQ_RTR_EXT_IP")
        HQ_SRV_IP=$(ask_ip "IP-адрес HQ-SRV" "$HQ_SRV_IP")

        set_ctx "HQ-RTR:DNS"
        apply_etcnet_dns "$HQ_SRV_IP" "77.88.8.7" "$HQ_RTR_EXT_IF"
        if getent ahostsv4 "hq-srv.${DOMAIN}" >/dev/null 2>&1; then
            log "DNS на HQ-RTR работает через ${HQ_SRV_IP}"
            st_dns="yes"
        else
            warn "DNS hq-srv.${DOMAIN} пока не ответил (проверьте bind на HQ-SRV)"
            st_dns="no"
        fi

        set_ctx "HQ-RTR"
        local ext_ssh_port
        HQ_RTR_DNAT_WEB_PORT=$(ask_port "Внешний порт для веб-приложения HQ-SRV" "$HQ_RTR_DNAT_WEB_PORT")
        WEB_PORT=$(ask_port "Внутренний порт веб-сервера на HQ-SRV" "$WEB_PORT")
        ext_ssh_port=$(ask_port "Внешний порт для SSH на HQ-SRV" "$SSH_PORT_HQ_SRV")
        SSH_PORT_HQ_SRV=$(ask_port "Внутренний порт SSH на HQ-SRV" "$SSH_PORT_HQ_SRV")

        setup_router_dnat_interactive "$HQ_RTR_EXT_IF" "$HQ_RTR_EXT_IP" \
            "tcp:${HQ_RTR_DNAT_WEB_PORT}:${HQ_SRV_IP}:${WEB_PORT}" \
            "tcp:${ext_ssh_port}:${HQ_SRV_IP}:${SSH_PORT_HQ_SRV}" && st_dnat="yes"

        if [ "$(ask_yn "Настроить chrony-клиент на HQ-RTR? (д/н)" "н")" = "y" ]; then
            ISP_NTP_IP=$(ask_ip "IP-адрес NTP-сервера ISP" "$ISP_NTP_IP")
            setup_chrony_client "$ISP_NTP_IP" && st_chrony="yes" || st_chrony="no"
        fi

        save_profile
        flush_clean_history
        print_summary "HQ-RTR" "SSH=${st_ssh}" "DNS=${st_dns}" "DNAT=${st_dnat}" "chrony=${st_chrony}"
    }

    # --- 3. BR-RTR ---
    setup_br_rtr() {
        set_ctx "BR-RTR"
        fix_boot_hang
        local st_ssh="skip" st_dns="skip" st_chrony="no" st_dnat="no"

        ensure_local_ssh_access "BR-RTR"
        case $? in 0) st_ssh="yes" ;; 1) st_ssh="no" ;; esac

        info "Текущие сетевые интерфейсы:"
        ip -br -4 a
        ISP_NTP_IP=$(ask_ip "IP-адрес NTP-сервера ISP" "$ISP_NTP_IP")
        BR_RTR_EXT_IF=$(ask "Внешний интерфейс BR-RTR (->ISP)" "$BR_RTR_EXT_IF")
        BR_RTR_EXT_IP=$(ask_ip "Внешний IP BR-RTR (без маски)" "$BR_RTR_EXT_IP")
        HQ_SRV_IP=$(ask_ip "IP-адрес HQ-SRV (для DNS)" "$HQ_SRV_IP")
        BR_SRV_IP=$(ask_ip "IP-адрес BR-SRV" "$BR_SRV_IP")

        set_ctx "BR-RTR:DNS"
        apply_etcnet_dns "$HQ_SRV_IP" "77.88.8.7" "$BR_RTR_EXT_IF"
        getent ahostsv4 "hq-srv.${DOMAIN}" >/dev/null 2>&1 && st_dns="yes" || st_dns="no"

        set_ctx "BR-RTR"
        local ext_ssh_port
        BR_RTR_DNAT_DOCKER_PORT=$(ask_port "Внешний порт для Docker-приложения BR-SRV" "$BR_RTR_DNAT_DOCKER_PORT")
        DOCKER_PORT=$(ask_port "Внутренний порт Docker-приложения на BR-SRV" "$DOCKER_PORT")
        ext_ssh_port=$(ask_port "Внешний порт для SSH на BR-SRV" "$SSH_PORT_BR_SRV")
        SSH_PORT_BR_SRV=$(ask_port "Внутренний порт SSH на BR-SRV" "$SSH_PORT_BR_SRV")

        setup_chrony_client "$ISP_NTP_IP" && st_chrony="yes"
        setup_router_dnat_interactive "$BR_RTR_EXT_IF" "$BR_RTR_EXT_IP" \
            "tcp:${BR_RTR_DNAT_DOCKER_PORT}:${BR_SRV_IP}:${DOCKER_PORT}" \
            "tcp:${ext_ssh_port}:${BR_SRV_IP}:${SSH_PORT_BR_SRV}" && st_dnat="yes"

        save_profile
        flush_clean_history
        print_summary "BR-RTR" "SSH=${st_ssh}" "DNS=${st_dns}" "chrony=${st_chrony}" "DNAT=${st_dnat}"
    }

    # --- 4. HQ-SRV ---
    setup_hq_srv() {
        set_ctx "HQ-SRV"
        fix_boot_hang
        local st_ssh="skip" st_srv="skip" st_raid="skip" st_nfs="skip" st_chrony="skip" st_web="skip"

        ensure_local_ssh_access "HQ-SRV"
        case $? in 0) st_ssh="yes" ;; 1) st_ssh="no" ;; esac

        DOMAIN=$(ask_domain "Домен организации" "$DOMAIN")
        AD_REALM="${DOMAIN^^}"
        DC_SHORT=$(ask "Короткое имя контроллера домена (DC)" "$DC_SHORT")

        # 4.1 DNS (127.0.0.1 + SRV-записи без дублей)
        set_ctx "HQ-SRV:DNS"
        apply_etcnet_dns "127.0.0.1" "77.88.8.7" ""

        local -a zone_files=()
        local zf
        for zf in "/etc/bind/zone/${DOMAIN}" "/var/lib/bind/etc/bind/zone/${DOMAIN}"; do
            [ -f "$zf" ] && zone_files+=("$zf")
        done
        if [ "${#zone_files[@]}" -eq 0 ] && [ -d /etc/bind/zone ]; then
            local auto_zf
            auto_zf="$(find /etc/bind/zone -maxdepth 1 -type f -name "*${DOMAIN}*" 2>/dev/null | head -n 1 || true)"
            [ -n "$auto_zf" ] && zone_files+=("$auto_zf")
        fi

        if [ "${#zone_files[@]}" -gt 0 ]; then
            if [ "$(ask_yn "Проверить/добавить SRV/TXT-записи для ${DC_SHORT}.${DOMAIN} в зону BIND? (д/н)" "д")" = "y" ]; then
                local -a srv_entries=(
                    "_ldap._tcp.dc._msdcs.${DOMAIN}.|IN SRV 0 100 389 ${DC_SHORT}.${DOMAIN}."
                    "_ldap._tcp.${DOMAIN}.|IN SRV 0 100 389 ${DC_SHORT}.${DOMAIN}."
                    "_kerberos._tcp.${DOMAIN}.|IN SRV 0 100 88 ${DC_SHORT}.${DOMAIN}."
                    "_kerberos._udp.${DOMAIN}.|IN SRV 0 100 88 ${DC_SHORT}.${DOMAIN}."
                    "_kerberos.${DOMAIN}.|IN TXT \"${AD_REALM}\""
                )
                local added=0
                for zf in "${zone_files[@]}"; do
                    local entry r_key r_val
                    for entry in "${srv_entries[@]}"; do
                        IFS='|' read -r r_key r_val <<< "$entry"
                        if grep -qF "$r_key" "$zf"; then
                            info "Запись '${r_key}' уже есть в $zf, пропускаю"
                        else
                            printf '%-34s %s\n' "$r_key" "$r_val" >> "$zf"
                            added=$((added + 1))
                        fi
                    done
                    hist "nano $zf"
                done

                systemctl restart bind 2>/dev/null || systemctl restart named 2>/dev/null || true
                hist "systemctl restart bind"
                sleep 1

                if host -t SRV "_ldap._tcp.${DOMAIN}" 127.0.0.1 >/dev/null 2>&1 \
                    && host -t SRV "_ldap._tcp.${DOMAIN}" >/dev/null 2>&1; then
                    log "DNS SRV на HQ-SRV работает локально и через resolv.conf"
                    st_srv="yes(+${added})"
                else
                    err "DNS SRV не резолвится на HQ-SRV — проверьте systemctl status bind"
                    st_srv="no"
                fi
            fi
        fi

        # 4.2 RAID (Задание 2)
        set_ctx "HQ-SRV:RAID"
        if [ "$(ask_yn "Настроить RAID-массив (Задание 2)? (д/н)" "д")" = "y" ]; then
            st_raid="no"
            lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINTS 2>/dev/null || lsblk
            hist "lsblk"

            local -a free_disks=()
            mapfile -t free_disks < <(detect_free_disks)
            local free_cnt="${#free_disks[@]}"
            if [ "$free_cnt" -gt 0 ]; then
                info "Безопасные свободные диски (${free_cnt} шт.):"
                local fd
                for fd in "${free_disks[@]}"; do
                    echo "  - $fd ($(lsblk -dn -o SIZE,MODEL "$fd" 2>/dev/null | xargs))"
                done
            else
                warn "Свободные неразмеченные диски не найдены."
            fi

            RAID_LEVEL=$(ask_raid_level "$RAID_LEVEL")
            local min_disks=2
            case "$RAID_LEVEL" in
                0|1)  min_disks=2 ;;
                5)    min_disks=3 ;;
                6|10) min_disks=4 ;;
            esac

            local def_cnt="$free_cnt"
            [ "$def_cnt" -lt "$min_disks" ] && def_cnt="$min_disks"
            [ "$RAID_LEVEL" = "10" ] && [ $((def_cnt % 2)) -ne 0 ] && def_cnt=$((def_cnt + 1))

            local disk_count spare_count
            while true; do
                disk_count=$(ask_int_range "Количество активных дисков (мин. ${min_disks}, свободно: ${free_cnt})" "$def_cnt" "$min_disks" 16)
                if [ "$RAID_LEVEL" = "10" ] && [ $((disk_count % 2)) -ne 0 ]; then
                    err "Для RAID 10 нужно чётное количество активных дисков!"
                    continue
                fi
                if [ "$free_cnt" -gt 0 ] && [ "$disk_count" -gt "$free_cnt" ]; then
                    warn "Указано $disk_count дисков, но свободных найдено только $free_cnt!"
                    [ "$(ask_yn "Выбрать другое количество дисков? (д/н)" "д")" = "y" ] && continue
                fi
                break
            done

            local max_spare=$(( free_cnt > disk_count ? free_cnt - disk_count : 4 ))
            spare_count=$(ask_int_range "Количество резервных (spare) дисков" "0" 0 "$max_spare")

            local total_disks=$((disk_count + spare_count))
            local -a raid_disks=()
            local idx=1 def_d d_in raid_valid=1
            while [ "$idx" -le "$total_disks" ]; do
                def_d="${free_disks[$((idx - 1))]:-}"
                while true; do
                    if [ "$idx" -le "$disk_count" ]; then
                        d_in=$(ask "Активный диск #${idx} (например sdb или /dev/sdb; 'q' — отмена)" "$def_d")
                    else
                        d_in=$(ask "Резервный диск #$((idx - disk_count)) ('q' — отмена)" "$def_d")
                    fi
                    d_in="${d_in//[[:space:]]/}"
                    [ "${d_in,,}" = "q" ] && { raid_valid=0; break 2; }
                    if [ -z "$d_in" ]; then
                        err "Имя диска не может быть пустым!"
                        continue
                    fi
                    [[ "$d_in" != /dev/* ]] && d_in="/dev/$d_in"
                    if [ ! -b "$d_in" ]; then
                        err "Блочное устройство '$d_in' не найдено! Проверьте вывод lsblk выше."
                        continue
                    fi
                    local dup_disk=0 prev_d
                    if [ "${#raid_disks[@]}" -gt 0 ]; then
                        for prev_d in "${raid_disks[@]}"; do
                            [ "$prev_d" = "$d_in" ] && { dup_disk=1; break; }
                        done
                    fi
                    if [ "$dup_disk" -eq 1 ]; then
                        err "Диск $d_in уже выбран ранее! Укажите другой диск."
                        continue
                    fi
                    local is_safe=0 sf
                    if [ "$free_cnt" -gt 0 ]; then
                        for sf in "${free_disks[@]}"; do
                            [ "$sf" = "$d_in" ] && { is_safe=1; break; }
                        done
                    fi
                    if [ "$is_safe" -eq 0 ]; then
                        warn "ВНИМАНИЕ: диск $d_in НЕ входит в список свободных (на нём может быть ОС/разделы/RAID)!"
                        [ "$(ask_yn "Вы ТОЧНО уверены, что хотите использовать $d_in? (д/н)" "н")" != "y" ] && continue
                    fi
                    raid_disks+=("$d_in")
                    break
                done
                idx=$((idx + 1))
            done

            if [ "$raid_valid" -eq 1 ]; then
                RAID_DEV=$(ask "Имя RAID-устройства" "$RAID_DEV")
                while true; do
                    RAID_FS=$(ask "Файловая система (ext4 / xfs / btrfs)" "$RAID_FS")
                    RAID_FS="${RAID_FS,,}"
                    case "$RAID_FS" in
                        ext4|xfs|btrfs) break ;;
                        *) err "Поддерживаются: ext4, xfs, btrfs." ;;
                    esac
                done
                RAID_MOUNT=$(ask "Точка монтирования RAID" "$RAID_MOUNT")

                local has_existing=0 d_chk
                if [ -b "$RAID_DEV" ] || mountpoint -q "$RAID_MOUNT" 2>/dev/null; then has_existing=1; fi
                for d_chk in "${raid_disks[@]}"; do
                    if blkid "$d_chk" >/dev/null 2>&1 || mdadm --examine "$d_chk" >/dev/null 2>&1; then has_existing=1; fi
                done
                if [ "$has_existing" -eq 1 ]; then
                    warn "На $RAID_DEV или дисках обнаружен существующий массив/данные!"
                    [ "$(ask_yn "Пересоздать массив с потерей данных? (д/н)" "н")" != "y" ] && raid_valid=0
                fi
            fi

            if [ "$raid_valid" -eq 1 ]; then
                warn "Следующие диски будут ОЧИЩЕНЫ (wipefs + mdadm --zero-superblock):"
                lsblk -d -o NAME,SIZE,MODEL,FSTYPE "${raid_disks[@]}" 2>/dev/null || printf '  %s\n' "${raid_disks[@]}"
                [ "$(ask_yn "Подтвердить очистку дисков и сборку $RAID_DEV? (д/н)" "н")" != "y" ] && raid_valid=0
            fi

            if [ "$raid_valid" -eq 1 ]; then
                apt_install mdadm e2fsprogs || warn "Проверьте mdadm/e2fsprogs"
                case "$RAID_FS" in
                    xfs)   apt_install xfsprogs || true ;;
                    btrfs) apt_install btrfs-progs 2>/dev/null || apt_install btrfsprogs 2>/dev/null || true ;;
                esac
                modprobe md_mod raid0 raid1 raid456 raid10 2>/dev/null || true

                umount -f "$RAID_MOUNT" 2>/dev/null || true
                mdadm --stop "$RAID_DEV" 2>/dev/null || true
                mdadm --zero-superblock --force "${raid_disks[@]}" 2>/dev/null || true
                wipefs --all --force "${raid_disks[@]}" 2>/dev/null || true
                hist "mdadm --zero-superblock --force ${raid_disks[*]} && wipefs --all --force ${raid_disks[*]}"

                local -a md_cmd=(mdadm --create "$RAID_DEV" --level="$RAID_LEVEL" --raid-devices="$disk_count")
                [ "$spare_count" -gt 0 ] && md_cmd+=(--spare-devices="$spare_count")
                md_cmd+=("${raid_disks[@]}" --force)

                if printf 'y\n' | "${md_cmd[@]}"; then
                    hist "${md_cmd[*]}"
                    mkdir -p /etc/mdadm
                    { echo "DEVICE partitions"; mdadm --detail --scan | awk '/^ARRAY/'; } > /etc/mdadm.conf
                    command cp -f /etc/mdadm.conf /etc/mdadm/mdadm.conf
                    hist "nano /etc/mdadm.conf"

                    local mkfs_ok=0
                    case "$RAID_FS" in
                        xfs)   mkfs.xfs -f "$RAID_DEV" && mkfs_ok=1 ;;
                        btrfs) mkfs.btrfs -f "$RAID_DEV" && mkfs_ok=1 ;;
                        *)     mkfs.ext4 -F "$RAID_DEV" && mkfs_ok=1 ;;
                    esac
                    hist "mkfs.${RAID_FS} ${RAID_DEV}"

                    if [ "$mkfs_ok" -eq 1 ]; then
                        mkdir -p "$RAID_MOUNT"
                        sed -i "\|[[:space:]]${RAID_MOUNT}[[:space:]]|d" /etc/fstab
                        echo "${RAID_DEV} ${RAID_MOUNT} ${RAID_FS} defaults 0 0" >> /etc/fstab
                        hist "mkdir -p $RAID_MOUNT && nano /etc/fstab && mount -a"
                        mount -a || true
                        chmod 755 "$RAID_MOUNT" 2>/dev/null || true

                        local md_state=""
                        md_state="$(mdadm --detail "$RAID_DEV" 2>/dev/null | awk -F':' '/State[[:space:]]*:/{gsub(/^[[:space:]]+/,"",$2); print $2; exit}')"
                        if mountpoint -q "$RAID_MOUNT" && [[ "${md_state,,}" == *clean* || "${md_state,,}" == *active* ]]; then
                            log "RAID $RAID_DEV смонтирован в $RAID_MOUNT (State: $md_state)"
                            df -h "$RAID_MOUNT"
                            st_raid="yes(${RAID_LEVEL}/${RAID_FS})"
                        else
                            err "Пост-проверка RAID провалена (state='${md_state:-unknown}')"
                        fi
                    fi
                else
                    err "Ошибка mdadm --create $RAID_DEV"
                fi
            fi
        fi

        # 4.3 NFS-сервер (Задание 3 — insecure + права 777)
        set_ctx "HQ-SRV:NFS"
        if [ "$(ask_yn "Настроить NFS-сервер (Задание 3)? (д/н)" "д")" = "y" ]; then
            st_nfs="no"
            NFS_EXPORT_DIR=$(ask "Каталог экспорта NFS" "${RAID_MOUNT}/nfs")
            HQ_CLI_NET=$(ask_cidr "Разрешённая подсеть HQ-CLI (CIDR)" "$HQ_CLI_NET")
            hint "Опция 'insecure' обязательна для подключения из проводника по nfs:// от обычного пользователя."
            NFS_EXPORT_OPTS=$(ask "Опции экспорта NFS" "$NFS_EXPORT_OPTS")

            if apt_install nfs-server nfs-utils rpcbind; then
                chmod 755 "$RAID_MOUNT" 2>/dev/null || true
                mkdir -p "$NFS_EXPORT_DIR"
                chmod 777 "$NFS_EXPORT_DIR"
                hist "mkdir -p $NFS_EXPORT_DIR && chmod 777 $NFS_EXPORT_DIR"

                touch /etc/exports
                sed -i "\|^${NFS_EXPORT_DIR}[[:space:]]|d" /etc/exports
                echo "${NFS_EXPORT_DIR} ${HQ_CLI_NET}(${NFS_EXPORT_OPTS})" >> /etc/exports
                hist "nano /etc/exports"

                control rpcbind server 2>/dev/null || true
                systemctl enable --now rpcbind >/dev/null 2>&1 || true
                systemctl enable --now nfs-server >/dev/null 2>&1 || true
                exportfs -arv
                systemctl restart nfs-server
                hist "exportfs -arv && systemctl enable --now nfs-server"

                if exportfs -s 2>/dev/null | grep -qF "$NFS_EXPORT_DIR"; then
                    log "Экспорт NFS подтверждён (exportfs -s):"
                    exportfs -s
                    st_nfs="yes"
                else
                    err "Экспорт $NFS_EXPORT_DIR отсутствует в exportfs -s"
                fi
            fi
        fi

        # 4.4 Chrony (Задание 4)
        set_ctx "HQ-SRV"
        if [ "$(ask_yn "Настроить chrony-клиент на HQ-SRV (Задание 4)? (д/н)" "д")" = "y" ]; then
            ISP_NTP_IP=$(ask_ip "IP-адрес NTP-сервера ISP" "$ISP_NTP_IP")
            setup_chrony_client "$ISP_NTP_IP" && st_chrony="yes" || st_chrony="no"
        fi

        # 4.5 Веб-приложение (Задание 7)
        set_ctx "HQ-SRV:WEB"
        if [ "$(ask_yn "Развернуть веб-приложение из Additional.iso (Задание 7)? (д/н)" "д")" = "y" ]; then
            st_web="no"
            if preflight_iso_check web; then
                local web_src
                web_src="$(dirname "$ISO_FOUND_INDEX")"

                WEB_DB_NAME=$(ask "Имя базы данных" "$WEB_DB_NAME")
                WEB_DB_USER=$(ask "Имя пользователя БД" "$WEB_DB_USER")
                WEB_DB_PASS=$(ask_secret "Пароль пользователя БД ($WEB_DB_USER)" "$WEB_DB_PASS")
                WEB_DB_HOST=$(ask "Хост БД для PHP" "$WEB_DB_HOST")
                WEB_ROOT=$(ask "Корневой каталог сайта" "$WEB_ROOT")
                WEB_PORT=$(ask_port "Порт веб-сервера" "$WEB_PORT")

                local web_step_ok=1
                apt_install apache2 mariadb-server || { err "Не удалось установить apache2/mariadb-server"; web_step_ok=0; }

                if [ "$web_step_ok" -eq 1 ]; then
                    local php_ok=0 php_set
                    for php_set in \
                        "apache2-mod_php8.3 php8.3-mysqlnd-mysqli" \
                        "apache2-mod_php8.2 php8.2-mysqlnd-mysqli" \
                        "apache2-mod_php8.1 php8.1-mysqlnd-mysqli" \
                        "apache2-mod_php8 php8-mysqlnd-mysqli"
                    do
                        if apt-get install -y $php_set >/dev/null 2>&1; then
                            info "Установлен PHP-стек: $php_set"
                            hist "apt-get install -y $php_set"
                            php_ok=1
                            break
                        fi
                    done
                    [ "$php_ok" -eq 0 ] && { err "Не удалось установить apache2-mod_php8.*"; web_step_ok=0; }
                fi

                if [ "$web_step_ok" -eq 1 ]; then
                    ensure_mariadb_running || web_step_ok=0
                fi

                if [ "$web_step_ok" -eq 1 ]; then
                    local sql_pass="${WEB_DB_PASS//\'/\'\'}"
                    local sql_err=""
                    sql_err="$(mariadb "${MDB_CONN_ARGS[@]}" <<SQL 2>&1
CREATE DATABASE IF NOT EXISTS \`${WEB_DB_NAME}\`;
CREATE USER IF NOT EXISTS '${WEB_DB_USER}'@'${WEB_DB_HOST}' IDENTIFIED BY '${sql_pass}';
ALTER USER '${WEB_DB_USER}'@'${WEB_DB_HOST}' IDENTIFIED BY '${sql_pass}';
GRANT ALL PRIVILEGES ON \`${WEB_DB_NAME}\`.* TO '${WEB_DB_USER}'@'${WEB_DB_HOST}';
CREATE USER IF NOT EXISTS '${WEB_DB_USER}'@'127.0.0.1' IDENTIFIED BY '${sql_pass}';
ALTER USER '${WEB_DB_USER}'@'127.0.0.1' IDENTIFIED BY '${sql_pass}';
GRANT ALL PRIVILEGES ON \`${WEB_DB_NAME}\`.* TO '${WEB_DB_USER}'@'127.0.0.1';
FLUSH PRIVILEGES;
SQL
)"
                    [ -n "$sql_err" ] && warn "Вывод MariaDB: $sql_err"
                    hist "mariadb -u root -e \"CREATE DATABASE ${WEB_DB_NAME}; CREATE USER '${WEB_DB_USER}'@'${WEB_DB_HOST}' IDENTIFIED BY '...'; GRANT ALL PRIVILEGES ON ${WEB_DB_NAME}.* TO '${WEB_DB_USER}'@'${WEB_DB_HOST}';\""

                    local clean_dump
                    clean_dump="$(mktemp /tmp/mod2_dump_XXXXXX.sql)"
                    sed -E \
                        -e '1s/^\xEF\xBB\xBF//' \
                        -e 's/\r$//' \
                        -e '/^[[:space:]]*CREATE[[:space:]]+DATABASE[[:space:]]+/Id' \
                        -e '/^[[:space:]]*USE[[:space:]]+`?[a-zA-Z0-9_-]+`?[[:space:]]*;/Id' \
                        "$ISO_FOUND_DUMP" > "$clean_dump"

                    local imp_err=""
                    if ! imp_err="$(mariadb "${MDB_CONN_ARGS[@]}" "$WEB_DB_NAME" < "$clean_dump" 2>&1)"; then
                        err "Ошибка импорта дампа в '${WEB_DB_NAME}': ${imp_err}"
                    fi
                    command rm -f "$clean_dump"
                    hist "mariadb -u root $WEB_DB_NAME < $ISO_FOUND_DUMP"

                    local tbl_cnt="0"
                    tbl_cnt="$(mariadb "${MDB_CONN_ARGS[@]}" -Nse "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='${WEB_DB_NAME}';" 2>/dev/null || echo 0)"
                    if ! [[ "$tbl_cnt" =~ ^[0-9]+$ ]] || [ "$tbl_cnt" -le 0 ]; then
                        err "SQL-дамп не импортирован: в БД '${WEB_DB_NAME}' найдено таблиц: ${tbl_cnt}"
                        web_step_ok=0
                    else
                        log "SQL-дамп успешно импортирован в '${WEB_DB_NAME}' (таблиц: ${tbl_cnt})"
                    fi
                fi

                if [ "$web_step_ok" -eq 1 ]; then
                    mkdir -p "$WEB_ROOT"
                    command rm -f "${WEB_ROOT}/index.html"
                    local wf
                    while read -r wf; do
                        [ -f "$wf" ] && command cp -f "$wf" "${WEB_ROOT}/"
                    done < <(find "$web_src" -maxdepth 1 -type f ! -iname '*.sq*')
                    command cp -f "$ISO_FOUND_INDEX" "${WEB_ROOT}/index.php"
                    [ -n "$ISO_FOUND_LOGO" ] && command cp -f "$ISO_FOUND_LOGO" "${WEB_ROOT}/logo.png"
                    chmod 644 "${WEB_ROOT}/"* 2>/dev/null || true
                    hist "cp ${ISO_FOUND_INDEX} ${WEB_ROOT}/index.php && rm -f ${WEB_ROOT}/index.html"

                    command cp -f "${WEB_ROOT}/index.php" "${WEB_ROOT}/index.php.bak"
                    local py_out="" changed_cnt="0"
                    py_out="$(python3 - "${WEB_ROOT}/index.php" "$WEB_DB_HOST" "$WEB_DB_NAME" "$WEB_DB_USER" "$WEB_DB_PASS" <<'PYEOF'
import re, sys
path, host, dbname, user, passwd = sys.argv[1:6]
with open(path, 'r', encoding='utf-8', errors='replace') as f:
    text = f.read()

def php_sq(val):
    return "'" + val.replace("\\", "\\\\").replace("'", "\\'") + "'"

patterns = [
    (r"(?m)^([ \t]*\$(?:servername|server|host|db_?host)[ \t]*=[ \t]*)(['\"]).*?\2([ \t]*;)", php_sq(host)),
    (r"(?m)^([ \t]*\$(?:dbname|db_?name|database)[ \t]*=[ \t]*)(['\"]).*?\2([ \t]*;)", php_sq(dbname)),
    (r"(?m)^([ \t]*\$(?:username|user|db_?user)[ \t]*=[ \t]*)(['\"]).*?\2([ \t]*;)", php_sq(user)),
    (r"(?m)^([ \t]*\$(?:password|pass|db_?pass)[ \t]*=[ \t]*)(['\"]).*?\2([ \t]*;)", php_sq(passwd)),
]
changed = 0
for pat, val in patterns:
    text, n = re.subn(pat, lambda m: m.group(1) + val + m.group(3), text)
    changed += n

with open(path, 'w', encoding='utf-8') as f:
    f.write(text)
print(f"CHANGED={changed}")
PYEOF
)"
                    hist "nano ${WEB_ROOT}/index.php"
                    changed_cnt="$(awk -F'=' '/^CHANGED=/{print $2}' <<< "$py_out")"
                    if ! [[ "$changed_cnt" =~ ^[0-9]+$ ]] || [ "$changed_cnt" -le 0 ]; then
                        err "Не удалось обновить параметры БД в ${WEB_ROOT}/index.php (changed=${changed_cnt:-0})"
                        web_step_ok=0
                    fi
                fi

                if [ "$web_step_ok" -eq 1 ]; then
                    systemctl enable --now httpd2 >/dev/null 2>&1 || true
                    systemctl restart httpd2 >/dev/null 2>&1 || true
                    hist "systemctl enable --now httpd2 && systemctl restart httpd2"
                    sleep 1

                    if [ -f "${WEB_ROOT}/index.php" ] && curl -fsS -m 5 "http://127.0.0.1:${WEB_PORT}/" >/dev/null 2>&1; then
                        log "Веб-приложение отвечает на http://127.0.0.1:${WEB_PORT}/"
                        st_web="yes"
                    else
                        err "Веб-проверка провалена: http://127.0.0.1:${WEB_PORT}/ не отвечает"
                    fi
                fi
            else
                err "Preflight ISO для web не пройден"
            fi
        fi

        save_profile
        flush_clean_history
        print_summary "HQ-SRV" "SSH=${st_ssh}" "SRV=${st_srv}" "RAID=${st_raid}" "NFS=${st_nfs}" "chrony=${st_chrony}" "web=${st_web}"
    }

    # --- 5. BR-SRV ---
    setup_br_srv() {
        set_ctx "BR-SRV"
        fix_boot_hang
        local st_ssh="skip" st_samba="skip" st_chrony="skip" st_docker="skip" st_ansible="skip"

        ensure_local_ssh_access "BR-SRV"
        case $? in 0) st_ssh="yes" ;; 1) st_ssh="no" ;; esac

        DOMAIN=$(ask_domain "Домен Active Directory" "$DOMAIN")
        AD_REALM="${DOMAIN^^}"
        AD_DOMAIN=$(ask "NetBIOS имя домена (Workgroup)" "$AD_DOMAIN")
        DC_SHORT="$(hostname -s 2>/dev/null || echo "$DC_SHORT")"
        HQ_SRV_IP=$(ask_ip "IP-адрес HQ-SRV (DNS-форвардер)" "$HQ_SRV_IP")

        # 5.1 Samba DC + починка Samba DNS на 127.0.0.1
        set_ctx "BR-SRV:SAMBA"
        if [ "$(ask_yn "Настроить Samba DC (политика паролей, группа, пользователи)? (д/н)" "д")" = "y" ]; then
            st_samba="no"
            local samba_ready=1

            if [ ! -f /var/lib/samba/private/sam.ldb ]; then
                warn "База контроллера домена (/var/lib/samba/private/sam.ldb) не найдена."
                if [ "$(ask_yn "ВНИМАНИЕ: provision УНИЧТОЖИТ /etc/samba/smb.conf и /var/lib/samba! Продолжить? (д/н)" "н")" = "y" ]; then
                    AD_ADMIN_PASS=$(ask_secret "Пароль $AD_ADMIN_USER для нового домена $AD_REALM" "$AD_ADMIN_PASS")
                    hostnamectl set-hostname "${DC_SHORT}.${DOMAIN}"
                    echo "nameserver ${HQ_SRV_IP}" > /etc/resolv.conf
                    hist "nano /etc/resolv.conf"

                    if apt_install task-samba-dc; then
                        systemctl stop samba smb nmb winbind bind named systemd-resolved 2>/dev/null || true
                        command rm -f /etc/samba/smb.conf
                        command rm -rf /var/lib/samba /var/cache/samba
                        mkdir -p /var/lib/samba/sysvol

                        if samba-tool domain provision \
                            --use-rfc2307 \
                            --realm="$AD_REALM" \
                            --domain="$AD_DOMAIN" \
                            --adminpass="$AD_ADMIN_PASS" \
                            --dns-backend=SAMBA_INTERNAL \
                            --server-role=dc \
                            --option="dns forwarder = ${HQ_SRV_IP}"; then
                            hist "samba-tool domain provision --use-rfc2307 --interactive"
                            command cp -f /var/lib/samba/private/krb5.conf /etc/krb5.conf
                            apply_etcnet_dns "127.0.0.1" "$HQ_SRV_IP" ""
                            systemctl enable --now samba
                            hist "cp /var/lib/samba/private/krb5.conf /etc/krb5.conf && systemctl enable --now samba"
                            sleep 3
                        else
                            err "Ошибка samba-tool domain provision"
                            samba_ready=0
                        fi
                    else
                        err "Не удалось установить task-samba-dc"
                        samba_ready=0
                    fi
                else
                    samba_ready=0
                fi
            else
                info "Контроллер домена уже развёрнут — провижининг пропущен"
                if [ -f /etc/samba/smb.conf ]; then
                    if grep -Eq '^[[:space:]]*dns forwarder' /etc/samba/smb.conf; then
                        sed -i -E "s/^[[:space:]]*dns forwarder.*/\tdns forwarder = ${HQ_SRV_IP}/" /etc/samba/smb.conf
                    else
                        sed -i "/\[global\]/a \\\tdns forwarder = ${HQ_SRV_IP}" /etc/samba/smb.conf
                    fi
                fi
                systemctl stop bind named systemd-resolved 2>/dev/null || true
                systemctl enable --now samba 2>/dev/null || true
                systemctl restart samba 2>/dev/null || true
                sleep 2
            fi

            if [ "$samba_ready" -eq 1 ] && command -v samba-tool >/dev/null 2>&1 && [ -f /var/lib/samba/private/sam.ldb ]; then
                PWD_MIN_LEN=$(ask_int_range "Минимальная длина пароля" "$PWD_MIN_LEN" 1 64)
                PWD_LOCKOUT_THRESHOLD=$(ask_int_range "Блокировка после N неудачных попыток" "$PWD_LOCKOUT_THRESHOLD" 0 100)
                PWD_LOCKOUT_DURATION=$(ask_int_range "Длительность блокировки (мин)" "$PWD_LOCKOUT_DURATION" 1 1440)
                PWD_LOCKOUT_RESET=$(ask_int_range "Сброс счётчика попыток (мин)" "$PWD_LOCKOUT_RESET" 1 1440)
                HQ_GROUP=$(ask "Имя доменной группы" "$HQ_GROUP")
                HQ_USER_PREFIX=$(ask "Префикс имён пользователей" "$HQ_USER_PREFIX")
                HQ_USER_START=$(ask_int_range "Начальный номер пользователя" "$HQ_USER_START" 0 1000)
                HQ_USER_COUNT=$(ask_int_range "Количество пользователей" "$HQ_USER_COUNT" 1 100)
                HQ_USER_PASS=$(ask_secret "Пароль для создаваемых пользователей" "$HQ_USER_PASS")

                samba-tool domain passwordsettings set \
                    --min-pwd-length="$PWD_MIN_LEN" \
                    --account-lockout-threshold="$PWD_LOCKOUT_THRESHOLD" \
                    --account-lockout-duration="$PWD_LOCKOUT_DURATION" \
                    --reset-account-lockout-after="$PWD_LOCKOUT_RESET" || err "Не удалось применить политику паролей"
                hist "samba-tool domain passwordsettings set --min-pwd-length=$PWD_MIN_LEN --account-lockout-threshold=$PWD_LOCKOUT_THRESHOLD"

                samba-tool group list 2>/dev/null | grep -qx "$HQ_GROUP" || samba-tool group add "$HQ_GROUP"
                hist "samba-tool group add $HQ_GROUP"

                local idx="$HQ_USER_START" end_idx=$((HQ_USER_START + HQ_USER_COUNT - 1)) uname
                while [ "$idx" -le "$end_idx" ]; do
                    uname="${HQ_USER_PREFIX}${idx}"
                    if ! samba-tool user show "$uname" >/dev/null 2>&1; then
                        samba-tool user create "$uname" "$HQ_USER_PASS" || err "Не удалось создать $uname"
                        hist "samba-tool user create $uname"
                    fi
                    samba-tool group addmembers "$HQ_GROUP" "$uname" >/dev/null 2>&1 || true
                    hist "samba-tool group addmembers $HQ_GROUP $uname"
                    idx=$((idx + 1))
                done

                apply_etcnet_dns "127.0.0.1" "$HQ_SRV_IP" ""
                if ! host -t A "hq-srv.${DOMAIN}" 127.0.0.1 >/dev/null 2>&1; then
                    samba-tool dns add 127.0.0.1 "$DOMAIN" hq-srv A "$HQ_SRV_IP" -U "${AD_ADMIN_USER}%${AD_ADMIN_PASS}" >/dev/null 2>&1 || true
                fi

                local members=""
                local -a missing_users=()
                members="$(samba-tool group listmembers "$HQ_GROUP" 2>/dev/null || true)"
                idx="$HQ_USER_START"
                while [ "$idx" -le "$end_idx" ]; do
                    uname="${HQ_USER_PREFIX}${idx}"
                    grep -qx "$uname" <<< "$members" || missing_users+=("$uname")
                    idx=$((idx + 1))
                done

                if [ "${#missing_users[@]}" -eq 0 ]; then
                    log "Все пользователи (${HQ_USER_PREFIX}${HQ_USER_START}..${end_idx}) подтверждены в группе '$HQ_GROUP'"
                    st_samba="yes"
                else
                    err "В группе '$HQ_GROUP' отсутствуют: ${missing_users[*]}"
                fi
            fi
        fi

        # 5.2 Chrony
        set_ctx "BR-SRV"
        if [ "$(ask_yn "Настроить chrony-клиент на BR-SRV (Задание 4)? (д/н)" "д")" = "y" ]; then
            ISP_NTP_IP=$(ask_ip "IP-адрес NTP-сервера ISP" "$ISP_NTP_IP")
            setup_chrony_client "$ISP_NTP_IP" && st_chrony="yes" || st_chrony="no"
        fi

        # 5.3 Docker (автоопределение DB_TYPE + внутреннего порта Uvicorn/8000 + автокоррекция порта по логам)
        set_ctx "BR-SRV:DOCKER"
        if [ "$(ask_yn "Развернуть Docker-приложение из Additional.iso (Задание 6)? (д/н)" "д")" = "y" ]; then
            st_docker="no"
            if preflight_iso_check docker; then
                DOCKER_PROJECT=$(ask "Имя проекта Docker Compose" "$DOCKER_PROJECT")
                DOCKER_DIR=$(ask "Рабочий каталог Docker" "/root/${DOCKER_PROJECT}")
                DOCKER_PORT=$(ask_port "Ожидаемый внешний порт приложения" "$DOCKER_PORT")

                local d_ok=1
                apt_install docker-engine docker-compose-v2 || { err "Не удалось установить Docker"; d_ok=0; }

                if [ "$d_ok" -eq 1 ]; then
                    systemctl enable --now docker || { err "Служба docker не запустилась"; d_ok=0; }
                    hist "systemctl enable --now docker"
                fi

                local -a loaded_imgs=()
                if [ "$d_ok" -eq 1 ]; then
                    mkdir -p "$DOCKER_DIR"
                    local -a found_tars=()
                    local tar_f load_out
                    [ -d "${ISO_MOUNT}/docker" ] && command cp -a "${ISO_MOUNT}/docker/." "$DOCKER_DIR/"
                    mapfile -t found_tars < <(find "$ISO_MOUNT" -maxdepth 6 -type f \( -iname '*.tar' -o -iname '*.tar.gz' -o -iname '*.tgz' -o -iname '*.ta' \) 2>/dev/null)
                    for tar_f in "${found_tars[@]}"; do
                        info "Загрузка образа: $(basename "$tar_f")"
                        if load_out="$(docker load -i "$tar_f" 2>&1)"; then
                            echo "$load_out"
                            local img_name
                            img_name="$(awk '/Loaded image:/{print $3}' <<< "$load_out")"
                            [ -n "$img_name" ] && loaded_imgs+=("$img_name")
                            hist "docker load -i $(basename "$tar_f")"
                        else
                            err "Ошибка docker load -i $tar_f: $load_out"
                            d_ok=0
                            break
                        fi
                    done
                fi

                if [ "$d_ok" -eq 1 ]; then
                    if [ -n "$ISO_FOUND_COMPOSE" ] && [ -f "$ISO_FOUND_COMPOSE" ]; then
                        command cp -f "$ISO_FOUND_COMPOSE" "${DOCKER_DIR}/compose.yaml"
                        hist "cp $ISO_FOUND_COMPOSE ${DOCKER_DIR}/compose.yaml"
                    elif [ "$ISO_ALLOW_AUTOGEN_COMPOSE" -eq 1 ]; then
                        local img_site="" img_db="" im
                        if [ "${#loaded_imgs[@]}" -gt 0 ]; then
                            for im in "${loaded_imgs[@]}"; do
                                case "${im,,}" in
                                    *maria*|*mysql*) [ -z "$img_db" ] && img_db="$im" ;;
                                    *postgres*)      [ -z "$img_db" ] && img_db="$im" ;;
                                    *)               img_site="$im" ;;
                                esac
                            done
                        fi
                        docker images
                        img_site=$(ask "Образ веб-приложения" "${img_site:-site:latest}")

                        local site_meta="" internal_port="80" app_cfg_dump="" det_db_type="mariadb"
                        site_meta="$(docker image inspect "$img_site" --format 'PORTS={{json .Config.ExposedPorts}} ENV={{json .Config.Env}} CMD={{json .Config.Cmd}}' 2>/dev/null || true)"
                        [ -n "$site_meta" ] && info "Метаданные $img_site: $site_meta"

                        local det_port=""
                        det_port="$(docker image inspect "$img_site" --format '{{range $k,$v := .Config.ExposedPorts}}{{$k}} {{end}}' 2>/dev/null | awk '{sub(/\/.*/,"",$1); print $1}' || true)"
                        if [[ "$det_port" =~ ^[0-9]+$ ]]; then
                            internal_port="$det_port"
                        elif grep -qi 'uvicorn\|fastapi\|8000' <<< "$site_meta"; then
                            internal_port="8000"
                        elif grep -qi 'flask\|5000' <<< "$site_meta"; then
                            internal_port="5000"
                        fi

                        app_cfg_dump="$(docker run --rm --entrypoint sh "$img_site" -c '
                            for p in /app/app/core/config/db.py /app/app/core/config/settings.py /app/config.py /app/.env.example; do
                                [ -f "$p" ] && echo "=== $p ===" && head -n 60 "$p"
                            done
                        ' 2>/dev/null || true)"
                        if [ -n "$app_cfg_dump" ]; then
                            info "Найденная конфигурация БД внутри $img_site:"
                            printf '%s\n' "$app_cfg_dump" | grep -E '===|DB_|DATABASE|PORT|mysql|mariadb|postgres|sqlite|uvicorn' | head -n 25 || true
                            if grep -qi '"postgresql"\|'\''postgresql'\''' <<< "$app_cfg_dump"; then
                                det_db_type="postgresql"
                            elif grep -qi '"postgres"\|'\''postgres'\''' <<< "$app_cfg_dump"; then
                                det_db_type="postgres"
                            elif grep -qi '"mariadb"\|'\''mariadb'\''' <<< "$app_cfg_dump"; then
                                det_db_type="mariadb"
                            elif grep -qi '"mysql"\|'\''mysql'\''' <<< "$app_cfg_dump"; then
                                det_db_type="mysql"
                            fi
                            if [ "$internal_port" = "80" ] && grep -q '8000' <<< "$app_cfg_dump"; then
                                internal_port="8000"
                            fi
                        fi

                        internal_port=$(ask_port "Внутренний порт контейнера $img_site (для Python/Uvicorn обычно 8000)" "$internal_port")

                        local d_db_type d_db_pass d_db_port
                        d_db_type=$(ask "Значение DB_TYPE для $img_site (postgresql / postgres / mariadb / mysql)" "$det_db_type")
                        if [[ "${d_db_type,,}" == *postgres* ]]; then
                            d_db_port="5432"
                            if [ "${#loaded_imgs[@]}" -gt 0 ]; then
                                for im in "${loaded_imgs[@]}"; do
                                    [[ "${im,,}" == *postgres* ]] && img_db="$im"
                                done
                            fi
                        else
                            d_db_port="3306"
                            if [ "${#loaded_imgs[@]}" -gt 0 ]; then
                                for im in "${loaded_imgs[@]}"; do
                                    [[ "${im,,}" == *maria* || "${im,,}" == *mysql* ]] && img_db="$im"
                                done
                            fi
                        fi

                        img_db=$(ask "Образ БД (оставьте пустым, если БД не нужна)" "${img_db:-}")
                        DOCKER_DB_NAME=$(ask "Имя БД для Docker-стека" "$DOCKER_DB_NAME")
                        DOCKER_DB_USER=$(ask "Пользователь БД для Docker-стека" "$DOCKER_DB_USER")
                        d_db_pass=$(ask_secret "Пароль БД для Docker-стека" "$WEB_DB_PASS")

                        if [[ "${img_db,,}" == *postgres* ]]; then
                            cat > "${DOCKER_DIR}/compose.yaml" <<EOF
services:
  db:
    image: ${img_db}
    restart: unless-stopped
    environment:
      POSTGRES_DB: ${DOCKER_DB_NAME}
      POSTGRES_USER: ${DOCKER_DB_USER}
      POSTGRES_PASSWORD: ${d_db_pass}
    volumes:
      - db_data:/var/lib/postgresql/data

  site:
    image: ${img_site}
    restart: unless-stopped
    depends_on:
      - db
    environment:
      DB_TYPE: ${d_db_type}
      DB_HOST: db
      DB_PORT: "${d_db_port}"
      DB_NAME: ${DOCKER_DB_NAME}
      DB_USER: ${DOCKER_DB_USER}
      DB_PASS: ${d_db_pass}
      DB_PASSWORD: ${d_db_pass}
      POSTGRES_HOST: db
      POSTGRES_PORT: "${d_db_port}"
      POSTGRES_DB: ${DOCKER_DB_NAME}
      POSTGRES_USER: ${DOCKER_DB_USER}
      POSTGRES_PASSWORD: ${d_db_pass}
    ports:
      - "${DOCKER_PORT}:${internal_port}"

volumes:
  db_data:
EOF
                        elif [ -n "$img_db" ]; then
                            cat > "${DOCKER_DIR}/compose.yaml" <<EOF
services:
  db:
    image: ${img_db}
    restart: unless-stopped
    environment:
      MARIADB_ROOT_PASSWORD: ${d_db_pass}
      MARIADB_DATABASE: ${DOCKER_DB_NAME}
      MARIADB_USER: ${DOCKER_DB_USER}
      MARIADB_PASSWORD: ${d_db_pass}
      MYSQL_ROOT_PASSWORD: ${d_db_pass}
      MYSQL_DATABASE: ${DOCKER_DB_NAME}
      MYSQL_USER: ${DOCKER_DB_USER}
      MYSQL_PASSWORD: ${d_db_pass}
    volumes:
      - db_data:/var/lib/mysql

  site:
    image: ${img_site}
    restart: unless-stopped
    depends_on:
      - db
    environment:
      DB_TYPE: ${d_db_type}
      DB_HOST: db
      DB_PORT: "${d_db_port}"
      DB_NAME: ${DOCKER_DB_NAME}
      DB_USER: ${DOCKER_DB_USER}
      DB_PASS: ${d_db_pass}
      DB_PASSWORD: ${d_db_pass}
      MYSQL_HOST: db
      MYSQL_PORT: "${d_db_port}"
      MYSQL_DATABASE: ${DOCKER_DB_NAME}
      MYSQL_USER: ${DOCKER_DB_USER}
      MYSQL_PASSWORD: ${d_db_pass}
      MARIADB_HOST: db
      MARIADB_PORT: "${d_db_port}"
      MARIADB_DATABASE: ${DOCKER_DB_NAME}
      MARIADB_USER: ${DOCKER_DB_USER}
      MARIADB_PASSWORD: ${d_db_pass}
    ports:
      - "${DOCKER_PORT}:${internal_port}"

volumes:
  db_data:
EOF
                        else
                            cat > "${DOCKER_DIR}/compose.yaml" <<EOF
services:
  site:
    image: ${img_site}
    restart: unless-stopped
    ports:
      - "${DOCKER_PORT}:${internal_port}"
EOF
                        fi
                        hist "nano ${DOCKER_DIR}/compose.yaml"
                        log "Сгенерирован ${DOCKER_DIR}/compose.yaml"
                    else
                        err "Файл compose.yaml отсутствует"
                        d_ok=0
                    fi
                fi

                if [ "$d_ok" -eq 1 ]; then
                    local -a req_images=()
                    local img
                    mapfile -t req_images < <(awk '
                        /^[[:space:]]*image:[[:space:]]*/ {
                            sub(/^[[:space:]]*image:[[:space:]]*/, "", $0)
                            sub(/[[:space:]]+#.*$/, "", $0)
                            gsub(/^["'\'']|["'\'']$/, "", $0)
                            gsub(/[[:space:]]+$/, "", $0)
                            if (length($0) > 0) print $0
                        }
                    ' "${DOCKER_DIR}/compose.yaml")

                    for img in "${req_images[@]}"; do
                        if ! docker image inspect "$img" >/dev/null 2>&1; then
                            err "Образ '$img' из compose.yaml отсутствует локально!"
                            d_ok=0
                        else
                            info "Образ подтверждён: $img"
                        fi
                    done
                fi

                if [ "$d_ok" -eq 1 ]; then
                    if ! grep -Eq "[\"']?${DOCKER_PORT}:[0-9]+[\"']?" "${DOCKER_DIR}/compose.yaml"; then
                        warn "В compose.yaml не найден внешний порт ${DOCKER_PORT}:"
                        grep -n -A 2 'ports:' "${DOCKER_DIR}/compose.yaml" || true
                        if [ "$(ask_yn "Заменить первый внешний порт в compose.yaml на ${DOCKER_PORT}? (д/н)" "н")" = "y" ]; then
                            sed -i -E "0,/([\"']?)[0-9]+:([0-9]+)([\"']?)/s//\1${DOCKER_PORT}:\2\3/" "${DOCKER_DIR}/compose.yaml"
                            hist "nano ${DOCKER_DIR}/compose.yaml"
                        fi
                    fi

                    if (cd "$DOCKER_DIR" && docker compose -f compose.yaml -p "$DOCKER_PROJECT" up -d --force-recreate); then
                        hist "cd $DOCKER_DIR && docker compose -p $DOCKER_PROJECT up -d"
                        local wait_s=0 curl_ok=0 ps_ok=0
                        while [ "$wait_s" -lt 20 ]; do
                            local exp_svcs run_svcs
                            exp_svcs="$(cd "$DOCKER_DIR" && docker compose -f compose.yaml -p "$DOCKER_PROJECT" config --services 2>/dev/null | sort)"
                            run_svcs="$(cd "$DOCKER_DIR" && docker compose -f compose.yaml -p "$DOCKER_PROJECT" ps --status running --services 2>/dev/null | sort)"
                            [ -n "$exp_svcs" ] && [ "$exp_svcs" = "$run_svcs" ] && ps_ok=1 || ps_ok=0
                            curl -fsS -m 3 "http://127.0.0.1:${DOCKER_PORT}" >/dev/null 2>&1 && curl_ok=1 || curl_ok=0
                            [ "$ps_ok" -eq 1 ] && [ "$curl_ok" -eq 1 ] && break
                            sleep 2
                            wait_s=$((wait_s + 2))
                        done

                        # Если контейнеры Up, но curl не ответил — берём реальный порт Uvicorn/Gunicorn из логов
                        if [ "$ps_ok" -eq 1 ] && [ "$curl_ok" -eq 0 ]; then
                            local log_port=""
                            log_port="$(cd "$DOCKER_DIR" && docker compose -f compose.yaml -p "$DOCKER_PROJECT" logs --tail 40 2>/dev/null | grep -oE 'http://0\.0\.0\.0:[0-9]+' | tail -n 1 | awk -F':' '{print $NF}' || true)"
                            if [ -n "$log_port" ] && validate_port "$log_port" && ! grep -q "${DOCKER_PORT}:${log_port}" "${DOCKER_DIR}/compose.yaml"; then
                                warn "В логах обнаружен реальный порт приложения: ${log_port}. Автоматически обновляю проброс на ${DOCKER_PORT}:${log_port}..."
                                sed -i -E "s/([\"']?${DOCKER_PORT}):[0-9]+([\"']?)/\1:${log_port}\2/g" "${DOCKER_DIR}/compose.yaml"
                                (cd "$DOCKER_DIR" && docker compose -f compose.yaml -p "$DOCKER_PROJECT" up -d --force-recreate) >/dev/null 2>&1 || true
                                sleep 4
                                curl -fsS -m 3 "http://127.0.0.1:${DOCKER_PORT}" >/dev/null 2>&1 && curl_ok=1 || curl_ok=0
                            fi
                        fi

                        (cd "$DOCKER_DIR" && docker compose -f compose.yaml -p "$DOCKER_PROJECT" ps)
                        if [ "$ps_ok" -eq 1 ] && [ "$curl_ok" -eq 1 ]; then
                            log "Все контейнеры Up и порт ${DOCKER_PORT} отвечает"
                            st_docker="yes"
                        else
                            err "Пост-проверка Docker провалена: containers_up=${ps_ok}, curl_port_${DOCKER_PORT}=${curl_ok}"
                            warn "Последние логи контейнеров:"
                            (cd "$DOCKER_DIR" && docker compose -f compose.yaml -p "$DOCKER_PROJECT" logs --tail 25) || true
                        fi
                    else
                        err "Ошибка docker compose up -d"
                    fi
                fi
            else
                err "Preflight ISO для docker не пройден"
            fi
        fi

        # 5.4 Ansible (Задание 5)
        set_ctx "BR-SRV:ANSIBLE"
        if [ "$(ask_yn "Настроить Ansible (Задание 5)? (д/н)" "д")" = "y" ]; then
            st_ansible="no"
            ANSIBLE_DIR=$(ask "Рабочий каталог Ansible" "$ANSIBLE_DIR")
            ANSIBLE_KEY=$(ask "Путь к приватному SSH-ключу Ansible" "$ANSIBLE_KEY")

            HQ_RTR_EXT_IP="$(resolve_host_ip "hq-rtr" "$HQ_RTR_EXT_IP")"
            BR_RTR_EXT_IP="$(resolve_host_ip "br-rtr" "$BR_RTR_EXT_IP")"

            HQ_SRV_IP=$(ask_ip "IP-адрес HQ-SRV" "$HQ_SRV_IP")
            SSH_PORT_HQ_SRV="$(probe_ssh_port "$HQ_SRV_IP" "$SSH_PORT_HQ_SRV")"
            USER_HQ_SRV=$(ask "SSH-пользователь HQ-SRV" "$USER_HQ_SRV")
            SSH_PORT_HQ_SRV=$(ask_port "SSH-порт HQ-SRV" "$SSH_PORT_HQ_SRV")

            HQ_CLI_IP=$(ask_ip "IP-адрес HQ-CLI" "$HQ_CLI_IP")
            SSH_PORT_HQ_CLI="$(probe_ssh_port "$HQ_CLI_IP" "22")"
            hint "На рабочей станции ALT пользователь обычно 'hq-cli' или 'user'."
            USER_HQ_CLI=$(ask "SSH-пользователь HQ-CLI" "$USER_HQ_CLI")
            SSH_PORT_HQ_CLI=$(ask_port "SSH-порт HQ-CLI" "$SSH_PORT_HQ_CLI")

            HQ_RTR_EXT_IP=$(ask_ip "IP-адрес HQ-RTR" "$HQ_RTR_EXT_IP")
            SSH_PORT_HQ_RTR="$(probe_ssh_port "$HQ_RTR_EXT_IP" "22")"
            USER_HQ_RTR=$(ask "SSH-пользователь HQ-RTR" "$USER_HQ_RTR")
            SSH_PORT_HQ_RTR=$(ask_port "SSH-порт HQ-RTR (должен быть 22, чтобы не попасть в DNAT 2027)" "$SSH_PORT_HQ_RTR")

            BR_RTR_EXT_IP=$(ask_ip "IP-адрес BR-RTR" "$BR_RTR_EXT_IP")
            SSH_PORT_BR_RTR="$(probe_ssh_port "$BR_RTR_EXT_IP" "22")"
            USER_BR_RTR=$(ask "SSH-пользователь BR-RTR" "$USER_BR_RTR")
            SSH_PORT_BR_RTR=$(ask_port "SSH-порт BR-RTR" "$SSH_PORT_BR_RTR")

            local -a inv_hosts=(
                "servers|hq-srv|${HQ_SRV_IP}|${USER_HQ_SRV}|${SSH_PORT_HQ_SRV}"
                "clients|hq-cli|${HQ_CLI_IP}|${USER_HQ_CLI}|${SSH_PORT_HQ_CLI}"
                "routers|hq-rtr|${HQ_RTR_EXT_IP}|${USER_HQ_RTR}|${SSH_PORT_HQ_RTR}"
                "routers|br-rtr|${BR_RTR_EXT_IP}|${USER_BR_RTR}|${SSH_PORT_BR_RTR}"
            )

            while [ "$(ask_yn "Добавить дополнительный узел в инвентарь Ansible? (д/н)" "н")" = "y" ]; do
                local eg ea ei eu ep
                eg=$(ask "Группа (servers/clients/routers/other)" "other")
                ea=$(ask "Имя хоста (alias)" "br-fw")
                ei=$(ask_ip "IP-адрес хоста" "192.168.30.2")
                ep="$(probe_ssh_port "$ei" "22")"
                eu=$(ask "SSH-пользователь" "net_admin")
                ep=$(ask_port "SSH-порт" "$ep")
                inv_hosts+=("${eg}|${ea}|${ei}|${eu}|${ep}")
            done

            if apt_install ansible openssh-clients sshpass; then
                mkdir -p "$(dirname "$ANSIBLE_KEY")" "$ANSIBLE_DIR"
                chmod 700 "$(dirname "$ANSIBLE_KEY")"
                if [ ! -f "$ANSIBLE_KEY" ]; then
                    ssh-keygen -t ed25519 -f "$ANSIBLE_KEY" -N ""
                    hist "ssh-keygen -t ed25519 -f $ANSIBLE_KEY -N \"\""
                fi

                cat > "${ANSIBLE_DIR}/ansible.cfg" <<EOF
[defaults]
inventory = ${ANSIBLE_DIR}/hosts
host_key_checking = False
interpreter_python = /usr/bin/python3
deprecation_warnings = False

[ssh_connection]
ssh_args = -o IdentitiesOnly=yes -o StrictHostKeyChecking=no
EOF
                hist "nano ${ANSIBLE_DIR}/ansible.cfg"

                {
                    local grp line g a i u p
                    for grp in servers clients routers other; do
                        local has_grp=0
                        for line in "${inv_hosts[@]}"; do
                            IFS='|' read -r g a i u p <<< "$line"
                            [ "$g" = "$grp" ] && has_grp=1
                        done
                        if [ "$has_grp" -eq 1 ]; then
                            echo "[${grp}]"
                            for line in "${inv_hosts[@]}"; do
                                IFS='|' read -r g a i u p <<< "$line"
                                [ "$g" = "$grp" ] && echo "${a} ansible_host=${i} ansible_user=${u} ansible_port=${p}"
                            done
                            echo ""
                        fi
                    done
                    cat <<EOF
[all:vars]
ansible_python_interpreter=/usr/bin/python3
ansible_ssh_private_key_file=${ANSIBLE_KEY}
EOF
                } > "${ANSIBLE_DIR}/hosts"
                hist "nano ${ANSIBLE_DIR}/hosts"

                if [ "$(ask_yn "Разослать публичный ключ ${ANSIBLE_KEY}.pub на узлы сейчас? (д/н)" "д")" = "y" ]; then
                    ANSIBLE_SSH_PASS=$(ask_secret "Основной SSH-пароль узлов" "$ANSIBLE_SSH_PASS")
                    local line g a i u p
                    for line in "${inv_hosts[@]}"; do
                        IFS='|' read -r g a i u p <<< "$line"
                        info "Копирование ключа на ${a} (${u}@${i}:${p})"
                        if ! sshpass -p "$ANSIBLE_SSH_PASS" ssh-copy-id \
                            -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
                            -o ConnectTimeout=5 -o IdentitiesOnly=yes \
                            -o PreferredAuthentications=password -o PubkeyAuthentication=no \
                            -i "${ANSIBLE_KEY}.pub" -p "$p" "${u}@${i}" 2>/dev/null; then
                            warn "Общий пароль не подошёл для ${a} (${u}@${i}:${p}) — введите пароль вручную"
                            ssh-copy-id \
                                -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
                                -o ConnectTimeout=5 -o IdentitiesOnly=yes \
                                -o PreferredAuthentications=password -o PubkeyAuthentication=no \
                                -i "${ANSIBLE_KEY}.pub" -p "$p" "${u}@${i}" || \
                                err "Не удалось доставить ключ на ${a} (${u}@${i}:${p})"
                        fi
                        hist "ssh-copy-id -i ${ANSIBLE_KEY}.pub -p $p ${u}@${i}"
                    done
                fi

                local ping_out=""
                local -a failed_hosts=()
                ping_out="$(cd "$ANSIBLE_DIR" && ansible -o all -m ping 2>&1 || true)"
                hist "cd $ANSIBLE_DIR && ansible all -m ping"
                printf '%s\n' "$ping_out"

                local line g a i u p
                for line in "${inv_hosts[@]}"; do
                    IFS='|' read -r g a i u p <<< "$line"
                    if ! grep -Eq "^${a}[[:space:]]*\|[[:space:]]*SUCCESS.*pong" <<< "$ping_out"; then
                        failed_hosts+=("${a}(${u}@${i}:${p})")
                    fi
                done

                if [ "${#failed_hosts[@]}" -eq 0 ]; then
                    log "Все хосты Ansible ответили pong"
                    st_ansible="yes"
                else
                    err "Не ответили pong в Ansible: ${failed_hosts[*]}"
                fi
            fi
        fi

        save_profile
        flush_clean_history
        print_summary "BR-SRV" "SSH=${st_ssh}" "Samba=${st_samba}" "chrony=${st_chrony}" "docker=${st_docker}" "ansible=${st_ansible}"
    }

    # --- 6. Sudoers на HQ-CLI (с восстановлением чистого SSSD и выводом памятки) ---
    setup_hq_cli_sudo() {
        local standalone="${1:-1}"
        set_ctx "HQ-CLI:SUDO"
        local st_sudo="no"

        HQ_GROUP=$(ask "Доменная группа для ограниченных прав sudo" "$HQ_GROUP")
        local sample_user
        sample_user=$(ask "Пример пользователя из группы $HQ_GROUP (для определения GID)" "${HQ_USER_PREFIX}${HQ_USER_START}")
        SUDO_CMDS=$(ask "Разрешённые команды через запятую" "$SUDO_CMDS")
        SUDO_NOPASSWD=$(ask_yn "Разрешить запуск без пароля (NOPASSWD)? (д/н)" "$SUDO_NOPASSWD")

        if ! id "$sample_user" >/dev/null 2>&1 && ! id "${sample_user}@${DOMAIN}" >/dev/null 2>&1; then
            ensure_ad_daemon_ready "$sample_user" || true
        fi
        disable_krb5_popup

        control sudo public 2>/dev/null || true
        hist "control sudo public"

        local hq_gid=""
        hq_gid="$(getent group "$HQ_GROUP" 2>/dev/null | cut -d: -f3 || true)"
        [ -z "$hq_gid" ] && hq_gid="$(getent group "${HQ_GROUP}@${DOMAIN}" 2>/dev/null | cut -d: -f3 || true)"

        if [ -z "$hq_gid" ]; then
            local lookup_u=""
            if id "$sample_user" >/dev/null 2>&1; then
                lookup_u="$sample_user"
            elif id "${sample_user}@${DOMAIN}" >/dev/null 2>&1; then
                lookup_u="${sample_user}@${DOMAIN}"
            fi
            if [ -n "$lookup_u" ]; then
                hist "id $lookup_u"
                local primary_gid all_gids g
                primary_gid="$(id -g "$lookup_u" 2>/dev/null || true)"
                all_gids="$(id -G "$lookup_u" 2>/dev/null || true)"
                for g in $all_gids; do
                    [ "$g" != "$primary_gid" ] && { hq_gid="$g"; break; }
                done
            fi
        fi

        if [ -z "$hq_gid" ]; then
            warn "GID группы $HQ_GROUP не найден (обычно требуется перезагрузка HQ-CLI после ввода в домен)."
            local manual_gid
            manual_gid=$(ask "Ввести GID вручную или оставить пустым для выхода" "")
            [ -z "$manual_gid" ] && { [ "$standalone" -eq 1 ] && print_summary "HQ-CLI-SUDO" "sudo=no"; return 1; }
            hq_gid="$manual_gid"
        fi

        local -a resolved_cmds=()
        local raw_cmd clean_cmd full_path
        IFS=',' read -ra cmd_arr <<< "$SUDO_CMDS"
        for raw_cmd in "${cmd_arr[@]}"; do
            clean_cmd="$(echo "$raw_cmd" | xargs)"
            [ -z "$clean_cmd" ] && continue
            if [[ "$clean_cmd" == /* ]]; then
                full_path="$clean_cmd"
            else
                full_path="$(command -v "$clean_cmd" 2>/dev/null || echo "/usr/bin/${clean_cmd}")"
            fi
            resolved_cmds+=("$full_path")
        done

        local cmd_spec nopass_prefix=""
        cmd_spec="$(IFS=', '; echo "${resolved_cmds[*]}")"
        [ "$SUDO_NOPASSWD" = "y" ] && nopass_prefix="NOPASSWD: "

        local sudo_file="/etc/sudoers.d/hq_restricted"
        printf '%%#%s ALL=(root) %s%s\n' "$hq_gid" "$nopass_prefix" "$cmd_spec" > "$sudo_file"
        chmod 0440 "$sudo_file"
        hist "EDITOR=nano visudo -f $sudo_file"

        if visudo -cf "$sudo_file"; then
            hist "visudo -c"
            log "Применено правило ($sudo_file):"
            cat "$sudo_file"
            st_sudo="yes(GID=${hq_gid})"
            save_profile
            if [ "$standalone" -eq 1 ]; then
                flush_clean_history
                print_summary "HQ-CLI-SUDO" "sudo=${st_sudo}"
                print_client_cheatsheet
            fi
            return 0
        else
            err "Ошибка синтаксиса в $sudo_file — файл удалён"
            command rm -f "$sudo_file"
            [ "$standalone" -eq 1 ] && print_summary "HQ-CLI-SUDO" "sudo=no"
            return 1
        fi
    }

    # --- 7. HQ-CLI ---
    setup_hq_cli() {
        set_ctx "HQ-CLI"
        fix_boot_hang
        local st_ssh="skip" st_chrony="skip" st_nfs="skip" st_browser="skip" st_ad="skip" st_sudo="skip"

        ensure_local_ssh_access "HQ-CLI"
        case $? in 0) st_ssh="yes" ;; 1) st_ssh="no" ;; esac

        DOMAIN=$(ask_domain "Домен Active Directory" "$DOMAIN")
        AD_REALM="${DOMAIN^^}"
        AD_DOMAIN=$(ask "NetBIOS имя домена (Workgroup)" "$AD_DOMAIN")
        HQ_SRV_IP=$(ask_ip "IP-адрес HQ-SRV (DNS / NFS)" "$HQ_SRV_IP")
        BR_SRV_IP=$(ask_ip "IP-адрес BR-SRV (Контроллер домена)" "$BR_SRV_IP")
        ISP_NTP_IP=$(ask_ip "IP-адрес NTP-сервера ISP" "$ISP_NTP_IP")

        # 7.1 Chrony
        if [ "$(ask_yn "Настроить chrony-клиент на HQ-CLI (Задание 4)? (д/н)" "д")" = "y" ]; then
            setup_chrony_client "$ISP_NTP_IP" && st_chrony="yes" || st_chrony="no"
        fi

        # 7.2 NFS-клиент + проводник nfs:// + тест записи
        set_ctx "HQ-CLI:NFS"
        if [ "$(ask_yn "Настроить автомонтирование NFS и закладку nfs:// в проводнике (Задание 3)? (д/н)" "д")" = "y" ]; then
            st_nfs="no"
            NFS_EXPORT_DIR=$(ask "Удалённая папка NFS на HQ-SRV" "$NFS_EXPORT_DIR")
            CLI_NFS_MOUNT=$(ask "Локальная точка монтирования NFS" "$CLI_NFS_MOUNT")

            if apt_install nfs-utils nfs-clients; then
                apt-get install -y gvfs-backend-nfs gvfs-backends >/dev/null 2>&1 || \
                    apt-get install -y gvfs-nfs >/dev/null 2>&1 || true

                mkdir -p "$CLI_NFS_MOUNT"
                chmod 777 "$CLI_NFS_MOUNT"
                sed -i "\|[[:space:]]${CLI_NFS_MOUNT}[[:space:]]|d" /etc/fstab
                echo "${HQ_SRV_IP}:${NFS_EXPORT_DIR} ${CLI_NFS_MOUNT} nfs defaults,_netdev 0 0" >> /etc/fstab
                hist "mkdir -p $CLI_NFS_MOUNT && nano /etc/fstab && mount -a"
                mount -a || true

                local bmark_line="nfs://${HQ_SRV_IP}${NFS_EXPORT_DIR} NFS_HQ_SRV"
                mkdir -p /etc/skel/.config/gtk-3.0
                touch /etc/skel/.config/gtk-3.0/bookmarks
                grep -qxF "$bmark_line" /etc/skel/.config/gtk-3.0/bookmarks || echo "$bmark_line" >> /etc/skel/.config/gtk-3.0/bookmarks
                chmod 644 /etc/skel/.config/gtk-3.0/bookmarks

                local uhome
                for uhome in /home/*; do
                    [ -d "$uhome" ] || continue
                    mkdir -p "${uhome}/.config/gtk-3.0"
                    touch "${uhome}/.config/gtk-3.0/bookmarks"
                    grep -qxF "$bmark_line" "${uhome}/.config/gtk-3.0/bookmarks" || echo "$bmark_line" >> "${uhome}/.config/gtk-3.0/bookmarks"
                    chown -R "$(stat -c '%u:%g' "$uhome")" "${uhome}/.config/gtk-3.0" 2>/dev/null || true
                done

                if mountpoint -q "$CLI_NFS_MOUNT"; then
                    if touch "${CLI_NFS_MOUNT}/.mod2_rw_test" 2>/dev/null && command rm -f "${CLI_NFS_MOUNT}/.mod2_rw_test" 2>/dev/null; then
                        log "NFS смонтирован в $CLI_NFS_MOUNT с правами записи; добавлена закладка проводника: $bmark_line"
                        st_nfs="yes(rw)"
                    else
                        err "NFS смонтирован в $CLI_NFS_MOUNT, но НЕТ прав на запись! Проверьте chmod 777 и /etc/exports на HQ-SRV."
                    fi
                else
                    err "Точка $CLI_NFS_MOUNT не смонтирована после mount -a"
                fi
            fi
        fi

        # 7.3 Браузер
        set_ctx "HQ-CLI:BROWSER"
        if [ "$(ask_yn "Установить браузер на HQ-CLI (Задание 9)? (д/н)" "д")" = "y" ]; then
            st_browser="no"
            BROWSER_PKG=$(ask "Имя пакета браузера" "$BROWSER_PKG")
            apt_install "$BROWSER_PKG" || apt_install yandex-browser-stable 2>/dev/null || true

            if rpm -q "$BROWSER_PKG" >/dev/null 2>&1 \
                || rpm -q yandex-browser-stable >/dev/null 2>&1 \
                || command -v "$BROWSER_PKG" >/dev/null 2>&1 \
                || command -v yandex-browser-stable >/dev/null 2>&1; then
                log "Браузер '$BROWSER_PKG' установлен и подтверждён"
                st_browser="yes"
            else
                err "Браузер '$BROWSER_PKG' не обнаружен после установки"
            fi
        fi

        # 7.4 Ввод в домен AD + чистый SSSD (без default_domain_suffix) + удаление попапа 'Новый билет'
        set_ctx "HQ-CLI:AD"
        if [ "$(ask_yn "Ввести HQ-CLI в домен $DOMAIN (Задание 1)? (д/н)" "д")" = "y" ]; then
            st_ad="no"
            local cli_name
            cli_name="$(hostname -s 2>/dev/null || echo "hq-cli")"
            cli_name=$(ask "Короткое имя компьютера в домене" "$cli_name")
            AD_ADMIN_USER=$(ask "Учётная запись администратора домена" "$AD_ADMIN_USER")
            AD_ADMIN_PASS=$(ask_secret "Пароль $AD_ADMIN_USER" "$AD_ADMIN_PASS")

            chronyc makestep >/dev/null 2>&1 || true

            local chosen_dns="$HQ_SRV_IP" backup_dns="$BR_SRV_IP"
            if command -v host >/dev/null 2>&1; then
                if host -t SRV "_ldap._tcp.${DOMAIN}" "$HQ_SRV_IP" >/dev/null 2>&1; then
                    chosen_dns="$HQ_SRV_IP"
                    backup_dns="$BR_SRV_IP"
                elif host -t SRV "_ldap._tcp.${DOMAIN}" "$BR_SRV_IP" >/dev/null 2>&1; then
                    chosen_dns="$BR_SRV_IP"
                    backup_dns="$HQ_SRV_IP"
                else
                    warn "Ни HQ-SRV ($HQ_SRV_IP), ни BR-SRV ($BR_SRV_IP) не ответили на SRV _ldap._tcp.${DOMAIN}!"
                fi
            fi
            apply_etcnet_dns "$chosen_dns" "$backup_dns" ""

            grep -q "${DC_SHORT}.${DOMAIN}" /etc/hosts 2>/dev/null || echo "${BR_SRV_IP} ${DC_SHORT}.${DOMAIN} ${DC_SHORT}" >> /etc/hosts
            hostnamectl set-hostname "${cli_name}.${DOMAIN}" 2>/dev/null || true

            if apt_install task-auth-ad-sssd; then
                if net ads testjoin >/dev/null 2>&1; then
                    log "Машина уже в домене (Join is OK)"
                    st_ad="yes"
                else
                    local join_out="" test_out=""
                    info "Выполняю system-auth write ad ..."
                    join_out="$(system-auth write ad "$DOMAIN" "$cli_name" "$AD_DOMAIN" "$AD_ADMIN_USER" "$AD_ADMIN_PASS" 2>&1 || true)"
                    hist "system-auth write ad $DOMAIN $cli_name $AD_DOMAIN $AD_ADMIN_USER '***'"
                    test_out="$(net ads testjoin 2>&1 || true)"
                    hist "net ads testjoin"

                    if grep -qi "Join is OK" <<< "$test_out"; then
                        log "Ввод в домен подтверждён: $test_out"
                        st_ad="yes"
                    else
                        warn "Пробую резервный ввод (smb.conf + net ads join)..."
                        mkdir -p /etc/samba
                        cat > /etc/samba/smb.conf <<EOF
[global]
   workgroup = ${AD_DOMAIN}
   realm = ${AD_REALM}
   security = ads
   kerberos method = secrets and keytab
   winbind use default domain = yes
EOF
                        hist "nano /etc/samba/smb.conf"
                        net ads join -U "${AD_ADMIN_USER}%${AD_ADMIN_PASS}" -S "${DC_SHORT}.${DOMAIN}" || true
                        test_out="$(net ads testjoin 2>&1 || true)"
                        if grep -qi "Join is OK" <<< "$test_out"; then
                            log "Ввод в домен подтверждён: $test_out"
                            st_ad="yes"
                        else
                            err "Ввод в домен не подтверждён (net ads testjoin): $test_out"
                            err "Детали system-auth: $(tail -n 3 <<< "$join_out")"
                        fi
                    fi
                fi

                ensure_ad_daemon_ready "${HQ_USER_PREFIX}${HQ_USER_START}" || true
                disable_krb5_popup
            fi

            save_profile

            if [ "$st_ad" = "yes" ]; then
                if setup_hq_cli_sudo 0; then
                    st_sudo="yes"
                else
                    st_sudo="pending_reboot"
                    if [ "$(ask_yn "Перезагрузить HQ-CLI сейчас (после ребута выберите пункт HQ-CLI-SUDO)? (д/н)" "д")" = "y" ]; then
                        flush_clean_history
                        print_summary "HQ-CLI" "SSH=${st_ssh}" "chrony=${st_chrony}" "NFS=${st_nfs}" "browser=${st_browser}" "AD=${st_ad}" "sudo=${st_sudo}"
                        print_client_cheatsheet
                        sync
                        sleep 2
                        reboot
                    fi
                fi
            fi
        fi

        save_profile
        flush_clean_history
        print_summary "HQ-CLI" "SSH=${st_ssh}" "chrony=${st_chrony}" "NFS=${st_nfs}" "browser=${st_browser}" "AD=${st_ad}" "sudo=${st_sudo}"
        print_client_cheatsheet
    }

    # --- Сервисные пункты меню ---
    show_parameters() {
        set_ctx "PARAMS"
        printf '\n\033[1;36m=== Текущие параметры ===\033[0m\n'
        echo "  Домен / AD:  DOMAIN=$DOMAIN | REALM=$AD_REALM | WORKGROUP=$AD_DOMAIN | DC=$DC_SHORT"
        echo "  Юзеры AD:    GROUP=$HQ_GROUP | PREFIX=$HQ_USER_PREFIX | RANGE=${HQ_USER_START}..$((HQ_USER_START+HQ_USER_COUNT-1))"
        echo "  Sudo HQ-CLI: CMDS=$SUDO_CMDS | NOPASSWD=$SUDO_NOPASSWD"
        echo "  Сеть / NTP:  ISP_NTP=$ISP_NTP_IP (stratum=$ISP_STRATUM, allow=$ISP_NTP_ALLOW)"
        echo "  Роутеры:     HQ-RTR=$HQ_RTR_EXT_IF/$HQ_RTR_EXT_IP ($USER_HQ_RTR:$SSH_PORT_HQ_RTR, dnat:$HQ_RTR_DNAT_WEB_PORT) | BR-RTR=$BR_RTR_EXT_IF/$BR_RTR_EXT_IP ($USER_BR_RTR:$SSH_PORT_BR_RTR, dnat:$BR_RTR_DNAT_DOCKER_PORT)"
        echo "  Серверы/CLI: HQ-SRV=$HQ_SRV_IP ($USER_HQ_SRV:$SSH_PORT_HQ_SRV) | BR-SRV=$BR_SRV_IP ($USER_BR_SRV:$SSH_PORT_BR_SRV) | HQ-CLI=$HQ_CLI_IP ($USER_HQ_CLI:$SSH_PORT_HQ_CLI)"
        echo "  RAID / NFS:  $RAID_DEV (lvl=$RAID_LEVEL, fs=$RAID_FS) -> $RAID_MOUNT | NFS=$NFS_EXPORT_DIR -> $CLI_NFS_MOUNT ($HQ_CLI_NET)"
        echo "  Web / DB:    DB=$WEB_DB_NAME | USER=$WEB_DB_USER | HOST=$WEB_DB_HOST | ROOT=$WEB_ROOT | PORT=$WEB_PORT"
        echo "  Docker:      PROJECT=$DOCKER_PROJECT | DIR=$DOCKER_DIR | PORT=$DOCKER_PORT | DB=$DOCKER_DB_NAME/$DOCKER_DB_USER"
        echo "  ISO/Browser: ISO_DEV=$ISO_DEV | ISO_MOUNT=$ISO_MOUNT | BROWSER=$BROWSER_PKG"
        echo ""
    }

    edit_parameters() {
        set_ctx "PARAMS:EDIT"
        DOMAIN=$(ask_domain "Домен" "$DOMAIN")
        AD_REALM="${DOMAIN^^}"
        AD_DOMAIN=$(ask "Workgroup" "$AD_DOMAIN")
        ISP_NTP_IP=$(ask_ip "IP NTP-сервера ISP" "$ISP_NTP_IP")
        HQ_RTR_EXT_IP=$(ask_ip "Внешний IP HQ-RTR" "$HQ_RTR_EXT_IP")
        BR_RTR_EXT_IP=$(ask_ip "Внешний IP BR-RTR" "$BR_RTR_EXT_IP")
        HQ_SRV_IP=$(ask_ip "IP HQ-SRV" "$HQ_SRV_IP")
        BR_SRV_IP=$(ask_ip "IP BR-SRV" "$BR_SRV_IP")
        HQ_CLI_IP=$(ask_ip "IP HQ-CLI" "$HQ_CLI_IP")
        HQ_CLI_NET=$(ask_cidr "Подсеть HQ-CLI (CIDR)" "$HQ_CLI_NET")
        RAID_LEVEL=$(ask_raid_level "$RAID_LEVEL")
        RAID_FS=$(ask "ФС RAID" "$RAID_FS")
        WEB_DB_NAME=$(ask "Имя БД сайта" "$WEB_DB_NAME")
        WEB_DB_USER=$(ask "Пользователь БД сайта" "$WEB_DB_USER")
        WEB_DB_PASS=$(ask_secret "Пароль БД сайта" "$WEB_DB_PASS")
        DOCKER_PORT=$(ask_port "Порт Docker-приложения" "$DOCKER_PORT")
        ISO_DEV=$(ask "Устройство/путь Additional.iso" "$ISO_DEV")
        save_profile
        log "Параметры обновлены и сохранены."
    }

    # --- Комплексная диагностика ---
    check_parameters() {
        set_ctx "CHECK"
        local issues=0

        _chk_ok()   { printf '  \033[1;32m[ OK ]\033[0m %s\n' "$*"; }
        _chk_fail() { printf '  \033[1;31m[FAIL]\033[0m %s\n' "$*"; issues=$((issues + 1)); }
        _chk_info() { printf '  \033[1;33m[INFO]\033[0m %s\n' "$*"; }

        printf '\n\033[1;36m=== 1. Проверка синтаксиса параметров ===\033[0m\n'
        validate_domain "$DOMAIN"    && _chk_ok "DOMAIN=$DOMAIN" || _chk_fail "Неверный DOMAIN: $DOMAIN"
        validate_ip "$ISP_NTP_IP"    && _chk_ok "ISP_NTP_IP=$ISP_NTP_IP" || _chk_fail "Неверный ISP_NTP_IP"
        validate_ip "$HQ_SRV_IP"     && _chk_ok "HQ_SRV_IP=$HQ_SRV_IP" || _chk_fail "Неверный HQ_SRV_IP"
        validate_ip "$BR_SRV_IP"     && _chk_ok "BR_SRV_IP=$BR_SRV_IP" || _chk_fail "Неверный BR_SRV_IP"
        validate_ip "$HQ_CLI_IP"     && _chk_ok "HQ_CLI_IP=$HQ_CLI_IP" || _chk_fail "Неверный HQ_CLI_IP"
        validate_cidr "$HQ_CLI_NET"  && _chk_ok "HQ_CLI_NET=$HQ_CLI_NET" || _chk_fail "Неверный HQ_CLI_NET"

        printf '\n\033[1;36m=== 2. Проверка сети, DNS и SSH ===\033[0m\n'
        if [ "$DETECTED_ROLE" = "ISP" ]; then
            ping -c 1 -W 2 "$HQ_RTR_EXT_IP" >/dev/null 2>&1 && _chk_ok "Ping HQ-RTR ($HQ_RTR_EXT_IP)" || _chk_fail "Нет ping до HQ-RTR ($HQ_RTR_EXT_IP)"
            ping -c 1 -W 2 "$BR_RTR_EXT_IP" >/dev/null 2>&1 && _chk_ok "Ping BR-RTR ($BR_RTR_EXT_IP)" || _chk_fail "Нет ping до BR-RTR ($BR_RTR_EXT_IP)"
        else
            ping -c 1 -W 2 "$ISP_NTP_IP" >/dev/null 2>&1 && _chk_ok "Ping ISP ($ISP_NTP_IP)" || _chk_fail "Нет ping до ISP ($ISP_NTP_IP)"
            ping -c 1 -W 2 "$HQ_SRV_IP" >/dev/null 2>&1 && _chk_ok "Ping HQ-SRV ($HQ_SRV_IP)" || _chk_fail "Нет ping до HQ-SRV ($HQ_SRV_IP)"
            ping -c 1 -W 2 "$BR_SRV_IP" >/dev/null 2>&1 && _chk_ok "Ping BR-SRV ($BR_SRV_IP)" || _chk_fail "Нет ping до BR-SRV ($BR_SRV_IP)"

            local cur_ns
            cur_ns="$(awk '/^[[:space:]]*nameserver/{printf "%s ", $2}' /etc/resolv.conf 2>/dev/null || true)"
            _chk_info "nameserver в /etc/resolv.conf: ${cur_ns:-ПУСТО}"
            if command -v host >/dev/null 2>&1; then
                host -t A "hq-srv.${DOMAIN}" >/dev/null 2>&1 \
                    && _chk_ok "DNS A hq-srv.${DOMAIN}" \
                    || _chk_fail "DNS A hq-srv.${DOMAIN} не резолвится"
                host -t SRV "_ldap._tcp.${DOMAIN}" >/dev/null 2>&1 \
                    && _chk_ok "DNS SRV _ldap._tcp.${DOMAIN}" \
                    || _chk_fail "DNS SRV _ldap._tcp.${DOMAIN} не резолвится"
            fi
        fi

        local cur_ssh_p
        cur_ssh_p="$(detect_local_ssh_port)"
        (systemctl is-active --quiet sshd 2>/dev/null || systemctl is-active --quiet ssh 2>/dev/null) \
            && _chk_ok "SSH-сервер активен (порт: ${cur_ssh_p})" \
            || _chk_fail "Служба sshd не запущена"

        printf '\n\033[1;36m=== 3. Проверка сервисов (%s) ===\033[0m\n' "${DETECTED_ROLE:-UNKNOWN}"

        if [ "$DETECTED_ROLE" != "HQ-RTR" ]; then
            local c_trk=""
            c_trk="$(chronyc -n tracking 2>/dev/null || true)"
            if (systemctl is-active --quiet chronyd 2>/dev/null || systemctl is-active --quiet chrony 2>/dev/null) \
                && grep -qiE 'Leap status[[:space:]]*:[[:space:]]*Normal' <<< "$c_trk"; then
                local c_str
                c_str="$(awk -F':' '/Stratum/{gsub(/[[:space:]]/,"",$2); print $2; exit}' <<< "$c_trk")"
                _chk_ok "Chrony синхронизирован (Stratum=${c_str:-?}, Leap=Normal)"
            else
                _chk_fail "Chrony не синхронизирован (Not synchronised или служба остановлена)"
            fi
        fi

        case "$DETECTED_ROLE" in
            ISP)
                if systemctl list-unit-files 2>/dev/null | grep -q '^nginx\.service'; then
                    if systemctl is-active --quiet nginx && ss -tln 2>/dev/null | grep -Eq '[:.]80[[:space:]]'; then
                        _chk_ok "Nginx reverse proxy активен на порту 80"
                    else
                        _chk_fail "Nginx установлен, но не слушает порт 80"
                    fi
                else
                    _chk_info "Nginx на ISP не установлен (опционален для web/docker.${DOMAIN})"
                fi
                ;;
            HQ-RTR|BR-RTR)
                [ "$(sysctl -n net.ipv4.ip_forward 2>/dev/null || echo 0)" = "1" ] && _chk_ok "ip_forward = 1" || _chk_fail "ip_forward = 0"
                local dnat_cnt
                dnat_cnt="$(iptables -t nat -S PREROUTING 2>/dev/null | grep -c 'DNAT' || echo 0)"
                [ "$dnat_cnt" -ge 2 ] && _chk_ok "DNAT-правил в PREROUTING: $dnat_cnt" || _chk_fail "DNAT-правил: $dnat_cnt (нужно >= 2)"
                [ "$cur_ssh_p" = "2027" ] && _chk_fail "Порт SSH роутера = 2027 (конфликт с DNAT 2027! Переведите на 22)"
                ;;
            HQ-SRV)
                local md_st=""
                md_st="$(mdadm --detail "$RAID_DEV" 2>/dev/null | awk -F':' '/State[[:space:]]*:/{gsub(/^[[:space:]]+/,"",$2); print $2; exit}')"
                if mountpoint -q "$RAID_MOUNT" && [[ "${md_st,,}" == *clean* || "${md_st,,}" == *active* ]]; then
                    _chk_ok "RAID $RAID_DEV смонтирован в $RAID_MOUNT ($md_st)"
                else
                    _chk_fail "RAID $RAID_DEV / $RAID_MOUNT не готов (state='${md_st:-нет}')"
                fi

                if exportfs -s 2>/dev/null | grep -qF "$NFS_EXPORT_DIR"; then
                    if exportfs -s 2>/dev/null | grep -F "$NFS_EXPORT_DIR" | grep -q 'insecure'; then
                        _chk_ok "NFS-экспорт $NFS_EXPORT_DIR активен (с insecure)"
                    else
                        _chk_info "NFS-экспорт $NFS_EXPORT_DIR активен, но без опции insecure"
                    fi
                else
                    _chk_fail "NFS-экспорт $NFS_EXPORT_DIR отсутствует"
                fi

                local tbl_c="0"
                tbl_c="$(mariadb -u root -Nse "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='${WEB_DB_NAME}';" 2>/dev/null \
                    || mariadb -u root -h 127.0.0.1 --protocol=tcp -Nse "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='${WEB_DB_NAME}';" 2>/dev/null \
                    || echo 0)"
                if [[ "$tbl_c" =~ ^[0-9]+$ ]] && [ "$tbl_c" -gt 0 ]; then
                    _chk_ok "MariaDB БД '${WEB_DB_NAME}': таблиц = $tbl_c"
                else
                    _chk_fail "MariaDB БД '${WEB_DB_NAME}' пуста или сокет недоступен (таблиц: $tbl_c)"
                fi

                if systemctl is-active --quiet httpd2 2>/dev/null && [ -f "${WEB_ROOT}/index.php" ] && curl -fsS -m 3 "http://127.0.0.1:${WEB_PORT}/" >/dev/null 2>&1; then
                    _chk_ok "Apache2 (httpd2) отвечает на порту $WEB_PORT"
                else
                    _chk_fail "Apache2 / http://127.0.0.1:${WEB_PORT}/ не отвечает"
                fi
                ;;
            BR-SRV)
                if [ -f /var/lib/samba/private/sam.ldb ] && (systemctl is-active --quiet samba 2>/dev/null || pgrep -x samba >/dev/null 2>&1); then
                    local mem_cnt
                    mem_cnt="$(samba-tool group listmembers "$HQ_GROUP" 2>/dev/null | wc -l || echo 0)"
                    [ "$mem_cnt" -ge "$HQ_USER_COUNT" ] && _chk_ok "Samba DC активен, в '$HQ_GROUP' юзеров: $mem_cnt" || _chk_fail "В '$HQ_GROUP' только $mem_cnt юзеров"
                else
                    _chk_fail "Samba DC не запущен"
                fi

                if systemctl is-active --quiet docker 2>/dev/null && curl -fsS -m 3 "http://127.0.0.1:${DOCKER_PORT}" >/dev/null 2>&1; then
                    _chk_ok "Docker активен, порт $DOCKER_PORT отвечает"
                else
                    _chk_fail "Docker или порт $DOCKER_PORT не отвечает"
                fi

                if [ -f "${ANSIBLE_DIR}/hosts" ]; then
                    local a_out=""
                    a_out="$(cd "$ANSIBLE_DIR" && ansible -o all -m ping 2>&1 || true)"
                    if grep -q 'UNREACHABLE\|FAILED' <<< "$a_out" || ! grep -q 'pong' <<< "$a_out"; then
                        _chk_fail "Ansible ping не прошёл на всех хостах:"
                        printf '%s\n' "$a_out" | sed 's/^/      /'
                    else
                        _chk_ok "Ansible all -m ping: все хосты pong"
                    fi
                else
                    _chk_fail "Инвентарь ${ANSIBLE_DIR}/hosts не найден"
                fi
                ;;
            HQ-CLI)
                if mountpoint -q "$CLI_NFS_MOUNT"; then
                    if touch "${CLI_NFS_MOUNT}/.mod2_chk" 2>/dev/null && command rm -f "${CLI_NFS_MOUNT}/.mod2_chk" 2>/dev/null; then
                        _chk_ok "NFS смонтирован в $CLI_NFS_MOUNT (чтение+запись OK)"
                    else
                        _chk_fail "NFS смонтирован в $CLI_NFS_MOUNT, но НЕТ прав на запись"
                    fi
                else
                    _chk_fail "NFS не смонтирован в $CLI_NFS_MOUNT"
                fi

                (rpm -q "$BROWSER_PKG" >/dev/null 2>&1 || rpm -q yandex-browser-stable >/dev/null 2>&1 || command -v "$BROWSER_PKG" >/dev/null 2>&1) \
                    && _chk_ok "Браузер '$BROWSER_PKG' установлен" || _chk_fail "Браузер не установлен"
                net ads testjoin >/dev/null 2>&1 && _chk_ok "Домен AD: Join is OK" || _chk_fail "Домен AD: testjoin FAIL"

                if systemctl is-active --quiet sssd 2>/dev/null; then
                    _chk_ok "Доменная служба sssd активна"
                elif systemctl is-active --quiet winbind 2>/dev/null; then
                    _chk_ok "Доменная служба winbind активна"
                else
                    _chk_fail "Ни sssd, ни winbind не запущены"
                fi

                local test_dom_u="${HQ_USER_PREFIX}${HQ_USER_START}"
                (id "$test_dom_u" >/dev/null 2>&1 || id "${test_dom_u}@${DOMAIN}" >/dev/null 2>&1) \
                    && _chk_ok "Доменный пользователь '$test_dom_u' резолвится (id OK)" \
                    || _chk_fail "Доменный пользователь '$test_dom_u' не найден (проверьте sssd/keytab)"
                ([ -f /etc/sudoers.d/hq_restricted ] && visudo -cf /etc/sudoers.d/hq_restricted >/dev/null 2>&1) \
                    && _chk_ok "Sudoers (/etc/sudoers.d/hq_restricted) валиден" || _chk_fail "Sudoers не настроен"

                # Проверка доступа к сайтам (прямые IP, DNAT и домены)
                curl -fsS -m 3 "http://hq-srv.${DOMAIN}:${WEB_PORT}" >/dev/null 2>&1 \
                    && _chk_ok "http://hq-srv.${DOMAIN} OK" \
                    || _chk_fail "http://hq-srv.${DOMAIN} недоступен"
                curl -fsS -m 3 "http://${HQ_RTR_EXT_IP}:${HQ_RTR_DNAT_WEB_PORT}" >/dev/null 2>&1 \
                    && _chk_ok "DNAT http://${HQ_RTR_EXT_IP}:${HQ_RTR_DNAT_WEB_PORT} OK" \
                    || _chk_fail "DNAT http://${HQ_RTR_EXT_IP}:${HQ_RTR_DNAT_WEB_PORT} недоступен"
                curl -fsS -m 3 "http://br-srv.${DOMAIN}:${DOCKER_PORT}" >/dev/null 2>&1 \
                    && _chk_ok "http://br-srv.${DOMAIN}:${DOCKER_PORT} OK" \
                    || _chk_fail "http://br-srv.${DOMAIN}:${DOCKER_PORT} недоступен"
                curl -fsS -m 3 "http://${BR_SRV_IP}:${DOCKER_PORT}" >/dev/null 2>&1 \
                    && _chk_ok "http://${BR_SRV_IP}:${DOCKER_PORT} OK" \
                    || _chk_fail "http://${BR_SRV_IP}:${DOCKER_PORT} недоступен"
                curl -fsS -m 3 "http://${BR_RTR_EXT_IP}:${BR_RTR_DNAT_DOCKER_PORT}" >/dev/null 2>&1 \
                    && _chk_ok "DNAT http://${BR_RTR_EXT_IP}:${BR_RTR_DNAT_DOCKER_PORT} OK" \
                    || _chk_fail "DNAT http://${BR_RTR_EXT_IP}:${BR_RTR_DNAT_DOCKER_PORT} недоступен"

                curl -fsS -m 3 "http://web.${DOMAIN}" >/dev/null 2>&1 \
                    && _chk_ok "Reverse Proxy http://web.${DOMAIN} OK" \
                    || _chk_info "http://web.${DOMAIN} недоступен (включите Nginx в пункте ISP)"
                curl -fsS -m 3 "http://docker.${DOMAIN}" >/dev/null 2>&1 \
                    && _chk_ok "Reverse Proxy http://docker.${DOMAIN} OK" \
                    || _chk_info "http://docker.${DOMAIN} недоступен (включите Nginx в пункте ISP)"
                ;;
        esac

        if [ "${#LAST_STATUS[@]}" -gt 0 ]; then
            printf '\n\033[1;36m=== 4. Последние итоги в этой сессии ===\033[0m\n'
            local k
            for k in "${!LAST_STATUS[@]}"; do echo "  [$k]: ${LAST_STATUS[$k]}"; done
        fi

        if [ "$issues" -eq 0 ]; then
            log "Диагностика завершена: 0 проблем."
        else
            err "Найдено проблем: $issues. См. [FAIL] выше."
        fi

        [ "$DETECTED_ROLE" = "HQ-CLI" ] && print_client_cheatsheet
    }

    reset_parameters() {
        set_ctx "PARAMS:RESET"
        if [ "$(ask_yn "Удалить профиль $ENV_FILE и перечитать среду? (д/н)" "н")" = "y" ]; then
            command rm -f "$ENV_FILE"
            DOMAIN="au-team.irpo"; AD_REALM="AU-TEAM.IRPO"; AD_DOMAIN="AU-TEAM"; DC_SHORT="br-srv"
            ISP_NTP_IP="172.16.1.1"; ISP_STRATUM="5"; ISP_NTP_ALLOW="0/0"
            HQ_RTR_EXT_IF="ens19"; HQ_RTR_EXT_IP="172.16.1.2"; HQ_RTR_DNAT_WEB_PORT="8080"
            BR_RTR_EXT_IF="ens19"; BR_RTR_EXT_IP="172.16.2.2"; BR_RTR_DNAT_DOCKER_PORT="8080"
            HQ_SRV_IP="192.168.100.2"; BR_SRV_IP="192.168.0.2"
            HQ_CLI_IP="192.168.200.2"; HQ_CLI_NET="192.168.200.0/28"
            RAID_DEV="/dev/md0"; RAID_LEVEL="0"; RAID_FS="ext4"; RAID_MOUNT="/raid"
            NFS_EXPORT_DIR="/raid/nfs"; NFS_EXPORT_OPTS="rw,no_root_squash,sync,no_subtree_check,insecure"; CLI_NFS_MOUNT="/mnt/nfs"
            WEB_DB_HOST="localhost"; WEB_DB_NAME="webdb"; WEB_DB_USER="web"; WEB_DB_PASS="P@ssw0rd"; WEB_ROOT="/var/www/html"; WEB_PORT="80"
            DOCKER_PROJECT="testapp"; DOCKER_DIR="/root/testapp"; DOCKER_PORT="8080"; DOCKER_DB_NAME="testdb1"; DOCKER_DB_USER="test1c"
            BROWSER_PKG="yandex-browser"; ISO_DEV="/dev/sr0"; ISO_MOUNT="/mnt/iso"
            detect_environment
            log "Профиль сброшен и перечитан из среды."
        fi
    }

    run_machine_role() {
        local machine="$1"
        preview_machine "$machine"
        if [ "$(ask_yn "Выполнить настройку для ${machine}? (д/н)" "н")" != "y" ]; then
            info "Отменено, возврат в меню"
            return 0
        fi
        case "$machine" in
            ISP)         setup_isp ;;
            HQ-RTR)      setup_hq_rtr ;;
            BR-RTR)      setup_br_rtr ;;
            HQ-SRV)      setup_hq_srv ;;
            BR-SRV)      setup_br_srv ;;
            HQ-CLI)      setup_hq_cli ;;
            HQ-CLI-SUDO) setup_hq_cli_sudo 1 ;;
        esac
    }

    # --- Точка входа ---
    detect_environment
    set_ctx "MENU"

    clear
    echo "================================================================"
    echo "   МОДУЛЬ 2 (ALT Linux) — финальный адаптивный скрипт"
    echo "   Порядок: 1.ISP -> 2.HQ-RTR/BR-RTR -> 3.HQ-SRV -> 4.BR-SRV -> 5.HQ-CLI -> ребут -> 6.HQ-CLI-SUDO"
    echo "================================================================"
    info "Хост: $(hostname -f 2>/dev/null || hostname) | Домен: $DOMAIN | Авто-роль: ${DETECTED_ROLE:-не определена}"
    info "Автодетект: HQ-SRV=$HQ_SRV_IP, BR-SRV=$BR_SRV_IP, HQ-CLI=$HQ_CLI_IP, ISP/NTP=$ISP_NTP_IP, ISO=$ISO_DEV"
    echo ""

    if [ -n "$DETECTED_ROLE" ]; then
        if [ "$(ask_yn "Запустить настройку для автоопределённой роли '$DETECTED_ROLE'? (д/н)" "д")" = "y" ]; then
            run_machine_role "$DETECTED_ROLE"
        fi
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
        do
            [ -n "$choice" ] && break
        done

        case "$choice" in
            ISP|HQ-RTR|BR-RTR|HQ-SRV|BR-SRV|HQ-CLI|HQ-CLI-SUDO)
                run_machine_role "$choice"
                ;;
            "SSH-подготовка (для Ansible)")
                ensure_local_ssh_access "${DETECTED_ROLE:-NODE}"
                save_profile
                flush_clean_history
                ;;
            "Показать параметры")               show_parameters ;;
            "Изменить параметры")               edit_parameters ;;
            "Проверить параметры и сервисы")    check_parameters ;;
            "Памятка клиента (сайты и учётки)") print_client_cheatsheet ;;
            "Сбросить параметры")               reset_parameters ;;
            "Выход")
                flush_clean_history
                log "История очищена и обновлена. Выход."
                break
                ;;
        esac
    done
}

mod2_main "$@"
