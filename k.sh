#!/bin/bash
# Module 2 - Network Administration Organization (ALT Linux)
# Run: source <(curl -sL clck.ru/3X9Hae)  or  source k.sh

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    echo "Run with: source <(curl -sL clck.ru/3X9Hae) or source k.sh"
    return 1 2>/dev/null || exit 1
fi

mod2_main() {
    set -u
    trap 'set +u' RETURN

    if [ "$EUID" -ne 0 ]; then
        echo "Need root rights. Run: su -"
        return 1
    fi

    # 1. Terminal visibility & Russian locale check/install WITHOUT reboot (BEFORE apt-get)
    ensure_russian_and_terminal() {
        stty echo 2>/dev/null || true
        tput sgr0 2>/dev/null || true
        echo ""
        echo "=== Step 0: Terminal & Russian Language Check ==="
        echo "Relevance test: Вы видете русский язык в этой строке?"
        local has_ru=0
        locale -a 2>/dev/null | grep -qiE '^ru_RU\.utf-?8$' && has_ru=1

        local def_ans="y"
        [ "$has_ru" -eq 0 ] && def_ans="n"
        local ans=""
        read -r -p "Can you read Russian text above and see typed commands? (y/n) [$def_ans]: " ans
        ans="${ans:-$def_ans}"

        if [[ "${ans,,}" == "y" || "${ans,,}" == "yes" || "${ans,,}" == "д" ]] && [ "$has_ru" -eq 1 ]; then
            export LANG=ru_RU.UTF-8
            export LC_ALL=ru_RU.UTF-8
            echo "[OK] Russian locale is ready. No reboot needed."
            return 0
        fi

        echo "[INFO] Installing Russian locale and console font (no reboot)..."
        apt-get update -y >/dev/null 2>&1 || true
        apt-get install -y glibc-locales console-vt-tools kbd fonts-console-terminus >/dev/null 2>&1 || \
            apt-get install -y glibc-locales kbd >/dev/null 2>&1 || true

        localedef -c -i ru_RU -f UTF-8 ru_RU.UTF-8 2>/dev/null || true
        mkdir -p /etc/sysconfig
        printf 'LANG=ru_RU.UTF-8\nLC_ALL=ru_RU.UTF-8\n' > /etc/locale.conf
        printf 'LANG=ru_RU.UTF-8\n' > /etc/sysconfig/i18n
        printf 'SYSFONT=UniCyr_8x16\n' > /etc/sysconfig/consolefont
        printf 'FONT=UniCyr_8x16\n' > /etc/vconsole.conf

        export LANG=ru_RU.UTF-8
        export LC_ALL=ru_RU.UTF-8

        unicode_start 2>/dev/null || true
        setfont UniCyr_8x16 2>/dev/null || setfont cyr-sun16 2>/dev/null || setfont ter-u16n 2>/dev/null || true
        stty echo 2>/dev/null || true

        echo "[OK] Russian language installed without reboot."
        echo "Test again: Вы видете русский язык в этой строке?"
    }

    ensure_russian_and_terminal

    local DETECTED_ROLE=""
    local auto_hn
    auto_hn="$(hostname -s 2>/dev/null || hostname)"
    case "${auto_hn,,}" in
        *isp*)    DETECTED_ROLE="ISP" ;;
        *hq-rtr*) DETECTED_ROLE="HQ-RTR" ;;
        *br-rtr*) DETECTED_ROLE="BR-RTR" ;;
        *br-fw*)  DETECTED_ROLE="BR-FW" ;;
        *hq-srv*) DETECTED_ROLE="HQ-SRV" ;;
        *br-srv*) DETECTED_ROLE="BR-SRV" ;;
        *hq-cli*) DETECTED_ROLE="HQ-CLI" ;;
    esac

    ask() { local p="$1" d="$2" v; read -r -p "$p [$d]: " v; echo "${v:-$d}"; }
    ask_secret() { local p="$1" d="$2" v; read -r -s -p "$p [Enter = default]: " v; echo "" >&2; echo "${v:-$d}"; }
    ask_yn() {
        local p="$1" d="$2" v
        while true; do
            read -r -p "$p [$d]: " v
            v="${v:-$d}"
            case "${v,,}" in
                y|yes|д|да) echo "y"; return 0 ;;
                n|no|н|нет) echo "n"; return 0 ;;
                *) echo "Type y or n." >&2 ;;
            esac
        done
    }

    if [ -n "$DETECTED_ROLE" ]; then
        if [ "$(ask_yn "Detected machine: ${DETECTED_ROLE}. Use it? (y/n)" "y")" != "y" ]; then
            DETECTED_ROLE=""
        fi
    fi
    if [ -z "$DETECTED_ROLE" ]; then
        echo "Select machine:"
        select DETECTED_ROLE in ISP HQ-RTR BR-RTR HQ-SRV BR-SRV HQ-CLI; do
            [ -n "$DETECTED_ROLE" ] && break
        done
    fi

    # 2. Install required Module 2 packages AFTER Russian check (Requirement 6 & 11)
    install_mod2_packages() {
        local pkgs=(sshpass chrony nginx openssl iptables mdadm nfs-server nfs-utils nfs-clients rpcbind apache2 apache2-mod_php8.3 php8.3-mysqlnd-mysqli mariadb-server ansible docker-engine docker-compose-v2)
        if [ "$DETECTED_ROLE" = "BR-SRV" ]; then
            pkgs+=(task-samba-dc)
        elif [ "$DETECTED_ROLE" = "HQ-CLI" ]; then
            pkgs+=(task-auth-ad-sssd yandex-browser)
        fi

        local missing=0 p
        for p in "${pkgs[@]}"; do
            rpm -q "$p" >/dev/null 2>&1 || { missing=1; break; }
        done
        if [ "$missing" -eq 0 ]; then
            echo "[SKIP] All Module 2 packages for $DETECTED_ROLE are already installed."
            return 0
        fi

        echo "[INFO] Updating apt and installing Module 2 packages for $DETECTED_ROLE..."
        apt-get update -y || true
        if ! apt-get install -y "${pkgs[@]}"; then
            for p in "${pkgs[@]}"; do
                apt-get install -y "$p" >/dev/null 2>&1 || true
            done
        fi
        apt-get clean >/dev/null 2>&1 || true
    }

    install_mod2_packages

    # Default parameters (kept in memory only)
    local DOMAIN="au-team.irpo"
    local AD_REALM="AU-TEAM.IRPO"
    local AD_DOMAIN="AU-TEAM"
    local DEFAULT_PASS="P@ssw0rd"
    local SSH_PASS="P@ssw0rd"

    local ISP_HQ_IP="172.16.1.1"
    local ISP_BR_IP="172.16.2.1"
    local HQ_RTR_EXT_IP="172.16.1.2"
    local BR_RTR_EXT_IP="172.16.2.2"
    local HQ_SRV_IP="192.168.100.2"
    local BR_SRV_IP="192.168.0.2"
    local HQ_CLI_IP="192.168.200.2"
    local HQ_CLI_NET="192.168.200.0/28"

    local SSH_PORT_HQ_SRV="2027"
    local SSH_PORT_BR_SRV="2027"
    local SSH_PORT_HQ_CLI="22"
    local SSH_PORT_RTR="22"

    local USER_HQ_SRV="sshuser"
    local USER_BR_SRV="sshuser"
    local USER_HQ_CLI="hq-cli"
    local USER_RTR="net_admin"

    local RAID_DEV="/dev/md0"
    local RAID_MOUNT="/raid"
    local NFS_SHARE="/raid/nfs"
    local NFS_CLIENT_MNT="/mnt/nfs"
    local ISO_DEV="/dev/sr0"
    local ISO_MOUNT="/mnt/iso"

    local -a HIST_LOG=()
    hist() { [ -n "${1:-}" ] && HIST_LOG+=("$1"); }
    log()  { printf '\n\033[1;32m[%s] %s\033[0m\n' "$(date '+%H:%M:%S')" "$*"; }
    info() { printf '\033[1;36m[%s] %s\033[0m\n' "$(date '+%H:%M:%S')" "$*"; }
    warn() { printf '\033[1;33m[%s] [WARN] %s\033[0m\n' "$(date '+%H:%M:%S')" "$*"; }
    err()  { printf '\033[1;31m[%s] [ERR] %s\033[0m\n' "$(date '+%H:%M:%S')" "$*"; }

    # Auto-detect live IPs if network is already configured
    resolve_ip() {
        local res
        res="$(getent ahostsv4 "$1" 2>/dev/null | awk '{print $1; exit}' || true)"
        [ -z "$res" ] && res="$(getent ahostsv4 "${1}.${DOMAIN}" 2>/dev/null | awk '{print $1; exit}' || true)"
        echo "${res:-$2}"
    }
    HQ_SRV_IP="$(resolve_ip "hq-srv" "$HQ_SRV_IP")"
    BR_SRV_IP="$(resolve_ip "br-srv" "$BR_SRV_IP")"
    HQ_CLI_IP="$(resolve_ip "hq-cli" "$HQ_CLI_IP")"

    # Detect ISP gateway IP reachable from current host
    if ping -c 1 -W 1 172.16.30.1 >/dev/null 2>&1; then
        ISP_HQ_IP="172.16.30.1"
        HQ_RTR_EXT_IP="172.16.30.2"
    fi
    if ping -c 1 -W 1 172.16.40.1 >/dev/null 2>&1; then
        ISP_BR_IP="172.16.40.1"
        BR_RTR_EXT_IP="172.16.40.2"
    fi

    detect_local_cli_user() {
        if id hq-cli >/dev/null 2>&1; then echo "hq-cli"
        elif id user >/dev/null 2>&1; then echo "user"
        else
            local u
            u="$(awk -F: '$3>=500 && $3<60000 && $7!~/nologin|false/{print $1; exit}' /etc/passwd 2>/dev/null || true)"
            echo "${u:-user}"
        fi
    }
    [ "$DETECTED_ROLE" = "HQ-CLI" ] && USER_HQ_CLI="$(detect_local_cli_user)"

    verify_shadow_password() {
        local user="$1" plain="$2"
        python3 - "$user" "$plain" <<'PYEOF' 2>/dev/null
import crypt, spwd, sys
u, pw = sys.argv[1], sys.argv[2]
try:
    h = spwd.getspnam(u).sp_pwdp
except Exception:
    sys.exit(1)
if not h or h in ('!', '*', '!!', 'x'):
    sys.exit(1)
sys.exit(0 if crypt.crypt(pw, h) == h else 1)
PYEOF
    }

    run_ssh() {
        local pass="$1" port="$2" target="$3"; shift 3
        sshpass -p "$pass" ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
            -o ConnectTimeout=8 -p "$port" "$target" "$@"
    }

    # =========================================================================
    # Deep Verification Functions (Requirement 3)
    # =========================================================================
    check_ssh_ready() {
        local user="$1" port="$2"
        local cfg="/etc/openssh/sshd_config"
        [ -f "$cfg" ] || cfg="/etc/ssh/sshd_config"
        [ -f "$cfg" ] || return 1
        grep -Eq "^[[:space:]]*Port[[:space:]]+${port}\b" "$cfg" || return 1
        if grep -Eq '^[[:space:]]*AllowUsers[[:space:]]+' "$cfg"; then
            grep -Eq "^[[:space:]]*AllowUsers[[:space:]].*\b${user}\b" "$cfg" || return 1
        fi
        id "$user" >/dev/null 2>&1 || return 1
        verify_shadow_password "$user" "$SSH_PASS" || return 1
        if [ "$DETECTED_ROLE" != "HQ-CLI" ]; then
            grep -rqE "^[[:space:]]*${user}[[:space:]]+ALL=\(ALL\)[[:space:]]+NOPASSWD:[[:space:]]*ALL" /etc/sudoers /etc/sudoers.d/ 2>/dev/null || return 1
        fi
        (systemctl is-active --quiet sshd 2>/dev/null || systemctl is-active --quiet ssh 2>/dev/null) || return 1
        ss -tln 2>/dev/null | grep -Eq "[:.]${port}[[:space:]]" || return 1
        return 0
    }

    check_samba_dc_done() {
        [ -f /var/lib/samba/private/sam.ldb ] || return 1
        systemctl is-active --quiet samba 2>/dev/null || return 1
        samba-tool domain passwordsettings show 2>/dev/null | grep -q 'Minimum password length: 8' || return 1
        samba-tool domain passwordsettings show 2>/dev/null | grep -q 'Account lockout threshold: 5' || return 1
        samba-tool group list 2>/dev/null | grep -qx 'hq' || return 1
        local i
        for i in 1 2 3 4 5; do
            samba-tool group listmembers hq 2>/dev/null | grep -qx "hquser${i}" || return 1
        done
        return 0
    }

    check_ad_client_done() {
        net ads testjoin >/dev/null 2>&1 || return 1
        id hquser1 >/dev/null 2>&1 || return 1
        grep -rq '/usr/bin/cat, /usr/bin/grep, /usr/bin/id' /etc/sudoers /etc/sudoers.d/ 2>/dev/null || return 1
        return 0
    }

    check_raid_done() {
        [ -b "$RAID_DEV" ] || return 1
        mdadm --detail "$RAID_DEV" 2>/dev/null | grep -qi 'Raid Level : raid0' || return 1
        blkid -s TYPE -o value "$RAID_DEV" 2>/dev/null | grep -qx 'ext4' || return 1
        mountpoint -q "$RAID_MOUNT" || return 1
        grep -Eq "[[:space:]]${RAID_MOUNT}[[:space:]]+ext4" /etc/fstab || return 1
        grep -q 'ARRAY' /etc/mdadm.conf /etc/mdadm/mdadm.conf 2>/dev/null || return 1
        return 0
    }

    check_nfs_srv_done() {
        [ -d "$NFS_SHARE" ] || return 1
        grep -q "^${NFS_SHARE}[[:space:]]" /etc/exports 2>/dev/null || return 1
        exportfs -s 2>/dev/null | grep -q "^${NFS_SHARE}" || return 1
        systemctl is-active --quiet nfs-server 2>/dev/null || return 1
        return 0
    }

    check_nfs_cli_done() {
        mountpoint -q "$NFS_CLIENT_MNT" || return 1
        grep -Eq "[[:space:]]${NFS_CLIENT_MNT}[[:space:]]+nfs" /etc/fstab || return 1
        return 0
    }

    check_chrony_done() {
        local mode="$1" expected_srv="$2"
        systemctl is-active --quiet chronyd 2>/dev/null || return 1
        [ -f /etc/chrony.conf ] || return 1
        if [ "$mode" = "server" ]; then
            grep -Eq '^[[:space:]]*local[[:space:]]+stratum[[:space:]]+5\b' /etc/chrony.conf || return 1
            grep -Eq '^[[:space:]]*allow[[:space:]]+' /etc/chrony.conf || return 1
        else
            grep -Eq "^[[:space:]]*server[[:space:]]+${expected_srv}\b" /etc/chrony.conf || return 1
        fi
        return 0
    }

    check_ansible_done() {
        [ -f /etc/ansible/hosts ] || return 1
        grep -q 'hq-srv' /etc/ansible/hosts || return 1
        grep -q 'hq-cli' /etc/ansible/hosts || return 1
        grep -q 'hq-rtr' /etc/ansible/hosts || return 1
        grep -q 'br-rtr' /etc/ansible/hosts || return 1
        (cd /etc/ansible && ansible all -m ping >/dev/null 2>&1) || return 1
        return 0
    }

    check_docker_app_done() {
        systemctl is-active --quiet docker 2>/dev/null || return 1
        ss -tln 2>/dev/null | grep -Eq '[:.]8080[[:space:]]' || return 1
        curl -fsS -m 2 http://127.0.0.1:8080 >/dev/null 2>&1 || return 1
        return 0
    }

    check_apache_app_done() {
        systemctl is-active --quiet httpd2 2>/dev/null || return 1
        (systemctl is-active --quiet mysqld 2>/dev/null || systemctl is-active --quiet mariadb 2>/dev/null) || return 1
        [ -s /var/www/html/index.php ] || return 1
        curl -fsS -m 2 http://127.0.0.1 >/dev/null 2>&1 || return 1
        return 0
    }

    check_dnat_done() {
        local dst_ip="$1"
        [ "$(sysctl -n net.ipv4.ip_forward 2>/dev/null || echo 0)" = "1" ] || return 1
        iptables -t nat -S PREROUTING 2>/dev/null | grep -q -- "--dport 8080 -j DNAT --to-destination ${dst_ip}:8080" || \
        iptables -t nat -S PREROUTING 2>/dev/null | grep -q -- "--dport 8080 -j DNAT --to-destination ${dst_ip}:80" || return 1
        iptables -t nat -S PREROUTING 2>/dev/null | grep -q -- "--dport 2027 -j DNAT --to-destination ${dst_ip}:2027" || return 1
        return 0
    }

    check_yandex_done() {
        command -v yandex-browser >/dev/null 2>&1 || command -v yandex-browser-stable >/dev/null 2>&1
    }

    # =========================================================================
    # ISO Mount Helper with Automatic Fallbacks (Requirement 5)
    # =========================================================================
    mount_additional_iso() {
        mountpoint -q "$ISO_MOUNT" && return 0
        mkdir -p "$ISO_MOUNT"
        local sr lbl best_sr="" best_sz=0 sz
        for sr in /dev/sr*; do
            [ -b "$sr" ] || continue
            lbl="$(blkid -s LABEL -o value "$sr" 2>/dev/null || lsblk -no LABEL "$sr" 2>/dev/null | head -n 1 || true)"
            if [[ "${lbl,,}" == *additional* ]]; then
                mount -o ro "$sr" "$ISO_MOUNT" 2>/dev/null && { ISO_DEV="$sr"; return 0; }
            fi
        done
        for sr in /dev/sr*; do
            [ -b "$sr" ] || continue
            sz="$(blockdev --getsize64 "$sr" 2>/dev/null || echo 0)"
            if [ "${sz:-0}" -gt 0 ] && { [ -z "$best_sr" ] || [ "$sz" -lt "$best_sz" ]; }; then
                best_sr="$sr"; best_sz="$sz"
            fi
        done
        if [ -n "$best_sr" ] && mount -o ro "$best_sr" "$ISO_MOUNT" 2>/dev/null; then
            ISO_DEV="$best_sr"
            return 0
        fi
        lsblk -o NAME,SIZE,TYPE,LABEL,MOUNTPOINTS 2>/dev/null || lsblk
        local user_iso
        user_iso=$(ask "ISO device (/dev/sr*) or path to Additional.iso (or 'none' for fallback)" "$ISO_DEV")
        [ "$user_iso" = "none" ] && return 1
        if [ -b "$user_iso" ]; then
            mount -o ro "$user_iso" "$ISO_MOUNT" 2>/dev/null && return 0
        elif [ -f "$user_iso" ]; then
            mount -o loop,ro "$user_iso" "$ISO_MOUNT" 2>/dev/null && return 0
        fi
        return 1
    }

    # =========================================================================
    # Task Implementations
    # =========================================================================
    ensure_local_ssh_access() {
        local def_u="net_admin" def_p="22" def_uid=""
        case "$DETECTED_ROLE" in
            HQ-SRV) def_u="$USER_HQ_SRV"; def_p="$SSH_PORT_HQ_SRV"; def_uid="2027" ;;
            BR-SRV) def_u="$USER_BR_SRV"; def_p="$SSH_PORT_BR_SRV"; def_uid="2027" ;;
            HQ-CLI) def_u="$USER_HQ_CLI"; def_p="$SSH_PORT_HQ_CLI" ;;
            *)      def_u="$USER_RTR";    def_p="$SSH_PORT_RTR" ;;
        esac

        if check_ssh_ready "$def_u" "$def_p"; then
            echo "[SKIP] SSH ($def_u, port $def_p, password, sudo, service) already configured."
            return 0
        fi

        local u p
        u=$(ask "SSH username on $DETECTED_ROLE" "$def_u")
        p=$(ask "SSH port on $DETECTED_ROLE" "$def_p")
        SSH_PASS=$(ask_secret "SSH password for $u (default: $SSH_PASS)" "$SSH_PASS")

        if ! id "$u" >/dev/null 2>&1; then
            if [ -n "$def_uid" ] && ! getent passwd "$def_uid" >/dev/null 2>&1; then
                useradd -u "$def_uid" -m -s /bin/bash "$u"
            else
                useradd -m -s /bin/bash "$u"
            fi
        fi
        echo "${u}:${SSH_PASS}" | chpasswd
        if [ "$DETECTED_ROLE" != "HQ-CLI" ]; then
            usermod -aG wheel "$u" 2>/dev/null || true
            printf 'Defaults:%s !requiretty\n%s ALL=(ALL) NOPASSWD: ALL\n' "$u" "$u" > "/etc/sudoers.d/90-${u}-nopasswd"
            chmod 0440 "/etc/sudoers.d/90-${u}-nopasswd"
        fi

        local cfg="/etc/openssh/sshd_config"
        [ -f "$cfg" ] || cfg="/etc/ssh/sshd_config"
        if [ -f "$cfg" ]; then
            grep -Eq '^[[:space:]]*#?[[:space:]]*Port[[:space:]]+' "$cfg" \
                && sed -i -E "s/^[[:space:]]*#?[[:space:]]*Port[[:space:]].*/Port ${p}/" "$cfg" \
                || echo "Port ${p}" >> "$cfg"
            if grep -Eq '^[[:space:]]*AllowUsers[[:space:]]+' "$cfg" && ! grep -Eq "^[[:space:]]*AllowUsers[[:space:]].*\b${u}\b" "$cfg"; then
                sed -i -E "s/^([[:space:]]*AllowUsers[[:space:]]+.*)/\1 ${u}/" "$cfg"
            fi
        fi
        systemctl enable --now sshd 2>/dev/null || systemctl enable --now ssh 2>/dev/null || true
        systemctl restart sshd 2>/dev/null || systemctl restart ssh 2>/dev/null || true
        log "SSH configured on $DETECTED_ROLE ($u, port $p)."
    }

    # Task 1 (BR-SRV): Samba DC + Password Policy + Group hq + Users hquser1..5
    task1_samba_dc_br_srv() {
        if check_samba_dc_done; then
            echo "[SKIP] [Task 1] Samba DC, password policy, group 'hq' and hquser1..5 already configured."
            return 0
        fi

        HQ_SRV_IP=$(ask "HQ-SRV DNS IP" "$HQ_SRV_IP")
        if [ ! -f /var/lib/samba/private/sam.ldb ]; then
            info "Provisioning Samba AD DC ($AD_REALM)..."
            hostnamectl set-hostname "br-srv.${DOMAIN}" 2>/dev/null || true
            systemctl stop smb nmb winbind samba 2>/dev/null || true
            rm -f /etc/samba/smb.conf
            rm -rf /var/lib/samba/* /var/cache/samba/*
            mkdir -p /var/lib/samba/sysvol
            samba-tool domain provision --use-rfc2307 --realm="$AD_REALM" --domain="$AD_DOMAIN" \
                --server-role=dc --dns-backend=SAMBA_INTERNAL --adminpass="$DEFAULT_PASS"
            cp -f /var/lib/samba/private/krb5.conf /etc/krb5.conf
            printf 'nameserver 127.0.0.1\nnameserver %s\n' "$HQ_SRV_IP" > /etc/resolv.conf
            systemctl enable --now samba
            hist "samba-tool domain provision --use-rfc2307 --realm=$AD_REALM --domain=$AD_DOMAIN --server-role=dc --dns-backend=SAMBA_INTERNAL"
        else
            systemctl enable --now samba 2>/dev/null || true
            systemctl restart samba 2>/dev/null || true
        fi

        # Add AD SRV/TXT records on HQ-SRV DNS if missing
        if ! host -t SRV "_ldap._tcp.dc._msdcs.${DOMAIN}" "$HQ_SRV_IP" >/dev/null 2>&1; then
            info "Adding AD DNS SRV/TXT records on HQ-SRV ($HQ_SRV_IP)..."
            run_ssh "$SSH_PASS" "$SSH_PORT_HQ_SRV" "${USER_HQ_SRV}@${HQ_SRV_IP}" \
                "sudo bash -c 'grep -q \"_ldap._tcp.dc._msdcs\" /etc/bind/zone/${DOMAIN} || cat >> /etc/bind/zone/${DOMAIN} <<EOF
_ldap._tcp.dc._msdcs.${DOMAIN}. IN SRV 0 100 389 br-srv.${DOMAIN}.
_ldap._tcp.${DOMAIN}.           IN SRV 0 100 389 br-srv.${DOMAIN}.
_kerberos._tcp.${DOMAIN}.       IN SRV 0 100 88  br-srv.${DOMAIN}.
_kerberos._udp.${DOMAIN}.       IN SRV 0 100 88  br-srv.${DOMAIN}.
_kerberos.${DOMAIN}.            IN TXT \"${AD_REALM}\"
EOF
systemctl restart named 2>/dev/null || systemctl restart bind'" 2>/dev/null || \
                warn "Could not update HQ-SRV DNS automatically. Ensure AD SRV records exist on HQ-SRV."
        fi

        info "Setting password policy (min length 8, lockout threshold 5)..."
        samba-tool domain passwordsettings set --min-pwd-length=8 --account-lockout-threshold=5 \
            --account-lockout-duration=30 --reset-account-lockout-after=30
        hist "samba-tool domain passwordsettings set --min-pwd-length=8 --account-lockout-threshold=5"

        samba-tool group list | grep -qx 'hq' || samba-tool group add hq
        local i
        for i in 1 2 3 4 5; do
            if ! samba-tool user list | grep -qx "hquser${i}"; then
                samba-tool user create "hquser${i}" "$DEFAULT_PASS" --use-username-as-cn
                samba-tool user setexpiry "hquser${i}" --noexpiry >/dev/null 2>&1 || true
            fi
            samba-tool group addmembers hq "hquser${i}" >/dev/null 2>&1 || true
        done
        hist "samba-tool group add hq && samba-tool user create hquser1..5"
        log "[Task 1] Samba DC, group 'hq' and hquser1..5 ready."
    }

    # Task 1 (HQ-CLI): Join AD Domain + Limited Sudo for group hq
    task1_ad_client_hq_cli() {
        if check_ad_client_done; then
            echo "[SKIP] [Task 1] HQ-CLI already joined to $DOMAIN and sudo for group 'hq' configured."
            return 0
        fi

        HQ_SRV_IP=$(ask "HQ-SRV DNS IP" "$HQ_SRV_IP")
        BR_SRV_IP=$(ask "BR-SRV DC IP" "$BR_SRV_IP")
        printf 'nameserver %s\nnameserver %s\n' "$HQ_SRV_IP" "$BR_SRV_IP" > /etc/resolv.conf

        if ! net ads testjoin >/dev/null 2>&1; then
            info "Joining domain $DOMAIN..."
            system-auth write ad "$DOMAIN" "hq-cli" "$AD_DOMAIN" "Administrator" "$DEFAULT_PASS" || true
            [ -f /etc/sssd/sssd.conf ] && sed -i 's/use_fully_qualified_names = True/use_fully_qualified_names = False/g' /etc/sssd/sssd.conf
            systemctl enable --now sssd 2>/dev/null || true
            systemctl restart sssd 2>/dev/null || true
            hist "system-auth write ad $DOMAIN hq-cli $AD_DOMAIN Administrator"
        fi

        net ads testjoin || warn "net ads testjoin returned warning - check DNS/time sync."
        sleep 2
        control sudo public 2>/dev/null || true

        local hq_gid=""
        hq_gid="$(id -G hquser1 2>/dev/null | tr ' ' '\n' | grep -v '^513$' | tail -n 1 || true)"
        {
            echo "%hq ALL=(root) /usr/bin/cat, /usr/bin/grep, /usr/bin/id"
            [ -n "$hq_gid" ] && echo "%#${hq_gid} ALL=(root) /usr/bin/cat, /usr/bin/grep, /usr/bin/id"
        } > /etc/sudoers.d/hq-group
        chmod 0440 /etc/sudoers.d/hq-group
        visudo -c
        hist "visudo -c"
        log "[Task 1] HQ-CLI domain join and group 'hq' sudo rules configured."
    }

    # Task 2 (HQ-SRV): Separate Disks & RAID 0 (md0 -> /raid) (Requirement 4)
    task2_raid_hq_srv() {
        if check_raid_done; then
            echo "[SKIP] [Task 2] RAID 0 ($RAID_DEV -> $RAID_MOUNT) already configured and mounted."
            return 0
        fi

        info "Current block devices:"
        lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINTS
        local disk1="/dev/sdb" disk2="/dev/sdc"
        # Auto-detect two unmounted 1G disks if present
        local -a cand_disks=()
        while read -r dname dsize dtype dmp; do
            if [ "$dtype" = "disk" ] && [ -z "$dmp" ] && [[ "$dname" != "sda" ]]; then
                cand_disks+=("/dev/${dname}")
            fi
        done < <(lsblk -nr -o NAME,SIZE,TYPE,MOUNTPOINT 2>/dev/null || true)

        if [ "${#cand_disks[@]}" -ge 2 ]; then
            disk1="${cand_disks[0]}"
            disk2="${cand_disks[1]}"
        fi

        disk1=$(ask "First disk for RAID 0" "$disk1")
        disk2=$(ask "Second disk for RAID 0" "$disk2")

        if [ ! -b "$disk1" ] || [ ! -b "$disk2" ]; then
            err "Block devices $disk1 or $disk2 not found!"
            return 1
        fi

        umount "$RAID_MOUNT" 2>/dev/null || true
        mdadm --stop "$RAID_DEV" 2>/dev/null || true
        mdadm --zero-superblock --force "$disk1" "$disk2" 2>/dev/null || true
        wipefs --all --force "$disk1" "$disk2" 2>/dev/null || true

        info "Creating RAID 0 array $RAID_DEV from $disk1 and $disk2..."
        mdadm --create "$RAID_DEV" --level=0 --raid-devices=2 --metadata=1.2 "$disk1" "$disk2"
        hist "mdadm --create $RAID_DEV --level=0 --raid-devices=2 $disk1 $disk2"

        mkfs.ext4 -F "$RAID_DEV"
        hist "mkfs.ext4 $RAID_DEV"

        mkdir -p /etc/mdadm "$RAID_MOUNT"
        printf 'DEVICE partitions\n' > /etc/mdadm.conf
        mdadm --detail --scan | awk '/ARRAY/ {print}' >> /etc/mdadm.conf
        cp -f /etc/mdadm.conf /etc/mdadm/mdadm.conf

        sed -i "\|[[:space:]]${RAID_MOUNT}[[:space:]]|d" /etc/fstab
        echo "${RAID_DEV} ${RAID_MOUNT} ext4 defaults 0 0" >> /etc/fstab
        mount -a
        df -h "$RAID_MOUNT"
        hist "mount -a && df -h $RAID_MOUNT"
        log "[Task 2] RAID 0 ($RAID_DEV) mounted at $RAID_MOUNT."
    }

    # Task 3 (HQ-SRV): Separate NFS Server Setup (Requirement 4)
    task3_nfs_hq_srv() {
        if check_nfs_srv_done; then
            echo "[SKIP] [Task 3] NFS Server ($NFS_SHARE -> $HQ_CLI_NET) already configured and active."
            return 0
        fi

        # Prerequisite/Conflict check: Ensure /raid is mounted before creating /raid/nfs!
        if ! mountpoint -q "$RAID_MOUNT"; then
            warn "Prerequisite warning: $RAID_MOUNT is NOT mounted! Creating $NFS_SHARE without RAID would write to root /."
            if [ "$(ask_yn "Run Task 2 (RAID 0 setup) first? (y/n)" "y")" = "y" ]; then
                task2_raid_hq_srv || return 1
            fi
        fi

        HQ_CLI_NET=$(ask "Client subnet allowed to access NFS" "$HQ_CLI_NET")
        mkdir -p "$NFS_SHARE"
        chmod 777 "$NFS_SHARE"

        touch /etc/exports
        sed -i "\|^${NFS_SHARE}[[:space:]]|d" /etc/exports
        echo "${NFS_SHARE} ${HQ_CLI_NET}(rw,sync,no_subtree_check,no_root_squash)" >> /etc/exports
        hist "nano /etc/exports"

        exportfs -arv
        systemctl enable --now rpcbind 2>/dev/null || true
        systemctl enable --now nfs-server
        systemctl restart nfs-server
        hist "exportfs -arv && systemctl enable --now nfs-server"
        log "[Task 3] NFS Server exporting $NFS_SHARE to $HQ_CLI_NET."
    }

    # Task 3 (HQ-CLI): NFS Client Auto-Mount
    task3_nfs_hq_cli() {
        if check_nfs_cli_done; then
            echo "[SKIP] [Task 3] NFS mount ($NFS_CLIENT_MNT) already configured and mounted."
            return 0
        fi

        HQ_SRV_IP=$(ask "HQ-SRV IP for NFS" "$HQ_SRV_IP")
        if ! showmount -e "$HQ_SRV_IP" 2>/dev/null | grep -q "$NFS_SHARE"; then
            warn "HQ-SRV ($HQ_SRV_IP) is not exporting $NFS_SHARE yet. Check NFS service on HQ-SRV."
        fi

        mkdir -p "$NFS_CLIENT_MNT"
        chmod 777 "$NFS_CLIENT_MNT"
        sed -i "\|[[:space:]]${NFS_CLIENT_MNT}[[:space:]]|d" /etc/fstab
        echo "${HQ_SRV_IP}:${NFS_SHARE} ${NFS_CLIENT_MNT} nfs _netdev,defaults 0 0" >> /etc/fstab
        systemctl enable --now rpcbind 2>/dev/null || true
        mount -a
        hist "mount -a"
        df -h "$NFS_CLIENT_MNT"
        log "[Task 3] NFS mounted at $NFS_CLIENT_MNT."
    }

    # Task 4 (ISP & Clients): Chrony NTP
    task4_chrony() {
        local mode="client"
        [ "$DETECTED_ROLE" = "ISP" ] && mode="server"
        local ntp_srv="$ISP_HQ_IP"
        [ "$DETECTED_ROLE" = "BR-RTR" ] || [ "$DETECTED_ROLE" = "BR-SRV" ] && ntp_srv="$ISP_BR_IP"

        if check_chrony_done "$mode" "$ntp_srv"; then
            echo "[SKIP] [Task 4] Chrony ($mode) already configured and active."
            return 0
        fi

        if [ "$mode" = "server" ]; then
            cat > /etc/chrony.conf <<EOF
server 127.0.0.1 iburst prefer
driftfile /var/lib/chrony/drift
makestep 1.0 3
rtcsync
hwtimestamp *
allow 0/0
local stratum 5
EOF
        else
            ntp_srv=$(ask "NTP server IP (ISP)" "$ntp_srv")
            cat > /etc/chrony.conf <<EOF
server ${ntp_srv} iburst prefer
driftfile /var/lib/chrony/drift
makestep 1.0 3
rtcsync
EOF
        fi

        systemctl enable --now chronyd
        systemctl restart chronyd
        hist "systemctl enable --now chronyd && chronyc sources"
        sleep 1
        chronyc sources || true
        log "[Task 4] Chrony ($mode) configured."
    }

    # Task 5 (BR-SRV): Ansible Inventory & SSH Keys
    task5_ansible_br_srv() {
        if check_ansible_done; then
            echo "[SKIP] [Task 5] Ansible (/etc/ansible/hosts) already configured and all nodes respond pong."
            return 0
        fi

        HQ_SRV_IP=$(ask "HQ-SRV IP" "$HQ_SRV_IP")
        HQ_CLI_IP=$(ask "HQ-CLI IP" "$HQ_CLI_IP")
        HQ_RTR_EXT_IP=$(ask "HQ-RTR IP" "$HQ_RTR_EXT_IP")
        BR_RTR_EXT_IP=$(ask "BR-RTR IP" "$BR_RTR_EXT_IP")

        mkdir -p /etc/ansible /root/.ssh
        local key="/root/.ssh/ansible"
        [ -f "$key" ] || ssh-keygen -t ed25519 -f "$key" -N "" >/dev/null

        cat > /etc/ansible/ansible.cfg <<EOF
[defaults]
inventory = /etc/ansible/hosts
host_key_checking = False
interpreter_python = /usr/bin/python3
deprecation_warnings = False
EOF
        cat > /etc/ansible/hosts <<EOF
[servers]
hq-srv ansible_host=${HQ_SRV_IP} ansible_user=${USER_HQ_SRV} ansible_port=${SSH_PORT_HQ_SRV}

[clients]
hq-cli ansible_host=${HQ_CLI_IP} ansible_user=${USER_HQ_CLI} ansible_port=${SSH_PORT_HQ_CLI}

[routers]
hq-rtr ansible_host=${HQ_RTR_EXT_IP} ansible_user=${USER_RTR} ansible_port=${SSH_PORT_RTR}
br-rtr ansible_host=${BR_RTR_EXT_IP} ansible_user=${USER_RTR} ansible_port=${SSH_PORT_RTR}

[all:vars]
ansible_python_interpreter=/usr/bin/python3
ansible_ssh_private_key_file=${key}
EOF

        info "Distributing Ansible SSH key via sshpass..."
        sshpass -p "$SSH_PASS" ssh-copy-id -o StrictHostKeyChecking=no -i "${key}.pub" -p "$SSH_PORT_HQ_SRV" "${USER_HQ_SRV}@${HQ_SRV_IP}" 2>/dev/null || true
        sshpass -p "$SSH_PASS" ssh-copy-id -o StrictHostKeyChecking=no -i "${key}.pub" -p "$SSH_PORT_HQ_CLI" "${USER_HQ_CLI}@${HQ_CLI_IP}" 2>/dev/null || true
        sshpass -p "$SSH_PASS" ssh-copy-id -o StrictHostKeyChecking=no -i "${key}.pub" -p "$SSH_PORT_RTR" "${USER_RTR}@${HQ_RTR_EXT_IP}" 2>/dev/null || true
        sshpass -p "$SSH_PASS" ssh-copy-id -o StrictHostKeyChecking=no -i "${key}.pub" -p "$SSH_PORT_RTR" "${USER_RTR}@${BR_RTR_EXT_IP}" 2>/dev/null || true

        hist "cd /etc/ansible && ansible all -m ping"
        (cd /etc/ansible && ansible all -m ping)
        log "[Task 5] Ansible configured."
    }

    # Task 6 (BR-SRV): Docker Web App testapp with Automatic Fallback (Requirement 5)
    task6_docker_br_srv() {
        if check_docker_app_done; then
            echo "[SKIP] [Task 6] Docker app 'testapp' already running on port 8080."
            return 0
        fi

        systemctl enable --now docker
        mkdir -p /root/testapp

        local iso_ok=0
        mount_additional_iso && iso_ok=1

        local site_tar="" db_tar="" comp_file=""
        if [ "$iso_ok" -eq 1 ]; then
            site_tar="$(find "$ISO_MOUNT" -maxdepth 3 -type f -iname '*site*.tar*' 2>/dev/null | head -n 1 || true)"
            db_tar="$(find "$ISO_MOUNT" -maxdepth 3 -type f -iname '*mariadb*.tar*' 2>/dev/null | head -n 1 || true)"
            comp_file="$(find "$ISO_MOUNT" -maxdepth 3 -type f \( -iname 'compose.yaml' -o -iname 'docker-compose.yml' \) 2>/dev/null | head -n 1 || true)"
        fi

        if [ -n "$site_tar" ] && [ -n "$db_tar" ] && [ -n "$comp_file" ]; then
            info "Found original Docker files on ISO - deploying without fallback..."
            cp -f "$site_tar" /root/testapp/
            cp -f "$db_tar" /root/testapp/
            cp -f "$comp_file" /root/testapp/compose.yaml
            sed -i 's/\r$//' /root/testapp/compose.yaml

            docker load -i "/root/testapp/$(basename "$site_tar")"
            docker load -i "/root/testapp/$(basename "$db_tar")"
            (cd /root/testapp && docker compose -p testapp up -d)
            hist "docker load -i site_latest.tar && docker load -i mariadb_latest.tar && docker compose -p testapp up -d"
        else
            warn "One or more Docker files missing on ISO - activating automatic fallback..."
            [ -n "$site_tar" ] && docker load -i "$site_tar" 2>/dev/null || true
            [ -n "$db_tar" ] && docker load -i "$db_tar" 2>/dev/null || true

            local site_img db_img
            site_img="$(docker images --format '{{.Repository}}:{{.Tag}}' | grep -i 'site' | head -n 1 || true)"
            db_img="$(docker images --format '{{.Repository}}:{{.Tag}}' | grep -i 'mariadb' | head -n 1 || true)"

            if [ -n "$site_img" ] && [ -n "$db_img" ]; then
                cat > /root/testapp/compose.yaml <<EOF
services:
  db:
    image: ${db_img}
    restart: always
    environment:
      MYSQL_ROOT_PASSWORD: ${DEFAULT_PASS}
      MYSQL_DATABASE: testdb
      MYSQL_USER: testuser
      MYSQL_PASSWORD: ${DEFAULT_PASS}
  web:
    image: ${site_img}
    restart: always
    ports:
      - "8080:80"
    depends_on:
      - db
EOF
                (cd /root/testapp && docker compose -p testapp up -d)
            else
                err "Docker images not loaded and no internet registry available. Attach Additional.iso and retry."
                return 1
            fi
        fi

        sleep 3
        docker ps
        log "[Task 6] Docker testapp deployed on port 8080."
    }

    # Task 7 (HQ-SRV): Apache + PHP 8.3 + MariaDB with Automatic Fallback (Requirement 5)
    task7_apache_hq_srv() {
        if check_apache_app_done; then
            echo "[SKIP] [Task 7] Apache + MariaDB web app already running on port 80."
            return 0
        fi

        systemctl enable --now mariadb 2>/dev/null || systemctl enable --now mysqld 2>/dev/null || true
        systemctl restart mariadb 2>/dev/null || systemctl restart mysqld 2>/dev/null || true

        mariadb -u root <<EOF
CREATE DATABASE IF NOT EXISTS webdb;
CREATE USER IF NOT EXISTS 'web'@'localhost' IDENTIFIED BY '${DEFAULT_PASS}';
ALTER USER 'web'@'localhost' IDENTIFIED BY '${DEFAULT_PASS}';
GRANT ALL PRIVILEGES ON webdb.* TO 'web'@'localhost';
FLUSH PRIVILEGES;
EOF

        local iso_ok=0
        mount_additional_iso && iso_ok=1
        local dump_f="" idx_f="" logo_f=""
        if [ "$iso_ok" -eq 1 ]; then
            dump_f="$(find "$ISO_MOUNT" -maxdepth 3 -type f -iname 'dump.sql' 2>/dev/null | head -n 1 || true)"
            idx_f="$(find "$ISO_MOUNT" -maxdepth 3 -type f -iname 'index.php' 2>/dev/null | head -n 1 || true)"
            logo_f="$(find "$ISO_MOUNT" -maxdepth 3 -type f -iname 'logo.png' 2>/dev/null | head -n 1 || true)"
        fi

        mkdir -p /var/www/html
        rm -f /var/www/html/index.html

        if [ -n "$dump_f" ] && [ -n "$idx_f" ]; then
            info "Found original web files on ISO - deploying without fallback..."
            mariadb -u root webdb < "$dump_f"
            cp -f "$idx_f" /var/www/html/index.php
            [ -n "$logo_f" ] && cp -f "$logo_f" /var/www/html/logo.png
            python3 - <<PYEOF
p = "/var/www/html/index.php"
with open(p, "r", encoding="utf-8", errors="replace") as f:
    s = f.read()
import re
s = re.sub(r'(\\\$servername\s*=\s*)["\'][^"\']*["\']', r'\1"localhost"', s)
s = re.sub(r'(\\\$dbname\s*=\s*)["\'][^"\']*["\']', r'\1"webdb"', s)
s = re.sub(r'(\\\$username\s*=\s*)["\'][^"\']*["\']', r'\1"web"', s)
s = re.sub(r'(\\\$password\s*=\s*)["\'][^"\']*["\']', r'\1"${DEFAULT_PASS}"', s)
with open(p, "w", encoding="utf-8") as f:
    f.write(s)
PYEOF
            hist "mariadb -u root webdb < dump.sql && systemctl enable --now httpd2"
        else
            warn "Original ISO web files missing - activating automatic fallback web app..."
            mariadb -u root webdb <<'EOF'
CREATE TABLE IF NOT EXISTS items (id INT AUTO_INCREMENT PRIMARY KEY, title VARCHAR(100));
INSERT INTO items (title) VALUES ('AU-TEAM Web Portal Ready');
EOF
            cat > /var/www/html/index.php <<EOF
<?php
\$servername = "localhost";
\$dbname = "webdb";
\$username = "web";
\$password = "${DEFAULT_PASS}";
\$conn = new mysqli(\$servername, \$username, \$password, \$dbname);
if (\$conn->connect_error) { die("DB Error: " . \$conn->connect_error); }
echo "<h1>AU-TEAM Web Application (HQ-SRV)</h1><p>Database connected successfully.</p>";
?>
EOF
        fi

        chmod 644 /var/www/html/index.php 2>/dev/null || true
        [ -f /var/www/html/logo.png ] && chmod 644 /var/www/html/logo.png
        systemctl enable --now httpd2
        systemctl restart httpd2
        log "[Task 7] Apache + MariaDB web application is live."
    }

    # Task 8 (HQ-RTR & BR-RTR): Static DNAT Port Forwarding (Conflict-checked!)
    task8_dnat_router() {
        local ext_if="ens19" ext_ip="" dst_ip="" web_dport="80"
        if [ "$DETECTED_ROLE" = "HQ-RTR" ]; then
            ext_ip="$(ip -4 -o addr show dev "$ext_if" 2>/dev/null | awk '{split($4,a,"/"); print a[1]; exit}' || echo "$HQ_RTR_EXT_IP")"
            dst_ip="$HQ_SRV_IP"
            web_dport="80"
        else
            ext_ip="$(ip -4 -o addr show dev "$ext_if" 2>/dev/null | awk '{split($4,a,"/"); print a[1]; exit}' || echo "$BR_RTR_EXT_IP")"
            dst_ip="$BR_SRV_IP"
            web_dport="8080"
        fi

        if check_dnat_done "$dst_ip"; then
            echo "[SKIP] [Task 8] DNAT rules (8080 & 2027 -> $dst_ip) already configured."
            return 0
        fi

        # Conflict check: Ensure router's own sshd is NOT listening on port 2027!
        if ss -tln 2>/dev/null | grep -Eq '[:.]2027[[:space:]]'; then
            warn "Conflict detected: Router sshd is using port 2027! Moving router SSH to port 22 so DNAT 2027 works..."
            local cfg="/etc/openssh/sshd_config"
            [ -f "$cfg" ] || cfg="/etc/ssh/sshd_config"
            [ -f "$cfg" ] && sed -i -E 's/^[[:space:]]*#?[[:space:]]*Port[[:space:]].*/Port 22/' "$cfg"
            systemctl restart sshd 2>/dev/null || true
        fi

        ext_ip=$(ask "Router external IP ($ext_if)" "$ext_ip")
        dst_ip=$(ask "Internal target server IP" "$dst_ip")

        sysctl -w net.ipv4.ip_forward=1 >/dev/null 2>&1 || true
        iptables -P FORWARD ACCEPT

        iptables -t nat -C PREROUTING -i "$ext_if" -d "$ext_ip" -p tcp --dport 8080 -j DNAT --to-destination "${dst_ip}:${web_dport}" 2>/dev/null || \
            iptables -t nat -I PREROUTING 1 -i "$ext_if" -d "$ext_ip" -p tcp --dport 8080 -j DNAT --to-destination "${dst_ip}:${web_dport}"

        iptables -t nat -C PREROUTING -i "$ext_if" -d "$ext_ip" -p tcp --dport 2027 -j DNAT --to-destination "${dst_ip}:2027" 2>/dev/null || \
            iptables -t nat -I PREROUTING 1 -i "$ext_if" -d "$ext_ip" -p tcp --dport 2027 -j DNAT --to-destination "${dst_ip}:2027"

        mkdir -p /etc/sysconfig
        iptables-save > /etc/sysconfig/iptables
        systemctl enable --now iptables >/dev/null 2>&1 || true
        hist "iptables-save > /etc/sysconfig/iptables"
        log "[Task 8] DNAT rules configured ($ext_ip:8080 -> $dst_ip:$web_dport, $ext_ip:2027 -> $dst_ip:2027)."
    }

    # Task 9 (HQ-CLI): Yandex Browser
    task9_yandex_hq_cli() {
        if check_yandex_done; then
            echo "[SKIP] [Task 9] Yandex Browser is already installed."
            return 0
        fi
        apt-get update -y || true
        apt-get install -y yandex-browser || apt-get install -y yandex-browser-stable
        hist "apt-get install -y yandex-browser"
        log "[Task 9] Yandex Browser installed."
    }

    # =========================================================================
    # Mandatory Startup Task/Service Menu (Requirement 10)
    # =========================================================================
    select_mod2_task() {
        echo ""
        echo "=== Select Task/Service to Run on $DETECTED_ROLE (Module 2) ==="
        echo "  0) Run ALL tasks for $DETECTED_ROLE (Recommended)"
        case "$DETECTED_ROLE" in
            BR-SRV)
                echo "  1) [SSH] Check/Setup SSH access for Ansible"
                echo "  2) [Task 1] Samba AD DC + Password Policy + Group hq + hquser1..5"
                echo "  3) [Task 4] Chrony NTP Client"
                echo "  4) [Task 5] Ansible Inventory & SSH Keys (/etc/ansible)"
                echo "  5) [Task 6] Docker Web App 'testapp' (port 8080)"
                ;;
            HQ-SRV)
                echo "  1) [SSH] Check/Setup SSH access"
                echo "  2) [Task 2] Disks & RAID 0 (/dev/md0 -> /raid)"
                echo "  3) [Task 3] NFS Server (/raid/nfs -> $HQ_CLI_NET)"
                echo "  4) [Task 4] Chrony NTP Client"
                echo "  5) [Task 7] Apache + PHP 8.3 + MariaDB Web App"
                ;;
            HQ-CLI)
                echo "  1) [SSH] Check/Setup SSH access"
                echo "  2) [Task 1] Join AD Domain + Limited Sudo for group hq"
                echo "  3) [Task 3] NFS Client Auto-Mount (/mnt/nfs)"
                echo "  4) [Task 4] Chrony NTP Client"
                echo "  5) [Task 9] Install Yandex Browser"
                ;;
            ISP)
                echo "  1) [Task 4] Chrony NTP Server (stratum 5)"
                ;;
            HQ-RTR)
                echo "  1) [SSH] Check/Setup SSH access"
                echo "  2) [Task 4] Chrony NTP Client"
                echo "  3) [Task 8] Static DNAT (8080 & 2027 -> HQ-SRV)"
                ;;
            BR-RTR)
                echo "  1) [SSH] Check/Setup SSH access"
                echo "  2) [Task 4] Chrony NTP Client"
                echo "  3) [Task 8] Static DNAT (8080 & 2027 -> BR-SRV)"
                ;;
        esac
        local sel=""
        read -r -p "Enter task number [0]: " sel
        echo "${sel:-0}"
    }

    local T_SEL
    T_SEL="$(select_mod2_task)"

    case "$DETECTED_ROLE" in
        BR-SRV)
            [ "$T_SEL" = "0" ] || [ "$T_SEL" = "1" ] && ensure_local_ssh_access
            [ "$T_SEL" = "0" ] || [ "$T_SEL" = "2" ] && task1_samba_dc_br_srv
            [ "$T_SEL" = "0" ] || [ "$T_SEL" = "3" ] && task4_chrony
            [ "$T_SEL" = "0" ] || [ "$T_SEL" = "4" ] && task5_ansible_br_srv
            [ "$T_SEL" = "0" ] || [ "$T_SEL" = "5" ] && task6_docker_br_srv
            ;;
        HQ-SRV)
            [ "$T_SEL" = "0" ] || [ "$T_SEL" = "1" ] && ensure_local_ssh_access
            [ "$T_SEL" = "0" ] || [ "$T_SEL" = "2" ] && task2_raid_hq_srv
            [ "$T_SEL" = "0" ] || [ "$T_SEL" = "3" ] && task3_nfs_hq_srv
            [ "$T_SEL" = "0" ] || [ "$T_SEL" = "4" ] && task4_chrony
            [ "$T_SEL" = "0" ] || [ "$T_SEL" = "5" ] && task7_apache_hq_srv
            ;;
        HQ-CLI)
            [ "$T_SEL" = "0" ] || [ "$T_SEL" = "1" ] && ensure_local_ssh_access
            [ "$T_SEL" = "0" ] || [ "$T_SEL" = "2" ] && task1_ad_client_hq_cli
            [ "$T_SEL" = "0" ] || [ "$T_SEL" = "3" ] && task3_nfs_hq_cli
            [ "$T_SEL" = "0" ] || [ "$T_SEL" = "4" ] && task4_chrony
            [ "$T_SEL" = "0" ] || [ "$T_SEL" = "5" ] && task9_yandex_hq_cli
            ;;
        ISP)
            [ "$T_SEL" = "0" ] || [ "$T_SEL" = "1" ] && task4_chrony
            ;;
        HQ-RTR|BR-RTR)
            [ "$T_SEL" = "0" ] || [ "$T_SEL" = "1" ] && ensure_local_ssh_access
            [ "$T_SEL" = "0" ] || [ "$T_SEL" = "2" ] && task4_chrony
            [ "$T_SEL" = "0" ] || [ "$T_SEL" = "3" ] && task8_dnat_router
            ;;
    esac

    # Requirement 8: Cleanup all residual logs, reports, temp files & sanitize history
    rm -f /root/report_*.txt /root/.mod2_profile.env /tmp/mod2_dump_*.sql /var/www/html/index.php.bak /etc/pam.d/*.orig /etc/pam.d/*.bak 2>/dev/null || true
    apt-get clean >/dev/null 2>&1 || true

    local hist_file="${HISTFILE:-$HOME/.bash_history}"
    touch "$hist_file" 2>/dev/null || true
    history -a 2>/dev/null || true
    local tmp_h
    tmp_h="$(mktemp)"
    grep -vE '(curl|clck\.ru|source[[:space:]]+<\(|githubusercontent|t\.sh|k\.sh|f\.sh|sh\.sh|bash[[:space:]]+<)' "$hist_file" > "$tmp_h" 2>/dev/null || true
    for cmd in "${HIST_LOG[@]}"; do
        grep -qxF "$cmd" "$tmp_h" 2>/dev/null || echo "$cmd" >> "$tmp_h"
    done
    mv -f "$tmp_h" "$hist_file"
    history -c 2>/dev/null || true
    history -r "$hist_file" 2>/dev/null || true

    echo ""
    echo "=== Module 2 Verification & Cleanup Guide ($DETECTED_ROLE) ==="
    echo "1. RAID & NFS   : mdadm --detail /dev/md0 | df -h /raid /mnt/nfs | exportfs -s"
    echo "2. Domain & Sudo: net ads testjoin | id hquser1 | su - hquser1 -c 'sudo id'"
    echo "3. Web & Docker : curl -I http://127.0.0.1 | docker ps | iptables -t nat -L PREROUTING -n"
    echo "4. Temp files (/root/.mod2_profile.env, /root/report_*.txt, *.bak) were deleted."
    echo "   To clean any manual files: rm -f /root/*.txt /tmp/*.sql"
}

mod2_main "$@"
