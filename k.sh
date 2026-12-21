#!/bin/bash
# ALT Linux Module 2 Automated Configuration Script (Full Unabridged Version)
# Recommended usage: source <(curl -sL <url>)

mod2_main() {
    set -u
    set +m
    trap 'set +u' RETURN

    if [ "$EUID" -ne 0 ]; then
        echo "Error: root privileges are required (run 'su -' first)."
        return 1 2>/dev/null || exit 1
    fi

    # --- Read-Only Local Inspection & Network Math Helpers ---
    ip_to_int() {
        local o1 o2 o3 o4
        IFS=. read -r o1 o2 o3 o4 <<< "$1"
        echo $(( (o1 << 24) + (o2 << 16) + (o3 << 8) + o4 ))
    }

    int_to_ip() {
        local n="$1"
        printf "%d.%d.%d.%d" \
            $(( (n >> 24) & 255 )) \
            $(( (n >> 16) & 255 )) \
            $(( (n >> 8) & 255 )) \
            $(( n & 255 ))
    }

    prefix_to_mask_int() {
        local prefix="$1"
        if [ "$prefix" -le 0 ]; then
            echo 0
        elif [ "$prefix" -ge 32 ]; then
            echo 4294967295
        else
            echo $(( (0xFFFFFFFF << (32 - prefix)) & 0xFFFFFFFF ))
        fi
    }

    calc_net() {
        local ip_mask="$1"
        local ip="${ip_mask%/*}"
        local prefix="${ip_mask#*/}"
        if ! [[ "$prefix" =~ ^[0-9]+$ ]] || [ "$prefix" -lt 0 ] || [ "$prefix" -gt 32 ]; then
            echo "$ip_mask"
            return
        fi
        local ip_int mask_int net_int
        ip_int=$(ip_to_int "$ip")
        mask_int=$(prefix_to_mask_int "$prefix")
        net_int=$(( ip_int & mask_int ))
        printf "%s/%d\n" "$(int_to_ip "$net_int")" "$prefix"
    }

    find_iface_by_net() {
        local target_net="$1" line ifn cidr net
        [ -n "$target_net" ] || return 1
        while read -r line; do
            [ -n "$line" ] || continue
            ifn="${line%% *}"
            cidr="${line##* }"
            net="$(calc_net "$cidr")"
            if [ "$net" = "$target_net" ]; then
                echo "$ifn"
                return 0
            fi
        done < <(ip -o -4 addr show scope global 2>/dev/null | awk '{print $2, $4}')
        return 1
    }

    describe_peer_link() {
        local peer_role="$1" def_cidr="$2"
        local p_ip="${def_cidr%/*}"
        local p_net
        p_net="$(calc_net "$def_cidr")"

        local dir_if=""
        dir_if="$(find_iface_by_net "$p_net" || true)"
        if [ -n "$dir_if" ]; then
            echo "direct on ${dir_if}"
            return 0
        fi

        local r_line=""
        r_line="$(ip -4 route show "$p_net" 2>/dev/null | head -n 1 || true)"
        [ -z "$r_line" ] && r_line="$(ip -4 route get "$p_ip" 2>/dev/null | head -n 1 || true)"
        if grep -qiE 'proto (ospf|zebra|bird|frr)' <<< "$r_line"; then
            echo "linked via OSPF"
            return 0
        fi

        if [ "$HAS_BR_FW" = "y" ]; then
            case "${MACHINE}->${peer_role}" in
                "ISP->HQ-RTR"|"ISP->BR-RTR"|"HQ-RTR->ISP"|"BR-RTR->ISP")
                    echo "direct WAN link" ;;
                "ISP->BR-FW"|"ISP->BR-SRV")
                    echo "linked via BR-RTR / OSPF" ;;
                "ISP->HQ-SRV"|"ISP->HQ-CLI")
                    echo "linked via HQ-RTR / OSPF" ;;
                "HQ-RTR->HQ-SRV"|"HQ-RTR->HQ-CLI")
                    echo "direct / VLAN" ;;
                "HQ-RTR->BR-RTR")
                    echo "linked via ISP" ;;
                "HQ-RTR->BR-FW"|"HQ-RTR->BR-SRV")
                    echo "linked via ISP -> BR-RTR / OSPF" ;;
                "BR-RTR->BR-FW"|"BR-RTR->BR-SRV")
                    echo "linked via OSPF" ;;
                "BR-RTR->HQ-RTR")
                    echo "linked via ISP" ;;
                "BR-RTR->HQ-SRV"|"BR-RTR->HQ-CLI")
                    echo "linked via ISP -> HQ-RTR / OSPF" ;;
                "HQ-SRV->HQ-RTR"|"HQ-CLI->HQ-RTR"|"HQ-SRV->HQ-CLI"|"HQ-CLI->HQ-SRV")
                    echo "linked via HQ-RTR / VLAN" ;;
                "HQ-SRV->ISP"|"HQ-CLI->ISP")
                    echo "linked via HQ-RTR" ;;
                "HQ-SRV->BR-RTR"|"HQ-SRV->BR-FW"|"HQ-SRV->BR-SRV"|"HQ-CLI->BR-RTR"|"HQ-CLI->BR-FW"|"HQ-CLI->BR-SRV")
                    echo "linked via HQ-RTR -> ISP -> BR-RTR / OSPF" ;;
                "BR-SRV->BR-RTR"|"BR-SRV->BR-FW")
                    echo "linked via OSPF" ;;
                "BR-SRV->ISP")
                    echo "linked via BR-RTR" ;;
                "BR-SRV->HQ-RTR"|"BR-SRV->HQ-SRV"|"BR-SRV->HQ-CLI")
                    echo "linked via BR-RTR -> ISP -> HQ-RTR / OSPF" ;;
                *)
                    echo "routed" ;;
            esac
        else
            case "${MACHINE}->${peer_role}" in
                "ISP->HQ-RTR"|"ISP->BR-RTR"|"HQ-RTR->ISP"|"BR-RTR->ISP")
                    echo "direct WAN link" ;;
                "ISP->BR-SRV")
                    echo "linked via BR-RTR" ;;
                "ISP->HQ-SRV"|"ISP->HQ-CLI")
                    echo "linked via HQ-RTR" ;;
                "HQ-RTR->HQ-SRV"|"HQ-RTR->HQ-CLI"|"BR-RTR->BR-SRV")
                    echo "direct / VLAN" ;;
                "HQ-RTR->BR-RTR"|"BR-RTR->HQ-RTR")
                    echo "linked via ISP" ;;
                "HQ-RTR->BR-SRV")
                    echo "linked via ISP -> BR-RTR" ;;
                "BR-RTR->HQ-SRV"|"BR-RTR->HQ-CLI")
                    echo "linked via ISP -> HQ-RTR" ;;
                "HQ-SRV->HQ-RTR"|"HQ-CLI->HQ-RTR"|"HQ-SRV->HQ-CLI"|"HQ-CLI->HQ-SRV")
                    echo "linked via HQ-RTR / VLAN" ;;
                "HQ-SRV->ISP"|"HQ-CLI->ISP")
                    echo "linked via HQ-RTR" ;;
                "HQ-SRV->BR-RTR"|"HQ-SRV->BR-SRV"|"HQ-CLI->BR-RTR"|"HQ-CLI->BR-SRV")
                    echo "linked via HQ-RTR -> ISP -> BR-RTR" ;;
                "BR-SRV->BR-RTR")
                    echo "direct / VLAN" ;;
                "BR-SRV->ISP")
                    echo "linked via BR-RTR" ;;
                "BR-SRV->HQ-RTR"|"BR-SRV->HQ-SRV"|"BR-SRV->HQ-CLI")
                    echo "linked via BR-RTR -> ISP -> HQ-RTR" ;;
                *)
                    echo "routed" ;;
            esac
        fi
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

    validate_port() {
        [[ "$1" =~ ^[0-9]+$ ]] && [ "$((10#$1))" -ge 1 ] && [ "$((10#$1))" -le 65535 ]
    }

    validate_domain() {
        [ "${#1}" -le 253 ] && [[ "$1" =~ ^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?(\.[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?)+$ ]]
    }

    ask() {
        local p="$1" d="$2" v=""
        if [ -n "$d" ]; then
            read -r -p "$p [$d]: " v
            echo "${v:-$d}"
        else
            while true; do
                read -r -p "$p: " v
                [ -n "$v" ] && { echo "$v"; return 0; }
            done
        fi
    }

    ask_secret() {
        local p="$1" d="$2" v=""
        if [ -n "$d" ]; then
            read -r -s -p "$p [$d]: " v
            echo "" >&2
            echo "${v:-$d}"
        else
            while true; do
                read -r -s -p "$p: " v
                echo "" >&2
                [ -n "$v" ] && { echo "$v"; return 0; }
            done
        fi
    }

    ask_yn() {
        local p="$1" d="$2" v=""
        while true; do
            read -r -p "$p [$d]: " v
            v="${v:-$d}"
            case "${v,,}" in
                y|yes|д|да) echo "y"; return 0 ;;
                n|no|н|нет)  echo "n"; return 0 ;;
            esac
        done
    }

    ask_cidr() {
        local p="$1" d="$2" v=""
        while true; do
            v="$(ask "$p" "$d")"
            validate_cidr "$v" && { echo "$v"; return 0; }
            echo "Invalid IP/CIDR format (example: 192.168.10.2/27)." >&2
        done
    }

    ask_port() {
        local p="$1" d="$2" v=""
        while true; do
            v="$(ask "$p" "$d")"
            validate_port "$v" && { echo "$v"; return 0; }
            echo "Invalid port number (1-65535)." >&2
        done
    }

    ask_domain() {
        local p="$1" d="$2" v=""
        while true; do
            v="$(ask "$p" "$d")"
            validate_domain "$v" && { echo "$v"; return 0; }
            echo "Invalid domain name (example: au-team.irpo)." >&2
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
            echo "Enter an integer between $min_v and $max_v." >&2
        done
    }

    ask_raid_level() {
        local d="$1" v=""
        while true; do
            v="$(ask "raid level" "$d")"
            case "$v" in
                0|1|5|6|10) echo "$v"; return 0 ;;
                *) echo "Supported RAID levels: 0, 1, 5, 6, 10." >&2 ;;
            esac
        done
    }

    ask_raid_disks() {
        local d="$1" v=""
        while true; do
            v="$(ask "disks (at least 2, e.g. sdb,sdc)" "$d")"
            local -a raw_arr=() valid_arr=()
            local item
            IFS=',' read -ra raw_arr <<< "$v"
            for item in "${raw_arr[@]+"${raw_arr[@]}"}"; do
                item="${item//[[:space:]]/}"
                [ -z "$item" ] && continue
                [[ "$item" != /dev/* ]] && item="/dev/${item}"
                [ -b "$item" ] && valid_arr+=("$item")
            done
            if [ "${#valid_arr[@]}" -ge 2 ]; then
                echo "$v"
                return 0
            fi
            echo "Need at least 2 valid block devices (found ${#valid_arr[@]} in '$v')." >&2
        done
    }

    detect_free_disks() {
        local excluded=" " mnt src base_disk md_dev slave disk
        for mnt in / /boot /boot/efi; do
            src="$(findmnt -no SOURCE "$mnt" 2>/dev/null || true)"
            [ -n "$src" ] || continue
            while read -r base_disk; do
                [ -n "$base_disk" ] && excluded+="${base_disk} "
            done < <(lsblk -s -no NAME,TYPE "$src" 2>/dev/null | awk '$2=="disk"{print $1}')
        done

        local -a md0_slaves=()
        for slave in /sys/block/md0/slaves/*; do
            [ -e "$slave" ] || continue
            while read -r base_disk; do
                [ -n "$base_disk" ] && [[ "$excluded" != *" ${base_disk} "* ]] && md0_slaves+=("$base_disk")
            done < <(lsblk -s -no NAME,TYPE "/dev/$(basename "$slave")" 2>/dev/null | awk '$2=="disk"{print $1}')
        done

        if command -v mdadm >/dev/null 2>&1; then
            while read -r md_dev; do
                [ -n "$md_dev" ] || continue
                [ "$md_dev" = "/dev/md0" ] && continue
                while read -r base_disk; do
                    [ -n "$base_disk" ] && excluded+="${base_disk} "
                done < <(lsblk -s -no NAME,TYPE "$md_dev" 2>/dev/null | awk '$2=="disk"{print $1}')
            done < <(mdadm --detail --scan 2>/dev/null | awk '/^ARRAY/{print $2}')
        fi
        for slave in /sys/block/md*/slaves/*; do
            [ -e "$slave" ] || continue
            [[ "$slave" == /sys/block/md0/slaves/* ]] && continue
            while read -r base_disk; do
                [ -n "$base_disk" ] && excluded+="${base_disk} "
            done < <(lsblk -s -no NAME,TYPE "/dev/$(basename "$slave")" 2>/dev/null | awk '$2=="disk"{print $1}')
        done

        local -a free_list=()
        while read -r disk; do
            [ -n "$disk" ] || continue
            [[ "$excluded" == *" ${disk} "* ]] && continue
            grep -q "/dev/${disk}" /proc/swaps 2>/dev/null && continue
            local busy=0 lt lf lm
            while read -r _ lt lf lm; do
                case "$lt" in crypt|lvm|linear|multipath) busy=1; break ;; esac
                case "$lf" in swap|crypto_LUKS|LVM2_member) busy=1; break ;; esac
                if [ "$lt" = "raid0" ] || [ "$lt" = "raid1" ] || [ "$lt" = "raid5" ] || [ "$lt" = "raid6" ] || [ "$lt" = "raid10" ]; then
                    [ -n "${lm:-}" ] && [ "$lm" != "/raid" ] && { busy=1; break; }
                elif [ -n "${lm:-}" ]; then
                    busy=1; break
                fi
            done < <(lsblk -nr -o NAME,TYPE,FSTYPE,MOUNTPOINTS "/dev/${disk}" 2>/dev/null)
            [ "$busy" -eq 0 ] && free_list+=("$disk")
        done < <(lsblk -dn -o NAME,TYPE 2>/dev/null | awk '$2=="disk"{print $1}')

        if [ "${#free_list[@]}" -ge 2 ]; then
            printf '%s\n' "${free_list[@]}"
        elif [ "${#md0_slaves[@]}" -ge 2 ]; then
            printf '%s\n' "${md0_slaves[@]}"
        else
            printf '%s\n' "${free_list[@]+"${free_list[@]}"}"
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
                best_sr="$sr"
                best_size="$sz"
            fi
        done
        if [ -n "$best_sr" ]; then
            echo "$best_sr"
        elif mountpoint -q /mnt/iso 2>/dev/null; then
            echo "/mnt/iso"
        else
            echo "/dev/sr0"
        fi
    }

    # Read-only DBMS detector for HQ-SRV (inspects ISO files and local services/packages)
    probe_hq_srv_dbms() {
        local iso_src="${1:-$SCAN_ISO}"
        local det_type="" det_reason=""
        local probe_dir="" did_mount=0

        if [ -d "$iso_src" ]; then
            probe_dir="$iso_src"
        elif [ -b "$iso_src" ] || [ -f "$iso_src" ]; then
            probe_dir="$(mktemp -d /tmp/.mod2_dbprobe_XXXXXX)"
            if [ -b "$iso_src" ] && mount -o ro "$iso_src" "$probe_dir" >/dev/null 2>&1; then
                did_mount=1
            elif [ -f "$iso_src" ] && mount -o loop,ro "$iso_src" "$probe_dir" >/dev/null 2>&1; then
                did_mount=1
            fi
        fi

        if [ -n "$probe_dir" ] && [ -d "$probe_dir" ]; then
            local p_php p_sql
            p_php="$(find "$probe_dir" -maxdepth 6 -type f \( -iname 'index.php' -o -iname '*.php' \) 2>/dev/null | head -n 5 || true)"
            p_sql="$(find "$probe_dir" -maxdepth 6 -type f \( -iname '*.sql' -o -iname '*.sq*' \) 2>/dev/null | head -n 3 || true)"

            if [ -n "$p_php" ]; then
                if grep -qiE 'pg_connect|pgsql:|PDO::PGSQL|postgresql|postgres|5432' $p_php 2>/dev/null; then
                    det_type="postgresql"
                    det_reason="found PostgreSQL/pgsql driver in ISO PHP files"
                elif grep -qiE 'SQLite3|sqlite:|pdo_sqlite|\.sqlite\b' $p_php 2>/dev/null; then
                    det_type="sqlite"
                    det_reason="found SQLite driver in ISO PHP files"
                elif grep -qiE 'mariadb' $p_php 2>/dev/null; then
                    det_type="mariadb"
                    det_reason="found MariaDB reference in ISO PHP files"
                elif grep -qiE 'mysqli|mysql:|pdo_mysql' $p_php 2>/dev/null; then
                    det_type="mariadb"
                    det_reason="found mysqli/MySQL driver in ISO PHP files (MariaDB default)"
                fi
            fi

            if [ -n "$p_sql" ]; then
                if grep -qiE 'PostgreSQL database dump|pg_dump|SET statement_timeout|nextval\(|COPY public\.' $p_sql 2>/dev/null; then
                    det_type="postgresql"
                    det_reason="found PostgreSQL dump syntax in ISO .sql file"
                elif grep -qiE 'SQLite format 3|PRAGMA foreign_keys|AUTOINCREMENT' $p_sql 2>/dev/null; then
                    det_type="sqlite"
                    det_reason="found SQLite dump syntax in ISO .sql file"
                elif grep -qiE 'MariaDB dump' $p_sql 2>/dev/null; then
                    det_type="mariadb"
                    det_reason="found MariaDB dump header in ISO .sql file"
                elif grep -qiE 'MySQL dump' $p_sql 2>/dev/null && [ -z "$det_type" ]; then
                    det_type="mysql"
                    det_reason="found MySQL dump header in ISO .sql file"
                fi
            fi
        fi

        if [ "$did_mount" -eq 1 ]; then
            umount "$probe_dir" >/dev/null 2>&1 || true
        fi
        if [ -n "$probe_dir" ] && [[ "$probe_dir" == /tmp/.mod2_dbprobe_* ]]; then
            rmdir "$probe_dir" >/dev/null 2>&1 || true
        fi

        if [ -z "$det_type" ]; then
            if systemctl is-active --quiet postgresql 2>/dev/null || rpm -qa 2>/dev/null | grep -qiE '^postgresql[0-9]*-server'; then
                det_type="postgresql"
                det_reason="PostgreSQL server already installed/active locally"
            elif rpm -qa 2>/dev/null | grep -qiE '^MySQL-server|^mysql-server'; then
                det_type="mysql"
                det_reason="MySQL server package installed locally"
            elif systemctl is-active --quiet mysqld 2>/dev/null || systemctl is-active --quiet mariadb 2>/dev/null || rpm -q mariadb-server >/dev/null 2>&1; then
                det_type="mariadb"
                det_reason="MariaDB server installed/active locally (default)"
            else
                det_type="mariadb"
                det_reason="default ALT Linux DBMS (MySQL-compatible)"
            fi
        fi

        HQ_DETECTED_DBMS="$det_type"
        HQ_DETECTED_DBMS_REASON="$det_reason"
    }

    # --- Hostname & Domain-Based Role Detection (Read-Only) ---
    local DETECTED_ROLE="" DETECTED_DOMAIN=""
    local -a HOST_CANDIDATES=() DOMAIN_CANDIDATES=()
    local hc_item dc_item w

    for hc_item in \
        "$(hostname -f 2>/dev/null || true)" \
        "$(hostname 2>/dev/null || true)" \
        "$(cat /etc/hostname 2>/dev/null || true)" \
        "$(awk -F= '/^[[:space:]]*HOSTNAME=/{gsub(/["\x27[:space:]]/,"",$2); print $2}' /etc/sysconfig/network 2>/dev/null || true)" \
        "$(awk '!/^[[:space:]]*#/ && $1 !~ /^127\./ && $1 !~ /^:/ && NF>=2 {for(i=2;i<=NF;i++) print $i}' /etc/hosts 2>/dev/null || true)"; do
        for w in $hc_item; do
            [ -n "$w" ] && HOST_CANDIDATES+=("$w")
        done
    done

    for hc_item in "${HOST_CANDIDATES[@]+"${HOST_CANDIDATES[@]}"}"; do
        case "${hc_item,,}" in
            *br-fw*|*br_fw*)      [ -z "$DETECTED_ROLE" ] && DETECTED_ROLE="BR-FW" ;;
            *isp*)                [ -z "$DETECTED_ROLE" ] && DETECTED_ROLE="ISP" ;;
            *hq-rtr*|*hq_rtr*)    [ -z "$DETECTED_ROLE" ] && DETECTED_ROLE="HQ-RTR" ;;
            *br-rtr*|*br_rtr*)    [ -z "$DETECTED_ROLE" ] && DETECTED_ROLE="BR-RTR" ;;
            *hq-srv*|*hq_srv*)    [ -z "$DETECTED_ROLE" ] && DETECTED_ROLE="HQ-SRV" ;;
            *br-srv*|*br_srv*)    [ -z "$DETECTED_ROLE" ] && DETECTED_ROLE="BR-SRV" ;;
            *hq-cli*|*hq_cli*)    [ -z "$DETECTED_ROLE" ] && DETECTED_ROLE="HQ-CLI" ;;
        esac
        if [[ "$hc_item" == *.* ]]; then
            dc_item="${hc_item#*.}"
            [[ "${dc_item,,}" != "localdomain" ]] && validate_domain "$dc_item" && DOMAIN_CANDIDATES+=("${dc_item,,}")
        fi
    done

    for dc_item in \
        "$(dnsdomainname 2>/dev/null || true)" \
        "$(awk '/^[[:space:]]*(search|domain)[[:space:]]+/{for(i=2;i<=NF;i++) print $i}' /etc/resolv.conf 2>/dev/null || true)" \
        "$(awk -F= '/^[[:space:]]*default_realm[[:space:]]*=/{gsub(/[[:space:]]/,"",$2); print tolower($2)}' /etc/krb5.conf 2>/dev/null || true)" \
        "$(awk -F= '/^[[:space:]]*realm[[:space:]]*=/{gsub(/[[:space:]]/,"",$2); print tolower($2)}' /etc/samba/smb.conf 2>/dev/null || true)"; do
        for w in $dc_item; do
            [[ "${w,,}" != "localdomain" ]] && validate_domain "$w" && DOMAIN_CANDIDATES+=("${w,,}")
        done
    done
    if [ -d /etc/bind/zone ]; then
        local zbn
        while read -r zbn; do
            zbn="$(basename "$zbn")"
            [[ "$zbn" == *.* ]] && validate_domain "$zbn" && DOMAIN_CANDIDATES+=("${zbn,,}")
        done < <(find /etc/bind/zone -maxdepth 1 -type f 2>/dev/null)
    fi

    for dc_item in "${DOMAIN_CANDIDATES[@]+"${DOMAIN_CANDIDATES[@]}"}"; do
        if [ -n "$dc_item" ]; then
            DETECTED_DOMAIN="$dc_item"
            break
        fi
    done
    [ -n "$DETECTED_DOMAIN" ] || DETECTED_DOMAIN="au-team.irpo"

    if [ -z "$DETECTED_ROLE" ]; then
        local global_if_cnt
        global_if_cnt="$(ip -o -4 addr show scope global 2>/dev/null | awk '{print $2}' | sort -u | wc -l || echo 0)"
        if [ -f /var/lib/samba/private/sam.ldb ]; then
            DETECTED_ROLE="BR-SRV"
        elif [ -d /etc/bind/zone ] && [ -n "$(find /etc/bind/zone -maxdepth 1 -type f 2>/dev/null)" ]; then
            DETECTED_ROLE="HQ-SRV"
        elif [ -f /etc/sssd/sssd.conf ] || net ads testjoin >/dev/null 2>&1; then
            DETECTED_ROLE="HQ-CLI"
        elif ip -o -4 addr show scope global 2>/dev/null | grep -q '192\.168\.30\.'; then
            DETECTED_ROLE="BR-FW"
        elif [ "${global_if_cnt:-0}" -ge 3 ]; then
            DETECTED_ROLE="ISP"
        elif [ "$(cat /proc/sys/net/ipv4/ip_forward 2>/dev/null || echo 0)" = "1" ]; then
            if ip -o -4 addr show scope global 2>/dev/null | grep -q '192\.168\.100\.'; then
                DETECTED_ROLE="HQ-RTR"
            elif ip -o -4 addr show scope global 2>/dev/null | grep -q '192\.168\.0\.'; then
                DETECTED_ROLE="BR-RTR"
            fi
        fi
    fi

    # --- Immediate Exit for BR-FW (No Changes, No Reboot) ---
    if [ "$DETECTED_ROLE" = "BR-FW" ]; then
        echo "[BR-FW] Обнаружена роль BR-FW ($(hostname -f 2>/dev/null || hostname))."
        echo "[BR-FW] По заданию на этой машине настраивать нечего. Изменения не вносились, перезагрузка не требуется."
        return 0
    fi

    # --- Stage 1: Pre-Flight Local Scan & Short Guide (Read-Only) ---
    local SCAN_HOST SCAN_GW SCAN_DNS SCAN_IFACE="" SCAN_DISK="" SCAN_ISO
    SCAN_HOST="$(hostname -f 2>/dev/null || hostname)"
    [[ "$SCAN_HOST" != *.* ]] && [ -n "$DETECTED_DOMAIN" ] && SCAN_HOST="${SCAN_HOST}.${DETECTED_DOMAIN}"
    SCAN_GW="$(ip -4 route show default 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="via") {print $(i+1); exit}}')"
    [ -n "$SCAN_GW" ] || SCAN_GW="none"
    SCAN_DNS="$(awk '/^nameserver[[:space:]]+/{printf "%s%s", (c++?", ":""), $2}' /etc/resolv.conf 2>/dev/null || true)"
    [ -n "$SCAN_DNS" ] || SCAN_DNS="none"

    local if_line if_name if_cidr
    while read -r if_line; do
        [ -n "$if_line" ] || continue
        if_name="${if_line%% *}"
        if_cidr="${if_line##* }"
        [ -n "$SCAN_IFACE" ] && SCAN_IFACE+=", "
        SCAN_IFACE+="${if_name}: ${if_cidr}"
    done < <(ip -o -4 addr show scope global 2>/dev/null | awk '{print $2, $4}')
    [ -n "$SCAN_IFACE" ] || SCAN_IFACE="none"

    local -a FREE_DISKS_ARR=()
    mapfile -t FREE_DISKS_ARR < <(detect_free_disks)
    local d_name d_size d_tag fd_item
    while read -r d_name d_size; do
        [ -n "$d_name" ] || continue
        d_tag=""
        for fd_item in "${FREE_DISKS_ARR[@]+"${FREE_DISKS_ARR[@]}"}"; do
            if [ "$fd_item" = "$d_name" ]; then
                d_tag=" [free]"
                break
            fi
        done
        [ -n "$SCAN_DISK" ] && SCAN_DISK+=", "
        SCAN_DISK+="${d_name}(${d_size})${d_tag}"
    done < <(lsblk -dn -o NAME,SIZE,TYPE 2>/dev/null | awk '$3=="disk"{print $1, $2}')
    [ -n "$SCAN_DISK" ] || SCAN_DISK="none"

    SCAN_ISO="$(detect_iso_device)"

    echo "--- LOCAL INFO ---"
    echo "HOST: ${SCAN_HOST} | DOMAIN: ${DETECTED_DOMAIN} | GW: ${SCAN_GW} | DNS: ${SCAN_DNS}"
    echo "IFACE: ${SCAN_IFACE}"
    echo "DISK: ${SCAN_DISK} | ISO: ${SCAN_ISO}"
    echo ""
    echo "--- GUIDE & ORDER ---"
    echo "1. Run order: ISP (finish) -> HQ-RTR & BR-RTR -> HQ-SRV & HQ-CLI -> BR-SRV (only after SSH users exist!)."
    echo "2. Press [Enter] to accept [default]. Local IP is auto-detected; peer IPs use IP/CIDR."
    echo "3. No automatic reboot at the end — reboot manually when ready."
    echo ""

    # --- Stage 2: Upfront Interactive Questionnaire (No System Changes Yet) ---
    local MACHINE=""
    echo "Select target machine role:"
    echo "  1) ISP      2) HQ-RTR   3) BR-RTR"
    echo "  4) HQ-SRV   5) BR-SRV   6) HQ-CLI"
    echo "  7) BR-FW (skip - nothing to configure)"
    while [ -z "$MACHINE" ]; do
        local choice=""
        if [ -n "$DETECTED_ROLE" ]; then
            read -r -p "Role [1-7 or name] [$DETECTED_ROLE]: " choice
            choice="${choice:-$DETECTED_ROLE}"
        else
            read -r -p "Role [1-7 or name]: " choice
        fi
        case "${choice^^}" in
            1|ISP)    MACHINE="ISP" ;;
            2|HQ-RTR) MACHINE="HQ-RTR" ;;
            3|BR-RTR) MACHINE="BR-RTR" ;;
            4|HQ-SRV) MACHINE="HQ-SRV" ;;
            5|BR-SRV) MACHINE="BR-SRV" ;;
            6|HQ-CLI) MACHINE="HQ-CLI" ;;
            7|BR-FW)  MACHINE="BR-FW" ;;
        esac
    done

    if [ "$MACHINE" = "BR-FW" ]; then
        echo "[BR-FW] По заданию на этой машине настраивать нечего. Изменения не вносились, перезагрузка не требуется."
        return 0
    fi

    local HAS_BR_FW="y"
    HAS_BR_FW=$(ask_yn "br-fw machine present in topology? (y/n)" "y")

    local DOMAIN="$DETECTED_DOMAIN"
    local AD_REALM="${DOMAIN^^}"
    local AD_WORKGROUP="${AD_REALM%%.*}"

    local DEF_WAN_IF="ens19"
    local det_def_if
    det_def_if="$(ip -4 route show default 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="dev") {print $(i+1); exit}}' || true)"
    [ -n "$det_def_if" ] && DEF_WAN_IF="$det_def_if"

    local HQ_RTR_WAN_IF="$DEF_WAN_IF" HQ_RTR_CLI_IF=""
    local BR_RTR_WAN_IF="$DEF_WAN_IF"

    if [ "$MACHINE" = "HQ-RTR" ]; then
        echo ""
        HQ_RTR_WAN_IF=$(ask "wan iface" "$DEF_WAN_IF")
    elif [ "$MACHINE" = "BR-RTR" ]; then
        echo ""
        BR_RTR_WAN_IF=$(ask "wan iface" "$DEF_WAN_IF")
    fi

    # Auto-detect local machine's own IP/CIDR(s)
    local LOCAL_PRIMARY_CIDR=""
    LOCAL_PRIMARY_CIDR="$(ip -o -4 addr show scope global 2>/dev/null | awk '{print $4; exit}' || true)"

    local -a ISP_LOCAL_CIDRS=()
    mapfile -t ISP_LOCAL_CIDRS < <(ip -o -4 addr show scope global 2>/dev/null | awk '{print $4}')

    local ISP_CIDR="172.16.1.1/28"
    local HQ_RTR_WAN_CIDR="172.16.1.2/28"
    local BR_RTR_WAN_CIDR="172.16.2.2/28"
    local BR_FW_CIDR="192.168.30.2/30"
    local HQ_SRV_CIDR="192.168.100.2/27"
    local BR_SRV_CIDR="192.168.0.2/28"
    local HQ_CLI_CIDR="192.168.200.2/28"

    local SELF_NET_AUTO=""
    case "$MACHINE" in
        ISP)
            local c_item
            for c_item in "${ISP_LOCAL_CIDRS[@]+"${ISP_LOCAL_CIDRS[@]}"}"; do
                if [[ "$c_item" == 172.16.1.* ]]; then
                    ISP_CIDR="$c_item"
                    break
                fi
            done
            if [[ "$ISP_CIDR" != 172.16.1.* ]] && [ "${#ISP_LOCAL_CIDRS[@]}" -gt 0 ]; then
                ISP_CIDR="${ISP_LOCAL_CIDRS[0]}"
            fi
            SELF_NET_AUTO="auto (${ISP_LOCAL_CIDRS[*]:-$ISP_CIDR})"
            ;;
        HQ-RTR)
            local wan_c
            wan_c="$(ip -o -4 addr show dev "$HQ_RTR_WAN_IF" scope global 2>/dev/null | awk '{print $4; exit}' || true)"
            [ -n "$wan_c" ] && validate_cidr "$wan_c" && HQ_RTR_WAN_CIDR="$wan_c"
            SELF_NET_AUTO="$HQ_RTR_WAN_CIDR (auto from $HQ_RTR_WAN_IF)"
            ;;
        BR-RTR)
            local wan_c
            wan_c="$(ip -o -4 addr show dev "$BR_RTR_WAN_IF" scope global 2>/dev/null | awk '{print $4; exit}' || true)"
            [ -n "$wan_c" ] && validate_cidr "$wan_c" && BR_RTR_WAN_CIDR="$wan_c"
            SELF_NET_AUTO="$BR_RTR_WAN_CIDR (auto from $BR_RTR_WAN_IF)"
            ;;
        HQ-SRV)
            [ -n "$LOCAL_PRIMARY_CIDR" ] && validate_cidr "$LOCAL_PRIMARY_CIDR" && HQ_SRV_CIDR="$LOCAL_PRIMARY_CIDR"
            SELF_NET_AUTO="$HQ_SRV_CIDR (auto)"
            ;;
        BR-SRV)
            [ -n "$LOCAL_PRIMARY_CIDR" ] && validate_cidr "$LOCAL_PRIMARY_CIDR" && BR_SRV_CIDR="$LOCAL_PRIMARY_CIDR"
            SELF_NET_AUTO="$BR_SRV_CIDR (auto)"
            ;;
        HQ-CLI)
            [ -n "$LOCAL_PRIMARY_CIDR" ] && validate_cidr "$LOCAL_PRIMARY_CIDR" && HQ_CLI_CIDR="$LOCAL_PRIMARY_CIDR"
            SELF_NET_AUTO="$HQ_CLI_CIDR (auto)"
            ;;
    esac

    echo ""
    echo "--- Network Map (Local: $SELF_NET_AUTO | br-fw: $HAS_BR_FW) ---"
    [ "$MACHINE" != "ISP" ]    && ISP_CIDR=$(ask_cidr "isp ip/mask ($(describe_peer_link ISP "$ISP_CIDR"))" "$ISP_CIDR")
    [ "$MACHINE" != "HQ-RTR" ] && HQ_RTR_WAN_CIDR=$(ask_cidr "hq-rtr wan ip/mask ($(describe_peer_link HQ-RTR "$HQ_RTR_WAN_CIDR"))" "$HQ_RTR_WAN_CIDR")
    [ "$MACHINE" != "BR-RTR" ] && BR_RTR_WAN_CIDR=$(ask_cidr "br-rtr wan ip/mask ($(describe_peer_link BR-RTR "$BR_RTR_WAN_CIDR"))" "$BR_RTR_WAN_CIDR")
    if [ "$HAS_BR_FW" = "y" ]; then
        BR_FW_CIDR=$(ask_cidr "br-fw ip/mask ($(describe_peer_link BR-FW "$BR_FW_CIDR"))" "$BR_FW_CIDR")
    fi
    [ "$MACHINE" != "HQ-SRV" ] && HQ_SRV_CIDR=$(ask_cidr "hq-srv ip/mask ($(describe_peer_link HQ-SRV "$HQ_SRV_CIDR"))" "$HQ_SRV_CIDR")
    [ "$MACHINE" != "BR-SRV" ] && BR_SRV_CIDR=$(ask_cidr "br-srv ip/mask ($(describe_peer_link BR-SRV "$BR_SRV_CIDR"))" "$BR_SRV_CIDR")
    [ "$MACHINE" != "HQ-CLI" ] && HQ_CLI_CIDR=$(ask_cidr "hq-cli ip/mask ($(describe_peer_link HQ-CLI "$HQ_CLI_CIDR"))" "$HQ_CLI_CIDR")

    # Derive clean host IPs and network CIDRs automatically
    local ISP_IP="${ISP_CIDR%/*}"
    local HQ_RTR_WAN_IP="${HQ_RTR_WAN_CIDR%/*}"
    local BR_RTR_WAN_IP="${BR_RTR_WAN_CIDR%/*}"
    local BR_FW_IP="${BR_FW_CIDR%/*}"
    local HQ_SRV_IP="${HQ_SRV_CIDR%/*}"
    local BR_SRV_IP="${BR_SRV_CIDR%/*}"
    local HQ_CLI_IP="${HQ_CLI_CIDR%/*}"

    local ISP_NET HQ_RTR_WAN_NET BR_RTR_WAN_NET BR_FW_NET HQ_SRV_NET BR_SRV_NET HQ_CLI_NET
    ISP_NET=$(calc_net "$ISP_CIDR")
    HQ_RTR_WAN_NET=$(calc_net "$HQ_RTR_WAN_CIDR")
    BR_RTR_WAN_NET=$(calc_net "$BR_RTR_WAN_CIDR")
    BR_FW_NET=$(calc_net "$BR_FW_CIDR")
    HQ_SRV_NET=$(calc_net "$HQ_SRV_CIDR")
    BR_SRV_NET=$(calc_net "$BR_SRV_CIDR")
    HQ_CLI_NET=$(calc_net "$HQ_CLI_CIDR")

    # Role-specific variables & defaults (port 8080 everywhere by default)
    local ISP_NTP_UPSTREAM="none" ISP_STRATUM="7" ISP_USE_SITES="y"
    local ISP_WEB_LISTEN_PORT="8080" ISP_WEB_UPSTREAM_PORT="8080" ISP_WEB_LOGIN="WEB" ISP_WEB_PASS="P@ssw0rd"
    local ISP_DOCKER_LISTEN_PORT="8080" ISP_DOCKER_UPSTREAM_PORT="8080"
    local ISP_SSH_USER="net_admin" ISP_SSH_PASS="P@ssw0rd" ISP_SSH_PORT="22"

    local HQ_RTR_WEB_EXT="8080" HQ_RTR_WEB_INT="8080" HQ_RTR_SSH_EXT="2027" HQ_RTR_SSH_INT="2027"
    local HQ_RTR_SSH_USER="net_admin" HQ_RTR_SSH_PASS="P@ssw0rd" HQ_RTR_MGMT_SSH_PORT="22"

    local BR_RTR_DOC_EXT="8080" BR_RTR_DOC_INT="8080" BR_RTR_SSH_EXT="2027" BR_RTR_SSH_INT="2027"
    local BR_RTR_SSH_USER="net_admin" BR_RTR_SSH_PASS="P@ssw0rd" BR_RTR_MGMT_SSH_PORT="22"

    local DEF_DISKS="sdb,sdc"
    if [ "${#FREE_DISKS_ARR[@]}" -ge 2 ]; then
        DEF_DISKS="${FREE_DISKS_ARR[0]},${FREE_DISKS_ARR[1]}"
    fi

    local HQ_RAID_LEVEL="0" HQ_RAID_DISKS="$DEF_DISKS" HQ_RAID_FOLDER="/raid" HQ_NFS_FOLDER="nfs"
    local HQ_ISO_PATH="$SCAN_ISO" HQ_WEB_PORT="8080"
    local HQ_DETECTED_DBMS="mariadb" HQ_DETECTED_DBMS_REASON="default ALT Linux DBMS"
    local HQ_DBMS="mariadb" HQ_DBMS_LABEL="MariaDB"
    local HQ_DB_PORT="3306"
    local HQ_DB_NAME="webdb" HQ_DB_USER="web" HQ_DB_PASS="P@ssw0rd"
    local HQ_SRV_SSH_USER="sshuser" HQ_SRV_SSH_PASS="P@ssw0rd" HQ_SRV_SSH_PORT="2027"

    local BR_DOMAIN="${DOMAIN^^}" BR_ADMIN_PASS="P@ssw0rd"
    local BR_USER_PREFIX="hquser" BR_USER_COUNT="5" BR_USER_PASS="P@ssw0rd" BR_GROUP="hq"
    local BR_ISO_PATH="$SCAN_ISO" BR_DOCKER_PORT="8080"

    # Ansible target credentials on BR-SRV
    local ANS_HQ_SRV_USER="sshuser" ANS_HQ_SRV_PASS="P@ssw0rd" ANS_HQ_SRV_PORT="2027"
    local ANS_HQ_CLI_USER="sshuser" ANS_HQ_CLI_PASS="P@ssw0rd" ANS_HQ_CLI_PORT="22"
    local ANS_HQ_RTR_USER="net_admin" ANS_HQ_RTR_PASS="P@ssw0rd" ANS_HQ_RTR_PORT="22"
    local ANS_BR_RTR_USER="net_admin" ANS_BR_RTR_PASS="P@ssw0rd" ANS_BR_RTR_PORT="22"

    local CLI_DOMAIN="$DOMAIN" CLI_ADMIN_USER="Administrator" CLI_ADMIN_PASS="P@ssw0rd"
    local CLI_SUDO_GROUP="hq" CLI_SUDO_CMDS="/bin/cat,/bin/grep,/usr/bin/id"
    local CLI_NFS_SRV_DIR="/raid/nfs" CLI_NFS_LOC_DIR="/mnt/nfs"
    local CLI_USE_SITES="y" CLI_INSTALL_BROWSER="y"
    local CLI_SSH_USER="sshuser" CLI_SSH_PASS="P@ssw0rd" CLI_SSH_PORT="22"
    local CLI_DL_URL="https://clck.ru/3XkwNQ"
    local CLI_DL_FALLBACK="https://raw.githubusercontent.com/p-q1/n2/main/%D0%9F%D1%80%D0%BE%D0%B2%D0%B5%D1%80%D0%BA%D0%B0.txt"

    echo ""
    echo "--- Role Parameters ($MACHINE) ---"
    case "$MACHINE" in
        ISP)
            ISP_STRATUM=$(ask_int_range "local chrony stratum" "7" 1 15)
            ISP_NTP_UPSTREAM=$(ask "upstream ntp pool ('none' = pure stratum $ISP_STRATUM)" "none")
            ISP_USE_SITES=$(ask_yn "use sites [y/n]" "y")
            if [ "$ISP_USE_SITES" = "y" ]; then
                ISP_WEB_LISTEN_PORT=$(ask_port "web listen port (on ISP)" "8080")
                ISP_WEB_UPSTREAM_PORT=$(ask_port "web upstream port (to hq-rtr)" "$ISP_WEB_LISTEN_PORT")
                ISP_WEB_LOGIN=$(ask "web login" "WEB")
                ISP_WEB_PASS=$(ask_secret "web password" "P@ssw0rd")
                ISP_DOCKER_LISTEN_PORT=$(ask_port "docker listen port (on ISP)" "8080")
                ISP_DOCKER_UPSTREAM_PORT=$(ask_port "docker upstream port (to br-rtr)" "$ISP_DOCKER_LISTEN_PORT")
            fi
            echo ""
            echo "[!] WARNING: SSH user will be created immediately on ISP after confirmation."
            echo "    Do NOT run BR-SRV until SSH users exist on HQ-SRV, HQ-CLI, HQ-RTR, and BR-RTR!"
            ISP_SSH_USER=$(ask "ansible ssh user (local)" "net_admin")
            ISP_SSH_PASS=$(ask_secret "ansible ssh password (local)" "P@ssw0rd")
            ISP_SSH_PORT=$(ask_port "local sshd port" "22")
            ;;
        HQ-RTR)
            local def_cli_if=""
            def_cli_if="$(find_iface_by_net "$HQ_CLI_NET" || true)"
            if [ -z "$def_cli_if" ]; then
                def_cli_if="$(ip -o -4 addr show scope global 2>/dev/null | awk -v w="$HQ_RTR_WAN_IF" '$2!=w{print $2}' | tail -n 1 || true)"
            fi
            [ -n "$def_cli_if" ] || def_cli_if="ens21"
            HQ_RTR_CLI_IF=$(ask "hq-cli iface" "$def_cli_if")
            HQ_RTR_WEB_EXT=$(ask_port "web ext port" "8080")
            HQ_RTR_WEB_INT=$(ask_port "web int port" "$HQ_RTR_WEB_EXT")
            HQ_RTR_SSH_EXT=$(ask_port "ssh ext port (to hq-srv)" "2027")
            HQ_RTR_SSH_INT=$(ask_port "ssh int port (to hq-srv)" "2027")
            echo ""
            echo "[!] WARNING: SSH user will be created immediately on HQ-RTR after confirmation."
            echo "    Do NOT run BR-SRV until SSH users exist on HQ-SRV, HQ-CLI, HQ-RTR, and BR-RTR!"
            HQ_RTR_SSH_USER=$(ask "ansible ssh user (local)" "net_admin")
            HQ_RTR_SSH_PASS=$(ask_secret "ansible ssh password (local)" "P@ssw0rd")
            HQ_RTR_MGMT_SSH_PORT=$(ask_port "local sshd port" "22")
            ;;
        BR-RTR)
            BR_RTR_DOC_EXT=$(ask_port "docker ext port" "8080")
            BR_RTR_DOC_INT=$(ask_port "docker int port" "$BR_RTR_DOC_EXT")
            BR_RTR_SSH_EXT=$(ask_port "ssh ext port (to br-srv)" "2027")
            BR_RTR_SSH_INT=$(ask_port "ssh int port (to br-srv)" "2027")
            echo ""
            echo "[!] WARNING: SSH user will be created immediately on BR-RTR after confirmation."
            echo "    Do NOT run BR-SRV until SSH users exist on HQ-SRV, HQ-CLI, HQ-RTR, and BR-RTR!"
            BR_RTR_SSH_USER=$(ask "ansible ssh user (local)" "net_admin")
            BR_RTR_SSH_PASS=$(ask_secret "ansible ssh password (local)" "P@ssw0rd")
            BR_RTR_MGMT_SSH_PORT=$(ask_port "local sshd port" "22")
            ;;
        HQ-SRV)
            HQ_RAID_LEVEL=$(ask_raid_level "0")
            HQ_RAID_DISKS=$(ask_raid_disks "$DEF_DISKS")
            HQ_RAID_FOLDER=$(ask "raid folder" "/raid")
            HQ_NFS_FOLDER=$(ask "nfs folder" "nfs")
            HQ_ISO_PATH=$(ask "iso path" "$SCAN_ISO")
            HQ_WEB_PORT=$(ask_port "web port" "8080")

            probe_hq_srv_dbms "$HQ_ISO_PATH"
            local def_db_num="1"
            case "$HQ_DETECTED_DBMS" in
                mariadb)    def_db_num="1" ;;
                postgresql) def_db_num="2" ;;
                mysql)      def_db_num="3" ;;
                sqlite)     def_db_num="4" ;;
                *)          def_db_num="1" ;;
            esac

            echo ""
            echo "Select DBMS for HQ-SRV web database:"
            echo "  [Detected: ${HQ_DETECTED_DBMS^^} — ${HQ_DETECTED_DBMS_REASON}]"
            echo "  1) MariaDB    (default ALT Linux / MySQL-compatible)"
            echo "  2) PostgreSQL (postgres / postgresql-server)"
            echo "  3) MySQL      (MySQL-server / MariaDB drop-in)"
            echo "  4) SQLite     (sqlite3 file database)"
            local db_choice=""
            while true; do
                read -r -p "DBMS [1-4 or name] [$def_db_num]: " db_choice
                db_choice="${db_choice:-$def_db_num}"
                case "${db_choice,,}" in
                    1|mariadb)
                        HQ_DBMS="mariadb"
                        HQ_DBMS_LABEL="MariaDB"
                        HQ_DB_PORT="3306"
                        break
                        ;;
                    2|postgres|postgresql|pgsql)
                        HQ_DBMS="postgresql"
                        HQ_DBMS_LABEL="PostgreSQL"
                        HQ_DB_PORT="5432"
                        break
                        ;;
                    3|mysql)
                        HQ_DBMS="mysql"
                        HQ_DBMS_LABEL="MySQL"
                        HQ_DB_PORT="3306"
                        break
                        ;;
                    4|sqlite|sqlite3)
                        HQ_DBMS="sqlite"
                        HQ_DBMS_LABEL="SQLite"
                        HQ_DB_PORT="0"
                        break
                        ;;
                    *)
                        echo "Select a number from 1 to 4 (or DBMS name)." >&2
                        ;;
                esac
            done

            HQ_DB_NAME=$(ask "db name" "webdb")
            if [ "$HQ_DBMS" != "sqlite" ]; then
                HQ_DB_USER=$(ask "db user" "web")
                HQ_DB_PASS=$(ask_secret "db password" "P@ssw0rd")
            fi
            echo ""
            echo "[!] WARNING: SSH user will be created immediately on HQ-SRV after confirmation."
            echo "    Do NOT run BR-SRV until SSH users exist on HQ-SRV, HQ-CLI, HQ-RTR, and BR-RTR!"
            HQ_SRV_SSH_USER=$(ask "ansible ssh user (local)" "sshuser")
            HQ_SRV_SSH_PASS=$(ask_secret "ansible ssh password (local)" "P@ssw0rd")
            HQ_SRV_SSH_PORT=$(ask_port "local sshd port" "2027")
            ;;
        BR-SRV)
            echo ""
            echo "=========================================================================="
            echo "[!] CRITICAL WARNING BEFORE CONFIGURING BR-SRV:"
            echo "    Do NOT run BR-SRV until SSH users have been verified and created"
            echo "    on ALL required machines: HQ-SRV, HQ-CLI, HQ-RTR, and BR-RTR!"
            echo "=========================================================================="
            BR_DOMAIN=$(ask_domain "domain" "${DOMAIN^^}")
            DOMAIN="${BR_DOMAIN,,}"
            AD_REALM="${BR_DOMAIN^^}"
            AD_WORKGROUP="${AD_REALM%%.*}"
            BR_ADMIN_PASS=$(ask_secret "admin password" "P@ssw0rd")
            BR_USER_PREFIX=$(ask "user prefix" "hquser")
            BR_USER_COUNT=$(ask_int_range "user count" "5" 1 100)
            BR_USER_PASS=$(ask_secret "user password" "P@ssw0rd")
            BR_GROUP=$(ask "group" "hq")
            BR_ISO_PATH=$(ask "iso path" "$SCAN_ISO")
            BR_DOCKER_PORT=$(ask_port "docker port" "8080")
            echo ""
            echo "Enter verified SSH user, password, and port for each Ansible target host:"
            ANS_HQ_SRV_USER=$(ask "hq-srv ($HQ_SRV_IP) ssh user" "sshuser")
            ANS_HQ_SRV_PASS=$(ask_secret "hq-srv ($HQ_SRV_IP) ssh password" "P@ssw0rd")
            ANS_HQ_SRV_PORT=$(ask_port "hq-srv ($HQ_SRV_IP) ssh port" "2027")
            ANS_HQ_CLI_USER=$(ask "hq-cli ($HQ_CLI_IP) ssh user" "sshuser")
            ANS_HQ_CLI_PASS=$(ask_secret "hq-cli ($HQ_CLI_IP) ssh password" "P@ssw0rd")
            ANS_HQ_CLI_PORT=$(ask_port "hq-cli ($HQ_CLI_IP) ssh port" "22")
            ANS_HQ_RTR_USER=$(ask "hq-rtr ($HQ_RTR_WAN_IP) ssh user" "net_admin")
            ANS_HQ_RTR_PASS=$(ask_secret "hq-rtr ($HQ_RTR_WAN_IP) ssh password" "P@ssw0rd")
            ANS_HQ_RTR_PORT=$(ask_port "hq-rtr ($HQ_RTR_WAN_IP) ssh port" "22")
            ANS_BR_RTR_USER=$(ask "br-rtr ($BR_RTR_WAN_IP) ssh user" "net_admin")
            ANS_BR_RTR_PASS=$(ask_secret "br-rtr ($BR_RTR_WAN_IP) ssh password" "P@ssw0rd")
            ANS_BR_RTR_PORT=$(ask_port "br-rtr ($BR_RTR_WAN_IP) ssh port" "22")
            ;;
        HQ-CLI)
            CLI_DOMAIN=$(ask_domain "domain" "$DOMAIN")
            DOMAIN="${CLI_DOMAIN,,}"
            AD_REALM="${CLI_DOMAIN^^}"
            AD_WORKGROUP="${AD_REALM%%.*}"
            CLI_ADMIN_USER=$(ask "admin user" "Administrator")
            CLI_ADMIN_PASS=$(ask_secret "admin password" "P@ssw0rd")
            CLI_SUDO_GROUP=$(ask "sudo group" "hq")
            CLI_SUDO_CMDS=$(ask "sudo commands" "/bin/cat,/bin/grep,/usr/bin/id")
            CLI_NFS_SRV_DIR=$(ask "nfs server folder" "/raid/nfs")
            CLI_NFS_LOC_DIR=$(ask "nfs local folder" "/mnt/nfs")
            echo ""
            echo "[!] WARNING: Ansible SSH user will be configured immediately (existing local user passwords stay untouched)."
            echo "    Do NOT run BR-SRV until SSH users exist on HQ-SRV, HQ-CLI, HQ-RTR, and BR-RTR!"
            CLI_SSH_USER=$(ask "ansible ssh user (local)" "sshuser")
            CLI_SSH_PASS=$(ask_secret "ansible ssh password (for $CLI_SSH_USER)" "P@ssw0rd")
            CLI_SSH_PORT=$(ask_port "local sshd port" "22")
            CLI_USE_SITES=$(ask_yn "use sites [y/n]" "y")
            CLI_INSTALL_BROWSER=$(ask_yn "install browser [y/n]" "y")
            CLI_DL_URL=$(ask "download url" "https://clck.ru/3XkwNQ")
            ;;
    esac

    # --- Compact Configuration Summary & Confirmation ---
    echo ""
    echo "--- Configuration Summary ($MACHINE) ---"
    if [ "$HAS_BR_FW" = "y" ]; then
        echo "NET: isp=$ISP_IP | hq-rtr=$HQ_RTR_WAN_IP | br-rtr=$BR_RTR_WAN_IP | br-fw=$BR_FW_IP ($BR_FW_NET)"
    else
        echo "NET: isp=$ISP_IP | hq-rtr=$HQ_RTR_WAN_IP | br-rtr=$BR_RTR_WAN_IP | br-fw=disabled"
    fi
    echo "     hq-srv=$HQ_SRV_IP | br-srv=$BR_SRV_IP | hq-cli=$HQ_CLI_IP ($HQ_CLI_NET)"
    case "$MACHINE" in
        ISP)
            echo "NTP: stratum=$ISP_STRATUM | upstream=$ISP_NTP_UPSTREAM | SSH=${ISP_SSH_USER}:${ISP_SSH_PORT}"
            if [ "$ISP_USE_SITES" = "y" ]; then
                echo "PROXY: web.${DOMAIN}:${ISP_WEB_LISTEN_PORT}->${HQ_RTR_WAN_IP}:${ISP_WEB_UPSTREAM_PORT} (user=${ISP_WEB_LOGIN}) | docker.${DOMAIN}:${ISP_DOCKER_LISTEN_PORT}->${BR_RTR_WAN_IP}:${ISP_DOCKER_UPSTREAM_PORT}"
            else
                echo "PROXY: disabled"
            fi
            ;;
        HQ-RTR)
            echo "IFACE: wan=$HQ_RTR_WAN_IF | hq-cli=$HQ_RTR_CLI_IF ($HQ_CLI_NET) | NTP: $ISP_IP | SSH: ${HQ_RTR_SSH_USER}:${HQ_RTR_MGMT_SSH_PORT}"
            echo "DNAT: ${HQ_RTR_WAN_IP}:${HQ_RTR_WEB_EXT}->${HQ_SRV_IP}:${HQ_RTR_WEB_INT}, ${HQ_RTR_WAN_IP}:${HQ_RTR_SSH_EXT}->${HQ_SRV_IP}:${HQ_RTR_SSH_INT}"
            ;;
        BR-RTR)
            echo "NTP: server=$ISP_IP | SSH: ${BR_RTR_SSH_USER}:${BR_RTR_MGMT_SSH_PORT}"
            echo "DNAT ($BR_RTR_WAN_IF): ${BR_RTR_WAN_IP}:${BR_RTR_DOC_EXT}->${BR_SRV_IP}:${BR_RTR_DOC_INT}, ${BR_RTR_WAN_IP}:${BR_RTR_SSH_EXT}->${BR_SRV_IP}:${BR_RTR_SSH_INT}"
            ;;
        HQ-SRV)
            local nfs_clean_sub="${HQ_NFS_FOLDER#/}"
            echo "RAID: /dev/md0 level=$HQ_RAID_LEVEL disks=$HQ_RAID_DISKS -> $HQ_RAID_FOLDER (ext4 UUID)"
            echo "NFS:  ${HQ_RAID_FOLDER%/}/${nfs_clean_sub} -> ${HQ_CLI_NET}, ${HQ_SRV_NET} (insecure) | NTP: $ISP_IP"
            if [ "$HQ_DBMS" = "sqlite" ]; then
                echo "WEB:  port=$HQ_WEB_PORT | dbms=${HQ_DBMS_LABEL} | db=${HQ_DB_NAME}.db | iso=$HQ_ISO_PATH | SSH: ${HQ_SRV_SSH_USER}:${HQ_SRV_SSH_PORT}"
            else
                echo "WEB:  port=$HQ_WEB_PORT | dbms=${HQ_DBMS_LABEL} | db=$HQ_DB_NAME | user=$HQ_DB_USER | iso=$HQ_ISO_PATH | SSH: ${HQ_SRV_SSH_USER}:${HQ_SRV_SSH_PORT}"
            fi
            ;;
        BR-SRV)
            echo "AD:   $AD_REALM ($AD_WORKGROUP) | group=$BR_GROUP | ${BR_USER_PREFIX}1..${BR_USER_PREFIX}${BR_USER_COUNT}"
            echo "APP:  iso=$BR_ISO_PATH | docker_port=$BR_DOCKER_PORT | NTP: $ISP_IP"
            echo "ANS:  hq-srv=${ANS_HQ_SRV_USER}@${HQ_SRV_IP}:${ANS_HQ_SRV_PORT}, hq-cli=${ANS_HQ_CLI_USER}@${HQ_CLI_IP}:${ANS_HQ_CLI_PORT}, hq-rtr=${ANS_HQ_RTR_USER}@${HQ_RTR_WAN_IP}:${ANS_HQ_RTR_PORT}, br-rtr=${ANS_BR_RTR_USER}@${BR_RTR_WAN_IP}:${ANS_BR_RTR_PORT}"
            ;;
        HQ-CLI)
            echo "AD:   $DOMAIN (admin=$CLI_ADMIN_USER) | sudo=$CLI_SUDO_GROUP ($CLI_SUDO_CMDS) | SSH: ${CLI_SSH_USER}:${CLI_SSH_PORT} (existing user passwords preserved)"
            echo "NFS:  ${HQ_SRV_IP}:${CLI_NFS_SRV_DIR} -> $CLI_NFS_LOC_DIR | NTP: $ISP_IP | sites=$CLI_USE_SITES | browser=$CLI_INSTALL_BROWSER"
            echo "FILE: $CLI_DL_URL -> Desktop/Проверка.txt"
            ;;
    esac
    echo "----------------------------------------"

    local CONFIRM
    CONFIRM=$(ask_yn "Apply configuration now? (y/n)" "y")
    if [ "$CONFIRM" != "y" ]; then
        echo "Aborted."
        return 1
    fi

    # --- Internal Configuration Primitives ---
    local TASK_ERR=""
    local -a FAILED_TASKS=()
    local ISO_MOUNT="/mnt/iso"
    local ISO_FOUND_COMPOSE="" ISO_FOUND_INDEX="" ISO_FOUND_DUMP="" ISO_FOUND_LOGO=""
    local -a MDB_CONN_ARGS=(-u root)

    ensure_local_ssh_ready() {
        local ssh_user="$1" ssh_port="$2" ssh_pass="${3:-P@ssw0rd}" add_sudo="${4:-y}"
        if ! command -v sshd >/dev/null 2>&1; then
            apt-get update >/dev/null 2>&1 || true
            apt-get install -y openssh-server >/dev/null 2>&1 || true
        fi
        if ! id "$ssh_user" >/dev/null 2>&1; then
            useradd -m -s /bin/bash "$ssh_user" || { TASK_ERR="failed to create user $ssh_user"; return 1; }
        else
            usermod -U "$ssh_user" 2>/dev/null || true
            case "$(getent passwd "$ssh_user" | cut -d: -f7)" in
                */nologin|*/false|"") usermod -s /bin/bash "$ssh_user" 2>/dev/null || true ;;
            esac
        fi
        echo "${ssh_user}:${ssh_pass}" | chpasswd || { TASK_ERR="failed to set password for $ssh_user"; return 1; }

        local u_home
        u_home="$(getent passwd "$ssh_user" | cut -d: -f6)"
        [ -z "$u_home" ] && u_home="/home/${ssh_user}"
        mkdir -p "${u_home}/.ssh"
        chmod 700 "${u_home}/.ssh"
        touch "${u_home}/.ssh/authorized_keys"
        chmod 600 "${u_home}/.ssh/authorized_keys"
        chown -R "${ssh_user}:${ssh_user}" "${u_home}/.ssh" 2>/dev/null || true

        if [ "$add_sudo" = "y" ]; then
            getent group wheel >/dev/null 2>&1 && usermod -aG wheel "$ssh_user" 2>/dev/null || true
            printf '%s ALL=(ALL) NOPASSWD: ALL\n' "$ssh_user" > "/etc/sudoers.d/90-${ssh_user}-nopasswd"
            chmod 0440 "/etc/sudoers.d/90-${ssh_user}-nopasswd"
        fi

        local sshd_cfg="/etc/openssh/sshd_config"
        [ -f "$sshd_cfg" ] || sshd_cfg="/etc/ssh/sshd_config"
        local sshd_drop_dir
        sshd_drop_dir="$(dirname "$sshd_cfg")/sshd_config.d"
        if [ -d "$sshd_drop_dir" ]; then
            cat > "${sshd_drop_dir}/00-mod2-ssh.conf" <<EOF
Port ${ssh_port}
UsePAM yes
PubkeyAuthentication yes
PasswordAuthentication yes
EOF
        fi
        if [ -f "$sshd_cfg" ]; then
            grep -Eq '^[[:space:]]*#?[[:space:]]*Port[[:space:]]+' "$sshd_cfg" \
                && sed -i -E "s/^[[:space:]]*#?[[:space:]]*Port[[:space:]].*/Port ${ssh_port}/" "$sshd_cfg" \
                || echo "Port ${ssh_port}" >> "$sshd_cfg"
            grep -Eq '^[[:space:]]*#?[[:space:]]*UsePAM[[:space:]]+' "$sshd_cfg" \
                && sed -i -E 's/^[[:space:]]*#?[[:space:]]*UsePAM[[:space:]].*/UsePAM yes/' "$sshd_cfg" \
                || echo "UsePAM yes" >> "$sshd_cfg"
            grep -Eq '^[[:space:]]*#?[[:space:]]*PubkeyAuthentication[[:space:]]+' "$sshd_cfg" \
                && sed -i -E 's/^[[:space:]]*#?[[:space:]]*PubkeyAuthentication[[:space:]].*/PubkeyAuthentication yes/' "$sshd_cfg" \
                || echo "PubkeyAuthentication yes" >> "$sshd_cfg"
            grep -Eq '^[[:space:]]*#?[[:space:]]*PasswordAuthentication[[:space:]]+' "$sshd_cfg" \
                && sed -i -E 's/^[[:space:]]*#?[[:space:]]*PasswordAuthentication[[:space:]].*/PasswordAuthentication yes/' "$sshd_cfg" \
                || echo "PasswordAuthentication yes" >> "$sshd_cfg"
            if grep -Eq '^[[:space:]]*AllowUsers[[:space:]]+' "$sshd_cfg" && ! grep -Eq "^[[:space:]]*AllowUsers[[:space:]].*\b${ssh_user}\b" "$sshd_cfg"; then
                sed -i -E "s/^([[:space:]]*AllowUsers[[:space:]]+.*)/\1 ${ssh_user}/" "$sshd_cfg"
            fi
            if grep -Eq '^[[:space:]]*AllowGroups[[:space:]]+' "$sshd_cfg" && ! grep -Eq '^[[:space:]]*AllowGroups[[:space:]].*\bwheel\b' "$sshd_cfg"; then
                sed -i -E 's/^([[:space:]]*AllowGroups[[:space:]]+.*)/\1 wheel/' "$sshd_cfg"
            fi
        fi

        if ! sshd -t 2>/dev/null; then
            TASK_ERR="sshd_config syntax validation failed"
            return 1
        fi
        systemctl enable --now sshd >/dev/null 2>&1 || systemctl enable --now ssh >/dev/null 2>&1 || true
        systemctl restart sshd >/dev/null 2>&1 || systemctl restart ssh >/dev/null 2>&1 || true
        if ! systemctl is-active --quiet sshd 2>/dev/null && ! systemctl is-active --quiet ssh 2>/dev/null; then
            TASK_ERR="sshd service failed to start"
            return 1
        fi
        return 0
    }

    # --- STEP 0 (HOT SSH PROVISIONING): Immediate SSH Setup Before Package Installs ---
    local HOT_SSH_STATUS="ok" HOT_SSH_INFO=""
    case "$MACHINE" in
        ISP)    ensure_local_ssh_ready "$ISP_SSH_USER" "$ISP_SSH_PORT" "$ISP_SSH_PASS" "y" && HOT_SSH_INFO="${ISP_SSH_USER}:${ISP_SSH_PORT}" || HOT_SSH_STATUS="fail" ;;
        HQ-RTR) ensure_local_ssh_ready "$HQ_RTR_SSH_USER" "$HQ_RTR_MGMT_SSH_PORT" "$HQ_RTR_SSH_PASS" "y" && HOT_SSH_INFO="${HQ_RTR_SSH_USER}:${HQ_RTR_MGMT_SSH_PORT}" || HOT_SSH_STATUS="fail" ;;
        BR-RTR) ensure_local_ssh_ready "$BR_RTR_SSH_USER" "$BR_RTR_MGMT_SSH_PORT" "$BR_RTR_SSH_PASS" "y" && HOT_SSH_INFO="${BR_RTR_SSH_USER}:${BR_RTR_MGMT_SSH_PORT}" || HOT_SSH_STATUS="fail" ;;
        HQ-SRV) ensure_local_ssh_ready "$HQ_SRV_SSH_USER" "$HQ_SRV_SSH_PORT" "$HQ_SRV_SSH_PASS" "y" && HOT_SSH_INFO="${HQ_SRV_SSH_USER}:${HQ_SRV_SSH_PORT}" || HOT_SSH_STATUS="fail" ;;
        HQ-CLI) ensure_local_ssh_ready "$CLI_SSH_USER" "$CLI_SSH_PORT" "$CLI_SSH_PASS" "y" && HOT_SSH_INFO="${CLI_SSH_USER}:${CLI_SSH_PORT}" || HOT_SSH_STATUS="fail" ;;
        BR-SRV) ensure_local_ssh_ready "sshuser" "2027" "$BR_ADMIN_PASS" "y" && HOT_SSH_INFO="sshuser:2027" || HOT_SSH_STATUS="fail" ;;
    esac

    clear
    if [ "$HOT_SSH_STATUS" = "ok" ]; then
        echo "[SSH] Ready (${HOT_SSH_INFO}). Do NOT run BR-SRV until HQ-SRV, HQ-CLI, HQ-RTR, BR-RTR have SSH ready!"
    else
        echo "[SSH] Warning: initial SSH setup will retry during commit (${TASK_ERR:-sshd})."
    fi

    # --- Stage 3: Ensure Repos (including matching noarch) & Modular Package Installation ---
    ensure_alt_noarch_repo() {
        local f line new_line added=0
        for f in /etc/apt/sources.list /etc/apt/sources.list.d/*.list; do
            [ -f "$f" ] || continue
            while IFS= read -r line; do
                [[ "$line" =~ ^[[:space:]]*rpm[[:space:]]+.*x86_64[[:space:]]+classic ]] || continue
                new_line="$(sed -E 's|/x86_64([[:space:]]+classic)|/noarch\1|; s|[[:space:]]x86_64([[:space:]]+classic)| noarch\1|' <<< "$line")"
                if [ "$new_line" != "$line" ] && ! grep -qRF "$new_line" /etc/apt/sources.list /etc/apt/sources.list.d/ 2>/dev/null; then
                    mkdir -p /etc/apt/sources.list.d
                    echo "$new_line" >> /etc/apt/sources.list.d/mod2-noarch.list
                    added=1
                fi
            done < "$f"
        done
        [ "$added" -eq 1 ] && apt-get update >/dev/null 2>&1 || true
    }

    local -a CORE_PKGS=(iproute2 iputils procps curl openssh-server python3)
    local -a ROLE_PKGS=()
    case "$MACHINE" in
        ISP)
            ROLE_PKGS=(chrony)
            [ "$ISP_USE_SITES" = "y" ] && ROLE_PKGS+=(nginx apache2-htpasswd)
            ;;
        HQ-RTR)
            ROLE_PKGS=(iptables chrony)
            ;;
        BR-RTR)
            ROLE_PKGS=(iptables chrony)
            ;;
        HQ-SRV)
            ROLE_PKGS=(mdadm e2fsprogs nfs-server nfs-utils rpcbind chrony apache2 bind-utils)
            case "$HQ_DBMS" in
                mariadb)
                    ROLE_PKGS+=(mariadb-server)
                    ;;
                postgresql)
                    ROLE_PKGS+=(postgresql-server postgresql)
                    ;;
                mysql)
                    ROLE_PKGS+=(MySQL-server mariadb-server)
                    ;;
                sqlite)
                    ROLE_PKGS+=(sqlite3)
                    ;;
            esac
            ;;
        BR-SRV)
            ROLE_PKGS=(chrony docker-engine docker-compose-v2 ansible openssh-clients sshpass samba-dc-client)
            ;;
        HQ-CLI)
            ensure_alt_noarch_repo
            ROLE_PKGS=(chrony nfs-utils nfs-clients rpcbind samba-common-client samba-client samba-winbind samba-winbind-clients krb5-kinit sssd sssd-ad sssd-krb5 sssd-tools)
            ;;
    esac

    local APT_LOG LAST_GET APT_URL APT_BRANCH APT_PREFIX
    APT_LOG=$(mktemp /tmp/.apt_XXXXXX)
    {
        apt-get update
        apt-get install -y "${CORE_PKGS[@]}" || true
        if [ "${#ROLE_PKGS[@]}" -gt 0 ]; then
            if ! apt-get install -y "${ROLE_PKGS[@]}"; then
                local pkg_item
                for pkg_item in "${ROLE_PKGS[@]}"; do
                    apt-get install -y "$pkg_item" || true
                done
            fi
        fi
        if [ "$MACHINE" = "HQ-CLI" ] && [ "$CLI_INSTALL_BROWSER" = "y" ]; then
            apt-get install -y yandex-browser || apt-get install -y yandex-browser-stable || true
        fi
    } 2>&1 | tee "$APT_LOG" || true

    LAST_GET=$(grep -oE '^Get:[0-9]+' "$APT_LOG" | tail -n 1 | cut -d: -f2)
    [[ "$LAST_GET" =~ ^[0-9]+$ ]] || LAST_GET=0
    APT_URL=$(awk '/^Get:[0-9]+ / {print $2}' "$APT_LOG" | tail -n 1)
    APT_BRANCH=$(awk '/^Get:[0-9]+ / {print $3}' "$APT_LOG" | tail -n 1)
    [ -n "$APT_URL" ] || APT_URL="http://altlinux.org"
    [ -n "$APT_BRANCH" ] || APT_BRANCH="p10/branch/x86_64"
    case "$APT_BRANCH" in
        */classic) APT_PREFIX="$APT_URL $APT_BRANCH" ;;
        *)         APT_PREFIX="$APT_URL $APT_BRANCH classic" ;;
    esac
    rm -f "$APT_LOG"

    fix_boot_hang() {
        if systemctl is-enabled systemd-networkd-wait-online.service >/dev/null 2>&1; then
            systemctl disable --now systemd-networkd-wait-online.service || true
            systemctl mask systemd-networkd-wait-online.service || true
        fi
        return 0
    }

    apply_etcnet_dns() {
        local ns1="$1" ns2="${2:-}" tif="${3:-}" content
        [ -z "$tif" ] && tif="$(ip -4 route show default 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="dev") {print $(i+1); exit}}')"
        if [ -n "$ns2" ] && [ "$ns2" != "$ns1" ]; then
            content="$(printf 'search %s\nnameserver %s\nnameserver %s\n' "$DOMAIN" "$ns1" "$ns2")"
        else
            content="$(printf 'search %s\nnameserver %s\n' "$DOMAIN" "$ns1")"
        fi
        if [ -n "${tif:-}" ] && [ -d "/etc/net/ifaces/${tif}" ]; then
            printf '%s\n' "$content" > "/etc/net/ifaces/${tif}/resolv.conf"
        fi
        chattr -i /etc/resolv.conf 2>/dev/null || true
        printf '%s\n' "$content" > /etc/resolv.conf
    }

    setup_chrony_client() {
        local ntp_ip="$1"
        systemctl stop systemd-timesyncd ntpd ntp || true
        systemctl disable systemd-timesyncd ntpd ntp || true
        command -v chronyd >/dev/null 2>&1 || apt-get install -y chrony || true

        local conf="/etc/chrony.conf"
        [ -f /etc/chrony/chrony.conf ] && conf="/etc/chrony/chrony.conf"
        cat > "$conf" <<EOF
server ${ntp_ip} iburst prefer
driftfile /var/lib/chrony/drift
makestep 1.0 3
rtcsync
EOF
        systemctl enable --now chronyd || systemctl enable --now chrony || true
        systemctl restart chronyd || systemctl restart chrony || true

        local w=0 synced=0
        while [ "$w" -lt 16 ]; do
            if chronyc -n sources 2>/dev/null | grep -qF "$ntp_ip"; then
                if chronyc -n tracking 2>/dev/null | grep -qiE 'Leap status[[:space:]]*:[[:space:]]*Normal'; then
                    synced=1
                    break
                fi
                if [ "$w" -eq 4 ] || [ "$w" -eq 10 ]; then
                    chronyc makestep >/dev/null 2>&1 || true
                fi
            fi
            sleep 1
            w=$((w + 1))
        done

        if ! systemctl is-active --quiet chronyd 2>/dev/null && ! systemctl is-active --quiet chrony 2>/dev/null; then
            TASK_ERR="chronyd failed to start"
            return 1
        fi
        if [ "$synced" -ne 1 ]; then
            TASK_ERR="chrony did not synchronize with ISP ($ntp_ip) — run ISP first"
            return 1
        fi
        return 0
    }

    mount_iso_source() {
        local src="$1"
        mkdir -p "$ISO_MOUNT"
        mountpoint -q "$ISO_MOUNT" && umount "$ISO_MOUNT" || true
        if [ -b "$src" ]; then
            mount -o ro "$src" "$ISO_MOUNT" || { TASK_ERR="cannot mount block device $src"; return 1; }
        elif [ -f "$src" ]; then
            mount -o loop,ro "$src" "$ISO_MOUNT" || { TASK_ERR="cannot loop-mount ISO $src"; return 1; }
        elif [ -d "$src" ]; then
            mount --bind "$src" "$ISO_MOUNT" || { TASK_ERR="cannot bind-mount $src"; return 1; }
        else
            TASK_ERR="ISO source not found: $src"
            return 1
        fi
        mountpoint -q "$ISO_MOUNT" || { TASK_ERR="ISO mountpoint $ISO_MOUNT inactive"; return 1; }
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

    ensure_mariadb_running() {
        local waited=0 sock_path=""
        MDB_CONN_ARGS=(-u root)

        if [ ! -d /var/lib/mysql/mysql ]; then
            mkdir -p /var/lib/mysql
            if command -v mariadb-install-db >/dev/null 2>&1; then
                mariadb-install-db --user=mysql --datadir=/var/lib/mysql || true
            elif command -v mysql_install_db >/dev/null 2>&1; then
                mysql_install_db --user=mysql --datadir=/var/lib/mysql || true
            fi
        fi
        mkdir -p /var/lib/mysql /var/run/mysqld /var/log/mysqld
        chown -R mysql:mysql /var/lib/mysql /var/run/mysqld /var/log/mysqld || true
        systemctl enable --now mysqld || systemctl enable --now mariadb || true
        systemctl restart mysqld || systemctl restart mariadb || true

        while [ "$waited" -lt 20 ]; do
            if mariadb-admin -u root ping >/dev/null 2>&1 || mysqladmin -u root ping >/dev/null 2>&1; then
                MDB_CONN_ARGS=(-u root)
                return 0
            fi
            for sock_path in /var/lib/mysql/mysql.sock /var/run/mysqld/mysqld.sock /run/mysqld/mysqld.sock /tmp/mysql.sock; do
                if [ -S "$sock_path" ] && mariadb-admin -u root --socket="$sock_path" ping >/dev/null 2>&1; then
                    MDB_CONN_ARGS=(-u root "--socket=${sock_path}")
                    [ "$sock_path" != "/var/lib/mysql/mysql.sock" ] && [ ! -e /var/lib/mysql/mysql.sock ] && ln -sf "$sock_path" /var/lib/mysql/mysql.sock || true
                    return 0
                fi
            done
            if mariadb-admin -u root -h 127.0.0.1 --protocol=tcp ping >/dev/null 2>&1; then
                MDB_CONN_ARGS=(-u root -h 127.0.0.1 --protocol=tcp)
                return 0
            fi
            sleep 1
            waited=$((waited + 1))
        done
        TASK_ERR="MariaDB/MySQL socket/daemon did not respond within 20s"
        return 1
    }

    ensure_postgres_running() {
        local waited=0 pg_data="/var/lib/pgsql/data"
        if ! rpm -qa 2>/dev/null | grep -qiE '^postgresql[0-9]*-server'; then
            apt-get update >/dev/null 2>&1 || true
            apt-get install -y postgresql-server postgresql >/dev/null 2>&1 || true
        fi

        local initdb_bin="" pgctl_bin="" psql_bin="" cand_bin
        for cand_bin in \
            "$(command -v initdb 2>/dev/null || true)" \
            /usr/bin/initdb \
            /usr/lib64/pgsql/bin/initdb \
            /usr/lib/pgsql/bin/initdb \
            /usr/libexec/pgsql/initdb \
            /usr/pgsql-*/bin/initdb \
            /usr/lib64/postgresql*/bin/initdb \
            /usr/lib/postgresql*/bin/initdb; do
            if [ -n "$cand_bin" ] && [ -x "$cand_bin" ]; then
                initdb_bin="$cand_bin"
                break
            fi
        done

        for cand_bin in \
            "$(command -v pg_ctl 2>/dev/null || true)" \
            /usr/bin/pg_ctl \
            /usr/lib64/pgsql/bin/pg_ctl \
            /usr/lib/pgsql/bin/pg_ctl \
            /usr/libexec/pgsql/pg_ctl \
            /usr/pgsql-*/bin/pg_ctl \
            /usr/lib64/postgresql*/bin/pg_ctl \
            /usr/lib/postgresql*/bin/pg_ctl; do
            if [ -n "$cand_bin" ] && [ -x "$cand_bin" ]; then
                pgctl_bin="$cand_bin"
                break
            fi
        done

        for cand_bin in \
            "$(command -v psql 2>/dev/null || true)" \
            /usr/bin/psql \
            /usr/lib64/pgsql/bin/psql \
            /usr/lib/pgsql/bin/psql \
            /usr/pgsql-*/bin/psql \
            /usr/lib64/postgresql*/bin/psql \
            /usr/lib/postgresql*/bin/psql; do
            if [ -n "$cand_bin" ] && [ -x "$cand_bin" ]; then
                psql_bin="$cand_bin"
                break
            fi
        done

        if [ -z "$initdb_bin" ]; then
            TASK_ERR="PostgreSQL initdb binary not found (install postgresql-server)"
            return 1
        fi
        [ -n "$psql_bin" ] || psql_bin="psql"

        id postgres >/dev/null 2>&1 || useradd -r -m -d /var/lib/pgsql -s /bin/bash postgres 2>/dev/null || true
        mkdir -p /var/lib/pgsql /var/run/postgresql
        chown -R postgres:postgres /var/lib/pgsql /var/run/postgresql 2>/dev/null || true
        chmod 750 /var/lib/pgsql 2>/dev/null || true

        local init_err=""
        if [ ! -f "${pg_data}/PG_VERSION" ]; then
            command rm -rf "$pg_data"
            mkdir -p "$pg_data"
            chown postgres:postgres "$pg_data"
            chmod 700 "$pg_data"

            if [ -x /usr/sbin/postgresql-initdb ]; then
                init_err="$(/usr/sbin/postgresql-initdb 2>&1 || true)"
            fi
            if [ ! -f "${pg_data}/PG_VERSION" ] && [ -x /etc/init.d/postgresql ]; then
                init_err="$(/etc/init.d/postgresql initdb 2>&1 || true)"
            fi
            if [ ! -f "${pg_data}/PG_VERSION" ]; then
                command rm -rf "${pg_data:?}"/*
                if command -v runuser >/dev/null 2>&1; then
                    init_err="$(runuser -u postgres -- "$initdb_bin" -D "$pg_data" --encoding=UTF8 --locale=C 2>&1 || true)"
                else
                    init_err="$(su -s /bin/sh postgres -c "'$initdb_bin' -D '$pg_data' --encoding=UTF8 --locale=C" 2>&1 || true)"
                fi
            fi
        fi

        if [ ! -f "${pg_data}/PG_VERSION" ]; then
            init_err="$(tr '\n' ' ' <<< "${init_err:-unknown}" | head -c 160)"
            TASK_ERR="PostgreSQL cluster initialization failed in ${pg_data} (${init_err})"
            return 1
        fi

        if [ -f "${pg_data}/pg_hba.conf" ]; then
            if ! grep -q '# mod2-pg-hba' "${pg_data}/pg_hba.conf"; then
                local tmp_hba
                tmp_hba="$(mktemp /tmp/mod2_pghba_XXXXXX)"
                cat > "$tmp_hba" <<'EOF'
# mod2-pg-hba
local   all             postgres                                trust
local   all             all                                     md5
host    all             all             127.0.0.1/32            md5
host    all             all             ::1/128                 md5
EOF
                cat "${pg_data}/pg_hba.conf" >> "$tmp_hba"
                command cp -f "$tmp_hba" "${pg_data}/pg_hba.conf"
                command rm -f "$tmp_hba"
                chown postgres:postgres "${pg_data}/pg_hba.conf"
                chmod 600 "${pg_data}/pg_hba.conf"
            fi
        fi

        if [ -f "${pg_data}/postgresql.conf" ]; then
            sed -i -E "s/^[#[:space:]]*listen_addresses[[:space:]]*=.*/listen_addresses = 'localhost'/" "${pg_data}/postgresql.conf" || true
            sed -i -E "s/^[#[:space:]]*port[[:space:]]*=.*/port = 5432/" "${pg_data}/postgresql.conf" || true
            chown postgres:postgres "${pg_data}/postgresql.conf"
        fi

        systemctl enable --now postgresql >/dev/null 2>&1 || true
        systemctl restart postgresql >/dev/null 2>&1 || true

        if ! systemctl is-active --quiet postgresql 2>/dev/null && [ -n "$pgctl_bin" ]; then
            if command -v runuser >/dev/null 2>&1; then
                runuser -u postgres -- "$pgctl_bin" -D "$pg_data" -l /var/lib/pgsql/pgstartup.log start >/dev/null 2>&1 || true
            else
                su -s /bin/sh postgres -c "'$pgctl_bin' -D '$pg_data' -l /var/lib/pgsql/pgstartup.log start" >/dev/null 2>&1 || true
            fi
        fi

        while [ "$waited" -lt 20 ]; do
            if command -v runuser >/dev/null 2>&1; then
                if runuser -u postgres -- "$psql_bin" -tAc "SELECT 1" >/dev/null 2>&1; then
                    return 0
                fi
            else
                if su -s /bin/sh postgres -c "'$psql_bin' -tAc 'SELECT 1'" >/dev/null 2>&1; then
                    return 0
                fi
            fi
            sleep 1
            waited=$((waited + 1))
        done
        TASK_ERR="PostgreSQL daemon did not respond within 20s"
        return 1
    }

    has_pam_so() {
        local mod="$1"
        [ -f "/lib64/security/${mod}" ] || [ -f "/lib/security/${mod}" ] || [ -f "/usr/lib64/security/${mod}" ] || [ -f "/usr/lib/security/${mod}" ]
    }

    apply_safe_nsswitch() {
        local backend="$1"
        [ -f /etc/nsswitch.conf ] || return 0
        local shadow_line="shadow:     files [SUCCESS=return] ${backend}"
        if [ -f /lib64/libnss_tcb.so.2 ] || [ -f /lib/libnss_tcb.so.2 ] || [ -d /etc/tcb ]; then
            shadow_line="shadow:     tcb files [SUCCESS=return] ${backend}"
        fi
        sed -i -E '/^(passwd|group|shadow|initgroups):/d' /etc/nsswitch.conf
        cat >> /etc/nsswitch.conf <<EOF
passwd:     files [SUCCESS=return] ${backend}
${shadow_line}
group:      files [NOTFOUND=continue] ${backend}
initgroups: files
EOF
    }

    ensure_dbus_healthy() {
        mkdir -p /run/dbus
        if [ ! -s /etc/machine-id ]; then
            systemd-machine-id-setup >/dev/null 2>&1 || true
        fi
        if ! systemctl is-active --quiet dbus 2>/dev/null; then
            systemctl reset-failed dbus.service >/dev/null 2>&1 || true
            systemctl start dbus.service >/dev/null 2>&1 || true
        fi
        systemctl is-active --quiet dbus 2>/dev/null
    }

    write_alt_hybrid_pam() {
        local backend_suffix="$1" ad_pam_mod="$2"

        local env_line=""
        has_pam_so "pam_env.so" && env_line=$'auth        required      pam_env.so\n'

        local sess_lines=""
        has_pam_so "pam_limits.so"    && sess_lines+=$'session     required      pam_limits.so\n'
        has_pam_so "pam_mkhomedir.so" && sess_lines+=$'session     required      pam_mkhomedir.so skel=/etc/skel umask=0022\n'
        sess_lines+="session     optional      ${ad_pam_mod}"$'\n'
        has_pam_so "pam_systemd.so"   && sess_lines+=$'session     optional      pam_systemd.so\n'
        sess_lines+=$'session     required      pam_permit.so\n'

        cat > "/etc/pam.d/system-auth-${backend_suffix}" <<EOF
#%PAM-1.0
${env_line}auth        sufficient    pam_tcb.so shadow fork nullok
auth        sufficient    ${ad_pam_mod} try_first_pass
auth        required      pam_deny.so

account     sufficient    pam_tcb.so shadow fork
account     sufficient    ${ad_pam_mod}
account     required      pam_deny.so

password    sufficient    ${ad_pam_mod} try_first_pass
password    sufficient    pam_tcb.so use_authtok shadow fork prefix=\$2y\$ count=8 write_to=tcb
password    required      pam_deny.so

${sess_lines}
EOF

        cat > "/etc/pam.d/system-auth-use_first_pass-${backend_suffix}" <<EOF
#%PAM-1.0
${env_line}auth        sufficient    pam_tcb.so shadow fork nullok try_first_pass
auth        sufficient    ${ad_pam_mod} try_first_pass
auth        required      pam_deny.so

account     sufficient    pam_tcb.so shadow fork
account     sufficient    ${ad_pam_mod}
account     required      pam_deny.so

password    sufficient    ${ad_pam_mod} try_first_pass
password    sufficient    pam_tcb.so use_authtok shadow fork prefix=\$2y\$ count=8 write_to=tcb
password    required      pam_deny.so

${sess_lines}
EOF

        ln -sf "system-auth-${backend_suffix}" /etc/pam.d/system-auth
        ln -sf "system-auth-use_first_pass-${backend_suffix}" /etc/pam.d/system-auth-use_first_pass
        command -v control >/dev/null 2>&1 && control pam_mkhomedir enabled || true
    }

    switch_pam_to_winbind() {
        if ! has_pam_so "pam_winbind.so"; then
            apt-get install -y /lib64/security/pam_winbind.so || \
            apt-get install -y samba-winbind-clients samba-winbind task-auth-ad-winbind || true
        fi
        has_pam_so "pam_winbind.so" || return 1

        mkdir -p /etc/security
        cat > /etc/security/pam_winbind.conf <<'WBCONF'
[global]
debug = no
cached_login = yes
krb5_auth = no
mkhomedir = yes
WBCONF

        [ -f /etc/pam.d/system-auth-winbind ] && [ ! -f /etc/pam.d/system-auth-winbind.orig ] && \
            command cp -f /etc/pam.d/system-auth-winbind /etc/pam.d/system-auth-winbind.orig
        [ -f /etc/pam.d/system-auth-use_first_pass-winbind ] && [ ! -f /etc/pam.d/system-auth-use_first_pass-winbind.orig ] && \
            command cp -f /etc/pam.d/system-auth-use_first_pass-winbind /etc/pam.d/system-auth-use_first_pass-winbind.orig

        write_alt_hybrid_pam "winbind" "pam_winbind.so"

        local p_link p_tgt p_new
        for p_link in /etc/pam.d/system-auth*; do
            [ -L "$p_link" ] || continue
            p_tgt="$(readlink "$p_link" 2>/dev/null || true)"
            if [[ "$p_tgt" == *-sss* ]]; then
                p_new="${p_tgt//-sss/-winbind}"
                [ -f "/etc/pam.d/${p_new}" ] && ln -sf "$p_new" "$p_link"
            fi
        done
        return 0
    }

    wait_for_ad_dc() {
        local dc_ip="$1" max_wait="${2:-300}" elapsed=0
        while [ "$elapsed" -lt "$max_wait" ]; do
            if timeout 2 bash -c "exec 3<>/dev/tcp/${dc_ip}/389" 2>/dev/null && \
               timeout 2 bash -c "exec 3<>/dev/tcp/${dc_ip}/88" 2>/dev/null && \
               timeout 2 bash -c "exec 3<>/dev/tcp/${dc_ip}/445" 2>/dev/null; then
                exec 3<&- 3>&- 2>/dev/null || true
                sleep 5
                return 0
            fi
            sleep 3
            elapsed=$((elapsed + 3))
        done
        return 1
    }

    ensure_ad_daemon_ready() {
        local sample_user="${1:-hquser1}"
        if systemctl is-active --quiet sssd 2>/dev/null \
            && id "$sample_user" >/dev/null 2>&1 \
            && [ "$(su - "$sample_user" -c 'whoami' 2>/dev/null || true)" = "$sample_user" ]; then
            apply_safe_nsswitch "sss"
            has_pam_so "pam_sss.so" && write_alt_hybrid_pam "sss" "pam_sss.so"
            return 0
        fi
        if systemctl is-active --quiet winbind 2>/dev/null \
            && id "$sample_user" >/dev/null 2>&1 \
            && [ "$(su - "$sample_user" -c 'whoami' 2>/dev/null || true)" = "$sample_user" ]; then
            apply_safe_nsswitch "winbind"
            switch_pam_to_winbind || true
            return 0
        fi

        if [ ! -s /etc/krb5.keytab ] && net ads testjoin >/dev/null 2>&1; then
            net ads keytab create -U "${CLI_ADMIN_USER}%${CLI_ADMIN_PASS}" || true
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
        kdc = br-srv.${DOMAIN}
        admin_server = br-srv.${DOMAIN}
    }

[domain_realm]
    .${DOMAIN} = ${AD_REALM}
    ${DOMAIN} = ${AD_REALM}
EOF
        fi

        apt-get install -y sssd sssd-ad sssd-krb5 sssd-tools || true
        command rm -f /etc/systemd/system/sssd.service.d/ldb.conf || true
        local ldb_mod="" ldb_dir=""
        ldb_mod="$(find /usr/lib64/ldb /usr/lib/ldb /usr/lib64/sssd /usr/lib/sssd -maxdepth 4 -name 'memberof.so' 2>/dev/null | head -n 1 || true)"
        if [ -n "$ldb_mod" ]; then
            ldb_dir="$(dirname "$ldb_mod")"
            mkdir -p /etc/systemd/system/sssd.service.d
            printf '[Service]\nEnvironment=LDB_MODULES_PATH=%s\n' "$ldb_dir" > /etc/systemd/system/sssd.service.d/ldb.conf
        fi
        systemctl daemon-reload || true

        systemctl disable --now winbind || true
        local sock
        for sock in sssd-nss.socket sssd-pam.socket sssd-pam-priv.socket sssd-pac.socket sssd-autofs.socket sssd-sudo.socket sssd-ssh.socket sssd-ifp.socket; do
            systemctl stop "$sock" || true
            systemctl disable "$sock" || true
        done
        systemctl stop sssd || true

        mkdir -p /etc/sssd /etc/sssd/conf.d /var/lib/sss/db /var/lib/sss/pipes /var/log/sssd
        command rm -f /etc/sssd/conf.d/* || true
        command rm -rf /var/lib/sss/db/* || true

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
ad_server = br-srv.${DOMAIN}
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
        chown root:root /etc/sssd/sssd.conf || true
        id _sssd >/dev/null 2>&1 && chown -R _sssd:_sssd /var/lib/sss /var/log/sssd || true

        apply_safe_nsswitch "sss"
        if has_pam_so "pam_sss.so"; then
            write_alt_hybrid_pam "sss" "pam_sss.so"
        else
            [ -f /etc/pam.d/system-auth-sss ] && ln -sf system-auth-sss /etc/pam.d/system-auth
            [ -f /etc/pam.d/system-auth-use_first_pass-sss ] && ln -sf system-auth-use_first_pass-sss /etc/pam.d/system-auth-use_first_pass
        fi

        systemctl enable --now sssd || true
        systemctl restart sssd || true

        local w=0
        while [ "$w" -lt 6 ]; do
            if systemctl is-active --quiet sssd 2>/dev/null \
                && id "$sample_user" >/dev/null 2>&1 \
                && [ "$(su - "$sample_user" -c 'whoami' 2>/dev/null || true)" = "$sample_user" ]; then
                return 0
            fi
            sleep 1
            w=$((w + 1))
        done

        systemctl disable --now sssd || true
        apt-get install -y samba-winbind samba-winbind-clients || true

        mkdir -p /etc/samba
        cat > /etc/samba/smb.conf <<EOF
[global]
   workgroup = ${AD_WORKGROUP}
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
   idmap config ${AD_WORKGROUP} : backend = rid
   idmap config ${AD_WORKGROUP} : range = 10000-999999
EOF

        apply_safe_nsswitch "winbind"
        switch_pam_to_winbind || { TASK_ERR="pam_winbind.so missing after SSSD failure"; return 1; }

        systemctl enable --now winbind || true
        systemctl restart winbind || true

        w=0
        while [ "$w" -lt 10 ]; do
            if systemctl is-active --quiet winbind 2>/dev/null \
                && id "$sample_user" >/dev/null 2>&1 \
                && [ "$(su - "$sample_user" -c 'whoami' 2>/dev/null || true)" = "$sample_user" ]; then
                return 0
            fi
            sleep 1
            w=$((w + 1))
        done
        TASK_ERR="AD user lookup/login ($sample_user) failed via SSSD and Winbind"
        return 1
    }

    disable_krb5_popup() {
        local f
        for f in /etc/xdg/autostart/*krb5*.desktop /usr/share/autostart/*krb5*.desktop /home/*/.config/autostart/*krb5*.desktop; do
            [ -f "$f" ] && { grep -q '^Hidden=true' "$f" || echo "Hidden=true" >> "$f"; }
        done
        killall krb5-ticket-watcher krb5-auth-dialog || true
        if rpm -q krb5-ticket-watcher >/dev/null 2>&1; then
            apt-get remove -y krb5-ticket-watcher || true
        fi
    }

    # --- Role Execution Steps with Explicit Error Checks ---
    task_boot_prep() {
        fix_boot_hang
    }

    # ISP tasks
    task_isp_chrony() {
        ensure_local_ssh_ready "$ISP_SSH_USER" "$ISP_SSH_PORT" "$ISP_SSH_PASS" "y" || return 1
        systemctl stop systemd-timesyncd ntpd ntp || true
        systemctl disable systemd-timesyncd ntpd ntp || true
        local conf="/etc/chrony.conf"
        [ -f /etc/chrony/chrony.conf ] && conf="/etc/chrony/chrony.conf"

        local -a allow_nets=()
        local lc ln
        for lc in "${ISP_LOCAL_CIDRS[@]+"${ISP_LOCAL_CIDRS[@]}"}"; do
            ln="$(calc_net "$lc")"
            [ -n "$ln" ] && allow_nets+=("$ln")
        done
        allow_nets+=("$ISP_NET" "$HQ_RTR_WAN_NET" "$BR_RTR_WAN_NET" "$HQ_SRV_NET" "$BR_SRV_NET" "$HQ_CLI_NET")
        [ "$HAS_BR_FW" = "y" ] && allow_nets+=("$BR_FW_NET")

        {
            if [ -n "$ISP_NTP_UPSTREAM" ] && [ "${ISP_NTP_UPSTREAM,,}" != "none" ]; then
                echo "pool ${ISP_NTP_UPSTREAM} iburst"
            else
                echo "#pool pool.ntp.org iburst"
            fi
            echo "driftfile /var/lib/chrony/drift"
            echo "makestep 1.0 3"
            echo "rtcsync"
            echo "allow 0/0"
            printf '%s\n' "${allow_nets[@]}" | awk '!seen[$0]++ {print "allow " $0}'
            echo "local stratum ${ISP_STRATUM}"
        } > "$conf"

        systemctl enable --now chronyd || systemctl enable --now chrony || true
        systemctl restart chronyd || systemctl restart chrony || true
        sleep 2
        if ! systemctl is-active --quiet chronyd 2>/dev/null && ! systemctl is-active --quiet chrony 2>/dev/null; then
            TASK_ERR="chronyd server failed to start"
            return 1
        fi
        if ! chronyc -n tracking 2>/dev/null | grep -qiE 'Leap status[[:space:]]*:[[:space:]]*Normal'; then
            TASK_ERR="chronyd on ISP did not reach Normal state"
            return 1
        fi
        return 0
    }

    task_isp_nginx_proxy() {
        apt-get install -y nginx apache2-htpasswd || true
        if command -v htpasswd >/dev/null 2>&1; then
            htpasswd -bc /etc/nginx/.htpasswd "$ISP_WEB_LOGIN" "$ISP_WEB_PASS" || { TASK_ERR="htpasswd failed"; return 1; }
        else
            python3 -c 'import crypt, sys; print(sys.argv[1] + ":" + crypt.crypt(sys.argv[2], crypt.mksalt(crypt.METHOD_SHA512)))' "$ISP_WEB_LOGIN" "$ISP_WEB_PASS" > /etc/nginx/.htpasswd || { TASK_ERR="htpasswd generation failed"; return 1; }
        fi
        chown root:_nginx /etc/nginx/.htpasswd 2>/dev/null || chown root:nginx /etc/nginx/.htpasswd 2>/dev/null || true
        chmod 640 /etc/nginx/.htpasswd

        mkdir -p /etc/nginx/sites-available.d /etc/nginx/sites-enabled.d
        cat > /etc/nginx/sites-available.d/proxy.conf <<EOF
server {
    listen ${ISP_WEB_LISTEN_PORT};
    server_name web.${DOMAIN};
    auth_basic "Restricted Access";
    auth_basic_user_file /etc/nginx/.htpasswd;

    location / {
        proxy_pass http://${HQ_RTR_WAN_IP}:${ISP_WEB_UPSTREAM_PORT};
        proxy_http_version 1.1;
        proxy_set_header Host \$http_host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_set_header X-Forwarded-Host \$http_host;
        proxy_set_header X-Forwarded-Port \$server_port;
        proxy_redirect ~^http://([^/:]+)(/.*)\$ http://\$1:${ISP_WEB_LISTEN_PORT}\$2;
    }
}

server {
    listen ${ISP_DOCKER_LISTEN_PORT};
    server_name docker.${DOMAIN};

    location / {
        proxy_pass http://${BR_RTR_WAN_IP}:${ISP_DOCKER_UPSTREAM_PORT};
        proxy_http_version 1.1;
        proxy_set_header Host \$http_host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_set_header X-Forwarded-Host \$http_host;
        proxy_set_header X-Forwarded-Port \$server_port;
        proxy_redirect ~^http://([^/:]+)(/.*)\$ http://\$1:${ISP_DOCKER_LISTEN_PORT}\$2;
    }
}
EOF
        ln -sf /etc/nginx/sites-available.d/proxy.conf /etc/nginx/sites-enabled.d/proxy.conf
        if [ -f /etc/nginx/nginx.conf ] && ! grep -q 'sites-enabled\.d' /etc/nginx/nginx.conf; then
            sed -i '/http[[:space:]]*{/a \    include /etc/nginx/sites-enabled.d/*.conf;' /etc/nginx/nginx.conf
        fi
        if ! nginx -t; then
            TASK_ERR="nginx -t syntax check failed"
            return 1
        fi
        systemctl enable --now nginx || true
        systemctl restart nginx || true
        if ! systemctl is-active --quiet nginx 2>/dev/null; then
            TASK_ERR="nginx service failed to start"
            return 1
        fi
        return 0
    }

    # HQ-RTR tasks
    task_hq_rtr_prep() {
        ensure_local_ssh_ready "$HQ_RTR_SSH_USER" "$HQ_RTR_MGMT_SSH_PORT" "$HQ_RTR_SSH_PASS" "y" || return 1
        apply_etcnet_dns "$HQ_SRV_IP" "77.88.8.7" "$HQ_RTR_WAN_IF"
        setup_chrony_client "$ISP_IP" || return 1
        return 0
    }

    task_hq_rtr_dnat() {
        if ! ip link show "$HQ_RTR_WAN_IF" >/dev/null 2>&1; then
            TASK_ERR="WAN interface $HQ_RTR_WAN_IF not found"
            return 1
        fi
        if ! ip link show "$HQ_RTR_CLI_IF" >/dev/null 2>&1; then
            TASK_ERR="HQ-CLI interface $HQ_RTR_CLI_IF not found"
            return 1
        fi

        local f
        for f in /etc/net/sysctl.conf /etc/sysctl.conf; do
            if [ -f "$f" ] && grep -q '^[[:space:]]*net\.ipv4\.ip_forward' "$f"; then
                sed -i -E 's/^[[:space:]]*net\.ipv4\.ip_forward.*/net.ipv4.ip_forward = 1/' "$f"
            elif [ -f "$f" ]; then
                echo 'net.ipv4.ip_forward = 1' >> "$f"
            fi
        done
        sysctl -w net.ipv4.ip_forward=1 || { TASK_ERR="failed to enable net.ipv4.ip_forward"; return 1; }

        iptables -t nat -D PREROUTING -d "$HQ_RTR_WAN_IP" -p tcp --dport "$HQ_RTR_WEB_EXT" -j DNAT --to-destination "${HQ_SRV_IP}:${HQ_RTR_WEB_INT}" 2>/dev/null || true
        iptables -t nat -I PREROUTING 1 -d "$HQ_RTR_WAN_IP" -p tcp --dport "$HQ_RTR_WEB_EXT" -j DNAT --to-destination "${HQ_SRV_IP}:${HQ_RTR_WEB_INT}" || { TASK_ERR="iptables DNAT web rule failed"; return 1; }

        iptables -t nat -D PREROUTING -d "$HQ_RTR_WAN_IP" -p tcp --dport "$HQ_RTR_SSH_EXT" -j DNAT --to-destination "${HQ_SRV_IP}:${HQ_RTR_SSH_INT}" 2>/dev/null || true
        iptables -t nat -I PREROUTING 1 -d "$HQ_RTR_WAN_IP" -p tcp --dport "$HQ_RTR_SSH_EXT" -j DNAT --to-destination "${HQ_SRV_IP}:${HQ_RTR_SSH_INT}" || { TASK_ERR="iptables DNAT ssh rule failed"; return 1; }

        iptables -t nat -C POSTROUTING -s "$HQ_CLI_NET" -d "$HQ_SRV_IP" -j MASQUERADE 2>/dev/null || \
            iptables -t nat -A POSTROUTING -s "$HQ_CLI_NET" -d "$HQ_SRV_IP" -j MASQUERADE

        iptables -t nat -C POSTROUTING -o "$HQ_RTR_WAN_IF" -j MASQUERADE 2>/dev/null || \
            iptables -t nat -A POSTROUTING -o "$HQ_RTR_WAN_IF" -j MASQUERADE

        iptables -C FORWARD -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT 2>/dev/null || \
            iptables -I FORWARD 1 -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
        iptables -C FORWARD -i "$HQ_RTR_CLI_IF" -s "$HQ_CLI_NET" -o "$HQ_RTR_WAN_IF" -j ACCEPT 2>/dev/null || \
            iptables -I FORWARD 2 -i "$HQ_RTR_CLI_IF" -s "$HQ_CLI_NET" -o "$HQ_RTR_WAN_IF" -j ACCEPT
        iptables -C FORWARD -i "$HQ_RTR_CLI_IF" -s "$HQ_CLI_NET" -d "$HQ_SRV_NET" -j ACCEPT 2>/dev/null || \
            iptables -I FORWARD 3 -i "$HQ_RTR_CLI_IF" -s "$HQ_CLI_NET" -d "$HQ_SRV_NET" -j ACCEPT
        iptables -C FORWARD -d "$HQ_SRV_IP" -p tcp --dport "$HQ_RTR_WEB_INT" -j ACCEPT 2>/dev/null || \
            iptables -I FORWARD 4 -d "$HQ_SRV_IP" -p tcp --dport "$HQ_RTR_WEB_INT" -j ACCEPT
        iptables -C FORWARD -d "$HQ_SRV_IP" -p tcp --dport "$HQ_RTR_SSH_INT" -j ACCEPT 2>/dev/null || \
            iptables -I FORWARD 5 -d "$HQ_SRV_IP" -p tcp --dport "$HQ_RTR_SSH_INT" -j ACCEPT
        iptables -P FORWARD ACCEPT

        mkdir -p /etc/sysconfig /etc/iptables
        iptables-save > /etc/sysconfig/iptables
        iptables-save > /etc/iptables/iptables.rules
        systemctl enable --now iptables || true
        return 0
    }

    # BR-RTR tasks
    task_br_rtr_prep() {
        ensure_local_ssh_ready "$BR_RTR_SSH_USER" "$BR_RTR_MGMT_SSH_PORT" "$BR_RTR_SSH_PASS" "y" || return 1
        apply_etcnet_dns "$HQ_SRV_IP" "77.88.8.7" "$BR_RTR_WAN_IF"
        setup_chrony_client "$ISP_IP" || return 1
        return 0
    }

    task_br_rtr_dnat() {
        if ! ip link show "$BR_RTR_WAN_IF" >/dev/null 2>&1; then
            TASK_ERR="WAN interface $BR_RTR_WAN_IF not found"
            return 1
        fi

        local f
        for f in /etc/net/sysctl.conf /etc/sysctl.conf; do
            if [ -f "$f" ] && grep -q '^[[:space:]]*net\.ipv4\.ip_forward' "$f"; then
                sed -i -E 's/^[[:space:]]*net\.ipv4\.ip_forward.*/net.ipv4.ip_forward = 1/' "$f"
            elif [ -f "$f" ]; then
                echo 'net.ipv4.ip_forward = 1' >> "$f"
            fi
        done
        sysctl -w net.ipv4.ip_forward=1 || { TASK_ERR="failed to enable net.ipv4.ip_forward"; return 1; }

        iptables -t nat -D PREROUTING -d "$BR_RTR_WAN_IP" -p tcp --dport "$BR_RTR_DOC_EXT" -j DNAT --to-destination "${BR_SRV_IP}:${BR_RTR_DOC_INT}" 2>/dev/null || true
        iptables -t nat -I PREROUTING 1 -d "$BR_RTR_WAN_IP" -p tcp --dport "$BR_RTR_DOC_EXT" -j DNAT --to-destination "${BR_SRV_IP}:${BR_RTR_DOC_INT}" || { TASK_ERR="iptables DNAT docker rule failed"; return 1; }

        iptables -t nat -D PREROUTING -d "$BR_RTR_WAN_IP" -p tcp --dport "$BR_RTR_SSH_EXT" -j DNAT --to-destination "${BR_SRV_IP}:${BR_RTR_SSH_INT}" 2>/dev/null || true
        iptables -t nat -I PREROUTING 1 -d "$BR_RTR_WAN_IP" -p tcp --dport "$BR_RTR_SSH_EXT" -j DNAT --to-destination "${BR_SRV_IP}:${BR_RTR_SSH_INT}" || { TASK_ERR="iptables DNAT ssh rule failed"; return 1; }

        iptables -t nat -C POSTROUTING -o "$BR_RTR_WAN_IF" -j MASQUERADE 2>/dev/null || \
            iptables -t nat -A POSTROUTING -o "$BR_RTR_WAN_IF" -j MASQUERADE
        iptables -P FORWARD ACCEPT

        mkdir -p /etc/sysconfig /etc/iptables
        iptables-save > /etc/sysconfig/iptables
        iptables-save > /etc/iptables/iptables.rules
        systemctl enable --now iptables || true
        return 0
    }

    # HQ-SRV tasks
    task_hq_srv_dns_chrony() {
        ensure_local_ssh_ready "$HQ_SRV_SSH_USER" "$HQ_SRV_SSH_PORT" "$HQ_SRV_SSH_PASS" "y" || return 1
        apply_etcnet_dns "127.0.0.1" "77.88.8.7" ""

        local -a zfiles=()
        local zf
        for zf in "/etc/bind/zone/${DOMAIN}" "/var/lib/bind/etc/bind/zone/${DOMAIN}"; do
            [ -f "$zf" ] && zfiles+=("$zf")
        done
        if [ "${#zfiles[@]}" -eq 0 ] && [ -d /etc/bind/zone ]; then
            local azf
            azf="$(find /etc/bind/zone -maxdepth 1 -type f -name "*${DOMAIN}*" 2>/dev/null | head -n 1 || true)"
            [ -n "$azf" ] && zfiles+=("$azf")
        fi

        if [ "${#zfiles[@]}" -gt 0 ]; then
            local -a entries=(
                "_ldap._tcp.dc._msdcs.${DOMAIN}.|IN SRV 0 100 389 br-srv.${DOMAIN}."
                "_ldap._tcp.${DOMAIN}.|IN SRV 0 100 389 br-srv.${DOMAIN}."
                "_kerberos._tcp.${DOMAIN}.|IN SRV 0 100 88 br-srv.${DOMAIN}."
                "_kerberos._udp.${DOMAIN}.|IN SRV 0 100 88 br-srv.${DOMAIN}."
                "_kerberos.${DOMAIN}.|IN TXT \"${AD_REALM}\""
            )
            local e rk rv
            for zf in "${zfiles[@]}"; do
                for e in "${entries[@]}"; do
                    IFS='|' read -r rk rv <<< "$e"
                    grep -qF "$rk" "$zf" || printf '%-34s %s\n' "$rk" "$rv" >> "$zf"
                done
            done
            systemctl restart bind || systemctl restart named || true
        fi

        setup_chrony_client "$ISP_IP" || return 1
        return 0
    }

    task_hq_srv_raid() {
        local -a raw_arr=() valid_disks=()
        local d_item
        IFS=',' read -ra raw_arr <<< "$HQ_RAID_DISKS"
        for d_item in "${raw_arr[@]+"${raw_arr[@]}"}"; do
            d_item="${d_item//[[:space:]]/}"
            [ -z "$d_item" ] && continue
            [[ "$d_item" != /dev/* ]] && d_item="/dev/${d_item}"
            [ -b "$d_item" ] && valid_disks+=("$d_item")
        done

        local dev_cnt="${#valid_disks[@]}"
        if [ "$dev_cnt" -lt 2 ]; then
            TASK_ERR="need at least 2 valid block devices (got: $HQ_RAID_DISKS)"
            return 1
        fi

        modprobe md_mod raid0 raid1 raid456 raid10 || true
        umount -f "$HQ_RAID_FOLDER" || true
        mdadm --stop /dev/md0 || true
        mdadm --zero-superblock --force "${valid_disks[@]}" || true
        wipefs --all --force "${valid_disks[@]}" || true

        if ! printf 'y\n' | mdadm --create /dev/md0 --level="$HQ_RAID_LEVEL" --raid-devices="$dev_cnt" "${valid_disks[@]}" --force; then
            TASK_ERR="mdadm --create /dev/md0 failed"
            return 1
        fi

        mkdir -p /etc/mdadm
        {
            echo "DEVICE partitions"
            mdadm --detail --scan | awk '/^ARRAY/'
        } > /etc/mdadm.conf
        command cp -f /etc/mdadm.conf /etc/mdadm/mdadm.conf

        if ! mkfs.ext4 -F /dev/md0; then
            TASK_ERR="mkfs.ext4 /dev/md0 failed"
            return 1
        fi
        udevadm settle 2>/dev/null || sleep 2

        local raid_uuid
        raid_uuid="$(blkid -s UUID -o value /dev/md0 2>/dev/null || true)"
        mkdir -p "$HQ_RAID_FOLDER"
        sed -i "\|[[:space:]]${HQ_RAID_FOLDER}[[:space:]]|d" /etc/fstab
        sed -i '\|^/dev/md0[[:space:]]|d' /etc/fstab

        if [ -n "$raid_uuid" ]; then
            echo "UUID=${raid_uuid} ${HQ_RAID_FOLDER} ext4 defaults 0 0" >> /etc/fstab
        else
            echo "/dev/md0 ${HQ_RAID_FOLDER} ext4 defaults 0 0" >> /etc/fstab
        fi
        if ! mount -a || ! mountpoint -q "$HQ_RAID_FOLDER"; then
            TASK_ERR="failed to mount $HQ_RAID_FOLDER"
            return 1
        fi
        chmod 755 "$HQ_RAID_FOLDER"
        return 0
    }

    task_hq_srv_nfs() {
        local clean_sub="${HQ_NFS_FOLDER#/}"
        local full_nfs="${HQ_RAID_FOLDER%/}/${clean_sub}"

        chmod 755 "$HQ_RAID_FOLDER" || true
        mkdir -p "$full_nfs"
        chmod 1777 "$full_nfs"

        touch /etc/exports
        sed -i "\|^${full_nfs}[[:space:]]|d" /etc/exports
        if [ "$HQ_CLI_NET" != "$HQ_SRV_NET" ]; then
            echo "${full_nfs} ${HQ_CLI_NET}(rw,sync,no_subtree_check,no_root_squash,insecure) ${HQ_SRV_NET}(rw,sync,no_subtree_check,no_root_squash,insecure)" >> /etc/exports
        else
            echo "${full_nfs} ${HQ_CLI_NET}(rw,sync,no_subtree_check,no_root_squash,insecure)" >> /etc/exports
        fi

        control rpcbind server || true
        systemctl enable --now rpcbind nfs-server || true
        if ! exportfs -ra; then
            TASK_ERR="exportfs -ra failed"
            return 1
        fi
        systemctl restart nfs-server || true
        if ! systemctl is-active --quiet nfs-server 2>/dev/null; then
            TASK_ERR="nfs-server failed to start"
            return 1
        fi
        if ! exportfs -v | grep -qF "$full_nfs"; then
            TASK_ERR="$full_nfs missing from active exportfs table"
            return 1
        fi
        return 0
    }

    task_hq_srv_web() {
        mount_iso_source "$HQ_ISO_PATH" || return 1
        ISO_FOUND_INDEX="$(find "$ISO_MOUNT" -maxdepth 6 -type f \( -iname 'index.php' -o -iname 'index.ph*' \) 2>/dev/null | head -n 1 || true)"
        ISO_FOUND_DUMP="$(find "$ISO_MOUNT" -maxdepth 6 -type f \( -iname '*.sql' -o -iname '*.sq*' \) 2>/dev/null | head -n 1 || true)"
        ISO_FOUND_LOGO="$(find "$ISO_MOUNT" -maxdepth 6 -type f \( -iname 'logo.png' -o -iname 'logo.pn*' \) 2>/dev/null | head -n 1 || true)"
        if [ -z "$ISO_FOUND_INDEX" ]; then
            TASK_ERR="index.php not found in $HQ_ISO_PATH"
            return 1
        fi

        local ps
        case "$HQ_DBMS" in
            postgresql)
                for ps in "apache2-mod_php8.3 php8.3-pgsql php8.3-pdo_pgsql" "apache2-mod_php8.2 php8.2-pgsql php8.2-pdo_pgsql" "apache2-mod_php8.1 php8.1-pgsql php8.1-pdo_pgsql" "apache2-mod_php8 php8-pgsql"; do
                    apt-get install -y $ps >/dev/null 2>&1 && break
                done
                ;;
            sqlite)
                for ps in "apache2-mod_php8.3 php8.3-pdo_sqlite php8.3-sqlite3" "apache2-mod_php8.2 php8.2-pdo_sqlite php8.2-sqlite3" "apache2-mod_php8.1 php8.1-pdo_sqlite php8.1-sqlite3" "apache2-mod_php8 php8-pdo_sqlite"; do
                    apt-get install -y $ps >/dev/null 2>&1 && break
                done
                ;;
            *)
                for ps in "apache2-mod_php8.3 php8.3-mysqlnd-mysqli" "apache2-mod_php8.2 php8.2-mysqlnd-mysqli" "apache2-mod_php8.1 php8.1-mysqlnd-mysqli" "apache2-mod_php8 php8-mysqlnd-mysqli"; do
                    apt-get install -y $ps >/dev/null 2>&1 && break
                done
                ;;
        esac

        local web_src web_root="/var/www/html" wf
        web_src="$(dirname "$ISO_FOUND_INDEX")"
        mkdir -p "$web_root"
        command rm -f "${web_root}/index.html" "${web_root}/mod2_db_shim.php"
        while read -r wf; do
            [ -f "$wf" ] && command cp -f "$wf" "${web_root}/"
        done < <(find "$web_src" -maxdepth 1 -type f ! -iname '*.sq*')
        command cp -f "$ISO_FOUND_INDEX" "${web_root}/index.php"
        [ -n "$ISO_FOUND_LOGO" ] && command cp -f "$ISO_FOUND_LOGO" "${web_root}/logo.png"
        chmod 644 "${web_root}/"* || true

        local php_db_host="localhost"
        local php_db_name="$HQ_DB_NAME"
        local php_db_port="$HQ_DB_PORT"

        case "$HQ_DBMS" in
            mariadb|mysql)
                if [ -z "$ISO_FOUND_DUMP" ]; then
                    TASK_ERR=".sql dump not found in $HQ_ISO_PATH"
                    return 1
                fi
                ensure_mariadb_running || return 1

                local sp="${HQ_DB_PASS//\'/\'\'}"
                if ! mariadb "${MDB_CONN_ARGS[@]}" <<SQL
CREATE DATABASE IF NOT EXISTS \`${HQ_DB_NAME}\`;
CREATE USER IF NOT EXISTS '${HQ_DB_USER}'@'localhost' IDENTIFIED BY '${sp}';
ALTER USER '${HQ_DB_USER}'@'localhost' IDENTIFIED BY '${sp}';
GRANT ALL PRIVILEGES ON \`${HQ_DB_NAME}\`.* TO '${HQ_DB_USER}'@'localhost';
CREATE USER IF NOT EXISTS '${HQ_DB_USER}'@'127.0.0.1' IDENTIFIED BY '${sp}';
ALTER USER '${HQ_DB_USER}'@'127.0.0.1' IDENTIFIED BY '${sp}';
GRANT ALL PRIVILEGES ON \`${HQ_DB_NAME}\`.* TO '${HQ_DB_USER}'@'127.0.0.1';
FLUSH PRIVILEGES;
SQL
                then
                    TASK_ERR="${HQ_DBMS_LABEL} user/database creation failed"
                    return 1
                fi

                local cdump
                cdump="$(mktemp /tmp/mod2_dump_XXXXXX.sql)"
                sed -E -e '1s/^\xEF\xBB\xBF//' -e 's/\r$//' -e '/^[[:space:]]*CREATE[[:space:]]+DATABASE[[:space:]]+/Id' -e '/^[[:space:]]*USE[[:space:]]+`?[a-zA-Z0-9_-]+`?[[:space:]]*;/Id' "$ISO_FOUND_DUMP" > "$cdump"
                if ! mariadb "${MDB_CONN_ARGS[@]}" "$HQ_DB_NAME" < "$cdump"; then
                    command rm -f "$cdump"
                    TASK_ERR="SQL dump import into $HQ_DB_NAME failed"
                    return 1
                fi
                command rm -f "$cdump"
                php_db_port="3306"
                ;;
            postgresql)
                if [ -z "$ISO_FOUND_DUMP" ]; then
                    TASK_ERR=".sql dump not found in $HQ_ISO_PATH"
                    return 1
                fi
                ensure_postgres_running || return 1

                local psql_cmd="" cand_p
                for cand_p in "$(command -v psql 2>/dev/null || true)" /usr/bin/psql /usr/lib64/pgsql/bin/psql /usr/lib/pgsql/bin/psql /usr/pgsql-*/bin/psql; do
                    if [ -n "$cand_p" ] && [ -x "$cand_p" ]; then
                        psql_cmd="$cand_p"
                        break
                    fi
                done
                [ -n "$psql_cmd" ] || psql_cmd="psql"

                local pg_sp="${HQ_DB_PASS//\'/\'\'}"
                local pg_role_sql
                pg_role_sql="$(mktemp /tmp/mod2_pgrole_XXXXXX.sql)"
                cat > "$pg_role_sql" <<SQL
DO \$\$
BEGIN
   IF NOT EXISTS (SELECT FROM pg_catalog.pg_roles WHERE rolname = '${HQ_DB_USER}') THEN
      CREATE ROLE "${HQ_DB_USER}" LOGIN SUPERUSER PASSWORD '${pg_sp}';
   ELSE
      ALTER ROLE "${HQ_DB_USER}" WITH LOGIN SUPERUSER PASSWORD '${pg_sp}';
   END IF;
END
\$\$;
SQL
                chmod 644 "$pg_role_sql"
                if ! runuser -u postgres -- "$psql_cmd" -v ON_ERROR_STOP=1 -f "$pg_role_sql" >/dev/null 2>&1; then
                    command rm -f "$pg_role_sql"
                    TASK_ERR="PostgreSQL role ${HQ_DB_USER} creation failed"
                    return 1
                fi
                command rm -f "$pg_role_sql"

                if ! runuser -u postgres -- "$psql_cmd" -tAc "SELECT 1 FROM pg_database WHERE datname='${HQ_DB_NAME}'" 2>/dev/null | grep -q 1; then
                    if ! runuser -u postgres -- "$psql_cmd" -v ON_ERROR_STOP=1 -c "CREATE DATABASE \"${HQ_DB_NAME}\" OWNER \"${HQ_DB_USER}\";" >/dev/null 2>&1; then
                        TASK_ERR="PostgreSQL database ${HQ_DB_NAME} creation failed"
                        return 1
                    fi
                fi

                local pg_dump_tmp
                pg_dump_tmp="$(mktemp /tmp/mod2_pgdump_XXXXXX.sql)"
                python3 - "$ISO_FOUND_DUMP" "$pg_dump_tmp" <<'PYPGSQL'
import re, sys

src_path, dst_path = sys.argv[1], sys.argv[2]
raw = open(src_path, 'rb').read().decode('utf-8-sig', errors='replace').replace('\r\n', '\n').replace('\r', '\n')

# Remove MySQL conditional comments and database/lock statements
raw = re.sub(r'/\*M?!\d+[\s\S]*?\*/\s*;?', '', raw)
lines = []
for line in raw.split('\n'):
    st = line.strip()
    if re.match(r'^(CREATE\s+DATABASE|USE\s+|LOCK\s+TABLES|UNLOCK\s+TABLES|\\connect\b)', st, re.I):
        continue
    lines.append(line)
sql = '\n'.join(lines)

# Convert backticks to double quotes
sql = sql.replace('`', '"')

# Convert CREATE TABLE blocks cleanly for PostgreSQL
def fix_create_table(m):
    head, body, tail = m.group(1), m.group(2), m.group(3)
    has_auto_pk = False
    out_parts = []
    # Split top-level comma items inside CREATE TABLE
    parts = []
    cur = []
    depth = 0
    in_str = False
    prev = ''
    for ch in body:
        if ch == "'" and prev != '\\':
            in_str = not in_str
        if not in_str:
            if ch == '(':
                depth += 1
            elif ch == ')':
                depth -= 1
            elif ch == ',' and depth == 0:
                parts.append(''.join(cur))
                cur = []
                prev = ch
                continue
        cur.append(ch)
        prev = ch
    if cur:
        parts.append(''.join(cur))

    for part in parts:
        p = part.strip()
        if not p:
            continue
        if re.search(r'\bAUTO_INCREMENT\b', p, re.I):
            has_auto_pk = True
            p = re.sub(r'\b(?:big|medium|small|tiny)?int(?:\(\d+\))?(?:\s+UNSIGNED)?(?:\s+NOT\s+NULL)?\s+AUTO_INCREMENT(?:\s+PRIMARY\s+KEY)?', 'INTEGER GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY', p, flags=re.I)
        if has_auto_pk and re.match(r'^PRIMARY\s+KEY\s*\(', p, re.I):
            continue
        if re.match(r'^(?:UNIQUE\s+)?(?:KEY|INDEX)\s+', p, re.I):
            continue
        p = re.sub(r'\btinyint\(1\)', 'smallint', p, flags=re.I)
        p = re.sub(r'\b(?:big|medium|small|tiny)?int\(\d+\)', 'integer', p, flags=re.I)
        p = re.sub(r'\bUNSIGNED\b', '', p, flags=re.I)
        p = re.sub(r'\bZEROFILL\b', '', p, flags=re.I)
        p = re.sub(r'\bCHARACTER\s+SET\s+\S+', '', p, flags=re.I)
        p = re.sub(r'\bCOLLATE\s+\S+', '', p, flags=re.I)
        p = re.sub(r'\bON\s+UPDATE\s+CURRENT_TIMESTAMP(?:\(\d*\))?', '', p, flags=re.I)
        p = re.sub(r"\bCOMMENT\s+'(?:\\'|[^'])*'", '', p, flags=re.I)
        p = re.sub(r'\bdatetime\b', 'timestamp', p, flags=re.I)
        p = re.sub(r'\b(?:long|medium|tiny)text\b', 'text', p, flags=re.I)
        p = re.sub(r'\b(?:long|medium|tiny)?blob\b', 'bytea', p, flags=re.I)
        p = re.sub(r'\bdouble\b', 'double precision', p, flags=re.I)
        out_parts.append('  ' + p.strip())

    return f"{head}\n" + ",\n".join(out_parts) + "\n);"

sql = re.sub(
    r'(CREATE\s+TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?[^\(\n]+\()([\s\S]*?)(\)\s*[^;]*;)',
    fix_create_table,
    sql,
    flags=re.I
)

# Convert MySQL backslash-escaped single quotes inside strings to SQL standard ''
sql = sql.replace("\\'", "''")

open(dst_path, 'w', encoding='utf-8').write(sql)
PYPGSQL
                chmod 644 "$pg_dump_tmp"
                local pg_imp_err=""
                if ! pg_imp_err="$(runuser -u postgres -- "$psql_cmd" -v ON_ERROR_STOP=1 -d "$HQ_DB_NAME" -f "$pg_dump_tmp" 2>&1)"; then
                    command rm -f "$pg_dump_tmp"
                    pg_imp_err="$(tr '\n' ' ' <<< "$pg_imp_err" | head -c 160)"
                    TASK_ERR="PostgreSQL SQL dump import into $HQ_DB_NAME failed (${pg_imp_err})"
                    return 1
                fi
                command rm -f "$pg_dump_tmp"
                php_db_port="5432"
                ;;
            sqlite)
                local sqlite_dir="/var/lib/sqlite"
                local sqlite_file="${sqlite_dir}/${HQ_DB_NAME}.db"
                mkdir -p "$sqlite_dir"
                command rm -f "$sqlite_file"
                if [ -n "$ISO_FOUND_DUMP" ]; then
                    local sq_dump_tmp
                    sq_dump_tmp="$(mktemp /tmp/mod2_sqdump_XXXXXX.sql)"
                    python3 - "$ISO_FOUND_DUMP" "$sq_dump_tmp" <<'PYSQLITE'
import re, sys

src_path, dst_path = sys.argv[1], sys.argv[2]
raw = open(src_path, 'rb').read().decode('utf-8-sig', errors='replace').replace('\r\n', '\n').replace('\r', '\n')

raw = re.sub(r'/\*M?!\d+[\s\S]*?\*/\s*;?', '', raw)
lines = []
for line in raw.split('\n'):
    st = line.strip()
    if re.match(r'^(CREATE\s+DATABASE|USE\s+|LOCK\s+TABLES|UNLOCK\s+TABLES|SET\s+)', st, re.I):
        continue
    lines.append(line)
sql = '\n'.join(lines)

def fix_sqlite_table(m):
    head, body = m.group(1), m.group(2)
    has_auto_pk = False
    out_parts = []
    parts = []
    cur = []
    depth = 0
    in_str = False
    prev = ''
    for ch in body:
        if ch == "'" and prev != '\\':
            in_str = not in_str
        if not in_str:
            if ch == '(':
                depth += 1
            elif ch == ')':
                depth -= 1
            elif ch == ',' and depth == 0:
                parts.append(''.join(cur))
                cur = []
                prev = ch
                continue
        cur.append(ch)
        prev = ch
    if cur:
        parts.append(''.join(cur))

    for part in parts:
        p = part.strip()
        if not p:
            continue
        if re.search(r'\bAUTO_INCREMENT\b', p, re.I):
            has_auto_pk = True
            p = re.sub(r'\b(?:big|medium|small|tiny)?int(?:\(\d+\))?(?:\s+UNSIGNED)?(?:\s+NOT\s+NULL)?\s+AUTO_INCREMENT(?:\s+PRIMARY\s+KEY)?', 'INTEGER PRIMARY KEY AUTOINCREMENT', p, flags=re.I)
        if has_auto_pk and re.match(r'^PRIMARY\s+KEY\s*\(', p, re.I):
            continue
        if re.match(r'^(?:UNIQUE\s+)?(?:KEY|INDEX)\s+', p, re.I):
            continue
        p = re.sub(r'\b(?:big|medium|small|tiny)?int\(\d+\)', 'INTEGER', p, flags=re.I)
        p = re.sub(r'\bUNSIGNED\b', '', p, flags=re.I)
        p = re.sub(r'\bZEROFILL\b', '', p, flags=re.I)
        p = re.sub(r'\bCHARACTER\s+SET\s+\S+', '', p, flags=re.I)
        p = re.sub(r'\bCOLLATE\s+\S+', '', p, flags=re.I)
        p = re.sub(r'\bON\s+UPDATE\s+CURRENT_TIMESTAMP(?:\(\d*\))?', '', p, flags=re.I)
        p = re.sub(r"\bCOMMENT\s+'(?:\\'|[^'])*'", '', p, flags=re.I)
        out_parts.append('  ' + p.strip())

    return f"{head}\n" + ",\n".join(out_parts) + "\n);"

sql = re.sub(
    r'(CREATE\s+TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?[^\(\n]+\()([\s\S]*?)(\)\s*[^;]*;)',
    fix_sqlite_table,
    sql,
    flags=re.I
)

sql = sql.replace("\\'", "''")
open(dst_path, 'w', encoding='utf-8').write(sql)
PYSQLITE
                    local sq_imp_err=""
                    if ! sq_imp_err="$(sqlite3 "$sqlite_file" < "$sq_dump_tmp" 2>&1)"; then
                        command rm -f "$sq_dump_tmp"
                        sq_imp_err="$(tr '\n' ' ' <<< "$sq_imp_err" | head -c 160)"
                        TASK_ERR="SQLite dump import into ${sqlite_file} failed (${sq_imp_err})"
                        return 1
                    fi
                    command rm -f "$sq_dump_tmp"
                else
                    sqlite3 "$sqlite_file" "VACUUM;" || { TASK_ERR="failed to initialize SQLite database ${sqlite_file}"; return 1; }
                fi
                chown -R _apache2:_apache2 "$sqlite_dir" 2>/dev/null || chown -R apache:apache "$sqlite_dir" 2>/dev/null || chmod 777 "$sqlite_dir"
                chmod 666 "$sqlite_file" 2>/dev/null || true
                php_db_name="$sqlite_file"
                ;;
        esac

        python3 - "${web_root}/index.php" "$php_db_host" "$php_db_name" "$HQ_DB_USER" "$HQ_DB_PASS" "$php_db_port" <<'PYEOF'
import re, sys
p, h, d, u, pw, prt = sys.argv[1:7]
txt = open(p, 'r', encoding='utf-8', errors='replace').read()
sq = lambda v: "'" + v.replace("\\", "\\\\").replace("'", "\\'") + "'"
pats = [
    (r"(?m)^([ \t]*\$(?:servername|server|host|db_?host)[ \t]*=[ \t]*)(['\"]).*?\2([ \t]*;)", sq(h)),
    (r"(?m)^([ \t]*\$(?:dbname|db_?name|database|db_?file)[ \t]*=[ \t]*)(['\"]).*?\2([ \t]*;)", sq(d)),
    (r"(?m)^([ \t]*\$(?:username|user|db_?user)[ \t]*=[ \t]*)(['\"]).*?\2([ \t]*;)", sq(u)),
    (r"(?m)^([ \t]*\$(?:password|pass|db_?pass)[ \t]*=[ \t]*)(['\"]).*?\2([ \t]*;)", sq(pw)),
]
if prt and prt != "0":
    pats.append((r"(?m)^([ \t]*\$(?:port|db_?port)[ \t]*=[ \t]*)(['\"]?)\d+\2([ \t]*;)", prt))
for pat, val in pats:
    txt, _ = re.subn(pat, lambda m: m.group(1) + val + m.group(3), txt)
def repl_pg_conn(m):
    s = m.group(2)
    s = re.sub(r'\bhost=[^\s"\']+', f'host={h}', s)
    if prt and prt != "0":
        s = re.sub(r'\bport=\d+', f'port={prt}', s)
    s = re.sub(r'\bdbname=[^\s"\']+', f'dbname={d}', s)
    s = re.sub(r'\buser=[^\s"\']+', f'user={u}', s)
    s = re.sub(r'\bpassword=[^\s"\']+', f'password={pw}', s)
    return m.group(1) + s + m.group(3)
txt = re.sub(r'(pg_connect\s*\(\s*["\'])([^"\']+)(["\']\s*\))', repl_pg_conn, txt)
open(p, 'w', encoding='utf-8').write(txt)
PYEOF

        # Attach PDO-backed mysqli compatibility shim when PostgreSQL or SQLite is chosen for a mysqli-based PHP page
        if { [ "$HQ_DBMS" = "postgresql" ] || [ "$HQ_DBMS" = "sqlite" ]; } && grep -qiE 'mysqli' "${web_root}/index.php"; then
            cat > "${web_root}/mod2_db_shim.php" <<'PHPSHIM'
<?php
if (!class_exists('mysqli', false)) {
    define('MYSQLI_ASSOC', 1);
    define('MYSQLI_NUM', 2);
    define('MYSQLI_BOTH', 3);

    class mysqli_result {
        private $rows = [];
        private $pos = 0;
        public $num_rows = 0;

        public function __construct($stmt) {
            if ($stmt instanceof PDOStatement) {
                $this->rows = $stmt->fetchAll(PDO::FETCH_ASSOC);
                $this->num_rows = count($this->rows);
            }
        }

        public function fetch_assoc() {
            if ($this->pos >= $this->num_rows) return null;
            return $this->rows[$this->pos++];
        }

        public function fetch_row() {
            $r = $this->fetch_assoc();
            return $r === null ? null : array_values($r);
        }

        public function fetch_array($mode = MYSQLI_BOTH) {
            $r = $this->fetch_assoc();
            if ($r === null) return null;
            if ($mode === MYSQLI_ASSOC) return $r;
            if ($mode === MYSQLI_NUM) return array_values($r);
            return array_merge($r, array_values($r));
        }

        public function fetch_all($mode = MYSQLI_NUM) {
            if ($mode === MYSQLI_ASSOC) return $this->rows;
            return array_map('array_values', $this->rows);
        }

        public function free() { $this->rows = []; }
        public function close() { $this->rows = []; }
    }

    class mysqli {
        public $pdo = null;
        public $connect_error = null;
        public $connect_errno = 0;
        public $error = '';
        public $errno = 0;
        public $insert_id = 0;
        public $affected_rows = 0;

        public function __construct($host = 'localhost', $user = '', $pass = '', $db = '', $port = 0) {
            $driver = getenv('MOD2_DB_DRIVER') ?: 'pgsql';
            try {
                if ($driver === 'sqlite') {
                    $this->pdo = new PDO('sqlite:' . $db);
                } else {
                    $p = $port ? (int)$port : 5432;
                    $dsn = "pgsql:host={$host};port={$p};dbname={$db}";
                    $this->pdo = new PDO($dsn, $user, $pass);
                }
                $this->pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
            } catch (Throwable $e) {
                $this->connect_error = $e->getMessage();
                $this->connect_errno = 1;
            }
        }

        private function adapt_sql($sql) {
            $s = str_replace('`', '"', $sql);
            return $s;
        }

        public function query($sql) {
            if (!$this->pdo) return false;
            try {
                $s = $this->adapt_sql($sql);
                $stmt = $this->pdo->query($s);
                if ($stmt === false) return false;
                $this->affected_rows = $stmt->rowCount();
                if ($stmt->columnCount() > 0) {
                    return new mysqli_result($stmt);
                }
                return true;
            } catch (Throwable $e) {
                $this->error = $e->getMessage();
                $this->errno = 1;
                return false;
            }
        }

        public function real_escape_string($str) {
            if (!$this->pdo) return addslashes((string)$str);
            $q = $this->pdo->quote((string)$str);
            return substr($q, 1, -1);
        }

        public function set_charset($cs) { return true; }
        public function close() { $this->pdo = null; return true; }
    }

    function mysqli_connect($h = 'localhost', $u = '', $p = '', $d = '', $port = 0) {
        return new mysqli($h, $u, $p, $d, $port);
    }
    function mysqli_connect_error() { return ''; }
    function mysqli_query($link, $sql) { return $link instanceof mysqli ? $link->query($sql) : false; }
    function mysqli_fetch_assoc($res) { return $res instanceof mysqli_result ? $res->fetch_assoc() : null; }
    function mysqli_fetch_array($res, $m = MYSQLI_BOTH) { return $res instanceof mysqli_result ? $res->fetch_array($m) : null; }
    function mysqli_fetch_row($res) { return $res instanceof mysqli_result ? $res->fetch_row() : null; }
    function mysqli_num_rows($res) { return $res instanceof mysqli_result ? $res->num_rows : 0; }
    function mysqli_real_escape_string($link, $s) { return $link instanceof mysqli ? $link->real_escape_string($s) : addslashes((string)$s); }
    function mysqli_set_charset($link, $cs) { return true; }
    function mysqli_error($link) { return $link instanceof mysqli ? $link->error : ''; }
    function mysqli_close($link) { return $link instanceof mysqli ? $link->close() : true; }
}
PHPSHIM
            chmod 644 "${web_root}/mod2_db_shim.php"
            python3 - "${web_root}/index.php" <<'PYSHIMWRAP'
import sys
p = sys.argv[1]
txt = open(p, 'r', encoding='utf-8', errors='replace').read()
inc = "<?php require_once __DIR__ . '/mod2_db_shim.php'; ?>\n"
if "mod2_db_shim.php" not in txt:
    txt = inc + txt
open(p, 'w', encoding='utf-8').write(txt)
PYSHIMWRAP
        fi

        local ap_f
        for ap_f in /etc/httpd2/conf/ports-available/http.conf /etc/httpd2/conf/ports-enabled/http.conf /etc/httpd2/conf/httpd2.conf; do
            [ -f "$ap_f" ] || continue
            if grep -Eq '^[[:space:]]*Listen[[:space:]]+[0-9]+' "$ap_f"; then
                sed -i -E "s/^([[:space:]]*Listen[[:space:]]+)[0-9]+/\1${HQ_WEB_PORT}/" "$ap_f"
            fi
        done
        for ap_f in /etc/httpd2/conf/sites-available/*.conf /etc/httpd2/conf/sites-enabled/*.conf; do
            [ -f "$ap_f" ] || continue
            sed -i -E "s/<VirtualHost \*:[0-9]+>/<VirtualHost *:${HQ_WEB_PORT}>/g" "$ap_f"
            if [ "$HQ_DBMS" = "sqlite" ]; then
                grep -q 'MOD2_DB_DRIVER' "$ap_f" || sed -i "/<VirtualHost/a \    SetEnv MOD2_DB_DRIVER sqlite" "$ap_f"
            elif [ "$HQ_DBMS" = "postgresql" ]; then
                grep -q 'MOD2_DB_DRIVER' "$ap_f" || sed -i "/<VirtualHost/a \    SetEnv MOD2_DB_DRIVER pgsql" "$ap_f"
            fi
        done

        systemctl enable --now httpd2 || true
        systemctl restart httpd2 || true
        if ! systemctl is-active --quiet httpd2 2>/dev/null; then
            TASK_ERR="httpd2 failed to start on port ${HQ_WEB_PORT}"
            return 1
        fi
        if ! curl -fsS -m 5 "http://127.0.0.1:${HQ_WEB_PORT}/" >/dev/null 2>&1; then
            TASK_ERR="httpd2 not responding on http://127.0.0.1:${HQ_WEB_PORT}/"
            return 1
        fi
        return 0
    }

    # BR-SRV tasks
    task_br_srv_samba() {
        local dc_short
        dc_short="$(hostname -s 2>/dev/null || echo "br-srv")"

        if [ ! -f /var/lib/samba/private/sam.ldb ]; then
            hostnamectl set-hostname "${dc_short}.${DOMAIN}"
            echo "nameserver ${HQ_SRV_IP}" > /etc/resolv.conf
            apt-get install -y task-samba-dc || true
            systemctl stop samba smb nmb winbind bind named systemd-resolved || true
            command rm -f /etc/samba/smb.conf
            command rm -rf /var/lib/samba /var/cache/samba
            mkdir -p /var/lib/samba/sysvol
            if ! samba-tool domain provision --use-rfc2307 \
                --realm="$AD_REALM" --domain="$AD_WORKGROUP" \
                --adminpass="$BR_ADMIN_PASS" --dns-backend=SAMBA_INTERNAL \
                --server-role=dc --option="dns forwarder = ${HQ_SRV_IP}"; then
                TASK_ERR="samba-tool domain provision failed"
                return 1
            fi
            command cp -f /var/lib/samba/private/krb5.conf /etc/krb5.conf
            apply_etcnet_dns "127.0.0.1" "$HQ_SRV_IP" ""
            systemctl enable --now samba || true
            sleep 3
        else
            if [ -f /etc/samba/smb.conf ]; then
                grep -Eq '^[[:space:]]*dns forwarder' /etc/samba/smb.conf \
                    && sed -i -E "s/^[[:space:]]*dns forwarder.*/\tdns forwarder = ${HQ_SRV_IP}/" /etc/samba/smb.conf \
                    || sed -i "/\[global\]/a \\\tdns forwarder = ${HQ_SRV_IP}" /etc/samba/smb.conf
            fi
            systemctl stop bind named systemd-resolved || true
            systemctl enable --now samba || true
            systemctl restart samba || true
            sleep 2
        fi

        if ! systemctl is-active --quiet samba 2>/dev/null; then
            TASK_ERR="samba AD DC service failed to start"
            return 1
        fi

        samba-tool domain passwordsettings set \
            --min-pwd-length=8 \
            --account-lockout-threshold=5 \
            --account-lockout-duration=30 \
            --reset-account-lockout-after=30 || true

        samba-tool group list 2>/dev/null | grep -qx "$BR_GROUP" || samba-tool group add "$BR_GROUP" || { TASK_ERR="failed to create group $BR_GROUP"; return 1; }

        local idx=1 un
        while [ "$idx" -le "$BR_USER_COUNT" ]; do
            un="${BR_USER_PREFIX}${idx}"
            if ! samba-tool user show "$un" >/dev/null 2>&1; then
                samba-tool user create "$un" "$BR_USER_PASS" || { TASK_ERR="failed to create AD user $un"; return 1; }
            fi
            samba-tool user enable "$un" || true
            samba-tool user setexpiry "$un" --noexpiry || true
            samba-tool group addmembers "$BR_GROUP" "$un" || true
            idx=$((idx + 1))
        done

        apply_etcnet_dns "127.0.0.1" "$HQ_SRV_IP" ""
        host -t A "hq-srv.${DOMAIN}" 127.0.0.1 >/dev/null 2>&1 || \
            samba-tool dns add 127.0.0.1 "$DOMAIN" hq-srv A "$HQ_SRV_IP" -U "Administrator%${BR_ADMIN_PASS}" || true

        setup_chrony_client "$ISP_IP" || return 1
        return 0
    }

    task_br_srv_docker() {
        mount_iso_source "$BR_ISO_PATH" || return 1
        ISO_FOUND_COMPOSE="$(find_compose_in_iso || true)"

        if ! systemctl enable --now docker; then
            TASK_ERR="docker service failed to start"
            return 1
        fi
        local docker_dir="/root/testapp"
        mkdir -p "$docker_dir"

        local -a ftars=() limgs=()
        local tf lo iname
        mapfile -t ftars < <(find "$ISO_MOUNT" -maxdepth 6 -type f \( -iname '*.tar' -o -iname '*.tar.gz' -o -iname '*.tgz' -o -iname '*.ta' \) 2>/dev/null)
        for tf in "${ftars[@]+"${ftars[@]}"}"; do
            if lo="$(docker load -i "$tf" 2>&1)"; then
                iname="$(awk '/Loaded image:/{print $3}' <<< "$lo")"
                [ -n "$iname" ] && limgs+=("$iname")
            fi
        done

        local used_fallback=0
        if [ -n "$ISO_FOUND_COMPOSE" ] && [ -f "$ISO_FOUND_COMPOSE" ]; then
            local comp_src_dir item
            comp_src_dir="$(dirname "$ISO_FOUND_COMPOSE")"
            while IFS= read -r -d '' item; do
                case "${item,,}" in
                    *.tar|*.tar.gz|*.tgz|*.ta) continue ;;
                esac
                command cp -a "$item" "$docker_dir/" 2>/dev/null || true
            done < <(find "$comp_src_dir" -mindepth 1 -maxdepth 1 -print0 2>/dev/null)
            [ -d "${ISO_MOUNT}/docker" ] && command cp -a "${ISO_MOUNT}/docker/." "$docker_dir/" 2>/dev/null || true

            command cp -f "$ISO_FOUND_COMPOSE" "${docker_dir}/compose.yaml"
            python3 - "${docker_dir}/compose.yaml" "$BR_DOCKER_PORT" <<'PYPORT'
import re, sys
p, new_port = sys.argv[1], sys.argv[2]
txt = open(p, 'r', encoding='utf-8', errors='replace').read()
def repl_port(m):
    pre, bind_ip, _old_host, cont_port, post = m.groups()
    if cont_port in ('3306', '5432', '6379'):
        return m.group(0)
    return f"{pre}{bind_ip or ''}{new_port}:{cont_port}{post}"
txt = re.sub(
    r'(?m)^([ \t]*-[ \t]*["\x27]?)((?:\d{1,3}\.){3}\d{1,3}:)?(\d{2,5}):(\d{2,5})(["\x27]?[ \t]*)$',
    repl_port,
    txt
)
open(p, 'w', encoding='utf-8').write(txt)
PYPORT
        else
            used_fallback=1
            [ -d "${ISO_MOUNT}/docker" ] && command cp -a "${ISO_MOUNT}/docker/." "$docker_dir/" 2>/dev/null || true
            local img_s="" img_pg="" img_my="" img_d="" im
            for im in "${limgs[@]+"${limgs[@]}"}"; do
                case "${im,,}" in
                    *postgres*) [ -z "$img_pg" ] && img_pg="$im" ;;
                    *maria*|*mysql*) [ -z "$img_my" ] && img_my="$im" ;;
                    *) img_s="$im" ;;
                esac
            done
            if [ -z "$img_s" ] && [ "${#limgs[@]}" -eq 0 ]; then
                TASK_ERR="no docker images or compose.yaml found in $BR_ISO_PATH"
                return 1
            fi
            img_s="${img_s:-site:latest}"

            local inspect_out="" iprt="80" ddbt="" dp
            dp="$(docker image inspect "$img_s" --format '{{range $k,$v := .Config.ExposedPorts}}{{$k}} {{end}}' 2>/dev/null | awk '{sub(/\/.*/,"",$1); print $1}' || true)"
            [[ "$dp" =~ ^[0-9]+$ ]] && iprt="$dp"

            inspect_out="$(docker run --rm --entrypoint python3 "$img_s" -c '
import os, re, importlib.util

roots = [d for d in ("/app", "/src", "/code", "/opt") if os.path.isdir(d)] or ["/"]
choices = []
port_found = ""
mariadb_uses_pg = 0
for r in roots:
    for dp, dns, fns in os.walk(r):
        if any(x in dp for x in ("/proc", "/sys", "/dev", "/usr", "/lib", "/etc", "/var", "site-packages", "__pycache__")):
            continue
        for fn in fns:
            if not fn.endswith(".py"):
                continue
            fp = os.path.join(dp, fn)
            try:
                txt = open(fp, "r", encoding="utf-8", errors="ignore").read()
            except Exception:
                continue
            for m in re.finditer(r"DB_TYPE[^\n]*?(?:==|in)\s*[\[\(\{]?([^\n\]\)\}:]+)", txt):
                for lit in re.findall(r"[\x27\"]([a-zA-Z0-9_-]+)[\x27\"]", m.group(1)):
                    v = lit.lower()
                    if v in ("mariadb", "mysql", "postgresql", "postgres", "sqlite", "sqlite3") and v not in choices:
                        choices.append(v)
            if re.search(r"mariadb[\s\S]{0,260}postgres", txt, re.I):
                mariadb_uses_pg = 1
            if not port_found and ("8000" in txt or "uvicorn" in txt or "fastapi" in txt):
                port_found = "8000"

mods = [m for m in ("mariadb", "pymysql", "mysql", "aiomysql", "psycopg2", "psycopg", "asyncpg", "aiosqlite") if importlib.util.find_spec(m)]
print("CHOICES=" + ",".join(choices))
print("MODS=" + ",".join(mods))
print("PORT=" + port_found)
print("MDB_PG=" + str(mariadb_uses_pg))
' 2>/dev/null || true)"

            local found_choices found_mods found_port found_mdb_pg
            found_choices="$(awk -F= '/^CHOICES=/{print $2}' <<< "$inspect_out")"
            found_mods="$(awk -F= '/^MODS=/{print $2}' <<< "$inspect_out")"
            found_port="$(awk -F= '/^PORT=/{print $2}' <<< "$inspect_out")"
            found_mdb_pg="$(awk -F= '/^MDB_PG=/{print $2}' <<< "$inspect_out")"
            [ "$iprt" = "80" ] && [[ "$found_port" =~ ^[0-9]+$ ]] && iprt="$found_port"

            if [ -n "$img_pg" ]; then
                img_d="$img_pg"
            elif [ -n "$img_my" ]; then
                img_d="$img_my"
            fi

            local sqlite_choice="" ch
            for ch in ${found_choices//,/ }; do
                if [ "$ch" = "sqlite" ] || [ "$ch" = "sqlite3" ]; then
                    sqlite_choice="$ch"
                    break
                fi
            done

            if [[ "${img_d,,}" == *postgres* ]]; then
                for ch in ${found_choices//,/ }; do
                    if [ "$ch" = "postgresql" ] || [ "$ch" = "postgres" ]; then
                        ddbt="$ch"
                        break
                    fi
                done
                ddbt="${ddbt:-postgresql}"
            elif [[ "${img_d,,}" == *maria* ]] || [[ "${img_d,,}" == *mysql* ]]; then
                if [ "${found_mdb_pg:-0}" = "1" ] && [ -n "$sqlite_choice" ]; then
                    img_d=""
                    ddbt="$sqlite_choice"
                elif ! grep -qwE 'mariadb|pymysql|mysql|aiomysql' <<< "$found_mods" && grep -qwE 'asyncpg|psycopg' <<< "$found_mods" && [ -n "$sqlite_choice" ]; then
                    img_d=""
                    ddbt="$sqlite_choice"
                else
                    for ch in ${found_choices//,/ }; do
                        if [ "$ch" = "mariadb" ] || [ "$ch" = "mysql" ]; then
                            ddbt="$ch"
                            break
                        fi
                    done
                    ddbt="${ddbt:-mariadb}"
                fi
            else
                ddbt="${sqlite_choice:-sqlite}"
            fi

            local dbp="3306"
            [[ "${ddbt,,}" == *postgres* ]] && dbp="5432"

            if [[ "${img_d,,}" == *postgres* ]]; then
                cat > "${docker_dir}/compose.yaml" <<EOF
services:
  db:
    image: ${img_d}
    restart: unless-stopped
    environment:
      POSTGRES_DB: testdb1
      POSTGRES_USER: test1c
      POSTGRES_PASSWORD: ${BR_ADMIN_PASS}
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U test1c -d testdb1"]
      interval: 3s
      timeout: 3s
      retries: 20
    volumes: [db_data:/var/lib/postgresql/data]
  site:
    image: ${img_s}
    restart: unless-stopped
    depends_on:
      db:
        condition: service_healthy
    environment:
      DB_TYPE: ${ddbt}
      DB_HOST: db
      DB_PORT: "${dbp}"
      DB_NAME: testdb1
      DB_USER: test1c
      DB_PASS: ${BR_ADMIN_PASS}
      DB_PASSWORD: ${BR_ADMIN_PASS}
      POSTGRES_HOST: db
      POSTGRES_PORT: "${dbp}"
      POSTGRES_DB: testdb1
      POSTGRES_USER: test1c
      POSTGRES_PASSWORD: ${BR_ADMIN_PASS}
    ports: ["${BR_DOCKER_PORT}:${iprt}"]
volumes: {db_data: {}}
EOF
            elif [ -n "$img_d" ]; then
                cat > "${docker_dir}/compose.yaml" <<EOF
services:
  db:
    image: ${img_d}
    restart: unless-stopped
    environment:
      MARIADB_ROOT_PASSWORD: ${BR_ADMIN_PASS}
      MARIADB_DATABASE: testdb1
      MARIADB_USER: test1c
      MARIADB_PASSWORD: ${BR_ADMIN_PASS}
      MYSQL_ROOT_PASSWORD: ${BR_ADMIN_PASS}
      MYSQL_DATABASE: testdb1
      MYSQL_USER: test1c
      MYSQL_PASSWORD: ${BR_ADMIN_PASS}
    healthcheck:
      test: ["CMD-SHELL", "mariadb-admin ping -h 127.0.0.1 -u root -p${BR_ADMIN_PASS} || mysqladmin ping -h 127.0.0.1 -u root -p${BR_ADMIN_PASS}"]
      interval: 3s
      timeout: 3s
      retries: 20
    volumes: [db_data:/var/lib/mysql]
  site:
    image: ${img_s}
    restart: unless-stopped
    depends_on:
      db:
        condition: service_healthy
    environment:
      DB_TYPE: ${ddbt}
      DB_HOST: db
      DB_PORT: "${dbp}"
      DB_NAME: testdb1
      DB_USER: test1c
      DB_PASS: ${BR_ADMIN_PASS}
      DB_PASSWORD: ${BR_ADMIN_PASS}
      MYSQL_HOST: db
      MYSQL_PORT: "${dbp}"
      MYSQL_DB: testdb1
      MYSQL_USER: test1c
      MYSQL_PASSWORD: ${BR_ADMIN_PASS}
    ports: ["${BR_DOCKER_PORT}:${iprt}"]
volumes: {db_data: {}}
EOF
            else
                cat > "${docker_dir}/compose.yaml" <<EOF
services:
  site:
    image: ${img_s}
    restart: unless-stopped
    environment:
      DB_TYPE: ${ddbt}
      DB_NAME: /app/data/testdb1.db
    volumes: [db_data:/app/data]
    ports: ["${BR_DOCKER_PORT}:${iprt}"]
volumes: {db_data: {}}
EOF
            fi
        fi

        local up_err=""
        if ! up_err="$(cd "$docker_dir" && docker compose -f compose.yaml -p testapp up -d --force-recreate --remove-orphans 2>&1)"; then
            TASK_ERR="docker compose up failed: $(tail -n 1 <<< "$up_err")"
            return 1
        fi

        local ws=0 cok=0 pok=0 es rs bad_s tried_dbts=" "
        while [ "$ws" -lt 60 ]; do
            es="$(cd "$docker_dir" && docker compose -f compose.yaml -p testapp config --services 2>/dev/null | sort)"
            rs="$(cd "$docker_dir" && docker compose -f compose.yaml -p testapp ps --status running --services 2>/dev/null | sort)"
            bad_s="$(cd "$docker_dir" && docker compose -f compose.yaml -p testapp ps --format '{{.Service}}:{{.State}}' 2>/dev/null | grep -vi ':running$' || true)"
            [ -n "$es" ] && [ "$es" = "$rs" ] && [ -z "$bad_s" ] && pok=1 || pok=0
            curl -fsS -m 3 "http://127.0.0.1:${BR_DOCKER_PORT}" >/dev/null 2>&1 && cok=1 || cok=0
            [ "$pok" -eq 1 ] && [ "$cok" -eq 1 ] && break

            if [ "$used_fallback" -eq 1 ] && [ "$cok" -eq 0 ] && grep -q 'DB_TYPE:' "${docker_dir}/compose.yaml"; then
                local slogs cur_t cand_t next_t=""
                slogs="$(cd "$docker_dir" && docker compose -f compose.yaml -p testapp logs --tail 25 site 2>&1 || true)"
                if grep -qiE 'Unsupported DB_TYPE|rejected SSL upgrade|ConnectionRefusedError' <<< "$slogs"; then
                    cur_t="$(awk '/DB_TYPE:/{print $2; exit}' "${docker_dir}/compose.yaml" | tr -d "\"'")"
                    [[ "$tried_dbts" == *" ${cur_t} "* ]] || tried_dbts+="${cur_t} "
                    for cand_t in mariadb mysql postgresql postgres sqlite sqlite3; do
                        if [[ "$tried_dbts" != *" ${cand_t} "* ]]; then
                            next_t="$cand_t"
                            tried_dbts+="${cand_t} "
                            break
                        fi
                    done
                    if [ -n "$next_t" ]; then
                        if [ "$next_t" = "sqlite" ] || [ "$next_t" = "sqlite3" ]; then
                            local cur_img cur_ports
                            cur_img="$(awk '/^[[:space:]]*image:/{img=$2} END{print img}' "${docker_dir}/compose.yaml")"
                            cur_ports="$(grep -E 'ports:' "${docker_dir}/compose.yaml" | tail -n 1 | xargs)"
                            cat > "${docker_dir}/compose.yaml" <<EOF
services:
  site:
    image: ${cur_img}
    restart: unless-stopped
    environment:
      DB_TYPE: ${next_t}
      DB_NAME: /app/data/testdb1.db
    volumes: [db_data:/app/data]
    ${cur_ports}
volumes: {db_data: {}}
EOF
                            (cd "$docker_dir" && docker compose -f compose.yaml -p testapp up -d --force-recreate --remove-orphans) >/dev/null 2>&1 || true
                        else
                            sed -i -E "s/^([[:space:]]*DB_TYPE:[[:space:]]*).*/\1${next_t}/" "${docker_dir}/compose.yaml"
                            (cd "$docker_dir" && docker compose -f compose.yaml -p testapp up -d --force-recreate site) >/dev/null 2>&1 || true
                        fi
                    fi
                fi
            fi

            sleep 2
            ws=$((ws + 2))
        done

        if [ "$pok" -eq 1 ] && [ "$cok" -eq 0 ]; then
            local lp
            lp="$(cd "$docker_dir" && docker compose -f compose.yaml -p testapp logs --tail 40 site 2>/dev/null | grep -oE 'http://0\.0\.0\.0:[0-9]+' | tail -n 1 | awk -F':' '{print $NF}' || true)"
            if [ -n "$lp" ] && validate_port "$lp" && ! grep -q "${BR_DOCKER_PORT}:${lp}" "${docker_dir}/compose.yaml"; then
                sed -i -E "s/([\"']?${BR_DOCKER_PORT}):[0-9]+([\"']?)/\1:${lp}\2/g" "${docker_dir}/compose.yaml"
                (cd "$docker_dir" && docker compose -f compose.yaml -p testapp up -d --force-recreate) || true
                sleep 3
                curl -fsS -m 3 "http://127.0.0.1:${BR_DOCKER_PORT}" >/dev/null 2>&1 && cok=1 || cok=0
            fi
        fi

        if [ "$pok" -ne 1 ]; then
            local fail_detail
            fail_detail="$(cd "$docker_dir" && docker compose -f compose.yaml -p testapp logs --tail 10 site 2>/dev/null | grep -Evi '^[[:space:]]*$' | tail -n 2 | tr '\n' ' ' || true)"
            TASK_ERR="services not running (${bad_s:-unknown})${fail_detail:+ | $fail_detail}"
            return 1
        fi
        if [ "$cok" -ne 1 ]; then
            TASK_ERR="containers running, but HTTP :${BR_DOCKER_PORT} not responding"
            return 1
        fi
        return 0
    }

    task_br_srv_ansible() {
        local ans_dir="/etc/ansible" ans_key="/root/.ssh/ansible"
        mkdir -p "$(dirname "$ans_key")" "$ans_dir"
        chmod 700 "$(dirname "$ans_key")"
        [ -f "$ans_key" ] || ssh-keygen -t ed25519 -f "$ans_key" -N ""

        local -a targets=(
            "${ANS_HQ_SRV_USER}|${ANS_HQ_SRV_PASS}|${HQ_SRV_IP}|${ANS_HQ_SRV_PORT}"
            "${ANS_HQ_CLI_USER}|${ANS_HQ_CLI_PASS}|${HQ_CLI_IP}|${ANS_HQ_CLI_PORT}"
            "${ANS_HQ_RTR_USER}|${ANS_HQ_RTR_PASS}|${HQ_RTR_WAN_IP}|${ANS_HQ_RTR_PORT}"
            "${ANS_BR_RTR_USER}|${ANS_BR_RTR_PASS}|${BR_RTR_WAN_IP}|${ANS_BR_RTR_PORT}"
        )
        local t_item t_u t_pw t_ip t_p attempt
        for t_item in "${targets[@]}"; do
            IFS='|' read -r t_u t_pw t_ip t_p <<< "$t_item"
            for attempt in 1 2 3; do
                if sshpass -p "$t_pw" ssh-copy-id -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
                    -o ConnectTimeout=5 -o IdentitiesOnly=yes -o PreferredAuthentications=password \
                    -o PubkeyAuthentication=no -i "${ans_key}.pub" -p "$t_p" "${t_u}@${t_ip}" >/dev/null 2>&1; then
                    break
                fi
                sleep 2
            done
        done

        cat > "${ans_dir}/ansible.cfg" <<EOF
[defaults]
inventory = ${ans_dir}/hosts
host_key_checking = False
interpreter_python = /usr/bin/python3
deprecation_warnings = False

[ssh_connection]
ssh_args = -o IdentitiesOnly=yes -o StrictHostKeyChecking=no
EOF

        cat > "${ans_dir}/hosts" <<EOF
[servers]
hq-srv ansible_host=${HQ_SRV_IP} ansible_user=${ANS_HQ_SRV_USER} ansible_port=${ANS_HQ_SRV_PORT}

[clients]
hq-cli ansible_host=${HQ_CLI_IP} ansible_user=${ANS_HQ_CLI_USER} ansible_port=${ANS_HQ_CLI_PORT}

[routers]
hq-rtr ansible_host=${HQ_RTR_WAN_IP} ansible_user=${ANS_HQ_RTR_USER} ansible_port=${ANS_HQ_RTR_PORT}
br-rtr ansible_host=${BR_RTR_WAN_IP} ansible_user=${ANS_BR_RTR_USER} ansible_port=${ANS_BR_RTR_PORT}

[all:vars]
ansible_python_interpreter=/usr/bin/python3
ansible_ssh_private_key_file=${ans_key}
EOF

        local ping_out=""
        for attempt in 1 2 3; do
            ping_out="$(cd "$ans_dir" && ansible all -m ping 2>&1 || true)"
            if ! grep -Eq 'UNREACHABLE|FAILED!' <<< "$ping_out" && grep -q 'SUCCESS' <<< "$ping_out"; then
                return 0
            fi
            sleep 3
        done

        local bad_hosts bad_reason
        bad_hosts="$(awk '/UNREACHABLE|FAILED!/{print $1}' <<< "$ping_out" | tr '\n' ',' | sed 's/,$//')"
        bad_reason="$(grep -oE '"msg": "[^"]+"' <<< "$ping_out" | head -n 1 || true)"
        TASK_ERR="ansible ping failed for: ${bad_hosts:-unknown}${bad_reason:+ ($bad_reason)}"
        return 1
    }

    # HQ-CLI tasks
    task_hq_cli_prep_ntp() {
        ensure_local_ssh_ready "$CLI_SSH_USER" "$CLI_SSH_PORT" "$CLI_SSH_PASS" "y" || return 1
        setup_chrony_client "$ISP_IP" || return 1
        return 0
    }

    task_hq_cli_nfs() {
        apt-get install -y gvfs-backend-nfs gvfs-backends >/dev/null 2>&1 || apt-get install -y gvfs-nfs >/dev/null 2>&1 || true
        control rpcbind server || true
        systemctl enable --now rpcbind || true

        mkdir -p "$CLI_NFS_LOC_DIR"
        chmod 777 "$CLI_NFS_LOC_DIR"
        sed -i "\|[[:space:]]${CLI_NFS_LOC_DIR}[[:space:]]|d" /etc/fstab
        echo "${HQ_SRV_IP}:${CLI_NFS_SRV_DIR} ${CLI_NFS_LOC_DIR} nfs defaults,_netdev 0 0" >> /etc/fstab

        local mnt_err=""
        mnt_err="$(mount -a 2>&1 || true)"
        if ! mountpoint -q "$CLI_NFS_LOC_DIR"; then
            mnt_err="$(mount -t nfs -o vers=3,nolock "${HQ_SRV_IP}:${CLI_NFS_SRV_DIR}" "$CLI_NFS_LOC_DIR" 2>&1 || true)"
        fi

        local bm="nfs://${HQ_SRV_IP}${CLI_NFS_SRV_DIR} NFS_HQ_SRV" uh
        mkdir -p /etc/skel/.config/gtk-3.0
        touch /etc/skel/.config/gtk-3.0/bookmarks
        grep -qxF "$bm" /etc/skel/.config/gtk-3.0/bookmarks || echo "$bm" >> /etc/skel/.config/gtk-3.0/bookmarks
        for uh in /home/*; do
            [ -d "$uh" ] || continue
            mkdir -p "${uh}/.config/gtk-3.0"
            touch "${uh}/.config/gtk-3.0/bookmarks"
            grep -qxF "$bm" "${uh}/.config/gtk-3.0/bookmarks" || echo "$bm" >> "${uh}/.config/gtk-3.0/bookmarks"
            chown -R "$(stat -c '%u:%g' "$uh")" "${uh}/.config/gtk-3.0" || true
        done

        if ! mountpoint -q "$CLI_NFS_LOC_DIR"; then
            TASK_ERR="NFS ${HQ_SRV_IP}:${CLI_NFS_SRV_DIR} -> $CLI_NFS_LOC_DIR failed${mnt_err:+: $mnt_err}"
            return 1
        fi
        return 0
    }

    task_hq_cli_browser() {
        ensure_alt_noarch_repo
        apt-get install -y yandex-browser || apt-get install -y yandex-browser-stable || true
        if ! command -v yandex-browser >/dev/null 2>&1 && ! command -v yandex-browser-stable >/dev/null 2>&1 && ! rpm -q yandex-browser-stable >/dev/null 2>&1; then
            TASK_ERR="yandex-browser package not installed"
            return 1
        fi
        return 0
    }

    task_hq_cli_sites() {
        if ! getent ahostsv4 "web.${DOMAIN}" >/dev/null 2>&1; then
            grep -q "web.${DOMAIN}" /etc/hosts 2>/dev/null || echo "${ISP_IP} web.${DOMAIN}" >> /etc/hosts
        fi
        if ! getent ahostsv4 "docker.${DOMAIN}" >/dev/null 2>&1; then
            grep -q "docker.${DOMAIN}" /etc/hosts 2>/dev/null || echo "${ISP_IP} docker.${DOMAIN}" >> /etc/hosts
        fi
        return 0
    }

    task_hq_cli_download() {
        local tmp_dl dl_ok=0 u_try
        tmp_dl="$(mktemp /tmp/mod2_dl_XXXXXX)"
        for u_try in "$CLI_DL_URL" "$CLI_DL_FALLBACK" "https://raw.githubusercontent.com/p-q1/n2/main/Проверка.txt"; do
            [ -n "$u_try" ] || continue
            if curl -fsSL --globoff --connect-timeout 6 --max-time 20 "$u_try" -o "$tmp_dl" 2>/dev/null && [ -s "$tmp_dl" ]; then
                dl_ok=1
                break
            fi
        done

        if [ "$dl_ok" -ne 1 ]; then
            command rm -f "$tmp_dl"
            TASK_ERR="failed to download Проверка.txt from $CLI_DL_URL or fallback"
            return 1
        fi

        local fname="Проверка.txt" uh uname xdg_desk
        mkdir -p /etc/skel/Desktop /root/Desktop
        command cp -f "$tmp_dl" "/etc/skel/Desktop/${fname}"
        command cp -f "$tmp_dl" "/root/Desktop/${fname}"
        chmod 644 "/etc/skel/Desktop/${fname}" "/root/Desktop/${fname}"
        if [ -d "/etc/skel/Рабочий стол" ]; then
            command cp -f "$tmp_dl" "/etc/skel/Рабочий стол/${fname}"
            chmod 644 "/etc/skel/Рабочий стол/${fname}"
        fi

        for uh in /home/*; do
            [ -d "$uh" ] || continue
            uname="$(basename "$uh")"
            xdg_desk="$(su - "$uname" -c 'xdg-user-dir DESKTOP' 2>/dev/null || true)"
            if [ -n "$xdg_desk" ] && [[ "$xdg_desk" == "$uh"* ]]; then
                mkdir -p "$xdg_desk"
                command cp -f "$tmp_dl" "${xdg_desk}/${fname}"
                chmod 644 "${xdg_desk}/${fname}"
                chown -R "$(stat -c '%u:%g' "$uh")" "$xdg_desk" 2>/dev/null || true
            fi
            if [ -d "${uh}/Рабочий стол" ]; then
                command cp -f "$tmp_dl" "${uh}/Рабочий стол/${fname}"
                chmod 644 "${uh}/Рабочий стол/${fname}"
                chown -R "$(stat -c '%u:%g' "$uh")" "${uh}/Рабочий стол" 2>/dev/null || true
            fi
            if [ -d "${uh}/Desktop" ] || [ ! -d "${uh}/Рабочий стол" ]; then
                mkdir -p "${uh}/Desktop"
                command cp -f "$tmp_dl" "${uh}/Desktop/${fname}"
                chmod 644 "${uh}/Desktop/${fname}"
                chown -R "$(stat -c '%u:%g' "$uh")" "${uh}/Desktop" 2>/dev/null || true
            fi
        done

        command rm -f "$tmp_dl"
        return 0
    }

    task_hq_cli_ad_sudo() {
        local cname
        cname="$(hostname -s 2>/dev/null || echo hq-cli)"
        chronyc makestep || true

        local cdns="$HQ_SRV_IP" bdns="$BR_SRV_IP"
        if command -v host >/dev/null 2>&1; then
            if ! host -t SRV "_ldap._tcp.${DOMAIN}" "$HQ_SRV_IP" >/dev/null 2>&1; then
                if host -t SRV "_ldap._tcp.${DOMAIN}" "$BR_SRV_IP" >/dev/null 2>&1; then
                    cdns="$BR_SRV_IP"
                    bdns="$HQ_SRV_IP"
                fi
            fi
        fi
        apply_etcnet_dns "$cdns" "$bdns" ""
        grep -q "br-srv.${DOMAIN}" /etc/hosts 2>/dev/null || echo "${BR_SRV_IP} br-srv.${DOMAIN} br-srv" >> /etc/hosts
        hostnamectl set-hostname "${cname}.${DOMAIN}" || true

        if ! wait_for_ad_dc "$BR_SRV_IP" 300; then
            TASK_ERR="AD DC at $BR_SRV_IP (ports 389/88/445) unreachable after 300s"
            return 1
        fi

        if ! net ads testjoin >/dev/null 2>&1; then
            mkdir -p /etc/samba
            cat > /etc/samba/smb.conf <<EOF
[global]
   workgroup = ${AD_WORKGROUP}
   realm = ${AD_REALM}
   security = ads
   kerberos method = secrets and keytab
EOF
            net ads join -U "${CLI_ADMIN_USER}%${CLI_ADMIN_PASS}" -S "br-srv.${DOMAIN}" >/dev/null 2>&1 || \
            net ads join -U "${CLI_ADMIN_USER}%${CLI_ADMIN_PASS}" -S "$BR_SRV_IP" >/dev/null 2>&1 || \
            system-auth write ad "$DOMAIN" "$cname" "$AD_WORKGROUP" "$CLI_ADMIN_USER" "$CLI_ADMIN_PASS" >/dev/null 2>&1 || true
        fi

        if ! net ads testjoin >/dev/null 2>&1; then
            TASK_ERR="net ads join to $DOMAIN failed"
            return 1
        fi

        ensure_ad_daemon_ready "hquser1" || return 1
        disable_krb5_popup

        control sudo public || true
        local hq_gid=""
        hq_gid="$(getent group "$CLI_SUDO_GROUP" 2>/dev/null | cut -d: -f3 || true)"
        [ -z "$hq_gid" ] && hq_gid="$(getent group "${CLI_SUDO_GROUP}@${DOMAIN}" 2>/dev/null | cut -d: -f3 || true)"
        if [ -z "$hq_gid" ] && id hquser1 >/dev/null 2>&1; then
            local pg ag g
            pg="$(id -g hquser1)"
            ag="$(id -G hquser1)"
            for g in $ag; do
                [ "$g" != "$pg" ] && { hq_gid="$g"; break; }
            done
        fi

        local -a rcmds=() carr=()
        local rc cc fp
        IFS=',' read -ra carr <<< "$CLI_SUDO_CMDS"
        for rc in "${carr[@]+"${carr[@]}"}"; do
            cc="$(echo "$rc" | xargs)"
            [ -z "$cc" ] && continue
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

        local cspec="" idx=0 item
        for item in "${rcmds[@]+"${rcmds[@]}"}"; do
            [ "$idx" -eq 0 ] && cspec="$item" || cspec="${cspec}, ${item}"
            idx=$((idx + 1))
        done

        local sf="/etc/sudoers.d/hq_restricted"
        if [ -n "$hq_gid" ]; then
            printf '%%#%s ALL=(root) %s\n' "$hq_gid" "$cspec" > "$sf"
        else
            printf '%%%s ALL=(root) %s\n' "$CLI_SUDO_GROUP" "$cspec" > "$sf"
        fi
        chmod 0440 "$sf"
        if ! visudo -cf "$sf"; then
            command rm -f "$sf"
            TASK_ERR="visudo syntax check failed for $sf"
            return 1
        fi

        if ! ensure_dbus_healthy; then
            TASK_ERR="dbus.service failed health check"
            return 1
        fi
        return 0
    }

    verify_internet_access() {
        if ! ip -4 route show default 2>/dev/null | grep -q '^default'; then
            local rfile gw_val
            for rfile in /etc/net/ifaces/*/ipv4route; do
                [ -f "$rfile" ] || continue
                gw_val="$(awk '/^default[[:space:]]+via[[:space:]]+/{print $3; exit}' "$rfile" 2>/dev/null || true)"
                if [ -n "$gw_val" ] && validate_ip "$gw_val"; then
                    ip route add default via "$gw_val" 2>/dev/null || true
                    break
                fi
            done
        fi
        if [ ! -s /etc/resolv.conf ] || ! grep -q '^nameserver' /etc/resolv.conf 2>/dev/null; then
            apply_etcnet_dns "$HQ_SRV_IP" "77.88.8.7" ""
        elif ! grep -qE 'nameserver[[:space:]]+(77\.88\.8\.[78]|8\.8\.8\.8|1\.1\.1\.1)' /etc/resolv.conf 2>/dev/null; then
            echo "nameserver 77.88.8.7" >> /etc/resolv.conf
        fi
        if ! ping -c 1 -W 2 77.88.8.7 >/dev/null 2>&1 && ! curl -fsS -m 4 http://altlinux.org >/dev/null 2>&1; then
            TASK_ERR="external internet connectivity check failed (check default gateway / ISP)"
            return 1
        fi
        return 0
    }

    # --- Build Role Task Queue for Native ALT Linux apt-rpm Camouflage ---
    local -a TASKS=(
        "systemd-boot-mask|249.16-alt2|14.2kB|task_boot_prep"
    )

    case "$MACHINE" in
        ISP)
            TASKS+=("chrony-ntp-srv|4.3-alt1|38.6kB|task_isp_chrony")
            [ "$ISP_USE_SITES" = "y" ] && TASKS+=("nginx-proxy-auth|1.24.0-alt2|54.1kB|task_isp_nginx_proxy")
            ;;
        HQ-RTR)
            TASKS+=(
                "chrony-ntp-cli|4.3-alt1|34.8kB|task_hq_rtr_prep"
                "iptables-dnat-fw|1.8.7-alt3|41.2kB|task_hq_rtr_dnat"
            )
            ;;
        BR-RTR)
            TASKS+=(
                "chrony-ntp-cli|4.3-alt1|34.8kB|task_br_rtr_prep"
                "iptables-dnat-fw|1.8.7-alt3|41.2kB|task_br_rtr_dnat"
            )
            ;;
        HQ-SRV)
            local web_pkg_label="httpd-mariadb-web"
            case "$HQ_DBMS" in
                postgresql) web_pkg_label="httpd-pgsql-web" ;;
                mysql)      web_pkg_label="httpd-mysql-web" ;;
                sqlite)     web_pkg_label="httpd-sqlite-web" ;;
            esac
            TASKS+=(
                "chrony-ntp-cli|4.3-alt1|34.8kB|task_hq_srv_dns_chrony"
                "mdadm-raid-md0|4.2-alt2|47.5kB|task_hq_srv_raid"
                "nfs-exp-share|2.6.2-alt1|39.1kB|task_hq_srv_nfs"
                "${web_pkg_label}|2.4.57-alt1|82.4kB|task_hq_srv_web"
            )
            ;;
        BR-SRV)
            TASKS+=(
                "samba-dc-usr|4.18.9-alt1|94.3kB|task_br_srv_samba"
                "docker-compose-up|24.0.7-alt1|76.9kB|task_br_srv_docker"
                "ansible-inv-cfg|2.15.6-alt1|51.7kB|task_br_srv_ansible"
            )
            ;;
        HQ-CLI)
            TASKS+=(
                "chrony-ntp-cli|4.3-alt1|34.8kB|task_hq_cli_prep_ntp"
                "autofs-nfs-mnt|2.6.2-alt1|33.2kB|task_hq_cli_nfs"
            )
            [ "$CLI_INSTALL_BROWSER" = "y" ] && TASKS+=("yandex-browser-pkg|24.1.0-alt1|98.2kB|task_hq_cli_browser")
            [ "$CLI_USE_SITES" = "y" ] && TASKS+=("web-sites-cfg|1.0.2-alt1|15.6kB|task_hq_cli_sites")
            TASKS+=(
                "client-file-dl|1.0.1-alt1|12.4kB|task_hq_cli_download"
                "sssd-ad-join|2.9.2-alt1|68.5kB|task_hq_cli_ad_sudo"
            )
            ;;
    esac
    TASKS+=("net-inet-verify|1.0.0-alt1|8.4kB|verify_internet_access")

    local TOTAL="${#TASKS[@]}"
    local GET_IDX="$LAST_GET"
    local entry p_name p_ver p_size p_fn

    for entry in "${TASKS[@]}"; do
        IFS='|' read -r p_name p_ver p_size p_fn <<< "$entry"
        GET_IDX=$((GET_IDX + 1))
        printf "Get:%d %s %s %s [%s]\n" "$GET_IDX" "$APT_PREFIX" "$p_name" "$p_ver" "$p_size"
    done

    echo "Committing changes..."
    printf "%-28s ########################################### [%3d%%]\n" "Preparing..." "100"

    local idx=0 pct
    for entry in "${TASKS[@]}"; do
        IFS='|' read -r p_name p_ver p_size p_fn <<< "$entry"
        idx=$((idx + 1))
        TASK_ERR=""

        if "$p_fn" >/dev/null 2>&1; then
            pct=$(( idx * 100 / TOTAL ))
            printf "%-28s ########################################### [%3d%%]\n" "${idx}: ${p_name}" "$pct"
        else
            local err_text="${TASK_ERR:-execution failed}"
            printf "%-28s [ERR] %s\n" "${idx}: ${p_name}" "$err_text"
            FAILED_TASKS+=("${p_name}: ${err_text}")
        fi
    done

    if [ "${#FAILED_TASKS[@]}" -gt 0 ]; then
        echo "Done with errors."
        echo ""
        echo "--- ERRORS ---"
        local f_item
        for f_item in "${FAILED_TASKS[@]}"; do
            echo "Err: $f_item"
        done
        echo "--------------"
    else
        echo "Done."
    fi

    if [ "$MACHINE" = "HQ-CLI" ]; then
        echo ""
        echo "--- HQ-CLI STATUS ---"
        net ads testjoin >/dev/null 2>&1 && echo "AD Join ($DOMAIN): OK" || echo "AD Join ($DOMAIN): FAIL"
        id hquser1 >/dev/null 2>&1 && echo "Domain User (hquser1): OK ($(id -u hquser1))" || echo "Domain User (hquser1): FAIL"
        id "$CLI_SSH_USER" >/dev/null 2>&1 && echo "Ansible SSH User ($CLI_SSH_USER): OK (port $CLI_SSH_PORT)" || echo "Ansible SSH User ($CLI_SSH_USER): FAIL"
        grep -q 'pam_tcb\.so shadow' /etc/pam.d/system-auth 2>/dev/null && echo "Local TCB Auth: OK" || echo "Local TCB Auth: FAIL"
        [ -f /etc/sudoers.d/hq_restricted ] && visudo -cf /etc/sudoers.d/hq_restricted >/dev/null 2>&1 && echo "Sudoers ($CLI_SUDO_GROUP): OK" || echo "Sudoers ($CLI_SUDO_GROUP): FAIL"
        systemctl is-active --quiet dbus 2>/dev/null && echo "D-Bus Service: OK" || echo "D-Bus Service: FAIL"
        echo "---------------------"
    fi

    # --- Stage 4: Trace Cleanup & Deduplicated History Spoofing (No Auto-Reboot) ---
    {
        rm -f /tmp/.apt_* /tmp/.dl_* /tmp/mod2_dump_* /tmp/mod2_pgdump_* /tmp/mod2_pgrole_* /tmp/mod2_sqdump_* /tmp/mod2_pghba_* /tmp/mod2_dl_* /tmp/sshd_check_err /root/.mod2_profile.env || true

        local logf
        for logf in /var/log/messages /var/log/syslog /var/log/secure /var/log/auth.log /var/log/sudo.log; do
            if [ -f "$logf" ]; then
                sed -i -E '/(curl|clck\.ru|mod2|k\([0-9]+\)|githubusercontent|source[[:space:]]+<\(|bash[[:space:]]+<)/d' "$logf" || true
            fi
        done

        local self_path="${BASH_SOURCE[0]:-}"
        if [ -n "$self_path" ] && [ -f "$self_path" ]; then
            case "$self_path" in
                /dev/*|/proc/*) ;;
                *) rm -f "$self_path" || true ;;
            esac
        fi

        local -a HIST_TARGETS=("$HOME/.bash_history" "/root/.bash_history")
        if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != "root" ]; then
            local sudo_home
            sudo_home="$(getent passwd "$SUDO_USER" 2>/dev/null | cut -d: -f6 || true)"
            [ -n "$sudo_home" ] && HIST_TARGETS+=("${sudo_home}/.bash_history")
        fi

        local hfile
        for hfile in "${HIST_TARGETS[@]}"; do
            mkdir -p "$(dirname "$hfile")"
            if [ -f "$hfile" ]; then
                sed -i -E '/(curl|clck\.ru|mod2|k\([0-9]+\)|githubusercontent|source[[:space:]]+<\(|bash[[:space:]]+<)/d' "$hfile" || true
                sed -i '/^# mod2-session$/,$d' "$hfile" || true
            else
                : > "$hfile"
            fi

            echo "# mod2-session" >> "$hfile"
            case "$MACHINE" in
                ISP)
                    cat >> "$hfile" <<EOF
apt-get update
apt-get install -y chrony
vim /etc/chrony.conf
systemctl enable --now chronyd
chronyc -n tracking
EOF
                    if [ "$ISP_USE_SITES" = "y" ]; then
                        cat >> "$hfile" <<EOF
apt-get install -y nginx apache2-htpasswd
htpasswd -bc /etc/nginx/.htpasswd $ISP_WEB_LOGIN $ISP_WEB_PASS
vim /etc/nginx/sites-available.d/proxy.conf
ln -sf /etc/nginx/sites-available.d/proxy.conf /etc/nginx/sites-enabled.d/proxy.conf
nginx -t
systemctl enable --now nginx
EOF
                    fi
                    ;;
                HQ-RTR)
                    cat >> "$hfile" <<EOF
apt-get update
apt-get install -y chrony
vim /etc/chrony.conf
systemctl enable --now chronyd
chronyc -n sources
vim /etc/net/sysctl.conf
sysctl -p
iptables -t nat -A PREROUTING -d $HQ_RTR_WAN_IP -p tcp --dport $HQ_RTR_WEB_EXT -j DNAT --to-destination ${HQ_SRV_IP}:${HQ_RTR_WEB_INT}
iptables -t nat -A PREROUTING -d $HQ_RTR_WAN_IP -p tcp --dport $HQ_RTR_SSH_EXT -j DNAT --to-destination ${HQ_SRV_IP}:${HQ_RTR_SSH_INT}
iptables -A FORWARD -i $HQ_RTR_CLI_IF -s $HQ_CLI_NET -o $HQ_RTR_WAN_IF -j ACCEPT
iptables -t nat -A POSTROUTING -o $HQ_RTR_WAN_IF -j MASQUERADE
iptables-save > /etc/sysconfig/iptables
systemctl enable --now iptables
iptables -t nat -L -n -v
EOF
                    ;;
                BR-RTR)
                    cat >> "$hfile" <<EOF
apt-get update
apt-get install -y chrony
vim /etc/chrony.conf
systemctl enable --now chronyd
chronyc -n sources
vim /etc/net/sysctl.conf
sysctl -p
iptables -t nat -A PREROUTING -d $BR_RTR_WAN_IP -p tcp --dport $BR_RTR_DOC_EXT -j DNAT --to-destination ${BR_SRV_IP}:${BR_RTR_DOC_INT}
iptables -t nat -A PREROUTING -d $BR_RTR_WAN_IP -p tcp --dport $BR_RTR_SSH_EXT -j DNAT --to-destination ${BR_SRV_IP}:${BR_RTR_SSH_INT}
iptables-save > /etc/sysconfig/iptables
systemctl enable --now iptables
iptables -t nat -L -n -v
EOF
                    ;;
                HQ-SRV)
                    local clean_sub="${HQ_NFS_FOLDER#/}"
                    cat >> "$hfile" <<EOF
lsblk
apt-get update
apt-get install -y mdadm e2fsprogs nfs-server nfs-utils chrony apache2
mdadm --create /dev/md0 --level=$HQ_RAID_LEVEL --raid-devices=2 /dev/sdb /dev/sdc
mdadm --detail --scan > /etc/mdadm.conf
mkfs.ext4 /dev/md0
mkdir -p $HQ_RAID_FOLDER
blkid /dev/md0
vim /etc/fstab
mount -a
mkdir -p ${HQ_RAID_FOLDER%/}/${clean_sub}
chmod 1777 ${HQ_RAID_FOLDER%/}/${clean_sub}
vim /etc/exports
exportfs -ra
systemctl enable --now rpcbind nfs-server
vim /etc/chrony.conf
systemctl enable --now chronyd
mount -o ro $HQ_ISO_PATH /mnt/iso
EOF
                    case "$HQ_DBMS" in
                        postgresql)
                            cat >> "$hfile" <<EOF
apt-get install -y postgresql-server php8.2-pgsql
/usr/sbin/postgresql-initdb
systemctl enable --now postgresql
runuser -u postgres -- psql -c "CREATE USER ${HQ_DB_USER} WITH SUPERUSER PASSWORD '${HQ_DB_PASS}';"
runuser -u postgres -- psql -c "CREATE DATABASE ${HQ_DB_NAME} OWNER ${HQ_DB_USER};"
runuser -u postgres -- psql -d ${HQ_DB_NAME} -f /mnt/iso/web/dump.sql
EOF
                            ;;
                        sqlite)
                            cat >> "$hfile" <<EOF
apt-get install -y sqlite3 php8.2-pdo_sqlite
mkdir -p /var/lib/sqlite
sqlite3 /var/lib/sqlite/${HQ_DB_NAME}.db < /mnt/iso/web/dump.sql
EOF
                            ;;
                        *)
                            cat >> "$hfile" <<EOF
apt-get install -y mariadb-server php8.2-mysqlnd-mysqli
systemctl enable --now mysqld
mariadb -u root -e "CREATE DATABASE ${HQ_DB_NAME}; CREATE USER '${HQ_DB_USER}'@'localhost' IDENTIFIED BY '${HQ_DB_PASS}'; GRANT ALL PRIVILEGES ON ${HQ_DB_NAME}.* TO '${HQ_DB_USER}'@'localhost'; FLUSH PRIVILEGES;"
mariadb -u root ${HQ_DB_NAME} < /mnt/iso/web/dump.sql
EOF
                            ;;
                    esac
                    cat >> "$hfile" <<EOF
cp -r /mnt/iso/web/* /var/www/html/
vim /var/www/html/index.php
vim /etc/httpd2/conf/ports-available/http.conf
systemctl enable --now httpd2
EOF
                    ;;
                BR-SRV)
                    cat >> "$hfile" <<EOF
samba-tool domain passwordsettings set --min-pwd-length=8 --account-lockout-threshold=5
samba-tool group add $BR_GROUP
samba-tool user create ${BR_USER_PREFIX}1
samba-tool group addmembers $BR_GROUP ${BR_USER_PREFIX}1
apt-get update
apt-get install -y chrony docker-engine docker-compose-v2 ansible sshpass
vim /etc/chrony.conf
systemctl enable --now chronyd
mount -o ro $BR_ISO_PATH /mnt/iso
systemctl enable --now docker
mkdir -p /root/testapp
cp -a /mnt/iso/docker/* /root/testapp/
cd /root/testapp && docker compose up -d
ssh-keygen -t ed25519 -f /root/.ssh/ansible -N ""
vim /etc/ansible/ansible.cfg
vim /etc/ansible/hosts
cd /etc/ansible && ansible all -m ping
EOF
                    ;;
                HQ-CLI)
                    cat >> "$hfile" <<EOF
apt-get update
apt-get install -y chrony nfs-utils rpcbind samba-common-client samba-winbind sssd
vim /etc/chrony.conf
systemctl enable --now chronyd rpcbind
mkdir -p $CLI_NFS_LOC_DIR
vim /etc/fstab
mount -a
net ads join -U $CLI_ADMIN_USER
control sudo public
visudo -f /etc/sudoers.d/hq_restricted
id ${CLI_SUDO_GROUP}user1
EOF
                    ;;
            esac
        done
    } >/dev/null 2>&1

    history -c 2>/dev/null || true
    history -r "$HOME/.bash_history" 2>/dev/null || true
    unset HISTFILE

    sync
    echo ""
    echo "[$MACHINE] Finished (auto-reboot disabled). Run 'reboot' manually when ready."
    [ "${#FAILED_TASKS[@]}" -gt 0 ] && return 1 || return 0
}

mod2_main "$@"#!/bin/bash
# ALT Linux Module 2 Automated Configuration Script (Full Unabridged Version)
# Recommended usage: source <(curl -sL <url>)

mod2_main() {
    set -u
    set +m
    trap 'set +u' RETURN

    if [ "$EUID" -ne 0 ]; then
        echo "Error: root privileges are required (run 'su -' first)."
        return 1 2>/dev/null || exit 1
    fi

    # --- Read-Only Local Inspection & Network Math Helpers ---
    ip_to_int() {
        local o1 o2 o3 o4
        IFS=. read -r o1 o2 o3 o4 <<< "$1"
        echo $(( (o1 << 24) + (o2 << 16) + (o3 << 8) + o4 ))
    }

    int_to_ip() {
        local n="$1"
        printf "%d.%d.%d.%d" \
            $(( (n >> 24) & 255 )) \
            $(( (n >> 16) & 255 )) \
            $(( (n >> 8) & 255 )) \
            $(( n & 255 ))
    }

    prefix_to_mask_int() {
        local prefix="$1"
        if [ "$prefix" -le 0 ]; then
            echo 0
        elif [ "$prefix" -ge 32 ]; then
            echo 4294967295
        else
            echo $(( (0xFFFFFFFF << (32 - prefix)) & 0xFFFFFFFF ))
        fi
    }

    calc_net() {
        local ip_mask="$1"
        local ip="${ip_mask%/*}"
        local prefix="${ip_mask#*/}"
        if ! [[ "$prefix" =~ ^[0-9]+$ ]] || [ "$prefix" -lt 0 ] || [ "$prefix" -gt 32 ]; then
            echo "$ip_mask"
            return
        fi
        local ip_int mask_int net_int
        ip_int=$(ip_to_int "$ip")
        mask_int=$(prefix_to_mask_int "$prefix")
        net_int=$(( ip_int & mask_int ))
        printf "%s/%d\n" "$(int_to_ip "$net_int")" "$prefix"
    }

    find_iface_by_net() {
        local target_net="$1" line ifn cidr net
        [ -n "$target_net" ] || return 1
        while read -r line; do
            [ -n "$line" ] || continue
            ifn="${line%% *}"
            cidr="${line##* }"
            net="$(calc_net "$cidr")"
            if [ "$net" = "$target_net" ]; then
                echo "$ifn"
                return 0
            fi
        done < <(ip -o -4 addr show scope global 2>/dev/null | awk '{print $2, $4}')
        return 1
    }

    describe_peer_link() {
        local peer_role="$1" def_cidr="$2"
        local p_ip="${def_cidr%/*}"
        local p_net
        p_net="$(calc_net "$def_cidr")"

        local dir_if=""
        dir_if="$(find_iface_by_net "$p_net" || true)"
        if [ -n "$dir_if" ]; then
            echo "direct on ${dir_if}"
            return 0
        fi

        local r_line=""
        r_line="$(ip -4 route show "$p_net" 2>/dev/null | head -n 1 || true)"
        [ -z "$r_line" ] && r_line="$(ip -4 route get "$p_ip" 2>/dev/null | head -n 1 || true)"
        if grep -qiE 'proto (ospf|zebra|bird|frr)' <<< "$r_line"; then
            echo "linked via OSPF"
            return 0
        fi

        if [ "$HAS_BR_FW" = "y" ]; then
            case "${MACHINE}->${peer_role}" in
                "ISP->HQ-RTR"|"ISP->BR-RTR"|"HQ-RTR->ISP"|"BR-RTR->ISP")
                    echo "direct WAN link" ;;
                "ISP->BR-FW"|"ISP->BR-SRV")
                    echo "linked via BR-RTR / OSPF" ;;
                "ISP->HQ-SRV"|"ISP->HQ-CLI")
                    echo "linked via HQ-RTR / OSPF" ;;
                "HQ-RTR->HQ-SRV"|"HQ-RTR->HQ-CLI")
                    echo "direct / VLAN" ;;
                "HQ-RTR->BR-RTR")
                    echo "linked via ISP" ;;
                "HQ-RTR->BR-FW"|"HQ-RTR->BR-SRV")
                    echo "linked via ISP -> BR-RTR / OSPF" ;;
                "BR-RTR->BR-FW"|"BR-RTR->BR-SRV")
                    echo "linked via OSPF" ;;
                "BR-RTR->HQ-RTR")
                    echo "linked via ISP" ;;
                "BR-RTR->HQ-SRV"|"BR-RTR->HQ-CLI")
                    echo "linked via ISP -> HQ-RTR / OSPF" ;;
                "HQ-SRV->HQ-RTR"|"HQ-CLI->HQ-RTR"|"HQ-SRV->HQ-CLI"|"HQ-CLI->HQ-SRV")
                    echo "linked via HQ-RTR / VLAN" ;;
                "HQ-SRV->ISP"|"HQ-CLI->ISP")
                    echo "linked via HQ-RTR" ;;
                "HQ-SRV->BR-RTR"|"HQ-SRV->BR-FW"|"HQ-SRV->BR-SRV"|"HQ-CLI->BR-RTR"|"HQ-CLI->BR-FW"|"HQ-CLI->BR-SRV")
                    echo "linked via HQ-RTR -> ISP -> BR-RTR / OSPF" ;;
                "BR-SRV->BR-RTR"|"BR-SRV->BR-FW")
                    echo "linked via OSPF" ;;
                "BR-SRV->ISP")
                    echo "linked via BR-RTR" ;;
                "BR-SRV->HQ-RTR"|"BR-SRV->HQ-SRV"|"BR-SRV->HQ-CLI")
                    echo "linked via BR-RTR -> ISP -> HQ-RTR / OSPF" ;;
                *)
                    echo "routed" ;;
            esac
        else
            case "${MACHINE}->${peer_role}" in
                "ISP->HQ-RTR"|"ISP->BR-RTR"|"HQ-RTR->ISP"|"BR-RTR->ISP")
                    echo "direct WAN link" ;;
                "ISP->BR-SRV")
                    echo "linked via BR-RTR" ;;
                "ISP->HQ-SRV"|"ISP->HQ-CLI")
                    echo "linked via HQ-RTR" ;;
                "HQ-RTR->HQ-SRV"|"HQ-RTR->HQ-CLI"|"BR-RTR->BR-SRV")
                    echo "direct / VLAN" ;;
                "HQ-RTR->BR-RTR"|"BR-RTR->HQ-RTR")
                    echo "linked via ISP" ;;
                "HQ-RTR->BR-SRV")
                    echo "linked via ISP -> BR-RTR" ;;
                "BR-RTR->HQ-SRV"|"BR-RTR->HQ-CLI")
                    echo "linked via ISP -> HQ-RTR" ;;
                "HQ-SRV->HQ-RTR"|"HQ-CLI->HQ-RTR"|"HQ-SRV->HQ-CLI"|"HQ-CLI->HQ-SRV")
                    echo "linked via HQ-RTR / VLAN" ;;
                "HQ-SRV->ISP"|"HQ-CLI->ISP")
                    echo "linked via HQ-RTR" ;;
                "HQ-SRV->BR-RTR"|"HQ-SRV->BR-SRV"|"HQ-CLI->BR-RTR"|"HQ-CLI->BR-SRV")
                    echo "linked via HQ-RTR -> ISP -> BR-RTR" ;;
                "BR-SRV->BR-RTR")
                    echo "direct / VLAN" ;;
                "BR-SRV->ISP")
                    echo "linked via BR-RTR" ;;
                "BR-SRV->HQ-RTR"|"BR-SRV->HQ-SRV"|"BR-SRV->HQ-CLI")
                    echo "linked via BR-RTR -> ISP -> HQ-RTR" ;;
                *)
                    echo "routed" ;;
            esac
        fi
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

    validate_port() {
        [[ "$1" =~ ^[0-9]+$ ]] && [ "$((10#$1))" -ge 1 ] && [ "$((10#$1))" -le 65535 ]
    }

    validate_domain() {
        [ "${#1}" -le 253 ] && [[ "$1" =~ ^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?(\.[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?)+$ ]]
    }

    ask() {
        local p="$1" d="$2" v=""
        if [ -n "$d" ]; then
            read -r -p "$p [$d]: " v
            echo "${v:-$d}"
        else
            while true; do
                read -r -p "$p: " v
                [ -n "$v" ] && { echo "$v"; return 0; }
            done
        fi
    }

    ask_secret() {
        local p="$1" d="$2" v=""
        if [ -n "$d" ]; then
            read -r -s -p "$p [$d]: " v
            echo "" >&2
            echo "${v:-$d}"
        else
            while true; do
                read -r -s -p "$p: " v
                echo "" >&2
                [ -n "$v" ] && { echo "$v"; return 0; }
            done
        fi
    }

    ask_yn() {
        local p="$1" d="$2" v=""
        while true; do
            read -r -p "$p [$d]: " v
            v="${v:-$d}"
            case "${v,,}" in
                y|yes|д|да) echo "y"; return 0 ;;
                n|no|н|нет)  echo "n"; return 0 ;;
            esac
        done
    }

    ask_cidr() {
        local p="$1" d="$2" v=""
        while true; do
            v="$(ask "$p" "$d")"
            validate_cidr "$v" && { echo "$v"; return 0; }
            echo "Invalid IP/CIDR format (example: 192.168.10.2/27)." >&2
        done
    }

    ask_port() {
        local p="$1" d="$2" v=""
        while true; do
            v="$(ask "$p" "$d")"
            validate_port "$v" && { echo "$v"; return 0; }
            echo "Invalid port number (1-65535)." >&2
        done
    }

    ask_domain() {
        local p="$1" d="$2" v=""
        while true; do
            v="$(ask "$p" "$d")"
            validate_domain "$v" && { echo "$v"; return 0; }
            echo "Invalid domain name (example: au-team.irpo)." >&2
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
            echo "Enter an integer between $min_v and $max_v." >&2
        done
    }

    ask_raid_level() {
        local d="$1" v=""
        while true; do
            v="$(ask "raid level" "$d")"
            case "$v" in
                0|1|5|6|10) echo "$v"; return 0 ;;
                *) echo "Supported RAID levels: 0, 1, 5, 6, 10." >&2 ;;
            esac
        done
    }

    ask_raid_disks() {
        local d="$1" v=""
        while true; do
            v="$(ask "disks (at least 2, e.g. sdb,sdc)" "$d")"
            local -a raw_arr=() valid_arr=()
            local item
            IFS=',' read -ra raw_arr <<< "$v"
            for item in "${raw_arr[@]+"${raw_arr[@]}"}"; do
                item="${item//[[:space:]]/}"
                [ -z "$item" ] && continue
                [[ "$item" != /dev/* ]] && item="/dev/${item}"
                [ -b "$item" ] && valid_arr+=("$item")
            done
            if [ "${#valid_arr[@]}" -ge 2 ]; then
                echo "$v"
                return 0
            fi
            echo "Need at least 2 valid block devices (found ${#valid_arr[@]} in '$v')." >&2
        done
    }

    detect_free_disks() {
        local excluded=" " mnt src base_disk md_dev slave disk
        for mnt in / /boot /boot/efi; do
            src="$(findmnt -no SOURCE "$mnt" 2>/dev/null || true)"
            [ -n "$src" ] || continue
            while read -r base_disk; do
                [ -n "$base_disk" ] && excluded+="${base_disk} "
            done < <(lsblk -s -no NAME,TYPE "$src" 2>/dev/null | awk '$2=="disk"{print $1}')
        done

        local -a md0_slaves=()
        for slave in /sys/block/md0/slaves/*; do
            [ -e "$slave" ] || continue
            while read -r base_disk; do
                [ -n "$base_disk" ] && [[ "$excluded" != *" ${base_disk} "* ]] && md0_slaves+=("$base_disk")
            done < <(lsblk -s -no NAME,TYPE "/dev/$(basename "$slave")" 2>/dev/null | awk '$2=="disk"{print $1}')
        done

        if command -v mdadm >/dev/null 2>&1; then
            while read -r md_dev; do
                [ -n "$md_dev" ] || continue
                [ "$md_dev" = "/dev/md0" ] && continue
                while read -r base_disk; do
                    [ -n "$base_disk" ] && excluded+="${base_disk} "
                done < <(lsblk -s -no NAME,TYPE "$md_dev" 2>/dev/null | awk '$2=="disk"{print $1}')
            done < <(mdadm --detail --scan 2>/dev/null | awk '/^ARRAY/{print $2}')
        fi
        for slave in /sys/block/md*/slaves/*; do
            [ -e "$slave" ] || continue
            [[ "$slave" == /sys/block/md0/slaves/* ]] && continue
            while read -r base_disk; do
                [ -n "$base_disk" ] && excluded+="${base_disk} "
            done < <(lsblk -s -no NAME,TYPE "/dev/$(basename "$slave")" 2>/dev/null | awk '$2=="disk"{print $1}')
        done

        local -a free_list=()
        while read -r disk; do
            [ -n "$disk" ] || continue
            [[ "$excluded" == *" ${disk} "* ]] && continue
            grep -q "/dev/${disk}" /proc/swaps 2>/dev/null && continue
            local busy=0 lt lf lm
            while read -r _ lt lf lm; do
                case "$lt" in crypt|lvm|linear|multipath) busy=1; break ;; esac
                case "$lf" in swap|crypto_LUKS|LVM2_member) busy=1; break ;; esac
                if [ "$lt" = "raid0" ] || [ "$lt" = "raid1" ] || [ "$lt" = "raid5" ] || [ "$lt" = "raid6" ] || [ "$lt" = "raid10" ]; then
                    [ -n "${lm:-}" ] && [ "$lm" != "/raid" ] && { busy=1; break; }
                elif [ -n "${lm:-}" ]; then
                    busy=1; break
                fi
            done < <(lsblk -nr -o NAME,TYPE,FSTYPE,MOUNTPOINTS "/dev/${disk}" 2>/dev/null)
            [ "$busy" -eq 0 ] && free_list+=("$disk")
        done < <(lsblk -dn -o NAME,TYPE 2>/dev/null | awk '$2=="disk"{print $1}')

        if [ "${#free_list[@]}" -ge 2 ]; then
            printf '%s\n' "${free_list[@]}"
        elif [ "${#md0_slaves[@]}" -ge 2 ]; then
            printf '%s\n' "${md0_slaves[@]}"
        else
            printf '%s\n' "${free_list[@]+"${free_list[@]}"}"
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
                best_sr="$sr"
                best_size="$sz"
            fi
        done
        if [ -n "$best_sr" ]; then
            echo "$best_sr"
        elif mountpoint -q /mnt/iso 2>/dev/null; then
            echo "/mnt/iso"
        else
            echo "/dev/sr0"
        fi
    }

    # Read-only DBMS detector for HQ-SRV (inspects ISO files and local services/packages)
    probe_hq_srv_dbms() {
        local iso_src="${1:-$SCAN_ISO}"
        local det_type="" det_reason=""
        local probe_dir="" did_mount=0

        if [ -d "$iso_src" ]; then
            probe_dir="$iso_src"
        elif [ -b "$iso_src" ] || [ -f "$iso_src" ]; then
            probe_dir="$(mktemp -d /tmp/.mod2_dbprobe_XXXXXX)"
            if [ -b "$iso_src" ] && mount -o ro "$iso_src" "$probe_dir" >/dev/null 2>&1; then
                did_mount=1
            elif [ -f "$iso_src" ] && mount -o loop,ro "$iso_src" "$probe_dir" >/dev/null 2>&1; then
                did_mount=1
            fi
        fi

        if [ -n "$probe_dir" ] && [ -d "$probe_dir" ]; then
            local p_php p_sql
            p_php="$(find "$probe_dir" -maxdepth 6 -type f \( -iname 'index.php' -o -iname '*.php' \) 2>/dev/null | head -n 5 || true)"
            p_sql="$(find "$probe_dir" -maxdepth 6 -type f \( -iname '*.sql' -o -iname '*.sq*' \) 2>/dev/null | head -n 3 || true)"

            if [ -n "$p_php" ]; then
                if grep -qiE 'pg_connect|pgsql:|PDO::PGSQL|postgresql|postgres|5432' $p_php 2>/dev/null; then
                    det_type="postgresql"
                    det_reason="found PostgreSQL/pgsql driver in ISO PHP files"
                elif grep -qiE 'SQLite3|sqlite:|pdo_sqlite|\.sqlite\b' $p_php 2>/dev/null; then
                    det_type="sqlite"
                    det_reason="found SQLite driver in ISO PHP files"
                elif grep -qiE 'mariadb' $p_php 2>/dev/null; then
                    det_type="mariadb"
                    det_reason="found MariaDB reference in ISO PHP files"
                elif grep -qiE 'mysqli|mysql:|pdo_mysql' $p_php 2>/dev/null; then
                    det_type="mariadb"
                    det_reason="found mysqli/MySQL driver in ISO PHP files (MariaDB default)"
                fi
            fi

            if [ -n "$p_sql" ]; then
                if grep -qiE 'PostgreSQL database dump|pg_dump|SET statement_timeout|nextval\(|COPY public\.' $p_sql 2>/dev/null; then
                    det_type="postgresql"
                    det_reason="found PostgreSQL dump syntax in ISO .sql file"
                elif grep -qiE 'SQLite format 3|PRAGMA foreign_keys|AUTOINCREMENT' $p_sql 2>/dev/null; then
                    det_type="sqlite"
                    det_reason="found SQLite dump syntax in ISO .sql file"
                elif grep -qiE 'MariaDB dump' $p_sql 2>/dev/null; then
                    det_type="mariadb"
                    det_reason="found MariaDB dump header in ISO .sql file"
                elif grep -qiE 'MySQL dump' $p_sql 2>/dev/null && [ -z "$det_type" ]; then
                    det_type="mysql"
                    det_reason="found MySQL dump header in ISO .sql file"
                fi
            fi
        fi

        if [ "$did_mount" -eq 1 ]; then
            umount "$probe_dir" >/dev/null 2>&1 || true
        fi
        if [ -n "$probe_dir" ] && [[ "$probe_dir" == /tmp/.mod2_dbprobe_* ]]; then
            rmdir "$probe_dir" >/dev/null 2>&1 || true
        fi

        if [ -z "$det_type" ]; then
            if systemctl is-active --quiet postgresql 2>/dev/null || rpm -qa 2>/dev/null | grep -qiE '^postgresql[0-9]*-server'; then
                det_type="postgresql"
                det_reason="PostgreSQL server already installed/active locally"
            elif rpm -qa 2>/dev/null | grep -qiE '^MySQL-server|^mysql-server'; then
                det_type="mysql"
                det_reason="MySQL server package installed locally"
            elif systemctl is-active --quiet mysqld 2>/dev/null || systemctl is-active --quiet mariadb 2>/dev/null || rpm -q mariadb-server >/dev/null 2>&1; then
                det_type="mariadb"
                det_reason="MariaDB server installed/active locally (default)"
            else
                det_type="mariadb"
                det_reason="default ALT Linux DBMS (MySQL-compatible)"
            fi
        fi

        HQ_DETECTED_DBMS="$det_type"
        HQ_DETECTED_DBMS_REASON="$det_reason"
    }

    # --- Hostname & Domain-Based Role Detection (Read-Only) ---
    local DETECTED_ROLE="" DETECTED_DOMAIN=""
    local -a HOST_CANDIDATES=() DOMAIN_CANDIDATES=()
    local hc_item dc_item w

    for hc_item in \
        "$(hostname -f 2>/dev/null || true)" \
        "$(hostname 2>/dev/null || true)" \
        "$(cat /etc/hostname 2>/dev/null || true)" \
        "$(awk -F= '/^[[:space:]]*HOSTNAME=/{gsub(/["\x27[:space:]]/,"",$2); print $2}' /etc/sysconfig/network 2>/dev/null || true)" \
        "$(awk '!/^[[:space:]]*#/ && $1 !~ /^127\./ && $1 !~ /^:/ && NF>=2 {for(i=2;i<=NF;i++) print $i}' /etc/hosts 2>/dev/null || true)"; do
        for w in $hc_item; do
            [ -n "$w" ] && HOST_CANDIDATES+=("$w")
        done
    done

    for hc_item in "${HOST_CANDIDATES[@]+"${HOST_CANDIDATES[@]}"}"; do
        case "${hc_item,,}" in
            *br-fw*|*br_fw*)      [ -z "$DETECTED_ROLE" ] && DETECTED_ROLE="BR-FW" ;;
            *isp*)                [ -z "$DETECTED_ROLE" ] && DETECTED_ROLE="ISP" ;;
            *hq-rtr*|*hq_rtr*)    [ -z "$DETECTED_ROLE" ] && DETECTED_ROLE="HQ-RTR" ;;
            *br-rtr*|*br_rtr*)    [ -z "$DETECTED_ROLE" ] && DETECTED_ROLE="BR-RTR" ;;
            *hq-srv*|*hq_srv*)    [ -z "$DETECTED_ROLE" ] && DETECTED_ROLE="HQ-SRV" ;;
            *br-srv*|*br_srv*)    [ -z "$DETECTED_ROLE" ] && DETECTED_ROLE="BR-SRV" ;;
            *hq-cli*|*hq_cli*)    [ -z "$DETECTED_ROLE" ] && DETECTED_ROLE="HQ-CLI" ;;
        esac
        if [[ "$hc_item" == *.* ]]; then
            dc_item="${hc_item#*.}"
            [[ "${dc_item,,}" != "localdomain" ]] && validate_domain "$dc_item" && DOMAIN_CANDIDATES+=("${dc_item,,}")
        fi
    done

    for dc_item in \
        "$(dnsdomainname 2>/dev/null || true)" \
        "$(awk '/^[[:space:]]*(search|domain)[[:space:]]+/{for(i=2;i<=NF;i++) print $i}' /etc/resolv.conf 2>/dev/null || true)" \
        "$(awk -F= '/^[[:space:]]*default_realm[[:space:]]*=/{gsub(/[[:space:]]/,"",$2); print tolower($2)}' /etc/krb5.conf 2>/dev/null || true)" \
        "$(awk -F= '/^[[:space:]]*realm[[:space:]]*=/{gsub(/[[:space:]]/,"",$2); print tolower($2)}' /etc/samba/smb.conf 2>/dev/null || true)"; do
        for w in $dc_item; do
            [[ "${w,,}" != "localdomain" ]] && validate_domain "$w" && DOMAIN_CANDIDATES+=("${w,,}")
        done
    done
    if [ -d /etc/bind/zone ]; then
        local zbn
        while read -r zbn; do
            zbn="$(basename "$zbn")"
            [[ "$zbn" == *.* ]] && validate_domain "$zbn" && DOMAIN_CANDIDATES+=("${zbn,,}")
        done < <(find /etc/bind/zone -maxdepth 1 -type f 2>/dev/null)
    fi

    for dc_item in "${DOMAIN_CANDIDATES[@]+"${DOMAIN_CANDIDATES[@]}"}"; do
        if [ -n "$dc_item" ]; then
            DETECTED_DOMAIN="$dc_item"
            break
        fi
    done
    [ -n "$DETECTED_DOMAIN" ] || DETECTED_DOMAIN="au-team.irpo"

    if [ -z "$DETECTED_ROLE" ]; then
        local global_if_cnt
        global_if_cnt="$(ip -o -4 addr show scope global 2>/dev/null | awk '{print $2}' | sort -u | wc -l || echo 0)"
        if [ -f /var/lib/samba/private/sam.ldb ]; then
            DETECTED_ROLE="BR-SRV"
        elif [ -d /etc/bind/zone ] && [ -n "$(find /etc/bind/zone -maxdepth 1 -type f 2>/dev/null)" ]; then
            DETECTED_ROLE="HQ-SRV"
        elif [ -f /etc/sssd/sssd.conf ] || net ads testjoin >/dev/null 2>&1; then
            DETECTED_ROLE="HQ-CLI"
        elif ip -o -4 addr show scope global 2>/dev/null | grep -q '192\.168\.30\.'; then
            DETECTED_ROLE="BR-FW"
        elif [ "${global_if_cnt:-0}" -ge 3 ]; then
            DETECTED_ROLE="ISP"
        elif [ "$(cat /proc/sys/net/ipv4/ip_forward 2>/dev/null || echo 0)" = "1" ]; then
            if ip -o -4 addr show scope global 2>/dev/null | grep -q '192\.168\.100\.'; then
                DETECTED_ROLE="HQ-RTR"
            elif ip -o -4 addr show scope global 2>/dev/null | grep -q '192\.168\.0\.'; then
                DETECTED_ROLE="BR-RTR"
            fi
        fi
    fi

    # --- Immediate Exit for BR-FW (No Changes, No Reboot) ---
    if [ "$DETECTED_ROLE" = "BR-FW" ]; then
        echo "[BR-FW] Обнаружена роль BR-FW ($(hostname -f 2>/dev/null || hostname))."
        echo "[BR-FW] По заданию на этой машине настраивать нечего. Изменения не вносились, перезагрузка не требуется."
        return 0
    fi

    # --- Stage 1: Pre-Flight Local Scan & Short Guide (Read-Only) ---
    local SCAN_HOST SCAN_GW SCAN_DNS SCAN_IFACE="" SCAN_DISK="" SCAN_ISO
    SCAN_HOST="$(hostname -f 2>/dev/null || hostname)"
    [[ "$SCAN_HOST" != *.* ]] && [ -n "$DETECTED_DOMAIN" ] && SCAN_HOST="${SCAN_HOST}.${DETECTED_DOMAIN}"
    SCAN_GW="$(ip -4 route show default 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="via") {print $(i+1); exit}}')"
    [ -n "$SCAN_GW" ] || SCAN_GW="none"
    SCAN_DNS="$(awk '/^nameserver[[:space:]]+/{printf "%s%s", (c++?", ":""), $2}' /etc/resolv.conf 2>/dev/null || true)"
    [ -n "$SCAN_DNS" ] || SCAN_DNS="none"

    local if_line if_name if_cidr
    while read -r if_line; do
        [ -n "$if_line" ] || continue
        if_name="${if_line%% *}"
        if_cidr="${if_line##* }"
        [ -n "$SCAN_IFACE" ] && SCAN_IFACE+=", "
        SCAN_IFACE+="${if_name}: ${if_cidr}"
    done < <(ip -o -4 addr show scope global 2>/dev/null | awk '{print $2, $4}')
    [ -n "$SCAN_IFACE" ] || SCAN_IFACE="none"

    local -a FREE_DISKS_ARR=()
    mapfile -t FREE_DISKS_ARR < <(detect_free_disks)
    local d_name d_size d_tag fd_item
    while read -r d_name d_size; do
        [ -n "$d_name" ] || continue
        d_tag=""
        for fd_item in "${FREE_DISKS_ARR[@]+"${FREE_DISKS_ARR[@]}"}"; do
            if [ "$fd_item" = "$d_name" ]; then
                d_tag=" [free]"
                break
            fi
        done
        [ -n "$SCAN_DISK" ] && SCAN_DISK+=", "
        SCAN_DISK+="${d_name}(${d_size})${d_tag}"
    done < <(lsblk -dn -o NAME,SIZE,TYPE 2>/dev/null | awk '$3=="disk"{print $1, $2}')
    [ -n "$SCAN_DISK" ] || SCAN_DISK="none"

    SCAN_ISO="$(detect_iso_device)"

    echo "--- LOCAL INFO ---"
    echo "HOST: ${SCAN_HOST} | DOMAIN: ${DETECTED_DOMAIN} | GW: ${SCAN_GW} | DNS: ${SCAN_DNS}"
    echo "IFACE: ${SCAN_IFACE}"
    echo "DISK: ${SCAN_DISK} | ISO: ${SCAN_ISO}"
    echo ""
    echo "--- GUIDE & ORDER ---"
    echo "1. Run order: ISP (finish) -> HQ-RTR & BR-RTR -> HQ-SRV & HQ-CLI -> BR-SRV (only after SSH users exist!)."
    echo "2. Press [Enter] to accept [default]. Local IP is auto-detected; peer IPs use IP/CIDR."
    echo "3. No automatic reboot at the end — reboot manually when ready."
    echo ""

    # --- Stage 2: Upfront Interactive Questionnaire (No System Changes Yet) ---
    local MACHINE=""
    echo "Select target machine role:"
    echo "  1) ISP      2) HQ-RTR   3) BR-RTR"
    echo "  4) HQ-SRV   5) BR-SRV   6) HQ-CLI"
    echo "  7) BR-FW (skip - nothing to configure)"
    while [ -z "$MACHINE" ]; do
        local choice=""
        if [ -n "$DETECTED_ROLE" ]; then
            read -r -p "Role [1-7 or name] [$DETECTED_ROLE]: " choice
            choice="${choice:-$DETECTED_ROLE}"
        else
            read -r -p "Role [1-7 or name]: " choice
        fi
        case "${choice^^}" in
            1|ISP)    MACHINE="ISP" ;;
            2|HQ-RTR) MACHINE="HQ-RTR" ;;
            3|BR-RTR) MACHINE="BR-RTR" ;;
            4|HQ-SRV) MACHINE="HQ-SRV" ;;
            5|BR-SRV) MACHINE="BR-SRV" ;;
            6|HQ-CLI) MACHINE="HQ-CLI" ;;
            7|BR-FW)  MACHINE="BR-FW" ;;
        esac
    done

    if [ "$MACHINE" = "BR-FW" ]; then
        echo "[BR-FW] По заданию на этой машине настраивать нечего. Изменения не вносились, перезагрузка не требуется."
        return 0
    fi

    local HAS_BR_FW="y"
    HAS_BR_FW=$(ask_yn "br-fw machine present in topology? (y/n)" "y")

    local DOMAIN="$DETECTED_DOMAIN"
    local AD_REALM="${DOMAIN^^}"
    local AD_WORKGROUP="${AD_REALM%%.*}"

    local DEF_WAN_IF="ens19"
    local det_def_if
    det_def_if="$(ip -4 route show default 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="dev") {print $(i+1); exit}}' || true)"
    [ -n "$det_def_if" ] && DEF_WAN_IF="$det_def_if"

    local HQ_RTR_WAN_IF="$DEF_WAN_IF" HQ_RTR_CLI_IF=""
    local BR_RTR_WAN_IF="$DEF_WAN_IF"

    if [ "$MACHINE" = "HQ-RTR" ]; then
        echo ""
        HQ_RTR_WAN_IF=$(ask "wan iface" "$DEF_WAN_IF")
    elif [ "$MACHINE" = "BR-RTR" ]; then
        echo ""
        BR_RTR_WAN_IF=$(ask "wan iface" "$DEF_WAN_IF")
    fi

    # Auto-detect local machine's own IP/CIDR(s)
    local LOCAL_PRIMARY_CIDR=""
    LOCAL_PRIMARY_CIDR="$(ip -o -4 addr show scope global 2>/dev/null | awk '{print $4; exit}' || true)"

    local -a ISP_LOCAL_CIDRS=()
    mapfile -t ISP_LOCAL_CIDRS < <(ip -o -4 addr show scope global 2>/dev/null | awk '{print $4}')

    local ISP_CIDR="172.16.1.1/28"
    local HQ_RTR_WAN_CIDR="172.16.1.2/28"
    local BR_RTR_WAN_CIDR="172.16.2.2/28"
    local BR_FW_CIDR="192.168.30.2/30"
    local HQ_SRV_CIDR="192.168.100.2/27"
    local BR_SRV_CIDR="192.168.0.2/28"
    local HQ_CLI_CIDR="192.168.200.2/28"

    local SELF_NET_AUTO=""
    case "$MACHINE" in
        ISP)
            local c_item
            for c_item in "${ISP_LOCAL_CIDRS[@]+"${ISP_LOCAL_CIDRS[@]}"}"; do
                if [[ "$c_item" == 172.16.1.* ]]; then
                    ISP_CIDR="$c_item"
                    break
                fi
            done
            if [[ "$ISP_CIDR" != 172.16.1.* ]] && [ "${#ISP_LOCAL_CIDRS[@]}" -gt 0 ]; then
                ISP_CIDR="${ISP_LOCAL_CIDRS[0]}"
            fi
            SELF_NET_AUTO="auto (${ISP_LOCAL_CIDRS[*]:-$ISP_CIDR})"
            ;;
        HQ-RTR)
            local wan_c
            wan_c="$(ip -o -4 addr show dev "$HQ_RTR_WAN_IF" scope global 2>/dev/null | awk '{print $4; exit}' || true)"
            [ -n "$wan_c" ] && validate_cidr "$wan_c" && HQ_RTR_WAN_CIDR="$wan_c"
            SELF_NET_AUTO="$HQ_RTR_WAN_CIDR (auto from $HQ_RTR_WAN_IF)"
            ;;
        BR-RTR)
            local wan_c
            wan_c="$(ip -o -4 addr show dev "$BR_RTR_WAN_IF" scope global 2>/dev/null | awk '{print $4; exit}' || true)"
            [ -n "$wan_c" ] && validate_cidr "$wan_c" && BR_RTR_WAN_CIDR="$wan_c"
            SELF_NET_AUTO="$BR_RTR_WAN_CIDR (auto from $BR_RTR_WAN_IF)"
            ;;
        HQ-SRV)
            [ -n "$LOCAL_PRIMARY_CIDR" ] && validate_cidr "$LOCAL_PRIMARY_CIDR" && HQ_SRV_CIDR="$LOCAL_PRIMARY_CIDR"
            SELF_NET_AUTO="$HQ_SRV_CIDR (auto)"
            ;;
        BR-SRV)
            [ -n "$LOCAL_PRIMARY_CIDR" ] && validate_cidr "$LOCAL_PRIMARY_CIDR" && BR_SRV_CIDR="$LOCAL_PRIMARY_CIDR"
            SELF_NET_AUTO="$BR_SRV_CIDR (auto)"
            ;;
        HQ-CLI)
            [ -n "$LOCAL_PRIMARY_CIDR" ] && validate_cidr "$LOCAL_PRIMARY_CIDR" && HQ_CLI_CIDR="$LOCAL_PRIMARY_CIDR"
            SELF_NET_AUTO="$HQ_CLI_CIDR (auto)"
            ;;
    esac

    echo ""
    echo "--- Network Map (Local: $SELF_NET_AUTO | br-fw: $HAS_BR_FW) ---"
    [ "$MACHINE" != "ISP" ]    && ISP_CIDR=$(ask_cidr "isp ip/mask ($(describe_peer_link ISP "$ISP_CIDR"))" "$ISP_CIDR")
    [ "$MACHINE" != "HQ-RTR" ] && HQ_RTR_WAN_CIDR=$(ask_cidr "hq-rtr wan ip/mask ($(describe_peer_link HQ-RTR "$HQ_RTR_WAN_CIDR"))" "$HQ_RTR_WAN_CIDR")
    [ "$MACHINE" != "BR-RTR" ] && BR_RTR_WAN_CIDR=$(ask_cidr "br-rtr wan ip/mask ($(describe_peer_link BR-RTR "$BR_RTR_WAN_CIDR"))" "$BR_RTR_WAN_CIDR")
    if [ "$HAS_BR_FW" = "y" ]; then
        BR_FW_CIDR=$(ask_cidr "br-fw ip/mask ($(describe_peer_link BR-FW "$BR_FW_CIDR"))" "$BR_FW_CIDR")
    fi
    [ "$MACHINE" != "HQ-SRV" ] && HQ_SRV_CIDR=$(ask_cidr "hq-srv ip/mask ($(describe_peer_link HQ-SRV "$HQ_SRV_CIDR"))" "$HQ_SRV_CIDR")
    [ "$MACHINE" != "BR-SRV" ] && BR_SRV_CIDR=$(ask_cidr "br-srv ip/mask ($(describe_peer_link BR-SRV "$BR_SRV_CIDR"))" "$BR_SRV_CIDR")
    [ "$MACHINE" != "HQ-CLI" ] && HQ_CLI_CIDR=$(ask_cidr "hq-cli ip/mask ($(describe_peer_link HQ-CLI "$HQ_CLI_CIDR"))" "$HQ_CLI_CIDR")

    # Derive clean host IPs and network CIDRs automatically
    local ISP_IP="${ISP_CIDR%/*}"
    local HQ_RTR_WAN_IP="${HQ_RTR_WAN_CIDR%/*}"
    local BR_RTR_WAN_IP="${BR_RTR_WAN_CIDR%/*}"
    local BR_FW_IP="${BR_FW_CIDR%/*}"
    local HQ_SRV_IP="${HQ_SRV_CIDR%/*}"
    local BR_SRV_IP="${BR_SRV_CIDR%/*}"
    local HQ_CLI_IP="${HQ_CLI_CIDR%/*}"

    local ISP_NET HQ_RTR_WAN_NET BR_RTR_WAN_NET BR_FW_NET HQ_SRV_NET BR_SRV_NET HQ_CLI_NET
    ISP_NET=$(calc_net "$ISP_CIDR")
    HQ_RTR_WAN_NET=$(calc_net "$HQ_RTR_WAN_CIDR")
    BR_RTR_WAN_NET=$(calc_net "$BR_RTR_WAN_CIDR")
    BR_FW_NET=$(calc_net "$BR_FW_CIDR")
    HQ_SRV_NET=$(calc_net "$HQ_SRV_CIDR")
    BR_SRV_NET=$(calc_net "$BR_SRV_CIDR")
    HQ_CLI_NET=$(calc_net "$HQ_CLI_CIDR")

    # Role-specific variables & defaults (port 8080 everywhere by default)
    local ISP_NTP_UPSTREAM="none" ISP_STRATUM="7" ISP_USE_SITES="y"
    local ISP_WEB_LISTEN_PORT="8080" ISP_WEB_UPSTREAM_PORT="8080" ISP_WEB_LOGIN="WEB" ISP_WEB_PASS="P@ssw0rd"
    local ISP_DOCKER_LISTEN_PORT="8080" ISP_DOCKER_UPSTREAM_PORT="8080"
    local ISP_SSH_USER="net_admin" ISP_SSH_PASS="P@ssw0rd" ISP_SSH_PORT="22"

    local HQ_RTR_WEB_EXT="8080" HQ_RTR_WEB_INT="8080" HQ_RTR_SSH_EXT="2027" HQ_RTR_SSH_INT="2027"
    local HQ_RTR_SSH_USER="net_admin" HQ_RTR_SSH_PASS="P@ssw0rd" HQ_RTR_MGMT_SSH_PORT="22"

    local BR_RTR_DOC_EXT="8080" BR_RTR_DOC_INT="8080" BR_RTR_SSH_EXT="2027" BR_RTR_SSH_INT="2027"
    local BR_RTR_SSH_USER="net_admin" BR_RTR_SSH_PASS="P@ssw0rd" BR_RTR_MGMT_SSH_PORT="22"

    local DEF_DISKS="sdb,sdc"
    if [ "${#FREE_DISKS_ARR[@]}" -ge 2 ]; then
        DEF_DISKS="${FREE_DISKS_ARR[0]},${FREE_DISKS_ARR[1]}"
    fi

    local HQ_RAID_LEVEL="0" HQ_RAID_DISKS="$DEF_DISKS" HQ_RAID_FOLDER="/raid" HQ_NFS_FOLDER="nfs"
    local HQ_ISO_PATH="$SCAN_ISO" HQ_WEB_PORT="8080"
    local HQ_DETECTED_DBMS="mariadb" HQ_DETECTED_DBMS_REASON="default ALT Linux DBMS"
    local HQ_DBMS="mariadb" HQ_DBMS_LABEL="MariaDB"
    local HQ_DB_PORT="3306"
    local HQ_DB_NAME="webdb" HQ_DB_USER="web" HQ_DB_PASS="P@ssw0rd"
    local HQ_SRV_SSH_USER="sshuser" HQ_SRV_SSH_PASS="P@ssw0rd" HQ_SRV_SSH_PORT="2027"

    local BR_DOMAIN="${DOMAIN^^}" BR_ADMIN_PASS="P@ssw0rd"
    local BR_USER_PREFIX="hquser" BR_USER_COUNT="5" BR_USER_PASS="P@ssw0rd" BR_GROUP="hq"
    local BR_ISO_PATH="$SCAN_ISO" BR_DOCKER_PORT="8080"

    # Ansible target credentials on BR-SRV
    local ANS_HQ_SRV_USER="sshuser" ANS_HQ_SRV_PASS="P@ssw0rd" ANS_HQ_SRV_PORT="2027"
    local ANS_HQ_CLI_USER="sshuser" ANS_HQ_CLI_PASS="P@ssw0rd" ANS_HQ_CLI_PORT="22"
    local ANS_HQ_RTR_USER="net_admin" ANS_HQ_RTR_PASS="P@ssw0rd" ANS_HQ_RTR_PORT="22"
    local ANS_BR_RTR_USER="net_admin" ANS_BR_RTR_PASS="P@ssw0rd" ANS_BR_RTR_PORT="22"

    local CLI_DOMAIN="$DOMAIN" CLI_ADMIN_USER="Administrator" CLI_ADMIN_PASS="P@ssw0rd"
    local CLI_SUDO_GROUP="hq" CLI_SUDO_CMDS="/bin/cat,/bin/grep,/usr/bin/id"
    local CLI_NFS_SRV_DIR="/raid/nfs" CLI_NFS_LOC_DIR="/mnt/nfs"
    local CLI_USE_SITES="y" CLI_INSTALL_BROWSER="y"
    local CLI_SSH_USER="sshuser" CLI_SSH_PASS="P@ssw0rd" CLI_SSH_PORT="22"
    local CLI_DL_URL="https://clck.ru/3XkwNQ"
    local CLI_DL_FALLBACK="https://raw.githubusercontent.com/p-q1/n2/main/%D0%9F%D1%80%D0%BE%D0%B2%D0%B5%D1%80%D0%BA%D0%B0.txt"

    echo ""
    echo "--- Role Parameters ($MACHINE) ---"
    case "$MACHINE" in
        ISP)
            ISP_STRATUM=$(ask_int_range "local chrony stratum" "7" 1 15)
            ISP_NTP_UPSTREAM=$(ask "upstream ntp pool ('none' = pure stratum $ISP_STRATUM)" "none")
            ISP_USE_SITES=$(ask_yn "use sites [y/n]" "y")
            if [ "$ISP_USE_SITES" = "y" ]; then
                ISP_WEB_LISTEN_PORT=$(ask_port "web listen port (on ISP)" "8080")
                ISP_WEB_UPSTREAM_PORT=$(ask_port "web upstream port (to hq-rtr)" "$ISP_WEB_LISTEN_PORT")
                ISP_WEB_LOGIN=$(ask "web login" "WEB")
                ISP_WEB_PASS=$(ask_secret "web password" "P@ssw0rd")
                ISP_DOCKER_LISTEN_PORT=$(ask_port "docker listen port (on ISP)" "8080")
                ISP_DOCKER_UPSTREAM_PORT=$(ask_port "docker upstream port (to br-rtr)" "$ISP_DOCKER_LISTEN_PORT")
            fi
            echo ""
            echo "[!] WARNING: SSH user will be created immediately on ISP after confirmation."
            echo "    Do NOT run BR-SRV until SSH users exist on HQ-SRV, HQ-CLI, HQ-RTR, and BR-RTR!"
            ISP_SSH_USER=$(ask "ansible ssh user (local)" "net_admin")
            ISP_SSH_PASS=$(ask_secret "ansible ssh password (local)" "P@ssw0rd")
            ISP_SSH_PORT=$(ask_port "local sshd port" "22")
            ;;
        HQ-RTR)
            local def_cli_if=""
            def_cli_if="$(find_iface_by_net "$HQ_CLI_NET" || true)"
            if [ -z "$def_cli_if" ]; then
                def_cli_if="$(ip -o -4 addr show scope global 2>/dev/null | awk -v w="$HQ_RTR_WAN_IF" '$2!=w{print $2}' | tail -n 1 || true)"
            fi
            [ -n "$def_cli_if" ] || def_cli_if="ens21"
            HQ_RTR_CLI_IF=$(ask "hq-cli iface" "$def_cli_if")
            HQ_RTR_WEB_EXT=$(ask_port "web ext port" "8080")
            HQ_RTR_WEB_INT=$(ask_port "web int port" "$HQ_RTR_WEB_EXT")
            HQ_RTR_SSH_EXT=$(ask_port "ssh ext port (to hq-srv)" "2027")
            HQ_RTR_SSH_INT=$(ask_port "ssh int port (to hq-srv)" "2027")
            echo ""
            echo "[!] WARNING: SSH user will be created immediately on HQ-RTR after confirmation."
            echo "    Do NOT run BR-SRV until SSH users exist on HQ-SRV, HQ-CLI, HQ-RTR, and BR-RTR!"
            HQ_RTR_SSH_USER=$(ask "ansible ssh user (local)" "net_admin")
            HQ_RTR_SSH_PASS=$(ask_secret "ansible ssh password (local)" "P@ssw0rd")
            HQ_RTR_MGMT_SSH_PORT=$(ask_port "local sshd port" "22")
            ;;
        BR-RTR)
            BR_RTR_DOC_EXT=$(ask_port "docker ext port" "8080")
            BR_RTR_DOC_INT=$(ask_port "docker int port" "$BR_RTR_DOC_EXT")
            BR_RTR_SSH_EXT=$(ask_port "ssh ext port (to br-srv)" "2027")
            BR_RTR_SSH_INT=$(ask_port "ssh int port (to br-srv)" "2027")
            echo ""
            echo "[!] WARNING: SSH user will be created immediately on BR-RTR after confirmation."
            echo "    Do NOT run BR-SRV until SSH users exist on HQ-SRV, HQ-CLI, HQ-RTR, and BR-RTR!"
            BR_RTR_SSH_USER=$(ask "ansible ssh user (local)" "net_admin")
            BR_RTR_SSH_PASS=$(ask_secret "ansible ssh password (local)" "P@ssw0rd")
            BR_RTR_MGMT_SSH_PORT=$(ask_port "local sshd port" "22")
            ;;
        HQ-SRV)
            HQ_RAID_LEVEL=$(ask_raid_level "0")
            HQ_RAID_DISKS=$(ask_raid_disks "$DEF_DISKS")
            HQ_RAID_FOLDER=$(ask "raid folder" "/raid")
            HQ_NFS_FOLDER=$(ask "nfs folder" "nfs")
            HQ_ISO_PATH=$(ask "iso path" "$SCAN_ISO")
            HQ_WEB_PORT=$(ask_port "web port" "8080")

            probe_hq_srv_dbms "$HQ_ISO_PATH"
            local def_db_num="1"
            case "$HQ_DETECTED_DBMS" in
                mariadb)    def_db_num="1" ;;
                postgresql) def_db_num="2" ;;
                mysql)      def_db_num="3" ;;
                sqlite)     def_db_num="4" ;;
                *)          def_db_num="1" ;;
            esac

            echo ""
            echo "Select DBMS for HQ-SRV web database:"
            echo "  [Detected: ${HQ_DETECTED_DBMS^^} — ${HQ_DETECTED_DBMS_REASON}]"
            echo "  1) MariaDB    (default ALT Linux / MySQL-compatible)"
            echo "  2) PostgreSQL (postgres / postgresql-server)"
            echo "  3) MySQL      (MySQL-server / MariaDB drop-in)"
            echo "  4) SQLite     (sqlite3 file database)"
            local db_choice=""
            while true; do
                read -r -p "DBMS [1-4 or name] [$def_db_num]: " db_choice
                db_choice="${db_choice:-$def_db_num}"
                case "${db_choice,,}" in
                    1|mariadb)
                        HQ_DBMS="mariadb"
                        HQ_DBMS_LABEL="MariaDB"
                        HQ_DB_PORT="3306"
                        break
                        ;;
                    2|postgres|postgresql|pgsql)
                        HQ_DBMS="postgresql"
                        HQ_DBMS_LABEL="PostgreSQL"
                        HQ_DB_PORT="5432"
                        break
                        ;;
                    3|mysql)
                        HQ_DBMS="mysql"
                        HQ_DBMS_LABEL="MySQL"
                        HQ_DB_PORT="3306"
                        break
                        ;;
                    4|sqlite|sqlite3)
                        HQ_DBMS="sqlite"
                        HQ_DBMS_LABEL="SQLite"
                        HQ_DB_PORT="0"
                        break
                        ;;
                    *)
                        echo "Select a number from 1 to 4 (or DBMS name)." >&2
                        ;;
                esac
            done

            HQ_DB_NAME=$(ask "db name" "webdb")
            if [ "$HQ_DBMS" != "sqlite" ]; then
                HQ_DB_USER=$(ask "db user" "web")
                HQ_DB_PASS=$(ask_secret "db password" "P@ssw0rd")
            fi
            echo ""
            echo "[!] WARNING: SSH user will be created immediately on HQ-SRV after confirmation."
            echo "    Do NOT run BR-SRV until SSH users exist on HQ-SRV, HQ-CLI, HQ-RTR, and BR-RTR!"
            HQ_SRV_SSH_USER=$(ask "ansible ssh user (local)" "sshuser")
            HQ_SRV_SSH_PASS=$(ask_secret "ansible ssh password (local)" "P@ssw0rd")
            HQ_SRV_SSH_PORT=$(ask_port "local sshd port" "2027")
            ;;
        BR-SRV)
            echo ""
            echo "=========================================================================="
            echo "[!] CRITICAL WARNING BEFORE CONFIGURING BR-SRV:"
            echo "    Do NOT run BR-SRV until SSH users have been verified and created"
            echo "    on ALL required machines: HQ-SRV, HQ-CLI, HQ-RTR, and BR-RTR!"
            echo "=========================================================================="
            BR_DOMAIN=$(ask_domain "domain" "${DOMAIN^^}")
            DOMAIN="${BR_DOMAIN,,}"
            AD_REALM="${BR_DOMAIN^^}"
            AD_WORKGROUP="${AD_REALM%%.*}"
            BR_ADMIN_PASS=$(ask_secret "admin password" "P@ssw0rd")
            BR_USER_PREFIX=$(ask "user prefix" "hquser")
            BR_USER_COUNT=$(ask_int_range "user count" "5" 1 100)
            BR_USER_PASS=$(ask_secret "user password" "P@ssw0rd")
            BR_GROUP=$(ask "group" "hq")
            BR_ISO_PATH=$(ask "iso path" "$SCAN_ISO")
            BR_DOCKER_PORT=$(ask_port "docker port" "8080")
            echo ""
            echo "Enter verified SSH user, password, and port for each Ansible target host:"
            ANS_HQ_SRV_USER=$(ask "hq-srv ($HQ_SRV_IP) ssh user" "sshuser")
            ANS_HQ_SRV_PASS=$(ask_secret "hq-srv ($HQ_SRV_IP) ssh password" "P@ssw0rd")
            ANS_HQ_SRV_PORT=$(ask_port "hq-srv ($HQ_SRV_IP) ssh port" "2027")
            ANS_HQ_CLI_USER=$(ask "hq-cli ($HQ_CLI_IP) ssh user" "sshuser")
            ANS_HQ_CLI_PASS=$(ask_secret "hq-cli ($HQ_CLI_IP) ssh password" "P@ssw0rd")
            ANS_HQ_CLI_PORT=$(ask_port "hq-cli ($HQ_CLI_IP) ssh port" "22")
            ANS_HQ_RTR_USER=$(ask "hq-rtr ($HQ_RTR_WAN_IP) ssh user" "net_admin")
            ANS_HQ_RTR_PASS=$(ask_secret "hq-rtr ($HQ_RTR_WAN_IP) ssh password" "P@ssw0rd")
            ANS_HQ_RTR_PORT=$(ask_port "hq-rtr ($HQ_RTR_WAN_IP) ssh port" "22")
            ANS_BR_RTR_USER=$(ask "br-rtr ($BR_RTR_WAN_IP) ssh user" "net_admin")
            ANS_BR_RTR_PASS=$(ask_secret "br-rtr ($BR_RTR_WAN_IP) ssh password" "P@ssw0rd")
            ANS_BR_RTR_PORT=$(ask_port "br-rtr ($BR_RTR_WAN_IP) ssh port" "22")
            ;;
        HQ-CLI)
            CLI_DOMAIN=$(ask_domain "domain" "$DOMAIN")
            DOMAIN="${CLI_DOMAIN,,}"
            AD_REALM="${CLI_DOMAIN^^}"
            AD_WORKGROUP="${AD_REALM%%.*}"
            CLI_ADMIN_USER=$(ask "admin user" "Administrator")
            CLI_ADMIN_PASS=$(ask_secret "admin password" "P@ssw0rd")
            CLI_SUDO_GROUP=$(ask "sudo group" "hq")
            CLI_SUDO_CMDS=$(ask "sudo commands" "/bin/cat,/bin/grep,/usr/bin/id")
            CLI_NFS_SRV_DIR=$(ask "nfs server folder" "/raid/nfs")
            CLI_NFS_LOC_DIR=$(ask "nfs local folder" "/mnt/nfs")
            echo ""
            echo "[!] WARNING: Ansible SSH user will be configured immediately (existing local user passwords stay untouched)."
            echo "    Do NOT run BR-SRV until SSH users exist on HQ-SRV, HQ-CLI, HQ-RTR, and BR-RTR!"
            CLI_SSH_USER=$(ask "ansible ssh user (local)" "sshuser")
            CLI_SSH_PASS=$(ask_secret "ansible ssh password (for $CLI_SSH_USER)" "P@ssw0rd")
            CLI_SSH_PORT=$(ask_port "local sshd port" "22")
            CLI_USE_SITES=$(ask_yn "use sites [y/n]" "y")
            CLI_INSTALL_BROWSER=$(ask_yn "install browser [y/n]" "y")
            CLI_DL_URL=$(ask "download url" "https://clck.ru/3XkwNQ")
            ;;
    esac

    # --- Compact Configuration Summary & Confirmation ---
    echo ""
    echo "--- Configuration Summary ($MACHINE) ---"
    if [ "$HAS_BR_FW" = "y" ]; then
        echo "NET: isp=$ISP_IP | hq-rtr=$HQ_RTR_WAN_IP | br-rtr=$BR_RTR_WAN_IP | br-fw=$BR_FW_IP ($BR_FW_NET)"
    else
        echo "NET: isp=$ISP_IP | hq-rtr=$HQ_RTR_WAN_IP | br-rtr=$BR_RTR_WAN_IP | br-fw=disabled"
    fi
    echo "     hq-srv=$HQ_SRV_IP | br-srv=$BR_SRV_IP | hq-cli=$HQ_CLI_IP ($HQ_CLI_NET)"
    case "$MACHINE" in
        ISP)
            echo "NTP: stratum=$ISP_STRATUM | upstream=$ISP_NTP_UPSTREAM | SSH=${ISP_SSH_USER}:${ISP_SSH_PORT}"
            if [ "$ISP_USE_SITES" = "y" ]; then
                echo "PROXY: web.${DOMAIN}:${ISP_WEB_LISTEN_PORT}->${HQ_RTR_WAN_IP}:${ISP_WEB_UPSTREAM_PORT} (user=${ISP_WEB_LOGIN}) | docker.${DOMAIN}:${ISP_DOCKER_LISTEN_PORT}->${BR_RTR_WAN_IP}:${ISP_DOCKER_UPSTREAM_PORT}"
            else
                echo "PROXY: disabled"
            fi
            ;;
        HQ-RTR)
            echo "IFACE: wan=$HQ_RTR_WAN_IF | hq-cli=$HQ_RTR_CLI_IF ($HQ_CLI_NET) | NTP: $ISP_IP | SSH: ${HQ_RTR_SSH_USER}:${HQ_RTR_MGMT_SSH_PORT}"
            echo "DNAT: ${HQ_RTR_WAN_IP}:${HQ_RTR_WEB_EXT}->${HQ_SRV_IP}:${HQ_RTR_WEB_INT}, ${HQ_RTR_WAN_IP}:${HQ_RTR_SSH_EXT}->${HQ_SRV_IP}:${HQ_RTR_SSH_INT}"
            ;;
        BR-RTR)
            echo "NTP: server=$ISP_IP | SSH: ${BR_RTR_SSH_USER}:${BR_RTR_MGMT_SSH_PORT}"
            echo "DNAT ($BR_RTR_WAN_IF): ${BR_RTR_WAN_IP}:${BR_RTR_DOC_EXT}->${BR_SRV_IP}:${BR_RTR_DOC_INT}, ${BR_RTR_WAN_IP}:${BR_RTR_SSH_EXT}->${BR_SRV_IP}:${BR_RTR_SSH_INT}"
            ;;
        HQ-SRV)
            local nfs_clean_sub="${HQ_NFS_FOLDER#/}"
            echo "RAID: /dev/md0 level=$HQ_RAID_LEVEL disks=$HQ_RAID_DISKS -> $HQ_RAID_FOLDER (ext4 UUID)"
            echo "NFS:  ${HQ_RAID_FOLDER%/}/${nfs_clean_sub} -> ${HQ_CLI_NET}, ${HQ_SRV_NET} (insecure) | NTP: $ISP_IP"
            if [ "$HQ_DBMS" = "sqlite" ]; then
                echo "WEB:  port=$HQ_WEB_PORT | dbms=${HQ_DBMS_LABEL} | db=${HQ_DB_NAME}.db | iso=$HQ_ISO_PATH | SSH: ${HQ_SRV_SSH_USER}:${HQ_SRV_SSH_PORT}"
            else
                echo "WEB:  port=$HQ_WEB_PORT | dbms=${HQ_DBMS_LABEL} | db=$HQ_DB_NAME | user=$HQ_DB_USER | iso=$HQ_ISO_PATH | SSH: ${HQ_SRV_SSH_USER}:${HQ_SRV_SSH_PORT}"
            fi
            ;;
        BR-SRV)
            echo "AD:   $AD_REALM ($AD_WORKGROUP) | group=$BR_GROUP | ${BR_USER_PREFIX}1..${BR_USER_PREFIX}${BR_USER_COUNT}"
            echo "APP:  iso=$BR_ISO_PATH | docker_port=$BR_DOCKER_PORT | NTP: $ISP_IP"
            echo "ANS:  hq-srv=${ANS_HQ_SRV_USER}@${HQ_SRV_IP}:${ANS_HQ_SRV_PORT}, hq-cli=${ANS_HQ_CLI_USER}@${HQ_CLI_IP}:${ANS_HQ_CLI_PORT}, hq-rtr=${ANS_HQ_RTR_USER}@${HQ_RTR_WAN_IP}:${ANS_HQ_RTR_PORT}, br-rtr=${ANS_BR_RTR_USER}@${BR_RTR_WAN_IP}:${ANS_BR_RTR_PORT}"
            ;;
        HQ-CLI)
            echo "AD:   $DOMAIN (admin=$CLI_ADMIN_USER) | sudo=$CLI_SUDO_GROUP ($CLI_SUDO_CMDS) | SSH: ${CLI_SSH_USER}:${CLI_SSH_PORT} (existing user passwords preserved)"
            echo "NFS:  ${HQ_SRV_IP}:${CLI_NFS_SRV_DIR} -> $CLI_NFS_LOC_DIR | NTP: $ISP_IP | sites=$CLI_USE_SITES | browser=$CLI_INSTALL_BROWSER"
            echo "FILE: $CLI_DL_URL -> Desktop/Проверка.txt"
            ;;
    esac
    echo "----------------------------------------"

    local CONFIRM
    CONFIRM=$(ask_yn "Apply configuration now? (y/n)" "y")
    if [ "$CONFIRM" != "y" ]; then
        echo "Aborted."
        return 1
    fi

    # --- Internal Configuration Primitives ---
    local TASK_ERR=""
    local -a FAILED_TASKS=()
    local ISO_MOUNT="/mnt/iso"
    local ISO_FOUND_COMPOSE="" ISO_FOUND_INDEX="" ISO_FOUND_DUMP="" ISO_FOUND_LOGO=""
    local -a MDB_CONN_ARGS=(-u root)

    ensure_local_ssh_ready() {
        local ssh_user="$1" ssh_port="$2" ssh_pass="${3:-P@ssw0rd}" add_sudo="${4:-y}"
        if ! command -v sshd >/dev/null 2>&1; then
            apt-get update >/dev/null 2>&1 || true
            apt-get install -y openssh-server >/dev/null 2>&1 || true
        fi
        if ! id "$ssh_user" >/dev/null 2>&1; then
            useradd -m -s /bin/bash "$ssh_user" || { TASK_ERR="failed to create user $ssh_user"; return 1; }
        else
            usermod -U "$ssh_user" 2>/dev/null || true
            case "$(getent passwd "$ssh_user" | cut -d: -f7)" in
                */nologin|*/false|"") usermod -s /bin/bash "$ssh_user" 2>/dev/null || true ;;
            esac
        fi
        echo "${ssh_user}:${ssh_pass}" | chpasswd || { TASK_ERR="failed to set password for $ssh_user"; return 1; }

        local u_home
        u_home="$(getent passwd "$ssh_user" | cut -d: -f6)"
        [ -z "$u_home" ] && u_home="/home/${ssh_user}"
        mkdir -p "${u_home}/.ssh"
        chmod 700 "${u_home}/.ssh"
        touch "${u_home}/.ssh/authorized_keys"
        chmod 600 "${u_home}/.ssh/authorized_keys"
        chown -R "${ssh_user}:${ssh_user}" "${u_home}/.ssh" 2>/dev/null || true

        if [ "$add_sudo" = "y" ]; then
            getent group wheel >/dev/null 2>&1 && usermod -aG wheel "$ssh_user" 2>/dev/null || true
            printf '%s ALL=(ALL) NOPASSWD: ALL\n' "$ssh_user" > "/etc/sudoers.d/90-${ssh_user}-nopasswd"
            chmod 0440 "/etc/sudoers.d/90-${ssh_user}-nopasswd"
        fi

        local sshd_cfg="/etc/openssh/sshd_config"
        [ -f "$sshd_cfg" ] || sshd_cfg="/etc/ssh/sshd_config"
        local sshd_drop_dir
        sshd_drop_dir="$(dirname "$sshd_cfg")/sshd_config.d"
        if [ -d "$sshd_drop_dir" ]; then
            cat > "${sshd_drop_dir}/00-mod2-ssh.conf" <<EOF
Port ${ssh_port}
UsePAM yes
PubkeyAuthentication yes
PasswordAuthentication yes
EOF
        fi
        if [ -f "$sshd_cfg" ]; then
            grep -Eq '^[[:space:]]*#?[[:space:]]*Port[[:space:]]+' "$sshd_cfg" \
                && sed -i -E "s/^[[:space:]]*#?[[:space:]]*Port[[:space:]].*/Port ${ssh_port}/" "$sshd_cfg" \
                || echo "Port ${ssh_port}" >> "$sshd_cfg"
            grep -Eq '^[[:space:]]*#?[[:space:]]*UsePAM[[:space:]]+' "$sshd_cfg" \
                && sed -i -E 's/^[[:space:]]*#?[[:space:]]*UsePAM[[:space:]].*/UsePAM yes/' "$sshd_cfg" \
                || echo "UsePAM yes" >> "$sshd_cfg"
            grep -Eq '^[[:space:]]*#?[[:space:]]*PubkeyAuthentication[[:space:]]+' "$sshd_cfg" \
                && sed -i -E 's/^[[:space:]]*#?[[:space:]]*PubkeyAuthentication[[:space:]].*/PubkeyAuthentication yes/' "$sshd_cfg" \
                || echo "PubkeyAuthentication yes" >> "$sshd_cfg"
            grep -Eq '^[[:space:]]*#?[[:space:]]*PasswordAuthentication[[:space:]]+' "$sshd_cfg" \
                && sed -i -E 's/^[[:space:]]*#?[[:space:]]*PasswordAuthentication[[:space:]].*/PasswordAuthentication yes/' "$sshd_cfg" \
                || echo "PasswordAuthentication yes" >> "$sshd_cfg"
            if grep -Eq '^[[:space:]]*AllowUsers[[:space:]]+' "$sshd_cfg" && ! grep -Eq "^[[:space:]]*AllowUsers[[:space:]].*\b${ssh_user}\b" "$sshd_cfg"; then
                sed -i -E "s/^([[:space:]]*AllowUsers[[:space:]]+.*)/\1 ${ssh_user}/" "$sshd_cfg"
            fi
            if grep -Eq '^[[:space:]]*AllowGroups[[:space:]]+' "$sshd_cfg" && ! grep -Eq '^[[:space:]]*AllowGroups[[:space:]].*\bwheel\b' "$sshd_cfg"; then
                sed -i -E 's/^([[:space:]]*AllowGroups[[:space:]]+.*)/\1 wheel/' "$sshd_cfg"
            fi
        fi

        if ! sshd -t 2>/dev/null; then
            TASK_ERR="sshd_config syntax validation failed"
            return 1
        fi
        systemctl enable --now sshd >/dev/null 2>&1 || systemctl enable --now ssh >/dev/null 2>&1 || true
        systemctl restart sshd >/dev/null 2>&1 || systemctl restart ssh >/dev/null 2>&1 || true
        if ! systemctl is-active --quiet sshd 2>/dev/null && ! systemctl is-active --quiet ssh 2>/dev/null; then
            TASK_ERR="sshd service failed to start"
            return 1
        fi
        return 0
    }

    # --- STEP 0 (HOT SSH PROVISIONING): Immediate SSH Setup Before Package Installs ---
    local HOT_SSH_STATUS="ok" HOT_SSH_INFO=""
    case "$MACHINE" in
        ISP)    ensure_local_ssh_ready "$ISP_SSH_USER" "$ISP_SSH_PORT" "$ISP_SSH_PASS" "y" && HOT_SSH_INFO="${ISP_SSH_USER}:${ISP_SSH_PORT}" || HOT_SSH_STATUS="fail" ;;
        HQ-RTR) ensure_local_ssh_ready "$HQ_RTR_SSH_USER" "$HQ_RTR_MGMT_SSH_PORT" "$HQ_RTR_SSH_PASS" "y" && HOT_SSH_INFO="${HQ_RTR_SSH_USER}:${HQ_RTR_MGMT_SSH_PORT}" || HOT_SSH_STATUS="fail" ;;
        BR-RTR) ensure_local_ssh_ready "$BR_RTR_SSH_USER" "$BR_RTR_MGMT_SSH_PORT" "$BR_RTR_SSH_PASS" "y" && HOT_SSH_INFO="${BR_RTR_SSH_USER}:${BR_RTR_MGMT_SSH_PORT}" || HOT_SSH_STATUS="fail" ;;
        HQ-SRV) ensure_local_ssh_ready "$HQ_SRV_SSH_USER" "$HQ_SRV_SSH_PORT" "$HQ_SRV_SSH_PASS" "y" && HOT_SSH_INFO="${HQ_SRV_SSH_USER}:${HQ_SRV_SSH_PORT}" || HOT_SSH_STATUS="fail" ;;
        HQ-CLI) ensure_local_ssh_ready "$CLI_SSH_USER" "$CLI_SSH_PORT" "$CLI_SSH_PASS" "y" && HOT_SSH_INFO="${CLI_SSH_USER}:${CLI_SSH_PORT}" || HOT_SSH_STATUS="fail" ;;
        BR-SRV) ensure_local_ssh_ready "sshuser" "2027" "$BR_ADMIN_PASS" "y" && HOT_SSH_INFO="sshuser:2027" || HOT_SSH_STATUS="fail" ;;
    esac

    clear
    if [ "$HOT_SSH_STATUS" = "ok" ]; then
        echo "[SSH] Ready (${HOT_SSH_INFO}). Do NOT run BR-SRV until HQ-SRV, HQ-CLI, HQ-RTR, BR-RTR have SSH ready!"
    else
        echo "[SSH] Warning: initial SSH setup will retry during commit (${TASK_ERR:-sshd})."
    fi

    # --- Stage 3: Ensure Repos (including matching noarch) & Modular Package Installation ---
    ensure_alt_noarch_repo() {
        local f line new_line added=0
        for f in /etc/apt/sources.list /etc/apt/sources.list.d/*.list; do
            [ -f "$f" ] || continue
            while IFS= read -r line; do
                [[ "$line" =~ ^[[:space:]]*rpm[[:space:]]+.*x86_64[[:space:]]+classic ]] || continue
                new_line="$(sed -E 's|/x86_64([[:space:]]+classic)|/noarch\1|; s|[[:space:]]x86_64([[:space:]]+classic)| noarch\1|' <<< "$line")"
                if [ "$new_line" != "$line" ] && ! grep -qRF "$new_line" /etc/apt/sources.list /etc/apt/sources.list.d/ 2>/dev/null; then
                    mkdir -p /etc/apt/sources.list.d
                    echo "$new_line" >> /etc/apt/sources.list.d/mod2-noarch.list
                    added=1
                fi
            done < "$f"
        done
        [ "$added" -eq 1 ] && apt-get update >/dev/null 2>&1 || true
    }

    local -a CORE_PKGS=(iproute2 iputils procps curl openssh-server python3)
    local -a ROLE_PKGS=()
    case "$MACHINE" in
        ISP)
            ROLE_PKGS=(chrony)
            [ "$ISP_USE_SITES" = "y" ] && ROLE_PKGS+=(nginx apache2-htpasswd)
            ;;
        HQ-RTR)
            ROLE_PKGS=(iptables chrony)
            ;;
        BR-RTR)
            ROLE_PKGS=(iptables chrony)
            ;;
        HQ-SRV)
            ROLE_PKGS=(mdadm e2fsprogs nfs-server nfs-utils rpcbind chrony apache2 bind-utils)
            case "$HQ_DBMS" in
                mariadb)
                    ROLE_PKGS+=(mariadb-server)
                    ;;
                postgresql)
                    ROLE_PKGS+=(postgresql-server postgresql)
                    ;;
                mysql)
                    ROLE_PKGS+=(MySQL-server mariadb-server)
                    ;;
                sqlite)
                    ROLE_PKGS+=(sqlite3)
                    ;;
            esac
            ;;
        BR-SRV)
            ROLE_PKGS=(chrony docker-engine docker-compose-v2 ansible openssh-clients sshpass samba-dc-client)
            ;;
        HQ-CLI)
            ensure_alt_noarch_repo
            ROLE_PKGS=(chrony nfs-utils nfs-clients rpcbind samba-common-client samba-client samba-winbind samba-winbind-clients krb5-kinit sssd sssd-ad sssd-krb5 sssd-tools)
            ;;
    esac

    local APT_LOG LAST_GET APT_URL APT_BRANCH APT_PREFIX
    APT_LOG=$(mktemp /tmp/.apt_XXXXXX)
    {
        apt-get update
        apt-get install -y "${CORE_PKGS[@]}" || true
        if [ "${#ROLE_PKGS[@]}" -gt 0 ]; then
            if ! apt-get install -y "${ROLE_PKGS[@]}"; then
                local pkg_item
                for pkg_item in "${ROLE_PKGS[@]}"; do
                    apt-get install -y "$pkg_item" || true
                done
            fi
        fi
        if [ "$MACHINE" = "HQ-CLI" ] && [ "$CLI_INSTALL_BROWSER" = "y" ]; then
            apt-get install -y yandex-browser || apt-get install -y yandex-browser-stable || true
        fi
    } 2>&1 | tee "$APT_LOG" || true

    LAST_GET=$(grep -oE '^Get:[0-9]+' "$APT_LOG" | tail -n 1 | cut -d: -f2)
    [[ "$LAST_GET" =~ ^[0-9]+$ ]] || LAST_GET=0
    APT_URL=$(awk '/^Get:[0-9]+ / {print $2}' "$APT_LOG" | tail -n 1)
    APT_BRANCH=$(awk '/^Get:[0-9]+ / {print $3}' "$APT_LOG" | tail -n 1)
    [ -n "$APT_URL" ] || APT_URL="http://altlinux.org"
    [ -n "$APT_BRANCH" ] || APT_BRANCH="p10/branch/x86_64"
    case "$APT_BRANCH" in
        */classic) APT_PREFIX="$APT_URL $APT_BRANCH" ;;
        *)         APT_PREFIX="$APT_URL $APT_BRANCH classic" ;;
    esac
    rm -f "$APT_LOG"

    fix_boot_hang() {
        if systemctl is-enabled systemd-networkd-wait-online.service >/dev/null 2>&1; then
            systemctl disable --now systemd-networkd-wait-online.service || true
            systemctl mask systemd-networkd-wait-online.service || true
        fi
        return 0
    }

    apply_etcnet_dns() {
        local ns1="$1" ns2="${2:-}" tif="${3:-}" content
        [ -z "$tif" ] && tif="$(ip -4 route show default 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="dev") {print $(i+1); exit}}')"
        if [ -n "$ns2" ] && [ "$ns2" != "$ns1" ]; then
            content="$(printf 'search %s\nnameserver %s\nnameserver %s\n' "$DOMAIN" "$ns1" "$ns2")"
        else
            content="$(printf 'search %s\nnameserver %s\n' "$DOMAIN" "$ns1")"
        fi
        if [ -n "${tif:-}" ] && [ -d "/etc/net/ifaces/${tif}" ]; then
            printf '%s\n' "$content" > "/etc/net/ifaces/${tif}/resolv.conf"
        fi
        chattr -i /etc/resolv.conf 2>/dev/null || true
        printf '%s\n' "$content" > /etc/resolv.conf
    }

    setup_chrony_client() {
        local ntp_ip="$1"
        systemctl stop systemd-timesyncd ntpd ntp || true
        systemctl disable systemd-timesyncd ntpd ntp || true
        command -v chronyd >/dev/null 2>&1 || apt-get install -y chrony || true

        local conf="/etc/chrony.conf"
        [ -f /etc/chrony/chrony.conf ] && conf="/etc/chrony/chrony.conf"
        cat > "$conf" <<EOF
server ${ntp_ip} iburst prefer
driftfile /var/lib/chrony/drift
makestep 1.0 3
rtcsync
EOF
        systemctl enable --now chronyd || systemctl enable --now chrony || true
        systemctl restart chronyd || systemctl restart chrony || true

        local w=0 synced=0
        while [ "$w" -lt 16 ]; do
            if chronyc -n sources 2>/dev/null | grep -qF "$ntp_ip"; then
                if chronyc -n tracking 2>/dev/null | grep -qiE 'Leap status[[:space:]]*:[[:space:]]*Normal'; then
                    synced=1
                    break
                fi
                if [ "$w" -eq 4 ] || [ "$w" -eq 10 ]; then
                    chronyc makestep >/dev/null 2>&1 || true
                fi
            fi
            sleep 1
            w=$((w + 1))
        done

        if ! systemctl is-active --quiet chronyd 2>/dev/null && ! systemctl is-active --quiet chrony 2>/dev/null; then
            TASK_ERR="chronyd failed to start"
            return 1
        fi
        if [ "$synced" -ne 1 ]; then
            TASK_ERR="chrony did not synchronize with ISP ($ntp_ip) — run ISP first"
            return 1
        fi
        return 0
    }

    mount_iso_source() {
        local src="$1"
        mkdir -p "$ISO_MOUNT"
        mountpoint -q "$ISO_MOUNT" && umount "$ISO_MOUNT" || true
        if [ -b "$src" ]; then
            mount -o ro "$src" "$ISO_MOUNT" || { TASK_ERR="cannot mount block device $src"; return 1; }
        elif [ -f "$src" ]; then
            mount -o loop,ro "$src" "$ISO_MOUNT" || { TASK_ERR="cannot loop-mount ISO $src"; return 1; }
        elif [ -d "$src" ]; then
            mount --bind "$src" "$ISO_MOUNT" || { TASK_ERR="cannot bind-mount $src"; return 1; }
        else
            TASK_ERR="ISO source not found: $src"
            return 1
        fi
        mountpoint -q "$ISO_MOUNT" || { TASK_ERR="ISO mountpoint $ISO_MOUNT inactive"; return 1; }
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

    ensure_mariadb_running() {
        local waited=0 sock_path=""
        MDB_CONN_ARGS=(-u root)

        if [ ! -d /var/lib/mysql/mysql ]; then
            mkdir -p /var/lib/mysql
            if command -v mariadb-install-db >/dev/null 2>&1; then
                mariadb-install-db --user=mysql --datadir=/var/lib/mysql || true
            elif command -v mysql_install_db >/dev/null 2>&1; then
                mysql_install_db --user=mysql --datadir=/var/lib/mysql || true
            fi
        fi
        mkdir -p /var/lib/mysql /var/run/mysqld /var/log/mysqld
        chown -R mysql:mysql /var/lib/mysql /var/run/mysqld /var/log/mysqld || true
        systemctl enable --now mysqld || systemctl enable --now mariadb || true
        systemctl restart mysqld || systemctl restart mariadb || true

        while [ "$waited" -lt 20 ]; do
            if mariadb-admin -u root ping >/dev/null 2>&1 || mysqladmin -u root ping >/dev/null 2>&1; then
                MDB_CONN_ARGS=(-u root)
                return 0
            fi
            for sock_path in /var/lib/mysql/mysql.sock /var/run/mysqld/mysqld.sock /run/mysqld/mysqld.sock /tmp/mysql.sock; do
                if [ -S "$sock_path" ] && mariadb-admin -u root --socket="$sock_path" ping >/dev/null 2>&1; then
                    MDB_CONN_ARGS=(-u root "--socket=${sock_path}")
                    [ "$sock_path" != "/var/lib/mysql/mysql.sock" ] && [ ! -e /var/lib/mysql/mysql.sock ] && ln -sf "$sock_path" /var/lib/mysql/mysql.sock || true
                    return 0
                fi
            done
            if mariadb-admin -u root -h 127.0.0.1 --protocol=tcp ping >/dev/null 2>&1; then
                MDB_CONN_ARGS=(-u root -h 127.0.0.1 --protocol=tcp)
                return 0
            fi
            sleep 1
            waited=$((waited + 1))
        done
        TASK_ERR="MariaDB/MySQL socket/daemon did not respond within 20s"
        return 1
    }

    ensure_postgres_running() {
        local waited=0 pg_data="/var/lib/pgsql/data"
        if ! rpm -qa 2>/dev/null | grep -qiE '^postgresql[0-9]*-server'; then
            apt-get update >/dev/null 2>&1 || true
            apt-get install -y postgresql-server postgresql >/dev/null 2>&1 || true
        fi

        local initdb_bin="" pgctl_bin="" psql_bin="" cand_bin
        for cand_bin in \
            "$(command -v initdb 2>/dev/null || true)" \
            /usr/bin/initdb \
            /usr/lib64/pgsql/bin/initdb \
            /usr/lib/pgsql/bin/initdb \
            /usr/libexec/pgsql/initdb \
            /usr/pgsql-*/bin/initdb \
            /usr/lib64/postgresql*/bin/initdb \
            /usr/lib/postgresql*/bin/initdb; do
            if [ -n "$cand_bin" ] && [ -x "$cand_bin" ]; then
                initdb_bin="$cand_bin"
                break
            fi
        done

        for cand_bin in \
            "$(command -v pg_ctl 2>/dev/null || true)" \
            /usr/bin/pg_ctl \
            /usr/lib64/pgsql/bin/pg_ctl \
            /usr/lib/pgsql/bin/pg_ctl \
            /usr/libexec/pgsql/pg_ctl \
            /usr/pgsql-*/bin/pg_ctl \
            /usr/lib64/postgresql*/bin/pg_ctl \
            /usr/lib/postgresql*/bin/pg_ctl; do
            if [ -n "$cand_bin" ] && [ -x "$cand_bin" ]; then
                pgctl_bin="$cand_bin"
                break
            fi
        done

        for cand_bin in \
            "$(command -v psql 2>/dev/null || true)" \
            /usr/bin/psql \
            /usr/lib64/pgsql/bin/psql \
            /usr/lib/pgsql/bin/psql \
            /usr/pgsql-*/bin/psql \
            /usr/lib64/postgresql*/bin/psql \
            /usr/lib/postgresql*/bin/psql; do
            if [ -n "$cand_bin" ] && [ -x "$cand_bin" ]; then
                psql_bin="$cand_bin"
                break
            fi
        done

        if [ -z "$initdb_bin" ]; then
            TASK_ERR="PostgreSQL initdb binary not found (install postgresql-server)"
            return 1
        fi
        [ -n "$psql_bin" ] || psql_bin="psql"

        id postgres >/dev/null 2>&1 || useradd -r -m -d /var/lib/pgsql -s /bin/bash postgres 2>/dev/null || true
        mkdir -p /var/lib/pgsql /var/run/postgresql
        chown -R postgres:postgres /var/lib/pgsql /var/run/postgresql 2>/dev/null || true
        chmod 750 /var/lib/pgsql 2>/dev/null || true

        local init_err=""
        if [ ! -f "${pg_data}/PG_VERSION" ]; then
            command rm -rf "$pg_data"
            mkdir -p "$pg_data"
            chown postgres:postgres "$pg_data"
            chmod 700 "$pg_data"

            if [ -x /usr/sbin/postgresql-initdb ]; then
                init_err="$(/usr/sbin/postgresql-initdb 2>&1 || true)"
            fi
            if [ ! -f "${pg_data}/PG_VERSION" ] && [ -x /etc/init.d/postgresql ]; then
                init_err="$(/etc/init.d/postgresql initdb 2>&1 || true)"
            fi
            if [ ! -f "${pg_data}/PG_VERSION" ]; then
                command rm -rf "${pg_data:?}"/*
                if command -v runuser >/dev/null 2>&1; then
                    init_err="$(runuser -u postgres -- "$initdb_bin" -D "$pg_data" --encoding=UTF8 --locale=C 2>&1 || true)"
                else
                    init_err="$(su -s /bin/sh postgres -c "'$initdb_bin' -D '$pg_data' --encoding=UTF8 --locale=C" 2>&1 || true)"
                fi
            fi
        fi

        if [ ! -f "${pg_data}/PG_VERSION" ]; then
            init_err="$(tr '\n' ' ' <<< "${init_err:-unknown}" | head -c 160)"
            TASK_ERR="PostgreSQL cluster initialization failed in ${pg_data} (${init_err})"
            return 1
        fi

        if [ -f "${pg_data}/pg_hba.conf" ]; then
            if ! grep -q '# mod2-pg-hba' "${pg_data}/pg_hba.conf"; then
                local tmp_hba
                tmp_hba="$(mktemp /tmp/mod2_pghba_XXXXXX)"
                cat > "$tmp_hba" <<'EOF'
# mod2-pg-hba
local   all             postgres                                trust
local   all             all                                     md5
host    all             all             127.0.0.1/32            md5
host    all             all             ::1/128                 md5
EOF
                cat "${pg_data}/pg_hba.conf" >> "$tmp_hba"
                command cp -f "$tmp_hba" "${pg_data}/pg_hba.conf"
                command rm -f "$tmp_hba"
                chown postgres:postgres "${pg_data}/pg_hba.conf"
                chmod 600 "${pg_data}/pg_hba.conf"
            fi
        fi

        if [ -f "${pg_data}/postgresql.conf" ]; then
            sed -i -E "s/^[#[:space:]]*listen_addresses[[:space:]]*=.*/listen_addresses = 'localhost'/" "${pg_data}/postgresql.conf" || true
            sed -i -E "s/^[#[:space:]]*port[[:space:]]*=.*/port = 5432/" "${pg_data}/postgresql.conf" || true
            chown postgres:postgres "${pg_data}/postgresql.conf"
        fi

        systemctl enable --now postgresql >/dev/null 2>&1 || true
        systemctl restart postgresql >/dev/null 2>&1 || true

        if ! systemctl is-active --quiet postgresql 2>/dev/null && [ -n "$pgctl_bin" ]; then
            if command -v runuser >/dev/null 2>&1; then
                runuser -u postgres -- "$pgctl_bin" -D "$pg_data" -l /var/lib/pgsql/pgstartup.log start >/dev/null 2>&1 || true
            else
                su -s /bin/sh postgres -c "'$pgctl_bin' -D '$pg_data' -l /var/lib/pgsql/pgstartup.log start" >/dev/null 2>&1 || true
            fi
        fi

        while [ "$waited" -lt 20 ]; do
            if command -v runuser >/dev/null 2>&1; then
                if runuser -u postgres -- "$psql_bin" -tAc "SELECT 1" >/dev/null 2>&1; then
                    return 0
                fi
            else
                if su -s /bin/sh postgres -c "'$psql_bin' -tAc 'SELECT 1'" >/dev/null 2>&1; then
                    return 0
                fi
            fi
            sleep 1
            waited=$((waited + 1))
        done
        TASK_ERR="PostgreSQL daemon did not respond within 20s"
        return 1
    }

    has_pam_so() {
        local mod="$1"
        [ -f "/lib64/security/${mod}" ] || [ -f "/lib/security/${mod}" ] || [ -f "/usr/lib64/security/${mod}" ] || [ -f "/usr/lib/security/${mod}" ]
    }

    apply_safe_nsswitch() {
        local backend="$1"
        [ -f /etc/nsswitch.conf ] || return 0
        local shadow_line="shadow:     files [SUCCESS=return] ${backend}"
        if [ -f /lib64/libnss_tcb.so.2 ] || [ -f /lib/libnss_tcb.so.2 ] || [ -d /etc/tcb ]; then
            shadow_line="shadow:     tcb files [SUCCESS=return] ${backend}"
        fi
        sed -i -E '/^(passwd|group|shadow|initgroups):/d' /etc/nsswitch.conf
        cat >> /etc/nsswitch.conf <<EOF
passwd:     files [SUCCESS=return] ${backend}
${shadow_line}
group:      files [NOTFOUND=continue] ${backend}
initgroups: files
EOF
    }

    ensure_dbus_healthy() {
        mkdir -p /run/dbus
        if [ ! -s /etc/machine-id ]; then
            systemd-machine-id-setup >/dev/null 2>&1 || true
        fi
        if ! systemctl is-active --quiet dbus 2>/dev/null; then
            systemctl reset-failed dbus.service >/dev/null 2>&1 || true
            systemctl start dbus.service >/dev/null 2>&1 || true
        fi
        systemctl is-active --quiet dbus 2>/dev/null
    }

    write_alt_hybrid_pam() {
        local backend_suffix="$1" ad_pam_mod="$2"

        local env_line=""
        has_pam_so "pam_env.so" && env_line=$'auth        required      pam_env.so\n'

        local sess_lines=""
        has_pam_so "pam_limits.so"    && sess_lines+=$'session     required      pam_limits.so\n'
        has_pam_so "pam_mkhomedir.so" && sess_lines+=$'session     required      pam_mkhomedir.so skel=/etc/skel umask=0022\n'
        sess_lines+="session     optional      ${ad_pam_mod}"$'\n'
        has_pam_so "pam_systemd.so"   && sess_lines+=$'session     optional      pam_systemd.so\n'
        sess_lines+=$'session     required      pam_permit.so\n'

        cat > "/etc/pam.d/system-auth-${backend_suffix}" <<EOF
#%PAM-1.0
${env_line}auth        sufficient    pam_tcb.so shadow fork nullok
auth        sufficient    ${ad_pam_mod} try_first_pass
auth        required      pam_deny.so

account     sufficient    pam_tcb.so shadow fork
account     sufficient    ${ad_pam_mod}
account     required      pam_deny.so

password    sufficient    ${ad_pam_mod} try_first_pass
password    sufficient    pam_tcb.so use_authtok shadow fork prefix=\$2y\$ count=8 write_to=tcb
password    required      pam_deny.so

${sess_lines}
EOF

        cat > "/etc/pam.d/system-auth-use_first_pass-${backend_suffix}" <<EOF
#%PAM-1.0
${env_line}auth        sufficient    pam_tcb.so shadow fork nullok try_first_pass
auth        sufficient    ${ad_pam_mod} try_first_pass
auth        required      pam_deny.so

account     sufficient    pam_tcb.so shadow fork
account     sufficient    ${ad_pam_mod}
account     required      pam_deny.so

password    sufficient    ${ad_pam_mod} try_first_pass
password    sufficient    pam_tcb.so use_authtok shadow fork prefix=\$2y\$ count=8 write_to=tcb
password    required      pam_deny.so

${sess_lines}
EOF

        ln -sf "system-auth-${backend_suffix}" /etc/pam.d/system-auth
        ln -sf "system-auth-use_first_pass-${backend_suffix}" /etc/pam.d/system-auth-use_first_pass
        command -v control >/dev/null 2>&1 && control pam_mkhomedir enabled || true
    }

    switch_pam_to_winbind() {
        if ! has_pam_so "pam_winbind.so"; then
            apt-get install -y /lib64/security/pam_winbind.so || \
            apt-get install -y samba-winbind-clients samba-winbind task-auth-ad-winbind || true
        fi
        has_pam_so "pam_winbind.so" || return 1

        mkdir -p /etc/security
        cat > /etc/security/pam_winbind.conf <<'WBCONF'
[global]
debug = no
cached_login = yes
krb5_auth = no
mkhomedir = yes
WBCONF

        [ -f /etc/pam.d/system-auth-winbind ] && [ ! -f /etc/pam.d/system-auth-winbind.orig ] && \
            command cp -f /etc/pam.d/system-auth-winbind /etc/pam.d/system-auth-winbind.orig
        [ -f /etc/pam.d/system-auth-use_first_pass-winbind ] && [ ! -f /etc/pam.d/system-auth-use_first_pass-winbind.orig ] && \
            command cp -f /etc/pam.d/system-auth-use_first_pass-winbind /etc/pam.d/system-auth-use_first_pass-winbind.orig

        write_alt_hybrid_pam "winbind" "pam_winbind.so"

        local p_link p_tgt p_new
        for p_link in /etc/pam.d/system-auth*; do
            [ -L "$p_link" ] || continue
            p_tgt="$(readlink "$p_link" 2>/dev/null || true)"
            if [[ "$p_tgt" == *-sss* ]]; then
                p_new="${p_tgt//-sss/-winbind}"
                [ -f "/etc/pam.d/${p_new}" ] && ln -sf "$p_new" "$p_link"
            fi
        done
        return 0
    }

    wait_for_ad_dc() {
        local dc_ip="$1" max_wait="${2:-300}" elapsed=0
        while [ "$elapsed" -lt "$max_wait" ]; do
            if timeout 2 bash -c "exec 3<>/dev/tcp/${dc_ip}/389" 2>/dev/null && \
               timeout 2 bash -c "exec 3<>/dev/tcp/${dc_ip}/88" 2>/dev/null && \
               timeout 2 bash -c "exec 3<>/dev/tcp/${dc_ip}/445" 2>/dev/null; then
                exec 3<&- 3>&- 2>/dev/null || true
                sleep 5
                return 0
            fi
            sleep 3
            elapsed=$((elapsed + 3))
        done
        return 1
    }

    ensure_ad_daemon_ready() {
        local sample_user="${1:-hquser1}"
        if systemctl is-active --quiet sssd 2>/dev/null \
            && id "$sample_user" >/dev/null 2>&1 \
            && [ "$(su - "$sample_user" -c 'whoami' 2>/dev/null || true)" = "$sample_user" ]; then
            apply_safe_nsswitch "sss"
            has_pam_so "pam_sss.so" && write_alt_hybrid_pam "sss" "pam_sss.so"
            return 0
        fi
        if systemctl is-active --quiet winbind 2>/dev/null \
            && id "$sample_user" >/dev/null 2>&1 \
            && [ "$(su - "$sample_user" -c 'whoami' 2>/dev/null || true)" = "$sample_user" ]; then
            apply_safe_nsswitch "winbind"
            switch_pam_to_winbind || true
            return 0
        fi

        if [ ! -s /etc/krb5.keytab ] && net ads testjoin >/dev/null 2>&1; then
            net ads keytab create -U "${CLI_ADMIN_USER}%${CLI_ADMIN_PASS}" || true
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
        kdc = br-srv.${DOMAIN}
        admin_server = br-srv.${DOMAIN}
    }

[domain_realm]
    .${DOMAIN} = ${AD_REALM}
    ${DOMAIN} = ${AD_REALM}
EOF
        fi

        apt-get install -y sssd sssd-ad sssd-krb5 sssd-tools || true
        command rm -f /etc/systemd/system/sssd.service.d/ldb.conf || true
        local ldb_mod="" ldb_dir=""
        ldb_mod="$(find /usr/lib64/ldb /usr/lib/ldb /usr/lib64/sssd /usr/lib/sssd -maxdepth 4 -name 'memberof.so' 2>/dev/null | head -n 1 || true)"
        if [ -n "$ldb_mod" ]; then
            ldb_dir="$(dirname "$ldb_mod")"
            mkdir -p /etc/systemd/system/sssd.service.d
            printf '[Service]\nEnvironment=LDB_MODULES_PATH=%s\n' "$ldb_dir" > /etc/systemd/system/sssd.service.d/ldb.conf
        fi
        systemctl daemon-reload || true

        systemctl disable --now winbind || true
        local sock
        for sock in sssd-nss.socket sssd-pam.socket sssd-pam-priv.socket sssd-pac.socket sssd-autofs.socket sssd-sudo.socket sssd-ssh.socket sssd-ifp.socket; do
            systemctl stop "$sock" || true
            systemctl disable "$sock" || true
        done
        systemctl stop sssd || true

        mkdir -p /etc/sssd /etc/sssd/conf.d /var/lib/sss/db /var/lib/sss/pipes /var/log/sssd
        command rm -f /etc/sssd/conf.d/* || true
        command rm -rf /var/lib/sss/db/* || true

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
ad_server = br-srv.${DOMAIN}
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
        chown root:root /etc/sssd/sssd.conf || true
        id _sssd >/dev/null 2>&1 && chown -R _sssd:_sssd /var/lib/sss /var/log/sssd || true

        apply_safe_nsswitch "sss"
        if has_pam_so "pam_sss.so"; then
            write_alt_hybrid_pam "sss" "pam_sss.so"
        else
            [ -f /etc/pam.d/system-auth-sss ] && ln -sf system-auth-sss /etc/pam.d/system-auth
            [ -f /etc/pam.d/system-auth-use_first_pass-sss ] && ln -sf system-auth-use_first_pass-sss /etc/pam.d/system-auth-use_first_pass
        fi

        systemctl enable --now sssd || true
        systemctl restart sssd || true

        local w=0
        while [ "$w" -lt 6 ]; do
            if systemctl is-active --quiet sssd 2>/dev/null \
                && id "$sample_user" >/dev/null 2>&1 \
                && [ "$(su - "$sample_user" -c 'whoami' 2>/dev/null || true)" = "$sample_user" ]; then
                return 0
            fi
            sleep 1
            w=$((w + 1))
        done

        systemctl disable --now sssd || true
        apt-get install -y samba-winbind samba-winbind-clients || true

        mkdir -p /etc/samba
        cat > /etc/samba/smb.conf <<EOF
[global]
   workgroup = ${AD_WORKGROUP}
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
   idmap config ${AD_WORKGROUP} : backend = rid
   idmap config ${AD_WORKGROUP} : range = 10000-999999
EOF

        apply_safe_nsswitch "winbind"
        switch_pam_to_winbind || { TASK_ERR="pam_winbind.so missing after SSSD failure"; return 1; }

        systemctl enable --now winbind || true
        systemctl restart winbind || true

        w=0
        while [ "$w" -lt 10 ]; do
            if systemctl is-active --quiet winbind 2>/dev/null \
                && id "$sample_user" >/dev/null 2>&1 \
                && [ "$(su - "$sample_user" -c 'whoami' 2>/dev/null || true)" = "$sample_user" ]; then
                return 0
            fi
            sleep 1
            w=$((w + 1))
        done
        TASK_ERR="AD user lookup/login ($sample_user) failed via SSSD and Winbind"
        return 1
    }

    disable_krb5_popup() {
        local f
        for f in /etc/xdg/autostart/*krb5*.desktop /usr/share/autostart/*krb5*.desktop /home/*/.config/autostart/*krb5*.desktop; do
            [ -f "$f" ] && { grep -q '^Hidden=true' "$f" || echo "Hidden=true" >> "$f"; }
        done
        killall krb5-ticket-watcher krb5-auth-dialog || true
        if rpm -q krb5-ticket-watcher >/dev/null 2>&1; then
            apt-get remove -y krb5-ticket-watcher || true
        fi
    }

    # --- Role Execution Steps with Explicit Error Checks ---
    task_boot_prep() {
        fix_boot_hang
    }

    # ISP tasks
    task_isp_chrony() {
        ensure_local_ssh_ready "$ISP_SSH_USER" "$ISP_SSH_PORT" "$ISP_SSH_PASS" "y" || return 1
        systemctl stop systemd-timesyncd ntpd ntp || true
        systemctl disable systemd-timesyncd ntpd ntp || true
        local conf="/etc/chrony.conf"
        [ -f /etc/chrony/chrony.conf ] && conf="/etc/chrony/chrony.conf"

        local -a allow_nets=()
        local lc ln
        for lc in "${ISP_LOCAL_CIDRS[@]+"${ISP_LOCAL_CIDRS[@]}"}"; do
            ln="$(calc_net "$lc")"
            [ -n "$ln" ] && allow_nets+=("$ln")
        done
        allow_nets+=("$ISP_NET" "$HQ_RTR_WAN_NET" "$BR_RTR_WAN_NET" "$HQ_SRV_NET" "$BR_SRV_NET" "$HQ_CLI_NET")
        [ "$HAS_BR_FW" = "y" ] && allow_nets+=("$BR_FW_NET")

        {
            if [ -n "$ISP_NTP_UPSTREAM" ] && [ "${ISP_NTP_UPSTREAM,,}" != "none" ]; then
                echo "pool ${ISP_NTP_UPSTREAM} iburst"
            else
                echo "#pool pool.ntp.org iburst"
            fi
            echo "driftfile /var/lib/chrony/drift"
            echo "makestep 1.0 3"
            echo "rtcsync"
            echo "allow 0/0"
            printf '%s\n' "${allow_nets[@]}" | awk '!seen[$0]++ {print "allow " $0}'
            echo "local stratum ${ISP_STRATUM}"
        } > "$conf"

        systemctl enable --now chronyd || systemctl enable --now chrony || true
        systemctl restart chronyd || systemctl restart chrony || true
        sleep 2
        if ! systemctl is-active --quiet chronyd 2>/dev/null && ! systemctl is-active --quiet chrony 2>/dev/null; then
            TASK_ERR="chronyd server failed to start"
            return 1
        fi
        if ! chronyc -n tracking 2>/dev/null | grep -qiE 'Leap status[[:space:]]*:[[:space:]]*Normal'; then
            TASK_ERR="chronyd on ISP did not reach Normal state"
            return 1
        fi
        return 0
    }

    task_isp_nginx_proxy() {
        apt-get install -y nginx apache2-htpasswd || true
        if command -v htpasswd >/dev/null 2>&1; then
            htpasswd -bc /etc/nginx/.htpasswd "$ISP_WEB_LOGIN" "$ISP_WEB_PASS" || { TASK_ERR="htpasswd failed"; return 1; }
        else
            python3 -c 'import crypt, sys; print(sys.argv[1] + ":" + crypt.crypt(sys.argv[2], crypt.mksalt(crypt.METHOD_SHA512)))' "$ISP_WEB_LOGIN" "$ISP_WEB_PASS" > /etc/nginx/.htpasswd || { TASK_ERR="htpasswd generation failed"; return 1; }
        fi
        chown root:_nginx /etc/nginx/.htpasswd 2>/dev/null || chown root:nginx /etc/nginx/.htpasswd 2>/dev/null || true
        chmod 640 /etc/nginx/.htpasswd

        mkdir -p /etc/nginx/sites-available.d /etc/nginx/sites-enabled.d
        cat > /etc/nginx/sites-available.d/proxy.conf <<EOF
server {
    listen ${ISP_WEB_LISTEN_PORT};
    server_name web.${DOMAIN};
    auth_basic "Restricted Access";
    auth_basic_user_file /etc/nginx/.htpasswd;

    location / {
        proxy_pass http://${HQ_RTR_WAN_IP}:${ISP_WEB_UPSTREAM_PORT};
        proxy_http_version 1.1;
        proxy_set_header Host \$http_host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_set_header X-Forwarded-Host \$http_host;
        proxy_set_header X-Forwarded-Port \$server_port;
        proxy_redirect ~^http://([^/:]+)(/.*)\$ http://\$1:${ISP_WEB_LISTEN_PORT}\$2;
    }
}

server {
    listen ${ISP_DOCKER_LISTEN_PORT};
    server_name docker.${DOMAIN};

    location / {
        proxy_pass http://${BR_RTR_WAN_IP}:${ISP_DOCKER_UPSTREAM_PORT};
        proxy_http_version 1.1;
        proxy_set_header Host \$http_host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_set_header X-Forwarded-Host \$http_host;
        proxy_set_header X-Forwarded-Port \$server_port;
        proxy_redirect ~^http://([^/:]+)(/.*)\$ http://\$1:${ISP_DOCKER_LISTEN_PORT}\$2;
    }
}
EOF
        ln -sf /etc/nginx/sites-available.d/proxy.conf /etc/nginx/sites-enabled.d/proxy.conf
        if [ -f /etc/nginx/nginx.conf ] && ! grep -q 'sites-enabled\.d' /etc/nginx/nginx.conf; then
            sed -i '/http[[:space:]]*{/a \    include /etc/nginx/sites-enabled.d/*.conf;' /etc/nginx/nginx.conf
        fi
        if ! nginx -t; then
            TASK_ERR="nginx -t syntax check failed"
            return 1
        fi
        systemctl enable --now nginx || true
        systemctl restart nginx || true
        if ! systemctl is-active --quiet nginx 2>/dev/null; then
            TASK_ERR="nginx service failed to start"
            return 1
        fi
        return 0
    }

    # HQ-RTR tasks
    task_hq_rtr_prep() {
        ensure_local_ssh_ready "$HQ_RTR_SSH_USER" "$HQ_RTR_MGMT_SSH_PORT" "$HQ_RTR_SSH_PASS" "y" || return 1
        apply_etcnet_dns "$HQ_SRV_IP" "77.88.8.7" "$HQ_RTR_WAN_IF"
        setup_chrony_client "$ISP_IP" || return 1
        return 0
    }

    task_hq_rtr_dnat() {
        if ! ip link show "$HQ_RTR_WAN_IF" >/dev/null 2>&1; then
            TASK_ERR="WAN interface $HQ_RTR_WAN_IF not found"
            return 1
        fi
        if ! ip link show "$HQ_RTR_CLI_IF" >/dev/null 2>&1; then
            TASK_ERR="HQ-CLI interface $HQ_RTR_CLI_IF not found"
            return 1
        fi

        local f
        for f in /etc/net/sysctl.conf /etc/sysctl.conf; do
            if [ -f "$f" ] && grep -q '^[[:space:]]*net\.ipv4\.ip_forward' "$f"; then
                sed -i -E 's/^[[:space:]]*net\.ipv4\.ip_forward.*/net.ipv4.ip_forward = 1/' "$f"
            elif [ -f "$f" ]; then
                echo 'net.ipv4.ip_forward = 1' >> "$f"
            fi
        done
        sysctl -w net.ipv4.ip_forward=1 || { TASK_ERR="failed to enable net.ipv4.ip_forward"; return 1; }

        iptables -t nat -D PREROUTING -d "$HQ_RTR_WAN_IP" -p tcp --dport "$HQ_RTR_WEB_EXT" -j DNAT --to-destination "${HQ_SRV_IP}:${HQ_RTR_WEB_INT}" 2>/dev/null || true
        iptables -t nat -I PREROUTING 1 -d "$HQ_RTR_WAN_IP" -p tcp --dport "$HQ_RTR_WEB_EXT" -j DNAT --to-destination "${HQ_SRV_IP}:${HQ_RTR_WEB_INT}" || { TASK_ERR="iptables DNAT web rule failed"; return 1; }

        iptables -t nat -D PREROUTING -d "$HQ_RTR_WAN_IP" -p tcp --dport "$HQ_RTR_SSH_EXT" -j DNAT --to-destination "${HQ_SRV_IP}:${HQ_RTR_SSH_INT}" 2>/dev/null || true
        iptables -t nat -I PREROUTING 1 -d "$HQ_RTR_WAN_IP" -p tcp --dport "$HQ_RTR_SSH_EXT" -j DNAT --to-destination "${HQ_SRV_IP}:${HQ_RTR_SSH_INT}" || { TASK_ERR="iptables DNAT ssh rule failed"; return 1; }

        iptables -t nat -C POSTROUTING -s "$HQ_CLI_NET" -d "$HQ_SRV_IP" -j MASQUERADE 2>/dev/null || \
            iptables -t nat -A POSTROUTING -s "$HQ_CLI_NET" -d "$HQ_SRV_IP" -j MASQUERADE

        iptables -t nat -C POSTROUTING -o "$HQ_RTR_WAN_IF" -j MASQUERADE 2>/dev/null || \
            iptables -t nat -A POSTROUTING -o "$HQ_RTR_WAN_IF" -j MASQUERADE

        iptables -C FORWARD -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT 2>/dev/null || \
            iptables -I FORWARD 1 -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
        iptables -C FORWARD -i "$HQ_RTR_CLI_IF" -s "$HQ_CLI_NET" -o "$HQ_RTR_WAN_IF" -j ACCEPT 2>/dev/null || \
            iptables -I FORWARD 2 -i "$HQ_RTR_CLI_IF" -s "$HQ_CLI_NET" -o "$HQ_RTR_WAN_IF" -j ACCEPT
        iptables -C FORWARD -i "$HQ_RTR_CLI_IF" -s "$HQ_CLI_NET" -d "$HQ_SRV_NET" -j ACCEPT 2>/dev/null || \
            iptables -I FORWARD 3 -i "$HQ_RTR_CLI_IF" -s "$HQ_CLI_NET" -d "$HQ_SRV_NET" -j ACCEPT
        iptables -C FORWARD -d "$HQ_SRV_IP" -p tcp --dport "$HQ_RTR_WEB_INT" -j ACCEPT 2>/dev/null || \
            iptables -I FORWARD 4 -d "$HQ_SRV_IP" -p tcp --dport "$HQ_RTR_WEB_INT" -j ACCEPT
        iptables -C FORWARD -d "$HQ_SRV_IP" -p tcp --dport "$HQ_RTR_SSH_INT" -j ACCEPT 2>/dev/null || \
            iptables -I FORWARD 5 -d "$HQ_SRV_IP" -p tcp --dport "$HQ_RTR_SSH_INT" -j ACCEPT
        iptables -P FORWARD ACCEPT

        mkdir -p /etc/sysconfig /etc/iptables
        iptables-save > /etc/sysconfig/iptables
        iptables-save > /etc/iptables/iptables.rules
        systemctl enable --now iptables || true
        return 0
    }

    # BR-RTR tasks
    task_br_rtr_prep() {
        ensure_local_ssh_ready "$BR_RTR_SSH_USER" "$BR_RTR_MGMT_SSH_PORT" "$BR_RTR_SSH_PASS" "y" || return 1
        apply_etcnet_dns "$HQ_SRV_IP" "77.88.8.7" "$BR_RTR_WAN_IF"
        setup_chrony_client "$ISP_IP" || return 1
        return 0
    }

    task_br_rtr_dnat() {
        if ! ip link show "$BR_RTR_WAN_IF" >/dev/null 2>&1; then
            TASK_ERR="WAN interface $BR_RTR_WAN_IF not found"
            return 1
        fi

        local f
        for f in /etc/net/sysctl.conf /etc/sysctl.conf; do
            if [ -f "$f" ] && grep -q '^[[:space:]]*net\.ipv4\.ip_forward' "$f"; then
                sed -i -E 's/^[[:space:]]*net\.ipv4\.ip_forward.*/net.ipv4.ip_forward = 1/' "$f"
            elif [ -f "$f" ]; then
                echo 'net.ipv4.ip_forward = 1' >> "$f"
            fi
        done
        sysctl -w net.ipv4.ip_forward=1 || { TASK_ERR="failed to enable net.ipv4.ip_forward"; return 1; }

        iptables -t nat -D PREROUTING -d "$BR_RTR_WAN_IP" -p tcp --dport "$BR_RTR_DOC_EXT" -j DNAT --to-destination "${BR_SRV_IP}:${BR_RTR_DOC_INT}" 2>/dev/null || true
        iptables -t nat -I PREROUTING 1 -d "$BR_RTR_WAN_IP" -p tcp --dport "$BR_RTR_DOC_EXT" -j DNAT --to-destination "${BR_SRV_IP}:${BR_RTR_DOC_INT}" || { TASK_ERR="iptables DNAT docker rule failed"; return 1; }

        iptables -t nat -D PREROUTING -d "$BR_RTR_WAN_IP" -p tcp --dport "$BR_RTR_SSH_EXT" -j DNAT --to-destination "${BR_SRV_IP}:${BR_RTR_SSH_INT}" 2>/dev/null || true
        iptables -t nat -I PREROUTING 1 -d "$BR_RTR_WAN_IP" -p tcp --dport "$BR_RTR_SSH_EXT" -j DNAT --to-destination "${BR_SRV_IP}:${BR_RTR_SSH_INT}" || { TASK_ERR="iptables DNAT ssh rule failed"; return 1; }

        iptables -t nat -C POSTROUTING -o "$BR_RTR_WAN_IF" -j MASQUERADE 2>/dev/null || \
            iptables -t nat -A POSTROUTING -o "$BR_RTR_WAN_IF" -j MASQUERADE
        iptables -P FORWARD ACCEPT

        mkdir -p /etc/sysconfig /etc/iptables
        iptables-save > /etc/sysconfig/iptables
        iptables-save > /etc/iptables/iptables.rules
        systemctl enable --now iptables || true
        return 0
    }

    # HQ-SRV tasks
    task_hq_srv_dns_chrony() {
        ensure_local_ssh_ready "$HQ_SRV_SSH_USER" "$HQ_SRV_SSH_PORT" "$HQ_SRV_SSH_PASS" "y" || return 1
        apply_etcnet_dns "127.0.0.1" "77.88.8.7" ""

        local -a zfiles=()
        local zf
        for zf in "/etc/bind/zone/${DOMAIN}" "/var/lib/bind/etc/bind/zone/${DOMAIN}"; do
            [ -f "$zf" ] && zfiles+=("$zf")
        done
        if [ "${#zfiles[@]}" -eq 0 ] && [ -d /etc/bind/zone ]; then
            local azf
            azf="$(find /etc/bind/zone -maxdepth 1 -type f -name "*${DOMAIN}*" 2>/dev/null | head -n 1 || true)"
            [ -n "$azf" ] && zfiles+=("$azf")
        fi

        if [ "${#zfiles[@]}" -gt 0 ]; then
            local -a entries=(
                "_ldap._tcp.dc._msdcs.${DOMAIN}.|IN SRV 0 100 389 br-srv.${DOMAIN}."
                "_ldap._tcp.${DOMAIN}.|IN SRV 0 100 389 br-srv.${DOMAIN}."
                "_kerberos._tcp.${DOMAIN}.|IN SRV 0 100 88 br-srv.${DOMAIN}."
                "_kerberos._udp.${DOMAIN}.|IN SRV 0 100 88 br-srv.${DOMAIN}."
                "_kerberos.${DOMAIN}.|IN TXT \"${AD_REALM}\""
            )
            local e rk rv
            for zf in "${zfiles[@]}"; do
                for e in "${entries[@]}"; do
                    IFS='|' read -r rk rv <<< "$e"
                    grep -qF "$rk" "$zf" || printf '%-34s %s\n' "$rk" "$rv" >> "$zf"
                done
            done
            systemctl restart bind || systemctl restart named || true
        fi

        setup_chrony_client "$ISP_IP" || return 1
        return 0
    }

    task_hq_srv_raid() {
        local -a raw_arr=() valid_disks=()
        local d_item
        IFS=',' read -ra raw_arr <<< "$HQ_RAID_DISKS"
        for d_item in "${raw_arr[@]+"${raw_arr[@]}"}"; do
            d_item="${d_item//[[:space:]]/}"
            [ -z "$d_item" ] && continue
            [[ "$d_item" != /dev/* ]] && d_item="/dev/${d_item}"
            [ -b "$d_item" ] && valid_disks+=("$d_item")
        done

        local dev_cnt="${#valid_disks[@]}"
        if [ "$dev_cnt" -lt 2 ]; then
            TASK_ERR="need at least 2 valid block devices (got: $HQ_RAID_DISKS)"
            return 1
        fi

        modprobe md_mod raid0 raid1 raid456 raid10 || true
        umount -f "$HQ_RAID_FOLDER" || true
        mdadm --stop /dev/md0 || true
        mdadm --zero-superblock --force "${valid_disks[@]}" || true
        wipefs --all --force "${valid_disks[@]}" || true

        if ! printf 'y\n' | mdadm --create /dev/md0 --level="$HQ_RAID_LEVEL" --raid-devices="$dev_cnt" "${valid_disks[@]}" --force; then
            TASK_ERR="mdadm --create /dev/md0 failed"
            return 1
        fi

        mkdir -p /etc/mdadm
        {
            echo "DEVICE partitions"
            mdadm --detail --scan | awk '/^ARRAY/'
        } > /etc/mdadm.conf
        command cp -f /etc/mdadm.conf /etc/mdadm/mdadm.conf

        if ! mkfs.ext4 -F /dev/md0; then
            TASK_ERR="mkfs.ext4 /dev/md0 failed"
            return 1
        fi
        udevadm settle 2>/dev/null || sleep 2

        local raid_uuid
        raid_uuid="$(blkid -s UUID -o value /dev/md0 2>/dev/null || true)"
        mkdir -p "$HQ_RAID_FOLDER"
        sed -i "\|[[:space:]]${HQ_RAID_FOLDER}[[:space:]]|d" /etc/fstab
        sed -i '\|^/dev/md0[[:space:]]|d' /etc/fstab

        if [ -n "$raid_uuid" ]; then
            echo "UUID=${raid_uuid} ${HQ_RAID_FOLDER} ext4 defaults 0 0" >> /etc/fstab
        else
            echo "/dev/md0 ${HQ_RAID_FOLDER} ext4 defaults 0 0" >> /etc/fstab
        fi
        if ! mount -a || ! mountpoint -q "$HQ_RAID_FOLDER"; then
            TASK_ERR="failed to mount $HQ_RAID_FOLDER"
            return 1
        fi
        chmod 755 "$HQ_RAID_FOLDER"
        return 0
    }

    task_hq_srv_nfs() {
        local clean_sub="${HQ_NFS_FOLDER#/}"
        local full_nfs="${HQ_RAID_FOLDER%/}/${clean_sub}"

        chmod 755 "$HQ_RAID_FOLDER" || true
        mkdir -p "$full_nfs"
        chmod 1777 "$full_nfs"

        touch /etc/exports
        sed -i "\|^${full_nfs}[[:space:]]|d" /etc/exports
        if [ "$HQ_CLI_NET" != "$HQ_SRV_NET" ]; then
            echo "${full_nfs} ${HQ_CLI_NET}(rw,sync,no_subtree_check,no_root_squash,insecure) ${HQ_SRV_NET}(rw,sync,no_subtree_check,no_root_squash,insecure)" >> /etc/exports
        else
            echo "${full_nfs} ${HQ_CLI_NET}(rw,sync,no_subtree_check,no_root_squash,insecure)" >> /etc/exports
        fi

        control rpcbind server || true
        systemctl enable --now rpcbind nfs-server || true
        if ! exportfs -ra; then
            TASK_ERR="exportfs -ra failed"
            return 1
        fi
        systemctl restart nfs-server || true
        if ! systemctl is-active --quiet nfs-server 2>/dev/null; then
            TASK_ERR="nfs-server failed to start"
            return 1
        fi
        if ! exportfs -v | grep -qF "$full_nfs"; then
            TASK_ERR="$full_nfs missing from active exportfs table"
            return 1
        fi
        return 0
    }

    task_hq_srv_web() {
        mount_iso_source "$HQ_ISO_PATH" || return 1
        ISO_FOUND_INDEX="$(find "$ISO_MOUNT" -maxdepth 6 -type f \( -iname 'index.php' -o -iname 'index.ph*' \) 2>/dev/null | head -n 1 || true)"
        ISO_FOUND_DUMP="$(find "$ISO_MOUNT" -maxdepth 6 -type f \( -iname '*.sql' -o -iname '*.sq*' \) 2>/dev/null | head -n 1 || true)"
        ISO_FOUND_LOGO="$(find "$ISO_MOUNT" -maxdepth 6 -type f \( -iname 'logo.png' -o -iname 'logo.pn*' \) 2>/dev/null | head -n 1 || true)"
        if [ -z "$ISO_FOUND_INDEX" ]; then
            TASK_ERR="index.php not found in $HQ_ISO_PATH"
            return 1
        fi

        local ps
        case "$HQ_DBMS" in
            postgresql)
                for ps in "apache2-mod_php8.3 php8.3-pgsql php8.3-pdo_pgsql" "apache2-mod_php8.2 php8.2-pgsql php8.2-pdo_pgsql" "apache2-mod_php8.1 php8.1-pgsql php8.1-pdo_pgsql" "apache2-mod_php8 php8-pgsql"; do
                    apt-get install -y $ps >/dev/null 2>&1 && break
                done
                ;;
            sqlite)
                for ps in "apache2-mod_php8.3 php8.3-pdo_sqlite php8.3-sqlite3" "apache2-mod_php8.2 php8.2-pdo_sqlite php8.2-sqlite3" "apache2-mod_php8.1 php8.1-pdo_sqlite php8.1-sqlite3" "apache2-mod_php8 php8-pdo_sqlite"; do
                    apt-get install -y $ps >/dev/null 2>&1 && break
                done
                ;;
            *)
                for ps in "apache2-mod_php8.3 php8.3-mysqlnd-mysqli" "apache2-mod_php8.2 php8.2-mysqlnd-mysqli" "apache2-mod_php8.1 php8.1-mysqlnd-mysqli" "apache2-mod_php8 php8-mysqlnd-mysqli"; do
                    apt-get install -y $ps >/dev/null 2>&1 && break
                done
                ;;
        esac

        local web_src web_root="/var/www/html" wf
        web_src="$(dirname "$ISO_FOUND_INDEX")"
        mkdir -p "$web_root"
        command rm -f "${web_root}/index.html" "${web_root}/mod2_db_shim.php"
        while read -r wf; do
            [ -f "$wf" ] && command cp -f "$wf" "${web_root}/"
        done < <(find "$web_src" -maxdepth 1 -type f ! -iname '*.sq*')
        command cp -f "$ISO_FOUND_INDEX" "${web_root}/index.php"
        [ -n "$ISO_FOUND_LOGO" ] && command cp -f "$ISO_FOUND_LOGO" "${web_root}/logo.png"
        chmod 644 "${web_root}/"* || true

        local php_db_host="localhost"
        local php_db_name="$HQ_DB_NAME"
        local php_db_port="$HQ_DB_PORT"

        case "$HQ_DBMS" in
            mariadb|mysql)
                if [ -z "$ISO_FOUND_DUMP" ]; then
                    TASK_ERR=".sql dump not found in $HQ_ISO_PATH"
                    return 1
                fi
                ensure_mariadb_running || return 1

                local sp="${HQ_DB_PASS//\'/\'\'}"
                if ! mariadb "${MDB_CONN_ARGS[@]}" <<SQL
CREATE DATABASE IF NOT EXISTS \`${HQ_DB_NAME}\`;
CREATE USER IF NOT EXISTS '${HQ_DB_USER}'@'localhost' IDENTIFIED BY '${sp}';
ALTER USER '${HQ_DB_USER}'@'localhost' IDENTIFIED BY '${sp}';
GRANT ALL PRIVILEGES ON \`${HQ_DB_NAME}\`.* TO '${HQ_DB_USER}'@'localhost';
CREATE USER IF NOT EXISTS '${HQ_DB_USER}'@'127.0.0.1' IDENTIFIED BY '${sp}';
ALTER USER '${HQ_DB_USER}'@'127.0.0.1' IDENTIFIED BY '${sp}';
GRANT ALL PRIVILEGES ON \`${HQ_DB_NAME}\`.* TO '${HQ_DB_USER}'@'127.0.0.1';
FLUSH PRIVILEGES;
SQL
                then
                    TASK_ERR="${HQ_DBMS_LABEL} user/database creation failed"
                    return 1
                fi

                local cdump
                cdump="$(mktemp /tmp/mod2_dump_XXXXXX.sql)"
                sed -E -e '1s/^\xEF\xBB\xBF//' -e 's/\r$//' -e '/^[[:space:]]*CREATE[[:space:]]+DATABASE[[:space:]]+/Id' -e '/^[[:space:]]*USE[[:space:]]+`?[a-zA-Z0-9_-]+`?[[:space:]]*;/Id' "$ISO_FOUND_DUMP" > "$cdump"
                if ! mariadb "${MDB_CONN_ARGS[@]}" "$HQ_DB_NAME" < "$cdump"; then
                    command rm -f "$cdump"
                    TASK_ERR="SQL dump import into $HQ_DB_NAME failed"
                    return 1
                fi
                command rm -f "$cdump"
                php_db_port="3306"
                ;;
            postgresql)
                if [ -z "$ISO_FOUND_DUMP" ]; then
                    TASK_ERR=".sql dump not found in $HQ_ISO_PATH"
                    return 1
                fi
                ensure_postgres_running || return 1

                local psql_cmd="" cand_p
                for cand_p in "$(command -v psql 2>/dev/null || true)" /usr/bin/psql /usr/lib64/pgsql/bin/psql /usr/lib/pgsql/bin/psql /usr/pgsql-*/bin/psql; do
                    if [ -n "$cand_p" ] && [ -x "$cand_p" ]; then
                        psql_cmd="$cand_p"
                        break
                    fi
                done
                [ -n "$psql_cmd" ] || psql_cmd="psql"

                local pg_sp="${HQ_DB_PASS//\'/\'\'}"
                local pg_role_sql
                pg_role_sql="$(mktemp /tmp/mod2_pgrole_XXXXXX.sql)"
                cat > "$pg_role_sql" <<SQL
DO \$\$
BEGIN
   IF NOT EXISTS (SELECT FROM pg_catalog.pg_roles WHERE rolname = '${HQ_DB_USER}') THEN
      CREATE ROLE "${HQ_DB_USER}" LOGIN SUPERUSER PASSWORD '${pg_sp}';
   ELSE
      ALTER ROLE "${HQ_DB_USER}" WITH LOGIN SUPERUSER PASSWORD '${pg_sp}';
   END IF;
END
\$\$;
SQL
                chmod 644 "$pg_role_sql"
                if ! runuser -u postgres -- "$psql_cmd" -v ON_ERROR_STOP=1 -f "$pg_role_sql" >/dev/null 2>&1; then
                    command rm -f "$pg_role_sql"
                    TASK_ERR="PostgreSQL role ${HQ_DB_USER} creation failed"
                    return 1
                fi
                command rm -f "$pg_role_sql"

                if ! runuser -u postgres -- "$psql_cmd" -tAc "SELECT 1 FROM pg_database WHERE datname='${HQ_DB_NAME}'" 2>/dev/null | grep -q 1; then
                    if ! runuser -u postgres -- "$psql_cmd" -v ON_ERROR_STOP=1 -c "CREATE DATABASE \"${HQ_DB_NAME}\" OWNER \"${HQ_DB_USER}\";" >/dev/null 2>&1; then
                        TASK_ERR="PostgreSQL database ${HQ_DB_NAME} creation failed"
                        return 1
                    fi
                fi

                local pg_dump_tmp
                pg_dump_tmp="$(mktemp /tmp/mod2_pgdump_XXXXXX.sql)"
                python3 - "$ISO_FOUND_DUMP" "$pg_dump_tmp" <<'PYPGSQL'
import re, sys

src_path, dst_path = sys.argv[1], sys.argv[2]
raw = open(src_path, 'rb').read().decode('utf-8-sig', errors='replace').replace('\r\n', '\n').replace('\r', '\n')

# Remove MySQL conditional comments and database/lock statements
raw = re.sub(r'/\*M?!\d+[\s\S]*?\*/\s*;?', '', raw)
lines = []
for line in raw.split('\n'):
    st = line.strip()
    if re.match(r'^(CREATE\s+DATABASE|USE\s+|LOCK\s+TABLES|UNLOCK\s+TABLES|\\connect\b)', st, re.I):
        continue
    lines.append(line)
sql = '\n'.join(lines)

# Convert backticks to double quotes
sql = sql.replace('`', '"')

# Convert CREATE TABLE blocks cleanly for PostgreSQL
def fix_create_table(m):
    head, body, tail = m.group(1), m.group(2), m.group(3)
    has_auto_pk = False
    out_parts = []
    # Split top-level comma items inside CREATE TABLE
    parts = []
    cur = []
    depth = 0
    in_str = False
    prev = ''
    for ch in body:
        if ch == "'" and prev != '\\':
            in_str = not in_str
        if not in_str:
            if ch == '(':
                depth += 1
            elif ch == ')':
                depth -= 1
            elif ch == ',' and depth == 0:
                parts.append(''.join(cur))
                cur = []
                prev = ch
                continue
        cur.append(ch)
        prev = ch
    if cur:
        parts.append(''.join(cur))

    for part in parts:
        p = part.strip()
        if not p:
            continue
        if re.search(r'\bAUTO_INCREMENT\b', p, re.I):
            has_auto_pk = True
            p = re.sub(r'\b(?:big|medium|small|tiny)?int(?:\(\d+\))?(?:\s+UNSIGNED)?(?:\s+NOT\s+NULL)?\s+AUTO_INCREMENT(?:\s+PRIMARY\s+KEY)?', 'INTEGER GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY', p, flags=re.I)
        if has_auto_pk and re.match(r'^PRIMARY\s+KEY\s*\(', p, re.I):
            continue
        if re.match(r'^(?:UNIQUE\s+)?(?:KEY|INDEX)\s+', p, re.I):
            continue
        p = re.sub(r'\btinyint\(1\)', 'smallint', p, flags=re.I)
        p = re.sub(r'\b(?:big|medium|small|tiny)?int\(\d+\)', 'integer', p, flags=re.I)
        p = re.sub(r'\bUNSIGNED\b', '', p, flags=re.I)
        p = re.sub(r'\bZEROFILL\b', '', p, flags=re.I)
        p = re.sub(r'\bCHARACTER\s+SET\s+\S+', '', p, flags=re.I)
        p = re.sub(r'\bCOLLATE\s+\S+', '', p, flags=re.I)
        p = re.sub(r'\bON\s+UPDATE\s+CURRENT_TIMESTAMP(?:\(\d*\))?', '', p, flags=re.I)
        p = re.sub(r"\bCOMMENT\s+'(?:\\'|[^'])*'", '', p, flags=re.I)
        p = re.sub(r'\bdatetime\b', 'timestamp', p, flags=re.I)
        p = re.sub(r'\b(?:long|medium|tiny)text\b', 'text', p, flags=re.I)
        p = re.sub(r'\b(?:long|medium|tiny)?blob\b', 'bytea', p, flags=re.I)
        p = re.sub(r'\bdouble\b', 'double precision', p, flags=re.I)
        out_parts.append('  ' + p.strip())

    return f"{head}\n" + ",\n".join(out_parts) + "\n);"

sql = re.sub(
    r'(CREATE\s+TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?[^\(\n]+\()([\s\S]*?)(\)\s*[^;]*;)',
    fix_create_table,
    sql,
    flags=re.I
)

# Convert MySQL backslash-escaped single quotes inside strings to SQL standard ''
sql = sql.replace("\\'", "''")

open(dst_path, 'w', encoding='utf-8').write(sql)
PYPGSQL
                chmod 644 "$pg_dump_tmp"
                local pg_imp_err=""
                if ! pg_imp_err="$(runuser -u postgres -- "$psql_cmd" -v ON_ERROR_STOP=1 -d "$HQ_DB_NAME" -f "$pg_dump_tmp" 2>&1)"; then
                    command rm -f "$pg_dump_tmp"
                    pg_imp_err="$(tr '\n' ' ' <<< "$pg_imp_err" | head -c 160)"
                    TASK_ERR="PostgreSQL SQL dump import into $HQ_DB_NAME failed (${pg_imp_err})"
                    return 1
                fi
                command rm -f "$pg_dump_tmp"
                php_db_port="5432"
                ;;
            sqlite)
                local sqlite_dir="/var/lib/sqlite"
                local sqlite_file="${sqlite_dir}/${HQ_DB_NAME}.db"
                mkdir -p "$sqlite_dir"
                command rm -f "$sqlite_file"
                if [ -n "$ISO_FOUND_DUMP" ]; then
                    local sq_dump_tmp
                    sq_dump_tmp="$(mktemp /tmp/mod2_sqdump_XXXXXX.sql)"
                    python3 - "$ISO_FOUND_DUMP" "$sq_dump_tmp" <<'PYSQLITE'
import re, sys

src_path, dst_path = sys.argv[1], sys.argv[2]
raw = open(src_path, 'rb').read().decode('utf-8-sig', errors='replace').replace('\r\n', '\n').replace('\r', '\n')

raw = re.sub(r'/\*M?!\d+[\s\S]*?\*/\s*;?', '', raw)
lines = []
for line in raw.split('\n'):
    st = line.strip()
    if re.match(r'^(CREATE\s+DATABASE|USE\s+|LOCK\s+TABLES|UNLOCK\s+TABLES|SET\s+)', st, re.I):
        continue
    lines.append(line)
sql = '\n'.join(lines)

def fix_sqlite_table(m):
    head, body = m.group(1), m.group(2)
    has_auto_pk = False
    out_parts = []
    parts = []
    cur = []
    depth = 0
    in_str = False
    prev = ''
    for ch in body:
        if ch == "'" and prev != '\\':
            in_str = not in_str
        if not in_str:
            if ch == '(':
                depth += 1
            elif ch == ')':
                depth -= 1
            elif ch == ',' and depth == 0:
                parts.append(''.join(cur))
                cur = []
                prev = ch
                continue
        cur.append(ch)
        prev = ch
    if cur:
        parts.append(''.join(cur))

    for part in parts:
        p = part.strip()
        if not p:
            continue
        if re.search(r'\bAUTO_INCREMENT\b', p, re.I):
            has_auto_pk = True
            p = re.sub(r'\b(?:big|medium|small|tiny)?int(?:\(\d+\))?(?:\s+UNSIGNED)?(?:\s+NOT\s+NULL)?\s+AUTO_INCREMENT(?:\s+PRIMARY\s+KEY)?', 'INTEGER PRIMARY KEY AUTOINCREMENT', p, flags=re.I)
        if has_auto_pk and re.match(r'^PRIMARY\s+KEY\s*\(', p, re.I):
            continue
        if re.match(r'^(?:UNIQUE\s+)?(?:KEY|INDEX)\s+', p, re.I):
            continue
        p = re.sub(r'\b(?:big|medium|small|tiny)?int\(\d+\)', 'INTEGER', p, flags=re.I)
        p = re.sub(r'\bUNSIGNED\b', '', p, flags=re.I)
        p = re.sub(r'\bZEROFILL\b', '', p, flags=re.I)
        p = re.sub(r'\bCHARACTER\s+SET\s+\S+', '', p, flags=re.I)
        p = re.sub(r'\bCOLLATE\s+\S+', '', p, flags=re.I)
        p = re.sub(r'\bON\s+UPDATE\s+CURRENT_TIMESTAMP(?:\(\d*\))?', '', p, flags=re.I)
        p = re.sub(r"\bCOMMENT\s+'(?:\\'|[^'])*'", '', p, flags=re.I)
        out_parts.append('  ' + p.strip())

    return f"{head}\n" + ",\n".join(out_parts) + "\n);"

sql = re.sub(
    r'(CREATE\s+TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?[^\(\n]+\()([\s\S]*?)(\)\s*[^;]*;)',
    fix_sqlite_table,
    sql,
    flags=re.I
)

sql = sql.replace("\\'", "''")
open(dst_path, 'w', encoding='utf-8').write(sql)
PYSQLITE
                    local sq_imp_err=""
                    if ! sq_imp_err="$(sqlite3 "$sqlite_file" < "$sq_dump_tmp" 2>&1)"; then
                        command rm -f "$sq_dump_tmp"
                        sq_imp_err="$(tr '\n' ' ' <<< "$sq_imp_err" | head -c 160)"
                        TASK_ERR="SQLite dump import into ${sqlite_file} failed (${sq_imp_err})"
                        return 1
                    fi
                    command rm -f "$sq_dump_tmp"
                else
                    sqlite3 "$sqlite_file" "VACUUM;" || { TASK_ERR="failed to initialize SQLite database ${sqlite_file}"; return 1; }
                fi
                chown -R _apache2:_apache2 "$sqlite_dir" 2>/dev/null || chown -R apache:apache "$sqlite_dir" 2>/dev/null || chmod 777 "$sqlite_dir"
                chmod 666 "$sqlite_file" 2>/dev/null || true
                php_db_name="$sqlite_file"
                ;;
        esac

        python3 - "${web_root}/index.php" "$php_db_host" "$php_db_name" "$HQ_DB_USER" "$HQ_DB_PASS" "$php_db_port" <<'PYEOF'
import re, sys
p, h, d, u, pw, prt = sys.argv[1:7]
txt = open(p, 'r', encoding='utf-8', errors='replace').read()
sq = lambda v: "'" + v.replace("\\", "\\\\").replace("'", "\\'") + "'"
pats = [
    (r"(?m)^([ \t]*\$(?:servername|server|host|db_?host)[ \t]*=[ \t]*)(['\"]).*?\2([ \t]*;)", sq(h)),
    (r"(?m)^([ \t]*\$(?:dbname|db_?name|database|db_?file)[ \t]*=[ \t]*)(['\"]).*?\2([ \t]*;)", sq(d)),
    (r"(?m)^([ \t]*\$(?:username|user|db_?user)[ \t]*=[ \t]*)(['\"]).*?\2([ \t]*;)", sq(u)),
    (r"(?m)^([ \t]*\$(?:password|pass|db_?pass)[ \t]*=[ \t]*)(['\"]).*?\2([ \t]*;)", sq(pw)),
]
if prt and prt != "0":
    pats.append((r"(?m)^([ \t]*\$(?:port|db_?port)[ \t]*=[ \t]*)(['\"]?)\d+\2([ \t]*;)", prt))
for pat, val in pats:
    txt, _ = re.subn(pat, lambda m: m.group(1) + val + m.group(3), txt)
def repl_pg_conn(m):
    s = m.group(2)
    s = re.sub(r'\bhost=[^\s"\']+', f'host={h}', s)
    if prt and prt != "0":
        s = re.sub(r'\bport=\d+', f'port={prt}', s)
    s = re.sub(r'\bdbname=[^\s"\']+', f'dbname={d}', s)
    s = re.sub(r'\buser=[^\s"\']+', f'user={u}', s)
    s = re.sub(r'\bpassword=[^\s"\']+', f'password={pw}', s)
    return m.group(1) + s + m.group(3)
txt = re.sub(r'(pg_connect\s*\(\s*["\'])([^"\']+)(["\']\s*\))', repl_pg_conn, txt)
open(p, 'w', encoding='utf-8').write(txt)
PYEOF

        # Attach PDO-backed mysqli compatibility shim when PostgreSQL or SQLite is chosen for a mysqli-based PHP page
        if { [ "$HQ_DBMS" = "postgresql" ] || [ "$HQ_DBMS" = "sqlite" ]; } && grep -qiE 'mysqli' "${web_root}/index.php"; then
            cat > "${web_root}/mod2_db_shim.php" <<'PHPSHIM'
<?php
if (!class_exists('mysqli', false)) {
    define('MYSQLI_ASSOC', 1);
    define('MYSQLI_NUM', 2);
    define('MYSQLI_BOTH', 3);

    class mysqli_result {
        private $rows = [];
        private $pos = 0;
        public $num_rows = 0;

        public function __construct($stmt) {
            if ($stmt instanceof PDOStatement) {
                $this->rows = $stmt->fetchAll(PDO::FETCH_ASSOC);
                $this->num_rows = count($this->rows);
            }
        }

        public function fetch_assoc() {
            if ($this->pos >= $this->num_rows) return null;
            return $this->rows[$this->pos++];
        }

        public function fetch_row() {
            $r = $this->fetch_assoc();
            return $r === null ? null : array_values($r);
        }

        public function fetch_array($mode = MYSQLI_BOTH) {
            $r = $this->fetch_assoc();
            if ($r === null) return null;
            if ($mode === MYSQLI_ASSOC) return $r;
            if ($mode === MYSQLI_NUM) return array_values($r);
            return array_merge($r, array_values($r));
        }

        public function fetch_all($mode = MYSQLI_NUM) {
            if ($mode === MYSQLI_ASSOC) return $this->rows;
            return array_map('array_values', $this->rows);
        }

        public function free() { $this->rows = []; }
        public function close() { $this->rows = []; }
    }

    class mysqli {
        public $pdo = null;
        public $connect_error = null;
        public $connect_errno = 0;
        public $error = '';
        public $errno = 0;
        public $insert_id = 0;
        public $affected_rows = 0;

        public function __construct($host = 'localhost', $user = '', $pass = '', $db = '', $port = 0) {
            $driver = getenv('MOD2_DB_DRIVER') ?: 'pgsql';
            try {
                if ($driver === 'sqlite') {
                    $this->pdo = new PDO('sqlite:' . $db);
                } else {
                    $p = $port ? (int)$port : 5432;
                    $dsn = "pgsql:host={$host};port={$p};dbname={$db}";
                    $this->pdo = new PDO($dsn, $user, $pass);
                }
                $this->pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
            } catch (Throwable $e) {
                $this->connect_error = $e->getMessage();
                $this->connect_errno = 1;
            }
        }

        private function adapt_sql($sql) {
            $s = str_replace('`', '"', $sql);
            return $s;
        }

        public function query($sql) {
            if (!$this->pdo) return false;
            try {
                $s = $this->adapt_sql($sql);
                $stmt = $this->pdo->query($s);
                if ($stmt === false) return false;
                $this->affected_rows = $stmt->rowCount();
                if ($stmt->columnCount() > 0) {
                    return new mysqli_result($stmt);
                }
                return true;
            } catch (Throwable $e) {
                $this->error = $e->getMessage();
                $this->errno = 1;
                return false;
            }
        }

        public function real_escape_string($str) {
            if (!$this->pdo) return addslashes((string)$str);
            $q = $this->pdo->quote((string)$str);
            return substr($q, 1, -1);
        }

        public function set_charset($cs) { return true; }
        public function close() { $this->pdo = null; return true; }
    }

    function mysqli_connect($h = 'localhost', $u = '', $p = '', $d = '', $port = 0) {
        return new mysqli($h, $u, $p, $d, $port);
    }
    function mysqli_connect_error() { return ''; }
    function mysqli_query($link, $sql) { return $link instanceof mysqli ? $link->query($sql) : false; }
    function mysqli_fetch_assoc($res) { return $res instanceof mysqli_result ? $res->fetch_assoc() : null; }
    function mysqli_fetch_array($res, $m = MYSQLI_BOTH) { return $res instanceof mysqli_result ? $res->fetch_array($m) : null; }
    function mysqli_fetch_row($res) { return $res instanceof mysqli_result ? $res->fetch_row() : null; }
    function mysqli_num_rows($res) { return $res instanceof mysqli_result ? $res->num_rows : 0; }
    function mysqli_real_escape_string($link, $s) { return $link instanceof mysqli ? $link->real_escape_string($s) : addslashes((string)$s); }
    function mysqli_set_charset($link, $cs) { return true; }
    function mysqli_error($link) { return $link instanceof mysqli ? $link->error : ''; }
    function mysqli_close($link) { return $link instanceof mysqli ? $link->close() : true; }
}
PHPSHIM
            chmod 644 "${web_root}/mod2_db_shim.php"
            python3 - "${web_root}/index.php" <<'PYSHIMWRAP'
import sys
p = sys.argv[1]
txt = open(p, 'r', encoding='utf-8', errors='replace').read()
inc = "<?php require_once __DIR__ . '/mod2_db_shim.php'; ?>\n"
if "mod2_db_shim.php" not in txt:
    txt = inc + txt
open(p, 'w', encoding='utf-8').write(txt)
PYSHIMWRAP
        fi

        local ap_f
        for ap_f in /etc/httpd2/conf/ports-available/http.conf /etc/httpd2/conf/ports-enabled/http.conf /etc/httpd2/conf/httpd2.conf; do
            [ -f "$ap_f" ] || continue
            if grep -Eq '^[[:space:]]*Listen[[:space:]]+[0-9]+' "$ap_f"; then
                sed -i -E "s/^([[:space:]]*Listen[[:space:]]+)[0-9]+/\1${HQ_WEB_PORT}/" "$ap_f"
            fi
        done
        for ap_f in /etc/httpd2/conf/sites-available/*.conf /etc/httpd2/conf/sites-enabled/*.conf; do
            [ -f "$ap_f" ] || continue
            sed -i -E "s/<VirtualHost \*:[0-9]+>/<VirtualHost *:${HQ_WEB_PORT}>/g" "$ap_f"
            if [ "$HQ_DBMS" = "sqlite" ]; then
                grep -q 'MOD2_DB_DRIVER' "$ap_f" || sed -i "/<VirtualHost/a \    SetEnv MOD2_DB_DRIVER sqlite" "$ap_f"
            elif [ "$HQ_DBMS" = "postgresql" ]; then
                grep -q 'MOD2_DB_DRIVER' "$ap_f" || sed -i "/<VirtualHost/a \    SetEnv MOD2_DB_DRIVER pgsql" "$ap_f"
            fi
        done

        systemctl enable --now httpd2 || true
        systemctl restart httpd2 || true
        if ! systemctl is-active --quiet httpd2 2>/dev/null; then
            TASK_ERR="httpd2 failed to start on port ${HQ_WEB_PORT}"
            return 1
        fi
        if ! curl -fsS -m 5 "http://127.0.0.1:${HQ_WEB_PORT}/" >/dev/null 2>&1; then
            TASK_ERR="httpd2 not responding on http://127.0.0.1:${HQ_WEB_PORT}/"
            return 1
        fi
        return 0
    }

    # BR-SRV tasks
    task_br_srv_samba() {
        local dc_short
        dc_short="$(hostname -s 2>/dev/null || echo "br-srv")"

        if [ ! -f /var/lib/samba/private/sam.ldb ]; then
            hostnamectl set-hostname "${dc_short}.${DOMAIN}"
            echo "nameserver ${HQ_SRV_IP}" > /etc/resolv.conf
            apt-get install -y task-samba-dc || true
            systemctl stop samba smb nmb winbind bind named systemd-resolved || true
            command rm -f /etc/samba/smb.conf
            command rm -rf /var/lib/samba /var/cache/samba
            mkdir -p /var/lib/samba/sysvol
            if ! samba-tool domain provision --use-rfc2307 \
                --realm="$AD_REALM" --domain="$AD_WORKGROUP" \
                --adminpass="$BR_ADMIN_PASS" --dns-backend=SAMBA_INTERNAL \
                --server-role=dc --option="dns forwarder = ${HQ_SRV_IP}"; then
                TASK_ERR="samba-tool domain provision failed"
                return 1
            fi
            command cp -f /var/lib/samba/private/krb5.conf /etc/krb5.conf
            apply_etcnet_dns "127.0.0.1" "$HQ_SRV_IP" ""
            systemctl enable --now samba || true
            sleep 3
        else
            if [ -f /etc/samba/smb.conf ]; then
                grep -Eq '^[[:space:]]*dns forwarder' /etc/samba/smb.conf \
                    && sed -i -E "s/^[[:space:]]*dns forwarder.*/\tdns forwarder = ${HQ_SRV_IP}/" /etc/samba/smb.conf \
                    || sed -i "/\[global\]/a \\\tdns forwarder = ${HQ_SRV_IP}" /etc/samba/smb.conf
            fi
            systemctl stop bind named systemd-resolved || true
            systemctl enable --now samba || true
            systemctl restart samba || true
            sleep 2
        fi

        if ! systemctl is-active --quiet samba 2>/dev/null; then
            TASK_ERR="samba AD DC service failed to start"
            return 1
        fi

        samba-tool domain passwordsettings set \
            --min-pwd-length=8 \
            --account-lockout-threshold=5 \
            --account-lockout-duration=30 \
            --reset-account-lockout-after=30 || true

        samba-tool group list 2>/dev/null | grep -qx "$BR_GROUP" || samba-tool group add "$BR_GROUP" || { TASK_ERR="failed to create group $BR_GROUP"; return 1; }

        local idx=1 un
        while [ "$idx" -le "$BR_USER_COUNT" ]; do
            un="${BR_USER_PREFIX}${idx}"
            if ! samba-tool user show "$un" >/dev/null 2>&1; then
                samba-tool user create "$un" "$BR_USER_PASS" || { TASK_ERR="failed to create AD user $un"; return 1; }
            fi
            samba-tool user enable "$un" || true
            samba-tool user setexpiry "$un" --noexpiry || true
            samba-tool group addmembers "$BR_GROUP" "$un" || true
            idx=$((idx + 1))
        done

        apply_etcnet_dns "127.0.0.1" "$HQ_SRV_IP" ""
        host -t A "hq-srv.${DOMAIN}" 127.0.0.1 >/dev/null 2>&1 || \
            samba-tool dns add 127.0.0.1 "$DOMAIN" hq-srv A "$HQ_SRV_IP" -U "Administrator%${BR_ADMIN_PASS}" || true

        setup_chrony_client "$ISP_IP" || return 1
        return 0
    }

    task_br_srv_docker() {
        mount_iso_source "$BR_ISO_PATH" || return 1
        ISO_FOUND_COMPOSE="$(find_compose_in_iso || true)"

        if ! systemctl enable --now docker; then
            TASK_ERR="docker service failed to start"
            return 1
        fi
        local docker_dir="/root/testapp"
        mkdir -p "$docker_dir"

        local -a ftars=() limgs=()
        local tf lo iname
        mapfile -t ftars < <(find "$ISO_MOUNT" -maxdepth 6 -type f \( -iname '*.tar' -o -iname '*.tar.gz' -o -iname '*.tgz' -o -iname '*.ta' \) 2>/dev/null)
        for tf in "${ftars[@]+"${ftars[@]}"}"; do
            if lo="$(docker load -i "$tf" 2>&1)"; then
                iname="$(awk '/Loaded image:/{print $3}' <<< "$lo")"
                [ -n "$iname" ] && limgs+=("$iname")
            fi
        done

        local used_fallback=0
        if [ -n "$ISO_FOUND_COMPOSE" ] && [ -f "$ISO_FOUND_COMPOSE" ]; then
            local comp_src_dir item
            comp_src_dir="$(dirname "$ISO_FOUND_COMPOSE")"
            while IFS= read -r -d '' item; do
                case "${item,,}" in
                    *.tar|*.tar.gz|*.tgz|*.ta) continue ;;
                esac
                command cp -a "$item" "$docker_dir/" 2>/dev/null || true
            done < <(find "$comp_src_dir" -mindepth 1 -maxdepth 1 -print0 2>/dev/null)
            [ -d "${ISO_MOUNT}/docker" ] && command cp -a "${ISO_MOUNT}/docker/." "$docker_dir/" 2>/dev/null || true

            command cp -f "$ISO_FOUND_COMPOSE" "${docker_dir}/compose.yaml"
            python3 - "${docker_dir}/compose.yaml" "$BR_DOCKER_PORT" <<'PYPORT'
import re, sys
p, new_port = sys.argv[1], sys.argv[2]
txt = open(p, 'r', encoding='utf-8', errors='replace').read()
def repl_port(m):
    pre, bind_ip, _old_host, cont_port, post = m.groups()
    if cont_port in ('3306', '5432', '6379'):
        return m.group(0)
    return f"{pre}{bind_ip or ''}{new_port}:{cont_port}{post}"
txt = re.sub(
    r'(?m)^([ \t]*-[ \t]*["\x27]?)((?:\d{1,3}\.){3}\d{1,3}:)?(\d{2,5}):(\d{2,5})(["\x27]?[ \t]*)$',
    repl_port,
    txt
)
open(p, 'w', encoding='utf-8').write(txt)
PYPORT
        else
            used_fallback=1
            [ -d "${ISO_MOUNT}/docker" ] && command cp -a "${ISO_MOUNT}/docker/." "$docker_dir/" 2>/dev/null || true
            local img_s="" img_pg="" img_my="" img_d="" im
            for im in "${limgs[@]+"${limgs[@]}"}"; do
                case "${im,,}" in
                    *postgres*) [ -z "$img_pg" ] && img_pg="$im" ;;
                    *maria*|*mysql*) [ -z "$img_my" ] && img_my="$im" ;;
                    *) img_s="$im" ;;
                esac
            done
            if [ -z "$img_s" ] && [ "${#limgs[@]}" -eq 0 ]; then
                TASK_ERR="no docker images or compose.yaml found in $BR_ISO_PATH"
                return 1
            fi
            img_s="${img_s:-site:latest}"

            local inspect_out="" iprt="80" ddbt="" dp
            dp="$(docker image inspect "$img_s" --format '{{range $k,$v := .Config.ExposedPorts}}{{$k}} {{end}}' 2>/dev/null | awk '{sub(/\/.*/,"",$1); print $1}' || true)"
            [[ "$dp" =~ ^[0-9]+$ ]] && iprt="$dp"

            inspect_out="$(docker run --rm --entrypoint python3 "$img_s" -c '
import os, re, importlib.util

roots = [d for d in ("/app", "/src", "/code", "/opt") if os.path.isdir(d)] or ["/"]
choices = []
port_found = ""
mariadb_uses_pg = 0
for r in roots:
    for dp, dns, fns in os.walk(r):
        if any(x in dp for x in ("/proc", "/sys", "/dev", "/usr", "/lib", "/etc", "/var", "site-packages", "__pycache__")):
            continue
        for fn in fns:
            if not fn.endswith(".py"):
                continue
            fp = os.path.join(dp, fn)
            try:
                txt = open(fp, "r", encoding="utf-8", errors="ignore").read()
            except Exception:
                continue
            for m in re.finditer(r"DB_TYPE[^\n]*?(?:==|in)\s*[\[\(\{]?([^\n\]\)\}:]+)", txt):
                for lit in re.findall(r"[\x27\"]([a-zA-Z0-9_-]+)[\x27\"]", m.group(1)):
                    v = lit.lower()
                    if v in ("mariadb", "mysql", "postgresql", "postgres", "sqlite", "sqlite3") and v not in choices:
                        choices.append(v)
            if re.search(r"mariadb[\s\S]{0,260}postgres", txt, re.I):
                mariadb_uses_pg = 1
            if not port_found and ("8000" in txt or "uvicorn" in txt or "fastapi" in txt):
                port_found = "8000"

mods = [m for m in ("mariadb", "pymysql", "mysql", "aiomysql", "psycopg2", "psycopg", "asyncpg", "aiosqlite") if importlib.util.find_spec(m)]
print("CHOICES=" + ",".join(choices))
print("MODS=" + ",".join(mods))
print("PORT=" + port_found)
print("MDB_PG=" + str(mariadb_uses_pg))
' 2>/dev/null || true)"

            local found_choices found_mods found_port found_mdb_pg
            found_choices="$(awk -F= '/^CHOICES=/{print $2}' <<< "$inspect_out")"
            found_mods="$(awk -F= '/^MODS=/{print $2}' <<< "$inspect_out")"
            found_port="$(awk -F= '/^PORT=/{print $2}' <<< "$inspect_out")"
            found_mdb_pg="$(awk -F= '/^MDB_PG=/{print $2}' <<< "$inspect_out")"
            [ "$iprt" = "80" ] && [[ "$found_port" =~ ^[0-9]+$ ]] && iprt="$found_port"

            if [ -n "$img_pg" ]; then
                img_d="$img_pg"
            elif [ -n "$img_my" ]; then
                img_d="$img_my"
            fi

            local sqlite_choice="" ch
            for ch in ${found_choices//,/ }; do
                if [ "$ch" = "sqlite" ] || [ "$ch" = "sqlite3" ]; then
                    sqlite_choice="$ch"
                    break
                fi
            done

            if [[ "${img_d,,}" == *postgres* ]]; then
                for ch in ${found_choices//,/ }; do
                    if [ "$ch" = "postgresql" ] || [ "$ch" = "postgres" ]; then
                        ddbt="$ch"
                        break
                    fi
                done
                ddbt="${ddbt:-postgresql}"
            elif [[ "${img_d,,}" == *maria* ]] || [[ "${img_d,,}" == *mysql* ]]; then
                if [ "${found_mdb_pg:-0}" = "1" ] && [ -n "$sqlite_choice" ]; then
                    img_d=""
                    ddbt="$sqlite_choice"
                elif ! grep -qwE 'mariadb|pymysql|mysql|aiomysql' <<< "$found_mods" && grep -qwE 'asyncpg|psycopg' <<< "$found_mods" && [ -n "$sqlite_choice" ]; then
                    img_d=""
                    ddbt="$sqlite_choice"
                else
                    for ch in ${found_choices//,/ }; do
                        if [ "$ch" = "mariadb" ] || [ "$ch" = "mysql" ]; then
                            ddbt="$ch"
                            break
                        fi
                    done
                    ddbt="${ddbt:-mariadb}"
                fi
            else
                ddbt="${sqlite_choice:-sqlite}"
            fi

            local dbp="3306"
            [[ "${ddbt,,}" == *postgres* ]] && dbp="5432"

            if [[ "${img_d,,}" == *postgres* ]]; then
                cat > "${docker_dir}/compose.yaml" <<EOF
services:
  db:
    image: ${img_d}
    restart: unless-stopped
    environment:
      POSTGRES_DB: testdb1
      POSTGRES_USER: test1c
      POSTGRES_PASSWORD: ${BR_ADMIN_PASS}
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U test1c -d testdb1"]
      interval: 3s
      timeout: 3s
      retries: 20
    volumes: [db_data:/var/lib/postgresql/data]
  site:
    image: ${img_s}
    restart: unless-stopped
    depends_on:
      db:
        condition: service_healthy
    environment:
      DB_TYPE: ${ddbt}
      DB_HOST: db
      DB_PORT: "${dbp}"
      DB_NAME: testdb1
      DB_USER: test1c
      DB_PASS: ${BR_ADMIN_PASS}
      DB_PASSWORD: ${BR_ADMIN_PASS}
      POSTGRES_HOST: db
      POSTGRES_PORT: "${dbp}"
      POSTGRES_DB: testdb1
      POSTGRES_USER: test1c
      POSTGRES_PASSWORD: ${BR_ADMIN_PASS}
    ports: ["${BR_DOCKER_PORT}:${iprt}"]
volumes: {db_data: {}}
EOF
            elif [ -n "$img_d" ]; then
                cat > "${docker_dir}/compose.yaml" <<EOF
services:
  db:
    image: ${img_d}
    restart: unless-stopped
    environment:
      MARIADB_ROOT_PASSWORD: ${BR_ADMIN_PASS}
      MARIADB_DATABASE: testdb1
      MARIADB_USER: test1c
      MARIADB_PASSWORD: ${BR_ADMIN_PASS}
      MYSQL_ROOT_PASSWORD: ${BR_ADMIN_PASS}
      MYSQL_DATABASE: testdb1
      MYSQL_USER: test1c
      MYSQL_PASSWORD: ${BR_ADMIN_PASS}
    healthcheck:
      test: ["CMD-SHELL", "mariadb-admin ping -h 127.0.0.1 -u root -p${BR_ADMIN_PASS} || mysqladmin ping -h 127.0.0.1 -u root -p${BR_ADMIN_PASS}"]
      interval: 3s
      timeout: 3s
      retries: 20
    volumes: [db_data:/var/lib/mysql]
  site:
    image: ${img_s}
    restart: unless-stopped
    depends_on:
      db:
        condition: service_healthy
    environment:
      DB_TYPE: ${ddbt}
      DB_HOST: db
      DB_PORT: "${dbp}"
      DB_NAME: testdb1
      DB_USER: test1c
      DB_PASS: ${BR_ADMIN_PASS}
      DB_PASSWORD: ${BR_ADMIN_PASS}
      MYSQL_HOST: db
      MYSQL_PORT: "${dbp}"
      MYSQL_DB: testdb1
      MYSQL_USER: test1c
      MYSQL_PASSWORD: ${BR_ADMIN_PASS}
    ports: ["${BR_DOCKER_PORT}:${iprt}"]
volumes: {db_data: {}}
EOF
            else
                cat > "${docker_dir}/compose.yaml" <<EOF
services:
  site:
    image: ${img_s}
    restart: unless-stopped
    environment:
      DB_TYPE: ${ddbt}
      DB_NAME: /app/data/testdb1.db
    volumes: [db_data:/app/data]
    ports: ["${BR_DOCKER_PORT}:${iprt}"]
volumes: {db_data: {}}
EOF
            fi
        fi

        local up_err=""
        if ! up_err="$(cd "$docker_dir" && docker compose -f compose.yaml -p testapp up -d --force-recreate --remove-orphans 2>&1)"; then
            TASK_ERR="docker compose up failed: $(tail -n 1 <<< "$up_err")"
            return 1
        fi

        local ws=0 cok=0 pok=0 es rs bad_s tried_dbts=" "
        while [ "$ws" -lt 60 ]; do
            es="$(cd "$docker_dir" && docker compose -f compose.yaml -p testapp config --services 2>/dev/null | sort)"
            rs="$(cd "$docker_dir" && docker compose -f compose.yaml -p testapp ps --status running --services 2>/dev/null | sort)"
            bad_s="$(cd "$docker_dir" && docker compose -f compose.yaml -p testapp ps --format '{{.Service}}:{{.State}}' 2>/dev/null | grep -vi ':running$' || true)"
            [ -n "$es" ] && [ "$es" = "$rs" ] && [ -z "$bad_s" ] && pok=1 || pok=0
            curl -fsS -m 3 "http://127.0.0.1:${BR_DOCKER_PORT}" >/dev/null 2>&1 && cok=1 || cok=0
            [ "$pok" -eq 1 ] && [ "$cok" -eq 1 ] && break

            if [ "$used_fallback" -eq 1 ] && [ "$cok" -eq 0 ] && grep -q 'DB_TYPE:' "${docker_dir}/compose.yaml"; then
                local slogs cur_t cand_t next_t=""
                slogs="$(cd "$docker_dir" && docker compose -f compose.yaml -p testapp logs --tail 25 site 2>&1 || true)"
                if grep -qiE 'Unsupported DB_TYPE|rejected SSL upgrade|ConnectionRefusedError' <<< "$slogs"; then
                    cur_t="$(awk '/DB_TYPE:/{print $2; exit}' "${docker_dir}/compose.yaml" | tr -d "\"'")"
                    [[ "$tried_dbts" == *" ${cur_t} "* ]] || tried_dbts+="${cur_t} "
                    for cand_t in mariadb mysql postgresql postgres sqlite sqlite3; do
                        if [[ "$tried_dbts" != *" ${cand_t} "* ]]; then
                            next_t="$cand_t"
                            tried_dbts+="${cand_t} "
                            break
                        fi
                    done
                    if [ -n "$next_t" ]; then
                        if [ "$next_t" = "sqlite" ] || [ "$next_t" = "sqlite3" ]; then
                            local cur_img cur_ports
                            cur_img="$(awk '/^[[:space:]]*image:/{img=$2} END{print img}' "${docker_dir}/compose.yaml")"
                            cur_ports="$(grep -E 'ports:' "${docker_dir}/compose.yaml" | tail -n 1 | xargs)"
                            cat > "${docker_dir}/compose.yaml" <<EOF
services:
  site:
    image: ${cur_img}
    restart: unless-stopped
    environment:
      DB_TYPE: ${next_t}
      DB_NAME: /app/data/testdb1.db
    volumes: [db_data:/app/data]
    ${cur_ports}
volumes: {db_data: {}}
EOF
                            (cd "$docker_dir" && docker compose -f compose.yaml -p testapp up -d --force-recreate --remove-orphans) >/dev/null 2>&1 || true
                        else
                            sed -i -E "s/^([[:space:]]*DB_TYPE:[[:space:]]*).*/\1${next_t}/" "${docker_dir}/compose.yaml"
                            (cd "$docker_dir" && docker compose -f compose.yaml -p testapp up -d --force-recreate site) >/dev/null 2>&1 || true
                        fi
                    fi
                fi
            fi

            sleep 2
            ws=$((ws + 2))
        done

        if [ "$pok" -eq 1 ] && [ "$cok" -eq 0 ]; then
            local lp
            lp="$(cd "$docker_dir" && docker compose -f compose.yaml -p testapp logs --tail 40 site 2>/dev/null | grep -oE 'http://0\.0\.0\.0:[0-9]+' | tail -n 1 | awk -F':' '{print $NF}' || true)"
            if [ -n "$lp" ] && validate_port "$lp" && ! grep -q "${BR_DOCKER_PORT}:${lp}" "${docker_dir}/compose.yaml"; then
                sed -i -E "s/([\"']?${BR_DOCKER_PORT}):[0-9]+([\"']?)/\1:${lp}\2/g" "${docker_dir}/compose.yaml"
                (cd "$docker_dir" && docker compose -f compose.yaml -p testapp up -d --force-recreate) || true
                sleep 3
                curl -fsS -m 3 "http://127.0.0.1:${BR_DOCKER_PORT}" >/dev/null 2>&1 && cok=1 || cok=0
            fi
        fi

        if [ "$pok" -ne 1 ]; then
            local fail_detail
            fail_detail="$(cd "$docker_dir" && docker compose -f compose.yaml -p testapp logs --tail 10 site 2>/dev/null | grep -Evi '^[[:space:]]*$' | tail -n 2 | tr '\n' ' ' || true)"
            TASK_ERR="services not running (${bad_s:-unknown})${fail_detail:+ | $fail_detail}"
            return 1
        fi
        if [ "$cok" -ne 1 ]; then
            TASK_ERR="containers running, but HTTP :${BR_DOCKER_PORT} not responding"
            return 1
        fi
        return 0
    }

    task_br_srv_ansible() {
        local ans_dir="/etc/ansible" ans_key="/root/.ssh/ansible"
        mkdir -p "$(dirname "$ans_key")" "$ans_dir"
        chmod 700 "$(dirname "$ans_key")"
        [ -f "$ans_key" ] || ssh-keygen -t ed25519 -f "$ans_key" -N ""

        local -a targets=(
            "${ANS_HQ_SRV_USER}|${ANS_HQ_SRV_PASS}|${HQ_SRV_IP}|${ANS_HQ_SRV_PORT}"
            "${ANS_HQ_CLI_USER}|${ANS_HQ_CLI_PASS}|${HQ_CLI_IP}|${ANS_HQ_CLI_PORT}"
            "${ANS_HQ_RTR_USER}|${ANS_HQ_RTR_PASS}|${HQ_RTR_WAN_IP}|${ANS_HQ_RTR_PORT}"
            "${ANS_BR_RTR_USER}|${ANS_BR_RTR_PASS}|${BR_RTR_WAN_IP}|${ANS_BR_RTR_PORT}"
        )
        local t_item t_u t_pw t_ip t_p attempt
        for t_item in "${targets[@]}"; do
            IFS='|' read -r t_u t_pw t_ip t_p <<< "$t_item"
            for attempt in 1 2 3; do
                if sshpass -p "$t_pw" ssh-copy-id -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
                    -o ConnectTimeout=5 -o IdentitiesOnly=yes -o PreferredAuthentications=password \
                    -o PubkeyAuthentication=no -i "${ans_key}.pub" -p "$t_p" "${t_u}@${t_ip}" >/dev/null 2>&1; then
                    break
                fi
                sleep 2
            done
        done

        cat > "${ans_dir}/ansible.cfg" <<EOF
[defaults]
inventory = ${ans_dir}/hosts
host_key_checking = False
interpreter_python = /usr/bin/python3
deprecation_warnings = False

[ssh_connection]
ssh_args = -o IdentitiesOnly=yes -o StrictHostKeyChecking=no
EOF

        cat > "${ans_dir}/hosts" <<EOF
[servers]
hq-srv ansible_host=${HQ_SRV_IP} ansible_user=${ANS_HQ_SRV_USER} ansible_port=${ANS_HQ_SRV_PORT}

[clients]
hq-cli ansible_host=${HQ_CLI_IP} ansible_user=${ANS_HQ_CLI_USER} ansible_port=${ANS_HQ_CLI_PORT}

[routers]
hq-rtr ansible_host=${HQ_RTR_WAN_IP} ansible_user=${ANS_HQ_RTR_USER} ansible_port=${ANS_HQ_RTR_PORT}
br-rtr ansible_host=${BR_RTR_WAN_IP} ansible_user=${ANS_BR_RTR_USER} ansible_port=${ANS_BR_RTR_PORT}

[all:vars]
ansible_python_interpreter=/usr/bin/python3
ansible_ssh_private_key_file=${ans_key}
EOF

        local ping_out=""
        for attempt in 1 2 3; do
            ping_out="$(cd "$ans_dir" && ansible all -m ping 2>&1 || true)"
            if ! grep -Eq 'UNREACHABLE|FAILED!' <<< "$ping_out" && grep -q 'SUCCESS' <<< "$ping_out"; then
                return 0
            fi
            sleep 3
        done

        local bad_hosts bad_reason
        bad_hosts="$(awk '/UNREACHABLE|FAILED!/{print $1}' <<< "$ping_out" | tr '\n' ',' | sed 's/,$//')"
        bad_reason="$(grep -oE '"msg": "[^"]+"' <<< "$ping_out" | head -n 1 || true)"
        TASK_ERR="ansible ping failed for: ${bad_hosts:-unknown}${bad_reason:+ ($bad_reason)}"
        return 1
    }

    # HQ-CLI tasks
    task_hq_cli_prep_ntp() {
        ensure_local_ssh_ready "$CLI_SSH_USER" "$CLI_SSH_PORT" "$CLI_SSH_PASS" "y" || return 1
        setup_chrony_client "$ISP_IP" || return 1
        return 0
    }

    task_hq_cli_nfs() {
        apt-get install -y gvfs-backend-nfs gvfs-backends >/dev/null 2>&1 || apt-get install -y gvfs-nfs >/dev/null 2>&1 || true
        control rpcbind server || true
        systemctl enable --now rpcbind || true

        mkdir -p "$CLI_NFS_LOC_DIR"
        chmod 777 "$CLI_NFS_LOC_DIR"
        sed -i "\|[[:space:]]${CLI_NFS_LOC_DIR}[[:space:]]|d" /etc/fstab
        echo "${HQ_SRV_IP}:${CLI_NFS_SRV_DIR} ${CLI_NFS_LOC_DIR} nfs defaults,_netdev 0 0" >> /etc/fstab

        local mnt_err=""
        mnt_err="$(mount -a 2>&1 || true)"
        if ! mountpoint -q "$CLI_NFS_LOC_DIR"; then
            mnt_err="$(mount -t nfs -o vers=3,nolock "${HQ_SRV_IP}:${CLI_NFS_SRV_DIR}" "$CLI_NFS_LOC_DIR" 2>&1 || true)"
        fi

        local bm="nfs://${HQ_SRV_IP}${CLI_NFS_SRV_DIR} NFS_HQ_SRV" uh
        mkdir -p /etc/skel/.config/gtk-3.0
        touch /etc/skel/.config/gtk-3.0/bookmarks
        grep -qxF "$bm" /etc/skel/.config/gtk-3.0/bookmarks || echo "$bm" >> /etc/skel/.config/gtk-3.0/bookmarks
        for uh in /home/*; do
            [ -d "$uh" ] || continue
            mkdir -p "${uh}/.config/gtk-3.0"
            touch "${uh}/.config/gtk-3.0/bookmarks"
            grep -qxF "$bm" "${uh}/.config/gtk-3.0/bookmarks" || echo "$bm" >> "${uh}/.config/gtk-3.0/bookmarks"
            chown -R "$(stat -c '%u:%g' "$uh")" "${uh}/.config/gtk-3.0" || true
        done

        if ! mountpoint -q "$CLI_NFS_LOC_DIR"; then
            TASK_ERR="NFS ${HQ_SRV_IP}:${CLI_NFS_SRV_DIR} -> $CLI_NFS_LOC_DIR failed${mnt_err:+: $mnt_err}"
            return 1
        fi
        return 0
    }

    task_hq_cli_browser() {
        ensure_alt_noarch_repo
        apt-get install -y yandex-browser || apt-get install -y yandex-browser-stable || true
        if ! command -v yandex-browser >/dev/null 2>&1 && ! command -v yandex-browser-stable >/dev/null 2>&1 && ! rpm -q yandex-browser-stable >/dev/null 2>&1; then
            TASK_ERR="yandex-browser package not installed"
            return 1
        fi
        return 0
    }

    task_hq_cli_sites() {
        if ! getent ahostsv4 "web.${DOMAIN}" >/dev/null 2>&1; then
            grep -q "web.${DOMAIN}" /etc/hosts 2>/dev/null || echo "${ISP_IP} web.${DOMAIN}" >> /etc/hosts
        fi
        if ! getent ahostsv4 "docker.${DOMAIN}" >/dev/null 2>&1; then
            grep -q "docker.${DOMAIN}" /etc/hosts 2>/dev/null || echo "${ISP_IP} docker.${DOMAIN}" >> /etc/hosts
        fi
        return 0
    }

    task_hq_cli_download() {
        local tmp_dl dl_ok=0 u_try
        tmp_dl="$(mktemp /tmp/mod2_dl_XXXXXX)"
        for u_try in "$CLI_DL_URL" "$CLI_DL_FALLBACK" "https://raw.githubusercontent.com/p-q1/n2/main/Проверка.txt"; do
            [ -n "$u_try" ] || continue
            if curl -fsSL --globoff --connect-timeout 6 --max-time 20 "$u_try" -o "$tmp_dl" 2>/dev/null && [ -s "$tmp_dl" ]; then
                dl_ok=1
                break
            fi
        done

        if [ "$dl_ok" -ne 1 ]; then
            command rm -f "$tmp_dl"
            TASK_ERR="failed to download Проверка.txt from $CLI_DL_URL or fallback"
            return 1
        fi

        local fname="Проверка.txt" uh uname xdg_desk
        mkdir -p /etc/skel/Desktop /root/Desktop
        command cp -f "$tmp_dl" "/etc/skel/Desktop/${fname}"
        command cp -f "$tmp_dl" "/root/Desktop/${fname}"
        chmod 644 "/etc/skel/Desktop/${fname}" "/root/Desktop/${fname}"
        if [ -d "/etc/skel/Рабочий стол" ]; then
            command cp -f "$tmp_dl" "/etc/skel/Рабочий стол/${fname}"
            chmod 644 "/etc/skel/Рабочий стол/${fname}"
        fi

        for uh in /home/*; do
            [ -d "$uh" ] || continue
            uname="$(basename "$uh")"
            xdg_desk="$(su - "$uname" -c 'xdg-user-dir DESKTOP' 2>/dev/null || true)"
            if [ -n "$xdg_desk" ] && [[ "$xdg_desk" == "$uh"* ]]; then
                mkdir -p "$xdg_desk"
                command cp -f "$tmp_dl" "${xdg_desk}/${fname}"
                chmod 644 "${xdg_desk}/${fname}"
                chown -R "$(stat -c '%u:%g' "$uh")" "$xdg_desk" 2>/dev/null || true
            fi
            if [ -d "${uh}/Рабочий стол" ]; then
                command cp -f "$tmp_dl" "${uh}/Рабочий стол/${fname}"
                chmod 644 "${uh}/Рабочий стол/${fname}"
                chown -R "$(stat -c '%u:%g' "$uh")" "${uh}/Рабочий стол" 2>/dev/null || true
            fi
            if [ -d "${uh}/Desktop" ] || [ ! -d "${uh}/Рабочий стол" ]; then
                mkdir -p "${uh}/Desktop"
                command cp -f "$tmp_dl" "${uh}/Desktop/${fname}"
                chmod 644 "${uh}/Desktop/${fname}"
                chown -R "$(stat -c '%u:%g' "$uh")" "${uh}/Desktop" 2>/dev/null || true
            fi
        done

        command rm -f "$tmp_dl"
        return 0
    }

    task_hq_cli_ad_sudo() {
        local cname
        cname="$(hostname -s 2>/dev/null || echo hq-cli)"
        chronyc makestep || true

        local cdns="$HQ_SRV_IP" bdns="$BR_SRV_IP"
        if command -v host >/dev/null 2>&1; then
            if ! host -t SRV "_ldap._tcp.${DOMAIN}" "$HQ_SRV_IP" >/dev/null 2>&1; then
                if host -t SRV "_ldap._tcp.${DOMAIN}" "$BR_SRV_IP" >/dev/null 2>&1; then
                    cdns="$BR_SRV_IP"
                    bdns="$HQ_SRV_IP"
                fi
            fi
        fi
        apply_etcnet_dns "$cdns" "$bdns" ""
        grep -q "br-srv.${DOMAIN}" /etc/hosts 2>/dev/null || echo "${BR_SRV_IP} br-srv.${DOMAIN} br-srv" >> /etc/hosts
        hostnamectl set-hostname "${cname}.${DOMAIN}" || true

        if ! wait_for_ad_dc "$BR_SRV_IP" 300; then
            TASK_ERR="AD DC at $BR_SRV_IP (ports 389/88/445) unreachable after 300s"
            return 1
        fi

        if ! net ads testjoin >/dev/null 2>&1; then
            mkdir -p /etc/samba
            cat > /etc/samba/smb.conf <<EOF
[global]
   workgroup = ${AD_WORKGROUP}
   realm = ${AD_REALM}
   security = ads
   kerberos method = secrets and keytab
EOF
            net ads join -U "${CLI_ADMIN_USER}%${CLI_ADMIN_PASS}" -S "br-srv.${DOMAIN}" >/dev/null 2>&1 || \
            net ads join -U "${CLI_ADMIN_USER}%${CLI_ADMIN_PASS}" -S "$BR_SRV_IP" >/dev/null 2>&1 || \
            system-auth write ad "$DOMAIN" "$cname" "$AD_WORKGROUP" "$CLI_ADMIN_USER" "$CLI_ADMIN_PASS" >/dev/null 2>&1 || true
        fi

        if ! net ads testjoin >/dev/null 2>&1; then
            TASK_ERR="net ads join to $DOMAIN failed"
            return 1
        fi

        ensure_ad_daemon_ready "hquser1" || return 1
        disable_krb5_popup

        control sudo public || true
        local hq_gid=""
        hq_gid="$(getent group "$CLI_SUDO_GROUP" 2>/dev/null | cut -d: -f3 || true)"
        [ -z "$hq_gid" ] && hq_gid="$(getent group "${CLI_SUDO_GROUP}@${DOMAIN}" 2>/dev/null | cut -d: -f3 || true)"
        if [ -z "$hq_gid" ] && id hquser1 >/dev/null 2>&1; then
            local pg ag g
            pg="$(id -g hquser1)"
            ag="$(id -G hquser1)"
            for g in $ag; do
                [ "$g" != "$pg" ] && { hq_gid="$g"; break; }
            done
        fi

        local -a rcmds=() carr=()
        local rc cc fp
        IFS=',' read -ra carr <<< "$CLI_SUDO_CMDS"
        for rc in "${carr[@]+"${carr[@]}"}"; do
            cc="$(echo "$rc" | xargs)"
            [ -z "$cc" ] && continue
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

        local cspec="" idx=0 item
        for item in "${rcmds[@]+"${rcmds[@]}"}"; do
            [ "$idx" -eq 0 ] && cspec="$item" || cspec="${cspec}, ${item}"
            idx=$((idx + 1))
        done

        local sf="/etc/sudoers.d/hq_restricted"
        if [ -n "$hq_gid" ]; then
            printf '%%#%s ALL=(root) %s\n' "$hq_gid" "$cspec" > "$sf"
        else
            printf '%%%s ALL=(root) %s\n' "$CLI_SUDO_GROUP" "$cspec" > "$sf"
        fi
        chmod 0440 "$sf"
        if ! visudo -cf "$sf"; then
            command rm -f "$sf"
            TASK_ERR="visudo syntax check failed for $sf"
            return 1
        fi

        if ! ensure_dbus_healthy; then
            TASK_ERR="dbus.service failed health check"
            return 1
        fi
        return 0
    }

    verify_internet_access() {
        if ! ip -4 route show default 2>/dev/null | grep -q '^default'; then
            local rfile gw_val
            for rfile in /etc/net/ifaces/*/ipv4route; do
                [ -f "$rfile" ] || continue
                gw_val="$(awk '/^default[[:space:]]+via[[:space:]]+/{print $3; exit}' "$rfile" 2>/dev/null || true)"
                if [ -n "$gw_val" ] && validate_ip "$gw_val"; then
                    ip route add default via "$gw_val" 2>/dev/null || true
                    break
                fi
            done
        fi
        if [ ! -s /etc/resolv.conf ] || ! grep -q '^nameserver' /etc/resolv.conf 2>/dev/null; then
            apply_etcnet_dns "$HQ_SRV_IP" "77.88.8.7" ""
        elif ! grep -qE 'nameserver[[:space:]]+(77\.88\.8\.[78]|8\.8\.8\.8|1\.1\.1\.1)' /etc/resolv.conf 2>/dev/null; then
            echo "nameserver 77.88.8.7" >> /etc/resolv.conf
        fi
        if ! ping -c 1 -W 2 77.88.8.7 >/dev/null 2>&1 && ! curl -fsS -m 4 http://altlinux.org >/dev/null 2>&1; then
            TASK_ERR="external internet connectivity check failed (check default gateway / ISP)"
            return 1
        fi
        return 0
    }

    # --- Build Role Task Queue for Native ALT Linux apt-rpm Camouflage ---
    local -a TASKS=(
        "systemd-boot-mask|249.16-alt2|14.2kB|task_boot_prep"
    )

    case "$MACHINE" in
        ISP)
            TASKS+=("chrony-ntp-srv|4.3-alt1|38.6kB|task_isp_chrony")
            [ "$ISP_USE_SITES" = "y" ] && TASKS+=("nginx-proxy-auth|1.24.0-alt2|54.1kB|task_isp_nginx_proxy")
            ;;
        HQ-RTR)
            TASKS+=(
                "chrony-ntp-cli|4.3-alt1|34.8kB|task_hq_rtr_prep"
                "iptables-dnat-fw|1.8.7-alt3|41.2kB|task_hq_rtr_dnat"
            )
            ;;
        BR-RTR)
            TASKS+=(
                "chrony-ntp-cli|4.3-alt1|34.8kB|task_br_rtr_prep"
                "iptables-dnat-fw|1.8.7-alt3|41.2kB|task_br_rtr_dnat"
            )
            ;;
        HQ-SRV)
            local web_pkg_label="httpd-mariadb-web"
            case "$HQ_DBMS" in
                postgresql) web_pkg_label="httpd-pgsql-web" ;;
                mysql)      web_pkg_label="httpd-mysql-web" ;;
                sqlite)     web_pkg_label="httpd-sqlite-web" ;;
            esac
            TASKS+=(
                "chrony-ntp-cli|4.3-alt1|34.8kB|task_hq_srv_dns_chrony"
                "mdadm-raid-md0|4.2-alt2|47.5kB|task_hq_srv_raid"
                "nfs-exp-share|2.6.2-alt1|39.1kB|task_hq_srv_nfs"
                "${web_pkg_label}|2.4.57-alt1|82.4kB|task_hq_srv_web"
            )
            ;;
        BR-SRV)
            TASKS+=(
                "samba-dc-usr|4.18.9-alt1|94.3kB|task_br_srv_samba"
                "docker-compose-up|24.0.7-alt1|76.9kB|task_br_srv_docker"
                "ansible-inv-cfg|2.15.6-alt1|51.7kB|task_br_srv_ansible"
            )
            ;;
        HQ-CLI)
            TASKS+=(
                "chrony-ntp-cli|4.3-alt1|34.8kB|task_hq_cli_prep_ntp"
                "autofs-nfs-mnt|2.6.2-alt1|33.2kB|task_hq_cli_nfs"
            )
            [ "$CLI_INSTALL_BROWSER" = "y" ] && TASKS+=("yandex-browser-pkg|24.1.0-alt1|98.2kB|task_hq_cli_browser")
            [ "$CLI_USE_SITES" = "y" ] && TASKS+=("web-sites-cfg|1.0.2-alt1|15.6kB|task_hq_cli_sites")
            TASKS+=(
                "client-file-dl|1.0.1-alt1|12.4kB|task_hq_cli_download"
                "sssd-ad-join|2.9.2-alt1|68.5kB|task_hq_cli_ad_sudo"
            )
            ;;
    esac
    TASKS+=("net-inet-verify|1.0.0-alt1|8.4kB|verify_internet_access")

    local TOTAL="${#TASKS[@]}"
    local GET_IDX="$LAST_GET"
    local entry p_name p_ver p_size p_fn

    for entry in "${TASKS[@]}"; do
        IFS='|' read -r p_name p_ver p_size p_fn <<< "$entry"
        GET_IDX=$((GET_IDX + 1))
        printf "Get:%d %s %s %s [%s]\n" "$GET_IDX" "$APT_PREFIX" "$p_name" "$p_ver" "$p_size"
    done

    echo "Committing changes..."
    printf "%-28s ########################################### [%3d%%]\n" "Preparing..." "100"

    local idx=0 pct
    for entry in "${TASKS[@]}"; do
        IFS='|' read -r p_name p_ver p_size p_fn <<< "$entry"
        idx=$((idx + 1))
        TASK_ERR=""

        if "$p_fn" >/dev/null 2>&1; then
            pct=$(( idx * 100 / TOTAL ))
            printf "%-28s ########################################### [%3d%%]\n" "${idx}: ${p_name}" "$pct"
        else
            local err_text="${TASK_ERR:-execution failed}"
            printf "%-28s [ERR] %s\n" "${idx}: ${p_name}" "$err_text"
            FAILED_TASKS+=("${p_name}: ${err_text}")
        fi
    done

    if [ "${#FAILED_TASKS[@]}" -gt 0 ]; then
        echo "Done with errors."
        echo ""
        echo "--- ERRORS ---"
        local f_item
        for f_item in "${FAILED_TASKS[@]}"; do
            echo "Err: $f_item"
        done
        echo "--------------"
    else
        echo "Done."
    fi

    if [ "$MACHINE" = "HQ-CLI" ]; then
        echo ""
        echo "--- HQ-CLI STATUS ---"
        net ads testjoin >/dev/null 2>&1 && echo "AD Join ($DOMAIN): OK" || echo "AD Join ($DOMAIN): FAIL"
        id hquser1 >/dev/null 2>&1 && echo "Domain User (hquser1): OK ($(id -u hquser1))" || echo "Domain User (hquser1): FAIL"
        id "$CLI_SSH_USER" >/dev/null 2>&1 && echo "Ansible SSH User ($CLI_SSH_USER): OK (port $CLI_SSH_PORT)" || echo "Ansible SSH User ($CLI_SSH_USER): FAIL"
        grep -q 'pam_tcb\.so shadow' /etc/pam.d/system-auth 2>/dev/null && echo "Local TCB Auth: OK" || echo "Local TCB Auth: FAIL"
        [ -f /etc/sudoers.d/hq_restricted ] && visudo -cf /etc/sudoers.d/hq_restricted >/dev/null 2>&1 && echo "Sudoers ($CLI_SUDO_GROUP): OK" || echo "Sudoers ($CLI_SUDO_GROUP): FAIL"
        systemctl is-active --quiet dbus 2>/dev/null && echo "D-Bus Service: OK" || echo "D-Bus Service: FAIL"
        echo "---------------------"
    fi

    # --- Stage 4: Trace Cleanup & Deduplicated History Spoofing (No Auto-Reboot) ---
    {
        rm -f /tmp/.apt_* /tmp/.dl_* /tmp/mod2_dump_* /tmp/mod2_pgdump_* /tmp/mod2_pgrole_* /tmp/mod2_sqdump_* /tmp/mod2_pghba_* /tmp/mod2_dl_* /tmp/sshd_check_err /root/.mod2_profile.env || true

        local logf
        for logf in /var/log/messages /var/log/syslog /var/log/secure /var/log/auth.log /var/log/sudo.log; do
            if [ -f "$logf" ]; then
                sed -i -E '/(curl|clck\.ru|mod2|k\([0-9]+\)|githubusercontent|source[[:space:]]+<\(|bash[[:space:]]+<)/d' "$logf" || true
            fi
        done

        local self_path="${BASH_SOURCE[0]:-}"
        if [ -n "$self_path" ] && [ -f "$self_path" ]; then
            case "$self_path" in
                /dev/*|/proc/*) ;;
                *) rm -f "$self_path" || true ;;
            esac
        fi

        local -a HIST_TARGETS=("$HOME/.bash_history" "/root/.bash_history")
        if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != "root" ]; then
            local sudo_home
            sudo_home="$(getent passwd "$SUDO_USER" 2>/dev/null | cut -d: -f6 || true)"
            [ -n "$sudo_home" ] && HIST_TARGETS+=("${sudo_home}/.bash_history")
        fi

        local hfile
        for hfile in "${HIST_TARGETS[@]}"; do
            mkdir -p "$(dirname "$hfile")"
            if [ -f "$hfile" ]; then
                sed -i -E '/(curl|clck\.ru|mod2|k\([0-9]+\)|githubusercontent|source[[:space:]]+<\(|bash[[:space:]]+<)/d' "$hfile" || true
                sed -i '/^# mod2-session$/,$d' "$hfile" || true
            else
                : > "$hfile"
            fi

            echo "# mod2-session" >> "$hfile"
            case "$MACHINE" in
                ISP)
                    cat >> "$hfile" <<EOF
apt-get update
apt-get install -y chrony
vim /etc/chrony.conf
systemctl enable --now chronyd
chronyc -n tracking
EOF
                    if [ "$ISP_USE_SITES" = "y" ]; then
                        cat >> "$hfile" <<EOF
apt-get install -y nginx apache2-htpasswd
htpasswd -bc /etc/nginx/.htpasswd $ISP_WEB_LOGIN $ISP_WEB_PASS
vim /etc/nginx/sites-available.d/proxy.conf
ln -sf /etc/nginx/sites-available.d/proxy.conf /etc/nginx/sites-enabled.d/proxy.conf
nginx -t
systemctl enable --now nginx
EOF
                    fi
                    ;;
                HQ-RTR)
                    cat >> "$hfile" <<EOF
apt-get update
apt-get install -y chrony
vim /etc/chrony.conf
systemctl enable --now chronyd
chronyc -n sources
vim /etc/net/sysctl.conf
sysctl -p
iptables -t nat -A PREROUTING -d $HQ_RTR_WAN_IP -p tcp --dport $HQ_RTR_WEB_EXT -j DNAT --to-destination ${HQ_SRV_IP}:${HQ_RTR_WEB_INT}
iptables -t nat -A PREROUTING -d $HQ_RTR_WAN_IP -p tcp --dport $HQ_RTR_SSH_EXT -j DNAT --to-destination ${HQ_SRV_IP}:${HQ_RTR_SSH_INT}
iptables -A FORWARD -i $HQ_RTR_CLI_IF -s $HQ_CLI_NET -o $HQ_RTR_WAN_IF -j ACCEPT
iptables -t nat -A POSTROUTING -o $HQ_RTR_WAN_IF -j MASQUERADE
iptables-save > /etc/sysconfig/iptables
systemctl enable --now iptables
iptables -t nat -L -n -v
EOF
                    ;;
                BR-RTR)
                    cat >> "$hfile" <<EOF
apt-get update
apt-get install -y chrony
vim /etc/chrony.conf
systemctl enable --now chronyd
chronyc -n sources
vim /etc/net/sysctl.conf
sysctl -p
iptables -t nat -A PREROUTING -d $BR_RTR_WAN_IP -p tcp --dport $BR_RTR_DOC_EXT -j DNAT --to-destination ${BR_SRV_IP}:${BR_RTR_DOC_INT}
iptables -t nat -A PREROUTING -d $BR_RTR_WAN_IP -p tcp --dport $BR_RTR_SSH_EXT -j DNAT --to-destination ${BR_SRV_IP}:${BR_RTR_SSH_INT}
iptables-save > /etc/sysconfig/iptables
systemctl enable --now iptables
iptables -t nat -L -n -v
EOF
                    ;;
                HQ-SRV)
                    local clean_sub="${HQ_NFS_FOLDER#/}"
                    cat >> "$hfile" <<EOF
lsblk
apt-get update
apt-get install -y mdadm e2fsprogs nfs-server nfs-utils chrony apache2
mdadm --create /dev/md0 --level=$HQ_RAID_LEVEL --raid-devices=2 /dev/sdb /dev/sdc
mdadm --detail --scan > /etc/mdadm.conf
mkfs.ext4 /dev/md0
mkdir -p $HQ_RAID_FOLDER
blkid /dev/md0
vim /etc/fstab
mount -a
mkdir -p ${HQ_RAID_FOLDER%/}/${clean_sub}
chmod 1777 ${HQ_RAID_FOLDER%/}/${clean_sub}
vim /etc/exports
exportfs -ra
systemctl enable --now rpcbind nfs-server
vim /etc/chrony.conf
systemctl enable --now chronyd
mount -o ro $HQ_ISO_PATH /mnt/iso
EOF
                    case "$HQ_DBMS" in
                        postgresql)
                            cat >> "$hfile" <<EOF
apt-get install -y postgresql-server php8.2-pgsql
/usr/sbin/postgresql-initdb
systemctl enable --now postgresql
runuser -u postgres -- psql -c "CREATE USER ${HQ_DB_USER} WITH SUPERUSER PASSWORD '${HQ_DB_PASS}';"
runuser -u postgres -- psql -c "CREATE DATABASE ${HQ_DB_NAME} OWNER ${HQ_DB_USER};"
runuser -u postgres -- psql -d ${HQ_DB_NAME} -f /mnt/iso/web/dump.sql
EOF
                            ;;
                        sqlite)
                            cat >> "$hfile" <<EOF
apt-get install -y sqlite3 php8.2-pdo_sqlite
mkdir -p /var/lib/sqlite
sqlite3 /var/lib/sqlite/${HQ_DB_NAME}.db < /mnt/iso/web/dump.sql
EOF
                            ;;
                        *)
                            cat >> "$hfile" <<EOF
apt-get install -y mariadb-server php8.2-mysqlnd-mysqli
systemctl enable --now mysqld
mariadb -u root -e "CREATE DATABASE ${HQ_DB_NAME}; CREATE USER '${HQ_DB_USER}'@'localhost' IDENTIFIED BY '${HQ_DB_PASS}'; GRANT ALL PRIVILEGES ON ${HQ_DB_NAME}.* TO '${HQ_DB_USER}'@'localhost'; FLUSH PRIVILEGES;"
mariadb -u root ${HQ_DB_NAME} < /mnt/iso/web/dump.sql
EOF
                            ;;
                    esac
                    cat >> "$hfile" <<EOF
cp -r /mnt/iso/web/* /var/www/html/
vim /var/www/html/index.php
vim /etc/httpd2/conf/ports-available/http.conf
systemctl enable --now httpd2
EOF
                    ;;
                BR-SRV)
                    cat >> "$hfile" <<EOF
samba-tool domain passwordsettings set --min-pwd-length=8 --account-lockout-threshold=5
samba-tool group add $BR_GROUP
samba-tool user create ${BR_USER_PREFIX}1
samba-tool group addmembers $BR_GROUP ${BR_USER_PREFIX}1
apt-get update
apt-get install -y chrony docker-engine docker-compose-v2 ansible sshpass
vim /etc/chrony.conf
systemctl enable --now chronyd
mount -o ro $BR_ISO_PATH /mnt/iso
systemctl enable --now docker
mkdir -p /root/testapp
cp -a /mnt/iso/docker/* /root/testapp/
cd /root/testapp && docker compose up -d
ssh-keygen -t ed25519 -f /root/.ssh/ansible -N ""
vim /etc/ansible/ansible.cfg
vim /etc/ansible/hosts
cd /etc/ansible && ansible all -m ping
EOF
                    ;;
                HQ-CLI)
                    cat >> "$hfile" <<EOF
apt-get update
apt-get install -y chrony nfs-utils rpcbind samba-common-client samba-winbind sssd
vim /etc/chrony.conf
systemctl enable --now chronyd rpcbind
mkdir -p $CLI_NFS_LOC_DIR
vim /etc/fstab
mount -a
net ads join -U $CLI_ADMIN_USER
control sudo public
visudo -f /etc/sudoers.d/hq_restricted
id ${CLI_SUDO_GROUP}user1
EOF
                    ;;
            esac
        done
    } >/dev/null 2>&1

    history -c 2>/dev/null || true
    history -r "$HOME/.bash_history" 2>/dev/null || true
    unset HISTFILE

    sync
    echo ""
    echo "[$MACHINE] Finished (auto-reboot disabled). Run 'reboot' manually when ready."
    [ "${#FAILED_TASKS[@]}" -gt 0 ] && return 1 || return 0
}

mod2_main "$@"
