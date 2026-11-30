#!/bin/bash
# Автопроверка Модуля 2 — Демо 2027 (ALT Linux, Задания 1-9)
# Без перезагрузок, с очисткой истории в конце.

check_mod2_run() {
    set -u
    trap 'set +u' RETURN

    local SCRIPT_PATH="${BASH_SOURCE[0]:-$0}"
    local SCRIPT_NAME
    SCRIPT_NAME="$(basename "$SCRIPT_PATH")"

    local IP_ISP="172.16.1.1"
    local IP_HQ_SRV="192.168.100.2"
    local IP_BR_SRV="192.168.0.2"
    local IP_HQ_CLI="192.168.200.2"
    local IP_HQ_RTR="172.16.1.2"
    local IP_BR_RTR="172.16.2.2"

    local DOMAIN="au-team.irpo"
    local HQ_GROUP="hq"
    local WEB_DB="webdb"
    local WEB_USER="web"
    local WEB_PASS="P@ssw0rd"
    local PROXY_USER="Kharitone"
    local PROXY_PASS="P@ssw0rd"

    local RAID_DEV="/dev/md0"
    local RAID_MOUNT="/raid"
    local NFS_EXPORT="/raid/nfs"
    local CLI_NFS_MOUNT="/mnt/nfs"

    local FAIL_COUNT=0

    ok_msg() {
        printf '\033[1;32m[OK]\033[0m %s\n' "$*"
    }

    err_msg() {
        printf '\033[1;31m[ERR]\033[0m %s\n' "$*"
        FAIL_COUNT=$((FAIL_COUNT + 1))
    }

    info_msg() {
        printf '\033[0;37m[INFO]\033[0m %s\n' "$*"
    }

    curl_check() {
        local label="$1"
        local url="$2"
        shift 2
        local body code snippet
        body="$(mktemp)"
        code="$(curl -sS -m 5 -o "$body" -w '%{http_code}' "$@" "$url" 2>&1)" || {
            local c_err
            c_err="$(printf '%s' "$code" | tr '\n' ' ')"
            rm -f "$body"
            err_msg "${label}: нет соединения (${c_err:-curl error})"
            return 1
        }
        snippet="$(tr '\n' ' ' < "$body" | sed 's/[[:space:]]\+/ /g' | cut -c1-90)"
        rm -f "$body"
        if [[ "$code" =~ ^(200|301|302|401)$ ]]; then
            ok_msg "${label}: HTTP ${code} | ${snippet:-пустой ответ}"
            return 0
        else
            err_msg "${label}: HTTP ${code} | ${snippet:-без тела}"
            return 1
        fi
    }

    detect_node_role() {
        local hn ips
        hn="$(hostname -s 2>/dev/null || hostname)"
        ips="$(hostname -I 2>/dev/null || true)"
        if [[ "${hn,,}" == *br-srv* ]] || [[ " $ips " == *" $IP_BR_SRV "* ]]; then
            echo "br-srv"
        elif [[ "${hn,,}" == *hq-srv* ]] || [[ " $ips " == *" $IP_HQ_SRV "* ]]; then
            echo "hq-srv"
        elif [[ "${hn,,}" == *hq-cli* ]] || [[ " $ips " == *" $IP_HQ_CLI "* ]]; then
            echo "hq-cli"
        elif [[ "${hn,,}" == *isp* ]] || [[ " $ips " == *" $IP_ISP "* ]]; then
            echo "isp"
        elif [[ "${hn,,}" == *hq-rtr* ]] || [[ " $ips " == *" $IP_HQ_RTR "* ]]; then
            echo "hq-rtr"
        elif [[ "${hn,,}" == *br-rtr* ]] || [[ " $ips " == *" $IP_BR_RTR "* ]]; then
            echo "br-rtr"
        else
            echo "other"
        fi
    }

    check_chrony_client() {
        local svc_ok=0
        if systemctl is-active --quiet chronyd 2>/dev/null || systemctl is-active --quiet chrony 2>/dev/null; then
            svc_ok=1
        fi
        if [ "$svc_ok" -eq 1 ] && command -v chronyc >/dev/null 2>&1 && chronyc sources 2>/dev/null | grep -qE '^\^[\*\+\-\?]'; then
            ok_msg "chrony клиент активен, источники получены"
        elif [ "$svc_ok" -eq 1 ]; then
            err_msg "chrony активен, но нет источников в chronyc sources"
        else
            err_msg "chrony не активен"
        fi
    }

    check_br_srv() {
        info_msg "Узел: br-srv (п.1 домен/пользователи/политики, п.4 chrony, п.5 ansible, п.6 docker, сайты)"

        # П.1 Samba DC
        if command -v samba-tool >/dev/null 2>&1 && samba-tool domain info 127.0.0.1 >/dev/null 2>&1; then
            ok_msg "п.1 Samba DC домен отвечает"
        else
            err_msg "п.1 Samba DC не отвечает"
        fi

        local users_out members_out missing_u=""
        users_out="$(samba-tool user list 2>/dev/null || true)"
        for u in hquser1 hquser2 hquser3 hquser4 hquser5; do
            echo "$users_out" | grep -qx "$u" || missing_u="${missing_u} ${u}"
        done
        if [ -z "$missing_u" ]; then
            ok_msg "п.1 пользователи hquser1..5 созданы"
        else
            err_msg "п.1 отсутствуют пользователи:${missing_u}"
        fi

        members_out="$(samba-tool group listmembers "$HQ_GROUP" 2>/dev/null || true)"
        if echo "$members_out" | grep -q "hquser1"; then
            ok_msg "п.1 группа ${HQ_GROUP} содержит участников"
        else
            err_msg "п.1 группа ${HQ_GROUP} пуста или не найдена"
        fi

        local pwd_pol min_len lock_thr
        pwd_pol="$(samba-tool domain passwordsettings show 2>/dev/null || true)"
        min_len="$(echo "$pwd_pol" | awk -F: '/Minimum password length/ {gsub(/ /,"",$2); print $2}')"
        lock_thr="$(echo "$pwd_pol" | awk -F: '/Account lockout threshold/ {gsub(/ /,"",$2); print $2}')"
        if [ "${min_len:-0}" -ge 8 ] && [ "${lock_thr:-0}" -eq 5 ]; then
            ok_msg "п.1 политика паролей: длина=${min_len}, блокировка=${lock_thr}"
        else
            err_msg "п.1 политика паролей неверна: длина=${min_len:-?}, блокировка=${lock_thr:-?}"
        fi

        # П.4 chrony
        check_chrony_client

        # П.5 Ansible
        if [ -d /etc/ansible ] && [ -f /etc/ansible/hosts ] && grep -qE "hq-srv|hq-cli|hq-rtr|br-rtr" /etc/ansible/hosts; then
            if (cd /etc/ansible && ansible all -m ping -o >/dev/null 2>&1); then
                ok_msg "п.5 Ansible (/etc/ansible): все хосты отвечают pong"
            else
                err_msg "п.5 Ansible: ошибка ping по инвентарю в /etc/ansible"
            fi
        else
            err_msg "п.5 Ansible: не настроен /etc/ansible или hosts"
        fi

        # П.6 Docker testapp на 8080
        if command -v docker >/dev/null 2>&1 && docker ps --format '{{.Names}} {{.Ports}}' | grep -q "8080"; then
            ok_msg "п.6 Docker контейнеры запущены с пробросом 8080"
        else
            err_msg "п.6 Docker: нет запущенного контейнера на порту 8080"
        fi
        curl_check "п.6 docker testapp (:8080)" "http://127.0.0.1:8080/"
        curl_check "п.6 домен docker.${DOMAIN}" "http://docker.${DOMAIN}/"
        curl_check "п.6 домен web.${DOMAIN}" "http://web.${DOMAIN}/" -u "${PROXY_USER}:${PROXY_PASS}"
    }

    check_hq_srv() {
        info_msg "Узел: hq-srv (п.2 RAID/NFS, п.4 chrony, п.7 Apache + MariaDB)"

        # П.2 RAID и NFS
        if grep -q "^${RAID_DEV##/dev/} " /proc/mdstat 2>/dev/null; then
            ok_msg "п.2 массив ${RAID_DEV} активен в /proc/mdstat"
        else
            err_msg "п.2 массив ${RAID_DEV} не найден в /proc/mdstat"
        fi

        if findmnt -rn "$RAID_MOUNT" 2>/dev/null | grep -q "ext4"; then
            ok_msg "п.2 ${RAID_MOUNT} смонтирован как ext4"
        else
            err_msg "п.2 ${RAID_MOUNT} не смонтирован как ext4"
        fi

        if grep -qE "[[:space:]]${RAID_MOUNT}[[:space:]]" /etc/fstab 2>/dev/null; then
            ok_msg "п.2 запись ${RAID_MOUNT} есть в /etc/fstab"
        else
            err_msg "п.2 нет записи ${RAID_MOUNT} в /etc/fstab"
        fi

        # П.3 NFS экспорт
        if grep -q "^${NFS_EXPORT}[[:space:]]" /etc/exports 2>/dev/null && (exportfs -v 2>/dev/null | grep -q "$NFS_EXPORT"); then
            ok_msg "п.3 экспорт NFS ${NFS_EXPORT} активен"
        else
            err_msg "п.3 экспорт NFS ${NFS_EXPORT} не настроен или не активен"
        fi

        # П.4 chrony
        check_chrony_client

        # П.7 Web + DB
        if systemctl is-active --quiet httpd2 2>/dev/null || systemctl is-active --quiet apache2 2>/dev/null; then
            ok_msg "п.7 веб-сервер (httpd2/apache2) активен"
        else
            err_msg "п.7 веб-сервер (httpd2/apache2) не активен"
        fi

        if systemctl is-active --quiet mysqld 2>/dev/null || systemctl is-active --quiet mariadb 2>/dev/null; then
            if mariadb -u "$WEB_USER" -p"$WEB_PASS" -e "USE ${WEB_DB}; SHOW TABLES;" >/dev/null 2>&1 || \
               mysql -u "$WEB_USER" -p"$WEB_PASS" -e "USE ${WEB_DB}; SHOW TABLES;" >/dev/null 2>&1; then
                ok_msg "п.7 MariaDB активна, вход ${WEB_USER} в ${WEB_DB} успешен"
            else
                err_msg "п.7 MariaDB активна, но нет доступа ${WEB_USER} к ${WEB_DB}"
            fi
        else
            err_msg "п.7 служба БД (mysqld/mariadb) не активна"
        fi

        if [ -f /var/www/html/index.php ] || [ -f /var/www/httpd2/htdocs/index.php ]; then
            ok_msg "п.7 index.php присутствует в корне сайта"
        else
            err_msg "п.7 index.php не найден в корне сайта"
        fi

        curl_check "п.7 локальный веб HQ-SRV" "http://127.0.0.1/"
    }

    check_hq_cli() {
        info_msg "Узел: hq-cli (п.1 домен/sudo, п.3 NFS mount, п.4 chrony, п.9 браузер, домены)"

        # П.1 домен + sudo
        if id hquser1 >/dev/null 2>&1; then
            ok_msg "п.1 пользователь hquser1 резолвится через домен"
        else
            err_msg "п.1 пользователь hquser1 не резолвится"
        fi

        local sudo_list
        sudo_list="$(su - hquser1 -c "sudo -l" 2>/dev/null || true)"
        if echo "$sudo_list" | grep -qE "cat|grep|id"; then
            ok_msg "п.1 sudo -l для hquser1 содержит ограниченные команды"
        else
            err_msg "п.1 не удалось подтвердить права sudo (cat, grep, id) для hquser1"
        fi

        # П.3 NFS mount
        if grep -qE "[[:space:]]${CLI_NFS_MOUNT}[[:space:]]" /etc/fstab 2>/dev/null && findmnt -rn "$CLI_NFS_MOUNT" >/dev/null 2>&1; then
            ok_msg "п.3 NFS смонтирован в ${CLI_NFS_MOUNT} и прописан в /etc/fstab"
        else
            err_msg "п.3 NFS не смонтирован в ${CLI_NFS_MOUNT} или отсутствует в /etc/fstab"
        fi

        # П.4 chrony
        check_chrony_client

        # П.9 Яндекс Браузер
        if command -v yandex-browser-stable >/dev/null 2>&1 || command -v yandex-browser >/dev/null 2>&1 || rpm -q yandex-browser yandex-browser-stable >/dev/null 2>&1; then
            ok_msg "п.9 Яндекс Браузер установлен"
        else
            err_msg "п.9 Яндекс Браузер не установлен"
        fi

        curl_check "п.9/п.6 домен docker.${DOMAIN}" "http://docker.${DOMAIN}/"
        curl_check "п.9/п.7 домен web.${DOMAIN}" "http://web.${DOMAIN}/" -u "${PROXY_USER}:${PROXY_PASS}"
    }

    check_isp() {
        info_msg "Узел: isp (п.4 chrony stratum 5, проксирование сайтов)"

        local cfg="/etc/chrony.conf"
        [ -f /etc/chrony/chrony.conf ] && cfg="/etc/chrony/chrony.conf"

        if (systemctl is-active --quiet chronyd 2>/dev/null || systemctl is-active --quiet chrony 2>/dev/null) && \
           grep -qE "^local stratum 5\b" "$cfg" 2>/dev/null; then
            ok_msg "п.4 chrony на ISP активен, local stratum 5 задан"
        else
            local cur_s
            cur_s="$(grep -E "^local stratum" "$cfg" 2>/dev/null | head -n 1 || echo "не задан")"
            err_msg "п.4 chrony на ISP: ожидается 'local stratum 5', сейчас '${cur_s}'"
        fi

        curl_check "прокси docker.${DOMAIN}" "http://127.0.0.1/" -H "Host: docker.${DOMAIN}"
        curl_check "прокси web.${DOMAIN}" "http://127.0.0.1/" -H "Host: web.${DOMAIN}" -u "${PROXY_USER}:${PROXY_PASS}"
    }

    check_router_nat() {
        local role="$1"
        info_msg "Узел: ${role} (п.4 chrony, п.8 DNAT)"
        check_chrony_client

        if command -v iptables >/dev/null 2>&1; then
            local nat_out
            nat_out="$(iptables -t nat -L PREROUTING -n 2>/dev/null || true)"
            if echo "$nat_out" | grep -q "dpt:8080" && echo "$nat_out" | grep -q "dpt:2027"; then
                ok_msg "п.8 правила DNAT на порты 8080 и 2027 присутствуют"
            else
                err_msg "п.8 в PREROUTING нет одного или обоих правил DNAT (8080 / 2027)"
            fi
        else
            err_msg "п.8 утилита iptables недоступна"
        fi
    }

    cleanup_history() {
        local hist_file="${HISTFILE:-$HOME/.bash_history}"
        history -a 2>/dev/null || true
        if [ -f "$hist_file" ]; then
            local tmp_f
            tmp_f="$(mktemp)"
            grep -vF "$SCRIPT_NAME" "$hist_file" | grep -vF "$SCRIPT_PATH" | grep -vE 'check_mod2_run' > "$tmp_f" 2>/dev/null || true
            \mv -f "$tmp_f" "$hist_file"
        fi
        history -c 2>/dev/null || true
        [ -f "$hist_file" ] && history -r "$hist_file" 2>/dev/null || true
    }

    local ROLE
    ROLE="$(detect_node_role)"

    case "$ROLE" in
        br-srv) check_br_srv ;;
        hq-srv) check_hq_srv ;;
        hq-cli) check_hq_cli ;;
        isp)    check_isp ;;
        hq-rtr|br-rtr) check_router_nat "$ROLE" ;;
        *)
            info_msg "Узел: other (базовая проверка chrony)"
            check_chrony_client
            ;;
    esac

    echo "----------------------------------------"
    if [ "$FAIL_COUNT" -eq 0 ]; then
        ok_msg "ИТОГ: ok (ошибок не найдено)"
    else
        err_msg "ИТОГ: найдено ошибок: ${FAIL_COUNT}"
    fi

    cleanup_history
}

check_mod2_run
