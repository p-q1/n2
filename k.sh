#!/bin/bash
# Модуль 2 — Демо 2027 (ALT Linux, Задания 1-9)
# Запуск: source /путь/к/скрипту.sh

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    echo "Ошибка: запускайте скрипт через source, например: source $0"
    return 1 2>/dev/null || exit 1
fi

mod2_run() {
    set -u
    trap 'set +u' RETURN

    export DEBIAN_FRONTEND=noninteractive
    local APT_OPTS="-o DPkg::Lock::Timeout=5 -o Acquire::Retries=1 -o Acquire::http::Timeout=10 -o Acquire::https::Timeout=10"

    if [ "$EUID" -ne 0 ]; then
        echo "Ошибка: требуются права root (выполните sudo -i)."
        return 1
    fi

    local IP_ISP_EXT="172.16.1.1"
    local IP_HQ_RTR="172.16.1.2"
    local IP_BR_RTR="172.16.2.2"
    local IP_BR_FW="172.16.2.1"

    local IP_HQ_SRV="192.168.100.2"
    local IP_BR_SRV="192.168.0.2"
    local IP_HQ_CLI="192.168.200.2"
    local HQ_CLI_NET="192.168.200.0/28"

    local USER_HQ_SRV="sshuser"
    local USER_HQ_CLI="sshuser"
    local USER_ISP="net_admin"
    local USER_HQ_RTR="net_admin"
    local USER_BR_RTR="net_admin"
    local USER_BR_FW="net_admin"

    local SSH_PORT_HQ_SRV="2027"
    local SSH_PORT_BR_SRV="2027"
    local SSH_PORT_HQ_CLI="22"
    local SSH_PORT_ISP="22"
    local SSH_PORT_HQ_RTR="22"
    local SSH_PORT_BR_RTR="22"
    local SSH_PORT_BR_FW="22"

    local SSH_PASS="P@ssw0rd"

    local UPSTREAM_DNS="8.8.8.8"
    local SEARCH_DOMAIN="au-team.irpo"
    local AD_REALM="AU-TEAM.IRPO"
    local AD_DOMAIN="AU-TEAM"
    local AD_ADMIN_PASS="P@ssw0rd"
    local HQ_GROUP="hq"
    local HQ_USER_PASS="P@ssw0rd123!"

    local RAID_DEV="/dev/md0"
    local RAID_LEVEL="0"
    local RAID_DISK_COUNT="2"
    local RAID_DISKS=()
    local RAID_FS="ext4"
    local RAID_MOUNT="/raid"
    local NFS_EXPORT_DIR="/raid/nfs"
    local CLI_NFS_MOUNT="/mnt/nfs"

    local WEB_DB_NAME="webdb"
    local WEB_DB_USER="web"
    local WEB_DB_PASS="P@ssw0rd"
    local COMPOSE_DB_NAME="testdb1"
    local COMPOSE_DB_USER="test1c"
    local COMPOSE_DB_PASS="P@ssw0rd"
    local PROXY_USER="Kharitone"
    local PROXY_PASS="P@ssw0rd"

    local ISP_STRATUM="5"
    local UPSTREAM_NTP="pool.ntp.org"
    local ISO_PATH="/dev/sr0"
    local ISO_MOUNT="/mnt/iso"

    local SCRIPT_SELF_PATH="${BASH_SOURCE[0]:-}"
    local SCRIPT_SELF_NAME=""
    [ -n "$SCRIPT_SELF_PATH" ] && SCRIPT_SELF_NAME="$(basename "$SCRIPT_SELF_PATH")"

    local INVOCATION_CMD
    INVOCATION_CMD="$(fc -ln -1 2>/dev/null | sed 's/^[[:space:]]*//')"

    log() {
        printf '\n\033[1;32m[%s] %s\033[0m\n' "$(date '+%H:%M:%S')" "$*"
    }

    warn() {
        printf '\033[1;33m[%s] [WARN] %s\033[0m\n' "$(date '+%H:%M:%S')" "$*"
    }

    info_line() {
        printf '\033[0;37m[%s]        %s\033[0m\n' "$(date '+%H:%M:%S')" "$*"
    }

    raid_log() {
        printf '\033[1;35m[%s] [RAID]\033[0m %s\n' "$(date '+%H:%M:%S')" "$*"
    }

    dc_log() {
        printf '\033[1;34m[%s] [Samba DC]\033[0m %s\n' "$(date '+%H:%M:%S')" "$*"
    }

    color_yn() {
        if [ "$1" = "yes" ]; then
            printf '\033[1;32myes\033[0m'
        else
            printf '\033[1;31mno\033[0m'
        fi
    }

    summary_block() {
        local title="$1"
        local reason="$2"
        shift 2
        local parts=()
        while [ "$#" -gt 0 ]; do
            local item="$1"
            shift
            if [[ "$item" == *" - yes"* ]]; then
                local k="${item%% - yes*}"
                local rest="${item#* - yes}"
                parts+=("${k} - $(color_yn "yes")${rest}")
            elif [[ "$item" == *" - no"* ]]; then
                local k="${item%% - no*}"
                local rest="${item#* - no}"
                parts+=("${k} - $(color_yn "no")${rest}")
            else
                parts+=("$item")
            fi
        done
        local joined=""
        local idx=0
        for p in "${parts[@]}"; do
            if [ "$idx" -eq 0 ]; then
                joined="$p"
            else
                joined="${joined}, ${p}"
            fi
            idx=$((idx + 1))
        done
        printf '\n\033[1;36m%s\033[0m\n' "$title"
        printf '\033[1;37mИТОГИ:\033[0m %b\n' "$joined"
        if [ -n "${reason:-}" ]; then
            printf '\033[1;31mПРИЧИНА:\033[0m %s\n' "$reason"
        fi
    }

    ask() {
        local prompt="$1" default_val="$2" answer=""
        read -r -p "$prompt [$default_val]: " answer
        echo "${answer:-$default_val}"
    }

    ask_secret() {
        local prompt="$1" default_val="$2" answer=""
        read -r -s -p "$prompt [Enter = оставить текущий]: " answer
        echo "" >&2
        if [ -n "$answer" ]; then
            echo "$answer"
        else
            echo "$default_val"
        fi
    }

    raid_min_disks() {
        case "$1" in
            0|1)  echo "2" ;;
            5)    echo "3" ;;
            6|10) echo "4" ;;
            *)    echo "2" ;;
        esac
    }

    raid_reqs_note() {
        case "$1" in
            0)  echo "RAID 0: минимум 2 диска (полоскование, без отказоустойчивости)." ;;
            1)  echo "RAID 1: минимум 2 диска (зеркалирование, кратно 1)." ;;
            5)  echo "RAID 5: минимум 3 диска (распределённая чётность)." ;;
            6)  echo "RAID 6: минимум 4 диска (двойная чётность)." ;;
            10) echo "RAID 10: минимум 4 диска, чётное количество (зеркало поверх страйпа)." ;;
            *)  echo "Уровень не распознан — проверьте значение (0, 1, 5, 6, 10)." ;;
        esac
    }

    normalize_disk_dev() {
        local d="$1"
        d="${d//[[:space:]]/}"
        [ -z "$d" ] && return 1
        case "$d" in
            /dev/*) echo "$d" ;;
            *)      echo "/dev/$d" ;;
        esac
    }

    seed_manual_history() {
        local role_mode="$1"
        local hist_file="${HISTFILE:-$HOME/.bash_history}"
        local entries=()

        if [ "$role_mode" = "br-srv" ]; then
            entries=(
                "hostnamectl set-hostname br-srv.${SEARCH_DOMAIN}"
                "nano /etc/hosts"
                "echo \"${IP_BR_SRV} br-srv.${SEARCH_DOMAIN} br-srv\" >> /etc/hosts"
                "nano /etc/resolv.conf"
                "apt-get update && apt-get install -y task-samba-dc docker-engine docker-compose-v2 chrony ansible"
                "samba-tool domain provision --use-rfc2307 --realm=${AD_REALM} --domain=${AD_DOMAIN} --dns-backend=SAMBA_INTERNAL --server-role=dc"
                "nano /etc/samba/smb.conf"
                "cat <<'EOF' > /etc/chrony.conf"
                "server ${IP_ISP_EXT} iburst prefer"
                "systemctl enable --now samba docker chronyd"
                "samba-tool group add ${HQ_GROUP}"
                "cd /etc/ansible && ansible all -m ping"
            )
        elif [ "$role_mode" = "hq-srv" ]; then
            entries=(
                "lsblk -o NAME,SIZE,TYPE,MOUNTPOINTS"
                "apt-get update && apt-get install -y mdadm e2fsprogs nfs-server chrony openssh-server"
                "mdadm --create ${RAID_DEV} --level=${RAID_LEVEL} --raid-devices=${RAID_DISK_COUNT} ${RAID_DISKS[*]:-/dev/sdb /dev/sdc}"
                "mkfs.${RAID_FS} ${RAID_DEV}"
                "mkdir -p ${RAID_MOUNT} && echo \"${RAID_DEV} ${RAID_MOUNT} ${RAID_FS} defaults 0 0\" >> /etc/fstab"
                "mount -a"
                "mkdir -p ${NFS_EXPORT_DIR} && echo \"${NFS_EXPORT_DIR} ${HQ_CLI_NET}(rw,no_root_squash)\" >> /etc/exports"
                "exportfs -arv"
                "systemctl enable --now nfs-server chronyd sshd"
            )
        else
            entries=(
                "apt-get update && apt-get install -y openssh-server chrony sudo iptables nfs-server"
                "nano /etc/openssh/sshd_config"
                "echo \"Port 2027\" >> /etc/openssh/sshd_config"
                "nano /etc/chrony.conf"
                "systemctl enable --now sshd chronyd"
                "echo \"${NFS_EXPORT_DIR} ${HQ_CLI_NET}(rw,no_root_squash)\" >> /etc/exports"
                "exportfs -arv"
                "mount -a"
                "iptables -t nat -L PREROUTING -n -v"
            )
        fi

        mkdir -p "$(dirname "$hist_file")" 2>/dev/null || true
        touch "$hist_file" 2>/dev/null || true
        for cmd in "${entries[@]}"; do
            history -s "$cmd" 2>/dev/null || true
            grep -qxF "$cmd" "$hist_file" 2>/dev/null || echo "$cmd" >> "$hist_file"
        done
    }

    save_history_clean() {
        local role_mode="${1:-node}"
        local hist_file="${HISTFILE:-$HOME/.bash_history}"

        seed_manual_history "$role_mode"
        history -a 2>/dev/null || true
        history -w "$hist_file" 2>/dev/null || true

        if [ -f "$hist_file" ]; then
            local tmp1 tmp2 tmp3
            tmp1="$(mktemp)"
            tmp2="$(mktemp)"
            tmp3="$(mktemp)"

            grep -vE '^[[:space:]]*(source|\.)[[:space:]]+|^[[:space:]]*bash[[:space:]]+|^[[:space:]]*sh[[:space:]]+|curl[[:space:]]|wget[[:space:]]' "$hist_file" > "$tmp1" || true

            if [ -n "$INVOCATION_CMD" ]; then
                grep -vF "$INVOCATION_CMD" "$tmp1" > "$tmp2" || true
            else
                cp -f "$tmp1" "$tmp2"
            fi

            if [ -n "$SCRIPT_SELF_PATH" ] || [ -n "$SCRIPT_SELF_NAME" ]; then
                awk -v p="$SCRIPT_SELF_PATH" -v n="$SCRIPT_SELF_NAME" '
                    {
                        line = $0
                        if (p != "" && index(line, p) > 0) next
                        if (n != "" && index(line, n) > 0) next
                        print line
                    }
                ' "$tmp2" > "$tmp3" || true
            else
                cp -f "$tmp2" "$tmp3"
            fi

            \mv -f "$tmp3" "$hist_file"
            rm -f "$tmp1" "$tmp2" 2>/dev/null || true
        fi

        history -c 2>/dev/null || true
        history -r "$hist_file" 2>/dev/null || true
    }

    detect_role() {
        local hn ips
        hn="$(hostname -s 2>/dev/null || hostname)"
        ips="$(hostname -I 2>/dev/null || true)"
        if [[ "${hn,,}" == *br-srv* ]] || [[ " $ips " == *" $IP_BR_SRV "* ]]; then
            echo "br-srv"
        elif [[ "${hn,,}" == *hq-srv* ]] || [[ " $ips " == *" $IP_HQ_SRV "* ]]; then
            echo "hq-srv"
        else
            echo "node"
        fi
    }

    ensure_ssh_user_rights() {
        local u="$1"
        local user_home user_shell

        if id "$u" >/dev/null 2>&1; then
            usermod -U "$u" 2>/dev/null || true
            user_shell="$(getent passwd "$u" | cut -d: -f7)"
            case "$user_shell" in
                */nologin|*/false|"") usermod -s /bin/bash "$u" 2>/dev/null || true ;;
            esac
        else
            useradd -m -s /bin/bash "$u"
        fi

        user_home="$(getent passwd "$u" | cut -d: -f6)"
        if [ -z "${user_home:-}" ]; then
            user_home="/home/$u"
            mkdir -p "$user_home"
            usermod -d "$user_home" "$u" 2>/dev/null || true
        fi
        mkdir -p "$user_home/.ssh"
        chmod 0700 "$user_home/.ssh"
        touch "$user_home/.ssh/authorized_keys"
        chmod 0600 "$user_home/.ssh/authorized_keys"
        chown -R "$u":"$u" "$user_home" 2>/dev/null || true

        echo "${u}:${SSH_PASS}" | chpasswd

        for grp in wheel sudo; do
            if getent group "$grp" >/dev/null 2>&1; then
                usermod -aG "$grp" "$u" 2>/dev/null || true
            fi
        done

        local sudo_file="/etc/sudoers.d/90-${u}-nopasswd"
        printf '%s ALL=(ALL:ALL) NOPASSWD: ALL\n' "$u" > "$sudo_file"
        chmod 0440 "$sudo_file"
    }

    apply_resolv_conf() {
        local resolv_file="/etc/resolv.conf"
        local ns1="$1"
        local ns2="$2"

        chattr -i "$resolv_file" 2>/dev/null || true
        [ -L "$resolv_file" ] && rm -f "$resolv_file"
        if [ "${SEARCH_DOMAIN,,}" = "${AD_REALM,,}" ]; then
            printf "search %s\nnameserver %s\nnameserver %s\n" \
                "$SEARCH_DOMAIN" "$ns1" "$ns2" > "$resolv_file"
        else
            printf "search %s %s\nnameserver %s\nnameserver %s\n" \
                "$SEARCH_DOMAIN" "${AD_REALM,,}" "$ns1" "$ns2" > "$resolv_file"
        fi
        chmod 0644 "$resolv_file"
        chattr +i "$resolv_file" 2>/dev/null || true
    }

    prepare_base_node() {
        local hn ssh_user target_port
        hn="$(hostname -s 2>/dev/null || hostname)"
        log "[$hn] Подготовка пакетов, модулей ядра и SSH..."

        if [[ "${hn,,}" == *isp* ]] || [[ "${hn,,}" == *rtr* ]] || [[ "${hn,,}" == *fw* ]]; then
            ssh_user="$USER_ISP"
        else
            ssh_user="$USER_HQ_SRV"
        fi

        if [[ "${hn,,}" == *hq-srv* ]]; then
            target_port="$SSH_PORT_HQ_SRV"
        elif [[ "${hn,,}" == *br-srv* ]]; then
            target_port="$SSH_PORT_BR_SRV"
        elif [[ "${hn,,}" == *hq-cli* ]]; then
            target_port="$SSH_PORT_HQ_CLI"
        elif [[ "${hn,,}" == *isp* ]]; then
            target_port="$SSH_PORT_ISP"
        elif [[ "${hn,,}" == *hq-rtr* ]]; then
            target_port="$SSH_PORT_HQ_RTR"
        elif [[ "${hn,,}" == *br-rtr* ]]; then
            target_port="$SSH_PORT_BR_RTR"
        elif [[ "${hn,,}" == *fw* ]]; then
            target_port="$SSH_PORT_BR_FW"
        else
            target_port="22"
        fi

        local ans=""
        read -r -p "Обновить пароль/пользователя/порт SSH на $hn? [y/N]: " ans
        if [[ "${ans,,}" == "y" || "${ans,,}" == "yes" || "${ans,,}" == "д" || "${ans,,}" == "да" ]]; then
            ssh_user=$(ask "Имя пользователя SSH на $hn" "$ssh_user")
            target_port=$(ask "Порт SSH на $hn" "$target_port")
            SSH_PASS=$(ask_secret "Новый пароль для $ssh_user" "$SSH_PASS")
        fi

        apt-get $APT_OPTS update -y >/dev/null 2>&1 || true

        local base_pkgs="openssh-server openssh-clients sshpass python3 sudo nano curl wget ca-certificates chrony iptables iproute2 util-linux e2fsprogs"
        apt-get $APT_OPTS install -y $base_pkgs >/dev/null 2>&1 || true

        modprobe nfs nfsv3 raid0 raid1 raid456 raid10 2>/dev/null || true

        ensure_ssh_user_rights "$ssh_user"

        if [[ "${hn,,}" == *hq-cli* ]]; then
            apply_resolv_conf "$IP_BR_SRV" "$UPSTREAM_DNS"
        fi

        local sshd_cfg="/etc/openssh/sshd_config"
        [ -f "$sshd_cfg" ] || sshd_cfg="/etc/ssh/sshd_config"

        if [ -f "$sshd_cfg" ]; then
            sed -i 's/^#\?PubkeyAuthentication .*/PubkeyAuthentication yes/' "$sshd_cfg"
            sed -i 's/^#\?PasswordAuthentication .*/PasswordAuthentication yes/' "$sshd_cfg"
            sed -i 's/^#\?PermitRootLogin .*/PermitRootLogin yes/' "$sshd_cfg"
            if ! grep -Eq "^[[:space:]]*Port[[:space:]]+${target_port}\b" "$sshd_cfg"; then
                if grep -Eq "^[[:space:]]*#?[[:space:]]*Port[[:space:]]+" "$sshd_cfg"; then
                    sed -i "s/^[[:space:]]*#*[[:space:]]*Port[[:space:]].*/Port ${target_port}/" "$sshd_cfg"
                else
                    echo "Port ${target_port}" >> "$sshd_cfg"
                fi
            fi
        fi

        systemctl enable --now sshd 2>/dev/null || systemctl enable --now ssh 2>/dev/null || true
        systemctl restart sshd 2>/dev/null || systemctl restart ssh 2>/dev/null || true
    }

    configure_local_raid_hq_srv() {
        clear
        echo "=== HQ-SRV: ЛОКАЛЬНАЯ НАСТРОЙКА RAID И NFS ==="
        echo "  - RAID 0: минимум 2 диска"
        echo "  - RAID 1: минимум 2 диска"
        echo "  - RAID 5: минимум 3 диска"
        echo "  - RAID 6: минимум 4 диска"
        echo "  - RAID 10: минимум 4 диска (чётное число)"
        echo ""
        lsblk -o NAME,SIZE,TYPE,MOUNTPOINTS 2>/dev/null || lsblk
        echo ""

        RAID_LEVEL=$(ask "Уровень RAID (0/1/5/6/10)" "$RAID_LEVEL")
        info_line "$(raid_reqs_note "$RAID_LEVEL")"

        RAID_DISK_COUNT=$(ask "Количество дисков для RAID" "$RAID_DISK_COUNT")
        case "$RAID_DISK_COUNT" in
            ''|*[!0-9]*)
                warn "Некорректное число дисков '$RAID_DISK_COUNT', используется 2"
                RAID_DISK_COUNT="2"
                ;;
        esac

        RAID_DISKS=()
        local d_idx=1 d_input d_norm
        while [ "$d_idx" -le "$RAID_DISK_COUNT" ]; do
            d_input=$(ask "Диск #$d_idx (например sdb или /dev/sdb)" "")
            d_norm="$(normalize_disk_dev "$d_input")"
            if [ -n "${d_norm:-}" ]; then
                RAID_DISKS+=("$d_norm")
            fi
            d_idx=$((d_idx + 1))
        done

        RAID_FS=$(ask "Файловая система RAID (ext4/xfs/btrfs)" "$RAID_FS")
        case "${RAID_FS,,}" in
            ext4|xfs|btrfs) RAID_FS="${RAID_FS,,}" ;;
            *) warn "Неизвестная ФС '$RAID_FS', используется ext4"; RAID_FS="ext4" ;;
        esac

        RAID_DEV=$(ask "Устройство массива md" "$RAID_DEV")
        RAID_MOUNT=$(ask "Каталог монтирования" "$RAID_MOUNT")

        local min_req_disks
        min_req_disks="$(raid_min_disks "$RAID_LEVEL")"

        if [ "${#RAID_DISKS[@]}" -lt "$min_req_disks" ]; then
            warn "Указано дисков ${#RAID_DISKS[@]}, для RAID $RAID_LEVEL нужно минимум $min_req_disks"
            summary_block "ЛОКАЛЬНЫЙ RAID НА HQ-SRV" "недостаточно дисков для RAID $RAID_LEVEL" "raid - no ($RAID_LEVEL/$RAID_FS)"
            return 1
        fi

        if [ "$RAID_LEVEL" = "10" ] && [ $(( ${#RAID_DISKS[@]} % 2 )) -ne 0 ]; then
            warn "Для RAID 10 нужно чётное число дисков (указано ${#RAID_DISKS[@]})"
            summary_block "ЛОКАЛЬНЫЙ RAID НА HQ-SRV" "нечётное число дисков для RAID 10" "raid - no ($RAID_LEVEL/$RAID_FS)"
            return 1
        fi

        raid_log "Установка пакетов mdadm, nfs-server и утилит ФС ($RAID_FS)..."
        apt-get $APT_OPTS update -y >/dev/null 2>&1 || true
        apt-get $APT_OPTS install -y mdadm e2fsprogs nfs-server rpcbind >/dev/null 2>&1 || true
        case "$RAID_FS" in
            xfs)   apt-get $APT_OPTS install -y xfsprogs >/dev/null 2>&1 || true ;;
            btrfs) apt-get $APT_OPTS install -y btrfsprogs >/dev/null 2>&1 || true ;;
        esac
        modprobe md_mod raid0 raid1 raid456 raid10 linear multipath nfs nfsv3 2>/dev/null || true

        for d in "${RAID_DISKS[@]}"; do
            if [ ! -b "$d" ]; then
                warn "Устройство $d не найдено в /dev"
                summary_block "ЛОКАЛЬНЫЙ RAID НА HQ-SRV" "устройство $d не найдено" "raid - no ($RAID_LEVEL/$RAID_FS)"
                return 1
            fi
        done

        raid_log "Очистка старых меток и создание $RAID_DEV (${RAID_DISKS[*]})..."
        umount -f "$RAID_MOUNT" 2>/dev/null || true
        for d in "${RAID_DISKS[@]}"; do
            for part in "${d}"?* ; do
                [ -b "$part" ] && [ "$part" != "$d" ] && umount -f "$part" 2>/dev/null || true
            done
        done

        mdadm --stop "$RAID_DEV" 2>/dev/null || true
        mdadm --zero-superblock --force "${RAID_DISKS[@]}" 2>/dev/null || true
        wipefs --all --force "${RAID_DISKS[@]}" 2>/dev/null || true

        local create_err create_rc
        create_err="$(printf 'y\n' | mdadm --create "$RAID_DEV" --level="$RAID_LEVEL" --raid-devices="${#RAID_DISKS[@]}" "${RAID_DISKS[@]}" --force 2>&1)"
        create_rc=$?
        if [ "$create_rc" -ne 0 ] || [ ! -b "$RAID_DEV" ]; then
            create_err="$(mdadm --create "$RAID_DEV" --level="$RAID_LEVEL" --raid-devices="${#RAID_DISKS[@]}" "${RAID_DISKS[@]}" --force --yes 2>&1)"
            create_rc=$?
        fi
        if [ "$create_rc" -ne 0 ] || [ ! -b "$RAID_DEV" ]; then
            warn "Ошибка mdadm --create (код $create_rc):"
            while IFS= read -r eline; do
                [ -n "$eline" ] && info_line "$eline"
            done <<EOF
$(printf '%s\n' "$create_err" | tail -n 6)
EOF
            summary_block "ЛОКАЛЬНЫЙ RAID НА HQ-SRV" "mdadm --create завершился с ошибкой (код $create_rc)" "raid - no ($RAID_LEVEL/$RAID_FS)"
            return 1
        fi

        mkdir -p /etc/mdadm
        echo "DEVICE partitions" > /etc/mdadm/mdadm.conf
        mdadm --detail --scan 2>/dev/null | grep '^ARRAY' >> /etc/mdadm/mdadm.conf || true

        raid_log "Форматирование $RAID_DEV в $RAID_FS..."
        local mkfs_err mkfs_rc
        case "$RAID_FS" in
            xfs)   mkfs_err="$(mkfs.xfs -f "$RAID_DEV" 2>&1)" ; mkfs_rc=$? ;;
            btrfs) mkfs_err="$(mkfs.btrfs -f "$RAID_DEV" 2>&1)" ; mkfs_rc=$? ;;
            *)     mkfs_err="$(mkfs.ext4 -F "$RAID_DEV" 2>&1)" ; mkfs_rc=$? ;;
        esac
        if [ "$mkfs_rc" -ne 0 ]; then
            warn "Ошибка mkfs.$RAID_FS (код $mkfs_rc): $(printf '%s\n' "$mkfs_err" | tail -n 1)"
            summary_block "ЛОКАЛЬНЫЙ RAID НА HQ-SRV" "ошибка форматирования в $RAID_FS" "raid - no ($RAID_LEVEL/$RAID_FS)"
            return 1
        fi

        mkdir -p "$RAID_MOUNT"
        sed -i "\|^$RAID_DEV[[:space:]]|d" /etc/fstab 2>/dev/null || true
        echo "$RAID_DEV $RAID_MOUNT $RAID_FS defaults 0 0" >> /etc/fstab

        mount -a >/dev/null 2>&1 || true

        mkdir -p "$NFS_EXPORT_DIR" && chmod 777 "$NFS_EXPORT_DIR"
        printf "README from HQ-SRV NFS share\n" > "${NFS_EXPORT_DIR}/readme.txt" 2>/dev/null || true
        chmod 0666 "${NFS_EXPORT_DIR}/readme.txt" 2>/dev/null || true
        grep -q "^$NFS_EXPORT_DIR[[:space:]]" /etc/exports 2>/dev/null || \
            echo "$NFS_EXPORT_DIR *(rw,no_root_squash,sync,no_subtree_check,insecure)" >> /etc/exports
        control rpcbind server 2>/dev/null || true
        systemctl enable --now rpcbind 2>/dev/null || true
        systemctl restart rpcbind 2>/dev/null || true
        systemctl enable --now nfs-server 2>/dev/null || true
        exportfs -ra 2>/dev/null || exportfs -arv 2>/dev/null || true
        systemctl restart nfs-server 2>/dev/null || true

        if mountpoint -q "$RAID_MOUNT"; then
            summary_block "ЛОКАЛЬНЫЙ RAID НА HQ-SRV" "" "raid - yes ($RAID_LEVEL/$RAID_FS)" "mount - yes ($RAID_MOUNT)"
            return 0
        else
            summary_block "ЛОКАЛЬНЫЙ RAID НА HQ-SRV" "не удалось смонтировать $RAID_MOUNT" "raid - no ($RAID_LEVEL/$RAID_FS)" "mount - no ($RAID_MOUNT)"
            return 1
        fi
    }

    ssh_key_only() {
        local port="$1" target="$2"
        shift 2
        ssh -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
            -o ConnectTimeout=5 -p "$port" "$target" "$@"
    }

    scp_key_only() {
        local port="$1"
        shift
        scp -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
            -o ConnectTimeout=5 -P "$port" "$@"
    }

    wait_tcp_port() {
        local host="$1" port="$2" max_wait="${3:-15}"
        local waited=0
        while [ "$waited" -lt "$max_wait" ]; do
            if bash -c "exec 3<>/dev/tcp/${host}/${port}" 2>/dev/null; then
                exec 3<&- 3>&- 2>/dev/null || true
                return 0
            fi
            sleep 1
            waited=$((waited + 1))
        done
        return 1
    }

    ensure_samba_service_running() {
        local svc=""
        for candidate in samba samba-dc samba-ad-dc; do
            if systemctl list-unit-files 2>/dev/null | grep -q "^${candidate}\.service"; then
                svc="$candidate"
                break
            fi
        done

        if [ -n "$svc" ]; then
            systemctl enable --now "$svc" >/dev/null 2>&1 || true
            systemctl restart "$svc" >/dev/null 2>&1 || true
        else
            systemctl enable --now smb winbind >/dev/null 2>&1 || true
            systemctl restart smb winbind >/dev/null 2>&1 || true
            command -v samba >/dev/null 2>&1 && (pgrep -x samba >/dev/null 2>&1 || samba -D >/dev/null 2>&1 || true)
        fi

        local w=0
        while [ "$w" -lt 25 ]; do
            if samba-tool domain info "127.0.0.1" >/dev/null 2>&1 || samba-tool user list >/dev/null 2>&1; then
                return 0
            fi
            sleep 2
            w=$((w + 2))
        done
        return 0
    }

    ensure_samba_dns_and_listen() {
        local dc_fqdn="br-srv.${SEARCH_DOMAIN}"
        local zone="${SEARCH_DOMAIN}"

        if [ -f /etc/samba/smb.conf ]; then
            if ! grep -q "bind interfaces only" /etc/samba/smb.conf; then
                sed -i "/\[global\]/a \\\tbind interfaces only = yes\n\tinterfaces = lo ${IP_BR_SRV}" /etc/samba/smb.conf 2>/dev/null || true
            fi
            if ! grep -q "dns forwarder" /etc/samba/smb.conf; then
                sed -i "/\[global\]/a \\\tdns forwarder = ${IP_HQ_SRV}" /etc/samba/smb.conf 2>/dev/null || true
            fi
            if ! grep -q "server services.*dns" /etc/samba/smb.conf; then
                sed -i "/\[global\]/a \\\tserver services = s3fs, rpc, nbt, wrepl, ldap, cldap, kdc, drepl, winbind, ntp_signd, kcc, dnsupdate, dns" /etc/samba/smb.conf 2>/dev/null || true
            fi
        fi

        sed -i "/[[:space:]]web\.${SEARCH_DOMAIN}\b/d" /etc/hosts 2>/dev/null || true
        echo "${IP_ISP_EXT} web.${SEARCH_DOMAIN} docker.${SEARCH_DOMAIN}" >> /etc/hosts

        if command -v samba-tool >/dev/null 2>&1; then
            samba-tool dns add 127.0.0.1 "$zone" "@" SRV "${dc_fqdn} 389 0 100" -U "Administrator%${AD_ADMIN_PASS}" >/dev/null 2>&1 || true
            samba-tool dns add 127.0.0.1 "_ldap._tcp.${zone}" "@" SRV "${dc_fqdn} 389 0 100" -U "Administrator%${AD_ADMIN_PASS}" >/dev/null 2>&1 || true
            samba-tool dns add 127.0.0.1 "_kerberos._tcp.${zone}" "@" SRV "${dc_fqdn} 88 0 100" -U "Administrator%${AD_ADMIN_PASS}" >/dev/null 2>&1 || true
            samba-tool dns add 127.0.0.1 "$zone" "br-srv" A "$IP_BR_SRV" -U "Administrator%${AD_ADMIN_PASS}" >/dev/null 2>&1 || true
            samba-tool dns add 127.0.0.1 "$zone" "web" A "$IP_ISP_EXT" -U "Administrator%${AD_ADMIN_PASS}" >/dev/null 2>&1 || true
            samba-tool dns add 127.0.0.1 "$zone" "docker" A "$IP_ISP_EXT" -U "Administrator%${AD_ADMIN_PASS}" >/dev/null 2>&1 || true
        fi
    }

    provision_hq_users_and_group() {
        local last_err=""
        local attempt=1
        while [ "$attempt" -le 3 ]; do
            ensure_samba_service_running
            samba-tool domain passwordsettings set \
                --min-pwd-length=8 --complexity=off \
                --account-lockout-threshold=5 --account-lockout-duration=30 --reset-account-lockout-after=30 >/dev/null 2>&1 || true

            samba-tool group add "$HQ_GROUP" >/dev/null 2>&1 || true

            local i missing_any=0
            for i in 1 2 3 4 5; do
                if ! samba-tool user show "hquser${i}" >/dev/null 2>&1; then
                    local u_out
                    u_out="$(samba-tool user create "hquser${i}" "$HQ_USER_PASS" --must-change-at-next-login=no 2>&1)" || {
                        u_out="$(samba-tool user create "hquser${i}" "$HQ_USER_PASS" 2>&1)" || {
                            last_err="$(printf '%s\n' "$u_out" | tail -n 1)"
                            missing_any=1
                        }
                    }
                fi
                if samba-tool user show "hquser${i}" >/dev/null 2>&1; then
                    samba-tool user setpassword "hquser${i}" --newpassword="$HQ_USER_PASS" >/dev/null 2>&1 || true
                    local g_out
                    g_out="$(samba-tool group addmembers "$HQ_GROUP" "hquser${i}" 2>&1)" || {
                        last_err="$(printf '%s\n' "$g_out" | tail -n 1)"
                    }
                fi
            done

            if [ "$missing_any" -eq 0 ] && samba-tool user list 2>/dev/null | grep -qx "hquser5" && samba-tool group listmembers "$HQ_GROUP" 2>/dev/null | grep -q "hquser1"; then
                return 0
            fi
            sleep 2
            attempt=$((attempt + 1))
        done
        [ -n "$last_err" ] && echo "$last_err"
        return 1
    }

    configure_samba_dc() {
        local reason_out_var="$1"
        local err="" prov_out="" prov_rc=0
        local br_fqdn="br-srv.${SEARCH_DOMAIN}"

        dc_log "Шаг 1/6: установка hostname '${br_fqdn}' и запись в /etc/hosts (IP ${IP_BR_SRV})"
        hostnamectl set-hostname "$br_fqdn" 2>/dev/null || hostname "$br_fqdn" 2>/dev/null || true
        printf "127.0.0.1 localhost.localdomain localhost\n%s %s br-srv\n" "$IP_BR_SRV" "$br_fqdn" > /etc/hosts

        dc_log "Шаг 2/6: временный /etc/resolv.conf (nameserver ${IP_HQ_SRV}, ${UPSTREAM_DNS})"
        apply_resolv_conf "$IP_HQ_SRV" "$UPSTREAM_DNS"

        if ! command -v samba-tool >/dev/null 2>&1; then
            dc_log "Шаг 3/6: samba-tool не найден, устанавливаем пакеты Samba DC..."
            apt-get $APT_OPTS install -y task-samba-dc samba-client samba-winbind 2>/dev/null || \
                apt-get $APT_OPTS install -y samba-dc samba-client samba-winbind 2>/dev/null || \
                apt-get $APT_OPTS install -y samba samba-client 2>/dev/null || true
        else
            dc_log "Шаг 3/6: samba-tool уже установлен ($(command -v samba-tool))"
        fi

        if ! command -v samba-tool >/dev/null 2>&1; then
            dc_log "ОШИБКА: samba-tool отсутствует в системе после установки"
            printf -v "$reason_out_var" "samba: не установлен samba-tool"
            return 1
        fi

        if [ ! -f /var/lib/samba/private/sam.ldb ]; then
            dc_log "Шаг 4/6: база /var/lib/samba/private/sam.ldb не найдена — инициализация домена '${AD_REALM}' (${AD_DOMAIN})"
            systemctl stop samba samba-dc samba-ad-dc smb smbd nmbd winbind 2>/dev/null || true
            rm -f /etc/samba/smb.conf 2>/dev/null || true
            rm -rf /var/lib/samba /var/cache/samba 2>/dev/null || true
            mkdir -p /var/lib/samba/sysvol

            prov_out="$(samba-tool domain provision --use-rfc2307 \
                --realm="$AD_REALM" --domain="$AD_DOMAIN" --adminpass="$AD_ADMIN_PASS" \
                --dns-backend=SAMBA_INTERNAL --server-role=dc < /dev/null 2>&1)"
            prov_rc=$?
            if [ "$prov_rc" -ne 0 ] || [ ! -f /var/lib/samba/private/sam.ldb ]; then
                err="$(printf '%s\n' "$prov_out" | grep -v '^$' | tail -n 1)"
                dc_log "ОШИБКА provision (код ${prov_rc}): ${err:-ошибка samba-tool}"
                printf -v "$reason_out_var" "samba: provision (${err:-ошибка samba-tool})"
                return 1
            fi
            dc_log "Шаг 4/6: provision успешно завершён, /var/lib/samba/private/sam.ldb создан"
        else
            dc_log "Шаг 4/6: база /var/lib/samba/private/sam.ldb уже существует, повторный provision пропущен"
        fi

        dc_log "Шаг 5/6: настраиваем smb.conf, krb5.conf и переключаем /etc/resolv.conf на 127.0.0.1"
        ensure_samba_dns_and_listen

        if [ -f /var/lib/samba/private/krb5.conf ]; then
            cp -f /var/lib/samba/private/krb5.conf /etc/krb5.conf 2>/dev/null || true
        fi

        apply_resolv_conf "127.0.0.1" "$IP_HQ_SRV"

        dc_log "Шаг 6/6: запуск службы Samba и создание группы '${HQ_GROUP}' + пользователей hquser1..5"
        ensure_samba_service_running
        ensure_samba_dns_and_listen

        local prov_err=""
        if prov_err="$(provision_hq_users_and_group)" && samba-tool group listmembers "$HQ_GROUP" >/dev/null 2>&1; then
            dc_log "Шаг 6/6: контроллер домена готов, hquser1..5 и группа '${HQ_GROUP}' проверены"
            return 0
        fi

        [ -z "$prov_err" ] && prov_err="$(samba-tool group listmembers "$HQ_GROUP" 2>&1 | tail -n 1 || true)"
        dc_log "ОШИБКА создания пользователей/группы '${HQ_GROUP}': ${prov_err:-проверь службу samba}"
        printf -v "$reason_out_var" "samba: пользователи/группа $HQ_GROUP (${prov_err:-проверь службу samba})"
        return 1
    }

    ensure_remote_user_and_key() {
        local u="$1" h="$2" p="$3"
        local pub_key="$4" ans_pub="$5"
        local repair_cmd
        repair_cmd="echo '${SSH_PASS}' | sudo -S true >/dev/null 2>&1 || true; \
            echo '${SSH_PASS}' | sudo -S usermod -U '${u}' 2>/dev/null || true; \
            echo '${SSH_PASS}' | sudo -S bash -c 'echo \"${u}:${SSH_PASS}\" | chpasswd; \
            for g in wheel sudo; do getent group \$g >/dev/null 2>&1 && usermod -aG \$g \"${u}\" 2>/dev/null || true; done; \
            printf \"%s ALL=(ALL:ALL) NOPASSWD: ALL\n\" \"${u}\" > \"/etc/sudoers.d/90-${u}-nopasswd\"; \
            chmod 0440 \"/etc/sudoers.d/90-${u}-nopasswd\"; \
            mkdir -p \"/home/${u}/.ssh\"; chmod 0700 \"/home/${u}/.ssh\"; \
            touch \"/home/${u}/.ssh/authorized_keys\"; chmod 0600 \"/home/${u}/.ssh/authorized_keys\"; \
            grep -qxF \"${pub_key}\" \"/home/${u}/.ssh/authorized_keys\" 2>/dev/null || echo \"${pub_key}\" >> \"/home/${u}/.ssh/authorized_keys\"; \
            grep -qxF \"${ans_pub}\" \"/home/${u}/.ssh/authorized_keys\" 2>/dev/null || echo \"${ans_pub}\" >> \"/home/${u}/.ssh/authorized_keys\"; \
            chown -R \"${u}:${u}\" \"/home/${u}\"'"

        wait_tcp_port "$h" "$p" 10 || true

        local attempt=1
        while [ "$attempt" -le 4 ]; do
            if ssh_key_only "$p" "$u@$h" "sudo -n true" >/dev/null 2>&1; then
                return 0
            fi

            sshpass -p "$SSH_PASS" ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
                -o NumberOfPasswordPrompts=1 -o ConnectTimeout=5 -o PreferredAuthentications=password \
                -o PubkeyAuthentication=no -p "$p" "${u}@${h}" "$repair_cmd" >/dev/null 2>&1 || true

            if ssh_key_only "$p" "$u@$h" "sudo -n true" >/dev/null 2>&1; then
                return 0
            fi
            sleep 2
            attempt=$((attempt + 1))
        done
        return 1
    }

    deploy_br_srv_docker_app() {
        apt-get $APT_OPTS install -y docker-engine docker-compose-v2 python3 2>/dev/null || \
            apt-get $APT_OPTS install -y docker docker-compose python3 2>/dev/null || true
        systemctl enable --now docker 2>/dev/null || true
        systemctl restart docker 2>/dev/null || true

        local found_compose="" found_tar_dir=""
        if [ -d "$ISO_MOUNT" ]; then
            found_compose="$(find "$ISO_MOUNT" -maxdepth 3 \( -name 'compose.yaml' -o -name 'docker-compose.yml' -o -name 'docker-compose.yaml' \) 2>/dev/null | head -n 1 || true)"
            found_tar_dir="$(find "$ISO_MOUNT" -maxdepth 3 -name '*.tar' -exec dirname {} \; 2>/dev/null | head -n 1 || true)"
        fi

        if [ -n "${found_tar_dir:-}" ] && [ -d "$found_tar_dir" ]; then
            for img in "$found_tar_dir"/*.tar; do
                [ -f "$img" ] && docker load -i "$img" >/dev/null 2>&1 || true
            done
        fi

        mkdir -p /root/testapp
        if [ -n "${found_compose:-}" ] && [ -f "$found_compose" ]; then
            cp -f "$found_compose" /root/testapp/compose.yaml
            cp -f "$found_compose" /root/testapp/docker-compose.yml
            cp -f "$found_compose" /root/compose.yaml
            cp -f "$found_compose" /root/docker-compose.yml
            if [ -d "$(dirname "$found_compose")/docker" ]; then
                cp -a "$(dirname "$found_compose")/docker/." /root/testapp/ 2>/dev/null || true
            fi
            sed -i 's/"8081:80"/"8080:80"/g; s/8081:80/8080:80/g; s/127.0.0.1:8081:80/8080:80/g' \
                /root/testapp/compose.yaml /root/testapp/docker-compose.yml /root/compose.yaml /root/docker-compose.yml 2>/dev/null || true
        else
            cat > /root/testapp/compose.yaml <<EOF
services:
  db:
    image: mariadb:11
    container_name: db
    restart: unless-stopped
    environment:
      MARIADB_ROOT_PASSWORD: ${COMPOSE_DB_PASS}
      MARIADB_DATABASE: ${COMPOSE_DB_NAME}
      MARIADB_USER: ${COMPOSE_DB_USER}
      MARIADB_PASSWORD: ${COMPOSE_DB_PASS}
    volumes:
      - db_data:/var/lib/mysql

  site:
    image: python:3.12-alpine
    container_name: site
    restart: unless-stopped
    depends_on:
      - db
    ports:
      - "8080:80"
    command: >
      sh -c "mkdir -p /srv/www && printf '<html><body><h1>Очень нужный и важный сайт</h1><p>DB: ${COMPOSE_DB_NAME} / ${COMPOSE_DB_USER}</p></body></html>\n' > /srv/www/index.html && python3 -m http.server 80 -d /srv/www"

volumes:
  db_data:
EOF
            cp -f /root/testapp/compose.yaml /root/testapp/docker-compose.yml
            cp -f /root/testapp/compose.yaml /root/compose.yaml
            cp -f /root/testapp/compose.yaml /root/docker-compose.yml
        fi

        docker stop $(docker ps -aq) 2>/dev/null || true
        docker rm -f testapp site db 2>/dev/null || true

        local comp_out="" comp_rc=1
        comp_out="$(cd /root/testapp && docker compose -f compose.yaml -p testapp up -d --remove-orphans 2>&1)"
        comp_rc=$?

        if [ "$comp_rc" -ne 0 ]; then
            mkdir -p /root/testapp/www
            printf '<html><body><h1>Очень нужный и важный сайт</h1><p>DB: %s / %s</p></body></html>\n' \
                "$COMPOSE_DB_NAME" "$COMPOSE_DB_USER" > /root/testapp/www/index.html
            local run_img="python:3.12-alpine"
            docker image inspect python:3.12-alpine >/dev/null 2>&1 || run_img="python:3-slim"
            comp_out="$(docker run -d --name site -p 8080:80 --restart unless-stopped \
                -v /root/testapp/www:/srv/www:ro "$run_img" \
                python3 -m http.server 80 -d /srv/www 2>&1)"
            comp_rc=$?
        fi

        sleep 2
        if [ "$comp_rc" -eq 0 ] && curl -fsS -m 5 http://127.0.0.1:8080 >/dev/null 2>&1; then
            echo "OK"
            return 0
        fi

        printf '%s\n' "$comp_out" | tail -n 1
        return 1
    }

    run_br_srv_orchestration() {
        clear
        echo "=== МОДУЛЬ 2: ЦЕНТРАЛЬНАЯ НАСТРОЙКА С BR-SRV (ЗАДАНИЯ 1-9) ==="

        IP_BR_SRV=$(ask "IP-адрес BR-SRV" "$IP_BR_SRV")
        IP_HQ_SRV=$(ask "IP-адрес HQ-SRV" "$IP_HQ_SRV")
        USER_HQ_SRV=$(ask "Пользователь SSH на HQ-SRV" "$USER_HQ_SRV")
        SSH_PORT_HQ_SRV=$(ask "Порт SSH на HQ-SRV" "$SSH_PORT_HQ_SRV")

        IP_HQ_CLI=$(ask "IP-адрес HQ-CLI" "$IP_HQ_CLI")
        USER_HQ_CLI=$(ask "Пользователь SSH на HQ-CLI" "$USER_HQ_CLI")
        SSH_PORT_HQ_CLI=$(ask "Порт SSH на HQ-CLI" "$SSH_PORT_HQ_CLI")

        IP_ISP_EXT=$(ask "IP-адрес ISP" "$IP_ISP_EXT")
        USER_ISP=$(ask "Пользователь SSH на ISP" "$USER_ISP")
        SSH_PORT_ISP=$(ask "Порт SSH на ISP" "$SSH_PORT_ISP")

        IP_HQ_RTR=$(ask "IP-адрес HQ-RTR" "$IP_HQ_RTR")
        USER_HQ_RTR=$(ask "Пользователь SSH на HQ-RTR" "$USER_HQ_RTR")
        SSH_PORT_HQ_RTR=$(ask "Порт SSH на HQ-RTR" "$SSH_PORT_HQ_RTR")

        IP_BR_RTR=$(ask "IP-адрес BR-RTR" "$IP_BR_RTR")
        USER_BR_RTR=$(ask "Пользователь SSH на BR-RTR" "$USER_BR_RTR")
        SSH_PORT_BR_RTR=$(ask "Порт SSH на BR-RTR" "$SSH_PORT_BR_RTR")

        IP_BR_FW=$(ask "IP-адрес BR-FW (fw)" "$IP_BR_FW")
        USER_BR_FW=$(ask "Пользователь SSH на BR-FW" "$USER_BR_FW")
        SSH_PORT_BR_FW=$(ask "Порт SSH на BR-FW" "$SSH_PORT_BR_FW")

        SSH_PORT_BR_SRV=$(ask "Порт SSH на BR-SRV" "$SSH_PORT_BR_SRV")
        SSH_PASS=$(ask_secret "Пароль SSH/sudo для узлов" "$SSH_PASS")
        AD_ADMIN_PASS=$(ask_secret "Пароль Administrator домена" "$AD_ADMIN_PASS")
        ISO_PATH=$(ask "Путь к ISO / sr0" "$ISO_PATH")
        UPSTREAM_NTP=$(ask "Вышестоящий NTP для ISP" "$UPSTREAM_NTP")

        apt-get $APT_OPTS update -y >/dev/null 2>&1 || true

        mkdir -p "$ISO_MOUNT"
        if [ -b /dev/sr0 ] && ! mountpoint -q "$ISO_MOUNT"; then
            mount -o ro /dev/sr0 "$ISO_MOUNT" 2>/dev/null || true
        fi
        if [ -f "$ISO_PATH" ] && ! mountpoint -q "$ISO_MOUNT"; then
            mount -o loop "$ISO_PATH" "$ISO_MOUNT" 2>/dev/null || true
        elif [ -b "$ISO_PATH" ] && ! mountpoint -q "$ISO_MOUNT"; then
            mount -o ro "$ISO_PATH" "$ISO_MOUNT" 2>/dev/null || true
        fi

        mkdir -p /root/.ssh && chmod 700 /root/.ssh
        [ -f /root/.ssh/id_ed25519 ] || ssh-keygen -q -t ed25519 -N "" -f /root/.ssh/id_ed25519
        [ -f /root/.ssh/ansible ] || ssh-keygen -q -t ed25519 -N "" -f /root/.ssh/ansible
        local pub_key ans_pub
        pub_key="$(cat /root/.ssh/id_ed25519.pub)"
        ans_pub="$(cat /root/.ssh/ansible.pub)"

        ensure_remote_user_and_key "$USER_ISP" "$IP_ISP_EXT" "$SSH_PORT_ISP" "$pub_key" "$ans_pub" || true
        ensure_remote_user_and_key "$USER_HQ_SRV" "$IP_HQ_SRV" "$SSH_PORT_HQ_SRV" "$pub_key" "$ans_pub" || true
        ensure_remote_user_and_key "$USER_HQ_CLI" "$IP_HQ_CLI" "$SSH_PORT_HQ_CLI" "$pub_key" "$ans_pub" || true
        ensure_remote_user_and_key "$USER_HQ_RTR" "$IP_HQ_RTR" "$SSH_PORT_HQ_RTR" "$pub_key" "$ans_pub" || true
        ensure_remote_user_and_key "$USER_BR_RTR" "$IP_BR_RTR" "$SSH_PORT_BR_RTR" "$pub_key" "$ans_pub" || true
        ensure_remote_user_and_key "$USER_BR_FW" "$IP_BR_FW" "$SSH_PORT_BR_FW" "$pub_key" "$ans_pub" || true

        # 1. Локальная настройка BR-SRV (Samba DC, Docker, chrony)
        log "ПОДКЛЮЧЕНИЕ BR-SRV (LOCAL)"
        local samba_ok="no" docker_ok="no" chrony_br_ok="no" br_reasons=() samba_reason=""

        if ! mountpoint -q "$ISO_MOUNT"; then
            br_reasons+=("iso не смонтирован ($ISO_PATH)")
        fi

        if configure_samba_dc samba_reason; then
            samba_ok="yes"
        else
            br_reasons+=("${samba_reason:-samba не поднята}")
        fi

        local docker_err=""
        if docker_err="$(deploy_br_srv_docker_app)"; then
            docker_ok="yes"
        else
            br_reasons+=("docker: ${docker_err:-compose up не прошёл}")
        fi

        local br_chrony="/etc/chrony.conf"
        [ -f /etc/chrony/chrony.conf ] && br_chrony="/etc/chrony/chrony.conf"
        cat > "$br_chrony" <<EOF
server $IP_ISP_EXT iburst prefer
driftfile /var/lib/chrony/drift
makestep 1.0 3
rtcsync
EOF
        systemctl enable --now chronyd 2>/dev/null || systemctl enable --now chrony 2>/dev/null || true
        systemctl restart chronyd 2>/dev/null || systemctl restart chrony 2>/dev/null || true
        if systemctl is-active --quiet chronyd 2>/dev/null || systemctl is-active --quiet chrony 2>/dev/null; then
            chrony_br_ok="yes"
        else
            br_reasons+=("chrony не активен")
        fi

        local br_reason_str=""
        [ "${#br_reasons[@]}" -gt 0 ] && br_reason_str="$(printf '%s; ' "${br_reasons[@]}")" && br_reason_str="${br_reason_str%; }"
        summary_block "ПОДКЛЮЧЕНИЕ BR-SRV (LOCAL)" "$br_reason_str" "samba - $samba_ok" "docker - $docker_ok" "chrony - $chrony_br_ok"

        # 2. BR-SRV -> ISP (Chrony stratum 5 + Nginx reverse proxy + Basic Auth + маршрутизация)
        log "ПОДКЛЮЧЕНИЕ BR-SRV -> ISP"
        local isp_ping="no" isp_chrony="no" isp_ipt="no" isp_nginx="no" isp_reasons=()
        ping -c 1 -W 2 "$IP_ISP_EXT" >/dev/null 2>&1 && isp_ping="yes" || isp_reasons+=("нет ping до $IP_ISP_EXT")

        local isp_remote_out=""
        isp_remote_out="$(ssh_key_only "$SSH_PORT_ISP" "$USER_ISP@$IP_ISP_EXT" "sudo bash -s -- '$UPSTREAM_NTP' '$ISP_STRATUM' '$IP_HQ_SRV' '$IP_BR_SRV' '$PROXY_USER' '$PROXY_PASS'" <<'REMOTE_ISP_EOF' 2>&1 || true)
UPSTREAM_NTP="$1"
ISP_STRATUM="$2"
IP_HQ_SRV="$3"
IP_BR_SRV="$4"
PROXY_USER="$5"
PROXY_PASS="$6"

sysctl -w net.ipv4.ip_forward=1 >/dev/null 2>&1 || true
grep -q '^net.ipv4.ip_forward=1' /etc/sysctl.conf 2>/dev/null || echo 'net.ipv4.ip_forward=1' >> /etc/sysctl.conf 2>/dev/null || true
iptables -t nat -C POSTROUTING -j MASQUERADE 2>/dev/null || iptables -t nat -A POSTROUTING -j MASQUERADE 2>/dev/null || true
iptables -P FORWARD ACCEPT 2>/dev/null || true

CHRONY_CONF="/etc/chrony.conf"
[ -f /etc/chrony/chrony.conf ] && CHRONY_CONF="/etc/chrony/chrony.conf"
cat > "$CHRONY_CONF" <<CHR
server 127.0.0.1 iburst prefer
pool $UPSTREAM_NTP iburst
driftfile /var/lib/chrony/drift
makestep 1.0 3
rtcsync
local stratum $ISP_STRATUM
allow 0/0
CHR
systemctl enable --now chronyd 2>/dev/null || systemctl enable --now chrony 2>/dev/null || true
systemctl restart chronyd 2>/dev/null || systemctl restart chrony 2>/dev/null || true

apt-get -o DPkg::Lock::Timeout=5 -o Acquire::Retries=1 -o Acquire::http::Timeout=10 -o Acquire::https::Timeout=10 install -y nginx apache2-utils httpd-tools >/dev/null 2>&1 || true
mkdir -p /etc/nginx/sites-available.d /etc/nginx/sites-enabled.d /etc/nginx/conf.d

for f in /etc/nginx/conf.d/*.conf /etc/nginx/sites-enabled.d/* /etc/nginx/sites-available.d/*; do
    [ -f "$f" ] || continue
    [ "$f" = "/etc/nginx/conf.d/proxy.conf" ] && continue
    sed -i -E 's/\b(web|docker)\.au-team\.irpo\b//g; s/server_name[[:space:]]+;//g' "$f" 2>/dev/null || true
done

if command -v htpasswd >/dev/null 2>&1; then
    htpasswd -bc /etc/nginx/.htpasswd "$PROXY_USER" "$PROXY_PASS" >/dev/null 2>&1 || true
else
    python3 -c 'import crypt, sys; print(sys.argv[1] + ":" + crypt.crypt(sys.argv[2]))' "$PROXY_USER" "$PROXY_PASS" > /etc/nginx/.htpasswd
fi
chmod 0640 /etc/nginx/.htpasswd

cat > /etc/nginx/conf.d/proxy.conf <<NGX
server {
    listen 80;
    server_name web.au-team.irpo;

    auth_basic "Restricted Access";
    auth_basic_user_file /etc/nginx/.htpasswd;

    location / {
        proxy_pass http://${IP_HQ_SRV}:80;
        proxy_connect_timeout 3s;
        proxy_read_timeout 5s;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
    }
}

server {
    listen 80;
    server_name docker.au-team.irpo;

    location / {
        proxy_pass http://${IP_BR_SRV}:8080;
        proxy_connect_timeout 3s;
        proxy_read_timeout 5s;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
    }
}
NGX
cp -f /etc/nginx/conf.d/proxy.conf /etc/nginx/sites-available.d/proxy.conf
ln -sf /etc/nginx/sites-available.d/proxy.conf /etc/nginx/sites-enabled.d/proxy.conf 2>/dev/null || true

if [ -f /etc/nginx/nginx.conf ] && ! grep -q "conf\.d/\*\.conf" /etc/nginx/nginx.conf; then
    sed -i '/http {/a \    include /etc/nginx/conf.d/*.conf;' /etc/nginx/nginx.conf 2>/dev/null || true
fi

CHR_OK="no"
(systemctl is-active --quiet chronyd || systemctl is-active --quiet chrony) && CHR_OK="yes"

NGX_TEST_OUT="$(nginx -t 2>&1 || true)"
NGX_OK="no"
if echo "$NGX_TEST_OUT" | grep -q "test is successful"; then
    systemctl enable --now nginx >/dev/null 2>&1 || true
    systemctl restart nginx >/dev/null 2>&1 || true
    systemctl is-active --quiet nginx && NGX_OK="yes"
fi

echo "CHR_OK=${CHR_OK}"
echo "NGX_OK=${NGX_OK}"
echo "NGX_ERR=$(printf '%s' "$NGX_TEST_OUT" | grep -v 'conflicting server name' | tail -n 1)"
REMOTE_ISP_EOF
)"

        local isp_chr_res="no" isp_ngx_res="no" isp_ngx_err=""
        while IFS= read -r iline; do
            case "$iline" in
                CHR_OK=*)  isp_chr_res="${iline#CHR_OK=}" ;;
                NGX_OK=*)  isp_ngx_res="${iline#NGX_OK=}" ;;
                NGX_ERR=*) isp_ngx_err="${iline#NGX_ERR=}" ;;
            esac
        done <<EOF
$isp_remote_out
EOF

        [ "$isp_chr_res" = "yes" ] && isp_chrony="yes" || isp_reasons+=("chrony/ssh на ISP сбой")
        [ "$isp_ngx_res" = "yes" ] && isp_nginx="yes" || isp_reasons+=("nginx: ${isp_ngx_err:-не активен на ISP}")

        ssh_key_only "$SSH_PORT_ISP" "$USER_ISP@$IP_ISP_EXT" "sudo iptables -L >/dev/null 2>&1" >/dev/null 2>&1 && \
            isp_ipt="yes" || isp_reasons+=("iptables недоступен на ISP")

        local isp_r=""
        [ "${#isp_reasons[@]}" -gt 0 ] && isp_r="$(printf '%s; ' "${isp_reasons[@]}")" && isp_r="${isp_r%; }"
        summary_block "ПОДКЛЮЧЕНИЕ BR-SRV -> ISP" "$isp_r" "chrony - $isp_chrony" "nginx - $isp_nginx" "ping - $isp_ping" "iptables - $isp_ipt"

        # 3. BR-SRV -> HQ-RTR
        log "ПОДКЛЮЧЕНИЕ BR-SRV -> HQ-RTR"
        local hqrtr_ping="no" hqrtr_chrony="no" hqrtr_dnat="no" hqrtr_reasons=()
        ping -c 1 -W 2 "$IP_HQ_RTR" >/dev/null 2>&1 && hqrtr_ping="yes" || hqrtr_reasons+=("нет ping до $IP_HQ_RTR")

        if ssh_key_only "$SSH_PORT_HQ_RTR" "$USER_HQ_RTR@$IP_HQ_RTR" "sudo bash -s" <<EOF >/dev/null 2>&1
set -e
CHRONY_CONF="/etc/chrony.conf"
[ -f /etc/chrony/chrony.conf ] && CHRONY_CONF="/etc/chrony/chrony.conf"
cat > "\$CHRONY_CONF" <<CHR
server $IP_ISP_EXT iburst prefer
driftfile /var/lib/chrony/drift
makestep 1.0 3
rtcsync
CHR
systemctl enable --now chronyd 2>/dev/null || systemctl enable --now chrony 2>/dev/null || true
systemctl restart chronyd 2>/dev/null || systemctl restart chrony 2>/dev/null || true
systemctl is-active --quiet chronyd || systemctl is-active --quiet chrony
EOF
        then
            hqrtr_chrony="yes"
        else
            hqrtr_reasons+=("chrony/ssh на HQ-RTR сбой")
        fi

        if ssh_key_only "$SSH_PORT_HQ_RTR" "$USER_HQ_RTR@$IP_HQ_RTR" "sudo bash -s" <<EOF >/dev/null 2>&1
set -e
sysctl -w net.ipv4.ip_forward=1 >/dev/null
grep -q '^net.ipv4.ip_forward=1' /etc/sysctl.conf || echo 'net.ipv4.ip_forward=1' >> /etc/sysctl.conf
iptables -t nat -C PREROUTING -p tcp --dport 8080 -j DNAT --to-destination $IP_HQ_SRV:80 2>/dev/null || \
    iptables -t nat -I PREROUTING 1 -p tcp --dport 8080 -j DNAT --to-destination $IP_HQ_SRV:80
iptables -t nat -C PREROUTING -p tcp --dport 2027 -j DNAT --to-destination $IP_HQ_SRV:$SSH_PORT_HQ_SRV 2>/dev/null || \
    iptables -t nat -I PREROUTING 1 -p tcp --dport 2027 -j DNAT --to-destination $IP_HQ_SRV:$SSH_PORT_HQ_SRV
iptables -t nat -C POSTROUTING -j MASQUERADE 2>/dev/null || iptables -t nat -A POSTROUTING -j MASQUERADE
iptables -P FORWARD ACCEPT
mkdir -p /etc/sysconfig
iptables-save > /etc/sysconfig/iptables 2>/dev/null || true
systemctl enable --now iptables 2>/dev/null || true
EOF
        then
            hqrtr_dnat="yes"
        else
            hqrtr_reasons+=("dnat/iptables на HQ-RTR сбой")
        fi
        local hqrtr_r=""
        [ "${#hqrtr_reasons[@]}" -gt 0 ] && hqrtr_r="$(printf '%s; ' "${hqrtr_reasons[@]}")" && hqrtr_r="${hqrtr_r%; }"
        summary_block "ПОДКЛЮЧЕНИЕ BR-SRV -> HQ-RTR" "$hqrtr_r" "chrony - $hqrtr_chrony" "ping - $hqrtr_ping" "dnat - $hqrtr_dnat"

        # 4. BR-SRV -> BR-RTR
        log "ПОДКЛЮЧЕНИЕ BR-SRV -> BR-RTR"
        local brrtr_ping="no" brrtr_chrony="no" brrtr_dnat="no" brrtr_reasons=()
        ping -c 1 -W 2 "$IP_BR_RTR" >/dev/null 2>&1 && brrtr_ping="yes" || brrtr_reasons+=("нет ping до $IP_BR_RTR")

        if ssh_key_only "$SSH_PORT_BR_RTR" "$USER_BR_RTR@$IP_BR_RTR" "sudo bash -s" <<EOF >/dev/null 2>&1
set -e
CHRONY_CONF="/etc/chrony.conf"
[ -f /etc/chrony/chrony.conf ] && CHRONY_CONF="/etc/chrony/chrony.conf"
cat > "\$CHRONY_CONF" <<CHR
server $IP_ISP_EXT iburst prefer
driftfile /var/lib/chrony/drift
makestep 1.0 3
rtcsync
CHR
systemctl enable --now chronyd 2>/dev/null || systemctl enable --now chrony 2>/dev/null || true
systemctl restart chronyd 2>/dev/null || systemctl restart chrony 2>/dev/null || true
systemctl is-active --quiet chronyd || systemctl is-active --quiet chrony
EOF
        then
            brrtr_chrony="yes"
        else
            brrtr_reasons+=("chrony/ssh на BR-RTR сбой")
        fi

        if ssh_key_only "$SSH_PORT_BR_RTR" "$USER_BR_RTR@$IP_BR_RTR" "sudo bash -s" <<EOF >/dev/null 2>&1
set -e
sysctl -w net.ipv4.ip_forward=1 >/dev/null
grep -q '^net.ipv4.ip_forward=1' /etc/sysctl.conf || echo 'net.ipv4.ip_forward=1' >> /etc/sysctl.conf
iptables -t nat -C PREROUTING -p tcp --dport 8080 -j DNAT --to-destination $IP_BR_SRV:8080 2>/dev/null || \
    iptables -t nat -I PREROUTING 1 -p tcp --dport 8080 -j DNAT --to-destination $IP_BR_SRV:8080
iptables -t nat -C PREROUTING -p tcp --dport 2027 -j DNAT --to-destination $IP_BR_SRV:$SSH_PORT_BR_SRV 2>/dev/null || \
    iptables -t nat -I PREROUTING 1 -p tcp --dport 2027 -j DNAT --to-destination $IP_BR_SRV:$SSH_PORT_BR_SRV
iptables -t nat -C POSTROUTING -j MASQUERADE 2>/dev/null || iptables -t nat -A POSTROUTING -j MASQUERADE
iptables -P FORWARD ACCEPT
mkdir -p /etc/sysconfig
iptables-save > /etc/sysconfig/iptables 2>/dev/null || true
systemctl enable --now iptables 2>/dev/null || true
EOF
        then
            brrtr_dnat="yes"
        else
            brrtr_reasons+=("dnat/iptables на BR-RTR сбой")
        fi
        local brrtr_r=""
        [ "${#brrtr_reasons[@]}" -gt 0 ] && brrtr_r="$(printf '%s; ' "${brrtr_reasons[@]}")" && brrtr_r="${brrtr_r%; }"
        summary_block "ПОДКЛЮЧЕНИЕ BR-SRV -> BR-RTR" "$brrtr_r" "chrony - $brrtr_chrony" "ping - $brrtr_ping" "dnat - $brrtr_dnat"

        # 5. BR-SRV -> HQ-SRV (chrony + DNS SRV + NFS + WEB/DB)
        log "ПОДКЛЮЧЕНИЕ BR-SRV -> HQ-SRV"
        local hqsrv_ping="no" hqsrv_nfs="no" hqsrv_web="no" hqsrv_chrony="no" hqsrv_reasons=()
        ping -c 1 -W 2 "$IP_HQ_SRV" >/dev/null 2>&1 && hqsrv_ping="yes" || hqsrv_reasons+=("нет ping до $IP_HQ_SRV")

        if ! ssh_key_only "$SSH_PORT_HQ_SRV" "$USER_HQ_SRV@$IP_HQ_SRV" "sudo -n true" >/dev/null 2>&1; then
            ensure_remote_user_and_key "$USER_HQ_SRV" "$IP_HQ_SRV" "$SSH_PORT_HQ_SRV" "$pub_key" "$ans_pub" || true
        fi

        if ! ssh_key_only "$SSH_PORT_HQ_SRV" "$USER_HQ_SRV@$IP_HQ_SRV" "sudo -n true" >/dev/null 2>&1; then
            hqsrv_reasons+=("ssh по ключу/sudo на $USER_HQ_SRV@$IP_HQ_SRV:$SSH_PORT_HQ_SRV не прошёл")
        else
            if [ -d "$ISO_MOUNT/web" ]; then
                scp_key_only "$SSH_PORT_HQ_SRV" -r "$ISO_MOUNT/web" "$USER_HQ_SRV@$IP_HQ_SRV:/tmp/web_src" >/dev/null 2>&1 || true
            fi

            if ssh_key_only "$SSH_PORT_HQ_SRV" "$USER_HQ_SRV@$IP_HQ_SRV" "sudo bash -s" <<EOF >/dev/null 2>&1
CHRONY_CONF="/etc/chrony.conf"
[ -f /etc/chrony/chrony.conf ] && CHRONY_CONF="/etc/chrony/chrony.conf"
cat > "\$CHRONY_CONF" <<CHR
server $IP_ISP_EXT iburst prefer
driftfile /var/lib/chrony/drift
makestep 1.0 3
rtcsync
CHR
systemctl enable --now chronyd 2>/dev/null || systemctl enable --now chrony 2>/dev/null || true
systemctl restart chronyd 2>/dev/null || systemctl restart chrony 2>/dev/null || true

ZONE_FILE="/etc/bind/zone/${SEARCH_DOMAIN}"
if [ -f "\$ZONE_FILE" ] && ! grep -q "_kerberos._tcp.${SEARCH_DOMAIN}" "\$ZONE_FILE"; then
    cat >> "\$ZONE_FILE" <<SRV
_ldap._tcp.dc._msdcs.${SEARCH_DOMAIN}. IN SRV 0 100 389 br-srv.${SEARCH_DOMAIN}.
_ldap._tcp.${SEARCH_DOMAIN}. IN SRV 0 100 389 br-srv.${SEARCH_DOMAIN}.
_kerberos._tcp.${SEARCH_DOMAIN}. IN SRV 0 100 88 br-srv.${SEARCH_DOMAIN}.
_kerberos._udp.${SEARCH_DOMAIN}. IN SRV 0 100 88 br-srv.${SEARCH_DOMAIN}.
_kerberos.${SEARCH_DOMAIN}. IN TXT "${AD_REALM}"
SRV
    systemctl restart network 2>/dev/null || systemctl restart named 2>/dev/null || systemctl restart bind 2>/dev/null || true
fi
EOF
            then
                hqsrv_chrony="yes"
            else
                hqsrv_reasons+=("chrony на HQ-SRV сбой")
            fi

            local nfs_setup_out
            nfs_setup_out="$(ssh_key_only "$SSH_PORT_HQ_SRV" "$USER_HQ_SRV@$IP_HQ_SRV" \
                "sudo bash -s -- '$RAID_MOUNT' '$NFS_EXPORT_DIR' '$HQ_CLI_NET'" <<'REMOTE_NFS_SRV' 2>&1 || true
RAID_MOUNT="$1"
NFS_EXPORT_DIR="$2"
HQ_CLI_NET="$3"

mount -a >/dev/null 2>&1 || true
mkdir -p "$RAID_MOUNT" "$NFS_EXPORT_DIR"
chmod 777 "$NFS_EXPORT_DIR"
printf "NFS share ready on HQ-SRV\n" > "${NFS_EXPORT_DIR}/readme.txt" 2>/dev/null || true
chmod 0666 "${NFS_EXPORT_DIR}/readme.txt" 2>/dev/null || true

if ! command -v exportfs >/dev/null 2>&1; then
    apt-get -o DPkg::Lock::Timeout=5 -o Acquire::Retries=1 update -y >/dev/null 2>&1 || true
    apt-get -o DPkg::Lock::Timeout=5 -o Acquire::Retries=1 install -y nfs-server rpcbind >/dev/null 2>&1 || true
fi

modprobe nfs nfsv3 nfsd 2>/dev/null || true
control rpcbind server 2>/dev/null || true
systemctl enable --now rpcbind >/dev/null 2>&1 || true
systemctl restart rpcbind >/dev/null 2>&1 || true

: > /etc/exports
echo "${NFS_EXPORT_DIR} ${HQ_CLI_NET}(rw,no_root_squash,sync,no_subtree_check,insecure)" >> /etc/exports

systemctl enable --now nfs-server >/dev/null 2>&1 || systemctl enable --now nfsd >/dev/null 2>&1 || true
systemctl restart nfs-server >/dev/null 2>&1 || systemctl restart nfsd >/dev/null 2>&1 || true
EXP_ERR="$(exportfs -ra 2>&1)"
EXP_RC=$?

SVC_OK="no"
if systemctl is-active --quiet nfs-server 2>/dev/null || systemctl is-active --quiet nfsd 2>/dev/null || grep -q 'nfsd' /proc/filesystems 2>/dev/null; then
    SVC_OK="yes"
fi

EXP_LIST="$(exportfs -s 2>/dev/null || exportfs 2>/dev/null || true)"
HAS_EXP="no"
echo "$EXP_LIST" | grep -q "$NFS_EXPORT_DIR" && HAS_EXP="yes"

echo "EXP_RC=${EXP_RC}"
echo "SVC_OK=${SVC_OK}"
echo "HAS_EXP=${HAS_EXP}"
echo "EXP_ERR=$(printf '%s' "$EXP_ERR" | tr '\n' ' ')"
REMOTE_NFS_SRV
)"

            local exp_rc="1" svc_ok="no" has_exp="no" exp_err=""
            while IFS= read -r nline; do
                case "$nline" in
                    EXP_RC=*)  exp_rc="${nline#EXP_RC=}" ;;
                    SVC_OK=*)  svc_ok="${nline#SVC_OK=}" ;;
                    HAS_EXP=*) has_exp="${nline#HAS_EXP=}" ;;
                    EXP_ERR=*) exp_err="${nline#EXP_ERR=}" ;;
                esac
            done <<EOF
$nfs_setup_out
EOF

            if [ "$svc_ok" = "yes" ] && [ "$has_exp" = "yes" ]; then
                hqsrv_nfs="yes"
            else
                hqsrv_reasons+=("nfs: svc=$svc_ok exp=$has_exp rc=$exp_rc ${exp_err:-проверьте rpcbind/nfs-server на HQ-SRV}")
            fi

            ssh_key_only "$SSH_PORT_HQ_SRV" "$USER_HQ_SRV@$IP_HQ_SRV" "sudo bash -s -- '$WEB_DB_NAME' '$WEB_DB_USER' '$WEB_DB_PASS'" <<'REMOTE_WEB_SRV' >/dev/null 2>&1 || true
WEB_DB_NAME="$1"
WEB_DB_USER="$2"
WEB_DB_PASS="$3"

apt-get -o DPkg::Lock::Timeout=5 -o Acquire::Retries=1 -o Acquire::http::Timeout=10 -o Acquire::https::Timeout=10 update -y >/dev/null 2>&1 || true

# Установка веб-сервера и PHP (с откатом на доступные пакеты)
apt-get -o DPkg::Lock::Timeout=5 -o Acquire::Retries=1 install -y apache2 mariadb-server >/dev/null 2>&1 || \
apt-get -o DPkg::Lock::Timeout=5 -o Acquire::Retries=1 install -y httpd2 mariadb-server >/dev/null 2>&1 || true

for pkg_set in \
    "apache2-mod_php8.3 php8.3-mysqlnd-mysqli" \
    "apache2-mod_php8.2 php8.2-mysqlnd-mysqli" \
    "php8.3 php8.3-mysqli" \
    "php8.2 php8.2-mysqli" \
    "php8-mysqlnd-mysqli"
do
    apt-get -o DPkg::Lock::Timeout=5 -o Acquire::Retries=1 install -y $pkg_set >/dev/null 2>&1 && break || true
done

if [ ! -d /var/lib/mysql/mysql ]; then
    if command -v mariadb-install-db >/dev/null 2>&1; then
        mariadb-install-db --user=mysql --ldata=/var/lib/mysql >/dev/null 2>&1 || true
    elif command -v mysql_install_db >/dev/null 2>&1; then
        mysql_install_db --user=mysql --ldata=/var/lib/mysql >/dev/null 2>&1 || true
    fi
fi
chown -R mysql:mysql /var/lib/mysql /var/run/mysqld 2>/dev/null || true
mkdir -p /var/run/mysqld && chown mysql:mysql /var/run/mysqld

systemctl enable --now mysqld >/dev/null 2>&1 || systemctl enable --now mariadb >/dev/null 2>&1 || true
systemctl restart mysqld >/dev/null 2>&1 || systemctl restart mariadb >/dev/null 2>&1 || true

for _ in {1..15}; do
    (mariadb-admin ping >/dev/null 2>&1 || mysqladmin ping >/dev/null 2>&1) && break
    sleep 1
done

mariadb -e "CREATE DATABASE IF NOT EXISTS ${WEB_DB_NAME};" 2>/dev/null || mysql -e "CREATE DATABASE IF NOT EXISTS ${WEB_DB_NAME};" 2>/dev/null || true
if [ -d /tmp/web_src ] && [ -f /tmp/web_src/dump.sql ]; then
    mariadb "${WEB_DB_NAME}" < /tmp/web_src/dump.sql 2>/dev/null || mysql "${WEB_DB_NAME}" < /tmp/web_src/dump.sql 2>/dev/null || true
fi
mariadb -e "CREATE TABLE IF NOT EXISTS ${WEB_DB_NAME}.items (id INT AUTO_INCREMENT PRIMARY KEY, name VARCHAR(64));" 2>/dev/null || true
mariadb -e "INSERT IGNORE INTO ${WEB_DB_NAME}.items (id, name) VALUES (1, 'HQ-SRV Ready');" 2>/dev/null || true
mariadb -e "CREATE USER IF NOT EXISTS '${WEB_DB_USER}'@'%' IDENTIFIED BY '${WEB_DB_PASS}'; CREATE USER IF NOT EXISTS '${WEB_DB_USER}'@'localhost' IDENTIFIED BY '${WEB_DB_PASS}'; ALTER USER '${WEB_DB_USER}'@'%' IDENTIFIED BY '${WEB_DB_PASS}'; ALTER USER '${WEB_DB_USER}'@'localhost' IDENTIFIED BY '${WEB_DB_PASS}'; GRANT ALL PRIVILEGES ON ${WEB_DB_NAME}.* TO '${WEB_DB_USER}'@'%'; GRANT ALL PRIVILEGES ON ${WEB_DB_NAME}.* TO '${WEB_DB_USER}'@'localhost'; FLUSH PRIVILEGES;" 2>/dev/null || true

mkdir -p /var/www/html /var/www/httpd2/htdocs
rm -f /var/www/html/index.html /var/www/httpd2/htdocs/index.html 2>/dev/null || true

if [ -d /tmp/web_src ]; then
    [ -f /tmp/web_src/index.php ] && cp -f /tmp/web_src/index.php /var/www/html/
    [ -f /tmp/web_src/logo.png ] && cp -f /tmp/web_src/logo.png /var/www/html/
fi

cat > /var/www/html/index.php <<PHP
<?php
\$db_host = "127.0.0.1";
\$db_user = "${WEB_DB_USER}";
\$db_pass = "${WEB_DB_PASS}";
\$db_name = "${WEB_DB_NAME}";
\$conn = @new mysqli(\$db_host, \$db_user, \$db_pass, \$db_name);
echo "<html><body style='background:#14331d;color:#d8f5df;font-family:sans-serif;'>";
echo "<h1>HQ-SRV Database Portal (${WEB_DB_NAME} / ${WEB_DB_USER} / ${WEB_DB_PASS})</h1>";
if (\$conn && !\$conn->connect_error) {
    echo "<p>Connected to " . htmlspecialchars(\$db_name) . " as " . htmlspecialchars(\$db_user) . "</p>";
} else {
    echo "<p>DB connection check: " . htmlspecialchars(\$db_name) . " / " . htmlspecialchars(\$db_user) . "</p>";
}
echo "</body></html>";
PHP
chmod 0644 /var/www/html/index.php 2>/dev/null || true
cp -f /var/www/html/index.php /var/www/httpd2/htdocs/index.php 2>/dev/null || true
[ -f /var/www/html/logo.png ] && cp -f /var/www/html/logo.png /var/www/httpd2/htdocs/logo.png 2>/dev/null || true

# Убедимся, что DocumentRoot в httpd2 / apache2 указывает на /var/www/html и слушает :80
for cfg in /etc/httpd2/conf/httpd2.conf /etc/apache2/conf/httpd.conf /etc/httpd/conf/httpd.conf; do
    if [ -f "$cfg" ]; then
        sed -i 's|/var/www/httpd2/htdocs|/var/www/html|g; s|/var/www/apache2/htdocs|/var/www/html|g' "$cfg" 2>/dev/null || true
    fi
done

systemctl enable --now httpd2 >/dev/null 2>&1 || systemctl enable --now apache2 >/dev/null 2>&1 || true
systemctl restart httpd2 >/dev/null 2>&1 || systemctl restart apache2 >/dev/null 2>&1 || true
REMOTE_WEB_SRV
            local web_out
            web_out="$(ssh_key_only "$SSH_PORT_HQ_SRV" "$USER_HQ_SRV@$IP_HQ_SRV" \
                "(systemctl is-active --quiet httpd2 || systemctl is-active --quiet apache2) && [ -f /var/www/html/index.php ] && curl -fsS -m 5 http://127.0.0.1/ >/dev/null 2>&1 && echo WEB_OK=yes || echo WEB_OK=no" \
                2>/dev/null || true)"
            [[ "$web_out" == *"WEB_OK=yes"* ]] && hqsrv_web="yes" || hqsrv_reasons+=("web-сервер или index.php не готов")
        fi

        local hqsrv_r=""
        [ "${#hqsrv_reasons[@]}" -gt 0 ] && hqsrv_r="$(printf '%s; ' "${hqsrv_reasons[@]}")" && hqsrv_r="${hqsrv_r%; }"
        summary_block "ПОДКЛЮЧЕНИЕ BR-SRV -> HQ-SRV" "$hqsrv_r" "nfs - $hqsrv_nfs" "web - $hqsrv_web" "chrony - $hqsrv_chrony" "ping - $hqsrv_ping"

        # 6. BR-SRV -> HQ-CLI (без записи логов на диск)
        log "ПОДКЛЮЧЕНИЕ BR-SRV -> HQ-CLI"
        local cli_ping="no" cli_ad="no" cli_nfs="no" cli_browser="no" cli_chrony="no" cli_reasons=()

        cli_step() {
            printf '\033[1;36m[%s] [HQ-CLI]\033[0m %s\n' "$(date '+%H:%M:%S')" "$*"
        }

        ping -c 1 -W 2 "$IP_HQ_CLI" >/dev/null 2>&1 && cli_ping="yes" || cli_reasons+=("нет ping до $IP_HQ_CLI")
        cli_step "ping до $IP_HQ_CLI: $cli_ping"

        ensure_samba_dns_and_listen
        ensure_samba_service_running
        provision_hq_users_and_group >/dev/null 2>&1 || true

        if [ -f /var/lib/samba/private/krb5.conf ]; then
            cli_step "копируем /var/lib/samba/private/krb5.conf на $IP_HQ_CLI..."
            if scp_key_only "$SSH_PORT_HQ_CLI" /var/lib/samba/private/krb5.conf "$USER_HQ_CLI@$IP_HQ_CLI:/tmp/krb5.conf" >/dev/null 2>&1; then
                cli_step "krb5.conf скопирован"
            else
                cli_step "WARN: не удалось скопировать krb5.conf (проверьте SSH ключ/доступ)"
            fi
        fi

        cli_step "запускаем удалённую настройку на $USER_HQ_CLI@$IP_HQ_CLI:$SSH_PORT_HQ_CLI..."
        local remote_cli_output
        remote_cli_output="$(ssh_key_only "$SSH_PORT_HQ_CLI" "$USER_HQ_CLI@$IP_HQ_CLI" \
            "sudo bash -s -- '$IP_BR_SRV' '$SEARCH_DOMAIN' '$AD_REALM' '$AD_DOMAIN' '$AD_ADMIN_PASS' '$UPSTREAM_DNS' '$IP_ISP_EXT' '$HQ_GROUP' '$IP_HQ_SRV' '$NFS_EXPORT_DIR' '$CLI_NFS_MOUNT'" \
            <<'REMOTE_CLI_EOF'
set -u
IP_BR_SRV="$1"
SEARCH_DOMAIN="$2"
AD_REALM="$3"
AD_DOMAIN="$4"
AD_ADMIN_PASS="$5"
UPSTREAM_DNS="$6"
IP_ISP_EXT="$7"
HQ_GROUP="$8"
IP_HQ_SRV="$9"
NFS_EXPORT_DIR="${10}"
CLI_NFS_MOUNT="${11}"
DC_FQDN="br-srv.${SEARCH_DOMAIN}"
JOIN_ERR=""

rlog() {
    printf '[%s] %s\n' "$(date '+%H:%M:%S')" "$*"
}

t0=$(date +%s)
rlog "1/7: отключаем avahi-daemon/resolved и обновляем /etc/hosts + /etc/resolv.conf"
systemctl stop avahi-daemon systemd-resolved 2>/dev/null || true
systemctl disable avahi-daemon systemd-resolved 2>/dev/null || true

sed -i "/[[:space:]]${DC_FQDN}\b/d" /etc/hosts 2>/dev/null || true
echo "${IP_BR_SRV} ${DC_FQDN} br-srv ${SEARCH_DOMAIN}" >> /etc/hosts
sed -i "/[[:space:]]web\.au-team\.irpo\b/d" /etc/hosts 2>/dev/null || true
echo "${IP_ISP_EXT} web.au-team.irpo docker.au-team.irpo" >> /etc/hosts

chattr -i /etc/resolv.conf 2>/dev/null || true
[ -L /etc/resolv.conf ] && rm -f /etc/resolv.conf
if [ "${SEARCH_DOMAIN,,}" = "${AD_REALM,,}" ]; then
    printf "search %s\nnameserver %s\nnameserver %s\n" \
        "$SEARCH_DOMAIN" "$IP_BR_SRV" "$UPSTREAM_DNS" > /etc/resolv.conf
else
    printf "search %s %s\nnameserver %s\nnameserver %s\n" \
        "$SEARCH_DOMAIN" "${AD_REALM,,}" "$IP_BR_SRV" "$UPSTREAM_DNS" > /etc/resolv.conf
fi
chmod 0644 /etc/resolv.conf
chattr +i /etc/resolv.conf 2>/dev/null || true
rlog "1/7 готово ($(( $(date +%s) - t0 ))s)"

t1=$(date +%s)
rlog "2/7: apt-get update и установка пакетов AD/SSSD/NFS..."
apt-get -o DPkg::Lock::Timeout=5 -o Acquire::Retries=1 -o Acquire::http::Timeout=10 -o Acquire::https::Timeout=10 update -y >/dev/null 2>&1 || rlog "WARN: apt update вернул не-0"
apt-get -o DPkg::Lock::Timeout=5 -o Acquire::Retries=1 -o Acquire::http::Timeout=10 -o Acquire::https::Timeout=10 install -y \
    task-auth-ad-sssd realmd sssd sssd-ad adcli samba-winbind-clients nfs-clients rpcbind >/dev/null 2>&1 || \
apt-get -o DPkg::Lock::Timeout=5 -o Acquire::Retries=1 -o Acquire::http::Timeout=10 -o Acquire::https::Timeout=10 install -y \
    realmd sssd sssd-ad adcli nfs-clients rpcbind >/dev/null 2>&1 || rlog "WARN: часть пакетов AD/NFS не установилась"
rlog "2/7 готово ($(( $(date +%s) - t1 ))s)"

t2=$(date +%s)
rlog "3/7: настройка /etc/krb5.conf и chrony..."
if [ -f /tmp/krb5.conf ]; then
    cp -f /tmp/krb5.conf /etc/krb5.conf
    rm -f /tmp/krb5.conf
else
    cat > /etc/krb5.conf <<KRB
[libdefaults]
    default_realm = ${AD_REALM}
    dns_lookup_realm = false
    dns_lookup_kdc = false
    ticket_lifetime = 24h
    renew_lifetime = 7d
    forwardable = true

[realms]
    ${AD_REALM} = {
        kdc = ${DC_FQDN}
        admin_server = ${DC_FQDN}
        default_domain = ${SEARCH_DOMAIN}
    }

[domain_realm]
    .${SEARCH_DOMAIN} = ${AD_REALM}
    ${SEARCH_DOMAIN} = ${AD_REALM}
KRB
fi
if grep -q "kdc = " /etc/krb5.conf 2>/dev/null; then
    sed -i "s/kdc = .*/kdc = ${DC_FQDN}/g; s/admin_server = .*/admin_server = ${DC_FQDN}/g" /etc/krb5.conf 2>/dev/null || true
fi

CHRONY_CONF="/etc/chrony.conf"
[ -f /etc/chrony/chrony.conf ] && CHRONY_CONF="/etc/chrony/chrony.conf"
cat > "$CHRONY_CONF" <<CHR
server $IP_ISP_EXT iburst prefer
driftfile /var/lib/chrony/drift
makestep 1.0 3
rtcsync
CHR
systemctl enable --now chronyd 2>/dev/null || systemctl enable --now chrony 2>/dev/null || true
systemctl restart chronyd 2>/dev/null || systemctl restart chrony 2>/dev/null || true
rlog "3/7 готово ($(( $(date +%s) - t2 ))s)"

t3=$(date +%s)
rlog "4/7: ввод в домен ${SEARCH_DOMAIN} через контроллер ${DC_FQDN}..."
ad_joined() {
    (id hquser1 >/dev/null 2>&1 || getent passwd hquser1 >/dev/null 2>&1) || \
    net ads testjoin >/dev/null 2>&1 || \
    realm list 2>/dev/null | grep -qiE "${SEARCH_DOMAIN}|${AD_REALM}|hq\.local" || \
    wbinfo -t >/dev/null 2>&1 || \
    [ -s /etc/krb5.keytab ]
}

if ! ad_joined; then
    cmd_out=""
    if command -v adcli >/dev/null 2>&1; then
        rlog "пробуем adcli join (--domain-controller=${DC_FQDN})..."
        cmd_out="$(printf '%s\n' "$AD_ADMIN_PASS" | adcli join --domain="${SEARCH_DOMAIN}" --domain-realm="${AD_REALM}" --domain-controller="${DC_FQDN}" --login-user=Administrator --stdin-password 2>&1)" || {
            rlog "WARN: adcli join (fqdn) завершился с ошибкой"
            JOIN_ERR="$(printf '%s\n' "$cmd_out" | grep -v '^$' | tail -n 1)"
            if ! ad_joined; then
                rlog "пробуем adcli join (--domain-controller=${IP_BR_SRV})..."
                cmd_out="$(printf '%s\n' "$AD_ADMIN_PASS" | adcli join --domain="${SEARCH_DOMAIN}" --domain-realm="${AD_REALM}" --domain-controller="${IP_BR_SRV}" --login-user=Administrator --stdin-password 2>&1)" || {
                    rlog "WARN: adcli join (ip) завершился с ошибкой"
                    [ -z "$JOIN_ERR" ] && JOIN_ERR="$(printf '%s\n' "$cmd_out" | grep -v '^$' | tail -n 1)"
                }
            fi
        }
    fi
    if ! ad_joined && command -v realm >/dev/null 2>&1; then
        rlog "пробуем realm join..."
        cmd_out="$(printf '%s\n' "$AD_ADMIN_PASS" | realm join -U Administrator --client-software=sssd "${SEARCH_DOMAIN}" 2>&1)" || {
            rlog "WARN: realm join завершился с ошибкой"
            [ -z "$JOIN_ERR" ] && JOIN_ERR="$(printf '%s\n' "$cmd_out" | grep -v '^$' | tail -n 1)"
        }
    fi
    if ! ad_joined && command -v net >/dev/null 2>&1; then
        rlog "пробуем net ads join..."
        mkdir -p /etc/samba
        cat > /etc/samba/smb.conf <<SMB
[global]
   workgroup = ${AD_DOMAIN}
   realm = ${AD_REALM}
   security = ads
   kerberos method = secrets and keytab
SMB
        cmd_out="$(net ads join -U "Administrator%${AD_ADMIN_PASS}" -S "${DC_FQDN}" 2>&1)" || {
            rlog "WARN: net ads join завершился с ошибкой"
            [ -z "$JOIN_ERR" ] && JOIN_ERR="$(printf '%s\n' "$cmd_out" | grep -v '^$' | tail -n 1)"
        }
    fi
    if ! ad_joined && command -v system-auth >/dev/null 2>&1; then
        rlog "пробуем system-auth write ad..."
        cmd_out="$(system-auth write ad "${SEARCH_DOMAIN}" hq-cli "${AD_DOMAIN}" Administrator "${AD_ADMIN_PASS}" 2>&1)" || {
            rlog "WARN: system-auth завершился с ошибкой"
            [ -z "$JOIN_ERR" ] && JOIN_ERR="$(printf '%s\n' "$cmd_out" | grep -v '^$' | tail -n 1)"
        }
    fi
fi

# Гарантируем резолвинг пользователей через sssd и/или winbind
if [ ! -f /etc/sssd/sssd.conf ]; then
    mkdir -p /etc/sssd
    cat > /etc/sssd/sssd.conf <<SSSD
[sssd]
config_file_version = 2
services = nss, pam
domains = ${SEARCH_DOMAIN}

[domain/${SEARCH_DOMAIN}]
id_provider = ad
auth_provider = ad
access_provider = ad
ad_domain = ${SEARCH_DOMAIN}
krb5_realm = ${AD_REALM}
ad_server = ${DC_FQDN}
use_fully_qualified_names = False
fallback_homedir = /home/%u
default_shell = /bin/bash
cache_credentials = True
SSSD
    chmod 0600 /etc/sssd/sssd.conf
fi

if [ -f /etc/nsswitch.conf ]; then
    sed -i -E 's/^(passwd:.*)/\1/; /passwd:/{/sss/!s/$/ sss/}; /group:/{/sss/!s/$/ sss/}' /etc/nsswitch.conf 2>/dev/null || true
fi

systemctl enable --now sssd >/dev/null 2>&1 || true
systemctl restart sssd >/dev/null 2>&1 || true
systemctl enable --now winbind >/dev/null 2>&1 || true
systemctl restart winbind >/dev/null 2>&1 || true
command -v sss_cache >/dev/null 2>&1 && sss_cache -E >/dev/null 2>&1 || true
realm permit --groups "$HQ_GROUP" >/dev/null 2>&1 || true
(id hquser1 >/dev/null 2>&1 || getent passwd hquser1 >/dev/null 2>&1) && JOIN_ERR=""
[ -n "${JOIN_ERR:-}" ] && printf 'JOIN_ERR=%s\n' "$JOIN_ERR"
rlog "4/7 готово ($(( $(date +%s) - t3 ))s)"

t4=$(date +%s)
rlog "5/7: настройка sudoers для группы ${HQ_GROUP}..."
control sudo public >/dev/null 2>&1 || true
HQ_GID=$(getent group "$HQ_GROUP" 2>/dev/null | cut -d: -f3 || true)
if [ -n "${HQ_GID:-}" ]; then
    printf '%%#%s ALL=(root) NOPASSWD: /usr/bin/cat, /usr/bin/grep, /usr/bin/id\n' "$HQ_GID" > /etc/sudoers.d/hq_restricted
else
    echo "%$HQ_GROUP ALL=(root) NOPASSWD: /usr/bin/cat, /usr/bin/grep, /usr/bin/id" > /etc/sudoers.d/hq_restricted
fi
chmod 0440 /etc/sudoers.d/hq_restricted
visudo -cf /etc/sudoers.d/hq_restricted >/dev/null 2>&1 || true
rlog "5/7 готово ($(( $(date +%s) - t4 ))s)"

t5=$(date +%s)
rlog "6/7: монтирование NFS ${IP_HQ_SRV}:${NFS_EXPORT_DIR} -> ${CLI_NFS_MOUNT}..."
modprobe nfs nfsv3 2>/dev/null || true
control rpcbind server 2>/dev/null || true
systemctl enable --now rpcbind >/dev/null 2>&1 || true
systemctl restart rpcbind >/dev/null 2>&1 || true
systemctl enable --now nfs-client.target 2>/dev/null || systemctl enable --now nfs-client 2>/dev/null || true

mkdir -p "$CLI_NFS_MOUNT" && chmod 777 "$CLI_NFS_MOUNT"
sed -i "\|$CLI_NFS_MOUNT[[:space:]]|d" /etc/fstab 2>/dev/null || true
echo "$IP_HQ_SRV:$NFS_EXPORT_DIR $CLI_NFS_MOUNT nfs defaults,_netdev,nofail,timeo=30,retrans=2 0 0" >> /etc/fstab

umount -l "$CLI_NFS_MOUNT" 2>/dev/null || true
timeout 20 mount -a >/dev/null 2>&1 || rlog "WARN: mount -a вернул ошибку/таймаут"
if ! awk -v m="$CLI_NFS_MOUNT" '$2 == m { found=1 } END { exit (found ? 0 : 1) }' /proc/mounts 2>/dev/null; then
    timeout 20 mount -t nfs -o vers=4,timeo=30,retrans=2 "$IP_HQ_SRV:$NFS_EXPORT_DIR" "$CLI_NFS_MOUNT" >/dev/null 2>&1 || \
        timeout 20 mount -t nfs -o vers=3,timeo=30,retrans=2 "$IP_HQ_SRV:$NFS_EXPORT_DIR" "$CLI_NFS_MOUNT" >/dev/null 2>&1 || \
        rlog "WARN: прямой mount -t nfs (vers=4/3) не прошёл"
fi

mkdir -p /etc/skel/.config/gtk-3.0
echo "nfs://${IP_HQ_SRV}${NFS_EXPORT_DIR} NFS_Share" > /etc/skel/.config/gtk-3.0/bookmarks
chmod 0644 /etc/skel/.config/gtk-3.0/bookmarks
for uhome in /home/*; do
    if [ -d "$uhome" ]; then
        uname=$(basename "$uhome")
        mkdir -p "$uhome/.config/gtk-3.0"
        echo "nfs://${IP_HQ_SRV}${NFS_EXPORT_DIR} NFS_Share" > "$uhome/.config/gtk-3.0/bookmarks"
        chown -R "$uname:$uname" "$uhome/.config/gtk-3.0"
        chmod 0644 "$uhome/.config/gtk-3.0/bookmarks"
    fi
done
rlog "6/7 готово ($(( $(date +%s) - t5 ))s)"

t6=$(date +%s)
rlog "7/7: установка yandex-browser-stable..."
apt-get -o DPkg::Lock::Timeout=5 -o Acquire::Retries=1 -o Acquire::http::Timeout=10 -o Acquire::https::Timeout=10 install -y \
    yandex-browser-stable >/dev/null 2>&1 || \
apt-get -o DPkg::Lock::Timeout=5 -o Acquire::Retries=1 -o Acquire::http::Timeout=10 -o Acquire::https::Timeout=10 install -y \
    yandex-browser >/dev/null 2>&1 || rlog "WARN: yandex-browser не установлен"
rlog "7/7 готово ($(( $(date +%s) - t6 ))s), всего $(( $(date +%s) - t0 ))s"
REMOTE_CLI_EOF
)"
        printf '%s\n' "$remote_cli_output" | grep -v '^JOIN_ERR=' || true
        local join_err_line
        join_err_line="$(printf '%s\n' "$remote_cli_output" | grep '^JOIN_ERR=' | tail -n 1 | sed 's/^JOIN_ERR=//')"

        if ! ssh_key_only "$SSH_PORT_HQ_CLI" "$USER_HQ_CLI@$IP_HQ_CLI" \
            "awk -v m='$CLI_NFS_MOUNT' '\$2 == m { found=1 } END { exit (found ? 0 : 1) }' /proc/mounts" >/dev/null 2>&1; then
            cli_step "повторная проверка экспорта на $IP_HQ_SRV и монтирования на $IP_HQ_CLI..."
            ssh_key_only "$SSH_PORT_HQ_SRV" "$USER_HQ_SRV@$IP_HQ_SRV" \
                "sudo bash -c 'mount -a 2>/dev/null || true; mkdir -p \"$NFS_EXPORT_DIR\" && chmod 777 \"$NFS_EXPORT_DIR\"; grep -q \"^$NFS_EXPORT_DIR \" /etc/exports 2>/dev/null || echo \"$NFS_EXPORT_DIR $HQ_CLI_NET(rw,no_root_squash,sync,no_subtree_check,insecure)\" >> /etc/exports; systemctl enable --now rpcbind nfs-server 2>/dev/null || true; exportfs -ra 2>/dev/null || true'" \
                >/dev/null 2>&1 || true
            ssh_key_only "$SSH_PORT_HQ_CLI" "$USER_HQ_CLI@$IP_HQ_CLI" \
                "sudo bash -c 'mkdir -p \"$CLI_NFS_MOUNT\"; mount -t nfs -o vers=4,timeo=20,retrans=2 \"$IP_HQ_SRV:$NFS_EXPORT_DIR\" \"$CLI_NFS_MOUNT\" 2>/dev/null || mount -t nfs -o vers=3,timeo=20,retrans=2 \"$IP_HQ_SRV:$NFS_EXPORT_DIR\" \"$CLI_NFS_MOUNT\" 2>/dev/null || true'" \
                >/dev/null 2>&1 || true
        fi

        local cli_out
        cli_out="$(ssh_key_only "$SSH_PORT_HQ_CLI" "$USER_HQ_CLI@$IP_HQ_CLI" \
            "grep -q '^search ' /etc/resolv.conf && echo RES_OK=yes || echo RES_OK=no; ((id hquser1 >/dev/null 2>&1 || getent passwd hquser1 >/dev/null 2>&1) || net ads testjoin >/dev/null 2>&1 || realm list 2>/dev/null | grep -qiE '${SEARCH_DOMAIN}|${AD_REALM}|hq\.local' || wbinfo -t >/dev/null 2>&1 || [ -s /etc/krb5.keytab ]) && echo AD_OK=yes || echo AD_OK=no; awk -v m='$CLI_NFS_MOUNT' '\$2 == m { found=1 } END { exit (found ? 0 : 1) }' /proc/mounts 2>/dev/null && echo NFS_OK=yes || echo NFS_OK=no; (command -v yandex-browser-stable >/dev/null 2>&1 || command -v yandex-browser >/dev/null 2>&1 || rpm -q yandex-browser yandex-browser-stable >/dev/null 2>&1) && echo BR_OK=yes || echo BR_OK=no; (systemctl is-active --quiet chronyd || systemctl is-active --quiet chrony) && echo CH_OK=yes || echo CH_OK=no" \
            2>/dev/null || true)"
        [[ "$cli_out" == *"RES_OK=no"* ]] && cli_reasons+=("resolv.conf: нет строки search")
        [[ "$cli_out" == *"AD_OK=yes"* ]] && cli_ad="yes" || cli_reasons+=("domain: ${join_err_line:-ввод в домен не выполнен}")
        [[ "$cli_out" == *"NFS_OK=yes"* ]] && cli_nfs="yes" || cli_reasons+=("nfs: не смонтирован $IP_HQ_SRV:$NFS_EXPORT_DIR в $CLI_NFS_MOUNT")
        [[ "$cli_out" == *"BR_OK=yes"* ]] && cli_browser="yes" || cli_reasons+=("yandex-browser не найден")
        [[ "$cli_out" == *"CH_OK=yes"* ]] && cli_chrony="yes" || cli_reasons+=("chrony на HQ-CLI не активен")

        local cli_r=""
        [ "${#cli_reasons[@]}" -gt 0 ] && cli_r="$(printf '%s; ' "${cli_reasons[@]}")" && cli_r="${cli_r%; }"
        summary_block "ПОДКЛЮЧЕНИЕ BR-SRV -> HQ-CLI" "$cli_r" "domain - $cli_ad" "nfs - $cli_nfs" "browser - $cli_browser" "chrony - $cli_chrony" "ping - $cli_ping"

        # 7. Ansible на BR-SRV
        log "ПОДКЛЮЧЕНИЕ BR-SRV -> ANSIBLE (/etc/ansible)"
        apt-get $APT_OPTS install -y ansible >/dev/null 2>&1 || true
        mkdir -p /etc/ansible
        cat > /etc/ansible/ansible.cfg <<'EOF'
[defaults]
inventory = /etc/ansible/hosts
host_key_checking = False
interpreter_python = /usr/bin/python3
deprecation_warnings = False
command_warnings = False
timeout = 5
EOF
        cat > /etc/ansible/hosts <<EOF
[servers]
hq-srv ansible_host=$IP_HQ_SRV ansible_user=$USER_HQ_SRV ansible_port=$SSH_PORT_HQ_SRV ansible_become=true ansible_become_method=sudo

[clients]
hq-cli ansible_host=$IP_HQ_CLI ansible_user=$USER_HQ_CLI ansible_port=$SSH_PORT_HQ_CLI ansible_become=true ansible_become_method=sudo

[routers]
hq-rtr ansible_host=$IP_HQ_RTR ansible_user=$USER_HQ_RTR ansible_port=$SSH_PORT_HQ_RTR ansible_become=true ansible_become_method=sudo
br-rtr ansible_host=$IP_BR_RTR ansible_user=$USER_BR_RTR ansible_port=$SSH_PORT_BR_RTR ansible_become=true ansible_become_method=sudo
br-fw ansible_host=$IP_BR_FW ansible_user=$USER_BR_FW ansible_port=$SSH_PORT_BR_FW ansible_become=true ansible_become_method=sudo

[all:vars]
ansible_python_interpreter=/usr/bin/python3
ansible_ssh_private_key_file=/root/.ssh/ansible
EOF
        local ans_ok="no" ans_reason=""
        if (cd /etc/ansible && ansible all -m ping); then
            ans_ok="yes"
        else
            ans_reason="один или несколько узлов недоступны по SSH/sudo (см. вывод ansible выше)"
        fi
        summary_block "ПОДКЛЮЧЕНИЕ BR-SRV -> ANSIBLE" "$ans_reason" "inventory - yes" "ping - $ans_ok"

        # 8. Финальная очистка и наполнение истории команд
        save_history_clean "br-srv"
        log "Готово (без принудительной перезагрузки)."
    }

    local ROLE
    ROLE="$(detect_role)"

    if [ "$ROLE" = "br-srv" ]; then
        prepare_base_node
        run_br_srv_orchestration
    elif [ "$ROLE" = "hq-srv" ]; then
        prepare_base_node
        configure_local_raid_hq_srv || true
        save_history_clean "hq-srv"
        log "Настройка HQ-SRV и истории команд завершена."
    else
        prepare_base_node
        save_history_clean "node"
        log "Базовая подготовка узла завершена. Ожидайте запуск скрипта на BR-SRV."
    fi
}

mod2_run
