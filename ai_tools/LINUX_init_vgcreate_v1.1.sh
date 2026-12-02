#!/bin/bash
# LINUX_init_vgcreate_v1.1.sh — 互動式建立 VG / LV，並寫進 /etc/fstab（開機自動掛載）
#   v1.0 2026-12-02
#   v1.1 2026-12-02：「看目前狀態」加 df -h 掛載後使用量
# 用法：sudo bash LINUX_init_vgcreate_v1.1.sh      （可由 menu.sh 呼叫）
# 流程：
#   1) 建 VG：列出「空的磁碟」→ 選磁碟 → 問 VG 名稱（預設 apvg）→ 確認 → pvcreate/vgcreate
#   2) 建 LV：問 VG → 問 LV 名稱 → 問大小（例 20G、500M、或 ALL＝剩餘全部）→ 問掛載點
#            → 確認 → lvcreate → mkfs.xfs → 寫 fstab（UUID）→ 掛載 → 驗證開機設定
#   3) 看現況：pvs / vgs / lvs / df
# 每個變更動作都會先列出要執行的指令，輸入 y 才做；紀錄寫到 /var/log/LINUX_init_vgcreate.log

LOG=/var/log/LINUX_init_vgcreate.log
FSTYPE=xfs
C_R='\033[31m'; C_G='\033[32m'; C_Y='\033[33m'; C_C='\033[36m'; C_0='\033[0m'

die()  { echo -e "${C_R}錯誤：$*${C_0}"; return 1; }
ok()   { echo -e "${C_G}$*${C_0}"; }
log()  { echo "$(date '+%F %T') $*" >> "$LOG"; }
run()  { echo -e "  ${C_C}# $*${C_0}"; log "RUN $*"; "$@" >>"$LOG" 2>&1; local rc=$?; [[ $rc -ne 0 ]] && echo -e "  ${C_R}失敗（rc=$rc），細節看 $LOG${C_0}"; return $rc; }
ask()  { local p=$1 d=$2 a; read -rp "$p${d:+ [預設 $d]}: " a; echo "${a:-$d}"; }
confirm() { local a; read -rp "確定執行？輸入 y 執行，其他鍵取消: " a; [[ $a == y || $a == Y ]]; }
valid_name() { [[ $1 =~ ^[A-Za-z][A-Za-z0-9_]{0,30}$ ]]; }

[[ $EUID -eq 0 ]] || { echo "請用 root 執行（sudo bash $0）"; exit 1; }
for c in lsblk pvcreate vgcreate lvcreate blkid findmnt mkfs.$FSTYPE; do
    command -v "$c" >/dev/null || { echo "缺少指令 $c，請先安裝（lvm2 / xfsprogs）"; exit 1; }
done

# 空的磁碟：整顆 disk、沒有分割區、沒有檔案系統、不是 PV、沒被掛載
free_disks() {
    lsblk -dpno NAME,TYPE | awk -v t="${APVG_DISK_TYPES:-disk}" '$2 ~ "^("t")$"{print $1}' | while read -r d; do
        [[ $(lsblk -no NAME "$d" | wc -l) -eq 1 ]] || continue          # 有分割區或 LV
        [[ -z $(blkid -o value -s TYPE "$d" 2>/dev/null) ]] || continue # 有檔案系統或已是 PV
        pvs --noheadings "$d" >/dev/null 2>&1 && continue
        echo "$d"
    done
}

create_vg() {
    echo; echo "=== 建立 VG ==="
    mapfile -t disks < <(free_disks)
    if [[ ${#disks[@]} -eq 0 ]]; then die "找不到空的磁碟（請先在 vCenter 加硬碟；已用過的磁碟不會列出）"; return; fi
    echo "可用的空磁碟："
    local i; for i in "${!disks[@]}"; do printf "  %d) %s  %s\n" $((i+1)) "${disks[$i]}" "$(lsblk -dno SIZE "${disks[$i]}")"; done
    local n; n=$(ask "選磁碟編號" 1)
    [[ $n =~ ^[0-9]+$ && $n -ge 1 && $n -le ${#disks[@]} ]] || { die "編號不對"; return; }
    local disk=${disks[$((n-1))]}
    local vg; vg=$(ask "VG 名稱" apvg)
    valid_name "$vg" || { die "VG 名稱只能英數與底線、英文開頭"; return; }
    if vgs "$vg" >/dev/null 2>&1; then
        echo -e "${C_Y}VG $vg 已存在（$(vgs --noheadings -o vg_size "$vg" | xargs)）。${C_0}"
        local a; a=$(ask "要把 $disk 加進 $vg 擴充容量嗎？(y/N)" N)
        [[ $a == y || $a == Y ]] || return
        echo "將執行：pvcreate $disk ; vgextend $vg $disk"
        confirm || { echo "已取消"; return; }
        run pvcreate "$disk" && run vgextend "$vg" "$disk" && ok "已擴充 $vg"
    else
        echo "將建立 VG：$vg ＝ $disk（整顆 $(lsblk -dno SIZE "$disk" | xargs)）"
        echo "將執行：pvcreate $disk ; vgcreate $vg $disk"
        echo -e "${C_Y}注意：$disk 上的資料會被清掉（目前看起來是空的）${C_0}"
        confirm || { echo "已取消"; return; }
        run pvcreate "$disk" && run vgcreate "$vg" "$disk" && ok "VG $vg 建立完成"
    fi
    vgs "$vg"
}

create_lv() {
    echo; echo "=== 建立 LV ==="
    vgs -o vg_name,vg_size,vg_free 2>/dev/null || { die "沒有任何 VG，請先建 VG"; return; }
    local vg; vg=$(ask "要建在哪個 VG" apvg)
    vgs "$vg" >/dev/null 2>&1 || { die "VG $vg 不存在"; return; }
    local free; free=$(vgs --noheadings --units g -o vg_free "$vg" | xargs)
    echo "  $vg 剩餘：$free"
    local lv; lv=$(ask "LV 名稱（例 aplv）" "")
    valid_name "$lv" || { die "LV 名稱只能英數與底線、英文開頭"; return; }
    lvs "$vg/$lv" >/dev/null 2>&1 && { die "$vg/$lv 已存在"; return; }
    local size; size=$(ask "大小（例 20G、500M；輸入 ALL＝用掉剩餘全部）" "")
    local sizeopt
    if [[ ${size^^} == ALL ]]; then sizeopt=(-l 100%FREE)
    elif [[ ${size^^} =~ ^[0-9]+(\.[0-9]+)?[MGT]$ ]]; then sizeopt=(-L "${size^^}")
    else die "大小格式不對（要像 20G、500M 或 ALL）"; return; fi
    local mp; mp=$(ask "掛載點" "/$lv")
    [[ $mp == /* && $mp != / && $mp != *' '* ]] || { die "掛載點要是絕對路徑、不可是 / 或含空白"; return; }
    case $mp in /boot*|/etc*|/usr*|/var|/proc*|/sys*|/dev*|/run*|/bin*|/sbin*|/lib*) die "不可掛在系統目錄 $mp"; return;; esac
    if findmnt -rno TARGET "$mp" >/dev/null 2>&1 && [[ $(findmnt -rno TARGET "$mp") == "$mp" ]]; then die "$mp 已經掛了別的東西"; return; fi
    awk -v m="$mp" '$1!~/^#/ && $2==m{f=1} END{exit !f}' /etc/fstab && { die "/etc/fstab 已有 $mp 的設定"; return; }
    if [[ -d $mp && -n $(ls -A "$mp" 2>/dev/null) ]]; then
        echo -e "${C_Y}注意：$mp 目錄裡已有檔案，掛上去後這些檔案會被蓋住看不到（不會刪除）${C_0}"
    fi
    local dev=/dev/$vg/$lv
    echo
    echo "將建立：$dev  大小 ${size^^}  檔案系統 $FSTYPE  掛載到 $mp（開機自動掛載）"
    echo "將執行："
    echo "  lvcreate -y ${sizeopt[*]} -n $lv $vg"
    echo "  mkfs.$FSTYPE $dev"
    echo "  mkdir -p $mp"
    echo "  備份 /etc/fstab → /etc/fstab.bak.<時間>，加一行：UUID=... $mp $FSTYPE defaults 0 0"
    echo "  mount $mp"
    confirm || { echo "已取消"; return; }
    run lvcreate -y "${sizeopt[@]}" -n "$lv" "$vg" || return
    run mkfs.$FSTYPE "$dev" || return
    run mkdir -p "$mp" || return
    local uuid; uuid=$(blkid -o value -s UUID "$dev")
    [[ -n $uuid ]] || { die "抓不到 $dev 的 UUID，fstab 未寫入"; return; }
    local bak=/etc/fstab.bak.$(date +%Y%m%d%H%M%S)
    run cp -p /etc/fstab "$bak" || return
    echo "UUID=$uuid $mp $FSTYPE defaults 0 0" >> /etc/fstab
    log "FSTAB + UUID=$uuid $mp $FSTYPE defaults 0 0 (backup $bak)"
    command -v systemctl >/dev/null && systemctl daemon-reload 2>/dev/null
    run mount "$mp" || { die "掛載失敗；fstab 已加那一行，請檢查（備份在 $bak）"; return; }
    if findmnt --verify >/dev/null 2>&1; then ok "開機設定檢查通過（findmnt --verify）"
    else echo -e "${C_Y}findmnt --verify 有警告，請看：findmnt --verify${C_0}"; fi
    ok "完成：$dev 已掛到 $mp，重開機會自動掛上"
    df -hT "$mp"
}

show_status() {
    echo; echo "=== 目前狀態 ==="
    echo "--- 磁碟 ---"; lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINT
    echo "--- PV ---";   pvs 2>/dev/null
    echo "--- VG ---";   vgs 2>/dev/null
    echo "--- LV ---";   lvs 2>/dev/null
    echo "--- fstab（非註解）---"; grep -Ev '^\s*(#|$)' /etc/fstab
    echo "--- 掛載後使用量（df -h）---"; df -hT -x tmpfs -x devtmpfs -x overlay -x squashfs 2>/dev/null || df -h
}

while true; do
    echo
    echo "========== AP 磁碟設定（VG / LV）=========="
    echo "  1) 建立 VG（用新加的空磁碟）"
    echo "  2) 建立 LV（並設定開機自動掛載）"
    echo "  3) 看目前狀態"
    echo "  q) 離開"
    read -rp "請選擇: " c || break
    case $c in
        1) create_vg ;;
        2) create_lv ;;
        3) show_status ;;
        q|Q) break ;;
        *) echo "請輸入 1、2、3 或 q" ;;
    esac
done
