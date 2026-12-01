#!/bin/bash
# Модуль 2 — адаптивный скрипт (ALT Linux, Задания 1-9)
# Рекомендуемый запуск (для мгновенного обновления history): source mod2.sh

mod2_main() {
    set -u
    trap 'set +u' RETURN

    if [ "$EUID" -ne 0 ]; then
        echo "Ошибка: требуются права root. Выполните 'su -' или 'sudo -i' и запустите снова."
        return 1
    fi

    local SCRIPT_SELF_PATH="${BASH_SOURCE[0]:-$0}"
    local SCRIPT_SELF_NAME=""
    [ -n "$SCRIPT_SELF_PATH" ] && SCRIPT_SELF_NAME="$(basename "$SCRIPT_SELF_PATH")"
    local INVOCATION_CMD=""
    INVOCATION_CMD="$(fc -ln -1 2>/dev/null | sed 's/^[[:space:]]*//' || true)"

    local ENV_FILE="/root/.mod2_profile.env"

    # Параметры по умолчанию (обновляются из профиля, автодетекта и ввода)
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

    local HQ_SRV_IP="192.168.100.2"
    local BR_SRV_IP="192.168.0.2"
    local HQ_CLI_IP="192.168.200.2"
    local HQ_CLI_NET="192.168.200.0/28"

    local SSH_PORT_HQ_SRV="2027"
    local SSH_PORT_BR_SRV="2027"
    local SSH_PORT_HQ_RTR="22"
    local SSH_PORT_BR_RTR="22"
    local SSH_PORT_HQ_CLI="22"

    local USER_HQ_SRV="sshuser"
    local USER_HQ_CLI="user"
    local USER_HQ_RTR="net_admin"
    local USER_BR_RTR="net_admin"
    local ANSIBLE_DIR="/etc/ansible"
    local ANSIBLE_KEY="/root/.ssh/ansible"
    local ANSIBLE_SSH_PASS="P@ssw0rd"

    local RAID_DEV="/dev/md0"
    local RAID_LEVEL="0"
    local RAID_FS="ext4"
    local RAID_MOUNT="/raid"
    local NFS_EXPORT_DIR="/raid/nfs"
    local NFS_EXPORT_OPTS="rw,no_root_squash,sync,no_subtree_check"
    local CLI_NFS_MOUNT="/mnt/nfs"

    local DOCKER_PROJECT="testapp"
    local DOCKER_DIR="/root/testapp"
    local DOCKER_PORT="8080"

    local WEB_DB_HOST="localhost"
    local WEB_DB_NAME="webdb"
    local WEB_DB_USER="web"
    local WEB_DB_PASS="P@ssw0rd"
    local WEB_ROOT="/var/www/html"
    local WEB_PORT="80"

    local BROWSER_PKG="yandex-browser"
    local ISO_DEV="/dev/sr0"
    local ISO_MOUNT="/mnt/iso"

    local APT_UPDATED=0
    local DETECTED_ROLE=""
    local LOG_CTX="INIT"
    local HIST_LOG=()
    local -A LAST_STATUS=()

    # --- Контекстное логирование и UX-подсказки ---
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
            if [ "$idx" -eq 0 ]; then
                joined="$item"
            else
                joined="${joined}, ${item}"
            fi
            idx=$((idx + 1))
        done
        LAST_STATUS["$machine"]="$joined"
        printf '\n\033[1;37m=== [%s] ИТОГИ: %s ===\033[0m\n\n' "$machine" "$joined"
    }

    # --- Учёт ручных команд и очистка истории bash ---
    hist() {
        local cmd="$1"
        [ -n "$cmd" ] || return 0
        HIST_LOG+=("$cmd")
    }

    flush_clean_history() {
        local hist_file="${HISTFILE:-$HOME/.bash_history}"
        mkdir -p "$(dirname "$hist_file")" 2>/dev/null || true
        touch "$hist_file" 2>/dev/null || true

        # Сливаем текущую сессию в файл перед фильтрацией
        history -a 2>/dev/null || true

        local tmp1 tmp2
        tmp1="$(mktemp)"
        tmp2="$(mktemp)"

        # Удаляем следы запуска/загрузки скрипта
        grep -vE '^[[:space:]]*(source|\.)[[:space:]]+|^[[:space:]]*(bash|sh)[[:space:]]+|curl[[:space:]].*\|[[:space:]]*(bash|sh)|wget[[:space:]]|clck\.ru|githubusercontent|mod2\.sh|script1for' "$hist_file" > "$tmp1" 2>/dev/null || true

        awk -v inv="$INVOCATION_CMD" -v sp="$SCRIPT_SELF_PATH" -v sn="$SCRIPT_SELF_NAME" '
            {
                if (inv != "" && $0 == inv) next
                if (sp != "" && index($0, sp) > 0) next
                if (sn != "" && sn != "bash" && sn != "-bash" && index($0, sn) > 0) next
                print $0
            }
        ' "$tmp1" > "$tmp2" 2>/dev/null || cp -f "$tmp1" "$tmp2"

        # Дописываем реально выполненные команды текущей сессии (включая nano ... на изменённые конфиги)
        if [ "${#HIST_LOG[@]}" -gt 0 ]; then
            local cmd
            for cmd in "${HIST_LOG[@]}"; do
                grep -qxF "$cmd" "$tmp2" 2>/dev/null || echo "$cmd" >> "$tmp2"
            done
        fi

        mv -f "$tmp2" "$hist_file"
        rm -f "$tmp1" 2>/dev/null || true

        # Перезагружаем историю в активной оболочке (работает при запуске через source)
        history -c 2>/dev/null || true
        history -r "$hist_file" 2>/dev/null || true
    }

    # --- Ввод и валидация ---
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
            if [ "${#o}" -gt 1 ] && [[ "$o" == 0* ]]; then
                return 1
            fi
            [ "$((10#$o))" -le 255 ] || return 1
        done
        return 0
    }

    validate_cidr() {
        local cidr="$1"
        [[ "$cidr" == */* ]] || return 1
        local ip="${cidr%/*}"
        local pref="${cidr#*/}"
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
            if validate_ip "$v"; then
                echo "$v"
                return 0
            fi
            err "Некорректный IPv4: '$v'. Пример правильного IP: 192.168.100.2 (без маски /24)." >&2
        done
    }

    ask_cidr() {
        local p="$1" d="$2" v=""
        while true; do
            v="$(ask "$p" "$d")"
            if validate_cidr "$v"; then
                echo "$v"
                return 0
            fi
            err "Некорректная подсеть CIDR: '$v'. Пример: 192.168.200.0/28." >&2
        done
    }

    ask_port() {
        local p="$1" d="$2" v=""
        while true; do
            v="$(ask "$p" "$d")"
            if validate_port "$v"; then
                echo "$v"
                return 0
            fi
            err "Некорректный порт: '$v'. Укажите число от 1 до 65535." >&2
        done
    }

    ask_domain() {
        local p="$1" d="$2" v=""
        while true; do
            v="$(ask "$p" "$d")"
            if validate_domain "$v"; then
                echo "$v"
                return 0
            fi
            err "Некорректный домен: '$v'. Пример: au-team.irpo." >&2
        done
    }

    # --- Профиль (полное сохранение параметров) ---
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
HQ_SRV_IP=$(printf '%q' "$HQ_SRV_IP")
BR_SRV_IP=$(printf '%q' "$BR_SRV_IP")
HQ_CLI_IP=$(printf '%q' "$HQ_CLI_IP")
HQ_CLI_NET=$(printf '%q' "$HQ_CLI_NET")
SSH_PORT_HQ_SRV=$(printf '%q' "$SSH_PORT_HQ_SRV")
SSH_PORT_BR_SRV=$(printf '%q' "$SSH_PORT_BR_SRV")
SSH_PORT_HQ_RTR=$(printf '%q' "$SSH_PORT_HQ_RTR")
SSH_PORT_BR_RTR=$(printf '%q' "$SSH_PORT_BR_RTR")
SSH_PORT_HQ_CLI=$(printf '%q' "$SSH_PORT_HQ_CLI")
USER_HQ_SRV=$(printf '%q' "$USER_HQ_SRV")
USER_HQ_CLI=$(printf '%q' "$USER_HQ_CLI")
USER_HQ_RTR=$(printf '%q' "$USER_HQ_RTR")
USER_BR_RTR=$(printf '%q' "$USER_BR_RTR")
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
        local ip="$1" fallback="$2" p
        for p in "$fallback" 2027 22; do
            if timeout 1 bash -c "exec 3<>/dev/tcp/${ip}/${p}" 2>/dev/null; then
                exec 3<&- 3>&- 2>/dev/null || true
                echo "$p"
                return 0
            fi
        done
        echo "$fallback"
    }

    detect_local_ssh_port() {
        local cfg="/etc/openssh/sshd_config"
        [ -f "$cfg" ] || cfg="/etc/ssh/sshd_config"
        local p=""
        if [ -f "$cfg" ]; then
            p="$(awk 'tolower($1)=="port"{print $2; exit}' "$cfg" 2>/dev/null || true)"
        fi
        echo "${p:-22}"
    }

    detect_iso_device() {
        # Приоритет: LABEL содержит additional (регистронезависимо)
        local sr lbl
        for sr in /dev/sr*; do
            [ -b "$sr" ] || continue
            lbl="$(blkid -s LABEL -o value "$sr" 2>/dev/null || lsblk -no LABEL "$sr" 2>/dev/null | head -n 1 || true)"
            if [[ "${lbl,,}" == *additional* ]]; then
                echo "$sr"
                return 0
            fi
        done
        # Фолбэк: наименьший ненулевой CD/ROM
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
            HQ-RTR)
                [ -n "${def_if:-}" ] && HQ_RTR_EXT_IF="$def_if"
                [ -n "${def_ip:-}" ] && validate_ip "$def_ip" && HQ_RTR_EXT_IP="$def_ip"
                [ -n "${def_gw:-}" ] && validate_ip "$def_gw" && ISP_NTP_IP="$def_gw"
                SSH_PORT_HQ_RTR="$(detect_local_ssh_port)"
                ;;
            BR-RTR)
                [ -n "${def_if:-}" ] && BR_RTR_EXT_IF="$def_if"
                [ -n "${def_ip:-}" ] && validate_ip "$def_ip" && BR_RTR_EXT_IP="$def_ip"
                [ -n "${def_gw:-}" ] && validate_ip "$def_gw" && ISP_NTP_IP="$def_gw"
                SSH_PORT_BR_RTR="$(detect_local_ssh_port)"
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
                ;;
        esac

        HQ_SRV_IP="$(resolve_host_ip "hq-srv" "$HQ_SRV_IP")"
        BR_SRV_IP="$(resolve_host_ip "br-srv" "$BR_SRV_IP")"
        HQ_CLI_IP="$(resolve_host_ip "hq-cli" "$HQ_CLI_IP")"

        if [ "$DETECTED_ROLE" != "HQ-RTR" ] && [ "$DETECTED_ROLE" != "BR-RTR" ]; then
            local dns_isp=""
            dns_isp="$(getent ahostsv4 "docker.${DOMAIN}" 2>/dev/null | awk '{print $1; exit}')"
            [ -z "$dns_isp" ] && dns_isp="$(getent ahostsv4 "web.${DOMAIN}" 2>/dev/null | awk '{print $1; exit}')"
            [ -z "$dns_isp" ] && dns_isp="$(getent ahostsv4 "isp.${DOMAIN}" 2>/dev/null | awk '{print $1; exit}')"
            [ -n "${dns_isp:-}" ] && validate_ip "$dns_isp" && ISP_NTP_IP="$dns_isp"
        fi

        if [ "$DETECTED_ROLE" = "HQ-SRV" ] && validate_ip "$HQ_CLI_IP"; then
            local cli_prefix="${HQ_CLI_IP%.*}"
            if [[ "$HQ_CLI_NET" != "${cli_prefix}."* ]]; then
                HQ_CLI_NET="${cli_prefix}.0/28"
            fi
        fi

        ISO_DEV="$(detect_iso_device)"
    }

    # --- Безопасный поиск свободных дисков ---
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
                if [ -n "${line_mnt:-}" ]; then
                    busy=1
                    break
                fi
            done < <(lsblk -nr -o NAME,TYPE,FSTYPE,MOUNTPOINTS "/dev/${disk}" 2>/dev/null)

            [ "$busy" -eq 0 ] && echo "/dev/${disk}"
        done < <(lsblk -dn -o NAME,TYPE 2>/dev/null | awk '$2=="disk"{print $1}')
    }

    # --- Установка пакетов ALT Linux ---
    apt_install() {
        if [ "$APT_UPDATED" -eq 0 ]; then
            info "Обновление базы пакетов (apt-get update)..."
            apt-get update -y || warn "apt-get update вернул предупреждение"
            hist "apt-get update"
            APT_UPDATED=1
        fi
        hist "apt-get install -y $*"
        apt-get install -y "$@"
    }

    # --- Монтирование и Preflight ISO ---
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

    preflight_iso_check() {
        local mode="${1:-all}"
        local prev_ctx="$LOG_CTX"
        set_ctx "${prev_ctx}:ISO"

        while true; do
            if ! mountpoint -q "$ISO_MOUNT"; then
                info "Образ Additional.iso ещё не смонтирован. Подключённые диски:"
                lsblk -o NAME,SIZE,TYPE,LABEL,MOUNTPOINTS 2>/dev/null || lsblk
                hint "Обычно Additional.iso имеет размер ~600 МБ (/dev/sr0 или /dev/sr1). Если сомневаетесь — нажмите Enter."
                ISO_DEV=$(ask "Устройство (/dev/sr*), файл .iso или папка Additional" "$ISO_DEV")
                if ! mount_iso_source "$ISO_DEV"; then
                    err "Не удалось смонтировать '$ISO_DEV' в $ISO_MOUNT"
                    if [ "$(ask_yn "Указать другой путь/устройство и повторить? (д/н)" "д")" = "y" ]; then
                        continue
                    fi
                    set_ctx "$prev_ctx"
                    return 1
                fi
            fi

            local has_web_dir=0 has_docker_dir=0 tar_count=0
            [ -n "$(find "$ISO_MOUNT" -maxdepth 3 -type d -name 'web' 2>/dev/null | head -n 1)" ] && has_web_dir=1
            [ -n "$(find "$ISO_MOUNT" -maxdepth 3 -type d -name 'docker' 2>/dev/null | head -n 1)" ] && has_docker_dir=1
            tar_count="$(find "$ISO_MOUNT" -maxdepth 3 -type f -name '*.tar' 2>/dev/null | wc -l)"

            local critical_fail=0
            if [ "$has_web_dir" -eq 0 ] && [ "$has_docker_dir" -eq 0 ] && [ "$tar_count" -eq 0 ]; then
                err "В $ISO_MOUNT нет маркеров Additional.iso (web/, docker/, *.tar). Скорее всего, смонтирован установочный DVD ALT Linux."
                critical_fail=1
            fi

            if [ "$critical_fail" -eq 0 ] && { [ "$mode" = "web" ] || [ "$mode" = "all" ]; }; then
                local f_index f_sql f_logo
                f_index="$(find "$ISO_MOUNT" -maxdepth 4 -type f -name 'index.php' 2>/dev/null | head -n 1 || true)"
                f_sql="$(find "$ISO_MOUNT" -maxdepth 4 -type f -name '*.sql' 2>/dev/null | head -n 1 || true)"
                f_logo="$(find "$ISO_MOUNT" -maxdepth 4 -type f -name 'logo.png' 2>/dev/null | head -n 1 || true)"
                [ -z "$f_index" ] && { err "Preflight [web]: не найден обязательный файл index.php"; critical_fail=1; }
                [ -z "$f_sql" ]   && { err "Preflight [web]: не найден обязательный дамп *.sql"; critical_fail=1; }
                [ -z "$f_logo" ]  && warn "Preflight [web]: файл logo.png не найден (некритично)"
            fi

            if [ "$critical_fail" -eq 0 ] && { [ "$mode" = "docker" ] || [ "$mode" = "all" ]; }; then
                local f_compose
                f_compose="$(find "$ISO_MOUNT" -maxdepth 4 -type f \( -name 'compose.yaml' -o -name 'compose.yml' -o -name 'docker-compose.yml' -o -name 'docker-compose.yaml' \) 2>/dev/null | head -n 1 || true)"
                [ -z "$f_compose" ] && { err "Preflight [docker]: не найден compose.yaml / docker-compose.yml"; critical_fail=1; }
                [ "$tar_count" -lt 1 ] && { err "Preflight [docker]: не найдено ни одного образа *.tar"; critical_fail=1; }
            fi

            if [ "$critical_fail" -eq 0 ]; then
                log "Preflight ISO ($mode) успешно пройден: $ISO_MOUNT"
                set_ctx "$prev_ctx"
                return 0
            fi

            if [ "$(ask_yn "Указать другой ISO/привод и повторить проверку? (д/н)" "д")" = "y" ]; then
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

    # --- Chrony-клиент (исправлено для HQ-CLI: -n, стоп timesyncd/ntpd, ожидание сокета) ---
    setup_chrony_client() {
        local ntp_ip="$1"
        local prev_ctx="$LOG_CTX"
        set_ctx "${prev_ctx}:CHRONY"

        log "Настройка клиента NTP (chrony -> $ntp_ip)"
        # Отключаем конфликтующие службы времени (на HQ-CLI часто включён systemd-timesyncd)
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

        # Ждём инициализацию сокета chronyd и появление источника (с флагом -n, без обратного DNS!)
        local waited=0 ok=0
        while [ "$waited" -lt 10 ]; do
            if (systemctl is-active --quiet chronyd 2>/dev/null || systemctl is-active --quiet chrony 2>/dev/null) \
                && chronyc -n tracking >/dev/null 2>&1 \
                && chronyc -n sources 2>/dev/null | grep -qF "$ntp_ip"; then
                ok=1
                break
            fi
            sleep 1
            waited=$((waited + 1))
        done

        chronyc makestep >/dev/null 2>&1 || true
        hist "chronyc -n sources"

        if [ "$ok" -eq 1 ]; then
            chronyc -n sources
            chronyc -n tracking
            set_ctx "$prev_ctx"
            return 0
        else
            err "Chrony не прошёл проверку для источника $ntp_ip"
            if ! ping -c 1 -W 2 "$ntp_ip" >/dev/null 2>&1; then
                err "Нет сетевого ping до $ntp_ip — проверьте маршруты/шлюз/ISP!"
            else
                warn "Ping до $ntp_ip есть, проверьте: (1) запущен ли chronyd на ISP, (2) разрешён ли UDP/123, (3) статус chronyd локально."
            fi
            systemctl status chronyd --no-pager -l 2>/dev/null | head -n 10 || true
            chronyc -n sources 2>/dev/null || true
            set_ctx "$prev_ctx"
            return 1
        fi
    }

    # --- Интерактивный DNAT с защитой от дубликатов и спама ---
    setup_router_dnat_interactive() {
        local ext_if="$1"
        local ext_ip="$2"
        shift 2
        local rules=("$@")
        local max_rules=20
        local prev_ctx="$LOG_CTX"
        set_ctx "${prev_ctx}:DNAT"

        log "Включение ip_forward и настройка DNAT на $ext_if ($ext_ip)"
        for f in /etc/net/sysctl.conf /etc/sysctl.conf; do
            if [ -f "$f" ] && grep -q '^[[:space:]]*net\.ipv4\.ip_forward' "$f"; then
                sed -i -E 's/^[[:space:]]*net\.ipv4\.ip_forward.*/net.ipv4.ip_forward = 1/' "$f"
            elif [ -f "$f" ]; then
                echo 'net.ipv4.ip_forward = 1' >> "$f"
            fi
        done
        sysctl -w net.ipv4.ip_forward=1 >/dev/null 2>&1 || true
        hist "nano /etc/net/sysctl.conf"
        hist "sysctl -p"

        # Удобное меню управления списком правил (защита от спама и дублей)
        while true; do
            printf '\n\033[1;36mСписок правил DNAT (%d/%d) на %s (%s):\033[0m\n' "${#rules[@]}" "$max_rules" "$ext_if" "$ext_ip"
            local idx=0 r p_r ep_r dip_r dp_r
            for r in "${rules[@]}"; do
                IFS=':' read -r p_r ep_r dip_r dp_r <<< "$r"
                printf '  [%d] %s:%s  -->  %s:%s\n' "$((idx + 1))" "$p_r" "$ep_r" "$dip_r" "$dp_r"
                idx=$((idx + 1))
            done
            echo "  Действия: [Enter/1] Применить | [2] Добавить правило | [3] Удалить правило"
            local act=""
            read -r -p "Выберите действие [1]: " act
            act="${act:-1}"

            case "$act" in
                1)
                    if [ "${#rules[@]}" -eq 0 ]; then
                        warn "Список правил пуст. Добавьте хотя бы одно правило."
                        continue
                    fi
                    break
                    ;;
                2)
                    if [ "${#rules[@]}" -ge "$max_rules" ]; then
                        err "Достигнут лимит правил ($max_rules). Удалите лишние правила перед добавлением."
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

                    # Защита от точного дубликата и конфликта по (proto, ext_port)
                    local exact_dup=0 conflict_idx=-1
                    idx=0
                    for r in "${rules[@]}"; do
                        if [ "$r" = "$new_rule" ]; then
                            exact_dup=1
                            break
                        fi
                        IFS=':' read -r p_r ep_r _ _ <<< "$r"
                        if [ "$p_r" = "$n_proto" ] && [ "$ep_r" = "$n_eport" ]; then
                            conflict_idx="$idx"
                        fi
                        idx=$((idx + 1))
                    done

                    if [ "$exact_dup" -eq 1 ]; then
                        warn "Правило '$new_rule' уже есть в списке — дубликат отклонён."
                    elif [ "$conflict_idx" -ge 0 ]; then
                        warn "Внешний порт ${n_proto}/${n_eport} уже занят правилом: ${rules[$conflict_idx]}"
                        if [ "$(ask_yn "Заменить существующее правило на $new_rule? (д/н)" "н")" = "y" ]; then
                            rules[$conflict_idx]="$new_rule"
                            info "Правило обновлено."
                        fi
                    else
                        rules+=("$new_rule")
                        info "Добавлено: $new_rule"
                    fi
                    ;;
                3)
                    if [ "${#rules[@]}" -eq 0 ]; then
                        warn "Список уже пуст."
                        continue
                    fi
                    local del_n
                    del_n="$(ask "Номер правила для удаления (1-${#rules[@]})" "1")"
                    if [[ "$del_n" =~ ^[0-9]+$ ]] && [ "$del_n" -ge 1 ] && [ "$del_n" -le "${#rules[@]}" ]; then
                        local new_arr=() i=0
                        for r in "${rules[@]}"; do
                            [ "$i" -ne $((del_n - 1)) ] && new_arr+=("$r")
                            i=$((i + 1))
                        done
                        rules=("${new_arr[@]}")
                        info "Правило #$del_n удалено."
                    else
                        err "Некорректный номер."
                    fi
                    ;;
                *)
                    err "Введите 1, 2 или 3."
                    ;;
            esac
        done

        local proto eport dip dport
        for r in "${rules[@]}"; do
            IFS=':' read -r proto eport dip dport <<< "$r"
            # Чистим возможные старые широкие правила без -i/-d
            iptables -t nat -D PREROUTING -p "$proto" --dport "$eport" -j DNAT --to-destination "${dip}:${dport}" 2>/dev/null || true
            if ! iptables -t nat -C PREROUTING -i "$ext_if" -d "$ext_ip" -p "$proto" --dport "$eport" -j DNAT --to-destination "${dip}:${dport}" 2>/dev/null; then
                iptables -t nat -I PREROUTING 1 -i "$ext_if" -d "$ext_ip" -p "$proto" --dport "$eport" -j DNAT --to-destination "${dip}:${dport}"
            fi
            hist "iptables -t nat -I PREROUTING 1 -i $ext_if -d $ext_ip -p $proto --dport $eport -j DNAT --to-destination ${dip}:${dport}"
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
            if ! iptables -t nat -C PREROUTING -i "$ext_if" -d "$ext_ip" -p "$proto" --dport "$eport" -j DNAT --to-destination "${dip}:${dport}" 2>/dev/null; then
                err "Правило DNAT не подтверждено: $ext_if $ext_ip $proto:$eport -> $dip:$dport"
                all_ok=1
            fi
        done

        iptables -t nat -L PREROUTING -n -v --line-numbers
        set_ctx "$prev_ctx"
        return "$all_ok"
    }

    # --- Preview перед выполнением ---
    preview_machine() {
        local m="$1"
        printf '\n\033[1;35m=== ПЛАН НАСТРОЙКИ: %s ===\033[0m\n' "$m"
        case "$m" in
            ISP)
                echo "  • Chrony NTP-сервер: stratum=${ISP_STRATUM}, allow=${ISP_NTP_ALLOW}"
                ;;
            HQ-RTR)
                echo "  • DNAT на ${HQ_RTR_EXT_IF} (${HQ_RTR_EXT_IP}): 8080 -> ${HQ_SRV_IP}:${WEB_PORT}, ${SSH_PORT_HQ_SRV} -> ${HQ_SRV_IP}:${SSH_PORT_HQ_SRV}"
                echo "  • Опционально: chrony-клиент -> ${ISP_NTP_IP}"
                ;;
            BR-RTR)
                echo "  • Chrony-клиент -> ${ISP_NTP_IP}"
                echo "  • DNAT на ${BR_RTR_EXT_IF} (${BR_RTR_EXT_IP}): ${DOCKER_PORT} -> ${BR_SRV_IP}:${DOCKER_PORT}, ${SSH_PORT_BR_SRV} -> ${BR_SRV_IP}:${SSH_PORT_BR_SRV}"
                ;;
            HQ-SRV)
                echo "  • DNS SRV-записи (опц.): ${DC_SHORT}.${DOMAIN} в зоне ${DOMAIN}"
                echo "  • RAID: ${RAID_DEV} (уровень ${RAID_LEVEL}, ФС ${RAID_FS}) -> ${RAID_MOUNT}"
                echo "  • NFS-сервер: ${NFS_EXPORT_DIR} -> ${HQ_CLI_NET} (${NFS_EXPORT_OPTS})"
                echo "  • Chrony-клиент -> ${ISP_NTP_IP}"
                echo "  • Web: Apache+PHP+MariaDB (БД=${WEB_DB_NAME}, юзер=${WEB_DB_USER}, корень=${WEB_ROOT}, порт=${WEB_PORT}, ISO=${ISO_DEV})"
                ;;
            BR-SRV)
                echo "  • Samba DC: домен=${DOMAIN} (${AD_REALM}/${AD_DOMAIN}), группа=${HQ_GROUP}, юзеры=${HQ_USER_PREFIX}${HQ_USER_START}..$((HQ_USER_START+HQ_USER_COUNT-1))"
                echo "  • Политика паролей: длина>=${PWD_MIN_LEN}, блокировка=${PWD_LOCKOUT_THRESHOLD}"
                echo "  • Chrony-клиент -> ${ISP_NTP_IP}"
                echo "  • Docker: проект=${DOCKER_PROJECT}, папка=${DOCKER_DIR}, порт=${DOCKER_PORT}, ISO=${ISO_DEV}"
                echo "  • Ansible: ${ANSIBLE_DIR} (hq-srv=${HQ_SRV_IP}:${SSH_PORT_HQ_SRV}, hq-cli=${HQ_CLI_IP}:${SSH_PORT_HQ_CLI}, hq-rtr=${HQ_RTR_EXT_IP}:${SSH_PORT_HQ_RTR}, br-rtr=${BR_RTR_EXT_IP}:${SSH_PORT_BR_RTR})"
                ;;
            HQ-CLI)
                echo "  • Chrony-клиент -> ${ISP_NTP_IP}"
                echo "  • NFS-клиент: ${HQ_SRV_IP}:${NFS_EXPORT_DIR} -> ${CLI_NFS_MOUNT}"
                echo "  • Браузер: пакет ${BROWSER_PKG}"
                echo "  • Ввод в домен AD: ${DOMAIN} (${AD_DOMAIN}) + sudoers для группы ${HQ_GROUP} (${SUDO_CMDS})"
                ;;
            HQ-CLI-SUDO)
                echo "  • Настройка /etc/sudoers.d/hq_restricted для доменной группы ${HQ_GROUP}: команды ${SUDO_CMDS} (NOPASSWD=${SUDO_NOPASSWD})"
                ;;
        esac
        hint "Любой параметр можно изменить на следующих шагах; нажатие Enter оставляет значение в [скобках]."
        echo ""
    }

    # --- 1. ISP ---
    setup_isp() {
        set_ctx "ISP"
        local st_chrony="no"

        ISP_STRATUM=$(ask "Stratum сервера chrony на ISP" "$ISP_STRATUM")
        ISP_NTP_ALLOW=$(ask "Разрешённые подсети (allow)" "$ISP_NTP_ALLOW")
        hint "Если в задании нужен строго stratum 5 — оставьте внешний pool отключённым ('н')."
        local use_upstream
        use_upstream=$(ask_yn "Подключить внешний upstream NTP? (д/н)" "н")
        local upstream_pool="pool.ntp.org"
        [ "$use_upstream" = "y" ] && upstream_pool=$(ask "Вышестоящий NTP pool/server" "$upstream_pool")

        set_ctx "ISP:CHRONY"
        systemctl stop systemd-timesyncd ntpd ntp 2>/dev/null || true
        systemctl disable systemd-timesyncd ntpd ntp 2>/dev/null || true

        log "Настройка chrony-сервера (stratum $ISP_STRATUM)"
        if apt_install chrony; then
            local conf="/etc/chrony.conf"
            [ -f /etc/chrony/chrony.conf ] && conf="/etc/chrony/chrony.conf"

            {
                if [ "$use_upstream" = "y" ]; then
                    echo "pool ${upstream_pool} iburst"
                else
                    echo "#pool ${upstream_pool} iburst"
                    echo "server 127.0.0.1 iburst prefer"
                fi
                cat <<EOF
driftfile /var/lib/chrony/drift
makestep 1.0 3
rtcsync
hwtimestamp *
allow ${ISP_NTP_ALLOW}
local stratum ${ISP_STRATUM}
EOF
            } > "$conf"
            hist "nano $conf"

            systemctl enable --now chronyd 2>/dev/null || systemctl enable --now chrony 2>/dev/null || true
            systemctl restart chronyd 2>/dev/null || systemctl restart chrony 2>/dev/null || true
            hist "systemctl enable --now chronyd && systemctl restart chronyd"
            sleep 2

            if (systemctl is-active --quiet chronyd 2>/dev/null || systemctl is-active --quiet chrony 2>/dev/null) \
                && chronyc -n tracking >/dev/null 2>&1 \
                && chronyc -n sources >/dev/null 2>&1; then
                chronyc -n sources
                chronyc -n tracking
                hist "chronyc -n sources"
                st_chrony="yes(stratum=${ISP_STRATUM})"
            else
                err "Chrony на ISP не прошёл проверку tracking/sources"
            fi
        else
            err "Не удалось установить пакет chrony"
        fi

        save_profile
        flush_clean_history
        print_summary "ISP" "chrony=${st_chrony}"
    }

    # --- 2. HQ-RTR ---
    setup_hq_rtr() {
        set_ctx "HQ-RTR"
        local st_dnat="no" st_chrony="skip"

        info "Текущие сетевые интерфейсы:"
        ip -br -4 a
        hint "Внешний интерфейс — тот, что смотрит в сторону ISP (обычно ens19)."
        HQ_RTR_EXT_IF=$(ask "Внешний интерфейс HQ-RTR (->ISP)" "$HQ_RTR_EXT_IF")
        HQ_RTR_EXT_IP=$(ask_ip "Внешний IP HQ-RTR (без маски)" "$HQ_RTR_EXT_IP")
        HQ_SRV_IP=$(ask_ip "IP-адрес HQ-SRV" "$HQ_SRV_IP")
        local ext_web_port ext_ssh_port
        ext_web_port=$(ask_port "Внешний порт для веб-приложения HQ-SRV" "8080")
        WEB_PORT=$(ask_port "Внутренний порт веб-сервера на HQ-SRV" "$WEB_PORT")
        ext_ssh_port=$(ask_port "Внешний порт для SSH на HQ-SRV" "$SSH_PORT_HQ_SRV")
        SSH_PORT_HQ_SRV=$(ask_port "Внутренний порт SSH на HQ-SRV" "$SSH_PORT_HQ_SRV")

        if setup_router_dnat_interactive "$HQ_RTR_EXT_IF" "$HQ_RTR_EXT_IP" \
            "tcp:${ext_web_port}:${HQ_SRV_IP}:${WEB_PORT}" \
            "tcp:${ext_ssh_port}:${HQ_SRV_IP}:${SSH_PORT_HQ_SRV}"; then
            st_dnat="yes"
        fi

        if [ "$(ask_yn "Настроить chrony-клиент на HQ-RTR? (д/н)" "н")" = "y" ]; then
            ISP_NTP_IP=$(ask_ip "IP-адрес NTP-сервера ISP" "$ISP_NTP_IP")
            setup_chrony_client "$ISP_NTP_IP" && st_chrony="yes" || st_chrony="no"
        fi

        save_profile
        flush_clean_history
        print_summary "HQ-RTR" "DNAT=${st_dnat}" "chrony=${st_chrony}"
    }

    # --- 3. BR-RTR ---
    setup_br_rtr() {
        set_ctx "BR-RTR"
        local st_chrony="no" st_dnat="no"

        info "Текущие сетевые интерфейсы:"
        ip -br -4 a
        ISP_NTP_IP=$(ask_ip "IP-адрес NTP-сервера ISP" "$ISP_NTP_IP")
        BR_RTR_EXT_IF=$(ask "Внешний интерфейс BR-RTR (->ISP)" "$BR_RTR_EXT_IF")
        BR_RTR_EXT_IP=$(ask_ip "Внешний IP BR-RTR (без маски)" "$BR_RTR_EXT_IP")
        BR_SRV_IP=$(ask_ip "IP-адрес BR-SRV" "$BR_SRV_IP")
        local ext_app_port ext_ssh_port
        ext_app_port=$(ask_port "Внешний порт для Docker-приложения BR-SRV" "$DOCKER_PORT")
        DOCKER_PORT=$(ask_port "Внутренний порт Docker-приложения на BR-SRV" "$DOCKER_PORT")
        ext_ssh_port=$(ask_port "Внешний порт для SSH на BR-SRV" "$SSH_PORT_BR_SRV")
        SSH_PORT_BR_SRV=$(ask_port "Внутренний порт SSH на BR-SRV" "$SSH_PORT_BR_SRV")

        setup_chrony_client "$ISP_NTP_IP" && st_chrony="yes"
        setup_router_dnat_interactive "$BR_RTR_EXT_IF" "$BR_RTR_EXT_IP" \
            "tcp:${ext_app_port}:${BR_SRV_IP}:${DOCKER_PORT}" \
            "tcp:${ext_ssh_port}:${BR_SRV_IP}:${SSH_PORT_BR_SRV}" && st_dnat="yes"

        save_profile
        flush_clean_history
        print_summary "BR-RTR" "chrony=${st_chrony}" "DNAT=${st_dnat}"
    }

    # --- 4. HQ-SRV ---
    setup_hq_srv() {
        set_ctx "HQ-SRV"
        local st_srv="skip" st_raid="skip" st_nfs="skip" st_chrony="skip" st_web="skip"

        DOMAIN=$(ask_domain "Домен организации" "$DOMAIN")
        AD_REALM="${DOMAIN^^}"
        DC_SHORT=$(ask "Короткое имя контроллера домена (DC)" "$DC_SHORT")

        # 4.0 SRV/TXT-записи с поэлементной проверкой дубликатов
        set_ctx "HQ-SRV:DNS"
        local zone_file="/etc/bind/zone/${DOMAIN}"
        if [ ! -f "$zone_file" ] && [ -d /etc/bind/zone ]; then
            zone_file="$(find /etc/bind/zone -maxdepth 1 -type f -name "*${DOMAIN}*" 2>/dev/null | head -n 1 || echo "/etc/bind/zone/${DOMAIN}")"
        fi
        if [ -f "$zone_file" ]; then
            hint "Эти записи нужны, чтобы HQ-CLI смог найти контроллер домена $DC_SHORT.$DOMAIN."
            if [ "$(ask_yn "Проверить/добавить SRV/TXT-записи для ${DC_SHORT}.${DOMAIN} в $zone_file? (д/н)" "д")" = "y" ]; then
                local srv_entries=(
                    "_ldap._tcp.dc._msdcs.${DOMAIN}.|IN SRV 0 100 389 ${DC_SHORT}.${DOMAIN}."
                    "_ldap._tcp.${DOMAIN}.|IN SRV 0 100 389 ${DC_SHORT}.${DOMAIN}."
                    "_kerberos._tcp.${DOMAIN}.|IN SRV 0 100 88 ${DC_SHORT}.${DOMAIN}."
                    "_kerberos._udp.${DOMAIN}.|IN SRV 0 100 88 ${DC_SHORT}.${DOMAIN}."
                    "_kerberos.${DOMAIN}.|IN TXT \"${AD_REALM}\""
                )
                local entry r_key r_val added=0
                for entry in "${srv_entries[@]}"; do
                    IFS='|' read -r r_key r_val <<< "$entry"
                    if grep -qF "$r_key" "$zone_file"; then
                        info "Запись '${r_key}' уже есть в $zone_file, пропускаю"
                    else
                        printf '%-34s %s\n' "$r_key" "$r_val" >> "$zone_file"
                        log "Добавлена запись: ${r_key} ${r_val}"
                        added=$((added + 1))
                    fi
                done

                if [ "$added" -gt 0 ]; then
                    hist "nano $zone_file"
                    if named-checkconf /etc/named.conf 2>/dev/null \
                        && (systemctl restart bind 2>/dev/null || systemctl restart named 2>/dev/null); then
                        hist "systemctl restart bind"
                        st_srv="yes(+${added})"
                    else
                        err "Ошибка проверки или перезапуска BIND после добавления SRV-записей"
                        st_srv="no"
                    fi
                else
                    st_srv="yes(existed)"
                fi
            fi
        fi

        # 4.1 RAID (Задание 2)
        set_ctx "HQ-SRV:RAID"
        if [ "$(ask_yn "Настроить RAID-массив (Задание 2)? (д/н)" "д")" = "y" ]; then
            st_raid="no"
            lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINTS 2>/dev/null || lsblk
            hist "lsblk"

            local free_disks=()
            mapfile -t free_disks < <(detect_free_disks)
            if [ "${#free_disks[@]}" -gt 0 ]; then
                info "Безопасные свободные диски (системный диск исключён):"
                local fd
                for fd in "${free_disks[@]}"; do
                    echo "  - $fd ($(lsblk -dn -o SIZE,MODEL "$fd" 2>/dev/null | xargs))"
                done
            else
                warn "Свободные неразмеченные диски не обнаружены."
            fi

            RAID_LEVEL=$(ask "Уровень RAID (0 / 1 / 5 / 6 / 10)" "$RAID_LEVEL")
            local min_disks=2
            case "$RAID_LEVEL" in
                0|1)  min_disks=2 ;;
                5)    min_disks=3 ;;
                6|10) min_disks=4 ;;
                *)    warn "Нестандартный уровень '$RAID_LEVEL', минимум принят за 2" ;;
            esac

            local def_cnt="${#free_disks[@]}"
            [ "$def_cnt" -lt "$min_disks" ] && def_cnt="$min_disks"
            local disk_count spare_count
            disk_count=$(ask "Количество активных дисков (мин. $min_disks)" "$def_cnt")
            spare_count=$(ask "Количество резервных (spare) дисков" "0")

            local raid_valid=1
            if ! [[ "$disk_count" =~ ^[0-9]+$ ]] || [ "$disk_count" -lt "$min_disks" ]; then
                err "Для RAID $RAID_LEVEL нужно минимум $min_disks активных дисков"
                raid_valid=0
            elif [ "$RAID_LEVEL" = "10" ] && [ $((disk_count % 2)) -ne 0 ]; then
                err "Для RAID 10 нужно чётное количество активных дисков"
                raid_valid=0
            fi

            local raid_disks=()
            if [ "$raid_valid" -eq 1 ]; then
                local total_disks=$((disk_count + spare_count))
                local idx=1 def_d d_in
                while [ "$idx" -le "$total_disks" ]; do
                    def_d="${free_disks[$((idx - 1))]:-}"
                    if [ "$idx" -le "$disk_count" ]; then
                        d_in=$(ask "Активный диск #$idx (пример: /dev/sdb)" "$def_d")
                    else
                        d_in=$(ask "Резервный (spare) диск #$((idx - disk_count))" "$def_d")
                    fi
                    [[ "$d_in" != /dev/* ]] && d_in="/dev/$d_in"
                    if [ ! -b "$d_in" ]; then
                        err "Блочное устройство $d_in не существует"
                        raid_valid=0
                        break
                    fi
                    raid_disks+=("$d_in")
                    idx=$((idx + 1))
                done
            fi

            if [ "$raid_valid" -eq 1 ]; then
                RAID_DEV=$(ask "Имя RAID-устройства" "$RAID_DEV")
                RAID_FS=$(ask "Файловая система (ext4 / xfs / btrfs)" "$RAID_FS")
                RAID_FS="${RAID_FS,,}"
                RAID_MOUNT=$(ask "Точка монтирования RAID" "$RAID_MOUNT")

                local has_existing=0 d_chk
                if [ -b "$RAID_DEV" ] || mountpoint -q "$RAID_MOUNT" 2>/dev/null; then
                    has_existing=1
                fi
                for d_chk in "${raid_disks[@]}"; do
                    if blkid "$d_chk" >/dev/null 2>&1 || mdadm --examine "$d_chk" >/dev/null 2>&1; then
                        has_existing=1
                    fi
                done
                if [ "$has_existing" -eq 1 ]; then
                    warn "На $RAID_DEV или выбранных дисках обнаружены существующие данные/массив!"
                    if [ "$(ask_yn "На RAID/дисках есть данные, пересоздать с потерей данных? (д/н)" "н")" != "y" ]; then
                        info "Создание RAID отменено пользователем"
                        raid_valid=0
                    fi
                fi
            fi

            if [ "$raid_valid" -eq 1 ]; then
                warn "Следующие диски будут ОЧИЩЕНЫ (wipefs + mdadm --zero-superblock):"
                lsblk -d -o NAME,SIZE,MODEL,FSTYPE "${raid_disks[@]}" 2>/dev/null || printf '  %s\n' "${raid_disks[@]}"
                if [ "$(ask_yn "Подтвердить очистку указанных дисков и сборку $RAID_DEV? (д/н)" "н")" != "y" ]; then
                    info "Очистка дисков отменена пользователем"
                    raid_valid=0
                fi
            fi

            if [ "$raid_valid" -eq 1 ]; then
                apt_install mdadm e2fsprogs || warn "Проверьте пакеты mdadm/e2fsprogs"
                case "$RAID_FS" in
                    xfs)   apt_install xfsprogs || warn "Проверьте xfsprogs" ;;
                    btrfs) apt_install btrfs-progs 2>/dev/null || apt_install btrfsprogs 2>/dev/null || warn "Проверьте btrfsprogs" ;;
                esac
                modprobe md_mod raid0 raid1 raid456 raid10 2>/dev/null || true

                umount -f "$RAID_MOUNT" 2>/dev/null || true
                mdadm --stop "$RAID_DEV" 2>/dev/null || true
                mdadm --zero-superblock --force "${raid_disks[@]}" 2>/dev/null || true
                wipefs --all --force "${raid_disks[@]}" 2>/dev/null || true
                hist "mdadm --zero-superblock --force ${raid_disks[*]}"
                hist "wipefs --all --force ${raid_disks[*]}"

                local md_cmd=(mdadm --create "$RAID_DEV" --level="$RAID_LEVEL" --raid-devices="$disk_count")
                [ "$spare_count" -gt 0 ] && md_cmd+=(--spare-devices="$spare_count")
                md_cmd+=("${raid_disks[@]}" --force)

                if printf 'y\n' | "${md_cmd[@]}"; then
                    hist "${md_cmd[*]}"
                    mkdir -p /etc/mdadm
                    {
                        echo "DEVICE partitions"
                        mdadm --detail --scan | awk '/^ARRAY/'
                    } > /etc/mdadm.conf
                    cp -f /etc/mdadm.conf /etc/mdadm/mdadm.conf
                    hist "nano /etc/mdadm.conf"

                    local mkfs_ok=0
                    case "$RAID_FS" in
                        xfs)   mkfs.xfs -f "$RAID_DEV" && mkfs_ok=1 ;;
                        btrfs) mkfs.btrfs -f "$RAID_DEV" && mkfs_ok=1 ;;
                        *)     RAID_FS="ext4"; mkfs.ext4 -F "$RAID_DEV" && mkfs_ok=1 ;;
                    esac
                    hist "mkfs.${RAID_FS} ${RAID_DEV}"

                    if [ "$mkfs_ok" -eq 1 ]; then
                        mkdir -p "$RAID_MOUNT"
                        sed -i "\|[[:space:]]${RAID_MOUNT}[[:space:]]|d" /etc/fstab
                        echo "${RAID_DEV} ${RAID_MOUNT} ${RAID_FS} defaults 0 0" >> /etc/fstab
                        hist "mkdir -p $RAID_MOUNT && nano /etc/fstab"
                        mount -a || true
                        hist "mount -a"

                        local md_state=""
                        md_state="$(mdadm --detail "$RAID_DEV" 2>/dev/null | awk -F':' '/State[[:space:]]*:/{gsub(/^[[:space:]]+/,"",$2); print $2; exit}')"
                        if mountpoint -q "$RAID_MOUNT" && [[ "${md_state,,}" == *clean* || "${md_state,,}" == *active* ]]; then
                            log "RAID $RAID_DEV смонтирован в $RAID_MOUNT (State: $md_state)"
                            df -h "$RAID_MOUNT"
                            st_raid="yes(${RAID_LEVEL}/${RAID_FS})"
                        else
                            err "Пост-проверка RAID провалена: mountpoint=$(mountpoint -q "$RAID_MOUNT" && echo ok || echo fail), state='${md_state:-unknown}'"
                        fi
                    else
                        err "Ошибка форматирования $RAID_DEV в $RAID_FS"
                    fi
                else
                    err "Ошибка mdadm --create $RAID_DEV"
                fi
            fi
        fi

        # 4.2 NFS-сервер (Задание 3)
        set_ctx "HQ-SRV:NFS"
        if [ "$(ask_yn "Настроить NFS-сервер (Задание 3)? (д/н)" "д")" = "y" ]; then
            st_nfs="no"
            NFS_EXPORT_DIR=$(ask "Каталог экспорта NFS" "${RAID_MOUNT}/nfs")
            HQ_CLI_NET=$(ask_cidr "Разрешённая подсеть клиента HQ-CLI (CIDR)" "$HQ_CLI_NET")
            NFS_EXPORT_OPTS=$(ask "Опции экспорта NFS" "$NFS_EXPORT_OPTS")

            log "Настройка NFS: $NFS_EXPORT_DIR -> $HQ_CLI_NET"
            if apt_install nfs-server nfs-utils rpcbind; then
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
                    err "Экспорт $NFS_EXPORT_DIR отсутствует в выводе exportfs -s"
                fi
            else
                err "Не удалось установить пакеты NFS-сервера"
            fi
        fi

        # 4.3 Chrony-клиент (Задание 4)
        set_ctx "HQ-SRV"
        if [ "$(ask_yn "Настроить chrony-клиент на HQ-SRV (Задание 4)? (д/н)" "д")" = "y" ]; then
            ISP_NTP_IP=$(ask_ip "IP-адрес NTP-сервера ISP" "$ISP_NTP_IP")
            setup_chrony_client "$ISP_NTP_IP" && st_chrony="yes" || st_chrony="no"
        fi

        # 4.4 Веб-приложение (Задание 7 — адаптированный импорт SQL-дампа под любое имя БД)
        set_ctx "HQ-SRV:WEB"
        if [ "$(ask_yn "Развернуть веб-приложение из Additional.iso (Задание 7)? (д/н)" "д")" = "y" ]; then
            st_web="no"
            if preflight_iso_check web; then
                local found_index found_dump web_src
                found_index="$(find "$ISO_MOUNT" -maxdepth 4 -type f -name 'index.php' 2>/dev/null | head -n 1)"
                found_dump="$(find "$ISO_MOUNT" -maxdepth 4 -type f -name '*.sql' 2>/dev/null | head -n 1)"
                web_src="$(dirname "$found_index")"

                WEB_DB_NAME=$(ask "Имя базы данных (можно указать любое)" "$WEB_DB_NAME")
                WEB_DB_USER=$(ask "Имя пользователя БД" "$WEB_DB_USER")
                WEB_DB_PASS=$(ask_secret "Пароль пользователя БД ($WEB_DB_USER)" "$WEB_DB_PASS")
                WEB_DB_HOST=$(ask "Хост БД для PHP" "$WEB_DB_HOST")
                WEB_ROOT=$(ask "Корневой каталог сайта" "$WEB_ROOT")
                WEB_PORT=$(ask_port "Порт веб-сервера" "$WEB_PORT")

                local web_step_ok=1
                if ! apt_install apache2 mariadb-server; then
                    err "Не удалось установить apache2 / mariadb-server"
                    web_step_ok=0
                fi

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
                    if [ "$php_ok" -eq 0 ]; then
                        err "Не удалось установить ни один стек apache2-mod_php8.*"
                        web_step_ok=0
                    fi
                fi

                if [ "$web_step_ok" -eq 1 ]; then
                    if ! systemctl enable --now mariadb; then
                        err "Служба mariadb не запустилась"
                        web_step_ok=0
                    else
                        hist "systemctl enable --now mariadb"
                    fi
                fi

                if [ "$web_step_ok" -eq 1 ]; then
                    local sql_pass="${WEB_DB_PASS//\'/\'\'}"
                    local sql_err=""
                    sql_err="$(mariadb -u root <<SQL 2>&1
CREATE DATABASE IF NOT EXISTS \`${WEB_DB_NAME}\`;
CREATE USER IF NOT EXISTS '${WEB_DB_USER}'@'${WEB_DB_HOST}' IDENTIFIED BY '${sql_pass}';
ALTER USER '${WEB_DB_USER}'@'${WEB_DB_HOST}' IDENTIFIED BY '${sql_pass}';
GRANT ALL PRIVILEGES ON \`${WEB_DB_NAME}\`.* TO '${WEB_DB_USER}'@'${WEB_DB_HOST}';
FLUSH PRIVILEGES;
SQL
)"
                    if [ -n "$sql_err" ]; then
                        warn "Вывод MariaDB при создании БД/юзера: $sql_err"
                    fi
                    hist "mariadb -u root -e \"CREATE DATABASE IF NOT EXISTS ${WEB_DB_NAME}; CREATE USER IF NOT EXISTS '${WEB_DB_USER}'@'${WEB_DB_HOST}' IDENTIFIED BY '...'; GRANT ALL PRIVILEGES ON ${WEB_DB_NAME}.* TO '${WEB_DB_USER}'@'${WEB_DB_HOST}';\""

                    # Адаптируем SQL-дамп под любое выбранное имя БД: убираем BOM, \r и захардкоженные CREATE DATABASE / USE
                    local clean_dump
                    clean_dump="$(mktemp /tmp/mod2_dump_XXXXXX.sql)"
                    sed -E \
                        -e '1s/^\xEF\xBB\xBF//' \
                        -e 's/\r$//' \
                        -e '/^[[:space:]]*CREATE[[:space:]]+DATABASE[[:space:]]+/Id' \
                        -e '/^[[:space:]]*USE[[:space:]]+`?[a-zA-Z0-9_-]+`?[[:space:]]*;/Id' \
                        "$found_dump" > "$clean_dump"

                    local imp_err=""
                    if ! imp_err="$(mariadb -u root "$WEB_DB_NAME" < "$clean_dump" 2>&1)"; then
                        err "Ошибка импорта дампа в '${WEB_DB_NAME}': ${imp_err}"
                    fi
                    rm -f "$clean_dump"
                    hist "mariadb -u root $WEB_DB_NAME < $found_dump"

                    local tbl_cnt="0"
                    tbl_cnt="$(mariadb -u root -Nse "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='${WEB_DB_NAME}';" 2>/dev/null || echo 0)"
                    if ! [[ "$tbl_cnt" =~ ^[0-9]+$ ]] || [ "$tbl_cnt" -le 0 ]; then
                        err "SQL-дамп не импортирован: в БД '${WEB_DB_NAME}' найдено таблиц: ${tbl_cnt}"
                        warn "Проверьте содержимое $found_dump (возможно, нестандартный SQL-синтаксис)."
                        web_step_ok=0
                    else
                        log "SQL-дамп успешно импортирован в '${WEB_DB_NAME}' (таблиц: ${tbl_cnt})"
                    fi
                fi

                if [ "$web_step_ok" -eq 1 ]; then
                    mkdir -p "$WEB_ROOT"
                    rm -f "${WEB_ROOT}/index.html"
                    find "$web_src" -maxdepth 1 -type f ! -name '*.sql' -exec cp -f {} "$WEB_ROOT/" \;
                    chmod 644 "${WEB_ROOT}/"* 2>/dev/null || true
                    hist "cp ${web_src}/index.php ${WEB_ROOT}/ && rm -f ${WEB_ROOT}/index.html"

                    if [ ! -f "${WEB_ROOT}/index.php" ]; then
                        err "Файл ${WEB_ROOT}/index.php отсутствует после копирования"
                        web_step_ok=0
                    else
                        cp -f "${WEB_ROOT}/index.php" "${WEB_ROOT}/index.php.bak"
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
                            err "Не удалось обновить учётные данные БД в ${WEB_ROOT}/index.php (changed=${changed_cnt:-0}). Проверьте имена переменных вручную."
                            web_step_ok=0
                        else
                            info "Обновлено параметров в ${WEB_ROOT}/index.php: ${changed_cnt}"
                        fi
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
                        err "Веб-проверка провалена: ${WEB_ROOT}/index.php или http://127.0.0.1:${WEB_PORT}/ не отвечает"
                    fi
                fi
            else
                err "Preflight ISO для web не пройден"
            fi
        fi

        save_profile
        flush_clean_history
        print_summary "HQ-SRV" "SRV=${st_srv}" "RAID=${st_raid}" "NFS=${st_nfs}" "chrony=${st_chrony}" "web=${st_web}"
    }

    # --- 5. BR-SRV ---
    setup_br_srv() {
        set_ctx "BR-SRV"
        local st_samba="skip" st_chrony="skip" st_docker="skip" st_ansible="skip"

        DOMAIN=$(ask_domain "Домен Active Directory" "$DOMAIN")
        AD_REALM="${DOMAIN^^}"
        AD_DOMAIN=$(ask "NetBIOS имя домена (Workgroup)" "$AD_DOMAIN")
        DC_SHORT="$(hostname -s 2>/dev/null || echo "$DC_SHORT")"
        HQ_SRV_IP=$(ask_ip "IP-адрес HQ-SRV (DNS-форвардер)" "$HQ_SRV_IP")

        # 5.1 Samba DC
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
                        systemctl stop samba smb nmb winbind 2>/dev/null || true
                        rm -f /etc/samba/smb.conf
                        rm -rf /var/lib/samba /var/cache/samba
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
                            cp -f /var/lib/samba/private/krb5.conf /etc/krb5.conf
                            printf 'search %s\nnameserver 127.0.0.1\n' "$DOMAIN" > /etc/resolv.conf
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
                    info "Provision Samba DC пропущен пользователем"
                    samba_ready=0
                fi
            else
                info "Контроллер домена уже развёрнут — провижининг пропущен"
                systemctl enable --now samba 2>/dev/null || true
            fi

            if [ "$samba_ready" -eq 1 ] && command -v samba-tool >/dev/null 2>&1 && [ -f /var/lib/samba/private/sam.ldb ]; then
                PWD_MIN_LEN=$(ask "Минимальная длина пароля" "$PWD_MIN_LEN")
                PWD_LOCKOUT_THRESHOLD=$(ask "Блокировка после N неудачных попыток" "$PWD_LOCKOUT_THRESHOLD")
                PWD_LOCKOUT_DURATION=$(ask "Длительность блокировки (мин)" "$PWD_LOCKOUT_DURATION")
                PWD_LOCKOUT_RESET=$(ask "Сброс счётчика попыток (мин)" "$PWD_LOCKOUT_RESET")
                HQ_GROUP=$(ask "Имя доменной группы" "$HQ_GROUP")
                HQ_USER_PREFIX=$(ask "Префикс имён пользователей" "$HQ_USER_PREFIX")
                HQ_USER_START=$(ask "Начальный номер пользователя" "$HQ_USER_START")
                HQ_USER_COUNT=$(ask "Количество пользователей" "$HQ_USER_COUNT")
                HQ_USER_PASS=$(ask_secret "Пароль для создаваемых пользователей" "$HQ_USER_PASS")

                samba-tool domain passwordsettings set \
                    --min-pwd-length="$PWD_MIN_LEN" \
                    --account-lockout-threshold="$PWD_LOCKOUT_THRESHOLD" \
                    --account-lockout-duration="$PWD_LOCKOUT_DURATION" \
                    --reset-account-lockout-after="$PWD_LOCKOUT_RESET" || err "Не удалось применить политику паролей"
                hist "samba-tool domain passwordsettings set --min-pwd-length=$PWD_MIN_LEN --account-lockout-threshold=$PWD_LOCKOUT_THRESHOLD --account-lockout-duration=$PWD_LOCKOUT_DURATION --reset-account-lockout-after=$PWD_LOCKOUT_RESET"

                samba-tool group list 2>/dev/null | grep -qx "$HQ_GROUP" || samba-tool group add "$HQ_GROUP"
                hist "samba-tool group add $HQ_GROUP"

                local idx="$HQ_USER_START" end_idx=$((HQ_USER_START + HQ_USER_COUNT - 1)) uname
                while [ "$idx" -le "$end_idx" ]; do
                    uname="${HQ_USER_PREFIX}${idx}"
                    if ! samba-tool user show "$uname" >/dev/null 2>&1; then
                        samba-tool user create "$uname" "$HQ_USER_PASS" || err "Не удалось создать пользователя $uname (возможно, пароль слишком простой)"
                        hist "samba-tool user create $uname"
                    fi
                    samba-tool group addmembers "$HQ_GROUP" "$uname" >/dev/null 2>&1 || true
                    hist "samba-tool group addmembers $HQ_GROUP $uname"
                    idx=$((idx + 1))
                done

                local members missing_users=()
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
                    err "В группе '$HQ_GROUP' отсутствуют пользователи: ${missing_users[*]}"
                fi
            fi
        fi

        # 5.2 Chrony
        set_ctx "BR-SRV"
        if [ "$(ask_yn "Настроить chrony-клиент на BR-SRV (Задание 4)? (д/н)" "д")" = "y" ]; then
            ISP_NTP_IP=$(ask_ip "IP-адрес NTP-сервера ISP" "$ISP_NTP_IP")
            setup_chrony_client "$ISP_NTP_IP" && st_chrony="yes" || st_chrony="no"
        fi

        # 5.3 Docker
        set_ctx "BR-SRV:DOCKER"
        if [ "$(ask_yn "Развернуть Docker-приложение из Additional.iso (Задание 6)? (д/н)" "д")" = "y" ]; then
            st_docker="no"
            if preflight_iso_check docker; then
                DOCKER_PROJECT=$(ask "Имя проекта Docker Compose" "$DOCKER_PROJECT")
                DOCKER_DIR=$(ask "Рабочий каталог Docker" "/root/${DOCKER_PROJECT}")
                DOCKER_PORT=$(ask_port "Ожидаемый внешний порт приложения" "$DOCKER_PORT")

                local d_ok=1
                if ! apt_install docker-engine docker-compose-v2; then
                    err "Не удалось установить docker-engine / docker-compose-v2"
                    d_ok=0
                fi

                if [ "$d_ok" -eq 1 ]; then
                    systemctl enable --now docker || { err "Служба docker не запустилась"; d_ok=0; }
                    hist "systemctl enable --now docker"
                fi

                if [ "$d_ok" -eq 1 ]; then
                    mkdir -p "$DOCKER_DIR"
                    local found_compose found_tars=() tar_f
                    found_compose="$(find "$ISO_MOUNT" -maxdepth 4 -type f \( -name 'compose.yaml' -o -name 'compose.yml' -o -name 'docker-compose.yml' -o -name 'docker-compose.yaml' \) 2>/dev/null | head -n 1)"
                    [ -d "${ISO_MOUNT}/docker" ] && cp -a "${ISO_MOUNT}/docker/." "$DOCKER_DIR/"
                    cp -f "$found_compose" "${DOCKER_DIR}/compose.yaml"
                    hist "mkdir -p $DOCKER_DIR && cp -a ${ISO_MOUNT}/docker/. ${DOCKER_DIR}/ && cp $found_compose ${DOCKER_DIR}/compose.yaml"

                    mapfile -t found_tars < <(find "$ISO_MOUNT" -maxdepth 4 -type f -name '*.tar' 2>/dev/null)
                    for tar_f in "${found_tars[@]}"; do
                        info "Загрузка образа: $(basename "$tar_f")"
                        docker load -i "$tar_f" || { err "Ошибка docker load -i $tar_f"; d_ok=0; break; }
                        hist "docker load -i $(basename "$tar_f")"
                    done
                fi

                if [ "$d_ok" -eq 1 ]; then
                    local req_images=() img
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
                            err "Образ '$img' из compose.yaml отсутствует после docker load!"
                            d_ok=0
                        else
                            info "Образ подтверждён: $img"
                        fi
                    done
                fi

                if [ "$d_ok" -eq 1 ]; then
                    if ! grep -Eq "[\"']?${DOCKER_PORT}:[0-9]+[\"']?" "${DOCKER_DIR}/compose.yaml"; then
                        warn "В compose.yaml не найден порт ${DOCKER_PORT}:"
                        grep -n -A 2 'ports:' "${DOCKER_DIR}/compose.yaml" || true
                        if [ "$(ask_yn "Заменить первый внешний порт в compose.yaml на ${DOCKER_PORT}? (д/н)" "н")" = "y" ]; then
                            sed -i -E "0,/([\"']?)[0-9]+:([0-9]+)([\"']?)/s//\1${DOCKER_PORT}:\2\3/" "${DOCKER_DIR}/compose.yaml"
                            hist "nano ${DOCKER_DIR}/compose.yaml"
                        fi
                    fi

                    if (cd "$DOCKER_DIR" && docker compose -f compose.yaml -p "$DOCKER_PROJECT" up -d); then
                        hist "cd $DOCKER_DIR && docker compose -p $DOCKER_PROJECT up -d"
                        local wait_s=0 curl_ok=0 ps_ok=0
                        while [ "$wait_s" -lt 15 ]; do
                            local exp_svcs run_svcs
                            exp_svcs="$(cd "$DOCKER_DIR" && docker compose -f compose.yaml -p "$DOCKER_PROJECT" config --services 2>/dev/null | sort)"
                            run_svcs="$(cd "$DOCKER_DIR" && docker compose -f compose.yaml -p "$DOCKER_PROJECT" ps --status running --services 2>/dev/null | sort)"
                            [ -n "$exp_svcs" ] && [ "$exp_svcs" = "$run_svcs" ] && ps_ok=1 || ps_ok=0
                            curl -fsS -m 3 "http://127.0.0.1:${DOCKER_PORT}" >/dev/null 2>&1 && curl_ok=1 || curl_ok=0
                            [ "$ps_ok" -eq 1 ] && [ "$curl_ok" -eq 1 ] && break
                            sleep 2
                            wait_s=$((wait_s + 2))
                        done

                        (cd "$DOCKER_DIR" && docker compose -f compose.yaml -p "$DOCKER_PROJECT" ps)
                        if [ "$ps_ok" -eq 1 ] && [ "$curl_ok" -eq 1 ]; then
                            log "Все контейнеры Up и порт ${DOCKER_PORT} отвечает"
                            st_docker="yes"
                        else
                            err "Пост-проверка Docker провалена: containers_up=${ps_ok}, curl_port_${DOCKER_PORT}=${curl_ok}"
                        fi
                    else
                        err "Ошибка docker compose -p $DOCKER_PROJECT up -d"
                    fi
                fi
            else
                err "Preflight ISO для docker не пройден"
            fi
        fi

        # 5.4 Ansible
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
            SSH_PORT_HQ_CLI="$(probe_ssh_port "$HQ_CLI_IP" "$SSH_PORT_HQ_CLI")"
            USER_HQ_CLI=$(ask "SSH-пользователь HQ-CLI" "$USER_HQ_CLI")
            SSH_PORT_HQ_CLI=$(ask_port "SSH-порт HQ-CLI" "$SSH_PORT_HQ_CLI")

            HQ_RTR_EXT_IP=$(ask_ip "IP-адрес HQ-RTR" "$HQ_RTR_EXT_IP")
            SSH_PORT_HQ_RTR="$(probe_ssh_port "$HQ_RTR_EXT_IP" "$SSH_PORT_HQ_RTR")"
            USER_HQ_RTR=$(ask "SSH-пользователь HQ-RTR" "$USER_HQ_RTR")
            SSH_PORT_HQ_RTR=$(ask_port "SSH-порт HQ-RTR" "$SSH_PORT_HQ_RTR")

            BR_RTR_EXT_IP=$(ask_ip "IP-адрес BR-RTR" "$BR_RTR_EXT_IP")
            SSH_PORT_BR_RTR="$(probe_ssh_port "$BR_RTR_EXT_IP" "$SSH_PORT_BR_RTR")"
            USER_BR_RTR=$(ask "SSH-пользователь BR-RTR" "$USER_BR_RTR")
            SSH_PORT_BR_RTR=$(ask_port "SSH-порт BR-RTR" "$SSH_PORT_BR_RTR")

            local inv_hosts=(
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
                        if ! sshpass -p "$ANSIBLE_SSH_PASS" ssh-copy-id -o StrictHostKeyChecking=no -o ConnectTimeout=5 -i "${ANSIBLE_KEY}.pub" -p "$p" "${u}@${i}" 2>/dev/null; then
                            warn "Общий пароль не подошёл для ${a} — введите пароль для ${u}@${i} вручную"
                            ssh-copy-id -o StrictHostKeyChecking=no -o ConnectTimeout=5 -i "${ANSIBLE_KEY}.pub" -p "$p" "${u}@${i}" || \
                                err "Не удалось доставить ключ на ${a} (${u}@${i}:${p})"
                        fi
                        hist "ssh-copy-id -i ${ANSIBLE_KEY}.pub -p $p ${u}@${i}"
                    done
                fi

                local ping_out="" failed_hosts=()
                ping_out="$(cd "$ANSIBLE_DIR" && ansible -o all -m ping 2>&1 || true)"
                hist "cd $ANSIBLE_DIR && ansible all -m ping"
                printf '%s\n' "$ping_out"

                local line g a i u p
                for line in "${inv_hosts[@]}"; do
                    IFS='|' read -r g a i u p <<< "$line"
                    if ! grep -Eq "^${a}[[:space:]]*\|[[:space:]]*SUCCESS.*pong" <<< "$ping_out"; then
                        failed_hosts+=("${a}(${i}:${p})")
                    fi
                done

                if [ "${#failed_hosts[@]}" -eq 0 ]; then
                    log "Все хосты Ansible ответили pong"
                    st_ansible="yes"
                else
                    err "Не ответили pong в Ansible: ${failed_hosts[*]}"
                fi
            else
                err "Не удалось установить ansible / sshpass"
            fi
        fi

        save_profile
        flush_clean_history
        print_summary "BR-SRV" "Samba=${st_samba}" "chrony=${st_chrony}" "docker=${st_docker}" "ansible=${st_ansible}"
    }

    # --- 6. Настройка sudoers для доменной группы на HQ-CLI ---
    setup_hq_cli_sudo() {
        local standalone="${1:-1}"
        set_ctx "HQ-CLI:SUDO"
        local st_sudo="no"

        HQ_GROUP=$(ask "Доменная группа для ограниченных прав sudo" "$HQ_GROUP")
        local sample_user
        sample_user=$(ask "Пример пользователя из группы $HQ_GROUP (для определения GID)" "${HQ_USER_PREFIX}${HQ_USER_START}")
        SUDO_CMDS=$(ask "Разрешённые команды через запятую" "$SUDO_CMDS")
        SUDO_NOPASSWD=$(ask_yn "Разрешить запуск без пароля (NOPASSWD)? (д/н)" "$SUDO_NOPASSWD")

        control sudo public 2>/dev/null || true
        hist "control sudo public"

        local hq_gid=""
        hq_gid="$(getent group "$HQ_GROUP" 2>/dev/null | cut -d: -f3 || true)"

        if [ -z "$hq_gid" ] && id "$sample_user" >/dev/null 2>&1; then
            hist "id $sample_user"
            local primary_gid all_gids g
            primary_gid="$(id -g "$sample_user" 2>/dev/null || true)"
            all_gids="$(id -G "$sample_user" 2>/dev/null || true)"
            for g in $all_gids; do
                if [ "$g" != "$primary_gid" ]; then
                    hq_gid="$g"
                    break
                fi
            done
        fi

        if [ -z "$hq_gid" ]; then
            warn "GID группы $HQ_GROUP не найден (после ввода в домен обычно нужна перезагрузка HQ-CLI)."
            local manual_gid
            manual_gid=$(ask "Ввести GID вручную или оставить пустым для выхода" "")
            if [ -z "$manual_gid" ]; then
                [ "$standalone" -eq 1 ] && print_summary "HQ-CLI-SUDO" "sudo=no"
                return 1
            fi
            hq_gid="$manual_gid"
        fi

        local resolved_cmds=() raw_cmd clean_cmd full_path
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
            [ "$standalone" -eq 1 ] && flush_clean_history
            [ "$standalone" -eq 1 ] && print_summary "HQ-CLI-SUDO" "sudo=${st_sudo}"
            return 0
        else
            err "Ошибка синтаксиса в $sudo_file — файл удалён"
            rm -f "$sudo_file"
            [ "$standalone" -eq 1 ] && print_summary "HQ-CLI-SUDO" "sudo=no"
            return 1
        fi
    }

    # --- 7. HQ-CLI (с preflight DNS/SRV и надёжным вводом в домен) ---
    setup_hq_cli() {
        set_ctx "HQ-CLI"
        local st_chrony="skip" st_nfs="skip" st_browser="skip" st_ad="skip" st_sudo="skip"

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

        # 7.2 NFS-клиент
        set_ctx "HQ-CLI:NFS"
        if [ "$(ask_yn "Настроить автомонтирование NFS на HQ-CLI (Задание 3)? (д/н)" "д")" = "y" ]; then
            st_nfs="no"
            NFS_EXPORT_DIR=$(ask "Удалённая папка NFS на HQ-SRV" "$NFS_EXPORT_DIR")
            CLI_NFS_MOUNT=$(ask "Локальная точка монтирования NFS" "$CLI_NFS_MOUNT")

            if apt_install nfs-utils nfs-clients; then
                mkdir -p "$CLI_NFS_MOUNT"
                chmod 777 "$CLI_NFS_MOUNT"
                sed -i "\|[[:space:]]${CLI_NFS_MOUNT}[[:space:]]|d" /etc/fstab
                echo "${HQ_SRV_IP}:${NFS_EXPORT_DIR} ${CLI_NFS_MOUNT} nfs defaults,_netdev 0 0" >> /etc/fstab
                hist "mkdir -p $CLI_NFS_MOUNT && nano /etc/fstab"
                mount -a || true
                hist "mount -a"

                if mountpoint -q "$CLI_NFS_MOUNT"; then
                    log "NFS смонтирован в $CLI_NFS_MOUNT"
                    df -h "$CLI_NFS_MOUNT"
                    st_nfs="yes"
                else
                    err "Точка $CLI_NFS_MOUNT не смонтирована после mount -a"
                    hint "Убедитесь, что на HQ-SRV выполнен экспорт $NFS_EXPORT_DIR для подсети HQ-CLI."
                fi
            else
                err "Не удалось установить nfs-utils / nfs-clients"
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

        # 7.4 Ввод в домен AD (preflight DNS/SRV + время + диагностика + фолбэк)
        set_ctx "HQ-CLI:AD"
        if [ "$(ask_yn "Ввести HQ-CLI в домен $DOMAIN (Задание 1)? (д/н)" "д")" = "y" ]; then
            st_ad="no"
            local cli_name
            cli_name="$(hostname -s 2>/dev/null || echo "hq-cli")"
            cli_name=$(ask "Короткое имя компьютера в домене" "$cli_name")
            AD_ADMIN_USER=$(ask "Учётная запись администратора домена" "$AD_ADMIN_USER")
            AD_ADMIN_PASS=$(ask_secret "Пароль $AD_ADMIN_USER" "$AD_ADMIN_PASS")

            # Шаг A: Синхронизация времени (Kerberos критичен к разнице > 5 мин)
            chronyc makestep >/dev/null 2>&1 || true

            # Шаг B: Preflight DNS и SRV-записей домена
            local srv_ok=0
            if command -v host >/dev/null 2>&1; then
                host -t SRV "_ldap._tcp.${DOMAIN}" >/dev/null 2>&1 && host -t SRV "_kerberos._tcp.${DOMAIN}" >/dev/null 2>&1 && srv_ok=1
            elif command -v dig >/dev/null 2>&1; then
                [ -n "$(dig +short SRV "_ldap._tcp.${DOMAIN}" 2>/dev/null)" ] && srv_ok=1
            else
                getent ahostsv4 "${DC_SHORT}.${DOMAIN}" >/dev/null 2>&1 && srv_ok=1
            fi

            if [ "$srv_ok" -eq 0 ]; then
                warn "SRV-записи домена ${DOMAIN} не резолвятся через текущий /etc/resolv.conf:"
                cat /etc/resolv.conf 2>/dev/null || true
                hint "Если на HQ-SRV не прописаны SRV-записи, можно временно указать DNS = BR-SRV ($BR_SRV_IP)."
                if [ "$(ask_yn "Прописать в /etc/resolv.conf: nameserver $BR_SRV_IP и $HQ_SRV_IP? (д/н)" "д")" = "y" ]; then
                    chattr -i /etc/resolv.conf 2>/dev/null || true
                    cat > /etc/resolv.conf <<EOF
search ${DOMAIN}
nameserver ${BR_SRV_IP}
nameserver ${HQ_SRV_IP}
EOF
                    hist "nano /etc/resolv.conf"
                fi
            fi

            # Гарантируем запись DC в /etc/hosts и корректный FQDN хоста
            if ! grep -q "${DC_SHORT}.${DOMAIN}" /etc/hosts 2>/dev/null; then
                echo "${BR_SRV_IP} ${DC_SHORT}.${DOMAIN} ${DC_SHORT}" >> /etc/hosts
                hist "nano /etc/hosts"
            fi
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
                        log "Успешный ввод в домен $DOMAIN: $test_out"
                        st_ad="yes"
                    else
                        warn "system-auth не подтвердил net ads testjoin. Вывод: ${test_out:-$join_out}"
                        info "Пробую резервный метод (smb.conf + net ads join)..."
                        mkdir -p /etc/samba
                        cat > /etc/samba/smb.conf <<EOF
[global]
   workgroup = ${AD_DOMAIN}
   realm = ${AD_REALM}
   security = ads
   kerberos method = secrets and keytab
EOF
                        hist "nano /etc/samba/smb.conf"
                        local fallback_out=""
                        fallback_out="$(net ads join -U "${AD_ADMIN_USER}%${AD_ADMIN_PASS}" -S "${DC_SHORT}.${DOMAIN}" 2>&1 || true)"
                        systemctl enable --now sssd >/dev/null 2>&1 || true
                        systemctl restart sssd >/dev/null 2>&1 || true
                        test_out="$(net ads testjoin 2>&1 || true)"

                        if grep -qi "Join is OK" <<< "$test_out"; then
                            log "Ввод в домен подтверждён (резервный метод): $test_out"
                            st_ad="yes"
                        else
                            err "Ввод в домен $DOMAIN не подтверждён (net ads testjoin)!"
                            err "Детали system-auth: $(tail -n 3 <<< "$join_out")"
                            err "Детали net ads join: $(tail -n 3 <<< "$fallback_out")"
                            err "Детали testjoin: $test_out"
                            hint "Проверьте: (1) запущена ли samba на BR-SRV, (2) правильный ли пароль $AD_ADMIN_USER, (3) разницу времени (date на BR-SRV и HQ-CLI), (4) ping $BR_SRV_IP."
                        fi
                    fi
                fi
            else
                err "Не удалось установить task-auth-ad-sssd"
            fi

            save_profile

            if [ "$st_ad" = "yes" ]; then
                if setup_hq_cli_sudo 0; then
                    st_sudo="yes"
                else
                    st_sudo="pending_reboot"
                    if [ "$(ask_yn "Перезагрузить HQ-CLI сейчас (после ребута выберите пункт HQ-CLI-SUDO)? (д/н)" "д")" = "y" ]; then
                        flush_clean_history
                        print_summary "HQ-CLI" "chrony=${st_chrony}" "NFS=${st_nfs}" "browser=${st_browser}" "AD=${st_ad}" "sudo=${st_sudo}"
                        sync
                        sleep 2
                        reboot
                    fi
                fi
            fi
        fi

        save_profile
        flush_clean_history
        print_summary "HQ-CLI" "chrony=${st_chrony}" "NFS=${st_nfs}" "browser=${st_browser}" "AD=${st_ad}" "sudo=${st_sudo}"
    }

    # --- Сервисные пункты меню ---
    show_parameters() {
        set_ctx "PARAMS"
        printf '\n\033[1;36m=== Текущие параметры ===\033[0m\n'
        echo "  Домен / AD:  DOMAIN=$DOMAIN | REALM=$AD_REALM | WORKGROUP=$AD_DOMAIN | DC=$DC_SHORT"
        echo "  Юзеры AD:    GROUP=$HQ_GROUP | PREFIX=$HQ_USER_PREFIX | RANGE=${HQ_USER_START}..$((HQ_USER_START+HQ_USER_COUNT-1))"
        echo "  Политика AD: MIN_LEN=$PWD_MIN_LEN | LOCKOUT=$PWD_LOCKOUT_THRESHOLD ($PWD_LOCKOUT_DURATION/$PWD_LOCKOUT_RESET мин)"
        echo "  Sudo HQ-CLI: CMDS=$SUDO_CMDS | NOPASSWD=$SUDO_NOPASSWD"
        echo "  Сеть / NTP:  ISP_NTP=$ISP_NTP_IP (stratum=$ISP_STRATUM, allow=$ISP_NTP_ALLOW)"
        echo "  Роутеры:     HQ-RTR=$HQ_RTR_EXT_IF/$HQ_RTR_EXT_IP (ssh:$SSH_PORT_HQ_RTR) | BR-RTR=$BR_RTR_EXT_IF/$BR_RTR_EXT_IP (ssh:$SSH_PORT_BR_RTR)"
        echo "  Серверы/CLI: HQ-SRV=$HQ_SRV_IP (ssh:$SSH_PORT_HQ_SRV) | BR-SRV=$BR_SRV_IP (ssh:$SSH_PORT_BR_SRV) | HQ-CLI=$HQ_CLI_IP ($HQ_CLI_NET, ssh:$SSH_PORT_HQ_CLI)"
        echo "  RAID / NFS:  $RAID_DEV (lvl=$RAID_LEVEL, fs=$RAID_FS) -> $RAID_MOUNT | NFS=$NFS_EXPORT_DIR -> $CLI_NFS_MOUNT"
        echo "  Web / DB:    DB=$WEB_DB_NAME | USER=$WEB_DB_USER | HOST=$WEB_DB_HOST | ROOT=$WEB_ROOT | PORT=$WEB_PORT"
        echo "  Docker:      PROJECT=$DOCKER_PROJECT | DIR=$DOCKER_DIR | PORT=$DOCKER_PORT"
        echo "  ISO/Browser: ISO_DEV=$ISO_DEV | ISO_MOUNT=$ISO_MOUNT | BROWSER=$BROWSER_PKG"
        if [ "${#LAST_STATUS[@]}" -gt 0 ]; then
            echo "  --- Статусы выполненных шагов в этой сессии ---"
            local k
            for k in "${!LAST_STATUS[@]}"; do
                echo "  [$k]: ${LAST_STATUS[$k]}"
            done
        fi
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
        RAID_LEVEL=$(ask "Уровень RAID" "$RAID_LEVEL")
        RAID_FS=$(ask "ФС RAID" "$RAID_FS")
        WEB_DB_NAME=$(ask "Имя БД сайта" "$WEB_DB_NAME")
        WEB_DB_USER=$(ask "Пользователь БД сайта" "$WEB_DB_USER")
        WEB_DB_PASS=$(ask_secret "Пароль БД сайта" "$WEB_DB_PASS")
        DOCKER_PORT=$(ask_port "Порт Docker-приложения" "$DOCKER_PORT")
        ISO_DEV=$(ask "Устройство/путь Additional.iso" "$ISO_DEV")
        save_profile
        log "Параметры обновлены и сохранены в $ENV_FILE"
    }

    # --- Пункт 10: комплексная проверка параметров, сети и реального состояния сервисов ---
    check_parameters() {
        set_ctx "CHECK"
        local issues=0

        _chk_ok()   { printf '  \033[1;32m[ OK ]\033[0m %s\n' "$*"; }
        _chk_fail() { printf '  \033[1;31m[FAIL]\033[0m %s\n' "$*"; issues=$((issues + 1)); }
        _chk_info() { printf '  \033[1;33m[INFO]\033[0m %s\n' "$*"; }

        printf '\n\033[1;36m=== 1. Проверка синтаксиса параметров ===\033[0m\n'
        validate_domain "$DOMAIN"        && _chk_ok "DOMAIN=$DOMAIN" || _chk_fail "Неверный DOMAIN: $DOMAIN"
        validate_ip "$ISP_NTP_IP"        && _chk_ok "ISP_NTP_IP=$ISP_NTP_IP" || _chk_fail "Неверный ISP_NTP_IP: $ISP_NTP_IP"
        validate_ip "$HQ_RTR_EXT_IP"     && _chk_ok "HQ_RTR_EXT_IP=$HQ_RTR_EXT_IP" || _chk_fail "Неверный HQ_RTR_EXT_IP: $HQ_RTR_EXT_IP"
        validate_ip "$BR_RTR_EXT_IP"     && _chk_ok "BR_RTR_EXT_IP=$BR_RTR_EXT_IP" || _chk_fail "Неверный BR_RTR_EXT_IP: $BR_RTR_EXT_IP"
        validate_ip "$HQ_SRV_IP"         && _chk_ok "HQ_SRV_IP=$HQ_SRV_IP" || _chk_fail "Неверный HQ_SRV_IP: $HQ_SRV_IP"
        validate_ip "$BR_SRV_IP"         && _chk_ok "BR_SRV_IP=$BR_SRV_IP" || _chk_fail "Неверный BR_SRV_IP: $BR_SRV_IP"
        validate_ip "$HQ_CLI_IP"         && _chk_ok "HQ_CLI_IP=$HQ_CLI_IP" || _chk_fail "Неверный HQ_CLI_IP: $HQ_CLI_IP"
        validate_cidr "$HQ_CLI_NET"      && _chk_ok "HQ_CLI_NET=$HQ_CLI_NET" || _chk_fail "Неверный HQ_CLI_NET: $HQ_CLI_NET"
        validate_port "$WEB_PORT"        && _chk_ok "WEB_PORT=$WEB_PORT" || _chk_fail "Неверный WEB_PORT: $WEB_PORT"
        validate_port "$DOCKER_PORT"     && _chk_ok "DOCKER_PORT=$DOCKER_PORT" || _chk_fail "Неверный DOCKER_PORT: $DOCKER_PORT"

        printf '\n\033[1;36m=== 2. Проверка сетевой связности и DNS ===\033[0m\n'
        if [ "$DETECTED_ROLE" != "ISP" ]; then
            ping -c 1 -W 2 "$ISP_NTP_IP" >/dev/null 2>&1 && _chk_ok "Ping ISP ($ISP_NTP_IP)" || _chk_fail "Нет ping до ISP ($ISP_NTP_IP)"
        fi
        ping -c 1 -W 2 "$HQ_SRV_IP" >/dev/null 2>&1 && _chk_ok "Ping HQ-SRV ($HQ_SRV_IP)" || _chk_fail "Нет ping до HQ-SRV ($HQ_SRV_IP)"
        ping -c 1 -W 2 "$BR_SRV_IP" >/dev/null 2>&1 && _chk_ok "Ping BR-SRV ($BR_SRV_IP)" || _chk_fail "Нет ping до BR-SRV ($BR_SRV_IP)"
        if command -v host >/dev/null 2>&1; then
            host -t SRV "_ldap._tcp.${DOMAIN}" >/dev/null 2>&1 && _chk_ok "DNS SRV _ldap._tcp.${DOMAIN}" || _chk_info "DNS SRV _ldap._tcp.${DOMAIN} не резолвится"
        fi

        printf '\n\033[1;36m=== 3. Проверка сервисов на текущей машине (%s) ===\033[0m\n' "${DETECTED_ROLE:-UNKNOWN}"

        # Chrony (на всех, кроме HQ-RTR)
        if [ "$DETECTED_ROLE" != "HQ-RTR" ]; then
            if (systemctl is-active --quiet chronyd 2>/dev/null || systemctl is-active --quiet chrony 2>/dev/null) \
                && chronyc -n tracking >/dev/null 2>&1; then
                if [ "$DETECTED_ROLE" = "ISP" ] || chronyc -n sources 2>/dev/null | grep -qF "$ISP_NTP_IP"; then
                    _chk_ok "Chrony активен и видит источник"
                else
                    _chk_fail "Chrony активен, но не видит источник $ISP_NTP_IP"
                fi
            else
                _chk_fail "Chrony не запущен или не отвечает chronyc"
            fi
        fi

        case "$DETECTED_ROLE" in
            HQ-RTR|BR-RTR)
                [ "$(sysctl -n net.ipv4.ip_forward 2>/dev/null || echo 0)" = "1" ] && _chk_ok "ip_forward = 1" || _chk_fail "ip_forward выключен"
                local dnat_cnt
                dnat_cnt="$(iptables -t nat -S PREROUTING 2>/dev/null | grep -c 'DNAT' || echo 0)"
                [ "$dnat_cnt" -ge 2 ] && _chk_ok "Правил DNAT в PREROUTING: $dnat_cnt" || _chk_fail "Найдено DNAT-правил: $dnat_cnt (ожидается >= 2)"
                ;;
            HQ-SRV)
                local md_st=""
                md_st="$(mdadm --detail "$RAID_DEV" 2>/dev/null | awk -F':' '/State[[:space:]]*:/{gsub(/^[[:space:]]+/,"",$2); print $2; exit}')"
                if mountpoint -q "$RAID_MOUNT" && [[ "${md_st,,}" == *clean* || "${md_st,,}" == *active* ]]; then
                    _chk_ok "RAID $RAID_DEV смонтирован в $RAID_MOUNT ($md_st)"
                else
                    _chk_fail "RAID $RAID_DEV / $RAID_MOUNT не готов (state='${md_st:-нет}')"
                fi

                exportfs -s 2>/dev/null | grep -qF "$NFS_EXPORT_DIR" \
                    && _chk_ok "NFS-экспорт $NFS_EXPORT_DIR активен" \
                    || _chk_fail "NFS-экспорт $NFS_EXPORT_DIR отсутствует"

                local tbl_c="0"
                tbl_c="$(mariadb -u root -Nse "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='${WEB_DB_NAME}';" 2>/dev/null || echo 0)"
                if [[ "$tbl_c" =~ ^[0-9]+$ ]] && [ "$tbl_c" -gt 0 ]; then
                    _chk_ok "MariaDB БД '${WEB_DB_NAME}': таблиц = $tbl_c"
                else
                    _chk_fail "MariaDB БД '${WEB_DB_NAME}' пуста или недоступна (таблиц: $tbl_c)"
                fi

                if systemctl is-active --quiet httpd2 2>/dev/null && [ -f "${WEB_ROOT}/index.php" ] && curl -fsS -m 3 "http://127.0.0.1:${WEB_PORT}/" >/dev/null 2>&1; then
                    _chk_ok "Apache2 (httpd2) + ${WEB_ROOT}/index.php отвечают на порту $WEB_PORT"
                else
                    _chk_fail "Веб-сервер httpd2 / http://127.0.0.1:${WEB_PORT}/ не отвечает"
                fi
                ;;
            BR-SRV)
                if [ -f /var/lib/samba/private/sam.ldb ] && (systemctl is-active --quiet samba 2>/dev/null || pgrep -x samba >/dev/null 2>&1); then
                    local mem_cnt
                    mem_cnt="$(samba-tool group listmembers "$HQ_GROUP" 2>/dev/null | wc -l || echo 0)"
                    [ "$mem_cnt" -ge "$HQ_USER_COUNT" ] && _chk_ok "Samba DC активен, в группе '$HQ_GROUP' юзеров: $mem_cnt" || _chk_fail "В группе '$HQ_GROUP' только $mem_cnt юзеров (ожидалось >= $HQ_USER_COUNT)"
                else
                    _chk_fail "Samba DC не запущен или sam.ldb отсутствует"
                fi

                if systemctl is-active --quiet docker 2>/dev/null && curl -fsS -m 3 "http://127.0.0.1:${DOCKER_PORT}" >/dev/null 2>&1; then
                    _chk_ok "Docker активен, приложение отвечает на порту $DOCKER_PORT"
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
                    _chk_fail "Инвентарь Ansible (${ANSIBLE_DIR}/hosts) не найден"
                fi
                ;;
            HQ-CLI)
                mountpoint -q "$CLI_NFS_MOUNT" && _chk_ok "NFS смонтирован в $CLI_NFS_MOUNT" || _chk_fail "NFS не смонтирован в $CLI_NFS_MOUNT"

                if rpm -q "$BROWSER_PKG" >/dev/null 2>&1 || rpm -q yandex-browser-stable >/dev/null 2>&1 || command -v "$BROWSER_PKG" >/dev/null 2>&1; then
                    _chk_ok "Браузер '$BROWSER_PKG' установлен"
                else
                    _chk_fail "Браузер '$BROWSER_PKG' не установлен"
                fi

                if net ads testjoin >/dev/null 2>&1; then
                    _chk_ok "Вход в домен подтверждён (net ads testjoin = OK)"
                else
                    _chk_fail "Вход в домен НЕ подтверждён (net ads testjoin)"
                fi

                if [ -f /etc/sudoers.d/hq_restricted ] && visudo -cf /etc/sudoers.d/hq_restricted >/dev/null 2>&1; then
                    _chk_ok "Sudoers (/etc/sudoers.d/hq_restricted) настроен и валиден"
                else
                    _chk_fail "Sudoers (/etc/sudoers.d/hq_restricted) отсутствует или содержит ошибку"
                fi
                ;;
        esac

        if [ "${#LAST_STATUS[@]}" -gt 0 ]; then
            printf '\n\033[1;36m=== 4. Последние итоги в этой сессии ===\033[0m\n'
            local k
            for k in "${!LAST_STATUS[@]}"; do
                echo "  [$k]: ${LAST_STATUS[$k]}"
            done
        fi

        if [ "$issues" -eq 0 ]; then
            log "Диагностика завершена: проблем не найдено (0 FAIL)."
        else
            err "Диагностика выявила проблем: $issues. См. строки [FAIL] выше."
        fi
    }

    reset_parameters() {
        set_ctx "PARAMS:RESET"
        if [ "$(ask_yn "Удалить профиль $ENV_FILE и заново определить параметры среды? (д/н)" "н")" = "y" ]; then
            rm -f "$ENV_FILE"
            DOMAIN="au-team.irpo"; AD_REALM="AU-TEAM.IRPO"; AD_DOMAIN="AU-TEAM"; DC_SHORT="br-srv"
            ISP_NTP_IP="172.16.1.1"; ISP_STRATUM="5"; ISP_NTP_ALLOW="0/0"
            HQ_RTR_EXT_IF="ens19"; HQ_RTR_EXT_IP="172.16.1.2"
            BR_RTR_EXT_IF="ens19"; BR_RTR_EXT_IP="172.16.2.2"
            HQ_SRV_IP="192.168.100.2"; BR_SRV_IP="192.168.0.2"
            HQ_CLI_IP="192.168.200.2"; HQ_CLI_NET="192.168.200.0/28"
            RAID_DEV="/dev/md0"; RAID_LEVEL="0"; RAID_FS="ext4"; RAID_MOUNT="/raid"
            NFS_EXPORT_DIR="/raid/nfs"; CLI_NFS_MOUNT="/mnt/nfs"
            WEB_DB_HOST="localhost"; WEB_DB_NAME="webdb"; WEB_DB_USER="web"; WEB_DB_PASS="P@ssw0rd"; WEB_ROOT="/var/www/html"; WEB_PORT="80"
            DOCKER_PROJECT="testapp"; DOCKER_DIR="/root/testapp"; DOCKER_PORT="8080"
            BROWSER_PKG="yandex-browser"; ISO_DEV="/dev/sr0"; ISO_MOUNT="/mnt/iso"
            detect_environment
            log "Параметры сброшены и перечитаны из среды"
        fi
    }

    # --- Диспетчер роли с Preview и подтверждением ---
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
    echo "   МОДУЛЬ 2 (ALT Linux) — адаптивная настройка стенда"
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
            "Показать параметры" "Изменить параметры" "Проверить параметры и сервисы" "Сбросить параметры" \
            "Выход"
        do
            [ -n "$choice" ] && break
        done

        case "$choice" in
            ISP|HQ-RTR|BR-RTR|HQ-SRV|BR-SRV|HQ-CLI|HQ-CLI-SUDO)
                run_machine_role "$choice"
                ;;
            "Показать параметры")            show_parameters ;;
            "Изменить параметры")            edit_parameters ;;
            "Проверить параметры и сервисы") check_parameters ;;
            "Сбросить параметры")            reset_parameters ;;
            "Выход")
                flush_clean_history
                log "История очищена и обновлена. Выход из скрипта."
                break
                ;;
        esac
    done
}

mod2_main "$@"
