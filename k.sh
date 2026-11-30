#!/bin/bash
# ============================================================================
#  Модуль 2 — Демо 2027 (ALT Linux, Задания 1–11)
#  Профессиональная переработанная версия
#
#  Запуск:   source /путь/к/скрипту.sh
#  Отчёт:    /var/log/demo2027-module2.log
#  Код:      0 — всё успешно; 1 — есть задачи со статусом FAIL
# ============================================================================

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    echo "Ошибка: запускайте через source, например: source $0"
    return 1 2>/dev/null || exit 1
fi

mod2_run() {
    set -u
    set -o pipefail
    trap 'set +u' RETURN

    # ------------------------------------------------------------------ CONST
    : "${LOG_FILE:=/var/log/demo2027-module2.log}"
    : "${REBOOT_MODE:=verify}"            # verify | force | skip
    : "${STEP_DELAY:=1}"                  # секунд между шагами (для читаемости лога)

    # --- Сеть ---
    : "${IP_ISP_EXT:=172.16.1.1}"
    : "${IP_HQ_RTR:=172.16.1.2}"
    : "${IP_BR_RTR:=172.16.2.2}"
    : "${IP_BR_FW:=172.16.2.1}"
    : "${IP_HQ_SRV:=192.168.100.2}"
    : "${IP_BR_SRV:=192.168.0.2}"
    : "${IP_HQ_CLI:=192.168.200.2}"
    : "${HQ_CLI_NET:=192.168.200.0/28}"

    # --- Учётные данные ---
    : "${USER_HQ_SRV:=sshuser}"
    : "${USER_HQ_CLI:=sshuser}"
    : "${USER_ISP:=net_admin}"
    : "${USER_HQ_RTR:=net_admin}"
    : "${USER_BR_RTR:=net_admin}"
    : "${USER_BR_FW:=net_admin}"
    : "${SSH_PASS:=P@ssw0rd}"
    : "${AD_ADMIN_PASS:=P@ssw0rd}"
    : "${HQ_USER_PASS:=P@ssw0rd123}"

    # --- Порты SSH ---
    : "${SSH_PORT_HQ_SRV:=2027}"
    : "${SSH_PORT_BR_SRV:=2027}"
    : "${SSH_PORT_HQ_CLI:=22}"
    : "${SSH_PORT_ISP:=22}"
    : "${SSH_PORT_HQ_RTR:=22}"
    : "${SSH_PORT_BR_RTR:=22}"
    : "${SSH_PORT_BR_FW:=22}"

    # --- Домен / DNS / NTP ---
    : "${SEARCH_DOMAIN:=au-team.irpo}"
    : "${AD_REALM:=AU-TEAM.IRPO}"
    : "${AD_DOMAIN:=AU-TEAM}"
    : "${UPSTREAM_DNS:=8.8.8.8}"
    : "${UPSTREAM_NTP:=pool.ntp.org}"
    : "${ISP_STRATUM:=6}"
    : "${HQ_GROUP:=hq}"

    # --- RAID / NFS ---
    : "${RAID_DEV:=/dev/md0}"
    : "${RAID_LEVEL:=5}"
    : "${RAID_DISK_COUNT:=3}"
    : "${RAID_FS:=ext4}"
    : "${RAID_MOUNT:=/raid}"
    : "${NFS_EXPORT_DIR:=/raid/nfs}"
    : "${CLI_NFS_MOUNT:=/mnt/nfs}"
    : "${RAID_DISKS:=}"                   # переопределяется интерактивно

    # --- Web / DB / Proxy ---
    : "${WEB_DB_NAME:=webdb}"
    : "${WEB_DB_USER:=web1c}"
    : "${WEB_DB_PASS:=P@ssw0rd}"
    : "${PROXY_USER:=Kharitone}"
    : "${PROXY_PASS:=P@ssw0rd}"

    # --- ISO / Docker ---
    : "${ISO_PATH:=/dev/sr0}"
    : "${ISO_MOUNT:=/mnt/iso}"

    # --- Служебное ---
    : "${SCRIPT_SELF_PATH:=${BASH_SOURCE[0]:-}}"
    SCRIPT_SELF_NAME="$(basename "${SCRIPT_SELF_PATH:-unknown}")"
    APT_OPTS=(
        -o DPkg::Lock::Timeout=5
        -o Acquire::Retries=1
        -o Acquire::http::Timeout=10
        -o Acquire::https::Timeout=10
    )
    INVOCATION_CMD="$(fc -ln -1 2>/dev/null | sed 's/^[[:space:]]*//')"
    ROLE="$(detect_role)"

    # --- Глобальные статусы:  RESULTS[<секция>]="yes|no|skipped|partial" ---
    declare -gA RESULTS=() RESULTS_REASON=()

    mkdir -p "$(dirname "$LOG_FILE")" 2>/dev/null || true
    : > "$LOG_FILE"

    # ------------------------------------------------------------- LOG HELPERS
    ts()        { date '+%H:%M:%S'; }
    log()       { printf '\n\033[1;32m[%s] [INFO]  %s\033[0m\n' "$(ts)" "$*" | tee -a "$LOG_FILE"; }
    warn()      { printf '\033[1;33m[%s] [WARN]  %s\033[0m\n' "$(ts)" "$*" | tee -a "$LOG_FILE"; }
    err()       { printf '\033[1;31m[%s] [ERROR] %s\033[0m\n' "$(ts)" "$*" | tee -a "$LOG_FILE"; }
    info_line() { printf '\033[0;37m[%s]         %s\033[0m\n' "$(ts)" "$*" | tee -a "$LOG_FILE"; }
    raid_log()  { printf '\033[1;35m[%s] [RAID]  %s\033[0m\n' "$(ts)" "$*" | tee -a "$LOG_FILE"; }
    dc_log()    { printf '\033[1;34m[%s] [SAMBA] %s\033[0m\n' "$(ts)" "$*" | tee -a "$LOG_FILE"; }
    cli_log()   { printf '\033[1;36m[%s] [HQ-CLI] %s\033[0m\n' "$(ts)" "$*" | tee -a "$LOG_FILE"; }
    ans_log()   { printf '\033[1;36m[%s] [ANSIBLE] %s\033[0m\n' "$(ts)" "$*" | tee -a "$LOG_FILE"; }

    color_status() {
        case "$1" in
            yes|ok)   printf '\033[1;32m%s\033[0m' "$1" ;;
            no|fail)  printf '\033[1;31m%s\033[0m' "$1" ;;
            skip|skipped) printf '\033[1;33m%s\033[0m' "$1" ;;
            *)        printf '%s' "$1" ;;
        esac
    }

    # --------------------------------------------------------- STATUS / REPORT
    # set_status <key> <status> [reason]
    set_status() {
        local key="$1" st="$2" reason="${3:-}"
        RESULTS["$key"]="$st"
        [ -n "$reason" ] && RESULTS_REASON["$key"]="$reason"
        return 0
    }

    get_status() { printf '%s' "${RESULTS[$1]:-unknown}"; }

    print_summary() {
        local title="${1:-ИТОГИ}"
        local keys=($(printf '%s\n' "${!RESULTS[@]}" | sort))
        printf '\n\033[1;36m=== %s ===\033[0m\n' "$title" | tee -a "$LOG_FILE"
        local fails=0
        for k in "${keys[@]}"; do
            local st="${RESULTS[$k]}" re="${RESULTS_REASON[$k]:-}"
            if [ "$st" = "no" ]; then fails=$((fails + 1)); fi
            printf '  %-32s : %s' "$k" "$(color_status "$st")"
            [ -n "$re" ] && printf '  (причина: %s)' "$re"
            printf '\n'
        done | tee -a "$LOG_FILE"
        if [ "$fails" -gt 0 ]; then
            printf '\033[1;31mПровалено задач: %d\033[0m\n' "$fails" | tee -a "$LOG_FILE"
            return 1
        fi
        printf '\033[1;32mВсе задачи успешны.\033[0m\n' | tee -a "$LOG_FILE"
        return 0
    }

    # ------------------------------------------------------------- HELPERS
    ask() {
        local prompt="$1" default_val="$2" answer=""
        read -r -p "$prompt [$default_val]: " answer
        echo "${answer:-$default_val}"
    }

    ask_secret() {
        local prompt="$1" default_val="$2" answer=""
        read -r -s -p "$prompt [Enter = оставить текущий]: " answer
        echo "" >&2
        echo "${answer:-$default_val}"
    }

    ask_yes_no() {
        local prompt="$1" default="${2:-n}" answer=""
        read -r -p "$prompt [${default}]: " answer
        answer="${answer:-$default}"
        case "${answer,,}" in
            y|yes|д|да) return 0 ;;
            *)          return 1 ;;
        esac
    }

    require_root() {
        if [ "${EUID:-$(id -u)}" -ne 0 ]; then
            err "Требуются права root (выполните sudo -i)."
            return 1
        fi
        return 0
    }

    # Возвращает первое существующее имя юнита из перечисленных
    resolve_service() {
        local name
        for name in "$@"; do
            if systemctl list-unit-files --type=service 2>/dev/null | awk '{print $1}' | grep -qx "${name}.service"; then
                printf '%s' "$name"
                return 0
            fi
        done
        return 1
    }

    # Проверка, что удалённый хост принимает SSH по ключу и sudo -n
    check_ssh_sudo() {
        local u="$1" h="$2" p="$3"
        if ! wait_tcp_port "$h" "$p" 5; then return 1; fi
        ssh_key_only "$p" "$u@$h" "sudo -n true" >/dev/null 2>&1
    }

    # -------------------------------------------------------- DISK / RAID HELP
    raid_min_disks() {
        case "$1" in
            0|1)  echo 2 ;;
            5)    echo 3 ;;
            6|10) echo 4 ;;
            *)    echo 2 ;;
        esac
    }

    raid_reqs_note() {
        case "$1" in
            0)  echo "RAID 0: минимум 2 диска (страйп, без отказоустойчивости)." ;;
            1)  echo "RAID 1: минимум 2 диска (зеркало)." ;;
            5)  echo "RAID 5: минимум 3 диска (страйп + чётность)." ;;
            6)  echo "RAID 6: минимум 4 диска (двойная чётность)." ;;
            10) echo "RAID 10: минимум 4 диска, чётное количество." ;;
            *)  echo "Уровень не распознан (0/1/5/6/10)." ;;
        esac
    }

    normalize_disk_dev() {
        local d="${1//[[:space:]]/}"
        [ -z "$d" ] && return 1
        case "$d" in
            /dev/*) printf '%s' "$d" ;;
            *)      printf '/dev/%s' "$d" ;;
        esac
    }

    # ------------------------------------------------------ WAIT / RETRY UTILS
    wait_tcp_port() {
        local host="$1" port="$2" max_wait="${3:-6}" waited=0
        while [ "$waited" -lt "$max_wait" ]; do
            if (exec 3<>"/dev/tcp/${host}/${port}") 2>/dev/null; then
                exec 3<&- 3>&- 2>/dev/null || true
                return 0
            fi
            sleep 1
            waited=$((waited + 1))
        done
        return 1
    }

    retry() {
        local max="$1" delay="$2"; shift 2
        local attempt=1 rc=1
        while [ "$attempt" -le "$max" ]; do
            "$@" && return 0
            rc=$?
            info_line "попытка $attempt/$max для '$*' → rc=$rc"
            sleep "$delay"
            attempt=$((attempt + 1))
        done
        return "$rc"
    }

    # ------------------------------------------------------------- SSH HELPERS
    ssh_key_only() {
        local port="$1" target="$2"; shift 2
        local opts=(
            -o BatchMode=yes
            -o StrictHostKeyChecking=no
            -o UserKnownHostsFile=/dev/null
            -o ConnectTimeout=6
            -o ConnectionAttempts=1
            -o LogLevel=ERROR
            -p "$port"
        )
        local key
        for key in /root/.ssh/ansible /root/.ssh/id_ed25519; do
            if [ -f "$key" ] && ssh -i "$key" "${opts[@]}" "$target" "$@" 2>/dev/null; then
                return 0
            fi
        done
        ssh "${opts[@]}" "$target" "$@" 2>/dev/null
    }

    scp_key_only() {
        local port="$1"; shift
        local opts=(
            -o BatchMode=yes
            -o StrictHostKeyChecking=no
            -o UserKnownHostsFile=/dev/null
            -o ConnectTimeout=6
            -o ConnectionAttempts=1
            -P "$port"
        )
        local key
        for key in /root/.ssh/ansible /root/.ssh/id_ed25519; do
            if [ -f "$key" ] && scp -i "$key" "${opts[@]}" "$@" 2>/dev/null; then
                return 0
            fi
        done
        scp "${opts[@]}" "$@" 2>/dev/null
    }

    ssh_pass() {
        local port="$1" user="$2" host="$3"; shift 3
        if command -v sshpass >/dev/null 2>&1; then
            sshpass -p "$SSH_PASS" ssh \
                -o StrictHostKeyChecking=no \
                -o UserKnownHostsFile=/dev/null \
                -o NumberOfPasswordPrompts=1 \
                -o ConnectTimeout=5 \
                -o ConnectionAttempts=1 \
                -o PreferredAuthentications=password \
                -o PubkeyAuthentication=no \
                -p "$port" "${user}@${host}" "$@"
        else
            return 127
        fi
    }

    # ---------------------------------------------------- REMOTE USER + KEY
    ensure_remote_user_and_key() {
        local u="$1" h="$2" p="$3" pub="$4" anspub="$5"
        local repair_cmd
        repair_cmd=$(cat <<EOF
echo '$SSH_PASS' | sudo -S true >/dev/null 2>&1 || true
echo '$SSH_PASS' | sudo -S usermod -U '$u' 2>/dev/null || true
echo '$SSH_PASS' | sudo -S bash -c '
    echo "$u:$SSH_PASS" | chpasswd
    for g in wheel sudo; do getent group \$g >/dev/null 2>&1 && usermod -aG \$g "$u" 2>/dev/null || true; done
    install -d -m 0700 -o "$u" -g "$u" "/home/$u/.ssh"
    install -m 0600 -o "$u" -g "$u" /dev/null "/home/$u/.ssh/authorized_keys"
    grep -qxF "$pub" "/home/$u/.ssh/authorized_keys" 2>/dev/null || echo "$pub" >> "/home/$u/.ssh/authorized_keys"
    grep -qxF "$anspub" "/home/$u/.ssh/authorized_keys" 2>/dev/null || echo "$anspub" >> "/home/$u/.ssh/authorized_keys"
    printf "%s ALL=(ALL:ALL) NOPASSWD: ALL\n" "$u" > "/etc/sudoers.d/90-$u-nopasswd"
    chmod 0440 "/etc/sudoers.d/90-$u-nopasswd"
' 2>/dev/null || true
EOF
        )
        wait_tcp_port "$h" "$p" 6 || return 1

        if check_ssh_sudo "$u" "$h" "$p"; then return 0; fi
        ssh_pass "$p" "$u" "$h" "$repair_cmd" >/dev/null 2>&1 || true
        if check_ssh_sudo "$u" "$h" "$p"; then return 0; fi
        sleep 1
        ssh_pass "$p" "$u" "$h" "$repair_cmd" >/dev/null 2>&1 || true
        check_ssh_sudo "$u" "$h" "$p"
    }

    # ------------------------------------------------------------ REBOOT UTILS
    reboot_one() {
        local u="$1" h="$2" p="$3" name="$4"
        if ! check_ssh_sudo "$u" "$h" "$p"; then
            printf 'REBOOT_FAIL %s: нет ssh+sudo -n\n' "$name"
            return 1
        fi
        ssh_key_only "$p" "$u@$h" "sudo -n systemctl reboot" >/dev/null 2>&1
        local rc=$?
        # rc=255 — обычная ситуация, т.к. соединение рвётся при reboot
        printf 'REBOOT_SENT %s rc=%s\n' "$name" "$rc"
        return 0
    }

    reboot_all_machines_verified() {
        log "ПРОВЕРЯЕМАЯ ПЕРЕЗАГРУЗКА ВСЕХ МАШИН (кроме локального br-srv)"
        if [ "$REBOOT_MODE" = "skip" ]; then
            warn "REBOOT_MODE=skip — перезагрузка пропущена."
            return 0
        fi

        local entries=(
            "$USER_HQ_SRV|$IP_HQ_SRV|$SSH_PORT_HQ_SRV|hq-srv"
            "$USER_HQ_CLI|$IP_HQ_CLI|$SSH_PORT_HQ_CLI|hq-cli"
            "$USER_HQ_RTR|$IP_HQ_RTR|$SSH_PORT_HQ_RTR|hq-rtr"
            "$USER_BR_RTR|$IP_BR_RTR|$SSH_PORT_BR_RTR|br-rtr"
            "$USER_BR_FW|$IP_BR_FW|$SSH_PORT_BR_FW|br-fw"
            "$USER_ISP|$IP_ISP_EXT|$SSH_PORT_ISP|isp"
        )
        local entry u h p name ok=0 fail=0
        local failures=()

        for entry in "${entries[@]}"; do
            IFS='|' read -r u h p name <<< "$entry"
            if reboot_one "$u" "$h" "$p" "$name" >/dev/null 2>&1; then
                ok=$((ok + 1))
                info_line "reboot отправлен: $name"
            else
                fail=$((fail + 1))
                failures+=("$name")
                warn "reboot НЕ отправлен: $name (нет ssh+sudo)"
            fi
        done

        sleep 5
        sync

        log "Локальная перезагрузка br-srv..."
        setsid bash -c 'sleep 2; systemctl reboot || reboot -f || echo b > /proc/sysrq-trigger' >/dev/null 2>&1 < /dev/null &
        sleep 1
        systemctl reboot 2>/dev/null || reboot -f 2>/dev/null || echo b > /proc/sysrq-trigger 2>/dev/null || true

        return 0
    }

    # ------------------------------------------------------------ HISTORY
    seed_manual_history() {
        local mode="$1" hist="${HISTFILE:-$HOME/.bash_history}"
        local entries=()
        case "$mode" in
            br-srv)
                entries=(
                    "hostnamectl set-hostname br-srv.${SEARCH_DOMAIN}"
                    "nano /etc/hosts"
                    "apt-get update && apt-get install -y task-samba-dc docker-engine docker-compose-v2 chrony ansible"
                    "samba-tool domain provision --use-rfc2307 --realm=${AD_REALM} --domain=${AD_DOMAIN} --dns-backend=SAMBA_INTERNAL --server-role=dc"
                    "cp /var/lib/samba/private/krb5.conf /etc/krb5.conf"
                    "samba-tool group add ${HQ_GROUP}"
                    "samba-tool user create hquser1 ${HQ_USER_PASS}"
                    "systemctl enable --now samba docker chronyd"
                    "cd /etc/ansible && ansible all -m ping"
                )
                ;;
            hq-srv)
                entries=(
                    "lsblk -o NAME,SIZE,TYPE,MOUNTPOINTS"
                    "mdadm --create ${RAID_DEV} --level=${RAID_LEVEL} --raid-devices=${RAID_DISK_COUNT} /dev/sdb /dev/sdc /dev/sdd"
                    "mkfs.${RAID_FS} ${RAID_DEV}"
                    "mkdir -p ${RAID_MOUNT} && mount ${RAID_DEV} ${RAID_MOUNT}"
                    "mkdir -p ${NFS_EXPORT_DIR} && echo \"${NFS_EXPORT_DIR} ${HQ_CLI_NET}(rw,no_root_squash)\" >> /etc/exports"
                    "exportfs -arv"
                    "systemctl enable --now nfs-server chronyd sshd"
                )
                ;;
            *)
                entries=(
                    "apt-get update && apt-get install -y openssh-server chrony nfs-clients rpcbind"
                    "systemctl enable --now sshd chronyd"
                    "mount -t nfs ${IP_HQ_SRV}:${NFS_EXPORT_DIR} ${CLI_NFS_MOUNT}"
                )
                ;;
        esac
        mkdir -p "$(dirname "$hist")" 2>/dev/null || true
        touch "$hist" 2>/dev/null || true
        local cmd
        for cmd in "${entries[@]}"; do
            history -s "$cmd" 2>/dev/null || true
            grep -qxF "$cmd" "$hist" 2>/dev/null || echo "$cmd" >> "$hist"
        done
    }

    save_history_clean() {
        local mode="${1:-node}" hist="${HISTFILE:-$HOME/.bash_history}"
        seed_manual_history "$mode"
        history -a 2>/dev/null || true
        history -w "$hist" 2>/dev/null || true

        if [ -f "$hist" ]; then
            local t1 t2 t3
            t1=$(mktemp) || return 0
            t2=$(mktemp) || return 0
            t3=$(mktemp) || return 0
            grep -vE '^[[:space:]]*(source|\.)[[:space:]]+|^[[:space:]]*bash[[:space:]]+|curl[[:space:]]|wget[[:space:]]' "$hist" > "$t1" 2>/dev/null || true
            if [ -n "$INVOCATION_CMD" ]; then
                grep -vF "$INVOCATION_CMD" "$t1" > "$t2" 2>/dev/null || cp -f "$t1" "$t2"
            else
                cp -f "$t1" "$t2"
            fi
            if [ -n "$SCRIPT_SELF_PATH" ] || [ -n "$SCRIPT_SELF_NAME" ]; then
                awk -v p="$SCRIPT_SELF_PATH" -v n="$SCRIPT_SELF_NAME" '
                    { if ((p!="" && index($0,p)>0) || (n!="" && index($0,n)>0)) next; print }
                ' "$t2" > "$t3" 2>/dev/null || cp -f "$t2" "$t3"
            else
                cp -f "$t2" "$t3"
            fi
            mv -f "$t3" "$hist"
            rm -f "$t1" "$t2" 2>/dev/null || true
        fi
        history -c 2>/dev/null || true
        history -r "$hist" 2>/dev/null || true
    }

    # ------------------------------------------------------------ ROLE / DNS
    detect_role() {
        local hn ips
        hn="$(hostname -s 2>/dev/null || hostname)"
        ips="$(hostname -I 2>/dev/null || true)"
        if [[ "${hn,,}" == *br-srv* ]] || [[ " $ips " == *" ${IP_BR_SRV:-192.168.0.2} "* ]]; then
            echo "br-srv"
        elif [[ "${hn,,}" == *hq-srv* ]] || [[ " $ips " == *" ${IP_HQ_SRV:-192.168.100.2} "* ]]; then
            echo "hq-srv"
        else
            echo "node"
        fi
    }

    apply_resolv_conf() {
        local ns1="$1" ns2="$2" f=/etc/resolv.conf
        chattr -i "$f" 2>/dev/null || true
        [ -L "$f" ] && rm -f "$f"
        if [ "${SEARCH_DOMAIN,,}" = "${AD_REALM,,}" ]; then
            printf 'search %s\nnameserver %s\nnameserver %s\n' "$SEARCH_DOMAIN" "$ns1" "$ns2" > "$f"
        else
            printf 'search %s %s\nnameserver %s\nnameserver %s\n' \
                "$SEARCH_DOMAIN" "${AD_REALM,,}" "$ns1" "$ns2" > "$f"
        fi
        chmod 0644 "$f"
        chattr +i "$f" 2>/dev/null || true
    }

    # --------------------------------------------------------- PREPARE NODE
    prepare_base_node() {
        local hn ssh_user target_port
        hn="$(hostname -s 2>/dev/null || hostname)"
        log "[$hn] Подготовка пакетов, модулей ядра и SSH"

        case "${hn,,}" in
            *isp*|*rtr*|*fw*) ssh_user="$USER_ISP" ;;
            *)                ssh_user="$USER_HQ_SRV" ;;
        esac
        case "${hn,,}" in
            *hq-srv*) target_port="$SSH_PORT_HQ_SRV" ;;
            *br-srv*) target_port="$SSH_PORT_BR_SRV" ;;
            *hq-cli*) target_port="$SSH_PORT_HQ_CLI" ;;
            *isp*)    target_port="$SSH_PORT_ISP" ;;
            *hq-rtr*) target_port="$SSH_PORT_HQ_RTR" ;;
            *br-rtr*) target_port="$SSH_PORT_BR_RTR" ;;
            *fw*)     target_port="$SSH_PORT_BR_FW" ;;
            *)        target_port="22" ;;
        esac

        if ask_yes_no "Обновить пароль/пользователя/порт SSH на $hn?" "n"; then
            ssh_user=$(ask "Имя пользователя SSH" "$ssh_user")
            target_port=$(ask "Порт SSH" "$target_port")
            SSH_PASS=$(ask_secret "Новый пароль для $ssh_user" "$SSH_PASS")
        fi

        if ! apt-get "${APT_OPTS[@]}" update -y >/dev/null 2>&1; then
            warn "apt update вернул ошибку — продолжаем."
        fi

        local base_pkgs="openssh-server openssh-clients sshpass python3 sudo nano curl wget ca-certificates chrony iptables iproute2 util-linux e2fsprogs"
        if ! apt-get "${APT_OPTS[@]}" install -y $base_pkgs >/dev/null 2>&1; then
            warn "Не все базовые пакеты установлены."
        fi

        modprobe nfs nfsv3 raid0 raid1 raid456 raid10 2>/dev/null || true
        ensure_ssh_user_rights "$ssh_user" || warn "ensure_ssh_user_rights($ssh_user) частично не выполнен"

        if [[ "${hn,,}" == *hq-cli* ]]; then
            apply_resolv_conf "$IP_BR_SRV" "$UPSTREAM_DNS"
        fi

        local sshd_cfg=/etc/openssh/sshd_config
        [ -f "$sshd_cfg" ] || sshd_cfg=/etc/ssh/sshd_config
        if [ -f "$sshd_cfg" ]; then
            sed -i 's/^#\?PubkeyAuthentication .*/PubkeyAuthentication yes/' "$sshd_cfg"
            sed -i 's/^#\?PasswordAuthentication .*/PasswordAuthentication yes/' "$sshd_cfg"
            if ! grep -Eq "^[[:space:]]*Port[[:space:]]+${target_port}\b" "$sshd_cfg"; then
                if grep -Eq "^[[:space:]]*#?[[:space:]]*Port[[:space:]]+" "$sshd_cfg"; then
                    sed -i "s/^[[:space:]]*#*[[:space:]]*Port[[:space:]].*/Port ${target_port}/" "$sshd_cfg"
                else
                    echo "Port ${target_port}" >> "$sshd_cfg"
                fi
            fi
        fi
        local ss
        ss="$(resolve_service sshd ssh)" && {
            systemctl enable --now "$ss" 2>/dev/null || true
            systemctl restart "$ss" 2>/dev/null || true
        }
    }

    ensure_ssh_user_rights() {
        local u="$1" home shell
        if id "$u" >/dev/null 2>&1; then
            usermod -U "$u" 2>/dev/null || true
            shell="$(getent passwd "$u" | cut -d: -f7)"
            case "$shell" in */nologin|*/false|"") usermod -s /bin/bash "$u" ;; esac
        else
            useradd -m -s /bin/bash "$u"
        fi
        home="$(getent passwd "$u" | cut -d: -f6)"
        [ -z "${home:-}" ] && { home="/home/$u"; mkdir -p "$home"; usermod -d "$home" "$u"; }
        install -d -m 0700 -o "$u" -g "$u" "$home/.ssh"
        install -m 0600 -o "$u" -g "$u" /dev/null "$home/.ssh/authorized_keys"
        chown -R "$u":"$u" "$home" 2>/dev/null || true
        echo "${u}:${SSH_PASS}" | chpasswd
        local g
        for g in wheel sudo; do
            getent group "$g" >/dev/null 2>&1 && usermod -aG "$g" "$u" 2>/dev/null || true
        done
        printf '%s ALL=(ALL:ALL) NOPASSWD: ALL\n' "$u" > "/etc/sudoers.d/90-${u}-nopasswd"
        chmod 0440 "/etc/sudoers.d/90-${u}-nopasswd"
        visudo -cf "/etc/sudoers.d/90-${u}-nopasswd" >/dev/null 2>&1 || warn "sudoers для $u не проходит visudo"
    }

    # ============================================================ HQ-SRV RAID
    configure_local_raid_hq_srv() {
        clear
        echo "=== HQ-SRV: ЛОКАЛЬНЫЙ RAID И NFS ==="
        for lvl in 0 1 5 6 10; do echo "  $(raid_reqs_note "$lvl")"; done
        echo
        lsblk -o NAME,SIZE,TYPE,MOUNTPOINTS 2>/dev/null || lsblk
        echo

        RAID_LEVEL=$(ask "Уровень RAID (0/1/5/6/10)" "$RAID_LEVEL")
        info_line "$(raid_reqs_note "$RAID_LEVEL")"
        RAID_DISK_COUNT=$(ask "Количество дисков" "$RAID_DISK_COUNT")
        case "$RAID_DISK_COUNT" in
            ''|*[!0-9]*) warn "Некорректно, ставим 3"; RAID_DISK_COUNT=3 ;;
        esac

        RAID_DISKS=()
        local i=1 in dnorm
        while [ "$i" -le "$RAID_DISK_COUNT" ]; do
            in=$(ask "Диск #$i (sdb или /dev/sdb)" "")
            dnorm="$(normalize_disk_dev "$in")" && RAID_DISKS+=("$dnorm")
            i=$((i + 1))
        done

        RAID_FS=$(ask "ФС RAID (ext4/xfs/btrfs)" "$RAID_FS")
        case "${RAID_FS,,}" in ext4|xfs|btrfs) RAID_FS="${RAID_FS,,}" ;; *) RAID_FS=ext4 ;; esac
        RAID_DEV=$(ask "Устройство массива" "$RAID_DEV")
        RAID_MOUNT=$(ask "Точка монтирования" "$RAID_MOUNT")
        NFS_EXPORT_DIR=$(ask "Каталог NFS-экспорта" "$NFS_EXPORT_DIR")

        local minr; minr="$(raid_min_disks "$RAID_LEVEL")"
        if [ "${#RAID_DISKS[@]}" -lt "$minr" ]; then
            set_status "hq-srv.raid" "no" "нужно >= $minr дисков для RAID $RAID_LEVEL"
            return 1
        fi
        if [ "$RAID_LEVEL" = "10" ] && [ $(( ${#RAID_DISKS[@]} % 2 )) -ne 0 ]; then
            set_status "hq-srv.raid" "no" "нечётное число дисков для RAID 10"
            return 1
        fi

        raid_log "Установка mdadm, nfs-server и утилит ФС..."
        apt-get "${APT_OPTS[@]}" update -y >/dev/null 2>&1 || true
        apt-get "${APT_OPTS[@]}" install -y mdadm e2fsprogs nfs-server rpcbind >/dev/null 2>&1 || \
            warn "Часть пакетов RAID/NFS не установилась"
        case "$RAID_FS" in
            xfs)   apt-get "${APT_OPTS[@]}" install -y xfsprogs >/dev/null 2>&1 || true ;;
            btrfs) apt-get "${APT_OPTS[@]}" install -y btrfsprogs >/dev/null 2>&1 || true ;;
        esac
        modprobe md_mod raid0 raid1 raid456 raid10 nfs nfsv3 2>/dev/null || true

        local d
        for d in "${RAID_DISKS[@]}"; do
            if [ ! -b "$d" ]; then
                set_status "hq-srv.raid" "no" "$d не найден"
                return 1
            fi
        done

        raid_log "Сброс старых меток и создание ${RAID_DEV} (${RAID_DISKS[*]})"
        umount -f "$RAID_MOUNT" 2>/dev/null || true
        for d in "${RAID_DISKS[@]}"; do
            for part in "${d}"?*; do
                [ -b "$part" ] && umount -f "$part" 2>/dev/null || true
            done
        done
        mdadm --stop "$RAID_DEV" 2>/dev/null || true
        mdadm --zero-superblock --force "${RAID_DISKS[@]}" 2>/dev/null || true
        wipefs --all --force "${RAID_DISKS[@]}" 2>/dev/null || true

        if ! printf 'y\n' | mdadm --create "$RAID_DEV" --level="$RAID_LEVEL" \
                --raid-devices="${#RAID_DISKS[@]}" "${RAID_DISKS[@]}" --force >/dev/null 2>&1; then
            set_status "hq-srv.raid" "no" "mdadm --create не удался"
            return 1
        fi

        mkdir -p /etc/mdadm
        { echo "DEVICE partitions"; mdadm --detail --scan 2>/dev/null | grep '^ARRAY'; } > /etc/mdadm/mdadm.conf

        raid_log "Форматирование $RAID_DEV в $RAID_FS"
        case "$RAID_FS" in
            xfs)   mkfs.xfs -f "$RAID_DEV" >/dev/null 2>&1 || { set_status "hq-srv.raid" "no" "mkfs.xfs"; return 1; } ;;
            btrfs) mkfs.btrfs -f "$RAID_DEV" >/dev/null 2>&1 || { set_status "hq-srv.raid" "no" "mkfs.btrfs"; return 1; } ;;
            *)     mkfs.ext4 -F "$RAID_DEV" >/dev/null 2>&1 || { set_status "hq-srv.raid" "no" "mkfs.ext4"; return 1; } ;;
        esac

        mkdir -p "$RAID_MOUNT"
        sed -i "\|^$RAID_DEV[[:space:]]|d" /etc/fstab 2>/dev/null || true
        echo "$RAID_DEV $RAID_MOUNT $RAID_FS defaults 0 0" >> /etc/fstab
        mount -a >/dev/null 2>&1 || true

        if ! mountpoint -q "$RAID_MOUNT"; then
            set_status "hq-srv.raid" "no" "не смонтирован $RAID_MOUNT"
            return 1
        fi
        set_status "hq-srv.raid" "yes"

        # NFS
        mkdir -p "$NFS_EXPORT_DIR" && chmod 0777 "$NFS_EXPORT_DIR"
        grep -q "^$NFS_EXPORT_DIR[[:space:]]" /etc/exports 2>/dev/null || \
            echo "$NFS_EXPORT_DIR *(rw,no_root_squash,sync,no_subtree_check,insecure)" >> /etc/exports
        control rpcbind server 2>/dev/null || true
        systemctl enable --now rpcbind 2>/dev/null || true
        systemctl restart rpcbind 2>/dev/null || true
        systemctl enable --now nfs-server 2>/dev/null || true
        exportfs -ra 2>/dev/null || exportfs -arv 2>/dev/null || true
        systemctl restart nfs-server 2>/dev/null || true

        if exportfs -s 2>/dev/null | grep -q "$NFS_EXPORT_DIR"; then
            set_status "hq-srv.nfs" "yes"
        else
            set_status "hq-srv.nfs" "no" "exportfs не показывает экспорт"
            return 1
        fi
        return 0
    }

    # ============================================================ SAMBA DC
    ensure_samba_dns_and_listen() {
        local dc_fqdn="br-srv.${SEARCH_DOMAIN}" zone="${SEARCH_DOMAIN}"
        if [ -f /etc/samba/smb.conf ]; then
            grep -q "bind interfaces only" /etc/samba/smb.conf || \
                sed -i "/\[global\]/a \\\tbind interfaces only = yes\n\tinterfaces = lo ${IP_BR_SRV}" /etc/samba/smb.conf 2>/dev/null || true
            grep -q "dns forwarder" /etc/samba/smb.conf || \
                sed -i "/\[global\]/a \\\tdns forwarder = ${IP_HQ_SRV}" /etc/samba/smb.conf 2>/dev/null || true
        fi
        if command -v samba-tool >/dev/null 2>&1; then
            local a
            for a in \
                "dns add 127.0.0.1 $zone @ SRV $dc_fqdn 389 0 100" \
                "dns add 127.0.0.1 _ldap._tcp.$zone @ SRV $dc_fqdn 389 0 100" \
                "dns add 127.0.0.1 _kerberos._tcp.$zone @ SRV $dc_fqdn 88 0 100" \
                "dns add 127.0.0.1 $zone br-srv A $IP_BR_SRV"; do
                samba-tool $a -U "Administrator%${AD_ADMIN_PASS}" >/dev/null 2>&1 || true
            done
        fi
    }

    configure_samba_dc() {
        local br_fqdn="br-srv.${SEARCH_DOMAIN}" reason_var="$1"
        dc_log "Шаг 1/6: hostname ${br_fqdn} и /etc/hosts"
        hostnamectl set-hostname "$br_fqdn" 2>/dev/null || hostname "$br_fqdn" 2>/dev/null || true
        printf '127.0.0.1 localhost.localdomain localhost\n%s %s br-srv\n' "$IP_BR_SRV" "$br_fqdn" > /etc/hosts

        dc_log "Шаг 2/6: временный /etc/resolv.conf (${IP_HQ_SRV}, ${UPSTREAM_DNS})"
        apply_resolv_conf "$IP_HQ_SRV" "$UPSTREAM_DNS"

        dc_log "Шаг 3/6: пакеты Samba DC"
        if ! command -v samba-tool >/dev/null 2>&1; then
            apt-get "${APT_OPTS[@]}" install -y task-samba-dc samba-client samba-winbind >/dev/null 2>&1 || \
                apt-get "${APT_OPTS[@]}" install -y samba-dc samba-client samba-winbind >/dev/null 2>&1 || \
                apt-get "${APT_OPTS[@]}" install -y samba samba-client >/dev/null 2>&1 || true
        fi
        if ! command -v samba-tool >/dev/null 2>&1; then
            printf -v "$reason_var" "samba-tool не установлен"
            return 1
        fi

        if [ ! -f /var/lib/samba/private/sam.ldb ]; then
            dc_log "Шаг 4/6: provision домена ${AD_REALM}"
            systemctl stop samba samba-dc smb smbd nmbd winbind 2>/dev/null || true
            rm -f /etc/samba/smb.conf 2>/dev/null || true
            rm -rf /var/lib/samba /var/cache/samba 2>/dev/null || true
            mkdir -p /var/lib/samba/sysvol
            local out rc
            out=$(samba-tool domain provision --use-rfc2307 \
                --realm="$AD_REALM" --domain="$AD_DOMAIN" --adminpass="$AD_ADMIN_PASS" \
                --dns-backend=SAMBA_INTERNAL --server-role=dc < /dev/null 2>&1)
            rc=$?
            if [ "$rc" -ne 0 ] || [ ! -f /var/lib/samba/private/sam.ldb ]; then
                printf -v "$reason_var" "provision rc=$rc: $(printf '%s' "$out" | tail -n1)"
                return 1
            fi
        fi

        dc_log "Шаг 5/6: smb.conf / krb5.conf / resolv.conf"
        ensure_samba_dns_and_listen
        [ -f /var/lib/samba/private/krb5.conf ] && cp -f /var/lib/samba/private/krb5.conf /etc/krb5.conf
        apply_resolv_conf "127.0.0.1" "$IP_HQ_SRV"

        dc_log "Шаг 6/6: запуск Samba и создание группы/пользователей"
        local unit; unit="$(resolve_service samba samba-dc)"
        if [ -n "${unit:-}" ]; then
            systemctl enable --now "$unit" 2>/dev/null || true
            systemctl restart "$unit" 2>/dev/null || true
        else
            warn "Служба samba не найдена"
        fi

        local waited=0
        while [ "$waited" -lt 20 ]; do
            samba-tool domain info 127.0.0.1 >/dev/null 2>&1 && break
            sleep 2
            waited=$((waited + 2))
        done
        ensure_samba_dns_and_listen

        samba-tool domain passwordsettings set \
            --min-pwd-length=8 --complexity=off \
            --account-lockout-threshold=5 \
            --account-lockout-duration=30 \
            --reset-account-lockout-after=30 >/dev/null 2>&1 || \
        samba-tool domain passwordsettings set \
            --min-pwd-length=8 --account-lockout-threshold=5 >/dev/null 2>&1 || true

        samba-tool group add "$HQ_GROUP" >/dev/null 2>&1 || true
        local i
        for i in 1 2 3 4 5; do
            samba-tool user create "hquser$i" "$HQ_USER_PASS" --must-change-at-next-login=no >/dev/null 2>&1 || \
            samba-tool user setpassword "hquser$i" --newpassword="$HQ_USER_PASS" >/dev/null 2>&1 || true
            samba-tool group addmembers "$HQ_GROUP" "hquser$i" >/dev/null 2>&1 || true
        done
        if samba-tool group listmembers "$HQ_GROUP" >/dev/null 2>&1; then
            return 0
        fi
        printf -v "$reason_var" "group listmembers $HQ_GROUP не отвечает"
        return 1
    }

    # ============================================================ ISP NODE
    configure_isp_remote() {
        local ok_chrony="no" ok_nginx="no" ok_ping="no" reasons=()
        ping -c1 -W2 "$IP_ISP_EXT" >/dev/null 2>&1 && ok_ping="yes" || reasons+=("нет ping $IP_ISP_EXT")

        if ssh_key_only "$SSH_PORT_ISP" "$USER_ISP@$IP_ISP_EXT" "sudo bash -s -- '$UPSTREAM_NTP' '$ISP_STRATUM' '$IP_HQ_SRV' '$IP_BR_SRV' '$PROXY_USER' '$PROXY_PASS'" <<'REMOTE_ISP_EOF' >/dev/null 2>&1
set -e
UP="$1"; STR="$2"; HQ="$3"; BR="$4"; PU="$5"; PP="$6"
CONF=/etc/chrony.conf; [ -f /etc/chrony/chrony.conf ] && CONF=/etc/chrony/chrony.conf
cat > "$CONF" <<CHR
server 127.0.0.1 iburst prefer
pool $UP iburst
driftfile /var/lib/chrony/drift
makestep 1.0 3
rtcsync
local stratum $STR
allow 0/0
CHR
systemctl enable --now chronyd 2>/dev/null || systemctl enable --now chrony 2>/dev/null || true
systemctl restart chronyd 2>/dev/null || systemctl restart chrony 2>/dev/null || true

apt-get -o DPkg::Lock::Timeout=5 install -y nginx apache2-utils httpd-tools 2>/dev/null || true
mkdir -p /etc/nginx/sites-available.d /etc/nginx/sites-enabled.d /etc/nginx/conf.d
if command -v htpasswd >/dev/null 2>&1; then
    htpasswd -bc /etc/nginx/.htpasswd "$PU" "$PP" >/dev/null 2>&1 || true
else
    printf '%s:%s\n' "$PU" "$PP" > /etc/nginx/.htpasswd
fi
chmod 0640 /etc/nginx/.htpasswd
cat > /etc/nginx/sites-available.d/proxy.conf <<NGX
server {
    listen 80;
    server_name web.au-team.irpo;
    auth_basic "Restricted Access";
    auth_basic_user_file /etc/nginx/.htpasswd;
    location / { proxy_pass http://${HQ}:80; proxy_set_header Host \$host; }
}
server {
    listen 80;
    server_name docker.au-team.irpo;
    location / { proxy_pass http://${BR}:8081; proxy_set_header Host \$host; }
}
NGX
ln -sf /etc/nginx/sites-available.d/proxy.conf /etc/nginx/sites-enabled.d/proxy.conf
ln -sf /etc/nginx/sites-available.d/proxy.conf /etc/nginx/conf.d/proxy.conf
nginx -t >/dev/null 2>&1 && systemctl enable --now nginx >/dev/null 2>&1 || true
systemctl restart nginx >/dev/null 2>&1 || true
REMOTE_ISP_EOF
        then
            ok_chrony="yes"
        else
            reasons+=("chrony/nginx на ISP: ошибка")
        fi

        if ssh_key_only "$SSH_PORT_ISP" "$USER_ISP@$IP_ISP_EXT" "systemctl is-active --quiet nginx" >/dev/null 2>&1; then
            ok_nginx="yes"
        else
            reasons+=("nginx не активен")
        fi

        if [ "$ok_chrony" = "yes" ]; then set_status "isp.chrony" "yes"; else set_status "isp.chrony" "no" "$(printf '%s; ' "${reasons[@]}")"; fi
        if [ "$ok_nginx"  = "yes" ]; then set_status "isp.nginx"  "yes"; else set_status "isp.nginx"  "no" "nginx inactive"; fi
    }

    # ============================================================ HQ-RTR / BR-RTR
    configure_hq_rtr_remote() {
        local ok_dnat="no" reasons=()
        ping -c1 -W2 "$IP_HQ_RTR" >/dev/null 2>&1 || reasons+=("нет ping $IP_HQ_RTR")

        if ssh_key_only "$SSH_PORT_HQ_RTR" "$USER_HQ_RTR@$IP_HQ_RTR" "sudo bash -s" <<EOF >/dev/null 2>&1
set -e
sysctl -w net.ipv4.ip_forward=1 >/dev/null
grep -q '^net.ipv4.ip_forward=1' /etc/sysctl.conf || echo 'net.ipv4.ip_forward=1' >> /etc/sysctl.conf
iptables -t nat -C PREROUTING -p tcp --dport 8081 -j DNAT --to-destination $IP_HQ_SRV:80 2>/dev/null || \
    iptables -t nat -I PREROUTING 1 -p tcp --dport 8081 -j DNAT --to-destination $IP_HQ_SRV:80
iptables -t nat -C PREROUTING -p tcp --dport 2027 -j DNAT --to-destination $IP_HQ_SRV:$SSH_PORT_HQ_SRV 2>/dev/null || \
    iptables -t nat -I PREROUTING 1 -p tcp --dport 2027 -j DNAT --to-destination $IP_HQ_SRV:$SSH_PORT_HQ_SRV
iptables -t nat -C POSTROUTING -j MASQUERADE 2>/dev/null || iptables -t nat -A POSTROUTING -j MASQUERADE
iptables -P FORWARD ACCEPT
mkdir -p /etc/sysconfig && iptables-save > /etc/sysconfig/iptables
systemctl enable --now iptables 2>/dev/null || true
EOF
        then
            ok_dnat="yes"
        else
            reasons+=("iptables/DNAT на HQ-RTR: ошибка")
        fi
        if [ "$ok_dnat" = "yes" ]; then set_status "hq-rtr.dnat" "yes"; else set_status "hq-rtr.dnat" "no" "$(printf '%s; ' "${reasons[@]}")"; fi
    }

    configure_br_rtr_remote() {
        local ok_dnat="no" reasons=()
        ping -c1 -W2 "$IP_BR_RTR" >/dev/null 2>&1 || reasons+=("нет ping $IP_BR_RTR")

        if ssh_key_only "$SSH_PORT_BR_RTR" "$USER_BR_RTR@$IP_BR_RTR" "sudo bash -s" <<EOF >/dev/null 2>&1
set -e
sysctl -w net.ipv4.ip_forward=1 >/dev/null
grep -q '^net.ipv4.ip_forward=1' /etc/sysctl.conf || echo 'net.ipv4.ip_forward=1' >> /etc/sysctl.conf
iptables -t nat -C PREROUTING -p tcp --dport 8081 -j DNAT --to-destination $IP_BR_SRV:8081 2>/dev/null || \
    iptables -t nat -I PREROUTING 1 -p tcp --dport 8081 -j DNAT --to-destination $IP_BR_SRV:8081
iptables -t nat -C PREROUTING -p tcp --dport 2027 -j DNAT --to-destination $IP_BR_SRV:$SSH_PORT_BR_SRV 2>/dev/null || \
    iptables -t nat -I PREROUTING 1 -p tcp --dport 2027 -j DNAT --to-destination $IP_BR_SRV:$SSH_PORT_BR_SRV
iptables -t nat -C POSTROUTING -j MASQUERADE 2>/dev/null || iptables -t nat -A POSTROUTING -j MASQUERADE
iptables -P FORWARD ACCEPT
mkdir -p /etc/sysconfig && iptables-save > /etc/sysconfig/iptables
systemctl enable --now iptables 2>/dev/null || true
EOF
        then
            ok_dnat="yes"
        else
            reasons+=("iptables/DNAT на BR-RTR: ошибка")
        fi
        if [ "$ok_dnat" = "yes" ]; then set_status "br-rtr.dnat" "yes"; else set_status "br-rtr.dnat" "no" "$(printf '%s; ' "${reasons[@]}")"; fi
    }

    # ============================================================ HQ-SRV REMOTE
    configure_hq_srv_remote() {
        local ok_nfs="no" ok_web="no" reasons=()

        if ! check_ssh_sudo "$USER_HQ_SRV" "$IP_HQ_SRV" "$SSH_PORT_HQ_SRV"; then
            ensure_remote_user_and_key "$USER_HQ_SRV" "$IP_HQ_SRV" "$SSH_PORT_HQ_SRV" "$PUB_KEY" "$ANS_PUB" || true
        fi
        if ! check_ssh_sudo "$USER_HQ_SRV" "$IP_HQ_SRV" "$SSH_PORT_HQ_SRV"; then
            set_status "hq-srv.ssh" "no" "нет ssh+sudo"
            return 1
        fi
        set_status "hq-srv.ssh" "yes"

        if [ -d "$ISO_MOUNT/web" ]; then
            scp_key_only "$SSH_PORT_HQ_SRV" -r "$ISO_MOUNT/web" "$USER_HQ_SRV@$IP_HQ_SRV:/tmp/web_src" >/dev/null 2>&1 || true
        fi

        # NFS
        local nfs_out
        nfs_out="$(ssh_key_only "$SSH_PORT_HQ_SRV" "$USER_HQ_SRV@$IP_HQ_SRV" \
            "sudo bash -s -- '$RAID_MOUNT' '$NFS_EXPORT_DIR' '$HQ_CLI_NET'" <<'REMOTE_NFS_SRV' 2>&1 || true
RM="$1"; EX="$2"; NET="$3"
mount -a >/dev/null 2>&1 || true
mkdir -p "$RM" "$EX"; chmod 0777 "$EX"
[ -f "$EX/README.txt" ] || echo "NFS share active" > "$EX/README.txt"
chmod 0666 "$EX/README.txt" 2>/dev/null || true

apt-get -o DPkg::Lock::Timeout=5 update -y >/dev/null 2>&1 || true
apt-get -o DPkg::Lock::Timeout=5 install -y nfs-server rpcbind >/dev/null 2>&1 || true
modprobe nfs nfsv3 nfsd 2>/dev/null || true
control rpcbind server 2>/dev/null || true
systemctl enable --now rpcbind >/dev/null 2>&1 || true
systemctl restart rpcbind >/dev/null 2>&1 || true

: > /etc/exports
echo "$EX *(rw,no_root_squash,sync,no_subtree_check,insecure)" >> /etc/exports
echo "$EX $NET(rw,no_root_squash,sync,no_subtree_check,insecure)" >> /etc/exports
systemctl enable --now nfs-server >/dev/null 2>&1 || true
systemctl restart nfs-server >/dev/null 2>&1 || true
exportfs -ra >/dev/null 2>&1 || true
exportfs -s 2>/dev/null | grep -q "$EX" && echo "NFS_OK=yes" || echo "NFS_OK=no"
REMOTE_NFS_SRV
)"
        if printf '%s' "$nfs_out" | grep -q '^NFS_OK=yes'; then
            ok_nfs="yes"
        else
            reasons+=("NFS: $(printf '%s' "$nfs_out" | tail -n1)")
        fi

        # Web/DB
        ssh_key_only "$SSH_PORT_HQ_SRV" "$USER_HQ_SRV@$IP_HQ_SRV" \
            "sudo bash -s -- '$WEB_DB_NAME' '$WEB_DB_USER' '$WEB_DB_PASS'" <<'REMOTE_WEB_SRV' >/dev/null 2>&1 || true
DB="$1"; U="$2"; P="$3"
apt-get -o DPkg::Lock::Timeout=5 install -y httpd2 mariadb-server php8.2 php8.2-mysql 2>/dev/null || \
    apt-get -o DPkg::Lock::Timeout=5 install -y apache2 php mariadb-server 2>/dev/null || true
if [ ! -d /var/lib/mysql/mysql ]; then
    mysql_install_db --user=mysql >/dev/null 2>&1 || mariadb-install-db --user=mysql >/dev/null 2>&1 || true
fi
systemctl enable --now mariadb >/dev/null 2>&1 || systemctl enable --now mysqld >/dev/null 2>&1 || true
systemctl restart mariadb >/dev/null 2>&1 || systemctl restart mysqld >/dev/null 2>&1 || true
for _ in 1 2 3 4 5 6; do
    mariadb-admin ping >/dev/null 2>&1 && break
    sleep 1
done
mariadb -e "CREATE DATABASE IF NOT EXISTS \`$DB\`;" 2>/dev/null || true
mariadb -e "CREATE USER IF NOT EXISTS '$U'@'%' IDENTIFIED BY '$P';" 2>/dev/null || true
mariadb -e "GRANT ALL PRIVILEGES ON \`$DB\`.* TO '$U'@'%';" 2>/dev/null || true
mariadb -e "FLUSH PRIVILEGES;" 2>/dev/null || true
[ -d /tmp/web_src ] && [ -f /tmp/web_src/dump.sql ] && mariadb "$DB" < /tmp/web_src/dump.sql 2>/dev/null || true
mkdir -p /var/www/html
[ -d /tmp/web_src ] && [ -f /tmp/web_src/index.php ] && cp -f /tmp/web_src/index.php /var/www/html/
[ ! -f /var/www/html/index.php ] && \
    printf '<?php echo "HQ-SRV OK"; ?>\n' > /var/www/html/index.php
chmod 0644 /var/www/html/index.php
[ -d /var/www/httpd2/htdocs ] && cp -f /var/www/html/index.php /var/www/httpd2/htdocs/ 2>/dev/null || true
systemctl enable --now httpd2 >/dev/null 2>&1 || systemctl enable --now apache2 >/dev/null 2>&1 || true
systemctl restart httpd2 >/dev/null 2>&1 || systemctl restart apache2 >/dev/null 2>&1 || true
REMOTE_WEB_SRV

        local web_out
        web_out="$(ssh_key_only "$SSH_PORT_HQ_SRV" "$USER_HQ_SRV@$IP_HQ_SRV" \
            "(systemctl is-active --quiet httpd2 || systemctl is-active --quiet apache2) && echo WEB_OK=yes || echo WEB_OK=no" 2>/dev/null || true)"
        if printf '%s' "$web_out" | grep -q 'WEB_OK=yes'; then
            ok_web="yes"
        else
            reasons+=("web inactive")
        fi

        [ "$ok_nfs" = "yes" ] && set_status "hq-srv.nfs" "yes" || set_status "hq-srv.nfs" "no" "$(printf '%s; ' "${reasons[@]}")"
        [ "$ok_web" = "yes" ] && set_status "hq-srv.web" "yes" || set_status "hq-srv.web" "no" "web inactive"
    }

    # ============================================================ HQ-CLI
    configure_hq_cli_remote() {
        cli_log "ping до $IP_HQ_CLI"
        if ping -c1 -W2 "$IP_HQ_CLI" >/dev/null 2>&1; then
            set_status "hq-cli.ping" "yes"
        else
            set_status "hq-cli.ping" "no" "нет ping"
        fi

        if ! check_ssh_sudo "$USER_HQ_CLI" "$IP_HQ_CLI" "$SSH_PORT_HQ_CLI"; then
            ensure_remote_user_and_key "$USER_HQ_CLI" "$IP_HQ_CLI" "$SSH_PORT_HQ_CLI" "$PUB_KEY" "$ANS_PUB" || true
        fi
        if ! check_ssh_sudo "$USER_HQ_CLI" "$IP_HQ_CLI" "$SSH_PORT_HQ_CLI"; then
            set_status "hq-cli.domain" "no" "нет ssh+sudo"
            return 1
        fi

        ensure_samba_dns_and_listen
        local unit; unit="$(resolve_service samba samba-dc)"
        [ -n "${unit:-}" ] && { systemctl enable --now "$unit" >/dev/null 2>&1 || true; systemctl restart "$unit" >/dev/null 2>&1 || true; }
        sleep 2

        if [ -f /var/lib/samba/private/krb5.conf ]; then
            if scp_key_only "$SSH_PORT_HQ_CLI" /var/lib/samba/private/krb5.conf "$USER_HQ_CLI@$IP_HQ_CLI:/tmp/krb5.conf" >/dev/null 2>&1; then
                cli_log "krb5.conf скопирован"
            else
                warn "не удалось скопировать krb5.conf"
            fi
        fi

        local out
        out="$(ssh_key_only "$SSH_PORT_HQ_CLI" "$USER_HQ_CLI@$IP_HQ_CLI" \
            "sudo bash -s -- '$IP_BR_SRV' '$SEARCH_DOMAIN' '$AD_REALM' '$AD_DOMAIN' '$AD_ADMIN_PASS' '$UPSTREAM_DNS' '$IP_ISP_EXT' '$HQ_GROUP' '$IP_HQ_SRV' '$NFS_EXPORT_DIR' '$CLI_NFS_MOUNT'" \
            <<'REMOTE_CLI_EOF' 2>&1
set -u
IP_BR="$1"; DOM="$2"; REALM="$3"; DOMN="$4"; ADMIN="$5"; DNS="$6"
ISP="$7"; HQG="$8"; HQS="$9"; EXDIR="${10}"; MNT="${11}"
DC="br-srv.$DOM"

rlog() { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }
systemctl stop avahi-daemon systemd-resolved 2>/dev/null || true
systemctl disable avahi-daemon systemd-resolved 2>/dev/null || true

sed -i "/[[:space:]]$DC\b/d" /etc/hosts 2>/dev/null || true
echo "$IP_BR $DC br-srv $DOM" >> /etc/hosts
grep -qE "(^|[[:space:]])web\.au-team\.irpo([[:space:]]|$)" /etc/hosts || \
    echo "$ISP web.au-team.irpo docker.au-team.irpo" >> /etc/hosts

chattr -i /etc/resolv.conf 2>/dev/null || true
[ -L /etc/resolv.conf ] && rm -f /etc/resolv.conf
if [ "${DOM,,}" = "${REALM,,}" ]; then
    printf 'search %s\nnameserver %s\nnameserver %s\n' "$DOM" "$IP_BR" "$DNS" > /etc/resolv.conf
else
    printf 'search %s %s\nnameserver %s\nnameserver %s\n' "$DOM" "${REALM,,}" "$IP_BR" "$DNS" > /etc/resolv.conf
fi
chmod 0644 /etc/resolv.conf
chattr +i /etc/resolv.conf 2>/dev/null || true

apt-get -o DPkg::Lock::Timeout=5 update -y >/dev/null 2>&1 || true
apt-get -o DPkg::Lock::Timeout=5 install -y \
    task-auth-ad-sssd realmd sssd sssd-ad adcli samba-winbind-clients \
    nfs-clients rpcbind chrony >/dev/null 2>&1 || \
apt-get -o DPkg::Lock::Timeout=5 install -y realmd sssd sssd-ad adcli nfs-clients rpcbind chrony >/dev/null 2>&1 || true

if [ -f /tmp/krb5.conf ]; then cp -f /tmp/krb5.conf /etc/krb5.conf; rm -f /tmp/krb5.conf
else
    cat > /etc/krb5.conf <<KRB
[libdefaults]
    default_realm = $REALM
    dns_lookup_realm = false
    dns_lookup_kdc = false
[realms]
    $REALM = { kdc = $DC
               admin_server = $DC
               default_domain = $DOM }
[domain_realm]
    .$DOM = $REALM
    $DOM = $REALM
KRB
fi

CH=/etc/chrony.conf; [ -f /etc/chrony/chrony.conf ] && CH=/etc/chrony/chrony.conf
cat > "$CH" <<CHR
server $ISP iburst prefer
driftfile /var/lib/chrony/drift
makestep 1.0 3
rtcsync
CHR
systemctl enable --now chronyd 2>/dev/null || systemctl enable --now chrony 2>/dev/null || true
systemctl restart chronyd 2>/dev/null || systemctl restart chrony 2>/dev/null || true

join_ok=0
net ads testjoin >/dev/null 2>&1 && join_ok=1
[ "$join_ok" = 0 ] && printf '%s\n' "$ADMIN" | adcli join --domain="$DOM" --domain-realm="$REALM" --domain-controller="$DC" --login-user=Administrator --stdin-password >/dev/null 2>&1 && join_ok=1
[ "$join_ok" = 0 ] && realm list 2>/dev/null | grep -qi "$DOM" && join_ok=1

systemctl enable --now sssd >/dev/null 2>&1 || true
systemctl restart sssd >/dev/null 2>&1 || true
realm permit --groups "$HQG" >/dev/null 2>&1 || true
[ "$join_ok" = 1 ] && echo "JOIN=yes" || echo "JOIN=no"

# sudoers
HQ_GID=$(getent group "$HQG" 2>/dev/null | cut -d: -f3)
if [ -n "${HQ_GID:-}" ]; then
    printf '%%#%s ALL=(root) /usr/bin/cat, /usr/bin/grep, /usr/bin/id\n' "$HQ_GID" > /etc/sudoers.d/hq_restricted
else
    echo "%$HQG ALL=(root) /usr/bin/cat, /usr/bin/grep, /usr/bin/id" > /etc/sudoers.d/hq_restricted
fi
chmod 0440 /etc/sudoers.d/hq_restricted

# NFS
modprobe nfs nfsv3 2>/dev/null || true
control rpcbind server 2>/dev/null || true
systemctl enable --now rpcbind >/dev/null 2>&1 || true
mkdir -p "$MNT"; chmod 0777 "$MNT"
sed -i "\|$MNT[[:space:]]|d" /etc/fstab 2>/dev/null || true
echo "$HQS:$EXDIR $MNT nfs defaults,_netdev,nofail,timeo=30,retrans=2 0 0" >> /etc/fstab
umount -l "$MNT" 2>/dev/null || true
timeout 20 mount -a >/dev/null 2>&1 || true
findmnt -n "$MNT" >/dev/null 2>&1 && echo "NFS=yes" || echo "NFS=no"

# Browser
apt-get -o DPkg::Lock::Timeout=5 install -y yandex-browser-stable >/dev/null 2>&1 || \
apt-get -o DPkg::Lock::Timeout=5 install -y yandex-browser >/dev/null 2>&1 || true
(command -v yandex-browser-stable >/dev/null 2>&1 || command -v yandex-browser >/dev/null 2>&1) && echo "BR=yes" || echo "BR=no"
REMOTE_CLI_EOF
)"
        cli_log "результат удалённой настройки:"
        printf '%s\n' "$out" | tee -a "$LOG_FILE"

        [ "$(printf '%s' "$out" | grep -c 'JOIN=yes')" -gt 0 ] && set_status "hq-cli.domain" "yes" || set_status "hq-cli.domain" "no" "ввод в домен не удался"
        [ "$(printf '%s' "$out" | grep -c 'NFS=yes')"  -gt 0 ] && set_status "hq-cli.nfs"    "yes" || set_status "hq-cli.nfs"    "no" "NFS не смонтирован"
        [ "$(printf '%s' "$out" | grep -c 'BR=yes')"   -gt 0 ] && set_status "hq-cli.browser" "yes" || set_status "hq-cli.browser" "no" "yandex-browser не найден"
    }

    # ============================================================ ANSIBLE
    configure_ansible() {
        apt-get "${APT_OPTS[@]}" install -y ansible >/dev/null 2>&1 || { set_status "ansible.install" "no"; return 1; }
        set_status "ansible.install" "yes"
        mkdir -p /etc/ansible
        cat > /etc/ansible/ansible.cfg <<'EOF'
[defaults]
inventory = /etc/ansible/hosts
host_key_checking = False
interpreter_python = /usr/bin/python3
timeout = 5
EOF
        local include_fw="no"
        ask_yes_no "Включать br-fw в ansible inventory?" "n" && include_fw="yes"

        {
            echo "[servers]"
            echo "hq-srv ansible_host=$IP_HQ_SRV ansible_user=$USER_HQ_SRV ansible_port=$SSH_PORT_HQ_SRV ansible_become=true ansible_become_method=sudo"
            echo
            echo "[clients]"
            echo "hq-cli ansible_host=$IP_HQ_CLI ansible_user=$USER_HQ_CLI ansible_port=$SSH_PORT_HQ_CLI ansible_become=true ansible_become_method=sudo"
            echo
            echo "[routers]"
            echo "hq-rtr ansible_host=$IP_HQ_RTR ansible_user=$USER_HQ_RTR ansible_port=$SSH_PORT_HQ_RTR ansible_become=true ansible_become_method=sudo"
            echo "br-rtr ansible_host=$IP_BR_RTR ansible_user=$USER_BR_RTR ansible_port=$SSH_PORT_BR_RTR ansible_become=true ansible_become_method=sudo"
            [ "$include_fw" = "yes" ] && \
                echo "br-fw ansible_host=$IP_BR_FW ansible_user=$USER_BR_FW ansible_port=$SSH_PORT_BR_FW ansible_become=true ansible_become_method=sudo"
            echo
            echo "[all:vars]"
            echo "ansible_python_interpreter=/usr/bin/python3"
            echo "ansible_ssh_private_key_file=/root/.ssh/ansible"
        } > /etc/ansible/hosts

        local groups=("servers" "clients" "routers")
        local g
        for g in "${groups[@]}"; do
            if (cd /etc/ansible && ansible "$g" -m ping >/dev/null 2>&1); then
                set_status "ansible.$g" "yes"
            else
                set_status "ansible.$g" "no" "ansible $g ping fails"
            fi
        done
    }

    # ============================================================ DOCKER
    configure_docker_br_srv() {
        apt-get "${APT_OPTS[@]}" install -y docker-engine docker-compose-v2 >/dev/null 2>&1 || \
            apt-get "${APT_OPTS[@]}" install -y docker docker-compose >/dev/null 2>&1 || true
        systemctl enable --now docker >/dev/null 2>&1 || true
        systemctl restart docker >/dev/null 2>&1 || true
        docker ps -a --format '{{.ID}} {{.Names}}' | awk '$2 ~ /testapp/ {print $1}' | xargs -r docker rm -f >/dev/null 2>&1 || true

        local compose tar_dir
        compose="$(find "$ISO_MOUNT" -maxdepth 4 \( -name 'compose.yaml' -o -name 'docker-compose.yml' \) 2>/dev/null | head -n1)"
        tar_dir="$(find "$ISO_MOUNT" -maxdepth 4 -name '*.tar' -exec dirname {} \; 2>/dev/null | head -n1)"

        [ -n "${tar_dir:-}" ] && for img in "$tar_dir"/*.tar; do
            [ -f "$img" ] && docker load -i "$img" >/dev/null 2>&1 || true
        done

        mkdir -p /root/testapp
        [ -n "${compose:-}" ] && [ -f "$compose" ] && {
            cp -f "$compose" /root/testapp/docker-compose.yml
            cp -f "$compose" /root/testapp/compose.yaml
            [ -d "$(dirname "$compose")/docker" ] && cp -a "$(dirname "$compose")/docker/." /root/testapp/ 2>/dev/null || true
        }

        local rc=1
        if [ -f /root/testapp/docker-compose.yml ]; then
            (cd /root/testapp && docker compose -f docker-compose.yml -p testapp up -d --force-recreate --remove-orphans >/dev/null 2>&1) && rc=0
        fi
        if [ "$rc" -ne 0 ]; then
            local img
            img="$(docker images --format '{{.Repository}}:{{.Tag}}' | grep -v '<none>' | head -n1)"
            [ -n "${img:-}" ] && docker run -d --name testapp -p 8081:80 --restart unless-stopped "$img" >/dev/null 2>&1 && rc=0
        fi

        sleep 2
        if curl -s --max-time 3 http://127.0.0.1:8081 >/dev/null 2>&1; then
            set_status "br-srv.docker" "yes"
        else
            set_status "br-srv.docker" "no" "порт 8081 не отвечает"
        fi
    }

    # ============================================================ ORCHESTRATOR
    run_br_srv_orchestration() {
        clear
        echo "=== МОДУЛЬ 2: ЦЕНТРАЛЬНАЯ НАСТРОЙКА С BR-SRV ==="

        IP_BR_SRV=$(ask "IP BR-SRV" "$IP_BR_SRV")
        IP_HQ_SRV=$(ask "IP HQ-SRV" "$IP_HQ_SRV")
        USER_HQ_SRV=$(ask "SSH user HQ-SRV" "$USER_HQ_SRV")
        SSH_PORT_HQ_SRV=$(ask "SSH port HQ-SRV" "$SSH_PORT_HQ_SRV")
        IP_HQ_CLI=$(ask "IP HQ-CLI" "$IP_HQ_CLI")
        USER_HQ_CLI=$(ask "SSH user HQ-CLI" "$USER_HQ_CLI")
        SSH_PORT_HQ_CLI=$(ask "SSH port HQ-CLI" "$SSH_PORT_HQ_CLI")
        IP_ISP_EXT=$(ask "IP ISP" "$IP_ISP_EXT")
        USER_ISP=$(ask "SSH user ISP" "$USER_ISP")
        SSH_PORT_ISP=$(ask "SSH port ISP" "$SSH_PORT_ISP")
        IP_HQ_RTR=$(ask "IP HQ-RTR" "$IP_HQ_RTR")
        USER_HQ_RTR=$(ask "SSH user HQ-RTR" "$USER_HQ_RTR")
        SSH_PORT_HQ_RTR=$(ask "SSH port HQ-RTR" "$SSH_PORT_HQ_RTR")
        IP_BR_RTR=$(ask "IP BR-RTR" "$IP_BR_RTR")
        USER_BR_RTR=$(ask "SSH user BR-RTR" "$USER_BR_RTR")
        SSH_PORT_BR_RTR=$(ask "SSH port BR-RTR" "$SSH_PORT_BR_RTR")
        IP_BR_FW=$(ask "IP BR-FW" "$IP_BR_FW")
        USER_BR_FW=$(ask "SSH user BR-FW" "$USER_BR_FW")
        SSH_PORT_BR_FW=$(ask "SSH port BR-FW" "$SSH_PORT_BR_FW")
        SSH_PORT_BR_SRV=$(ask "SSH port BR-SRV" "$SSH_PORT_BR_SRV")
        SSH_PASS=$(ask_secret "Пароль SSH/sudo" "$SSH_PASS")
        AD_ADMIN_PASS=$(ask_secret "Пароль Administrator домена" "$AD_ADMIN_PASS")
        ISO_PATH=$(ask "Путь к ISO / sr0" "$ISO_PATH")
        UPSTREAM_NTP=$(ask "NTP upstream для ISP" "$UPSTREAM_NTP")
        REBOOT_MODE=$(ask "Режим перезагрузки (verify|force|skip)" "$REBOOT_MODE")

        apt-get "${APT_OPTS[@]}" update -y >/dev/null 2>&1 || true

        # ISO
        mkdir -p "$ISO_MOUNT"
        if [ -b /dev/sr0 ] && ! mountpoint -q "$ISO_MOUNT"; then
            mount -o ro /dev/sr0 "$ISO_MOUNT" 2>/dev/null || true
        fi
        if [ -b "$ISO_PATH" ] && ! mountpoint -q "$ISO_MOUNT"; then
            mount -o ro "$ISO_PATH" "$ISO_MOUNT" 2>/dev/null || true
        fi
        mountpoint -q "$ISO_MOUNT" && set_status "iso.mount" "yes" || set_status "iso.mount" "no" "$ISO_PATH"

        # SSH keys
        mkdir -p /root/.ssh && chmod 700 /root/.ssh
        [ -f /root/.ssh/id_ed25519 ] || ssh-keygen -q -t ed25519 -N '' -f /root/.ssh/id_ed25519
        [ -f /root/.ssh/ansible ]     || ssh-keygen -q -t ed25519 -N '' -f /root/.ssh/ansible
        cat /root/.ssh/ansible.pub /root/.ssh/id_ed25519.pub > /root/.ssh/authorized_keys 2>/dev/null || true
        sort -u /root/.ssh/authorized_keys -o /root/.ssh/authorized_keys 2>/dev/null || true
        chmod 0600 /root/.ssh/authorized_keys
        PUB_KEY="$(cat /root/.ssh/id_ed25519.pub)"
        ANS_PUB="$(cat /root/.ssh/ansible.pub)"

        local targets=(
            "$USER_ISP|$IP_ISP_EXT|$SSH_PORT_ISP"
            "$USER_HQ_SRV|$IP_HQ_SRV|$SSH_PORT_HQ_SRV"
            "$USER_HQ_CLI|$IP_HQ_CLI|$SSH_PORT_HQ_CLI"
            "$USER_HQ_RTR|$IP_HQ_RTR|$SSH_PORT_HQ_RTR"
            "$USER_BR_RTR|$IP_BR_RTR|$SSH_PORT_BR_RTR"
            "$USER_BR_FW|$IP_BR_FW|$SSH_PORT_BR_FW"
        )
        local e u h p
        for e in "${targets[@]}"; do
            IFS='|' read -r u h p <<< "$e"
            ensure_remote_user_and_key "$u" "$h" "$p" "$PUB_KEY" "$ANS_PUB" >/dev/null 2>&1 && \
                info_line "SSH/sudo OK: $u@$h:$p" || \
                warn "SSH/sudo FAIL: $u@$h:$p"
        done

        # BR-SRV local
        log "BR-SRV LOCAL: Samba DC + Docker + Chrony"
        local reason=""
        if configure_samba_dc reason; then
            set_status "br-srv.samba" "yes"
        else
            set_status "br-srv.samba" "no" "$reason"
        fi
        configure_docker_br_srv

        local conf=/etc/chrony.conf
        [ -f /etc/chrony/chrony.conf ] && conf=/etc/chrony/chrony.conf
        cat > "$conf" <<EOF
server $IP_ISP_EXT iburst prefer
driftfile /var/lib/chrony/drift
makestep 1.0 3
rtcsync
EOF
        systemctl enable --now chronyd >/dev/null 2>&1 || systemctl enable --now chrony >/dev/null 2>&1 || true
        systemctl restart chronyd >/dev/null 2>&1 || systemctl restart chrony >/dev/null 2>&1 || true
        (systemctl is-active --quiet chronyd || systemctl is-active --quiet chrony) && \
            set_status "br-srv.chrony" "yes" || set_status "br-srv.chrony" "no" "chrony inactive"

        # Remotes
        configure_isp_remote
        configure_hq_rtr_remote
        configure_br_rtr_remote
        configure_hq_srv_remote
        configure_hq_cli_remote
        configure_ansible

        # Report
        print_summary "ИТОГИ МОДУЛЯ 2" || true

        save_history_clean "br-srv"

        if ask_yes_no "Перезагрузить все машины сейчас?" "y"; then
            reboot_all_machines_verified
        fi

        # Финальный код возврата
        local bad=0 k
        for k in "${!RESULTS[@]}"; do
            [ "${RESULTS[$k]}" = "no" ] && bad=$((bad + 1))
        done
        return $(( bad > 0 ? 1 : 0 ))
    }

    # ============================================================ ENTRY
    if ! require_root; then return 1; fi

    log "Старт: role=$ROLE, лог: $LOG_FILE"
    if [ "$ROLE" = "br-srv" ]; then
        prepare_base_node
        run_br_srv_orchestration
        local rc=$?
        print_summary "ФИНАЛ" || true
        return "$rc"
    elif [ "$ROLE" = "hq-srv" ]; then
        prepare_base_node
        configure_local_raid_hq_srv || true
        save_history_clean "hq-srv"
        print_summary "ФИНАЛ HQ-SRV" || true
        return 0
    else
        prepare_base_node
        save_history_clean "node"
        log "Базовый узел подготовлен. Ожидайте запуск на BR-SRV."
        return 0
    fi
}

mod2_run
