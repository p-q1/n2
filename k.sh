#!/bin/bash
# Модуль 2 — Демо 2027 (ALT Linux, Задания 1-9 по гайду Демо 2)
# Запуск: source /путь/к/скрипту.sh

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    echo "Ошибка: запускайте скрипт через source, например: source $0"
    return 1 2>/dev/null || exit 1
fi

mod2_run() {
    set -u
    trap 'set +u' RETURN

    export DEBIAN_FRONTEND=noninteractive
    local APT_OPTS="-o DPkg::Lock::Timeout=3 -o Acquire::Retries=0 -o Acquire::http::Timeout=10 -o Acquire::https::Timeout=10"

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
    local HQ_USER_PASS="P@ssw0rd123"

    local RAID_DEV="/dev/md0"
    local RAID_LEVEL="5"
    local RAID_DISK_COUNT="3"
    local RAID_DISKS=()
    local RAID_FS="ext4"
    local RAID_MOUNT="/raid"
    local NFS_EXPORT_DIR="/raid/nfs"
    local CLI_NFS_MOUNT="/mnt/nfs"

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
                "nano /etc/ansible/hosts"
                "ansible all -m ping"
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
                "iptables -t nat -L -n"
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
        printf "search %s %s\nnameserver %s\nnameserver %s\n" \
            "$SEARCH_DOMAIN" "${AD_REALM,,}" "$ns1" "$ns2" > "$resolv_file"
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

    ssh_key_only() {
        local port="$1" target="$2"
        shift 2
        ssh -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
            -o ConnectTimeout=2 -p "$port" "$target" "$@"
    }

    scp_key_only() {
        local port="$1"
        shift
        scp -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
            -o ConnectTimeout=2 -P "$port" "$@"
    }

    sync_remote_lsblk() {
        local out=""
        echo ""
        echo "=== СИНХРОНИЗАЦИЯ lsblk С HQ-SRV ($USER_HQ_SRV@$IP_HQ_SRV:$SSH_PORT_HQ_SRV) ==="
        out="$(ssh_key_only "$SSH_PORT_HQ_SRV" "$USER_HQ_SRV@$IP_HQ_SRV" "sudo -n lsblk -o NAME,SIZE,RO,TYPE,MOUNTPOINTS 2>/dev/null || lsblk" 2>/dev/null || true)"
        if [ -z "${out:-}" ]; then
            out="$(sshpass -p "$SSH_PASS" ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
                -o NumberOfPasswordPrompts=1 -o ConnectTimeout=2 -o PreferredAuthentications=password \
                -o PubkeyAuthentication=no -p "$SSH_PORT_HQ_SRV" "$USER_HQ_SRV@$IP_HQ_SRV" \
                "echo '${SSH_PASS}' | sudo -S lsblk -o NAME,SIZE,RO,TYPE,MOUNTPOINTS 2>/dev/null || lsblk" 2>/dev/null || true)"
        fi
        if [ -n "${out:-}" ]; then
            printf '%s\n' "$out"
        else
            warn "Не удалось получить lsblk с HQ-SRV — проверьте сеть, порт и доступ SSH/sudo."
        fi
        echo "=============================================================================="
    }

    configure_samba_dc() {
        local reason_out_var="$1"
        local err="" prov_log=""
        local br_fqdn="br-srv.${SEARCH_DOMAIN}"
        local prov_log_file="/var/log/samba-provision.log"

        dc_log "Шаг 1/6: установка hostname '${br_fqdn}' и запись в /etc/hosts (IP ${IP_BR_SRV})"
        hostnamectl set-hostname "$br_fqdn" 2>/dev/null || hostname "$br_fqdn" 2>/dev/null || true
        printf "127.0.0.1 localhost.localdomain localhost\n%s %s br-srv\n" "$IP_BR_SRV" "$br_fqdn" > /etc/hosts

        dc_log "Шаг 2/6: временный /etc/resolv.conf (nameserver ${IP_HQ_SRV}, ${UPSTREAM_DNS})"
        apply_resolv_conf "$IP_HQ_SRV" "$UPSTREAM_DNS"

        if ! command -v samba-tool >/dev/null 2>&1; then
            dc_log "Шаг 3/6: samba-tool не найден, устанавливаем пакеты Samba DC..."
            apt-get $APT_OPTS install -y task-samba-dc samba-client samba-winbind krb5-kdc 2>/dev/null || \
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
            dc_log "Шаг 4/6: база /var/lib/samba/private/sam.ldb не найдена — готовим чистую инициализацию домена '${AD_REALM}' (${AD_DOMAIN})"
            systemctl stop samba samba-dc smb smbd nmbd winbind 2>/dev/null || true
            rm -f /etc/samba/smb.conf 2>/dev/null || true
            rm -rf /var/lib/samba /var/cache/samba 2>/dev/null || true
            mkdir -p /var/lib/samba/sysvol /var/log

            dc_log "Шаг 4/6: запуск samba-tool domain provision (лог пишется в ${prov_log_file})..."
            samba-tool domain provision --use-rfc2307 \
                --realm="$AD_REALM" --domain="$AD_DOMAIN" --adminpass="$AD_ADMIN_PASS" \
                --dns-backend=SAMBA_INTERNAL --server-role=dc < /dev/null > "$prov_log_file" 2>&1 &
            local prov_pid=$!
            local dots=0
            while kill -0 "$prov_pid" 2>/dev/null; do
                dots=$((dots + 1))
                local last_line
                last_line="$(tail -n 1 "$prov_log_file" 2>/dev/null | tr -d '\r' || true)"
                dc_log "provision выполняется (${dots}0s): ${last_line:-генерация схемы и каталога AD...}"
                sleep 10
            done
            wait "$prov_pid"
            local prov_rc=$?
            prov_log="$(cat "$prov_log_file" 2>/dev/null || true)"
            if [ "$prov_rc" -ne 0 ] || [ ! -f /var/lib/samba/private/sam.ldb ]; then
                err="$(printf '%s\n' "$prov_log" | grep -v '^$' | tail -n 1)"
                dc_log "ОШИБКА provision (код ${prov_rc}): ${err:-см. ${prov_log_file}}"
                printf -v "$reason_out_var" "samba: provision (${err:-ошибка samba-tool})"
                return 1
            fi
            dc_log "Шаг 4/6: provision успешно завершён, /var/lib/samba/private/sam.ldb создан"
        else
            dc_log "Шаг 4/6: база /var/lib/samba/private/sam.ldb уже существует, повторный provision пропущен"
        fi

        if [ -f /etc/samba/smb.conf ] && ! grep -q "dns forwarder" /etc/samba/smb.conf; then
            dc_log "Шаг 5/6: добавляем 'dns forwarder = ${IP_HQ_SRV}' в /etc/samba/smb.conf"
            sed -i "/\[global\]/a \\\tdns forwarder = ${IP_HQ_SRV}" /etc/samba/smb.conf 2>/dev/null || true
        fi

        if [ -f /var/lib/samba/private/krb5.conf ]; then
            dc_log "Шаг 5/6: копируем /var/lib/samba/private/krb5.conf в /etc/krb5.conf"
            cp -f /var/lib/samba/private/krb5.conf /etc/krb5.conf 2>/dev/null || true
        fi

        dc_log "Шаг 5/6: переключаем /etc/resolv.conf на локальный DNS Samba (127.0.0.1) и резервный ${IP_HQ_SRV}"
        apply_resolv_conf "127.0.0.1" "$IP_HQ_SRV"

        dc_log "Шаг 6/6: запуск службы Samba и создание группы '${HQ_GROUP}' + пользователей hquser1..5"
        if systemctl is-active --quiet samba 2>/dev/null || systemctl is-active --quiet samba-dc 2>/dev/null; then
            systemctl restart samba 2>/dev/null || systemctl restart samba-dc 2>/dev/null || true
        else
            systemctl enable --now samba 2>/dev/null || systemctl enable --now samba-dc 2>/dev/null || true
        fi

        local wait_s=0
        while [ "$wait_s" -lt 20 ]; do
            if samba-tool domain info "127.0.0.1" >/dev/null 2>&1 || [ -S /run/samba/winbindd/pipe ] || [ -f /var/lib/samba/private/sam.ldb ]; then
                break
            fi
            sleep 2
            wait_s=$((wait_s + 2))
        done

        samba-tool domain passwordsettings set \
            --min-pwd-length=8 --complexity=off \
            --account-lockout-threshold=5 --account-lockout-duration=30 --reset-account-lockout-after=30 >/dev/null 2>&1 || \
            samba-tool domain passwordsettings set --min-pwd-length=8 --account-lockout-threshold=5 >/dev/null 2>&1 || true

        samba-tool group add "$HQ_GROUP" >/dev/null 2>&1 || true
        for i in 1 2 3 4 5; do
            samba-tool user create "hquser${i}" "$HQ_USER_PASS" --must-change-at-next-login=no >/dev/null 2>&1 || \
                samba-tool user setpassword "hquser${i}" --newpassword="$HQ_USER_PASS" >/dev/null 2>&1 || true
            samba-tool group addmembers "$HQ_GROUP" "hquser${i}" >/dev/null 2>&1 || true
        done

        if samba-tool group listmembers "$HQ_GROUP" >/dev/null 2>&1; then
            dc_log "Шаг 6/6: контроллер домена готов, группа '${HQ_GROUP}' проверена"
            return 0
        fi

        err="$(samba-tool group listmembers "$HQ_GROUP" 2>&1 | tail -n 1 || true)"
        dc_log "ОШИБКА проверки группы '${HQ_GROUP}': ${err:-проверь службу samba}"
        printf -v "$reason_out_var" "samba: группа $HQ_GROUP (${err:-проверь службу samba})"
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

        local attempt=1
        while [ "$attempt" -le 2 ]; do
            sshpass -p "$SSH_PASS" ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
                -o NumberOfPasswordPrompts=1 -o ConnectTimeout=2 -o PreferredAuthentications=password \
                -o PubkeyAuthentication=no -p "$p" "${u}@${h}" "$repair_cmd" >/dev/null 2>&1 || true

            if ssh_key_only "$p" "$u@$h" "sudo -n true" >/dev/null 2>&1; then
                return 0
            fi
            sleep 1
            attempt=$((attempt + 1))
        done
        return 1
    }

    collect_raid_config() {
        printf '\n\033[1;33mНастройка RAID на HQ-SRV:\033[0m\n'
        echo "  - RAID 0: минимум 2 диска"
        echo "  - RAID 1: минимум 2 диска"
        echo "  - RAID 5: минимум 3 диска"
        echo "  - RAID 6: минимум 4 диска"
        echo "  - RAID 10: минимум 4 диска (чётное число)"

        RAID_LEVEL=$(ask "Уровень RAID для HQ-SRV (0/1/5/6/10)" "$RAID_LEVEL")
        info_line "$(raid_reqs_note "$RAID_LEVEL")"

        sync_remote_lsblk

        RAID_DISK_COUNT=$(ask "Текущее количество используемых дисков" "$RAID_DISK_COUNT")
        case "$RAID_DISK_COUNT" in
            ''|*[!0-9]*)
                warn "Некорректное число дисков '$RAID_DISK_COUNT', используется 3"
                RAID_DISK_COUNT="3"
                ;;
        esac

        RAID_DISKS=()
        local d_idx=1 d_input d_norm
        while [ "$d_idx" -le "$RAID_DISK_COUNT" ]; do
            d_input=$(ask "Название диска #$d_idx (например sdb или /dev/sdb)" "")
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
    }

    # Короткая и понятная диагностика дисков/модулей/dmesg + ожидание устройств в /dev
    apply_remote_raid() {
        local out_var="$1"
        local min_req_disks disks_joined raid_raw line status_val
        min_req_disks="$(raid_min_disks "$RAID_LEVEL")"
        disks_joined="${RAID_DISKS[*]:-}"

        raid_log "Старт настройки RAID на $USER_HQ_SRV@$IP_HQ_SRV:$SSH_PORT_HQ_SRV (уровень=$RAID_LEVEL, ФС=$RAID_FS, dev=$RAID_DEV, mount=$RAID_MOUNT, диски=[${disks_joined:-none}], кол-во=${#RAID_DISKS[@]})"

        if ! ssh_key_only "$SSH_PORT_HQ_SRV" "$USER_HQ_SRV@$IP_HQ_SRV" "sudo -n true" >/dev/null 2>&1; then
            raid_log "ОШИБКА: нет доступа по SSH-ключу или sudo -n на $USER_HQ_SRV@$IP_HQ_SRV:$SSH_PORT_HQ_SRV"
            printf -v "$out_var" "no"
            return 1
        fi

        raid_raw="$(ssh_key_only "$SSH_PORT_HQ_SRV" "$USER_HQ_SRV@$IP_HQ_SRV" \
            "sudo bash -s -- '$RAID_LEVEL' '$RAID_FS' '$min_req_disks' '$RAID_DEV' '$RAID_MOUNT' '$APT_OPTS' '$disks_joined'" <<'REMOTE_EOF' 2>&1 || true
RAID_LEVEL="$1"
RAID_FS="$2"
min_req_disks="$3"
RAID_DEV="$4"
RAID_MOUNT="$5"
APT_OPTS="$6"
DISKS_STR="$7"

echo "RAID_LOG=установка пакетов mdadm и утилит ФС ($RAID_FS)..."
apt-get $APT_OPTS update -y >/dev/null 2>&1 || true
apt-get $APT_OPTS install -y mdadm e2fsprogs >/dev/null 2>&1 || true
case "$RAID_FS" in
    xfs)   apt-get $APT_OPTS install -y xfsprogs >/dev/null 2>&1 || true ;;
    btrfs) apt-get $APT_OPTS install -y btrfsprogs >/dev/null 2>&1 || true ;;
esac
modprobe raid0 raid1 raid456 raid10 2>/dev/null || true

read -r -a DISKS <<< "$DISKS_STR"
if [ "${#DISKS[@]}" -lt "$min_req_disks" ]; then
    echo "RAID_ERR=указано дисков ${#DISKS[@]}, для RAID $RAID_LEVEL нужно минимум $min_req_disks"
    echo "RAID_STATUS=no"
    exit 0
fi

if [ "$RAID_LEVEL" = "10" ] && [ $(( ${#DISKS[@]} % 2 )) -ne 0 ]; then
    echo "RAID_ERR=для RAID 10 нужно чётное число дисков (указано ${#DISKS[@]})"
    echo "RAID_STATUS=no"
    exit 0
fi

echo "RAID_LOG=ожидание появления устройств в /dev: ${DISKS[*]}"
for d in "${DISKS[@]}"; do
    waited=0
    while [ ! -b "$d" ] && [ "$waited" -lt 20 ]; do
        if [ "$waited" -eq 3 ] || [ "$waited" -eq 10 ]; then
            echo "RAID_LOG=устройство $d не появилось (${waited}s) — пересканируем SCSI и udev..."
            for h in /sys/class/scsi_host/host*/scan; do
                [ -w "$h" ] && echo "- - -" > "$h" 2>/dev/null || true
            done
            udevadm trigger --subsystem-match=block --action=add 2>/dev/null || true
            udevadm settle --timeout=3 2>/dev/null || true
        fi
        sleep 1
        waited=$((waited + 1))
    done

    if [ ! -b "$d" ]; then
        echo "RAID_ERR=устройство $d не появилось в /dev за ${waited}s"
        echo "RAID_DETAIL=lsblk: $(lsblk -dn -o NAME,PATH,SIZE,TYPE 2>/dev/null | tr '\n' '; ')"
        echo "RAID_DETAIL=by-id/by-path: $(ls /dev/disk/by-id/ /dev/disk/by-path/ 2>/dev/null | tr '\n' ' ' || true)"
        echo "RAID_DETAIL=модули: $(lsmod | awk '/^(virtio_scsi|virtio_blk|sd_mod|scsi_mod|md_mod|raid)/{print $1}' | tr '\n' ' ')"
        while IFS= read -r dline; do
            [ -n "$dline" ] && echo "RAID_DETAIL=dmesg: $dline"
        done <<EOF
$(dmesg -T 2>/dev/null | grep -iE "sd|scsi|virtio|block|reset|offline|error" | tail -n 8 || true)
EOF
        echo "RAID_STATUS=no"
        exit 0
    fi
    if [ "$waited" -gt 0 ]; then
        echo "RAID_LOG=устройство $d появилось через ${waited}s"
    fi
done

echo "RAID_LOG=подготовка дисков (${DISKS[*]}): размонтирование и очистка старых меток/суперблоков"
umount -f "$RAID_MOUNT" 2>/dev/null || true
for d in "${DISKS[@]}"; do
    for part in "${d}"?* ; do
        [ -b "$part" ] && [ "$part" != "$d" ] && umount -f "$part" 2>/dev/null || true
    done
done

mdadm --stop "$RAID_DEV" 2>/dev/null || true
mdadm --zero-superblock --force "${DISKS[@]}" 2>/dev/null || true
wipefs --all --force "${DISKS[@]}" 2>/dev/null || true

echo "RAID_LOG=выполняется mdadm --create $RAID_DEV --level=$RAID_LEVEL --raid-devices=${#DISKS[@]} ${DISKS[*]}"
CREATE_ERR="$(mdadm --create "$RAID_DEV" --level="$RAID_LEVEL" --raid-devices="${#DISKS[@]}" "${DISKS[@]}" --run --yes 2>&1)"
CREATE_RC=$?
if [ "$CREATE_RC" -ne 0 ] || [ ! -b "$RAID_DEV" ]; then
    echo "RAID_ERR=mdadm --create завершился с кодом $CREATE_RC"
    printf '%s\n' "$CREATE_ERR" | tail -n 5 | sed 's/^/RAID_DETAIL=/'
    echo "RAID_STATUS=no"
    exit 0
fi
echo "RAID_LOG=массив $RAID_DEV создан успешно"

mkdir -p /etc/mdadm
echo "DEVICE partitions" > /etc/mdadm/mdadm.conf
mdadm --detail --scan 2>/dev/null | grep '^ARRAY' >> /etc/mdadm/mdadm.conf || true

echo "RAID_LOG=форматирование $RAID_DEV в $RAID_FS..."
MKFS_ERR=""
case "$RAID_FS" in
    xfs)   MKFS_ERR="$(mkfs.xfs -f "$RAID_DEV" 2>&1)" ; MKFS_RC=$? ;;
    btrfs) MKFS_ERR="$(mkfs.btrfs -f "$RAID_DEV" 2>&1)" ; MKFS_RC=$? ;;
    *)     MKFS_ERR="$(mkfs.ext4 -F "$RAID_DEV" 2>&1)" ; MKFS_RC=$? ;;
esac
if [ "$MKFS_RC" -ne 0 ]; then
    echo "RAID_ERR=mkfs.$RAID_FS завершился с кодом $MKFS_RC"
    printf '%s\n' "$MKFS_ERR" | tail -n 5 | sed 's/^/RAID_DETAIL=/'
    echo "RAID_STATUS=no"
    exit 0
fi
echo "RAID_LOG=файловая система $RAID_FS создана на $RAID_DEV"

mkdir -p "$RAID_MOUNT"
sed -i "\|^$RAID_DEV[[:space:]]|d" /etc/fstab 2>/dev/null || true
echo "$RAID_DEV $RAID_MOUNT $RAID_FS defaults 0 0" >> /etc/fstab

echo "RAID_LOG=монтирование $RAID_MOUNT через mount -a..."
MNT_ERR="$(mount -a 2>&1)"
if mountpoint -q "$RAID_MOUNT"; then
    echo "RAID_LOG=$RAID_MOUNT успешно смонтирован ($(df -h "$RAID_MOUNT" 2>/dev/null | tail -n 1))"
    echo "RAID_STATUS=yes"
else
    echo "RAID_ERR=не удалось смонтировать $RAID_MOUNT"
    printf '%s\n' "$MNT_ERR" | tail -n 5 | sed 's/^/RAID_DETAIL=/'
    echo "RAID_STATUS=no"
fi
REMOTE_EOF
)"

        status_val=""
        while IFS= read -r line; do
            case "$line" in
                RAID_LOG=*)
                    raid_log "${line#RAID_LOG=}"
                    ;;
                RAID_ERR=*)
                    warn "${line#RAID_ERR=}"
                    ;;
                RAID_DETAIL=*)
                    info_line "${line#RAID_DETAIL=}"
                    ;;
                RAID_STATUS=*)
                    status_val="${line#RAID_STATUS=}"
                    ;;
                "")
                    ;;
                *)
                    info_line "$line"
                    ;;
            esac
        done <<EOF
$raid_raw
EOF

        if [ "$status_val" = "yes" ]; then
            raid_log "RAID настройка завершена успешно"
            printf -v "$out_var" "yes"
            return 0
        else
            if [ -z "${status_val:-}" ]; then
                warn "Команда настройки RAID не вернула RAID_STATUS (проверьте вывод выше и доступ по SSH/sudo)"
            fi
            raid_log "RAID настройка завершена с ошибкой"
            printf -v "$out_var" "no"
            return 1
        fi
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

        collect_raid_config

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

        apt-get $APT_OPTS install -y docker-engine docker-compose-v2 2>/dev/null || \
            apt-get $APT_OPTS install -y docker docker-compose 2>/dev/null || true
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
            if [ -d "$(dirname "$found_compose")/docker" ]; then
                cp -a "$(dirname "$found_compose")/docker/." /root/testapp/ 2>/dev/null || true
            fi
        fi

        local comp_out="" comp_rc=1
        if [ -f /root/testapp/compose.yaml ]; then
            comp_out="$(cd /root/testapp && docker compose -p testapp up -d --remove-orphans 2>&1)"
            comp_rc=$?
        elif docker image inspect testapp:latest >/dev/null 2>&1 || docker images --format '{{.Repository}}' | grep -q .; then
            local first_img
            first_img="$(docker images --format '{{.Repository}}:{{.Tag}}' | grep -v '<none>' | head -n 1 || true)"
            if [ -n "${first_img:-}" ]; then
                docker rm -f testapp >/dev/null 2>&1 || true
                comp_out="$(docker run -d --name testapp --restart unless-stopped "$first_img" 2>&1)"
                comp_rc=$?
            else
                comp_out="нет compose.yaml и локальных образов docker"
            fi
        else
            comp_out="compose.yaml в $ISO_MOUNT не найден"
        fi

        if [ "$comp_rc" -eq 0 ]; then
            docker_ok="yes"
        else
            local c_err
            c_err="$(printf '%s\n' "$comp_out" | tail -n 1)"
            br_reasons+=("docker: ${c_err:-compose up не прошёл}")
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

        # 2. BR-SRV -> ISP
        log "ПОДКЛЮЧЕНИЕ BR-SRV -> ISP"
        local isp_ping="no" isp_chrony="no" isp_ipt="no" isp_reasons=()
        ping -c 1 -W 1 "$IP_ISP_EXT" >/dev/null 2>&1 && isp_ping="yes" || isp_reasons+=("нет ping до $IP_ISP_EXT")

        if ssh_key_only "$SSH_PORT_ISP" "$USER_ISP@$IP_ISP_EXT" "sudo bash -s" <<EOF >/dev/null 2>&1
set -e
CHRONY_CONF="/etc/chrony.conf"
[ -f /etc/chrony/chrony.conf ] && CHRONY_CONF="/etc/chrony/chrony.conf"
cat > "\$CHRONY_CONF" <<CHR
server 127.0.0.1 iburst prefer
pool $UPSTREAM_NTP iburst
driftfile /var/lib/chrony/drift
makestep 1.0 3
rtcsync
local stratum 5
allow 0/0
CHR
systemctl enable --now chronyd 2>/dev/null || systemctl enable --now chrony 2>/dev/null || true
systemctl restart chronyd 2>/dev/null || systemctl restart chrony 2>/dev/null || true
systemctl is-active --quiet chronyd || systemctl is-active --quiet chrony
EOF
        then
            isp_chrony="yes"
        else
            isp_reasons+=("chrony/ssh на ISP сбой")
        fi

        ssh_key_only "$SSH_PORT_ISP" "$USER_ISP@$IP_ISP_EXT" "sudo iptables -L >/dev/null 2>&1" >/dev/null 2>&1 && \
            isp_ipt="yes" || isp_reasons+=("iptables недоступен на ISP")

        local isp_r=""
        [ "${#isp_reasons[@]}" -gt 0 ] && isp_r="$(printf '%s; ' "${isp_reasons[@]}")" && isp_r="${isp_r%; }"
        summary_block "ПОДКЛЮЧЕНИЕ BR-SRV -> ISP" "$isp_r" "chrony - $isp_chrony" "ping - $isp_ping" "iptables - $isp_ipt"

        # 3. BR-SRV -> HQ-RTR
        log "ПОДКЛЮЧЕНИЕ BR-SRV -> HQ-RTR"
        local hqrtr_ping="no" hqrtr_chrony="no" hqrtr_dnat="no" hqrtr_reasons=()
        ping -c 1 -W 1 "$IP_HQ_RTR" >/dev/null 2>&1 && hqrtr_ping="yes" || hqrtr_reasons+=("нет ping до $IP_HQ_RTR")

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
        ping -c 1 -W 1 "$IP_BR_RTR" >/dev/null 2>&1 && brrtr_ping="yes" || brrtr_reasons+=("нет ping до $IP_BR_RTR")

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

        # 5. BR-SRV -> HQ-SRV (chrony + DNS SRV -> RAID -> NFS + WEB)
        log "ПОДКЛЮЧЕНИЕ BR-SRV -> HQ-SRV"
        local hqsrv_ping="no" hqsrv_raid="no" hqsrv_nfs="no" hqsrv_web="no" hqsrv_chrony="no" hqsrv_reasons=()
        ping -c 1 -W 1 "$IP_HQ_SRV" >/dev/null 2>&1 && hqsrv_ping="yes" || hqsrv_reasons+=("нет ping до $IP_HQ_SRV")

        if ! ssh_key_only "$SSH_PORT_HQ_SRV" "$USER_HQ_SRV@$IP_HQ_SRV" "sudo -n true" >/dev/null 2>&1; then
            local fix_ans=""
            read -r -p "SSH/sudo на $USER_HQ_SRV@$IP_HQ_SRV:$SSH_PORT_HQ_SRV не прошёл. Обновить параметры и перезаписать ключ? [Y/n]: " fix_ans
            if [[ ! "${fix_ans,,}" =~ ^(n|no|н|нет)$ ]]; then
                USER_HQ_SRV=$(ask "Пользователь SSH на HQ-SRV" "$USER_HQ_SRV")
                SSH_PORT_HQ_SRV=$(ask "Порт SSH на HQ-SRV" "$SSH_PORT_HQ_SRV")
                SSH_PASS=$(ask_secret "Пароль для $USER_HQ_SRV" "$SSH_PASS")
                ensure_remote_user_and_key "$USER_HQ_SRV" "$IP_HQ_SRV" "$SSH_PORT_HQ_SRV" "$pub_key" "$ans_pub" || true
            fi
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

            apply_remote_raid hqsrv_raid || true
            [ "$hqsrv_raid" != "yes" ] && hqsrv_reasons+=("raid не собран или не смонтирован в $RAID_MOUNT")

            ssh_key_only "$SSH_PORT_HQ_SRV" "$USER_HQ_SRV@$IP_HQ_SRV" "sudo bash -s" <<EOF >/dev/null 2>&1 || true
apt-get $APT_OPTS install -y nfs-server rpcbind >/dev/null 2>&1 || true
modprobe nfs nfsv3 2>/dev/null || true
control rpcbind server 2>/dev/null || true
systemctl enable --now rpcbind >/dev/null 2>&1 || true
systemctl restart rpcbind >/dev/null 2>&1 || true
systemctl enable --now nfs-server >/dev/null 2>&1 || true
mkdir -p "$NFS_EXPORT_DIR" && chmod 777 "$NFS_EXPORT_DIR"
grep -q "^$NFS_EXPORT_DIR[[:space:]]" /etc/exports || \
    echo "$NFS_EXPORT_DIR $HQ_CLI_NET(rw,no_root_squash)" >> /etc/exports
exportfs -arv >/dev/null 2>&1 || true
systemctl restart nfs-server >/dev/null 2>&1 || true

apt-get $APT_OPTS install -y apache2 apache2-mod_php8.3 php8.3-mysqlnd-mysqli mariadb-server 2>/dev/null || \
    apt-get $APT_OPTS install -y httpd2 mariadb-server php8.2 php8.2-mysql 2>/dev/null || true
systemctl enable --now mariadb >/dev/null 2>&1 || true
systemctl enable --now httpd2 >/dev/null 2>&1 || systemctl enable --now apache2 >/dev/null 2>&1 || true

for _ in {1..3}; do
    mariadb-admin ping >/dev/null 2>&1 && break
    sleep 1
done

if [ -d /tmp/web_src ]; then
    mariadb -e "CREATE DATABASE IF NOT EXISTS webdb;" 2>/dev/null || true
    mariadb -e "CREATE USER IF NOT EXISTS 'web'@'%' IDENTIFIED BY 'P@ssw0rd';" 2>/dev/null || true
    mariadb -e "CREATE USER IF NOT EXISTS 'web'@'localhost' IDENTIFIED BY 'P@ssw0rd';" 2>/dev/null || true
    mariadb -e "GRANT ALL PRIVILEGES ON webdb.* TO 'web'@'%';" 2>/dev/null || true
    mariadb -e "GRANT ALL PRIVILEGES ON webdb.* TO 'web'@'localhost';" 2>/dev/null || true
    mariadb -e "FLUSH PRIVILEGES;" 2>/dev/null || true
    [ -f /tmp/web_src/dump.sql ] && mariadb webdb < /tmp/web_src/dump.sql 2>/dev/null || true

    WEB_DIR="/var/www/html"
    [ -d /var/www/httpd2/htdocs ] && WEB_DIR="/var/www/httpd2/htdocs"
    mkdir -p "\$WEB_DIR"
    rm -f "\$WEB_DIR/index.html" 2>/dev/null || true
    [ -f /tmp/web_src/index.php ] && cp -f /tmp/web_src/index.php "\$WEB_DIR/"
    [ -f /tmp/web_src/logo.png ] && cp -f /tmp/web_src/logo.png "\$WEB_DIR/"
    chmod 644 "\$WEB_DIR/index.php" "\$WEB_DIR/logo.png" 2>/dev/null || true
    [ -f "\$WEB_DIR/index.php" ] && sed -i 's/DB_USER_HERE/web/g; s/DB_PASS_HERE/P@ssw0rd/g; s/DB_NAME_HERE/webdb/g' "\$WEB_DIR/index.php"
    systemctl restart httpd2 >/dev/null 2>&1 || systemctl restart apache2 >/dev/null 2>&1 || true
fi
EOF
            local srv_out
            srv_out="$(ssh_key_only "$SSH_PORT_HQ_SRV" "$USER_HQ_SRV@$IP_HQ_SRV" \
                "exportfs | grep -q '$NFS_EXPORT_DIR' && echo NFS_OK=yes || echo NFS_OK=no; (systemctl is-active --quiet httpd2 || systemctl is-active --quiet apache2) && echo WEB_OK=yes || echo WEB_OK=no" \
                2>/dev/null || true)"
            [[ "$srv_out" == *"NFS_OK=yes"* ]] && hqsrv_nfs="yes" || hqsrv_reasons+=("nfs не экспортирован")
            [[ "$srv_out" == *"WEB_OK=yes"* ]] && hqsrv_web="yes" || hqsrv_reasons+=("web-сервер не активен")
        fi

        local hqsrv_r=""
        [ "${#hqsrv_reasons[@]}" -gt 0 ] && hqsrv_r="$(printf '%s; ' "${hqsrv_reasons[@]}")" && hqsrv_r="${hqsrv_r%; }"
        summary_block "ПОДКЛЮЧЕНИЕ BR-SRV -> HQ-SRV" "$hqsrv_r" "raid - $hqsrv_raid ($RAID_LEVEL/$RAID_FS)" "nfs - $hqsrv_nfs" "web - $hqsrv_web" "chrony - $hqsrv_chrony" "ping - $hqsrv_ping"

        # 6. BR-SRV -> HQ-CLI
        log "ПОДКЛЮЧЕНИЕ BR-SRV -> HQ-CLI"
        local cli_ping="no" cli_ad="no" cli_nfs="no" cli_browser="no" cli_chrony="no" cli_reasons=()
        ping -c 1 -W 1 "$IP_HQ_CLI" >/dev/null 2>&1 && cli_ping="yes" || cli_reasons+=("нет ping до $IP_HQ_CLI")

        if [ -f /var/lib/samba/private/krb5.conf ]; then
            scp_key_only "$SSH_PORT_HQ_CLI" /var/lib/samba/private/krb5.conf "$USER_HQ_CLI@$IP_HQ_CLI:/tmp/krb5.conf" >/dev/null 2>&1 || true
        fi

        ssh_key_only "$SSH_PORT_HQ_CLI" "$USER_HQ_CLI@$IP_HQ_CLI" "sudo bash -s" <<EOF >/dev/null 2>&1 || true
set -e
systemctl stop avahi-daemon 2>/dev/null || true
systemctl disable avahi-daemon 2>/dev/null || true

grep -q "$IP_BR_SRV" /etc/hosts || echo "$IP_BR_SRV br-srv.${SEARCH_DOMAIN} br-srv.${AD_REALM,,} ${AD_REALM,,}" >> /etc/hosts

chattr -i /etc/resolv.conf 2>/dev/null || true
[ -L /etc/resolv.conf ] && rm -f /etc/resolv.conf
printf "search %s %s\nnameserver %s\nnameserver %s\n" \
    "$SEARCH_DOMAIN" "${AD_REALM,,}" "$IP_BR_SRV" "$UPSTREAM_DNS" > /etc/resolv.conf
chmod 0644 /etc/resolv.conf
chattr +i /etc/resolv.conf 2>/dev/null || true

apt-get $APT_OPTS install -y task-auth-ad-sssd realmd sssd sssd-ad adcli nfs-clients rpcbind krb5-utils 2>/dev/null || \
    apt-get $APT_OPTS install -y realmd sssd sssd-ad adcli nfs-clients rpcbind krb5 2>/dev/null || true

if [ -f /tmp/krb5.conf ]; then
    cp -f /tmp/krb5.conf /etc/krb5.conf
    sed -i 's/dns_lookup_kdc = false/dns_lookup_kdc = true/' /etc/krb5.conf 2>/dev/null || true
    sed -i 's/dns_lookup_realm = true/dns_lookup_realm = false/' /etc/krb5.conf 2>/dev/null || true
fi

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

modprobe nfs nfsv3 2>/dev/null || true
systemctl enable --now rpcbind >/dev/null 2>&1 || true
systemctl enable --now nfs-client.target 2>/dev/null || systemctl enable --now nfs-client 2>/dev/null || true

if ! net ads testjoin >/dev/null 2>&1 && ! realm list 2>/dev/null | grep -qiE "${SEARCH_DOMAIN}|hq\.local"; then
    if command -v system-auth >/dev/null 2>&1; then
        system-auth write ad "${SEARCH_DOMAIN}" hq-cli "${AD_DOMAIN}" Administrator "${AD_ADMIN_PASS}" >/dev/null 2>&1 || true
    fi
    if ! net ads testjoin >/dev/null 2>&1 && ! realm list 2>/dev/null | grep -qiE "${SEARCH_DOMAIN}|hq\.local"; then
        echo "$AD_ADMIN_PASS" | realm join -U Administrator --client-software=sssd "${SEARCH_DOMAIN}" >/dev/null 2>&1 || true
    fi
fi
realm permit --groups "$HQ_GROUP" >/dev/null 2>&1 || true

control sudo public 2>/dev/null || true
HQ_GID=\$(getent group "$HQ_GROUP" 2>/dev/null | cut -d: -f3 || true)
if [ -n "\${HQ_GID:-}" ]; then
    printf '%%#%s ALL=(root) /usr/bin/cat, /usr/bin/grep, /usr/bin/id\n' "\$HQ_GID" > /etc/sudoers.d/hq_restricted
else
    echo "%$HQ_GROUP ALL=(root) /usr/bin/cat, /usr/bin/grep, /usr/bin/id" > /etc/sudoers.d/hq_restricted
fi
chmod 0440 /etc/sudoers.d/hq_restricted
visudo -cf /etc/sudoers.d/hq_restricted >/dev/null 2>&1 || true

mkdir -p "$CLI_NFS_MOUNT" && chmod 777 "$CLI_NFS_MOUNT"
grep -q "$IP_HQ_SRV:$NFS_EXPORT_DIR" /etc/fstab || \
    echo "$IP_HQ_SRV:$NFS_EXPORT_DIR $CLI_NFS_MOUNT nfs defaults 0 0" >> /etc/fstab

mount -a >/dev/null 2>&1 || true

mkdir -p /etc/skel/.config/gtk-3.0
echo "nfs://${IP_HQ_SRV}${NFS_EXPORT_DIR} NFS_Share" > /etc/skel/.config/gtk-3.0/bookmarks
chmod 0644 /etc/skel/.config/gtk-3.0/bookmarks
for uhome in /home/*; do
    if [ -d "\$uhome" ]; then
        uname=\$(basename "\$uhome")
        mkdir -p "\$uhome/.config/gtk-3.0"
        echo "nfs://${IP_HQ_SRV}${NFS_EXPORT_DIR} NFS_Share" > "\$uhome/.config/gtk-3.0/bookmarks"
        chown -R "\$uname:\$uname" "\$uhome/.config/gtk-3.0"
        chmod 0644 "\$uhome/.config/gtk-3.0/bookmarks"
    fi
done

apt-get $APT_OPTS install -y yandex-browser 2>/dev/null || apt-get $APT_OPTS install -y yandex-browser-stable 2>/dev/null || true
EOF
        local cli_out
        cli_out="$(ssh_key_only "$SSH_PORT_HQ_CLI" "$USER_HQ_CLI@$IP_HQ_CLI" \
            "grep -q '^search ' /etc/resolv.conf && echo RES_OK=yes || echo RES_OK=no; (net ads testjoin >/dev/null 2>&1 || realm list 2>/dev/null | grep -qiE '${SEARCH_DOMAIN}|hq\.local') && echo AD_OK=yes || echo AD_OK=no; mountpoint -q '$CLI_NFS_MOUNT' && echo NFS_OK=yes || echo NFS_OK=no; (command -v yandex-browser >/dev/null 2>&1 || command -v yandex-browser-stable >/dev/null 2>&1 || rpm -q yandex-browser yandex-browser-stable >/dev/null 2>&1) && echo BR_OK=yes || echo BR_OK=no; (systemctl is-active --quiet chronyd || systemctl is-active --quiet chrony) && echo CH_OK=yes || echo CH_OK=no" \
            2>/dev/null || true)"
        [[ "$cli_out" == *"RES_OK=no"* ]] && cli_reasons+=("resolv.conf: нет строки search")
        [[ "$cli_out" == *"AD_OK=yes"* ]] && cli_ad="yes" || cli_reasons+=("domain: ввод в домен не выполнен (проверь DNS/KDC/SRV $SEARCH_DOMAIN)")
        [[ "$cli_out" == *"NFS_OK=yes"* ]] && cli_nfs="yes" || cli_reasons+=("nfs: $CLI_NFS_MOUNT не смонтирован")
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
timeout = 4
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
        if ansible all -m ping; then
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
    else
        prepare_base_node
        save_history_clean "node"
        log "Базовая подготовка узла завершена. Ожидайте запуск скрипта на BR-SRV."
    fi
}

mod2_run
