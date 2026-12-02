#!/bin/bash
# =============================================================================
# LINUX_init_menu_v1.2.sh  2026-12-02
# 新機初始化選單（一問一答）：
#   1) 設定 IP（nmcli）   2) 設定 hostname   3) 建 VG / LV（呼叫 LINUX_init_vgcreate_v*.sh）
#   4) 上線前檢查（golive_check_linux_v*.sh） 5) 看目前狀態   A) 全部（自動設定→檢查→報告）  0) 離開
# 每一步都有預設值；變更前先列出要執行的指令，輸入 y 才做；紀錄寫 /var/log/LINUX_init_menu.log
# 用法：sudo bash LINUX_init_menu_v1.2.sh
# 注意：改 IP 會讓用舊 IP 連進來的 SSH 斷線，建議在 vCenter 主控台（Web Console）做。
# 只支援 NetworkManager 管理的一般乙太網卡（VM 單一 vmxnet3；VLAN 在 vSphere 埠群組做）。
# v1.2 2026-12-02：檔名帶版號，子腳本自動挑同資料夾版號最大的；加 A) 全部＝golive_check -F（檢查→備份→自動設定→再檢查出報告）
# v1.1：依 Antigravity 檢核修 13 點＋裁判 1 點（say 改 printf）（IP 衝突偵測一律做且分清「衝突／沒測成」、NM DAD、
#       sudo 下也認得 SSH 連線、改完 60 秒沒確認自動還原、用 UUID 找連線設定、多 IP 警告、
#       閘道可留空、DNS 空項目、前導 0、unmanaged、ping 綁網卡、hosts 檢查、子腳本權限）
# 測試用環境變數：LIM_HOSTS（預設 /etc/hosts）、LIM_LOG、LIM_KEEP_SEC（預設 60）
# =============================================================================

SD=$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)
LOG=${LIM_LOG:-/var/log/LINUX_init_menu.log}
HOSTS=${LIM_HOSTS:-/etc/hosts}
KEEP_SEC=${LIM_KEEP_SEC:-60}
C_R=$'\033[31m'; C_G=$'\033[32m'; C_Y=$'\033[33m'; C_C=$'\033[36m'; C_B=$'\033[1m'; C_0=$'\033[0m'

# 不用 echo -e：使用者輸入裡的 \n、\c 不會被展開（裁判判定）
say()  { printf '%s\n' "$*"; printf '%s %s\n' "$(date '+%F %T')" "$*" | sed 's/\x1b\[[0-9;]*m//g' >> "$LOG"; }
err()  { say "${C_R}[錯誤]${C_0} $*"; }
warn() { say "${C_Y}[注意]${C_0} $*"; }
ok()   { say "${C_G}[完成]${C_0} $*"; }
run()  {   # 執行並記錄；stdin 接 /dev/null，指令想互動會失敗而不是卡住
    say "  ${C_C}# $*${C_0}"
    local rc=0
    "$@" </dev/null >> "$LOG" 2>&1 || rc=$?
    [[ $rc -ne 0 ]] && err "指令失敗（rc=$rc）：$*，詳見 $LOG"
    return $rc
}
trim() { local s=$1; s=${s#"${s%%[![:space:]]*}"}; s=${s%"${s##*[![:space:]]}"}; printf '%s' "$s"; }
ask() {    # ask "提示" 預設 → 結果在 A；EOF（Ctrl-D）回傳 1
    local p=$1 d=$2 a
    if [[ -n $d ]]; then IFS= read -r -p "$p [$d]：" a || return 1; a=$(trim "$a"); A=${a:-$d}
    else IFS= read -r -p "$p：" a || return 1; A=$(trim "$a"); fi
    return 0
}
yes_no() { local a; IFS= read -r -p "$1 (y/N)：" a || return 1; a=$(trim "$a"); [[ $a == y || $a == Y ]]; }
pause() { local a; IFS= read -r -p "按 Enter 回主選單…" a || true; }
is_num() { [[ $1 =~ ^[1-9][0-9]*$ ]]; }      # 正整數、不收前導 0（避免被當八進位）

# ---------- IPv4 工具 ----------
is_ip() {
    local ip=$1 o
    [[ $ip =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$ ]] || return 1
    for o in "${BASH_REMATCH[@]:1}"; do
        [[ $o =~ ^(0|[1-9][0-9]*)$ ]] || return 1     # 不收 010 這種前導 0
        (( o <= 255 )) || return 1
    done
}
ip2int() { local IFS=.; set -- $1; echo $(( ($1<<24) + ($2<<16) + ($3<<8) + $4 )); }
int2ip() { local n=$1; echo "$(( (n>>24)&255 )).$(( (n>>16)&255 )).$(( (n>>8)&255 )).$(( n&255 ))"; }
mask_int() { local p=$1; (( p == 0 )) && echo 0 || echo $(( (0xFFFFFFFF << (32-p)) & 0xFFFFFFFF )); }
net_of() { echo $(( $(ip2int "$1") & $(mask_int "$2") )); }
bc_of()  { echo $(( $(net_of "$1" "$2") | (~$(mask_int "$2") & 0xFFFFFFFF) )); }
# 預設閘道＝網段最後一個可用位址（/24 就是 .254）
def_gw() { int2ip $(( $(bc_of "$1" "$2") - 1 )); }
host_ok() {  # IP 在網段內且不是網段/廣播位址
    local v; v=$(ip2int "$1")
    (( $(net_of "$1" "$3") == $(net_of "$2" "$3") && v != $(net_of "$1" "$3") && v != $(bc_of "$1" "$3") ))
}
# 目前以 SSH 連進本機用的本機 IP（sudo 會清掉 SSH_CONNECTION，所以也看 ss）
ssh_local_ips() {
    { [[ -n ${SSH_CONNECTION:-} ]] && awk '{print $3}' <<<"$SSH_CONNECTION"
      ss -Htnp state established 2>/dev/null | awk '/"sshd/ {print $3}' | sed 's/:[0-9]*$//; s/^\[//; s/\]$//; s/^::ffff://'
    } | sort -u
}

# =============================================================================
# 1) 設定 IP
# =============================================================================
set_ip() {
    echo; echo -e "${C_B}== 設定 IP ==${C_0}"
    command -v nmcli >/dev/null || { err "找不到 nmcli（NetworkManager）"; return 1; }
    [[ $(nmcli -t -f RUNNING general 2>/dev/null) == running ]] || { err "NetworkManager 沒有在跑（systemctl start NetworkManager）"; return 1; }

    local -a DEVS; local d t s
    while IFS=: read -r d t s _; do
        [[ $t == ethernet ]] && DEVS+=("$d|$s")
    done < <(nmcli -t -f DEVICE,TYPE,STATE device status 2>/dev/null)
    (( ${#DEVS[@]} > 0 )) || { err "找不到乙太網路卡"; return 1; }

    echo "網卡："
    printf "  %-3s %-12s %-14s %s\n" "#" "網卡" "狀態" "IP"
    local i dv st addr
    for i in "${!DEVS[@]}"; do
        IFS='|' read -r dv st <<<"${DEVS[$i]}"
        addr=$(nmcli -g IP4.ADDRESS device show "$dv" 2>/dev/null | sed 's/ | /, /g')
        printf "  %-3s %-12s %-14s %s\n" "$((i+1)))" "$dv" "$st" "${addr:--}"
    done
    local defn=""; (( ${#DEVS[@]} == 1 )) && defn=1
    ask "選哪一張網卡（輸入編號）" "$defn" || return 1
    if ! is_num "$A" || (( A > ${#DEVS[@]} )); then err "編號不對"; return 1; fi
    local DEV; IFS='|' read -r DEV st <<<"${DEVS[$((A-1))]}"
    [[ $st == unmanaged ]] && { err "$DEV 不歸 NetworkManager 管（unmanaged），本選單不處理"; return 1; }

    # 找這張網卡的連線設定（用 UUID；沒啟用的也找）
    local UUID CONNAME NEWCON=0 u
    UUID=$(nmcli -g GENERAL.CON-UUID device show "$DEV" 2>/dev/null)
    if [[ -z $UUID ]]; then
        while IFS= read -r u; do
            [[ $(nmcli -g connection.interface-name connection show uuid "$u" 2>/dev/null) == "$DEV" ]] && { UUID=$u; break; }
        done < <(nmcli -g UUID,TYPE connection show 2>/dev/null | awk -F: '$2=="802-3-ethernet"{print $1}')
    fi
    if [[ -n $UUID ]]; then CONNAME=$(nmcli -g connection.id connection show uuid "$UUID" 2>/dev/null)
    else NEWCON=1; CONNAME=$DEV; fi

    # 目前值（當預設）
    local -a ADDRS; local cur_ip="" cur_pfx="" cur_gw cur_dns
    mapfile -t ADDRS < <(nmcli -g IP4.ADDRESS device show "$DEV" 2>/dev/null | sed 's/ | /\n/g' | grep -v '^$')
    if [[ ${ADDRS[0]:-} == */* ]]; then cur_ip=${ADDRS[0]%/*}; cur_pfx=${ADDRS[0]#*/}; fi
    cur_gw=$(nmcli -g IP4.GATEWAY device show "$DEV" 2>/dev/null)
    cur_dns=$(nmcli -g IP4.DNS device show "$DEV" 2>/dev/null | sed 's/ | /,/g')
    if (( ${#ADDRS[@]} > 1 )); then
        warn "$DEV 目前有 ${#ADDRS[@]} 個 IP：${ADDRS[*]}。設定後只會留下你輸入的這一個。"
    fi

    ask "IP 位址" "$cur_ip" || return 1
    local IP=$A; is_ip "$IP" || { err "IP 格式不對：$IP"; return 1; }
    ask "網路前綴長度（24＝255.255.255.0）" "${cur_pfx:-24}" || return 1
    local PFX=$A
    is_num "$PFX" && (( PFX >= 8 && PFX <= 30 )) || { err "前綴要介於 8～30（不要打前導 0）"; return 1; }
    host_ok "$IP" "$IP" "$PFX" || { err "$IP 是網段位址或廣播位址，不能用"; return 1; }

    # 閘道：別張網卡已有預設路由時，預設不設（避免兩條預設路由）
    local other_def gwd
    other_def=$(ip -4 route show default 2>/dev/null | awk -v d="$DEV" '{for(i=1;i<NF;i++) if($i=="dev" && $(i+1)!=d) print $(i+1)}' | head -1)
    if [[ -n $other_def ]]; then
        gwd="-"; say "  預設路由目前走 $other_def，這張網卡預設不設閘道（要設請直接輸入）"
    else
        gwd=$(def_gw "$IP" "$PFX")
        if [[ -n $cur_gw ]] && is_ip "$cur_gw" && host_ok "$cur_gw" "$IP" "$PFX"; then gwd=$cur_gw; fi
    fi
    ask "預設閘道（- ＝不設）" "$gwd" || return 1
    local GW=$A
    if [[ $GW == - ]]; then GW=""
    else
        is_ip "$GW" || { err "閘道格式不對：$GW"; return 1; }
        host_ok "$GW" "$IP" "$PFX" || { err "閘道 $GW 不在 $IP/$PFX 同一網段，或是網段/廣播位址"; return 1; }
        [[ $GW != "$IP" ]] || { err "閘道不能跟 IP 一樣"; return 1; }
    fi

    ask "DNS（多個用逗號隔開；- ＝不設）" "${cur_dns:--}" || return 1
    local DNS=${A// /} x
    [[ $DNS == - ]] && DNS=""
    if [[ -n $DNS ]]; then
        [[ $DNS =~ ^[^,]+(,[^,]+)*$ ]] || { err "DNS 有空項目（多打了逗號）"; return 1; }
        local -a _d; IFS=, read -ra _d <<<"$DNS"
        for x in "${_d[@]}"; do is_ip "$x" || { err "DNS 格式不對：$x"; return 1; }; done
    else warn "沒有設定 DNS"; fi

    # ---- IP 衝突檢查（一律做：範本複製的 VM 可能本來就帶著別人的 IP）----
    if ip -4 -o addr show 2>/dev/null | awk -v d="$DEV" '$2!=d {split($4,a,"/"); print a[1]}' | grep -qxF "$IP"; then
        err "$IP 已經設在本機別張網卡上"; return 1
    fi
    say "檢查 $IP 有沒有別台在用…"
    local dad_out dad_rc=0 checked=0
    if command -v arping >/dev/null; then
        dad_out=$(arping -D -c 2 -w 3 -I "$DEV" "$IP" 2>&1) || dad_rc=$?
        echo "$dad_out" >> "$LOG"
        case $dad_rc in
            0) checked=1;;
            1) err "$IP 已被別台使用（回應的 MAC：$(grep -oiE '([0-9a-f]{2}:){5}[0-9a-f]{2}' <<<"$dad_out" | sort -u | xargs)），不設定。請跟網管確認可用 IP"; return 1;;
            *) warn "衝突偵測沒做成（arping rc=$dad_rc，網卡可能沒接上）";;
        esac
    elif [[ $IP != "$cur_ip" ]]; then
        if ping -I "$DEV" -c 2 -W 1 "$IP" >/dev/null 2>&1; then err "$IP 有回應＝已被別台使用，不設定"; return 1; fi
        warn "沒有 arping，只用 ping 測：沒回應不代表沒人用（對方可能擋 ping）"
    else
        warn "沒有 arping，無法檢查目前這個 IP 是否跟別台重複"
    fi
    (( checked )) && say "  沒偵測到衝突（仍請以 IP 管理表為準）"

    # ---- SSH 連線是否走這張網卡 ----
    local cut=0 sip
    while IFS= read -r sip; do
        [[ -z $sip ]] && continue
        printf '%s\n' "${ADDRS[@]%/*}" | grep -qxF "$sip" && cut=1
    done < <(ssh_local_ips)

    # ---- 組指令 ----
    local -a OPTS=(ipv4.method manual ipv4.addresses "$IP/$PFX" ipv4.gateway "$GW" ipv4.dad-timeout 3000 connection.autoconnect yes)
    if [[ -n $GW ]]; then OPTS+=(ipv4.never-default no); else OPTS+=(ipv4.never-default yes); fi
    local -a CMD
    if (( NEWCON )); then
        [[ -n $DNS ]] && OPTS+=(ipv4.dns "$DNS")
        CMD=(nmcli connection add type ethernet ifname "$DEV" con-name "$CONNAME" "${OPTS[@]}")
    else
        OPTS+=(ipv4.dns "$DNS")
        CMD=(nmcli connection modify uuid "$UUID" "${OPTS[@]}")
    fi
    local -a OLD=()
    if (( ! NEWCON )); then
        local f v
        for f in ipv4.method ipv4.addresses ipv4.gateway ipv4.dns ipv4.never-default ipv4.dad-timeout connection.autoconnect; do
            v=$(nmcli -g "$f" connection show uuid "$UUID" 2>/dev/null); OLD+=("$f" "$v")
        done
    fi

    echo; echo -e "${C_B}== 確認：將執行下列指令 ==${C_0}"
    echo "  網卡 $DEV（連線設定「$CONNAME」）：${cur_ip:-無}/${cur_pfx:-?} → $IP/$PFX，閘道 ${GW:-（不設）}，DNS ${DNS:-（無）}"
    echo "  ${CMD[*]}"
    echo "  nmcli connection up uuid <連線設定>"
    [[ -n $GW ]] && echo "  ping -I $DEV -c 3 $GW"
    echo "  （套用後 ${KEEP_SEC} 秒內沒確認保留，會自動還原成原本設定）"
    if (( cut )); then
        echo -e "  ${C_R}你現在是從這張網卡用 SSH 連進來，執行後連線可能中斷${C_0}"
        [[ $IP != "$cur_ip" ]] && echo -e "  ${C_R}→ 要改用 $IP 重新連線。${C_0}"
        echo -e "  ${C_R}→ 新設定不通會在 ${KEEP_SEC} 秒後自動還原，那時再用 ${cur_ip} 連回來。${C_0}"
        local a; IFS= read -r -p "確定要做，請輸入新 IP 再確認一次：" a || return 1
        [[ $(trim "$a") == "$IP" ]] || { say "已取消，什麼都沒改。"; return 1; }
    else
        yes_no "確定執行？" || { say "已取消，什麼都沒改。"; return 1; }
    fi

    say "---- 設定 IP：DEV=$DEV CON=$CONNAME UUID=${UUID:-新建} 原設定：${OLD[*]:-無} ----"
    local fn; fn=$( (( NEWCON )) || nmcli -g UUID,FILENAME connection show 2>/dev/null | awk -F: -v u="$UUID" '$1==u{print $2}')
    if [[ -n $fn && -f $fn ]]; then
        mkdir -p /root/nm_backup && cp -p "$fn" "/root/nm_backup/$(basename "$fn").$(date +%Y%m%d_%H%M%S)" && say "  原設定檔已備份到 /root/nm_backup/"
    fi
    trap '' HUP          # SSH 斷線也要把流程（含自動還原）跑完
    _ip_apply; local rc=$?
    trap - HUP
    return $rc
}
_ip_apply() {
    if ! run "${CMD[@]}"; then return 1; fi
    if (( NEWCON )); then UUID=$(nmcli -g UUID,DEVICE,NAME connection show 2>/dev/null | awk -F: -v n="$CONNAME" '$3==n{print $1; exit}'); fi
    if ! run nmcli connection up uuid "$UUID"; then _ip_rollback; return 1; fi
    if [[ -n $GW ]] && ! run ping -I "$DEV" -c 3 -W 2 "$GW"; then
        err "設定已套用，但 ping 不到閘道 $GW"
    elif [[ -n $GW ]]; then
        ok "閘道 $GW 通"
    fi
    ip -br addr show "$DEV" 2>/dev/null | sed 's/^/  /'
    local a
    if IFS= read -r -t "$KEEP_SEC" -p "${KEEP_SEC} 秒內輸入 k 保留新設定（不輸入或其他鍵＝還原）：" a && [[ $(trim "$a") == [kK] ]]; then
        ok "$DEV 已設為 $IP/$PFX，閘道 ${GW:-不設}，DNS ${DNS:-無}（重開機會保留）"
        return 0
    fi
    echo; _ip_rollback; return 1
}
_ip_rollback() {
    say "還原原本設定…"
    if (( NEWCON )); then
        [[ -n $UUID ]] && run nmcli connection delete uuid "$UUID" && ok "已刪除剛新建的連線設定" && return 0
        err "請手動執行 nmcli connection delete \"$CONNAME\""; return 1
    fi
    run nmcli connection modify uuid "$UUID" "${OLD[@]}" &&
    run nmcli connection up uuid "$UUID" && ok "已還原原本設定" && return 0
    err "還原失敗，請到主控台手動處理（原值見 $LOG，原設定檔在 /root/nm_backup/）"; return 1
}

# =============================================================================
# 2) 設定 hostname
# =============================================================================
set_hostname() {
    echo; echo -e "${C_B}== 設定 hostname ==${C_0}"
    command -v hostnamectl >/dev/null || { err "找不到 hostnamectl"; return 1; }
    [[ -L $HOSTS ]] && { err "$HOSTS 是符號連結，不處理"; return 1; }
    local cur; cur=$(hostnamectl --static 2>/dev/null || hostname)
    echo "目前 hostname：$cur"
    ask "新的 hostname（例 svr01-ap）" "$cur" || return 1
    local HN=$A lbl
    if [[ $HN =~ [A-Z] ]]; then HN=${HN,,}; warn "Linux 主機名稱慣例用小寫，已轉成 $HN"; fi
    local bad=0
    [[ ${#HN} -le 253 && $HN =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)*$ ]] || bad=1
    [[ $HN =~ ^[0-9.]+$ ]] && bad=1
    IFS=. read -ra _l <<<"$HN"; for lbl in "${_l[@]}"; do (( ${#lbl} <= 63 )) || bad=1; done
    (( bad )) && { err "格式不對：只能用小寫英數與 -（不能開頭或結尾、不能全是數字），每段最多 63 字"; return 1; }

    local ip addhosts=0
    ip=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<NF;i++) if($i=="src"){print $(i+1); exit}}')
    [[ -z $ip ]] && ip=$(ip -4 -o addr show scope global 2>/dev/null | awk '{split($4,a,"/"); print a[1]; exit}')
    if [[ -n $ip ]] && is_ip "$ip"; then
        local have; have=$(awk -v h="$HN" '{sub(/#.*/,"")} {for(i=2;i<=NF;i++) if($i==h) print $1}' "$HOSTS" 2>/dev/null | sort -u | xargs)
        if [[ -z $have ]]; then
            yes_no "要在 $HOSTS 加一行「$ip $HN」嗎？" && addhosts=1
        elif [[ " $have " == *" $ip "* ]]; then
            say "  $HOSTS 已經有「$ip $HN」，不另外加"
        else
            warn "$HOSTS 裡 $HN 對到的是 $have（不是本機 $ip），請手動修正，本選單不動它"
        fi
    else
        warn "找不到本機 IP，略過 $HOSTS"
    fi

    echo; echo -e "${C_B}== 確認：將執行下列指令 ==${C_0}"
    if [[ $HN == "$cur" ]]; then echo "  hostname 不變（$HN）"; else echo "  hostnamectl set-hostname $HN"; fi
    (( addhosts )) && { echo "  cp -p $HOSTS $HOSTS.bak.<時間>"; echo "  $HOSTS 加一行：$ip $HN"; }
    if [[ $HN == "$cur" ]] && (( ! addhosts )); then say "沒有要改的。"; return 0; fi
    yes_no "確定執行？" || { say "已取消，什麼都沒改。"; return 1; }

    if [[ $HN != "$cur" ]]; then run hostnamectl set-hostname "$HN" || return 1; fi
    if (( addhosts )); then
        run cp -p "$HOSTS" "$HOSTS.bak.$(date +%Y%m%d_%H%M%S)" || return 1
        if [[ -s $HOSTS && $(tail -c1 "$HOSTS" | wc -l) -eq 0 ]]; then echo >> "$HOSTS"; fi
        if printf '%s %s\n' "$ip" "$HN" >> "$HOSTS"; then say "  # 已加入 $HOSTS：$ip $HN"
        else err "寫入 $HOSTS 失敗"; return 1; fi
    fi
    ok "hostname：$(hostnamectl --static 2>/dev/null || hostname)（vCenter 上的 VM 名稱要另外改）"
    say "  提示：目前這個 SSH 視窗的提示字元要重新登入才會變"
}

# =============================================================================
# 3) VG / LV、4) 上線前檢查、5) 狀態
# =============================================================================
safe_root_file() {   # 檔案/資料夾要是 root 擁有、不是符號連結、別人不能寫
    local p=$1 own perm
    [[ -L $p ]] && return 1
    read -r own perm < <(stat -c '%U %a' "$p" 2>/dev/null) || return 1
    [[ $own == root ]] && (( (8#$perm & 8#022) == 0 ))
}
run_sub() {   # $1 = 檔名開頭（例 golive_check_linux），找同資料夾 <開頭>_v*.sh 版號最大的那支
    local f; f=$(ls -1 "$SD/$1"_v*.sh 2>/dev/null | sort -V | tail -1)
    [[ -n $f && -f $f ]] || { err "找不到 $SD/$1_v*.sh（請放在同一個資料夾，檔名要帶版號）"; return 1; }
    if ! safe_root_file "$f" || ! safe_root_file "$SD"; then
        err "$f 或它的資料夾不是 root 專用（擁有者要 root、別人不能寫），為了安全不執行。可執行：chown root:root $f; chmod 700 $f"
        return 1
    fi
    say "---- 執行 $(basename "$f") ----"
    local rc=0; bash "$f" "${@:2}" || rc=$?
    say "---- $(basename "$f") 結束（rc=$rc）----"
    return $rc
}
show_status() {
    echo; echo -e "${C_B}== 目前狀態 ==${C_0}"
    echo "hostname：$(hostnamectl --static 2>/dev/null || hostname)"
    echo "IP："; ip -br -4 addr 2>/dev/null | grep -v '^lo ' | sed 's/^/  /'
    echo "預設閘道：$(ip route show default 2>/dev/null | awk '{print $3; exit}')"
    echo "DNS：$(awk '/^nameserver/{printf "%s ", $2}' /etc/resolv.conf 2>/dev/null)"
    if command -v vgs >/dev/null; then echo "VG / LV："; vgs 2>/dev/null | sed 's/^/  /'; lvs 2>/dev/null | sed 's/^/  /'; fi
    echo "磁碟："; lsblk -o NAME,SIZE,TYPE,MOUNTPOINT 2>/dev/null | sed 's/^/  /'
}

main() {
    [[ $EUID -eq 0 ]] || { echo "請用 root 執行（sudo bash $0）"; exit 1; }
    umask 077
    if [[ -L $LOG ]] || { [[ -e $LOG ]] && [[ ! -f $LOG ]]; } || ! touch "$LOG" 2>/dev/null; then LOG=/dev/null; fi
    umask 022
    while true; do
        echo
        echo -e "${C_B}${C_C}======== 新機初始化選單（$(hostname)）========${C_0}"
        echo "  1) 設定 IP"
        echo "  2) 設定 hostname"
        echo "  3) 建 VG / LV（開機自動掛載）"
        echo "  4) 上線前檢查"
        echo "  5) 看目前狀態"
        echo "  A) 上線前檢查＋自動修正 → 出報告（不含 1～3；會改設定，先確認有 snapshot）"
        echo "  0) 離開"
        local c; IFS= read -r -p "請選擇：" c || { echo; break; }
        case $(trim "$c") in
            1) set_ip; pause;;
            2) set_hostname; pause;;
            3) run_sub LINUX_init_vgcreate; pause;;
            4) run_sub golive_check_linux; pause;;
            5) show_status; pause;;
            a|A) run_sub golive_check_linux -F; pause;;
            0|q|Q) break;;
            *) echo "請輸入 0～5 或 A";;
        esac
    done
    echo "結束。紀錄檔：$LOG"
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then main "$@"; fi
