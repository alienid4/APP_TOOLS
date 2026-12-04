#!/bin/bash
# v1.4.5：用 sh 執行時（RHEL 的 sh＝bash 的 posix 模式，不支援 <( )；Ubuntu 的 sh＝dash）→ 自動改用 bash 重跑。
#   要放在第一個函式之前：bash 一次讀一個完整指令就執行，這段先 exec 走，後面的 <( ) 不會被 posix 模式解析到。
if [ -z "${BASH_VERSION:-}" ] || case ":${SHELLOPTS:-}:" in *:posix:*) true;; *) false;; esac; then
    if [ -z "${GL_BASH_REEXEC:-}" ] && [ -f "$0" ] && command -v bash >/dev/null 2>&1; then
        GL_BASH_REEXEC=1; export GL_BASH_REEXEC; unset POSIXLY_CORRECT
        exec bash "$0" "$@"
    fi
    echo "請用 bash 執行：sudo bash $0" >&2; exit 2
fi
unset GL_BASH_REEXEC
# =============================================================================
# LINUX_init_menu_v1.4.7.sh  2026-12-04
# 新機初始化選單（一問一答）：
#   1) 設定 IP（nmcli）   2) 設定 hostname   3) 建 VG / LV（呼叫 LINUX_init_vgcreate_v*.sh）
#   4) 上線前檢查（golive_check_linux_v*.sh） 5) 看目前狀態   6) 設定（臨時安裝帳號、指令紀錄、syslog 轉送 ArcSight、安裝防毒、安裝 EDR）
#   A) 全部做完（只在開頭問一次主機名，已正確就不問）：建臨時帳號→Satellite 註冊→裝防毒→檢查→自動設定→裝 EDR→再檢查出報告→印雜湊值→自動重開機；缺資料就跳過，列在報告最上面
#   B) 同 A，但做完不重開機   0) 離開
# 每一步都有預設值；變更前先列出要執行的指令，輸入 y 才做；紀錄寫 /var/log/LINUX_init_menu.log
# 用法：sudo bash LINUX_init_menu_v1.4.7.sh            （加 --no-reboot：A 做完也不重開機，同 B）
# 注意：改 IP 會讓用舊 IP 連進來的 SSH 斷線，建議在 vCenter 主控台（Web Console）做。
# 只支援 NetworkManager 管理的一般乙太網卡（VM 單一 vmxnet3；VLAN 在 vSphere 埠群組做）。
# v1.4.7 2026-12-04（007T 實測）：裝防毒 rpm 改 dnf --disablerepo='*'（範本光碟來源 file:///mnt/… 啟用沒掛，dnf 讀 metadata 整個失敗），不成功且 rpm -ivh --test 過就改 rpm -ivh；A 偵測「光碟來源啟用但沒掛」列成手動項（不改 repo 檔）
# v1.4.6 2026-12-04（007T 實測）：①A 先註冊 Satellite（先改 DNS）再裝防毒（原本註冊排在後面，沒套件來源 dnf 裝防毒失敗）②dnf 加逾時（單次 20 秒、整體 10 分鐘），失敗把原因印到畫面 ③golive_site.conf 不是 600：root 擁有就自動 chmod 600，否則大字提示「chmod 600 後重按 A」
# v1.4.5 2026-12-04：用 sh 執行（007T 實測 sh LINUX_init_menu 第 100 行 <( ) 語法錯誤：RHEL 的 sh＝bash posix 模式）→ 最前面自動改用 bash 重跑
# v1.4.4 2026-12-04：目標「除了 IP，按 A 全部搞定」（使用者 12-04 定）：①A 開頭問一次主機名（已正確就不問：格式對、不是 localhost／範本名、測試機以 t 結尾、正式機不像測試機）
#                  ②最後自動重開機（SELinux、核心模組要重開才完全生效）：重開前印報告位置與 SHA-256，倒數 15 秒可輸入 n 取消；B 或 --no-reboot＝不重開
#                  ③主程式 v1.6.19 起 A 還會：寫 SNMP community、Satellite 註冊、SSH 弱加密、root 密碼（golive_site.conf ROOT_PW_PROD／UAT）、FCB 逐項修第一批
#                  ④主程式中途出錯、沒產出最終報告 → 不重開機
# v1.4.3 2026-12-03：A 全程零提問（使用者定）：①建 appinstall（golive_site.conf 預設密碼、到期依正式／測試，已存在不動）②防毒沒裝就裝（多支取版號最大）
#                  ③主程式 -F --auto（自動修正不問、EDR 沒裝直接裝）④缺資料（沒預設密碼、沒防毒 rpm、判斷不出正式／測試、EDR 機房／群組）就跳過，列在報告最上面
# v1.4.2 2026-12-03：A＝按一次做完：防毒沒裝先問要不要裝（同 6→6），再跑主程式 -F（v1.6.12 起含 /etc/hosts 補行、FCB 可自動項；最後 EDR 沒裝會問）
# v1.4.1 2026-12-03：安裝防毒的 rpm -K 分兩段：檔案檢查碼（--nosignature）不對才拒裝；本機沒原廠金鑰（NOKEY）只提醒、照樣問 y/N（095T 實測誤擋）
# v1.4 2026-12-03：臨時帳號拿掉「移除／刪除」，改「重新開放」（到期自己鎖；AP 再申請：新密碼、首登改、解鎖、shell 還原、重設到期、單號必填、重寫 sudoers）；
#                  6) 加 syslog 轉送 ArcSight（golive_check --install-arcsight）、安裝防毒（Agent-PGPCore-*.rpm）、安裝 EDR（golive_check --install-edr）；
#                  設定子選單做完提示改「按 Enter 回設定選單」
# v1.3 2026-12-03：加 6) 設定：建立／移除／查看臨時安裝帳號 appinstall（測試機 1 個月、正式機 7 天、sudoers.d/90-appinstall、預設密碼讀 golive_site.conf 的
#                  TEMP_ACCT_DEFAULT_PASS 經 chpasswd stdin，沒設就現場 passwd，chage -d 0 首登改密碼）；每個人的指令紀錄（呼叫 golive_check --install-cmdlog）
# v1.2 2026-12-02：檔名帶版號，子腳本自動挑同資料夾版號最大的；加 A) 全部＝golive_check -F（檢查→備份→自動設定→再檢查出報告）
# v1.1：依 Antigravity 檢核修 13 點＋裁判 1 點（say 改 printf）（IP 衝突偵測一律做且分清「衝突／沒測成」、NM DAD、
#       sudo 下也認得 SSH 連線、改完 60 秒沒確認自動還原、用 UUID 找連線設定、多 IP 警告、
#       閘道可留空、DNS 空項目、前導 0、unmanaged、ping 綁網卡、hosts 檢查、子腳本權限）
# 測試用環境變數：LIM_HOSTS（預設 /etc/hosts）、LIM_LOG、LIM_KEEP_SEC（預設 60）、LIM_TEMP_ACCT（預設 appinstall）、LIM_TEMP_SUDO（v1.4 起沒有 LIM_TEMP_ARCHIVE）
# =============================================================================

SD=$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)
LOG=${LIM_LOG:-/var/log/LINUX_init_menu.log}
HOSTS=${LIM_HOSTS:-/etc/hosts}
KEEP_SEC=${LIM_KEEP_SEC:-60}
C_R=$'\033[31m'; C_G=$'\033[32m'; C_Y=$'\033[33m'; C_C=$'\033[36m'; C_B=$'\033[1m'; C_0=$'\033[0m'

# 不用 echo -e：使用者輸入裡的 \n、\c 不會被展開（裁判判定）
say()  { printf '%s\n' "$*"; printf '%s %s\n' "$(date '+%F %T')" "$*" | sed 's/\x1b\[[0-9;]*m//g' >> "$LOG"; }
err()  { LAST_ERR="$*"; say "${C_R}[錯誤]${C_0} $*"; }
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
pause() { local a; IFS= read -r -p "按 Enter 回${1:-主}選單…" a || true; }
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
sub_find() {   # $1 = 檔名開頭（例 golive_check_linux），印同資料夾 <開頭>_v*.sh 版號最大的那支（要 root 專用）
    local f; f=$(ls -1 "$SD/$1"_v*.sh 2>/dev/null | sort -V | tail -1)
    [[ -n $f && -f $f ]] || { err "找不到 $SD/$1_v*.sh（請放在同一個資料夾，檔名要帶版號）" >&2; return 1; }
    if ! safe_root_file "$f" || ! safe_root_file "$SD"; then
        err "$f 或它的資料夾不是 root 專用（擁有者要 root、別人不能寫），為了安全不執行。可執行：chown root:root $f; chmod 700 $f" >&2
        return 1
    fi
    printf '%s\n' "$f"
}
run_sub() {   # $1 = 檔名開頭；找到版號最大的那支，帶其餘參數執行
    local f; f=$(sub_find "$1") || return 1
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
    if id "$TA" >/dev/null 2>&1; then echo "臨時安裝帳號 $TA：$(ta_state)$( [[ -e $TA_SUDO ]] && echo '，有 sudo 設定（到期時不生效）')"; fi
    if [[ -f /etc/profile.d/zz-cmdlog.sh ]]; then echo "指令紀錄：已啟用（/var/log/cmdlog）"; else echo "指令紀錄：未啟用（選 6 設定）"; fi
    echo "磁碟："; lsblk -o NAME,SIZE,TYPE,MOUNTPOINT 2>/dev/null | sed 's/^/  /'
}

# =============================================================================
# 6) 設定：臨時安裝帳號（appinstall）、每個人的指令紀錄、syslog 轉送 ArcSight、安裝防毒、安裝 EDR
#   臨時帳號規則（使用者 2026-12-03）：高權限（sudoers.d/90-appinstall）、測試機 1 個月／正式機 7 天到期、
#   預設密碼放 golive_site.conf 的 TEMP_ACCT_DEFAULT_PASS（不進 git、檔案要 root 600），沒設就現場互動 passwd；首登 chage -d 0 強制改。
#   v1.4：不刪除、不手動關閉——到期 chage -E 自己擋登入（PAM 同時擋 sudo、cron）；AP 再申請就「重新開放」＝重新給一次：
#   新密碼、首登改密碼、解鎖、shell 還原、依環境重設到期、要申請單號、重寫 sudoers 註解（visudo -c 驗過才放）。
#   重新開放的順序：密碼 → 首登改 → 解鎖 → shell → sudoers → 最後才延到期日；中途失敗帳號仍是過期（關閉）狀態。
#   v1.3 依 Antigravity 檢核：密碼不經 shell 展開、只在子 shell 內接 chpasswd（關 xtrace／core）；記錄操作人／來源／單號；到期日跨月底不進位。
# =============================================================================
TA=${LIM_TEMP_ACCT:-appinstall}
TA_SUDO=${LIM_TEMP_SUDO:-/etc/sudoers.d/90-$TA}
TA_CONF="$SD/golive_site.conf"

ta_name_ok() {   # 帳號名與 sudoers 檔名防呆（sudo 會忽略檔名有「.」或結尾「~」的檔）
    [[ $TA =~ ^[a-z_][a-z0-9_-]*$ && $TA != root ]] || { err "臨時帳號名稱不合法：$TA"; return 1; }
    local b; b=$(basename "$TA_SUDO")
    [[ $TA_SUDO == /etc/sudoers.d/* || -n ${LIM_TEMP_SUDO:-} ]] && [[ $b != *.* && $b != *~ ]] || { err "sudoers 檔名不合法：$TA_SUDO"; return 1; }
    if id "$TA" >/dev/null 2>&1 && (( $(id -u "$TA") < 1000 )); then err "$TA 是系統帳號（UID<1000），本選單不處理"; return 1; fi
}

ta_who() {   # 操作人：登入本人（loginuid）／sudo 前帳號／來源
    local id="" u="" src
    [[ -r /proc/self/loginuid ]] && read -r id < /proc/self/loginuid
    [[ -n $id && $id != 4294967295 ]] && u=$(id -nu "$id" 2>/dev/null)
    src=$(who -m 2>/dev/null | sed -n 's/.*(\([^()]*\))[[:space:]]*$/\1/p')
    printf '%s' "操作人=${u:-${SUDO_USER:-$(id -nu)}} 來源=${src:-${SSH_CLIENT%% *}}"
}

ta_procs() {   # 這個帳號登入後產生的所有程序（含 sudo 成 root 的）：看 loginuid，也看 uid
    local uid p l; uid=$(id -u "$TA" 2>/dev/null) || return 0
    for p in /proc/[0-9]*; do
        l=$(cat "$p/loginuid" 2>/dev/null) || continue
        if [[ $l == "$uid" ]] || [[ $(stat -c %u "$p" 2>/dev/null) == "$uid" ]]; then echo "${p#/proc/}"; fi
    done
}

ta_state() {   # 印「開放中」或「已關閉（到期）」：跟 pam_unix 同算法（今天 UTC 日數 ≥ shadow 第 8 欄＝過期）
    local e; e=$(getent shadow "$TA" 2>/dev/null | cut -d: -f8)
    if [[ $e =~ ^[0-9]+$ ]] && (( $(date +%s) / 86400 >= 10#$e )); then echo "已關閉（帳號到期，不能登入、不能 sudo）"
    elif [[ $e =~ ^[0-9]+$ ]]; then echo "開放中（到期 $(date -u -d "@$(( 10#$e * 86400 ))" +%F) 08:00 自動關閉）"
    else echo "開放中（沒設到期日！）"; fi
}

ta_show() {   # 顯示臨時帳號現況
    say "  帳號：$(id "$TA" 2>&1)"
    id "$TA" >/dev/null 2>&1 && say "  狀態：$(ta_state)"
    chage -l "$TA" 2>/dev/null | sed 's/^/    /'
    if [[ -e $TA_SUDO ]]; then say "  sudo 設定：$TA_SUDO 存在（帳號到期時不生效，保留給重新開放）"; sed 's/^/    /' "$TA_SUDO"; else say "  sudo 設定：$TA_SUDO 不存在"; fi
    id -nG "$TA" 2>/dev/null | tr ' ' '\n' | grep -qxE 'wheel|sudo' && warn "$TA 在 wheel／sudo 群組裡（另一條 sudo 權限來源）"
    local n; n=$(ta_procs | wc -l)
    (( n > 0 )) && warn "$TA 目前有 $n 個程序（含 sudo 出去的；帳號到期前就登入的連線不會被踢掉）：ps -o pid,user,lstart,cmd -p \$(其 PID)"
}

ta_conf_ok() {   # 預設密碼設定檔：root 擁有、不是連結、只有 root 能讀寫（600／400）
    [[ -f $TA_CONF ]] || return 1
    local own perm; read -r own perm < <(stat -c '%U %a' "$TA_CONF" 2>/dev/null) || return 1
    if [[ -L $TA_CONF || $own != root ]] || (( (8#$perm & 8#077) != 0 )) || ! safe_root_file "$SD"; then
        warn "$TA_CONF 權限不安全（$own $perm，要 root 600），不讀預設密碼，改成現場輸入"; return 1; fi
    grep -qE '^[[:space:]]*TEMP_ACCT_DEFAULT_PASS=' "$TA_CONF" || return 1
    ta_pass_line 2>/dev/null | awk '{sub(/^[^:]*:/, ""); exit !(length($0) > 0 && index($0, "<填入>") == 0)}' 
}
ta_pass_line() {   # 印「帳號:密碼」給 chpasswd；純文字解析，不經 shell 展開（引號成對就剝掉）
    ( set +x
      awk -v u="$TA" '
        /^[[:space:]]*TEMP_ACCT_DEFAULT_PASS=/ {
            v=$0; sub(/^[[:space:]]*TEMP_ACCT_DEFAULT_PASS=/, "", v)
            q=substr(v,1,1)
            if (q=="\"" || q=="\047") { i=index(substr(v,2), q); if (i>0) v=substr(v,2,i-1); else v="" }
            else { sub(/[[:space:]]+#.*$/, "", v); sub(/[[:space:]]+$/, "", v) }
            last=v }
        END { if (last=="") exit 1; printf "%s:%s\n", u, last }' "$TA_CONF" )
}

ta_expire_date() {   # $1 = 7d 或 1m；1 個月＝下個月同一天，沒有那天就取月底（1/31 → 2/28）
    if [[ $1 == 7d ]]; then date -d '+7 days' +%F; return; fi
    local y m d last
    read -r y m d < <(date '+%Y %m %d'); m=$((10#$m)); d=$((10#$d))
    (( m == 12 )) && { y=$((y+1)); m=1; } || m=$((m+1))
    last=$(date -d "$(printf '%04d-%02d-01' "$y" "$m") +1 month -1 day" +%d); last=$((10#$last))
    (( d > last )) && d=$last
    printf '%04d-%02d-%02d\n' "$y" "$m" "$d"
}

ta_ask_env() {   # → TA_ENV／TA_EXP／TA_DAYS
    ask "這台是 1) 正式機（7 天） 2) 測試機（1 個月）" "" || return 1
    case $A in
        1) TA_ENV=正式機; TA_EXP=$(ta_expire_date 7d) ;;
        2) TA_ENV=測試機; TA_EXP=$(ta_expire_date 1m) ;;
        *) err "請輸入 1 或 2"; return 1 ;;
    esac
    TA_DAYS=$(( ( $(date -d "$TA_EXP" +%s) - $(date -d "$(date +%F)" +%s) + 43200 ) / 86400 ))
}

ta_set_pass() {   # $1＝1 用設定檔預設密碼；0 現場 passwd
    local rc=0
    if (( $1 )); then
        ( set +x; ulimit -c 0; ta_pass_line | chpasswd ) >> "$LOG" 2>&1 || rc=$?
        say "  # chpasswd（預設密碼，未記錄）"
    else
        say "  # passwd $TA"
        passwd "$TA" || rc=$?
    fi
    return $rc
}

ta_write_sudoers() {   # $1＝第一行註解（建於／重新開放於…）；暫存檔 visudo -c 驗過才換上去，舊檔先備份
    local tmp
    tmp=$(mktemp "${TA_SUDO}.XXXX") || { err "建不了暫存檔"; return 1; }
    printf '# 臨時安裝帳號：%s %s，%s\n# 到期 chage -E 自動關閉（PAM 擋登入與 sudo）；AP 再申請用 LINUX_init_menu 6) 設定 → 2 重新開放\n%s ALL=(ALL) ALL\n' \
        "$1" "$(date '+%FT%T%z')" "$TA_WHO" "$TA" > "$tmp"
    chmod 0440 "$tmp"
    visudo -cf "$tmp" >> "$LOG" 2>&1 || { rm -f "$tmp"; err "sudoers 驗證失敗，沒有放上去"; return 1; }
    if [[ -e $TA_SUDO ]]; then run cp -p "$TA_SUDO" "/root/$(basename "$TA_SUDO").bak.$(date +%Y%m%d_%H%M%S)" || { rm -f "$tmp"; return 1; }; fi
    mv -f "$tmp" "$TA_SUDO" || { rm -f "$tmp"; err "放不上 $TA_SUDO"; return 1; }
    if command -v restorecon >/dev/null; then restorecon "$TA_SUDO" 2>/dev/null || warn "restorecon $TA_SUDO 失敗，請確認 SELinux 標籤"; fi
    visudo -c >> "$LOG" 2>&1 || warn "整體 visudo -c 沒過，請檢查 /etc/sudoers 與 /etc/sudoers.d（詳見 $LOG）"
    return 0
}

ta_create() {
    echo; echo -e "${C_B}== 建立臨時安裝帳號 $TA ==${C_0}"
    ta_name_ok || return 1
    if id "$TA" >/dev/null 2>&1; then
        warn "$TA 已經存在，不覆蓋。現況如下（AP 要再用請選 2「重新開放」）："; ta_show; return 0
    fi
    [[ -L $TA_SUDO ]] && { err "$TA_SUDO 是符號連結，不處理"; return 1; }
    local orphan=0; [[ -e $TA_SUDO ]] && orphan=1
    (( orphan )) && warn "$TA 不存在，但 $TA_SUDO 還在（舊的權限檔）：建立時會先備份並移除它，最後重新寫一份"
    ta_ask_env || return 1
    ask "申請單號（沒有可空白）" "" || return 1; local tk=${A//[^A-Za-z0-9_-]/}
    local usepw=0; ta_conf_ok && usepw=1
    echo; echo -e "${C_B}== 確認：將執行下列指令 ==${C_0}"
    (( orphan )) && echo "  cp -p $TA_SUDO /root/；rm -f $TA_SUDO   ← 先拿掉舊權限檔，帳號建好前不會有 sudo"
    echo "  useradd -m $TA"
    echo "  chage -E $TA_EXP $TA    ← $TA_ENV，$TA_DAYS 天後到期（$TA_EXP 08:00 起不能登入、不能 sudo：系統以 UTC 00:00 判定）"
    if (( usepw )); then echo "  （用 golive_site.conf 的預設密碼）chpasswd ← 從 stdin 餵，不顯示、不寫紀錄"
    else echo "  passwd $TA            ← 等一下請你自己輸入密碼兩次（golive_site.conf 沒設 TEMP_ACCT_DEFAULT_PASS）"; fi
    echo "  chage -d 0 $TA       ← 第一次登入強制改密碼"
    echo "  $TA_SUDO：$TA ALL=(ALL) ALL（visudo -c 驗證過才放上去，權限 0440）"
    yes_no "確定建立？" || { say "已取消，什麼都沒改。"; return 1; }
    ta_do_create "${tk:-無}" "$usepw" "$orphan"
}
ta_do_create() {   # 不問：$1 單號 $2 用預設密碼(1/0) $3 有舊權限檔(1/0)；要先設好 TA_ENV／TA_EXP／TA_DAYS
    local tk=$1 usepw=$2 orphan=$3
    TA_WHO="$(ta_who) 單號=$tk 環境=$TA_ENV 到期=$TA_EXP"
    say "  建立臨時帳號：$TA_WHO"
    if (( orphan )); then
        run cp -p "$TA_SUDO" "/root/$(basename "$TA_SUDO").bak.$(date +%Y%m%d_%H%M%S)" && run rm -f "$TA_SUDO" || { err "舊權限檔拿不掉，不建立"; return 1; }
    fi
    run useradd -m "$TA" || return 1
    fail() { err "$1；帳號維持關閉（chage -E 0、usermod -L）。修好原因後用 2「重新開放」重做"; chage -E 0 "$TA" >/dev/null 2>&1; usermod -L "$TA" >/dev/null 2>&1; return 1; }
    run chage -E 0 "$TA" || { fail "先關閉帳號失敗"; return 1; }     # 先關上：後面任何一步失敗，留下的帳號都是關閉的
    local rc=0; ta_set_pass "$usepw" || rc=$?
    (( rc == 0 )) || { fail "密碼沒設成功（rc=$rc）"; return 1; }
    run chage -d 0 "$TA" || { fail "設定首登改密碼失敗"; return 1; }
    ta_write_sudoers "LINUX_init_menu 建於" || { fail "sudoers 沒設成功"; return 1; }
    run chage -E "$TA_EXP" "$TA" || { fail "設定到期日失敗"; return 1; }     # 最後一步才開放
    ok "$TA 建好：$TA_ENV，到期 $TA_EXP（$TA_DAYS 天），第一次登入要改密碼"
    say "  到期當天起自動不能登入、不能 sudo（不用回來刪）；AP 再申請用 2「重新開放」"
    ta_show
}
ta_auto() {   # 選單 A：$1＝PROD|UAT；不問。已存在不動；沒預設密碼檔（或權限不安全）就跳過。結果一句放 TA_RES 給 A 彙整
    LAST_ERR=""
    ta_name_ok || { TA_RES="臨時帳號 $TA 沒建：${LAST_ERR:-帳號名稱不合規定，原因見 $LOG}"; return 1; }
    if id "$TA" >/dev/null 2>&1; then TA_RES="（資訊）臨時帳號 $TA 已存在，沒動：$(ta_state)"; return 0; fi
    [[ -L $TA_SUDO ]] && { TA_RES="臨時帳號 $TA 沒建：$TA_SUDO 是符號連結"; return 1; }
    ta_conf_ok || { TA_RES="臨時帳號 $TA 沒建：golive_site.conf 沒有 TEMP_ACCT_DEFAULT_PASS，或檔案不是 root 600（A 不現場問密碼；補好重按 A，或選單 6→1）"; return 1; }
    case $1 in
        PROD) TA_ENV=正式機; TA_EXP=$(ta_expire_date 7d) ;;
        UAT)  TA_ENV=測試機; TA_EXP=$(ta_expire_date 1m) ;;
        *) TA_RES="臨時帳號 $TA 沒建：判斷不出正式／測試（不知道到期日要 7 天還 1 個月）"; return 1 ;;
    esac
    TA_DAYS=$(( ( $(date -d "$TA_EXP" +%s) - $(date -d "$(date +%F)" +%s) + 43200 ) / 86400 ))
    local orphan=0; [[ -e $TA_SUDO ]] && orphan=1
    LAST_ERR=""
    if ta_do_create "A自動建立" 1 "$orphan"; then TA_RES="（資訊）臨時帳號 $TA 已建：$TA_ENV，到期 $TA_EXP，首登要改密碼"; return 0; fi
    TA_RES="臨時帳號 $TA 沒建成：${LAST_ERR:-原因見 $LOG}（帳號維持關閉）"; return 1
}

ta_reopen() {   # 到期關閉的帳號重新給一次：新密碼、首登改、解鎖、shell 還原、重設到期、單號、重寫 sudoers
    echo; echo -e "${C_B}== 重新開放臨時安裝帳號 $TA ==${C_0}"
    ta_name_ok || return 1
    if ! id "$TA" >/dev/null 2>&1; then err "$TA 不存在，請用 1「建立」"; return 1; fi
    [[ -L $TA_SUDO ]] && { err "$TA_SUDO 是符號連結，不處理"; return 1; }
    getent shadow "$TA" >/dev/null 2>&1 || { err "$TA 不是本機帳號（讀不到 shadow，可能是 LDAP／AD），本選單不處理"; return 1; }
    ta_show
    [[ $(ta_state) == 開放中* ]] && warn "$TA 目前還在開放中；重新開放會換新密碼並重設到期日"
    ta_ask_env || return 1
    local tk=""
    while [[ -z $tk ]]; do
        ask "申請單號（必填，英數 _ -）" "" || return 1; tk=${A//[^A-Za-z0-9_-]/}
        [[ -z $tk ]] && echo "  要填申請單號（重新開放一定要有單）"
    done
    local usepw=0; ta_conf_ok && usepw=1
    local sh; sh=$(getent passwd "$TA" | cut -d: -f7); local fixsh=0
    [[ $sh == */nologin || $sh == */false || -z $sh ]] && fixsh=1
    echo; echo -e "${C_B}== 確認：將執行下列指令（順序照這樣，最後一步才開放登入）==${C_0}"
    if (( usepw )); then echo "  1. chpasswd（golive_site.conf 的預設密碼，從 stdin 餵，不顯示、不寫紀錄）"
    else echo "  1. passwd $TA        ← 等一下請你自己輸入新密碼兩次"; fi
    echo "  2. chage -d 0 $TA    ← 第一次登入強制改密碼"
    echo "  3. usermod -U $TA    ← 解鎖（有鎖才做）；faillock --user $TA --reset（登入失敗次數歸零）"
    (( fixsh )) && echo "  4. usermod -s /bin/bash $TA   ← 登入 shell 目前是 ${sh:-空}，還原成 /bin/bash"
    echo "  4b. 前次留下的 ~$TA/.ssh/authorized_keys 與 crontab 備份到 /root 後清掉（新申請不沿用舊公鑰與排程）"
    echo "  5. 重寫 $TA_SUDO（舊檔備份到 /root；註解記重新開放時間／操作人／單號 $tk／$TA_ENV／到期 $TA_EXP；visudo -c 驗過才換）"
    echo "  6. chage -E $TA_EXP $TA   ← $TA_ENV，$TA_DAYS 天後到期，到期自動再關閉"
    echo "  （任一步失敗就停，帳號維持「到期／關閉」，不會半開）"
    yes_no "確定重新開放？" || { say "已取消，什麼都沒改。"; return 1; }

    TA_WHO="$(ta_who) 單號=$tk 環境=$TA_ENV 到期=$TA_EXP"
    say "  重新開放臨時帳號：$TA_WHO"
    local now_exp; now_exp=$(getent shadow "$TA" | cut -d: -f8)
    if [[ -z $now_exp ]] || ! { [[ $now_exp =~ ^[0-9]+$ ]] && (( $(date +%s) / 86400 >= 10#$now_exp )); }; then
        run chage -E 0 "$TA" || return 1   # 還開著（或沒設到期）：先關上，做完最後一步才打開
    fi
    local rc=0; ta_set_pass "$usepw" || rc=$?
    (( rc == 0 )) || { err "密碼沒設成功（rc=$rc），停在這裡；帳號維持關閉"; return 1; }
    run chage -d 0 "$TA" || { err "首登改密碼沒設成功，帳號維持關閉"; return 1; }
    if getent shadow "$TA" | cut -d: -f2 | grep -q '^!'; then run usermod -U "$TA" || { err "解鎖失敗，帳號維持關閉"; return 1; }; fi
    command -v faillock >/dev/null && run faillock --user "$TA" --reset
    if (( fixsh )); then run usermod -s /bin/bash "$TA" || { err "shell 還原失敗，帳號維持關閉"; return 1; }; fi
    local home ts; home=$(getent passwd "$TA" | cut -d: -f6); ts=$(date +%Y%m%d_%H%M%S)
    if [[ -n $home && -f $home/.ssh/authorized_keys && ! -L $home/.ssh/authorized_keys ]]; then
        run cp -p "$home/.ssh/authorized_keys" "/root/${TA}_authorized_keys.bak.$ts" && run rm -f "$home/.ssh/authorized_keys" || { err "舊公鑰清不掉，帳號維持關閉"; return 1; }
    fi
    if crontab -l -u "$TA" >/dev/null 2>&1; then
        crontab -l -u "$TA" > "/root/${TA}_crontab.bak.$ts" 2>/dev/null && run crontab -r -u "$TA" || { err "舊排程清不掉，帳號維持關閉"; return 1; }
    fi
    ta_write_sudoers "LINUX_init_menu 重新開放於" || { err "sudoers 沒寫成功，帳號維持關閉"; return 1; }
    run chage -E "$TA_EXP" "$TA" || { err "到期日沒設成功，帳號維持關閉"; return 1; }
    ok "$TA 已重新開放：$TA_ENV，到期 $TA_EXP（$TA_DAYS 天），第一次登入要改密碼；單號 $tk"
    ta_show
}

# ---------- syslog 轉送 ArcSight（呼叫 golive_check --install-arcsight：依機房去掉範本那行的 #，驗過才重啟）----------
arc_setup() {
    echo; echo -e "${C_B}== syslog 轉送 ArcSight ==${C_0}"
    local rc=0; run_sub golive_check_linux --install-arcsight -n || rc=$?
    case $rc in
        0) yes_no "照上面做？（會先備份 /etc/rsyslog.conf，驗過才重啟 rsyslog）" || { say "已取消，什麼都沒改。"; return 1; }
           run_sub golive_check_linux --install-arcsight ;;
        3) return 0 ;;
        *) warn "沒有改（原因見上面）"; return 1 ;;
    esac
}

# ---------- 安裝防毒（Trend Micro Deep Security Agent：套件／服務 ds_agent）----------
av_install() {   # $1＝auto：不問（多支取版號最大、不 y/N）
    local auto=0; [[ $1 == auto ]] && auto=1
    echo; echo -e "${C_B}== 安裝防毒（ds_agent）==${C_0}"
    if rpm -q ds_agent >/dev/null 2>&1; then
        say "已安裝：$(rpm -q ds_agent)；服務 $(systemctl is-active ds_agent 2>/dev/null)、開機啟動 $(systemctl is-enabled ds_agent 2>/dev/null)。不重裝。"
        systemctl is-active --quiet ds_agent 2>/dev/null || warn "有裝但服務沒在跑：先確認不是複製範本沒重新註冊、也沒有他牌防毒，再 systemctl enable --now ds_agent"
        return 0
    fi
    local -a F=(); local f rp seen="|"
    shopt -s nullglob
    for f in "$SD"/Agent-PGPCore-*.rpm /root/Agent-PGPCore-*.rpm; do
        rp=$(readlink -f "$f"); [[ $seen == *"|$rp|"* ]] && continue; seen+="$rp|"; F+=("$f")
    done
    shopt -u nullglob
    (( ${#F[@]} )) || { err "找不到 Agent-PGPCore-*.rpm：請把官方安裝檔放到 $SD 或 /root"; return 1; }
    # 只留這台能裝的：架構＝本機（或 noarch）、RELEASE 帶 elN 的要跟本機 RHEL 主版號一樣（EL8／EL9／EL10 放在一起也不會挑錯）
    local maj arch rel ar vr; maj=$(. "${LIM_OSREL:-/etc/os-release}" 2>/dev/null; [[ " $ID $ID_LIKE " =~ [[:space:]](rhel|centos|fedora|rocky|almalinux|ol)[[:space:]] ]] && echo "${VERSION_ID%%.*}"); arch=$(uname -m)
    local -a G=(); local -A VR=()
    for f in "${F[@]}"; do
        IFS=' ' read -r rel ar vr < <(rpm -qp --qf '%{RELEASE} %{ARCH} %{VERSION}-%{RELEASE}\n' "$f" 2>/dev/null) || { say "  略過 $f：讀不出 rpm 資訊（不是有效的 rpm？）"; continue; }
        [[ $ar == "$arch" || $ar == noarch ]] || { say "  略過 $f：架構 $ar，本機是 $arch"; continue; }
        if [[ $rel =~ el([0-9]+) && -n $maj && ${BASH_REMATCH[1]} != "$maj" ]]; then say "  略過 $f：給 EL${BASH_REMATCH[1]}，本機是 EL$maj"; continue; fi
        G+=("$f"); VR[$f]=$vr
    done
    (( ${#G[@]} )) || { err "找到 ${#F[@]} 支 Agent-PGPCore-*.rpm，但沒有一支適合這台（EL${maj:-?}、$arch），請放對應版本的官方安裝檔"; return 1; }
    F=("${G[@]}")
    local R=${F[0]} i
    if (( ${#F[@]} > 1 && auto )); then
        R=$(for f in "${F[@]}"; do printf '%s\t%s\n' "${VR[$f]}" "$f"; done | LC_ALL=C sort -V | tail -1 | cut -f2-)
        say "  找到 ${#F[@]} 支適合這台的安裝檔，取版號最大的：$R"
    elif (( ${#F[@]} > 1 )); then
        echo "找到 ${#F[@]} 支安裝檔："
        for i in "${!F[@]}"; do printf '  %d) %s\n' "$((i+1))" "${F[$i]}"; done
        ask "裝哪一支（輸入編號）" "" || return 1
        is_num "$A" && (( A <= ${#F[@]} )) || { err "編號不對"; return 1; }
        R=${F[$((A-1))]}
    fi
    safe_root_file "$R" || { err "$R 不是 root 擁有、是連結、或別人可寫，為安全不裝：chown root:root '$R'; chmod 600 '$R'"; return 1; }
    local nm; nm=$(rpm -qp --qf '%{NAME} %{VERSION}-%{RELEASE}.%{ARCH}' "$R" 2>/dev/null) || { err "$R 不是有效的 rpm"; return 1; }
    [[ $nm == "ds_agent "* ]] || { err "$R 的套件名是「${nm%% *}」，不是 ds_agent，不裝"; return 1; }
    # 先只驗檔案內容檢查碼（不看簽章）：不對＝檔案損毀或被改過，不裝
    local dg sig; dg=$(LC_ALL=C rpm -K --nosignature "$R" 2>&1)
    if (( $? != 0 )) || grep -qiE 'NOT OK|BAD' <<<"$dg" || ! grep -q ' OK' <<<"$dg"; then
        err "rpm 檢查碼不對（檔案損毀或被改過），不裝：$dg"; return 1; fi
    # 再看原廠簽章：本機沒金鑰（NOKEY）只提醒、照樣讓人決定；有金鑰但簽章不符（BAD）＝被改過，不裝
    sig=$(LC_ALL=C rpm -Kv "$R" 2>&1)
    if grep -qi NOKEY <<<"$sig"; then
        warn "檔案完整，但本機沒有原廠簽章金鑰，請確認安裝檔來自官方（$(grep -i -m1 NOKEY <<<"$sig" | sed 's/^ *//')）"
    elif grep -qiE 'NOT OK|BAD' <<<"$sig"; then
        err "rpm 原廠簽章不符（檔案被改過或不是原廠簽的），不裝：$sig"; return 1
    fi
    local pm=dnf; command -v dnf >/dev/null || pm=yum
    echo; echo -e "${C_B}== 確認：將執行下列指令 ==${C_0}"
    echo "  $pm -y --disablerepo='*' install $R    ← ${nm#ds_agent }（不讀任何套件來源；不成功且 rpm --test 通過就改用 rpm -ivh）"
    echo "  systemctl enable --now ds_agent"
    (( auto )) || yes_no "確定安裝？" || { say "已取消，什麼都沒改。"; return 1; }
    say "  安裝中（最多 10 分鐘，畫面不會動；輸出寫在 $LOG）…"
    # v1.4.7（007T）：本機 rpm 不讀 repo——範本的光碟來源（file:///mnt/…）啟用但沒掛，dnf 讀 metadata 就整個失敗；相依套件本機已齊
    local l0 irc=0 why i0=$SECONDS; l0=$(wc -l < "$LOG" 2>/dev/null) || l0=0
    run timeout -k 10 600 "$pm" -y --disablerepo='*' --setopt=timeout=20 --setopt=retries=1 install "$R" || irc=$?
    if (( irc )) && say "  $pm 沒裝成（rc=$irc），用 rpm -ivh --test 檢查相依…" && run rpm -ivh --test "$R"; then
        say "  相依套件已齊，改用 rpm -ivh 安裝"; irc=0; run timeout -k 10 600 rpm -ivh "$R" || irc=$?
    fi
    if (( irc )); then
        why=$(tail -n +"$((l0 + 1))" "$LOG" 2>/dev/null | grep -iE 'error|problem|nothing provides|conflict|cannot|failed|錯誤|無法|找不到|沒有' | grep -v '指令失敗' | tail -n 3)
        [[ -n $why ]] || why=$(tail -n +"$((l0 + 1))" "$LOG" 2>/dev/null | grep -v '指令失敗' | tail -n 3)
        (( (irc == 124 || irc == 137) && SECONDS - i0 >= 590 )) && why="超過 10 分鐘被中止（連不到套件來源？Satellite 註冊了嗎？）"$'\n'"$why"
        why=$(sed -E 's/\x1b\[[0-9;?]*[ -\/]*[@-~]//g' <<<"$why" | tr -d '\000-\010\013-\037\177')
        say "  dnf 失敗原因："; sed 's/^/    /' <<<"$why"
        LAST_ERR="dnf 安裝失敗（rc=$irc）：$(tail -n 1 <<<"$why" | cut -c1-200)"
        return 1
    fi
    rpm -q ds_agent >/dev/null 2>&1 || { err "裝完 rpm -q ds_agent 還是查不到，詳見 $LOG"; return 1; }
    run systemctl enable ds_agent
    systemctl is-active --quiet ds_agent 2>/dev/null || run systemctl start ds_agent
    for i in 1 2 3 4 5 6 7 8 9 10; do systemctl is-active --quiet ds_agent 2>/dev/null && break; sleep 1; done
    if systemctl is-active --quiet ds_agent 2>/dev/null; then ok "防毒已安裝：$(rpm -q ds_agent)，服務執行中、開機啟動 $(systemctl is-enabled ds_agent 2>/dev/null)"
    else err "已安裝但服務沒起來：systemctl status ds_agent、journalctl -u ds_agent -n 30"; return 1; fi
    say "  提醒：服務在跑不等於已註冊到防毒管理主機，註冊（啟用）照防毒管理者的步驟做"
}

# ---------- v1.4.6（007T 12-04）：A 前置檢查 ----------
a_need_sat() {   # RHEL、有 subscription-manager、還沒有註冊憑證 → 要先註冊（不呼叫 subscription-manager：沒註冊時它會連 Red Hat 卡約 2 分鐘）
    [[ -f ${LIM_REDHAT_FILE:-/etc/redhat-release} ]] && command -v subscription-manager >/dev/null 2>&1 && [[ ! -s ${LIM_SAT_CERT:-/etc/pki/consumer/cert.pem} ]]
}
a_media_check() {   # v1.4.7（007T）：範本的光碟來源（baseurl=file://…）啟用但沒掛 → 之後所有 dnf 都失敗；只列出、不改 repo 檔（手動，跟 Satellite 註冊一起處理）
    local d=${LIM_REPO_DIR:-/etc/yum.repos.d} bad="" id p
    [[ -d $d ]] || return 0
    while IFS='|' read -r id p; do
        [[ -d $p && -n $(ls -A "$p" 2>/dev/null) ]] || bad+="${bad:+、}$id（$p）"
    done < <(awk '
        function out() { if (id != "" && en && url ~ /^file:\/\//) { sub(/^file:\/\//, "", url); print id "|" url } }
        FNR == 1 { out(); id = "" }
        /^[ \t]*\[/ { out(); id = $0; gsub(/^[ \t]*\[|\][ \t\r]*$/, "", id); en = 1; url = ""; next }
        /^[ \t]*enabled[ \t]*=/ { v = $0; sub(/^[^=]*=[ \t]*/, "", v); en = (v ~ /^(1|[Yy]es|[Tt]rue)/); next }
        /^[ \t]*baseurl[ \t]*=/ { v = $0; sub(/^[^=]*=[ \t]*/, "", v); sub(/[ \t\r]+$/, "", v); url = v; next }
        END { out() }' "$d"/*.repo 2>/dev/null)
    [[ -z $bad ]] && return 0
    note "本機光碟來源已啟用但沒有掛載：$bad → 之後所有 dnf 都會失敗。手動：掛上光碟，或把該 repo 改 enabled=0（跟 Satellite 註冊一起處理）"
}
a_conf_perm() {   # golive_site.conf 內含密碼：不是 root 600 時，臨時帳號、root 密碼、SNMP 都會被跳過
    # root 擁有、別人不能寫的一般檔（640、644、700…）→ 直接改成 600（只會更嚴；內容本來就只該給 root 看）
    # 別人能寫、不是 root 擁有、或是連結 → 不動（內容可能被改過，改權限不代表可信），大字提示先看內容、寫進報告
    local c=$TA_CONF own perm how
    [[ -e $c || -L $c ]] || return 0
    if [[ -L $c ]]; then own=連結; perm="→ $(readlink "$c")"; how="刪掉這個連結，把實體檔 golive_site.conf 放在這裡（root 擁有、chmod 600）"
    else
        read -r own perm < <(stat -c '%U %a' "$c" 2>/dev/null) || return 0
        [[ $own == root && ( $perm == 600 || $perm == 400 ) ]] && return 0
        if [[ -f $c && $own == root ]] && (( (8#$perm & 8#022) == 0 )) && run chmod 600 "$c"; then
            ok "golive_site.conf 權限 $perm → 600（內含密碼只給 root 讀；不改的話臨時帳號、root 密碼、SNMP 都會被跳過）"; return 0; fi
        how="先打開確認內容沒被別人改過，再 chown root:root $c; chmod 600 $c"
    fi
    echo -e "${C_R}################################################################${C_0}"
    echo -e "${C_R}#  $c：$own $perm${C_0}"
    echo -e "${C_R}#  → 臨時帳號、root 密碼、SNMP community 都會跳過${C_0}"
    echo -e "${C_R}#  請：$how，然後重按 A${C_0}"
    echo -e "${C_R}################################################################${C_0}"
    note "golive_site.conf 不是 root 擁有的 600（$own $perm）：臨時帳號、root 密碼、SNMP 都跳過；$how，然後重按 A"
}

# ---------- A 開頭問主機名（v1.4.4）：看起來已正確就不問 ----------
hn_looks_ok() {   # $1 主機名 $2 PROD|UAT|空 → 0＝看起來已正確
    local h=${1,,} s; s=${h%%.*}
    [[ ${#h} -le 253 && $h =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)*$ && ! $h =~ ^[0-9.]+$ ]] || return 1
    case $s in localhost*|*template*|*tmpl*|rhel*|centos*|rocky*|alma*|redhat*|linux*|newvm*|new-*) return 1;; esac
    [[ $2 == UAT && ${s: -1} != t ]] && return 1      # 測試機主機名要以 T 結尾（主程式 1.2 同規則）
    [[ $2 == PROD && $s =~ [0-9]t$ ]] && return 1     # 正式機不像測試機
    [[ $1 =~ [A-Z] ]] && return 1                    # Linux 慣例小寫
    return 0
}
a_hostname() {   # $1＝PROD|UAT|空
    local cur a i lbl bad; cur=$(hostnamectl --static 2>/dev/null || hostname)
    if hn_looks_ok "$cur" "$1"; then say "主機名：$cur（看起來正確，不問）"; return 0; fi
    if [[ ! -t 0 ]]; then note "主機名 $cur 看起來不對，但沒有終端機可以問，沒改"; return 0; fi
    say "目前主機名：$cur（$( [[ $1 == UAT ]] && echo "測試機要以 t 結尾；" )看起來還沒設好）"
    for i in 1 2 3; do
        IFS= read -r -p "請輸入這台的主機名（小寫，例 secsvr194-007t；直接 Enter＝不改）：" a || a=""
        a=$(trim "$a"); a=${a,,}
        [[ -z $a ]] && { note "主機名沒改（$cur），開頭問的時候直接按了 Enter"; return 0; }
        bad=0
        [[ ${#a} -le 253 && $a =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)*$ && ! $a =~ ^[0-9.]+$ ]] || bad=1
        IFS=. read -ra _l <<<"$a"; for lbl in "${_l[@]}"; do (( ${#lbl} <= 63 )) || bad=1; done
        (( bad )) && { warn "格式不對：只能用小寫英數與 -（不能開頭或結尾、不能全是數字），每段最多 63 字"; continue; }
        [[ $1 == UAT && ${a%%.*} != *t ]] && warn "提醒：測試機主機名慣例以 t 結尾（照你打的設，檢查 1.2 會標出來）"
        if [[ $a == "$cur" ]]; then say "跟目前一樣，不改"; return 0; fi
        run hostnamectl set-hostname "$a" && { ok "主機名已改成 $a（/etc/hosts 那一行等一下檢查時會自動補）"; return 0; }
        note "主機名改不成 $a（hostnamectl 失敗，詳見 $LOG）"; return 0
    done
    note "主機名沒改（$cur）：連續 3 次格式不對"
}
# ---------- A 收尾（v1.4.4）：印報告位置與雜湊值 → 自動重開機（可關） ----------
a_finish() {   # $1＝主程式寫的結果檔 $2＝noreboot 時不重開 $3＝主程式回傳碼（正常＝自動設定失敗數；不一樣＝中途異常結束，裁判 2026-12-04）
    local out tgz sums k ff
    out=$(sed -n 's/^OUT_DIR=//p' "$1" 2>/dev/null | head -n 1); tgz=$(sed -n 's/^TGZ=//p' "$1" 2>/dev/null | head -n 1); sums=$(sed -n 's/^SUMS=//p' "$1" 2>/dev/null | head -n 1)
    echo; echo -e "${C_B}== 最終報告 ==${C_0}"
    if [[ -z $out || ! -d $out ]]; then err "主程式沒有產出最終報告（中途出錯或被中斷），為了安全不自動重開機；看上面訊息與 $LOG"; return 1; fi
    say "報告資料夾：$out"; [[ -n $tgz && -f $tgz ]] && say "整包（下載這個）：$tgz"
    if [[ -n $sums && -f $sums ]]; then say "雜湊值 SHA-256（$sums）："; sed 's/^/  /' "$sums" | tee -a "$LOG"; fi
    if [[ $(sed -n 's/^GATED=//p' "$1" 2>/dev/null | head -n 1) == 1 ]]; then say "這次只檢查、沒有改任何設定（root 密碼已被改過或無法確認），不用重開機"; return 0; fi
    if [[ $2 == noreboot ]]; then say "這次選了「做完不重開機」：SELinux 關閉、核心模組停用等要重開機才完全生效，記得找時間重開"; return 0; fi
    echo; while read -r -t 0.1 -n 10000 k; do :; done 2>/dev/null   # 清掉前面殘留的按鍵，不讓舊的 Enter 直接觸發重開
    ff=$(sed -n 's/^FIXFAIL=//p' "$1" 2>/dev/null | head -n 1)
    if [[ ! $ff =~ ^[0-9]+$ ]] || (( ${3:-0} != ff % 256 )); then   # 主程式回傳碼跟失敗數對不上＝中途被中斷或出錯 → 當作有問題，不自動重開
        warn "主程式結束狀態不正常（rc=${3:-?}，自動設定失敗數=${ff:-?}），不自動倒數重開"; ff=${ff:-0}; [[ $ff =~ ^[0-9]+$ ]] || ff=0; (( ff > 0 )) || ff=1
    fi
    if [[ $ff =~ ^[0-9]+$ ]] && (( ff > 0 )); then   # 有自動設定失敗：不倒數，一定要人確認（避免 SSH／網路設定壞掉時重開後連不回來）
        warn "★ 有 $ff 項自動設定失敗（看報告最上面）。重開機前請先確認不會連不回來"
        printf '要現在重開機嗎？輸入 y 再按 Enter 才會重開（其他＝不重開）：'; k=""; IFS= read -r k || true; k=$(trim "$k")
        if [[ $k != y && $k != Y ]]; then say "沒有重開機，處理完失敗項目後記得自己重開（reboot）"; return 0; fi
    else
        warn "★ 15 秒後自動重開機（SELinux 關閉、核心模組停用要重開才完全生效）；SSH 會斷線，約 2～3 分鐘後重連"
        say "  要取消：輸入任何字再按 Enter；要馬上重開：直接按 Enter"
        k=""; IFS= read -r -t 15 k || true; k=$(trim "$k")
        if [[ -n $k ]]; then say "已取消重開機，記得之後自己重開（reboot）"; return 0; fi
    fi
    say "重開機（$(date '+%F %T')）"; sync; systemctl reboot
}

do_all() {   # A：只在開頭問一次主機名。建臨時帳號 → 裝防毒 → 主程式 -F --auto（自動修正＋EDR 直接裝＋再檢查出報告）→ 印雜湊值 → 重開機；缺資料就跳過，寫進報告最上面
    local f env notes x res mode=${1:-}
    f=$(sub_find golive_check_linux) || return 1
    notes=$(umask 077; mktemp /tmp/golive_A_XXXXXX) || { err "建不了暫存檔"; return 1; }
    res=$(umask 077; mktemp /tmp/golive_A_res_XXXXXX) || { rm -f "$notes"; err "建不了暫存檔"; return 1; }
    GL_A_TMP=$notes; GL_A_RES=$res
    trap 'rm -f "$GL_A_TMP" "$GL_A_RES"; unset -f note; trap - RETURN INT TERM' RETURN   # 不管怎麼離開都清掉暫存檔
    trap 'rm -f "$GL_A_TMP" "$GL_A_RES"; echo; exit 130' INT TERM
    note() { printf '%s\n' "$1" >> "$GL_A_TMP"; warn "$1"; }
    echo; echo -e "${C_B}== $( [[ $mode == noreboot ]] && echo "B 全部做完（不重開機）" || echo "A 全部做完（最後自動重開機）" )：只會在開頭問一次主機名 ==${C_0}"
    local perr prc=0; perr=$(mktemp /tmp/golive_A_err_XXXXXX) || perr=/dev/null
    env=$(bash "$f" --print-env 2>"$perr" </dev/null); prc=$?; env=$(tail -n 1 <<<"$env")
    x=$( [[ -s $perr ]] && tr -d '\000-\010\013-\037\177' < "$perr" | tail -n 3 | paste -sd' ' - ); [[ $perr != /dev/null ]] && rm -f "$perr"
    [[ -n $x ]] && echo "[$(date '+%F %T')] --print-env rc=$prc：$x" >> "$LOG"
    case $env in
        PROD|UAT) say "環境：$( [[ $env == UAT ]] && echo 測試機 || echo 正式機 )（依 golive_site.conf）" ;;
        *) env=""
           if (( prc == 3 )); then note "正式／測試判斷不出來：${x:-golive_site.conf 的 GOLIVE_ENV 寫錯}：臨時帳號、EDR 沒做；檢查以正式機（最嚴）標準"
           elif (( prc != 0 )); then note "判斷正式／測試時主程式出錯（rc=$prc：${x:-原因見 $LOG}；可能是 golive_site.conf 語法或權限問題）：臨時帳號、EDR 沒做；檢查以正式機（最嚴）標準"
           else note "正式／測試判斷不出來（golive_site.conf 的 GOLIVE_ENV、SITE_MAP 第三欄都沒有）：臨時帳號、EDR 沒做；檢查以正式機（最嚴）標準"; fi ;;
    esac
    local rps gated="" sat_to=""   # 老賈 12-04：root 已被別人改過（可能已交 PAM）或紀錄檔壞掉 → 什麼都不改，只檢查出報告、不重開
    rps=$(bash "$f" --root-pw-state 2>/dev/null </dev/null | tail -n 1)
    if [[ $rps != "set_by_golive mark=1 "* && $rps != "unknown mark=0 "* ]]; then   # 白名單：查不出來（空白、主程式出錯）一律當已回收
        [[ -n $rps ]] || rps="x y 查不出 root 密碼狀態（主程式 --root-pw-state 沒有回應），當作已回收"
        gated=1; warn "root 密碼狀態：${rps#* * }"; warn "→ 這台不做任何自動設定（不改主機名、不建臨時帳號、不裝防毒／EDR），只檢查出報告、不重開機"
    fi
    if [[ -z $gated ]]; then
    a_conf_perm; a_media_check
    echo; echo -e "${C_B}== 0/4 主機名 ==${C_0}"
    a_hostname "$env"
    echo; echo -e "${C_B}== 1/4 臨時安裝帳號 $TA ==${C_0}"
    if [[ -n $env ]]; then
        TA_RES=""; ta_auto "$env"; case $TA_RES in "（資訊）"*) say "$TA_RES";; *) note "$TA_RES";; esac
    fi
    echo; echo -e "${C_B}== 2/4 Satellite 註冊（先有套件來源，防毒的相依套件才裝得起來）==${C_0}"
    if a_need_sat; then   # v1.4.6（007T）：原本註冊在主程式裡、排在裝防毒之後 → 沒套件來源，dnf 裝防毒失敗
        say "這台還沒註冊：先改 DNS（註冊要連得到 Satellite），再跑註冊；主程式等一下會再檢查一次"
        run_sub golive_check_linux --fix-item dns </dev/null || warn "DNS 沒改成（原因見上面）；照樣試註冊，主程式等一下會再檢查 DNS"
        local s0=$SECONDS
        run_sub golive_check_linux --fix-item satellite </dev/null || warn "Satellite 這次沒註冊成功（原因見上面）；主程式等一下會再試一次並寫進報告"
        (( SECONDS - s0 >= 1400 )) && sat_to=1   # 註冊腳本跑滿 25 分鐘逾時 → 主程式不要再等一次
    else say "已有註冊憑證（或不是 RHEL），略過前置註冊；註冊是否有效由主程式檢查"; fi
    echo; echo -e "${C_B}== 3/4 防毒 ==${C_0}"
    if rpm -q ds_agent >/dev/null 2>&1; then say "防毒已安裝：$(rpm -q ds_agent)，不重裝"
    else LAST_ERR=""; av_install auto || note "防毒沒裝：${LAST_ERR:-原因見 $LOG}"; fi
    fi
    echo; echo -e "${C_B}== 4/4 $( [[ -n $gated ]] && echo "只檢查出報告（不自動修正）" || echo "檢查 → 自動修正 → EDR → 再檢查出報告" ) ==${C_0}"
    local rc=0; GL_SAT_TIMEDOUT=$sat_to GL_A_RESULT=$res GL_A_NOTES=$notes GL_A_NOENV=$( [[ -z $env ]] && echo 1 ) run_sub golive_check_linux -F --auto -e "${env:-PROD}" -m "選單 A 自動執行" </dev/null || rc=$?
    a_finish "$res" "$mode" "${rc:-0}"
    return $rc
}

# ---------- 安裝 EDR（同目錄 edr_install.sh，由 golive_check --install-edr 依機房帶參數；權限檢查同主程式）----------
edr_setup() {
    echo; echo -e "${C_B}== 安裝 EDR ==${C_0}"
    ask "這台是 1) 正式機 PROD  2) 測試機 UAT" "" || return 1
    local e; case $A in 1) e=PROD;; 2) e=UAT;; *) err "請輸入 1 或 2"; return 1;; esac
    run_sub golive_check_linux --install-edr -e "$e"   # 安裝檔自己會列群組、問 y/N
}

settings_menu() {
    while true; do
        echo
        echo -e "${C_B}== 設定 ==${C_0}"
        echo "  1) 建立臨時安裝帳號 $TA（測試機 1 個月／正式機 7 天、高權限、首登改密碼；到期自動關閉）"
        echo "  2) 重新開放臨時安裝帳號 $TA（AP 再申請：新密碼、重設到期、要申請單號）"
        echo "  3) 看臨時安裝帳號現況"
        echo "  4) 每個人的指令紀錄（history 帶時間＋每個指令寫 /var/log/cmdlog，含本人／來源 IP）"
        echo "  5) syslog 轉送 ArcSight（依機房去掉範本那行的 #，重啟 rsyslog）"
        echo "  6) 安裝防毒（Agent-PGPCore-*.rpm → ds_agent）"
        echo "  7) 安裝 EDR（同目錄 edr_install.sh）"
        echo "  0) 回主選單"
        local c; IFS= read -r -p "請選擇：" c || { echo; return; }
        case $(trim "$c") in
            1) ta_create; pause 設定;;
            2) ta_reopen; pause 設定;;
            3) if id "$TA" >/dev/null 2>&1 || [[ -e $TA_SUDO ]]; then ta_show; else say "$TA 不存在"; fi; pause 設定;;
            4) echo "會安裝 /etc/profile.d/zz-cmdlog.sh、/etc/rsyslog.d/cmdlog.conf、/etc/logrotate.d/cmdlog（先備份），必要時重啟 rsyslog"
               yes_no "確定安裝？" && run_sub golive_check_linux --install-cmdlog; pause 設定;;
            5) arc_setup; pause 設定;;
            6) av_install; pause 設定;;
            7) edr_setup; pause 設定;;
            0|q|Q) return;;
            *) echo "請輸入 0～7";;
        esac
    done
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
        echo "  6) 設定（臨時安裝帳號 $TA、指令紀錄、syslog 轉送 ArcSight、安裝防毒、安裝 EDR）"
        echo "  A) 全部做完（只在開頭問一次主機名）：建臨時帳號 → 裝防毒 → 檢查＋自動設定 → 裝 EDR → 出報告 → $( (( A_NOREBOOT )) && echo "不重開機（--no-reboot）" || echo "自動重開機" )"
        echo "     ${C_Y}★ 按下去就會改這台的設定（含 root 密碼、SSH、SNMP、Satellite 註冊），請先做 VM snapshot${C_0}；缺資料的項目會跳過，列在報告最上面"
        echo "  B) 同 A，但做完不重開機"
        echo "  0) 離開"
        local c; IFS= read -r -p "請選擇：" c || { echo; break; }
        case $(trim "$c") in
            1) set_ip; pause;;
            2) set_hostname; pause;;
            3) run_sub LINUX_init_vgcreate; pause;;
            4) run_sub golive_check_linux; pause;;
            5) show_status; pause;;
            6) settings_menu;;
            a|A) if (( A_NOREBOOT )); then do_all noreboot; else do_all; fi; pause;;
            b|B) do_all noreboot; pause;;
            0|q|Q) break;;
            *) echo "請輸入 0～6、A 或 B";;
        esac
    done
    echo "結束。紀錄檔：$LOG"
}

A_NOREBOOT=0
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    for _a in "$@"; do case $_a in --no-reboot) A_NOREBOOT=1;; *) echo "未知參數 $_a（只接受 --no-reboot）"; exit 1;; esac; done
    main
fi
