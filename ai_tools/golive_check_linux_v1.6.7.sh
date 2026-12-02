#!/bin/bash
# ============================================================
# 伺服器上線前檢查 v1.6.7（測試版）
#   v1.1 2026-12-02：內部值移到 golive_site.conf、加 chrony maxdistance、防毒認不到改 WARN
#   v1.2 2026-12-02：依 Antigravity 檢核修 SELinux/TLS/FCB/sshd 誤判、/tmp 與 conf 權限、community 遮罩、選單 F3
#   v1.3 2026-12-02：加 HTML 報告
#   v1.4 2026-12-02：項次改成跟公司檢查表一樣（1 基本設定…7 其他）；報告每項「##項次 名稱」＋一行一個指令
#   v1.6.1 2026-12-02：1.6 不檢查自動化帳號（AUTO_ACCOUNTS，預設 ansible）
#   v1.6.2 2026-12-02：conf_lines 加 -h（多檔 grep 會帶檔名前綴，2.6 chrony／maxdistance、sudoers 判斷全被誤判）；chrony 修正改 sed $a（檔尾沒換行也不黏行）；2.8 加找 /tmp/FCB_*.txt、Non 改數第 2 欄、列出沒過的項次與名稱
#   v1.6.3 2026-12-02：-F 沒有可自動設定的項目、或回答不設定時，把第一次檢查的完整結果印出來（原本只印一行摘要，使用者以為沒全部檢查）
#   v1.6.4 2026-12-02：使用者「檢查表沒有就別加，亂加反而出事」→ 1.17 拿掉 UID/GID 比對（只留正式機不可 sudo）、1.19 管理主機金鑰整項拿掉；設定檔不再必填 SYS_UID/SYS_GID/MGMT_HOSTS；1.17 可 sudo 時列出授權來源（群組＋sudoers 檔名:設定行，文字報告另附 sudo -l）
#   v1.6.7 2026-12-03：HTML 加「6 FCB 強化」分頁（FCB 報告全部項目，每項展開「怎麼檢查／怎麼變更／怎麼驗證」，官方內容取自 TWGCB-01-012 參考檔 gcb_ref_rhel9.json，有放才顯示）；FCB 例外：候選寫在腳本、核准寫在 golive_site.conf（主機、OS 版本、簽核單號、核准人、到期日），核准＋另驗通過才不算不合格；FCB 報告要 root 擁有、非連結、7 天內；2.8／第 6 頁／結論共用同一份判定
#   v1.6.6 2026-12-02：HTML 美化（大字裁定「可以上線／需確認／不可上線」、圓環＝自動檢核通過率（不含待人工與 N/A）、各區長條（點色塊依區＋狀態下鑽）、SOP 23 步格子帶符號、色盲與對比、A4 列印）；Windows 專用 12 項預設隱藏不算統計、可切換、勾選表下方列項次；文字報告不變
#   v1.6.5 2026-12-02：HTML 加「SOP STEP 01～23」分頁（逐步對照新機 SOP，正式機／測試機要求分開、附本機證據）；新增 SOP 檢查：/etc/hosts 有本機 IP＋主機名、系統帳號有密碼＋不過期、login.defs 90/1/8、authselect、HISTSIZE、STEP 08/23 套件、repo 只列；1.21 postfix 已停（SOP STEP 14）算合格
#   v1.6 2026-12-02：加環境（-e PROD|UAT，沒給就問；golive_site.conf 可設 GOLIVE_ENV）：測試機 4 WhatsUp、5.4 ArcSight 判 N/A；1.17 正式機 系統帳號 不可有 sudo、測試機可以
#   v1.5 2026-12-02：加 --fix（-F）＝檢查→備份→自動套用可自動的修正→再檢查出最終報告；2.6 chrony、2.7 排程改可自動
#   v1.4.2 2026-12-02：2.8 沒報告建議照排程同一行手動跑一次；1.19 不算 Satellite foreman-proxy 金鑰、註解去重；3.3 沒裝 openssl 時，有服務監聽 TLS port 就 WARN（沒測到≠不適用），沒服務才 N/A
#   v1.4.1 2026-12-02：1.16 改看 subscription-manager status（註冊是一次性、不查排程）；2.7 查 fcbrhel.sh＋root crontab 排程＋/root/cronjob/logs
#   依據 1：公司「伺服器上線前檢查表」Linux 欄
#   依據 2：主機組「[SOP]新機安裝步驟」（2026-04-21 版 STEP 01~23）
#   強化項目（密碼/鎖定）以 FCB 強化檢核報告為準（2.1 只收集，判定看 2.8）
# 適用：RHEL/Rocky/Alma 8/9（SOP 主流程）、Debian 10~12 / Ubuntu 20.04+
# 性質：**只讀**。不改任何設定；Fix 檔只產生、不執行。
#
# 產出（OUT_DIR）：
#   1. GoLive_Report_<host>_<date>.txt — 逐項指令＋輸出（給主管/稽核）
#   2. GoLive_Review_<host>_<date>.txt — 勾選表＋不符合清單（自己看）
#   3. GoLive_Fix_<host>_<date>.sh     — 建議修正（只含 FAIL，全部註解）
#   4. GoLive_Report_<host>_<date>.html — 同上內容的網頁版（版面比照 SOP 附錄 C 勾選表，可排序、點開看指令輸出）
#   5. GoLive_<host>_<date>.tar.gz
#
# 用法：sudo bash golive_check_linux_v1.6.7.sh        進選單（1-7 勾選、↑↓ 移動、Enter 執行、R 全部、F3/q 離開）
#       sudo bash golive_check_linux_v1.6.7.sh -a     全部執行
#       sudo bash golive_check_linux_v1.6.7.sh -c 13  只跑 1、3 區
# ============================================================

# 不用 set -o pipefail：本腳本大量 `cmd | grep -q`，pipefail 會因 SIGPIPE 間歇誤判（v1.2 拿掉）
umask 077
if [[ $EUID -ne 0 ]]; then echo "請用 root 執行"; exit 1; fi

# ============================================================
# 【可調參數】— 每台填自己的期望值；空白＝只收集不比對
# ============================================================
EXPECT_HOSTNAME=""                    # 1.1  主機名，例 SVR01
EXPECT_IP=""                          # 1.2  IP，例 192.0.2.10
EXPECT_DNS=""                         # 1.3  強制指定 DNS；空白＝依 golive_site.conf 的 SITE_MAP 由本機 IP 判斷地點

# ============================================================
# 【公司內部值】由同目錄 golive_site.conf 讀入（不進 git；範本 golive_site.conf.example）
# ============================================================
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
SITE_CONF="$SCRIPT_DIR/golive_site.conf"   # 固定同目錄，不接受環境變數覆寫（裁判 2026-12-02）
if [[ ! -f $SITE_CONF ]]; then
    echo "找不到設定檔：$SITE_CONF"
    echo "建立方式：cp $SCRIPT_DIR/golive_site.conf.example $SCRIPT_DIR/golive_site.conf"
    echo "          再用 vi 把每個 <填入> 換成公司內部值（網段表轉檔方式寫在檔尾）。"
    exit 2
fi
# root 會 source 這個檔 → 檔案與所在資料夾必須 root 擁有、群組/其他人不可寫，否則拒跑
for f in "$SITE_CONF" "$(dirname "$SITE_CONF")"; do
    if [[ $(stat -c %u "$f") != 0 ]] || (( 0$(stat -c %a "$f") & 022 )); then
        echo "設定檔或其資料夾權限不安全：$f（$(stat -c '%U %a' "$f")）"
        echo "請執行：chown root:root \"$f\" && chmod go-w \"$f\"（設定檔建議 chmod 600）"
        exit 2
    fi
done
# shellcheck source=/dev/null
. "$SITE_CONF"
MISS_CONF=""
for v in NTP_SERVER DNS_SEARCH SNMP_COMMUNITY SYS_ACCOUNT SUID_SHELL SMTP_SERVER; do
    [[ -z ${!v} || ${!v} == *"<填入>"* ]] && MISS_CONF+="$v "
done
CHRONY_MAXDIST=${CHRONY_MAXDIST:-30.0}
AV_PROC_REGEX=${AV_PROC_REGEX:-ds_agent}

[[ $SYS_ACCOUNT =~ ^[a-z_][a-z0-9_-]*$ ]] || MISS_CONF+="SYS_ACCOUNT(只能小寫英數_-) "
[[ $SUID_SHELL =~ ^/[A-Za-z0-9._/-]+$ ]] || MISS_CONF+="SUID_SHELL(要絕對路徑) "
[[ $AV_PROC_REGEX =~ ^[A-Za-z0-9_|.-]+$ ]] || MISS_CONF+="AV_PROC_REGEX(只能英數與|) "
[[ $CHRONY_MAXDIST =~ ^[0-9]+(\.[0-9]+)?$ ]] || MISS_CONF+="CHRONY_MAXDIST(要數字) "
_ip='([0-9]{1,3}\.){3}[0-9]{1,3}'
[[ ${#SITE_DNS_SETS[@]} -eq 0 ]] && MISS_CONF+="SITE_DNS_SETS "
for e in "${SITE_DNS_SETS[@]}"; do
    [[ $e =~ ^[^|\<]+\|$_ip(\ $_ip)*\|$_ip\|$_ip$ ]] || { MISS_CONF+="SITE_DNS_SETS[$e] "; break; }
done
[[ ${#SITE_MAP[@]} -eq 0 ]] && MISS_CONF+="SITE_MAP "
for e in "${SITE_MAP[@]}"; do
    [[ $e =~ ^$_ip/([0-9]|[12][0-9]|3[0-2])\|[^|\<]+$ ]] || { MISS_CONF+="SITE_MAP[$e] "; break; }
done
if [[ -n $MISS_CONF ]]; then echo "設定檔 $SITE_CONF 還沒填完或格式不對：$MISS_CONF"; exit 2; fi
SNMP_MASK="${SNMP_COMMUNITY:0:2}****"   # 報告裡只顯示前 2 碼
NTP_DEFAULT=$NTP_SERVER
TIMEZONE="Asia/Taipei"                # 2.2  SOP STEP 10
AP_ACCOUNTS=""                        # 5.4  AP 帳號；空白＝UID>=1000 且非系統帳號
FCB_REPORT_GLOB="/tmp/FCB_*.txt /opt/fcb/FCB_*.txt /opt/fcb/*/FCB_*.txt /root/FCB_*.txt"  # 2026-12-02 測試機實查：fcbrhel.sh 把報告寫到 /tmp/FCB_<主機>_<IP>.txt
FCB_MAX_AGE_DAYS=7                    # 2.8 FCB 報告最舊幾天內（排程每週一、四跑；v1.6.7 由 35 改 7，超過＝不合格）
FCB_MIN_ITEMS=50                      # 2.8 報告少於這麼多項＝殘缺（RHEL 9 基準約 300 項）
# ---- FCB 例外（v1.6.7）----
# 候選：寫在腳本裡（版本控管、可審），四個陣列同一個索引是一筆；OS＝「OS 家族 大版本」，另驗只能用下面白名單函式
FCB_CAND_OS=(  'rhel 10' )
FCB_CAND_ID=(  'TWGCB-01-012-0144' )
FCB_CAND_WHY=( 'RHEL 10 的 audit 套件沒有 /sbin/autrace（FCB 腳本找不到就判不過）；官方檢查指令本身帶 2>/dev/null，缺檔不算違規【待測試機驗證】' )
FCB_CAND_FN=(  'exc_audit_tools_root' )
# 核准：放 golive_site.conf（公司內部、不進 git），一行一筆
#   FCB_EXC_APPROVED=( 'FCB 項次|主機名(可用 * ?)|OS(比對「ID 版本」，可用 * ?，例 rhel 10.*)|簽核單號|核准人|到期日 YYYY-MM-DD' )
declare -p FCB_EXC_APPROVED &>/dev/null || FCB_EXC_APPROVED=()
FCB_APPR_TXT=""; FCB_APPR_BAD=""; FCB_TODAY=$(date +%F)
fcb_approved() {   # $1=項次；先比主機與 OS，再驗格式與到期；命中 → 0，說明放 FCB_APPR_TXT
    local e id hg ov no who exp; FCB_APPR_TXT=""
    for e in "${FCB_EXC_APPROVED[@]}"; do
        IFS='|' read -r id hg ov no who exp <<<"$e"
        [[ $id == "$1" ]] || continue
        # shellcheck disable=SC2053
        [[ -n $hg && ${HOST,,} == ${hg,,} ]] || continue
        # shellcheck disable=SC2053
        [[ -n $ov && "${OS_TYPE,,} $OS_FULLVER" == ${ov,,} ]] || continue
        if [[ -z $no || -z $who || ! $exp =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ || $(date -d "$exp" +%F 2>/dev/null) != "$exp" ]]; then FCB_APPR_BAD+="$id(格式不全或日期不對) "; continue; fi
        [[ $GOLIVE_ENV != UAT && $hg == "*" ]] && { FCB_APPR_BAD+="$id(正式機不可用 * 當主機範圍) "; continue; }
        [[ $exp < $FCB_TODAY ]] && { FCB_APPR_BAD+="$id(已過期 $exp) "; continue; }
        FCB_APPR_TXT="簽核 $no／$who／到期 $exp"; return 0
    done
    return 1
}
fcb_candidate() {  # $1=項次；本機 OS 家族＋大版本有對應候選 → 回傳索引（印出），否則 1
    local i; for i in "${!FCB_CAND_ID[@]}"; do
        [[ ${FCB_CAND_ID[$i]} == "$1" && ${FCB_CAND_OS[$i]} == "$OS_FAMILY $OS_VER" ]] && { echo "$i"; return 0; }
    done; return 1
}
exc_audit_tools_root() {   # audit 核心工具都要在、都 root:root（只豁免 autrace 不存在）
    local f bad=""
    for f in /sbin/auditctl /sbin/auditd /sbin/ausearch /sbin/aureport /sbin/augenrules; do [[ -x $f ]] || bad+="缺 $f "; done
    for f in /sbin/auditctl /sbin/aureport /sbin/ausearch /sbin/autrace /sbin/auditd /sbin/audisp-remote /sbin/audisp-syslog /sbin/augenrules /sbin/rsyslogd; do
        [[ -e $f ]] || continue; [[ $(stat -Lc '%U:%G' "$f") == root:root ]] || bad+="$f=$(stat -Lc '%U:%G' "$f") "
    done
    [[ -z $bad ]] && { echo "audit 核心工具都在且為 root:root"; return 0; }; echo "$bad"; return 1
}
fcb_verify() { case $1 in exc_audit_tools_root) exc_audit_tools_root ;; *) echo "未知的另驗函式 $1"; return 1 ;; esac; }
fcb_trusted() {    # $1=檔案：一般檔、非連結、root 擁有、群組與其他人不可寫
    [[ -f $1 && ! -L $1 && $(stat -c %U "$1") == root ]] || return 1
    local m; m=$(stat -c %A "$1"); [[ ${m:5:1} != w && ${m:8:1} != w ]]
}
# 公司自訂 FCB 項（官方 TWGCB 文件沒有）：三個陣列同索引
FCB_KB_ID=(  'FCB-01-002-0017' )
FCB_KB_HOW=( '停用 Ctrl-Alt-Del 重開機（RHEL 10 預設沒有 /etc/systemd/system.conf，FCB 腳本讀不到就判不過）：
[ -f /etc/systemd/system.conf ] || printf "[Manager]\n" > /etc/systemd/system.conf
grep -q "^CtrlAltDelBurstAction=none" /etc/systemd/system.conf || echo "CtrlAltDelBurstAction=none" >> /etc/systemd/system.conf
systemctl mask ctrl-alt-del.target
systemctl daemon-reexec' )
FCB_KB_VER=( 'grep -E "^\[Manager\]|^CtrlAltDelBurstAction" /etc/systemd/system.conf 要有 [Manager] 與 CtrlAltDelBurstAction=none；systemctl is-enabled ctrl-alt-del.target 要是 masked' )
GCB_REF="$SCRIPT_DIR/gcb_ref_rhel9.json"   # TWGCB-01-012 官方說明文件轉檔（公司內部才有；沒有時第 6 頁只顯示項次）
# 重跑 FCB：先確認 /opt/fcb 與 fcbrhel.sh 是 root 的、別人不可寫，才以 root 執行
FCB_RERUN='[ -f /opt/fcb/fcbrhel.sh ] && [ ! -L /opt/fcb/fcbrhel.sh ] && [ "$(stat -c %U /opt/fcb/fcbrhel.sh)" = root ] && [ "$(stat -c %U /opt/fcb)" = root ] && ! stat -c %A /opt/fcb /opt/fcb/fcbrhel.sh | cut -c6,9 | grep -q w && mkdir -p /root/cronjob/logs && /usr/bin/flock -w 0 /root/cronjob/logs/fcbrhel.lock sh /opt/fcb/fcbrhel.sh > /root/cronjob/logs/fcbrhel.log 2>&1'
F_ID=(); F_ST=(); F_CAT=(); F_NAME=(); F_DESC=(); F_NOTE=(); F_EV=(); FCB_SRC=""; FCB_SUSPECT=""
hv() { local s=$2 a='&amp;' l='&lt;' g='&gt;' q='&quot;'; s=${s//&/"$a"}; s=${s//</"$l"}; s=${s//>/"$g"}; s=${s//\"/"$q"}; printf -v "$1" '%s' "$s"; }   # 不 fork 的 HTML 跳脫
TLS_PORTS="443 8443"                  # 11.4 要測 TLS 舊版的本機 port

# 套件清單（SOP STEP 08/23 + Word Telnet/FTP Client）
PKGS_RHEL="net-tools chrony ftp telnet unzip net-snmp net-snmp-utils sysstat bind-utils yum-utils sos"
PKGS_DEB="net-tools chrony ftp telnet unzip snmpd snmp sysstat dnsutils auditd"

# ============================================================
# 顏色（固定）
# ============================================================
C_G="\033[32m"; C_R="\033[31m"; C_Y="\033[33m"; C_C="\033[36m"
C_B="\033[1m";  C_D="\033[2m";  C_0="\033[0m"
BG_G="\033[42;97m"; BG_R="\033[41;97m"; BG_W="\033[43;30m"
BG_C="\033[46;97m"; BG_D="\033[100;97m"; BG_Y="\033[43;30m"

# ============================================================
# 前置
# ============================================================
HOST=$(hostname -s); DATE=$(date +%Y%m%d)
HAS_SYSTEMD=1; command -v systemctl >/dev/null && [[ -d /run/systemd/system ]] || HAS_SYSTEMD=0

# ============================================================
# OS 偵測（兩種 OS 分流的唯一依據）
# ============================================================
if [[ -f /etc/os-release ]]; then
    . /etc/os-release
    OS_TYPE="${ID,,}"; OS_NAME="${PRETTY_NAME}"; OS_VER="${VERSION_ID%%.*}"; OS_FULLVER="${VERSION_ID:-0}"
else
    OS_TYPE="unknown"; OS_NAME="Linux (unknown)"; OS_VER=0; OS_FULLVER=0
fi
case "$OS_TYPE" in
    debian|ubuntu|linuxmint) OS_FAMILY="deb" ;;
    rhel|centos|rocky|almalinux|ol|fedora) OS_FAMILY="rhel" ;;
    *) case " ${ID_LIKE,,} " in *debian*) OS_FAMILY="deb" ;; *) OS_FAMILY="rhel" ;; esac ;;
esac
if [[ $OS_FAMILY == deb ]]; then
    BASHRC="/etc/bash.bashrc"; PKGS="$PKGS_DEB"; SNMP_SVC="snmpd"; CHRONY_SVC="chrony"
    CHRONY_CONF="/etc/chrony/chrony.conf"; PKG_INSTALL="apt-get install -y"
else
    BASHRC="/etc/bashrc"; PKGS="$PKGS_RHEL"; SNMP_SVC="snmpd"; CHRONY_SVC="chronyd"
    CHRONY_CONF="/etc/chrony.conf"; PKG_INSTALL="dnf install -y"
fi
SNMP_CONF="/etc/snmp/snmpd.conf"

# ============================================================
# 核心函數（固定）
# ============================================================
declare -a R_ID R_DESC R_ST R_VAL R_EXP R_FIX
CNT_PASS=0; CNT_FAIL=0; CNT_WARN=0; CNT_INFO=0; CNT_NA=0

add_result() {
    R_ID+=("$1"); R_DESC+=("$2"); R_ST+=("$3"); R_VAL+=("$4"); R_EXP+=("$5"); R_FIX+=("$6")
    case "$3" in
        PASS) ((CNT_PASS++)) ;; FAIL) ((CNT_FAIL++)) ;; WARN) ((CNT_WARN++)) ;;
        INFO) ((CNT_INFO++)) ;; *) ((CNT_NA++)) ;;
    esac
}
show_done() {
    local tag
    case "$3" in
        PASS) tag="${BG_G} PASS ${C_0}" ;; FAIL) tag="${BG_R} FAIL ${C_0}" ;;
        WARN) tag="${BG_W} WARN ${C_0}" ;; INFO) tag="${BG_C} INFO ${C_0}" ;;
        *)    tag="${BG_D} N/A  ${C_0}" ;;
    esac
    printf "\033[K  [%-5s] %-26s %b  ${C_Y}%s${C_0}\n" "$1" "$2" "$tag" "$4"
}
show_progress() { printf "  ${C_D}[%-5s] %s ...${C_0}\r" "$1" "$2"; }
cat_header()  { echo; echo -e "${BG_Y} $1 ${C_0}"; printf "\n==================== %s ====================\n" "$1" >> "$RPT"; }
rpt_item()    { printf "\n##%s %s\n" "$1" "$2" >> "$RPT"; show_progress "$1" "$2"; }
rpt_cmd()     {   # 每個參數＝一個指令：先印指令一行、再印輸出；SNMP community 一律遮罩
    local c out show
    for c in "$@"; do
        out=$( ( eval "$c" ) 2>&1 )
        show=${c//conf_lines /"grep -hEv '^\s*(#|\$)' "}   # 報告上顯示真的指令，人可以直接複製去跑
        { echo "${show//"$SNMP_COMMUNITY"/$SNMP_MASK}"; [[ -n $out ]] && echo "${out//"$SNMP_COMMUNITY"/$SNMP_MASK}"; } >> "$RPT"
    done
}
done_item()   { add_result "$@"; show_done "$1" "$2" "$3" "$4"; }
svc_active()  { systemctl is-active --quiet "$1" 2>/dev/null; }
svc_enabled() { systemctl is-enabled --quiet "$1" 2>/dev/null; }
pkg_ok() {
    if [[ $OS_FAMILY == deb ]]; then dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep -q 'install ok installed'
    else rpm -q "$1" >/dev/null 2>&1; fi
}
listening()   { ss -Htln 2>/dev/null | awk '{print $4}' | grep -Eq "[:.]$1\$"; }
conf_lines()  { grep -hEv '^\s*(#|$)' "$@" 2>/dev/null; }   # -h：多檔時不帶檔名前綴（否則 $1 會變成「檔名:pool」）
root_cron_has() { crontab -l -u root 2>/dev/null | grep -Ev '^\s*(#|$)' | grep -qF -- "$1"; }   # root 的 crontab -l 有沒有引用某路徑

# 依本機 IP 找地點（最長前綴相符）→ SITE_NAME / SITE_DNS / SITE_NTP
ip2int() { local a b c d; IFS=. read -r a b c d <<<"$1"; echo $(( (10#$a<<24)+(10#$b<<16)+(10#$c<<8)+10#$d )); }
site_field() {   # 機房 欄位(2=DNS 3=NTP 4=ArcSight)
    local ent; for ent in "${SITE_DNS_SETS[@]}"; do [[ ${ent%%|*} == "$1" ]] && cut -d'|' -f"$2" <<<"$ent"; done
}
resolve_site() {   # 本機 IP 對網段表（CIDR 最長相符）→ SITE_NAME/SITE_DNS/SITE_NTP/SITE_ARC
    # 多網卡：預設路由那張的 IP 排第一，第一個查得到網段的 IP 就定案（不跨網卡比最長）
    local ip ent cidr net bits mask ipi best=-1 defip
    SITE_NAME=""; SITE_CIDR=""
    defip=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<NF;i++) if($i=="src"){print $(i+1);exit}}')
    for ip in $defip $(ip -4 -o addr 2>/dev/null | awk '$2!="lo"{split($4,a,"/");print a[1]}'); do
        [[ -n $SITE_NAME ]] && break
        ipi=$(ip2int "$ip")
        for ent in "${SITE_MAP[@]}"; do
            cidr=${ent%%|*}; net=${cidr%/*}; bits=${cidr#*/}
            mask=$(( bits == 0 ? 0 : (0xFFFFFFFF << (32 - bits)) & 0xFFFFFFFF ))
            if (( (ipi & mask) == ($(ip2int "$net") & mask) && bits > best )); then
                best=$bits; SITE_NAME=${ent#*|}; SITE_CIDR=$cidr
            fi
        done
    done
    SITE_DNS=$(site_field "$SITE_NAME" 2); SITE_NTP=$(site_field "$SITE_NAME" 3); SITE_ARC=$(site_field "$SITE_NAME" 4)
    NTP_SERVER=${SITE_NTP:-$NTP_DEFAULT}
}
dns_site_of() {   # 目前 DNS 清單 → 完整包含哪一地的 DNS
    local ent d ok out=""
    for ent in "${SITE_DNS_SETS[@]}"; do
        ok=1; for d in $(cut -d'|' -f2 <<<"$ent"); do [[ " $1 " == *" $d "* ]] || ok=0; done
        [[ $ok == 1 ]] && out+="${ent%%|*} "
    done
    echo "${out% }"
}

# ============================================================
# 項次＝公司「伺服器上線前檢查表」由上往下（v1.4 起）
#   1 基本設定  2 基本設定(Policy)  3 弱點修補  4 WhatsUP  5 ARCSight  6 防網頁/檔案竄改  7 其他
#   檢查表 Linux 欄 N/A 的列照樣佔號碼（標 N/A），號碼跟紙本一一對得上。
#   檢查表沒有、但 SOP 要求的項目，接在該區最後面，說明加「（補充）」。
# ============================================================
na_item()     { rpt_item "$1" "$2"; echo "（檢查表 Linux 欄 N/A：$3）" >> "$RPT"; done_item "$1" "$2" NA "$3" "N/A" ""; }
env_na()      { rpt_item "$1" "$2"; echo "（測試環境不需要）" >> "$RPT"; done_item "$1" "$2" NA "測試環境不需要" "N/A" ""; }
manual_item() { rpt_item "$1" "$2"; echo "（人工確認：$3）" >> "$RPT"; done_item "$1" "$2" INFO "$3" "人工確認" ""; }

# ============================================================
# 1 基本設定
# ============================================================
chk_1() {
cat_header "1 基本設定"

rpt_item "1.1" "作業系統版本"
if [[ -f /etc/redhat-release ]]; then rpt_cmd "cat /etc/redhat-release"
else rpt_cmd "cat /etc/debian_version" "grep PRETTY_NAME /etc/os-release"; fi
rpt_cmd "uname -r"
done_item "1.1" "作業系統版本" INFO "$( [[ -f /etc/redhat-release ]] && cat /etc/redhat-release || echo "$OS_NAME" )" "-" ""

rpt_item "1.2" "電腦名稱"; rpt_cmd "hostname"
HN=$(hostname)
if [[ -z $EXPECT_HOSTNAME ]]; then done_item "1.2" "電腦名稱" INFO "$HN" "-" ""
elif [[ ${HN,,} == "${EXPECT_HOSTNAME,,}" ]]; then done_item "1.2" "電腦名稱" PASS "$HN" "$EXPECT_HOSTNAME" ""
else done_item "1.2" "電腦名稱" FAIL "$HN" "$EXPECT_HOSTNAME" "hostnamectl set-hostname $EXPECT_HOSTNAME --static"; fi

rpt_item "1.3" "IP／DNS"
rpt_cmd "ip -4 -br addr" "cat /etc/resolv.conf" "ls /etc/NetworkManager/conf.d/"
IPS=$(ip -4 -o addr 2>/dev/null | awk '$2!="lo"{split($4,a,"/");print a[1]}' | xargs)
if [[ -z $EXPECT_IP ]]; then done_item "1.3" "IP" INFO "$IPS" "-" ""
elif [[ " $IPS " == *" $EXPECT_IP "* ]]; then done_item "1.3" "IP" PASS "$IPS" "$EXPECT_IP" ""
else done_item "1.3" "IP" FAIL "$IPS" "$EXPECT_IP" "# IP 不符，人工確認網卡設定"; fi
DNS_NOW=$(awk '/^nameserver/{print $2}' /etc/resolv.conf 2>/dev/null | xargs); MISS=""
DNS_AT=$(dns_site_of "$DNS_NOW")
WANT_DNS=${EXPECT_DNS:-$SITE_DNS}
echo "（地點判斷：IP=$IPS → ${SITE_CIDR:-網段表查無} ${SITE_NAME:-}；目前 DNS 屬：${DNS_AT:-不屬任何一地}）" >> "$RPT"
for d in $WANT_DNS; do [[ " $DNS_NOW " == *" $d "* ]] || MISS+="$d "; done
if [[ -n $WANT_DNS && -z $MISS ]]; then
    done_item "1.3" "DNS（${SITE_NAME:-指定}）" PASS "$DNS_NOW" "$WANT_DNS" ""
elif [[ -n $WANT_DNS ]]; then
    done_item "1.3" "DNS（${SITE_NAME:-指定}）" FAIL "${DNS_NOW:-無}（屬 ${DNS_AT:-無}）" "$WANT_DNS" "# 缺 $MISS；RHEL 依 SOP STEP 09 設 90-dns-none.conf 後寫 resolv.conf"
elif [[ -n $DNS_AT ]]; then
    done_item "1.3" "DNS（地點未知）" WARN "屬 $DNS_AT：$DNS_NOW" "IP 網段不在對照表，請人工確認地點" ""
else
    done_item "1.3" "DNS（地點未知）" FAIL "${DNS_NOW:-無}" "$(for e in "${SITE_DNS_SETS[@]}"; do printf '%s/' "${e%%|*}"; done | sed 's#/$##')其中一組" "# 依所在地點設 DNS"
fi
SRCH=$(awk '/^(search|domain)/{$1="";print}' /etc/resolv.conf 2>/dev/null | xargs)
if [[ " $SRCH " == *" $DNS_SEARCH "* ]]; then done_item "1.3" "DNS search" PASS "$SRCH" "$DNS_SEARCH" ""
else done_item "1.3" "DNS search" FAIL "${SRCH:-未設}" "$DNS_SEARCH" "# resolv.conf 加 search $DNS_SEARCH"; fi

na_item "1.4" "HDD Raid 工具安裝" "Windows 項目"

rpt_item "1.5" "root 密碼設定"; rpt_cmd "passwd -S root"
RST=$(passwd -S root 2>/dev/null | awk '{print $2}')
case "$RST" in
    P|PS) done_item "1.5" "root 密碼設定" PASS "已設($RST)" "已設密碼" "" ;;
    L|LK) done_item "1.5" "root 密碼設定" WARN "root 已鎖定($RST)" "已設密碼" "" ;;
    *)    done_item "1.5" "root 密碼設定" FAIL "${RST:-未知}" "已設密碼" "passwd root  # 人工輸入" ;;
esac

rpt_item "1.6" "AP 帳號禁用 root 權限"
rpt_cmd "awk -F: '\$3==0' /etc/passwd" "getent group sudo wheel admin" "conf_lines /etc/sudoers /etc/sudoers.d/* | grep -v ^Defaults"
UID0=$(awk -F: '$3==0 && $1!="root"{print $1}' /etc/passwd | xargs)
AUTO_ACCOUNTS=${AUTO_ACCOUNTS:-ansible}   # 自動化帳號（不是 AP 帳號，可有 sudo；golive_site.conf 可改）
[[ -z $AP_ACCOUNTS ]] && AP_ACCOUNTS=$(awk -F: -v s="$SYS_ACCOUNT" -v x=" $AUTO_ACCOUNTS " '$3>=1000 && $3<60000 && $1!=s && index(x," "$1" ")==0{print $1}' /etc/passwd | xargs)
echo "（檢查的 AP 帳號：${AP_ACCOUNTS:-無}；不檢查：系統帳號 $SYS_ACCOUNT、自動化帳號 $AUTO_ACCOUNTS）" >> "$RPT"
PRIV=""
for u in $AP_ACCOUNTS; do
    id -nG "$u" 2>/dev/null | grep -Eqw 'sudo|wheel|admin|root' && PRIV+="$u(群組) "
    if command -v sudo >/dev/null; then   # 以 sudo 實際解析（含 %群組、別名），只認能變成 root/ALL 的
        sudo -n -l -U "$u" 2>/dev/null | grep -Eq '^\s+\((ALL|root)[^)]*\)' && PRIV+="$u(sudoers) "
    else
        conf_lines /etc/sudoers /etc/sudoers.d/* | grep -Eq "^\s*$u\s+\S+\s*=\s*\((ALL|root)" && PRIV+="$u(sudoers) "
    fi
done
if [[ -n $UID0 ]]; then done_item "1.6" "AP 帳號禁用 root 權限" FAIL "UID0: $UID0" "只有 root 為 UID0" "# 人工處理 $UID0"
elif [[ -n $PRIV ]]; then done_item "1.6" "AP 帳號禁用 root 權限" FAIL "$PRIV" "AP 無 sudo" "# gpasswd -d <帳號> wheel|sudo；檢查 sudoers.d"
else done_item "1.6" "AP 帳號禁用 root 權限" PASS "檢查: ${AP_ACCOUNTS:-無 AP 帳號}" "AP 無 sudo" ""; fi

na_item "1.7" "開啟遠端桌面" "Windows 項目"

rpt_item "1.8" "關閉防火牆（含 SELinux）"
if [[ $OS_FAMILY == rhel ]]; then
    rpt_cmd "systemctl is-active firewalld" "systemctl is-enabled firewalld" "systemctl is-active nftables iptables" "nft list ruleset | head -20"
    FW=""
    { svc_active firewalld || svc_enabled firewalld; } && FW+="firewalld "
    svc_active nftables && FW+="nftables "; svc_active iptables && FW+="iptables "
    nft list ruleset 2>/dev/null | grep -Eq '\b(drop|reject)\b' && FW+="nft有drop規則 "
    if [[ -n $FW ]]; then
        done_item "1.8" "關閉防火牆" FAIL "$FW" "停用" "systemctl disable --now firewalld nftables iptables"
    else done_item "1.8" "關閉防火牆" PASS "firewalld/nftables 停用" "停用" ""; fi
    rpt_cmd "getenforce" "grep ^SELINUX= /etc/selinux/config"
    SE_NOW=$(getenforce 2>/dev/null); SE_CFG=$(awk -F= '/^SELINUX=/{print $2}' /etc/selinux/config 2>/dev/null)
    if [[ $SE_CFG == disabled && $SE_NOW == Disabled ]]; then done_item "1.8" "SELinux 關閉" PASS "設定=$SE_CFG 目前=$SE_NOW" "disabled" ""
    elif [[ $SE_CFG == disabled ]]; then
        done_item "1.8" "SELinux 關閉" WARN "設定=disabled 但目前=$SE_NOW（尚未重開機？）" "目前=Disabled" ""
    else done_item "1.8" "SELinux 關閉" FAIL "設定=${SE_CFG:-無} 目前=$SE_NOW" "disabled" "sed -i 's/^SELINUX=.*/SELINUX=disabled/' /etc/selinux/config  # 需重開機$( (( OS_VER >= 9 )) && echo '；RHEL 9 另依官方文件用 grubby --update-kernel ALL --args selinux=0' )"; fi
else
    rpt_cmd "ufw status" "systemctl is-active nftables" "nft list ruleset | head -20"
    FW=""
    command -v ufw >/dev/null && ufw status 2>/dev/null | grep -q 'Status: active' && FW+="ufw "
    svc_active nftables && FW+="nftables "
    nft list ruleset 2>/dev/null | grep -Eq '\b(drop|reject)\b' && FW+="nft有drop規則 "
    if [[ -z $FW ]]; then done_item "1.8" "關閉防火牆" PASS "未啟用" "停用" ""
    else done_item "1.8" "關閉防火牆" FAIL "$FW" "停用" "ufw disable; systemctl disable --now nftables"; fi
    done_item "1.8" "SELinux 關閉" NA "Debian 系無 SELinux（AppArmor 不在 SOP 範圍）" "N/A" ""
fi

na_item "1.9" "加入網域" "Windows 項目"

rpt_item "1.10" "SNMP（新增 community）"; rpt_cmd "systemctl is-active $SNMP_SVC" "conf_lines $SNMP_CONF | grep -Ei 'community|com2sec'"
if [[ ! -f $SNMP_CONF ]]; then
    done_item "1.10" "SNMP community" FAIL "未安裝" "snmpd 執行中+$SNMP_MASK" "$PKG_INSTALL $( [[ $OS_FAMILY == deb ]] && echo snmpd || echo net-snmp )"
elif ! svc_active "$SNMP_SVC"; then
    done_item "1.10" "SNMP community" FAIL "未執行" "執行中" "systemctl enable --now $SNMP_SVC"
elif conf_lines "$SNMP_CONF" | awk -v c="$SNMP_COMMUNITY" '$1=="rocommunity" && $2==c{f=1} END{exit !f}'; then
    done_item "1.10" "SNMP community" PASS "執行中, rocommunity $SNMP_MASK" "$SNMP_MASK" ""
else
    done_item "1.10" "SNMP community" FAIL "缺 rocommunity $SNMP_MASK" "$SNMP_MASK" "# 照 SOP STEP 11 在 $SNMP_CONF 加 rocommunity <community>（值見 golive_site.conf）後重啟 $SNMP_SVC"
fi

rpt_item "1.11" "Telnet／FTP Client 安裝"; rpt_cmd "command -v telnet ftp"
MISS=""; for p in telnet ftp; do pkg_ok "$p" || command -v "$p" >/dev/null || MISS+="$p "; done
if [[ -z $MISS ]]; then done_item "1.11" "Telnet／FTP Client" PASS "telnet、ftp 已裝" "已裝" ""
else done_item "1.11" "Telnet／FTP Client" FAIL "缺 $MISS" "已裝" "$PKG_INSTALL $MISS"; fi

# 公司 Linux 版 ApexOne 實際程序名未查證（2026-12-02）：先認 AV_PROC_REGEX，認不到只給 WARN，不判 FAIL
rpt_item "1.12" "Trend 防毒安裝"; rpt_cmd "systemctl is-active ds_agent" "ls -d /opt/ds_agent /opt/TrendMicro" "ps -eo comm,args | grep -Ei ${AV_PROC_REGEX@Q}'|trend' | grep -v grep"
AVP=$(ps -eo args= 2>/dev/null | grep -Ei "$AV_PROC_REGEX" | awk '{n=$1; sub(".*/","",n); if(n!="grep") print n}' | sort -u | xargs)
if svc_active ds_agent || [[ -n $AVP ]]; then done_item "1.12" "Trend 防毒" PASS "執行中：${AVP:-ds_agent}" "執行中" ""
elif [[ -d /opt/ds_agent || -d /opt/TrendMicro ]]; then done_item "1.12" "Trend 防毒" WARN "有安裝目錄，但沒認出執行中的程序" "執行中" "# 用 ps -ef | grep -i trend 確認程序名，必要時調 golive_site.conf 的 AV_PROC_REGEX"
else done_item "1.12" "Trend 防毒" WARN "沒認出防毒程序（程序名待確認）" "執行中" "# 安裝檔：$AV_INSTALL_HINT"; fi

rpt_item "1.13" "實體機硬體管理 IP 設定"; rpt_cmd "systemd-detect-virt"
VIRT=$(systemd-detect-virt 2>/dev/null)
if [[ -n $VIRT && $VIRT != none ]]; then done_item "1.13" "硬體管理 IP" NA "虛擬機（$VIRT），不需" "N/A" ""
elif command -v ipmitool >/dev/null; then
    rpt_cmd "ipmitool lan print 1 | grep -E 'IP Address|Subnet Mask|Default Gateway IP'"
    BMC=$(ipmitool lan print 1 2>/dev/null | awk -F: '/^IP Address  /{gsub(/ /,"",$2);print $2}')
    if [[ -n $BMC && $BMC != 0.0.0.0 ]]; then done_item "1.13" "硬體管理 IP" PASS "BMC IP $BMC" "已設定" ""
    else done_item "1.13" "硬體管理 IP" FAIL "${BMC:-讀不到}" "已設定" "# 到 iLO/iDRAC 設管理 IP"; fi
else done_item "1.13" "硬體管理 IP" INFO "實體機，沒有 ipmitool，請到 iLO/iDRAC 確認" "人工確認" ""; fi

na_item "1.14" "UpdateOrchestrator 排程 Reboot 停用" "Windows 項目"

rpt_item "1.15" "停用自動更新"
if [[ $OS_FAMILY == deb ]]; then
    rpt_cmd "apt-config dump | grep -i Periodic" "systemctl is-enabled apt-daily-upgrade.timer"
    AU=$(apt-config dump 2>/dev/null | awk -F'"' '/APT::Periodic::Unattended-Upgrade /{print $2}')
    if pkg_ok unattended-upgrades && [[ ${AU:-0} != 0 ]]; then
        done_item "1.15" "停用自動更新" FAIL "unattended-upgrade=$AU" "0" "echo 'APT::Periodic::Unattended-Upgrade \"0\";' > /etc/apt/apt.conf.d/99-golive-no-auto"
    else done_item "1.15" "停用自動更新" PASS "unattended-upgrade=${AU:-未設}" "0" ""; fi
else
    rpt_cmd "systemctl is-enabled dnf-automatic.timer dnf-automatic-install.timer"
    if svc_enabled dnf-automatic.timer || svc_enabled dnf-automatic-install.timer; then
        done_item "1.15" "停用自動更新" FAIL "dnf-automatic 啟用" "停用" "systemctl disable --now dnf-automatic.timer dnf-automatic-install.timer"
    else done_item "1.15" "停用自動更新" PASS "未啟用" "停用" ""; fi
fi

rpt_item "1.16" "註冊（有版權）"
# Satellite 註冊是一次性動作（register_satellite.sh 內沒有 cron，2026-12-02 測試機實查），只看目前註冊狀態
if [[ $OS_FAMILY == rhel ]] && command -v subscription-manager >/dev/null; then
    rpt_cmd "subscription-manager status" "ls -l /opt/register_satellite/register_satellite.sh"
    SMS=$(subscription-manager status 2>&1); SMO=$(awk -F: '/Overall Status/{gsub(/^ +| +$/,"",$2);print $2;exit}' <<<"$SMS")
    if [[ $SMO == Current || $SMO == Registered ]] || { [[ $SMO == Disabled ]] && grep -qi 'Simple Content Access' <<<"$SMS"; }; then
        done_item "1.16" "註冊（Satellite）" PASS "Overall Status: $SMO" "Current／Registered" ""
    else
        done_item "1.16" "註冊（Satellite）" FAIL "Overall Status: ${SMO:-讀不到}" "Current／Registered" "# 執行 /opt/register_satellite/register_satellite.sh（腳本內容先確認，本工具不自動跑）"
    fi
elif [[ $OS_FAMILY == rhel ]]; then
    done_item "1.16" "註冊（Satellite）" INFO "無 subscription-manager（非 RHEL？）" "RHEL 才需要" ""
else
    done_item "1.16" "註冊（Satellite）" NA "Debian 系不需註冊" "N/A" ""
fi

# ---- 以下為補充（檢查表沒列、SOP 有要求）----
rpt_item "1.17" "系統帳號提權（補充，使用者規則）"; rpt_cmd "id ${SYS_ACCOUNT@Q}" "sudo -n -l -U ${SYS_ACCOUNT@Q}"
# 2026-12-02 使用者：檢查表沒有、拿不出原文依據的不要檢查 → 拿掉 UID/GID 比對，只留「正式機不可 sudo」（使用者親定）
if ! id "$SYS_ACCOUNT" >/dev/null 2>&1; then
    done_item "1.17" "$SYS_ACCOUNT 提權（補充）" INFO "沒有 $SYS_ACCOUNT 帳號，不檢查" "-" ""
else
    SP=""; SPDET=""
    SGRP=$(id -nG "$SYS_ACCOUNT" 2>/dev/null | tr ' ' '\n' | grep -Ex 'sudo|wheel|admin|root' | xargs)
    [[ -n $SGRP ]] && SP+="群組 "
    if command -v sudo >/dev/null; then sudo -n -l -U "$SYS_ACCOUNT" 2>/dev/null | grep -Eq '^\s+\((ALL|root)[^)]*\)' && SP+="sudoers "
    else conf_lines /etc/sudoers /etc/sudoers.d/* | grep -Eq "^\s*$SYS_ACCOUNT\s+\S+\s*=\s*\((ALL|root)" && SP+="sudoers "; fi
    # 2026-12-02 使用者：「要把 sudo 的設定 PO 出來，表示他有 sudo 權限」→ 列出實際授權的設定行（檔名:內容）
    if [[ -n $SP ]]; then
        SRE="$SYS_ACCOUNT"; for g in $SGRP; do SRE+="|%$g"; done
        SPDET=$(grep -HEv '^\s*(#|$)' /etc/sudoers /etc/sudoers.d/* 2>/dev/null | grep -E "^[^:]+:\s*($SRE)\s" | grep -v ':\s*Defaults' | head -5)
        [[ -n $SGRP ]] && SPDET="群組 $SGRP；${SPDET:+$'\n'$SPDET}"
        { echo "授權來源（$SYS_ACCOUNT 為什麼可以 sudo）："; echo "  id: $(id "$SYS_ACCOUNT" 2>/dev/null)"
          grep -HEv '^\s*(#|$)' /etc/sudoers /etc/sudoers.d/* 2>/dev/null | grep -E "^[^:]+:\s*($SRE)\s" | sed 's/^/  /'
          command -v sudo >/dev/null && sudo -n -l -U "$SYS_ACCOUNT" 2>/dev/null | grep -E '^\s+\(' | sed 's/^/  sudo -l: /'; } >> "$RPT"
        SPDET=$(tr '\n' ' ' <<<"$SPDET" | sed 's/  */ /g; s/ $//')
    fi
    if [[ $GOLIVE_ENV == UAT ]]; then
        if [[ -n $SP ]]; then SPV="可 sudo：${SPDET:-$SP}"; else SPV="不能 sudo"; fi
        done_item "1.17" "$SYS_ACCOUNT 提權（測試機可以）" INFO "$SPV" "測試機可 sudo" ""
    elif [[ -n $SP ]]; then done_item "1.17" "$SYS_ACCOUNT 不可提權（正式機）" FAIL "可 sudo：${SPDET:-$SP}" "不能 sudo" "# 正式機 $SYS_ACCOUNT 不可提權：移出 wheel/sudo 群組（gpasswd -d $SYS_ACCOUNT wheel），並刪 /etc/sudoers.d 裡它的設定（visudo 檢查）"
    else done_item "1.17" "$SYS_ACCOUNT 不可提權（正式機）" PASS "不能 sudo" "不能 sudo" ""; fi
fi

rpt_item "1.18" "SUID shell（補充，SOP STEP 16）"; rpt_cmd "ls -l ${SUID_SHELL@Q}"
if [[ -u $SUID_SHELL ]]; then done_item "1.18" "SUID shell（補充）" PASS "$SUID_SHELL 有 SUID" "依 SOP STEP 16" ""
elif [[ -e $SUID_SHELL ]]; then done_item "1.18" "SUID shell（補充）" INFO "$SUID_SHELL 存在但無 SUID" "依 SOP" ""
else done_item "1.18" "SUID shell（補充）" INFO "$SUID_SHELL 不存在" "依 SOP" ""; fi

# 1.19 管理主機 SSH 金鑰：2026-12-02 使用者要求拿掉（檢查表沒有）

rpt_item "1.20" "其他必裝套件（補充，SOP STEP 08、23）"; MISS=""
for p in $PKGS; do [[ $p == telnet || $p == ftp ]] && continue; pkg_ok "$p" || MISS+="$p "; done
echo "（檢查套件：$PKGS）" >> "$RPT"; echo "缺：${MISS:-無}" >> "$RPT"
if [[ -z $MISS ]]; then done_item "1.20" "其他必裝套件（補充）" PASS "全部已裝" "全部已裝" ""
else done_item "1.20" "其他必裝套件（補充）" FAIL "缺 $MISS" "全部已裝" "$PKG_INSTALL $MISS"; fi

rpt_item "1.21" "MAIL 轉送主機（補充）"; rpt_cmd "postconf relayhost" "systemctl is-active postfix"
if ! svc_active postfix; then done_item "1.21" "MAIL 轉送主機（補充）" PASS "postfix 沒在跑（SOP STEP 14 停用）" "停用，或 relayhost=$SMTP_SERVER" ""
elif command -v postconf >/dev/null; then
    RH=$(postconf -h relayhost 2>/dev/null); RHH=${RH#[}; RHH=${RHH%%]*}; RHH=${RHH%%:*}
    if [[ $RHH == "$SMTP_SERVER" ]]; then done_item "1.21" "MAIL 轉送主機（補充）" PASS "relayhost=$RH" "$SMTP_SERVER" ""
    else done_item "1.21" "MAIL 轉送主機（補充）" WARN "relayhost=${RH:-未設}" "$SMTP_SERVER" ""; fi
else done_item "1.21" "MAIL 轉送主機（補充）" INFO "未裝 postfix（不寄信可忽略）" "$SMTP_SERVER" ""; fi

rpt_item "1.22" "EDR（補充）"; rpt_cmd "ps -eo comm | grep -Ei 'edr|xdr|tmxbc|falcon|cbagent|sentinel|cyber' | sort -u"
EDR=$(ps -eo comm 2>/dev/null | grep -Ei 'edr|xdr|tmxbc|falcon|cbagent|sentinel|cyber' | sort -u | xargs)
if [[ -n $EDR ]]; then done_item "1.22" "EDR（補充）" PASS "$EDR" "執行中" ""
else done_item "1.22" "EDR（補充）" WARN "沒認出 EDR 程序" "執行中" ""; fi
}

# ============================================================
# 2 基本設定（Policy）
# ============================================================
chk_2() {
cat_header "2 基本設定（Policy）"

rpt_item "2.1" "密碼原則／帳戶鎖定原則"
rpt_cmd "grep -E '^PASS_(MAX_DAYS|MIN_DAYS|MIN_LEN|WARN_AGE)' /etc/login.defs" "conf_lines /etc/security/pwquality.conf" "conf_lines /etc/security/faillock.conf"
PMAX=$(awk '$1=="PASS_MAX_DAYS"{print $2}' /etc/login.defs 2>/dev/null)
PLEN=$(conf_lines /etc/security/pwquality.conf | awk -F'=' '$1~/minlen/{gsub(/ /,"",$2);print $2}' | tail -1)
FDENY=$(conf_lines /etc/security/faillock.conf | awk -F'=' '$1~/deny/{gsub(/ /,"",$2);print $2}' | tail -1)
done_item "2.1" "密碼原則／帳戶鎖定" INFO "密碼最長 ${PMAX:-未設} 天、最短長度 ${PLEN:-未設}、錯 ${FDENY:-未設} 次鎖定" "以 FCB 報告為準（見 2.8）" ""

rpt_item "2.2" "稽核原則"; rpt_cmd "systemctl is-active auditd" "auditctl -l | head -20"
if svc_active auditd; then
    NR=$(auditctl -l 2>/dev/null | grep -vc '^No rules')
    if [[ $NR -gt 0 ]]; then done_item "2.2" "auditd" PASS "執行中, $NR 條規則" "執行中+規則" ""
    else done_item "2.2" "auditd" WARN "執行中, 0 條規則" "執行中+規則" ""; fi
else done_item "2.2" "auditd" FAIL "未執行" "執行中" "$PKG_INSTALL $( [[ $OS_FAMILY == deb ]] && echo auditd || echo audit ) && systemctl enable --now auditd"; fi
rpt_cmd "grep -E 'HIST(SIZE|FILESIZE|TIMEFORMAT)' $BASHRC /etc/profile /etc/profile.d/*.sh"
HTF=$(grep -lE '^\s*(export\s+)?HISTTIMEFORMAT=' "$BASHRC" /etc/profile /etc/profile.d/*.sh 2>/dev/null | head -1)
if [[ -n $HTF ]]; then done_item "2.2" "指令歷史帶時間（SOP STEP 20）" PASS "$HTF 已設 HISTTIMEFORMAT" "已設" ""
else done_item "2.2" "指令歷史帶時間（SOP STEP 20）" FAIL "未設" "HISTTIMEFORMAT='%F %T '" "printf '%s\n' 'HISTSIZE=5000' 'HISTFILESIZE=5000' \"HISTTIMEFORMAT='%F %T '\" >> $BASHRC"; fi

na_item "2.3" "進階安全性 Windows 防火牆" "Windows 項目"
na_item "2.4" "Windows update 設定／最新更新" "Windows 項目"
na_item "2.5" "Windows Time 服務" "Windows 項目"

CHRONY_ALL="$CHRONY_CONF /etc/chrony.d/*.conf /etc/chrony/conf.d/*.conf /etc/chrony/sources.d/*.sources"
rpt_item "2.6" "校時設定（啟動 NTP）"
rpt_cmd "systemctl is-active $CHRONY_SVC" "conf_lines $CHRONY_ALL | grep -E '^(server|pool|maxdistance)'" "chronyc sources" "timedatectl"
if ! svc_active "$CHRONY_SVC"; then
    done_item "2.6" "chrony 校時" FAIL "$CHRONY_SVC 未執行" "執行中，指向 $NTP_SERVER" "systemctl enable --now $CHRONY_SVC"
elif conf_lines $CHRONY_ALL | awk -v s="$NTP_SERVER" '($1=="server"||$1=="pool") && $2==s{f=1} END{exit !f}'; then
    done_item "2.6" "chrony 校時" PASS "指向 $NTP_SERVER" "$NTP_SERVER" ""
else
    done_item "2.6" "chrony 校時" FAIL "未指向 $NTP_SERVER" "$NTP_SERVER" "sed -ri 's/^(pool|server)[[:space:]]/#&/' $CHRONY_CONF && sed -i '\$a pool $NTP_SERVER iburst' $CHRONY_CONF && systemctl restart $CHRONY_SVC"
fi
TZ_NOW=$(timedatectl show -p Timezone --value 2>/dev/null)
if [[ $TZ_NOW == "$TIMEZONE" ]]; then done_item "2.6" "時區" PASS "$TZ_NOW" "$TIMEZONE" ""
else done_item "2.6" "時區" FAIL "${TZ_NOW:-未知}" "$TIMEZONE" "timedatectl set-timezone $TIMEZONE"; fi
MD=$(conf_lines $CHRONY_ALL | awk '$1=="maxdistance"{print $2}' | tail -1)
if [[ -n $MD ]] && awk -v a="$MD" -v b="$CHRONY_MAXDIST" 'BEGIN{exit !(a+0==b+0)}'; then
    done_item "2.6" "chrony maxdistance" PASS "maxdistance $MD" "$CHRONY_MAXDIST" ""
else
    done_item "2.6" "chrony maxdistance" WARN "${MD:+maxdistance }${MD:-未設}" "$CHRONY_MAXDIST" "sed -i '\$a maxdistance $CHRONY_MAXDIST' $CHRONY_CONF && systemctl restart $CHRONY_SVC"
fi

# ---- 補充：強化檢核 FCB（SOP STEP 22），密碼／鎖定／稽核以它為準 ----
FCB_CRON='00 16 * * 1,4 /usr/bin/flock -w 0 /root/cronjob/logs/fcbrhel.lock sh /opt/fcb/fcbrhel.sh > /root/cronjob/logs/fcbrhel.log 2>&1'   # 範本（2026-12-02 測試機實查）
rpt_item "2.7" "FCB 排程（補充，SOP STEP 22）"; rpt_cmd "ls -l /opt/fcb/fcbrhel.sh" "crontab -l | grep fcbrhel.sh" "ls -ld /root/cronjob/logs"
if [[ $OS_FAMILY == deb ]] && [[ ! -d /opt/fcb ]]; then
    done_item "2.7" "FCB 排程（補充）" NA "Debian 系無 FCB 腳本（fcbrhel 僅 RHEL）" "N/A" ""
elif [[ ! -f /opt/fcb/fcbrhel.sh ]]; then
    done_item "2.7" "FCB 排程（補充）" FAIL "沒有 /opt/fcb/fcbrhel.sh" "腳本在＋有排程＋log 目錄" "# 照 SOP STEP 22 解 fcb.tgz 到 /opt，再補 crontab：$FCB_CRON"
elif ! root_cron_has fcbrhel.sh; then
    done_item "2.7" "FCB 排程（補充）" FAIL "crontab -l 沒有 fcbrhel.sh 排程" "腳本在＋有排程＋log 目錄" "mkdir -p /root/cronjob/logs && (crontab -l 2>/dev/null; echo '$FCB_CRON') | crontab -"
elif [[ ! -d /root/cronjob/logs ]]; then
    done_item "2.7" "FCB 排程（補充）" FAIL "沒有 /root/cronjob/logs（排程跑不起來）" "腳本在＋有排程＋log 目錄" "mkdir -p /root/cronjob/logs"
else
    done_item "2.7" "FCB 排程（補充）" PASS "腳本在、有排程、log 目錄在" "腳本在＋有排程＋log 目錄" ""
fi

rpt_item "2.8" "FCB 最新報告 Non-Compliant（補充）"
    # v1.6.7：逐項解析 FCB 報告（全部項目給 HTML 第 6 頁），例外判定與 2.8／結論共用同一份結果
    F_ID=(); F_ST=(); F_CAT=(); F_NAME=(); F_DESC=(); F_NOTE=(); F_EV=(); FCB_SRC=""; FCB_SUSPECT=""; FCB_APPR_BAD=""
    FCB_LATEST=""; _best=0; _hs=${HOST%%.*}; _ips=" $(hostname -I 2>/dev/null) "
    shopt -s nullglob; _fl=( $FCB_REPORT_GLOB ); shopt -u nullglob
    for _f in "${_fl[@]}"; do
        _bn=${_f##*/}; _mine=0
        [[ ${_bn,,} == *"${_hs,,}"* ]] && _mine=1
        for _ip in $_ips; do [[ $_bn == *"_${_ip}."* || $_bn == *"_${_ip}_"* ]] && _mine=1; done
        if ! fcb_trusted "$_f"; then FCB_SUSPECT+="$_f（非 root／可被他人改寫／連結） "; continue; fi
        (( _mine )) || { FCB_SUSPECT+="$_f（不是本機 ${_hs} 的報告） "; continue; }
        _mt=$(stat -c %Y "$_f"); (( _mt > _best )) && { _best=$_mt; FCB_LATEST=$_f; }
    done
    [[ -n $FCB_SUSPECT ]] && echo "（略過的 FCB 報告：$FCB_SUSPECT）" >> "$RPT"
    if [[ -z $FCB_LATEST ]]; then
        echo "（找不到本機可信的 FCB 報告：$FCB_REPORT_GLOB）" >> "$RPT"
        if [[ $OS_FAMILY == deb && -z $FCB_SUSPECT ]]; then done_item "2.8" "FCB 報告（補充）" WARN "Debian 系無 FCB 報告，2.1 密碼/鎖定請人工確認" "人工確認" ""
        elif [[ -n $FCB_SUSPECT ]]; then done_item "2.8" "FCB 報告（補充）" FAIL "沒有本機可信的 FCB 報告；略過：$FCB_SUSPECT" "root 產生、本機的報告" "# 先查明可疑報告來源，再手動重跑：$FCB_RERUN"
        else done_item "2.8" "FCB 報告（補充）" FAIL "找不到 FCB 報告（新機不用等排程，先手動跑一次）" "有報告且 0 筆不合格" "$FCB_RERUN"; fi
    else
        FCB_SRC=$FCB_LATEST
        AGE_S=$(( $(date +%s) - _best )); AGE=$(( AGE_S / 86400 ))
        rpt_cmd "ls -l ${FCB_LATEST@Q}" "grep Non-Compliant ${FCB_LATEST@Q}"
        echo "（報告：$FCB_LATEST，$AGE 天前；本機 $OS_TYPE $OS_FULLVER）" >> "$RPT"
        [[ $OS_FAMILY == rhel && $OS_VER != 9 ]] && echo "（注意：本機不是 RHEL 9，FCB 與官方基準都是 RHEL 9 版，指令路徑可能不同，先在測試機驗證）" >> "$RPT"
        n_fail=0; n_exc=0; n_err=0; n_cand=0; failist=""; exclist=""; stale=""
        while IFS= read -r _l || [[ -n $_l ]]; do
            _l=${_l%$'\r'}; [[ $_l == *";"* ]] || continue
            _id=${_l%%;*}; _id=${_id//[[:space:]]/}
            if [[ ! $_id =~ ^(TWGCB|FCB)-[0-9A-Za-z-]+$ ]]; then        # 標題列、摘要列略過；看起來像結果卻不是正常項次 → 記異常
                _re=';[[:space:]]*(Non-)?Compliant[[:space:]]*;'
                [[ $_l =~ $_re ]] && { ((n_err++)); echo "  - [WARN] 無法辨識的項次列：$_l" >> "$RPT"; }
                continue
            fi
            IFS=';' read -r _x _s _c _n _d <<<"$_l"
            _s=${_s#"${_s%%[![:space:]]*}"}; _s=${_s%"${_s##*[![:space:]]}"}
            _note=""; _ev=""; _appr=""; _ci=""
            if [[ -z $_n ]]; then _st=WARN; _note="這一行欄位不足（殘缺）：$_l"; ((n_err++))
            else
                fcb_approved "$_id" && _appr=$FCB_APPR_TXT
                _ci=$(fcb_candidate "$_id")
                case $_s in
                    Compliant) _st=PASS; [[ -n $_appr ]] && { _note="已合格，核准例外可移除（$_appr）"; stale+="$_id "; } ;;
                    Non-Compliant)
                        _ev=$(grep -rIl --include='*.sh' --include='*.ksh' -- "$_id" /opt/fcb 2>/dev/null | head -2 | while IFS= read -r _x; do echo "### $_x"; grep -n -m1 -A20 -- "$_id" "$_x" | head -21; done)
                        if [[ -n $_appr && -n $_ci ]]; then
                            if _vo=$(fcb_verify "${FCB_CAND_FN[$_ci]}" 2>&1); then _st=EXC; _note="例外已核准（$_appr）；另驗通過：$_vo"; ((n_exc++)); exclist+="$_id（$_appr） "
                            else _st=FAIL; _note="例外已核准但另驗沒過：$_vo"; ((n_fail++)); failist+="$_id ${_n}、"; fi
                        elif [[ -n $_appr ]]; then _st=FAIL; _note="核准清單有，但不在本版例外候選內（$OS_FAMILY $OS_VER），不採用"; ((n_fail++)); failist+="$_id ${_n}、"
                        elif [[ -n $_ci ]]; then _st=FAIL; _note="可申請例外：${FCB_CAND_WHY[$_ci]}（核准前仍算不合格）"; ((n_fail++)); ((n_cand++)); failist+="$_id ${_n}、"
                        else _st=FAIL; ((n_fail++)); failist+="$_id ${_n}、"; fi ;;
                    *) _st=WARN; _note="報告結果欄無法辨識：$_s（請人工確認）"; ((n_err++)) ;;
                esac
            fi
            F_ID+=("$_id"); F_ST+=("$_st"); F_CAT+=("$_c"); F_NAME+=("$_n"); F_DESC+=("$_d"); F_NOTE+=("$_note"); F_EV+=("$_ev")
            [[ $_st != PASS ]] && echo "  - [$_st] $_id $_n ${_note:+｜$_note}" >> "$RPT"
        done < "$FCB_LATEST"
        failist=${failist%、}
        _sum="共 ${#F_ID[@]} 項：不合格 $n_fail（可申請例外 $n_cand）、例外已核准 $n_exc、無法辨識 $n_err；報告 $AGE 天前"
        echo "（$_sum）" >> "$RPT"
        [[ -n $exclist ]] && echo "（生效例外：$exclist）" >> "$RPT"
        [[ -n $stale ]] && echo "（已合格的核准例外可從 golive_site.conf 移除：$stale）" >> "$RPT"
        [[ -n $FCB_APPR_BAD ]] && echo "（golive_site.conf 核准清單有問題、未採用：$FCB_APPR_BAD）" >> "$RPT"
        if (( AGE_S < -300 )); then
            done_item "2.8" "FCB 報告（補充）" FAIL "報告時間在未來（$FCB_LATEST），不採信" "正常時間的報告" "# 先查主機時間與報告來源，再手動重跑：$FCB_RERUN"
        elif (( ${#F_ID[@]} < FCB_MIN_ITEMS )); then
            done_item "2.8" "FCB 報告（補充）" FAIL "報告只有 ${#F_ID[@]} 項（少於 $FCB_MIN_ITEMS，可能殘缺）" "完整報告" "$FCB_RERUN"
        elif (( n_fail > 0 )); then
            done_item "2.8" "FCB 報告（補充）" FAIL "$_sum：$failist${exclist:+；生效例外：$exclist}" "不合格 0（已核准例外除外）" "# 每項怎麼改見 HTML「6 FCB 強化」分頁與 SOP 6.8；改完重跑：$FCB_RERUN"
        elif (( AGE > FCB_MAX_AGE_DAYS )); then
            done_item "2.8" "FCB 報告（補充）" FAIL "報告 $AGE 天前（超過 $FCB_MAX_AGE_DAYS 天）" "$FCB_MAX_AGE_DAYS 天內" "$FCB_RERUN"
        elif (( n_err > 0 )); then
            done_item "2.8" "FCB 報告（補充）" WARN "$_sum${exclist:+；生效例外：$exclist}" "全部可辨識" "# 人工確認無法辨識的列"
        else
            done_item "2.8" "FCB 報告（補充）" PASS "$_sum${exclist:+；生效例外：$exclist}" "不合格 0（已核准例外除外）" ""
        fi
    fi
}

# ============================================================
# 3 弱點修補
# ============================================================
chk_3() {
cat_header "3 弱點修補"

rpt_item "3.1" "OpenSSH 停用弱加密"; rpt_cmd "sshd -T | grep -E '^(ciphers|macs|kexalgorithms) '"
if command -v sshd >/dev/null; then
    SSHT=$(sshd -T 2>&1); SSHRC=$?
    WEAK=$(grep -E '^(ciphers|macs|kexalgorithms) ' <<<"$SSHT" | cut -d' ' -f2 | tr ',' '\n' \
        | grep -Ei '3des|arcfour|rc4|blowfish|cast128|-cbc|hmac-md5|diffie-hellman-group1-|group-exchange-sha1' | sort -u | xargs)
    if [[ $SSHRC -ne 0 ]] || ! grep -q '^ciphers ' <<<"$SSHT"; then
        done_item "3.1" "OpenSSH 弱加密停用" WARN "sshd -T 失敗，無法判定：$(head -1 <<<"$SSHT")" "sshd -T 正常" "sshd -t  # 先修 sshd_config 語法"
    elif [[ -z $WEAK ]]; then done_item "3.1" "OpenSSH 弱加密停用" PASS "無弱演算法" "無 DES/RC4/CBC/MD5" ""
    else done_item "3.1" "OpenSSH 弱加密停用" FAIL "$WEAK" "無 DES/RC4/CBC/MD5" "# sshd_config 明列 Ciphers/MACs/KexAlgorithms 去掉上列，sshd -t 後 reload"; fi
else done_item "3.1" "OpenSSH 弱加密停用" NA "未裝 sshd" "-" ""; fi

rpt_item "3.2" "FTP（DH 2048 位元以上）"; rpt_cmd "systemctl is-active vsftpd proftpd" "ss -tln | grep -E ':21\b'"
if svc_active vsftpd || svc_active proftpd || listening 21; then
    done_item "3.2" "FTP DH >= 2048" WARN "有 FTP 服務，憑證/DH 需人工看" ">=2048" ""
else done_item "3.2" "FTP DH >= 2048" PASS "無 FTP 服務" "無服務或>=2048" ""; fi

rpt_item "3.3" "TLS（停用 1.0/1.1）"; OLD=""; TESTED=""
if command -v openssl >/dev/null; then
    for p in $TLS_PORTS; do
        # 連實際監聽位址（0.0.0.0/:: 才用 127.0.0.1）
        LA=$(ss -Htln 2>/dev/null | awk -v p=":$p" '$4 ~ p"$" {print $4; exit}'); [[ -z $LA ]] && continue
        LA=${LA%:*}; LA=${LA#[}; LA=${LA%]}; [[ $LA == "*" || $LA == 0.0.0.0 || $LA == "::" ]] && LA=127.0.0.1
        [[ $LA == *:* ]] && LA="[$LA]"
        TESTED+="$p "
        for v in tls1 tls1_1; do
            echo "openssl s_client -connect $LA:$p -$v" >> "$RPT"
            timeout 5 openssl s_client -connect "$LA:$p" -"$v" -cipher 'DEFAULT@SECLEVEL=0' </dev/null >>"$RPT" 2>&1 && OLD+="$p/$v "
        done
    done
fi
[[ -z $TESTED ]] && echo "（$TLS_PORTS 沒有服務監聽，未測）" >> "$RPT"
CP=$(update-crypto-policies --show 2>/dev/null)
if ! command -v openssl >/dev/null; then
    LP=""; for p in $TLS_PORTS; do ss -Htln 2>/dev/null | awk -v p=":$p" '$4 ~ p"$" {f=1} END{exit !f}' && LP+="$p "; done
    if [[ -n $LP ]]; then done_item "3.3" "TLS1.0/1.1 停用" WARN "port ${LP}有服務，但未裝 openssl 沒測到，以弱掃為準" "TLS1.2+" "# dnf install -y openssl 後重跑本項，或看弱掃報告"
    else done_item "3.3" "TLS1.0/1.1 停用" NA "${TLS_PORTS} 沒有服務監聽（未裝 openssl）" "TLS1.2+" ""; fi
elif [[ -z $TESTED ]]; then done_item "3.3" "TLS1.0/1.1 停用" NA "${TLS_PORTS} 沒有服務監聽" "TLS1.2+" ""
elif [[ -n $OLD ]]; then done_item "3.3" "TLS1.0/1.1 停用" FAIL "$OLD" "TLS1.2+" "# 調整該服務 ssl_protocols / SSLProtocol"
elif [[ -n $CP && $CP != LEGACY ]]; then done_item "3.3" "TLS1.0/1.1 停用" WARN "port $TESTED 本機測不到舊版，但本機 crypto-policy=$CP 可能擋住測試端，以弱掃為準" "TLS1.2+" ""
else done_item "3.3" "TLS1.0/1.1 停用" PASS "port $TESTED 無舊版" "TLS1.2+" ""; fi

rpt_item "3.4" "#Public（SNMP 停用 public）"; rpt_cmd "conf_lines $SNMP_CONF | grep -Ei 'public|notConfigUser'"
if conf_lines "$SNMP_CONF" | grep -Eqi '\bpublic\b|com2sec\s+notConfigUser'; then
    done_item "3.4" "SNMP public 停用" FAIL "仍有 public/notConfigUser" "無" "sed -i 's/^com2sec notConfigUser/#com2sec notConfigUser/' $SNMP_CONF  # public 行人工註解"
else done_item "3.4" "SNMP public 停用" PASS "無 public" "無" ""; fi

rpt_item "3.5" "Remote Telnet 停用"; rpt_cmd "ss -tlnp | grep -E ':23\b'" "systemctl is-active telnet.socket"
if listening 23 || svc_active telnet.socket; then
    done_item "3.5" "Remote Telnet 停用" FAIL "port 23 開著" "停用" "systemctl disable --now telnet.socket"
else done_item "3.5" "Remote Telnet 停用" PASS "port 23 未開" "停用" ""; fi

na_item "3.6" "Print spooler 服務停用" "Windows 項目"
}

# ============================================================
# 4 WhatsUP（在 WhatsUp 主控台做，腳本碰不到）
# ============================================================
chk_4() {
cat_header "4 WhatsUP"
if [[ $GOLIVE_ENV == UAT ]]; then
    env_na "4.1" "新增裝置（顯示名稱：IP+用途）"
    env_na "4.2" "PING(Default)＋動作政策"
    env_na "4.3" "CPU／Memory 效能圖是否顯示"
    env_na "4.4" "校時服務狀態／動作政策(不需)"
    env_na "4.5" "防毒服務狀態／動作政策(不需)"
else
    manual_item "4.1" "新增裝置（顯示名稱：IP+用途）" "請到 WhatsUp 確認"
    manual_item "4.2" "PING(Default)＋動作政策" "請到 WhatsUp 確認"
    manual_item "4.3" "CPU／Memory 效能圖是否顯示" "請到 WhatsUp 確認"
    manual_item "4.4" "校時服務狀態／動作政策(不需)" "請到 WhatsUp 確認"
    manual_item "4.5" "防毒服務狀態／動作政策(不需)" "請到 WhatsUp 確認"
fi
}

# ============================================================
# 5 ARCSight（交易／資料庫／重大）
# ============================================================
chk_5() {
cat_header "5 ARCSight"
na_item "5.1" "確認 .NET 4.5+ 安裝完成" "Windows 項目"
na_item "5.2" "啟用 SMBv2／SMBv3" "Windows 項目"
na_item "5.3" "確認服務 RPC 啟用" "Windows 項目"

if [[ $GOLIVE_ENV == UAT ]]; then env_na "5.4" "Arcsight 設定（僅正式環境）"; else
rpt_item "5.4" "Arcsight 設定（僅正式環境）"; rpt_cmd "conf_lines /etc/rsyslog.conf /etc/rsyslog.d/*.conf | grep -E '@|omfwd'" "systemctl is-active rsyslog"
# 舊語法 *.* @ip:514 與新語法 action(type="omfwd" target="ip") 都認；目標取出後精確比對
FWD=$(conf_lines /etc/rsyslog.conf /etc/rsyslog.d/*.conf | grep -Eo '@@?[0-9.]+(:[0-9]+)?|target="[0-9.]+"' \
      | sed -E 's/^@@?//; s/:[0-9]+$//; s/^target="//; s/"$//' | sort -u | xargs)
ALL_ARC=$(for e in "${SITE_DNS_SETS[@]}"; do cut -d'|' -f4 <<<"$e"; done | xargs)
HIT=""; for a in $ALL_ARC; do [[ " $FWD " == *" $a "* ]] && HIT+="$a "; done
RSY=1; svc_active rsyslog || { RSY=0; FWD+=" （rsyslog 未執行）"; }
if [[ -n $SITE_ARC && " $HIT " == *" $SITE_ARC "* && $RSY == 0 ]]; then done_item "5.4" "syslog 轉送（${SITE_NAME}）" FAIL "$FWD" "rsyslog 執行中" "systemctl enable --now rsyslog"
elif [[ -n $SITE_ARC && " $HIT " == *" $SITE_ARC "* ]]; then done_item "5.4" "syslog 轉送（${SITE_NAME}）" PASS "$FWD" "*.* @$SITE_ARC:514" ""
elif [[ -n $SITE_ARC ]]; then done_item "5.4" "syslog 轉送（${SITE_NAME}）" FAIL "${FWD:-無轉送}" "*.* @$SITE_ARC:514" "echo '*.* @$SITE_ARC:514' >> /etc/rsyslog.conf && systemctl restart rsyslog"
elif [[ -n $HIT ]]; then done_item "5.4" "syslog 轉送（機房未知）" WARN "轉送到 $HIT" "依機房擇一" ""
else done_item "5.4" "syslog 轉送（機房未知）" FAIL "${FWD:-無轉送}" "$ALL_ARC 擇一" "# 依機房在 /etc/rsyslog.conf 加 *.* @<ArcSight>:514"; fi
done_item "5.4" "主機表註記" INFO "請到 ArcSight 主機表確認已註記" "人工確認" ""
fi

na_item "5.5" "DMZ 主機本機帳密＋Event Log Readers" "Windows 項目"
}

# ============================================================
# 6 防網頁／檔案竄改
# ============================================================
chk_6() {
cat_header "6 防網頁／檔案竄改"
manual_item "6.1" "防網頁／檔案竄改（DMZ 正式機）" "DMZ 正式機才需要，請人工確認"
}

# ============================================================
# 7 其他
# ============================================================
chk_7() {
cat_header "7 其他"
manual_item "7.1" "伺服器資料表填寫（機型序號/OS/帳密建檔）" "請確認各欄位為現況"
manual_item "7.2" "移機紀錄：原 IP" "移機才需要"
manual_item "7.3" "其他項目註記" "有就寫在檢查表"

rpt_item "7.4" "硬體資訊（CPU／記憶體／磁碟）"
rpt_cmd "lscpu | grep -E '^(Model name|CPU\(s\)|Socket\(s\)|Thread\(s\) per core)'" "free -h" "lsblk -d -o NAME,SIZE,TYPE,MODEL" "df -hT -x tmpfs -x devtmpfs"
CPU_N=$(nproc 2>/dev/null); CPU_M=$(lscpu 2>/dev/null | awk -F: '/^Model name/{gsub(/^ +/,"",$2);print $2;exit}')
MEM_T=$(free -h 2>/dev/null | awk '/^Mem:/{print $2}')
DSK=$(lsblk -dn -o NAME,SIZE,TYPE 2>/dev/null | awk '$3=="disk"{printf "%s %s、",$1,$2}' | sed 's/、$//')
done_item "7.4" "硬體資訊" INFO "CPU ${CPU_N:-?} 核（${CPU_M:-型號不明}）／記憶體 ${MEM_T:-?}／磁碟 ${DSK:-無}" "-" ""
}
# ============================================================
# 產出 Review / Fix / 壓縮
# ============================================================
write_outputs() {
{
    echo "伺服器上線前檢查 Review — ${HOST} — $(date '+%F %T')"
    echo "OS: ${OS_NAME} (family=${OS_FAMILY})"; echo
    printf "%-6s %-24s %-5s %-44s %s\n" "項次" "說明" "狀態" "現行值" "基準"
    printf '%.0s-' {1..110}; echo
    for i in "${!R_ID[@]}"; do
        printf "%-6s %-24s %-5s %-44s %s\n" "${R_ID[$i]}" "${R_DESC[$i]}" "${R_ST[$i]}" "${R_VAL[$i]}" "${R_EXP[$i]}"
    done
    echo; echo "統計 : PASS=$CNT_PASS  FAIL=$CNT_FAIL  WARN=$CNT_WARN  INFO=$CNT_INFO  N/A=$CNT_NA"
    echo; echo "不符合項目："
    for i in "${!R_ID[@]}"; do
        [[ ${R_ST[$i]} == FAIL ]] && printf "● %-5s %-24s %s → %s\n" "${R_ID[$i]}" "${R_DESC[$i]}" "${R_VAL[$i]}" "${R_EXP[$i]}"
    done
    echo; echo "注意項目（WARN）："
    for i in "${!R_ID[@]}"; do
        [[ ${R_ST[$i]} == WARN ]] && printf "▲ %-5s %-24s %s\n" "${R_ID[$i]}" "${R_DESC[$i]}" "${R_VAL[$i]}"
    done
    echo; echo "SOP STEP 01～23 對照（新機安裝 SOP；環境 ${GOLIVE_ENV:-PROD}）："
    for i in "${!S_STEP[@]}"; do
        printf "STEP %s %-6s %-10s %s｜%s\n" "${S_STEP[$i]}" "${S_ST[$i]}" "$(sed -E 's/:[^ ]*//g' <<<"${S_REF[$i]:-檢查表沒有}")" "${S_DO[$i]}" "${S_VAL[$i]}"
    done
} > "$REV"

{
    echo "#!/bin/bash"
    echo "# 伺服器上線前檢查 — 建議修正（${HOST} ${OS_FAMILY} $(date '+%F %T')）"
    echo "# ★ 全部預設註解。逐條看過、確認不影響 AP、先備份設定檔，再拿掉 # 執行。"
    for i in "${!R_ID[@]}"; do
        [[ ${R_ST[$i]} == FAIL || ( ${R_ST[$i]} == WARN && -n ${R_FIX[$i]} ) ]] || continue
        echo; echo "# [${R_ID[$i]}] (${R_ST[$i]}) ${R_DESC[$i]}：${R_VAL[$i]} → ${R_EXP[$i]}"
        echo "# ${R_FIX[$i]#\# }"
    done
} > "$FIX"
# 報告最後附判定總表，主管只看 Report 也有結論
{ echo; echo "==================== 判定總表 ===================="; cat "$REV"; } >> "$RPT"
write_html
chmod 600 "$RPT" "$REV" "$FIX" "$HTML"
TGZ="$OUT_DIR/GoLive_${HOST}_${DATE}.tar.gz"
if tar -czf "$TGZ" -C "$OUT_DIR" "$(basename "$RPT")" "$(basename "$REV")" "$(basename "$FIX")" "$(basename "$HTML")" 2>/dev/null; then
    chmod 600 "$TGZ"
else echo -e "${C_R}壓縮失敗，四個檔案仍在 $OUT_DIR${C_0}"; fi

echo
echo -e "${C_B}統計${C_0}  ${C_G}PASS $CNT_PASS${C_0}  ${C_R}FAIL $CNT_FAIL${C_0}  ${C_Y}WARN $CNT_WARN${C_0}  ${C_C}INFO $CNT_INFO${C_0}  N/A $CNT_NA"
echo -e "產出：${C_Y}$OUT_DIR${C_0}"
echo -e "HTML 報告：${C_Y}$HTML${C_0}（下載到電腦用瀏覽器開）"
}

# ============================================================
# HTML 報告（版面比照 SOP 附錄 C 勾選表；單一檔、不連外網）
# ============================================================
h_esc() { printf '%s' "$1" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' -e 's/"/\&quot;/g'; }
write_html() {
    local i ip_now
    ip_now=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<NF;i++) if($i=="src"){print $(i+1); exit}}')
    [[ -z $ip_now ]] && ip_now=$(hostname -I 2>/dev/null | awk '{print $1}')
{
cat <<'H1'
<!DOCTYPE html><html lang="zh-Hant"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<style>
body{font-family:"Microsoft JhengHei","Noto Sans CJK TC",sans-serif;margin:0;background:#f4f6f5;color:#222;font-size:15px}
header{background:#0C6B37;color:#fff;padding:14px 22px}header h1{margin:0;font-size:22px}header .sub{opacity:.85;font-size:13px;margin-top:4px}
nav{display:flex;gap:4px;padding:0 22px;background:#e3ebe6;border-bottom:1px solid #c9d6ce}
nav button{border:0;background:none;padding:11px 16px;font-size:15px;cursor:pointer;border-bottom:3px solid transparent;font-family:inherit}
nav button.on{border-bottom-color:#0C6B37;font-weight:bold;color:#0C6B37}
main{padding:18px 22px;max-width:1200px}.panel{display:none}.panel.on{display:block}
.info{display:grid;grid-template-columns:repeat(3,1fr);gap:6px 18px;background:#fff;border:1px solid #d5ddd8;padding:12px 16px;border-radius:6px}
.info b{display:inline-block;min-width:64px;color:#555}
.cards{display:grid;grid-template-columns:repeat(6,minmax(0,1fr));gap:10px;margin:16px 0}#scards{grid-template-columns:repeat(7,minmax(0,1fr))}#scards .card.on{outline:3px solid #0C6B37}
.card{min-width:0;background:#fff;border:1px solid #d5ddd8;border-radius:8px;padding:12px 14px;cursor:pointer}
.card:hover{box-shadow:0 2px 8px rgba(0,0,0,.12)}.card .n{font-size:30px;font-weight:bold}.card .t{font-size:13px;color:#555}
.verdict{padding:12px 16px;border-radius:6px;font-size:17px;font-weight:bold;margin:12px 0}
.v-ok{background:#e2f3e8;color:#0C6B37}.v-ng{background:#fde8e8;color:#b42318}
table{border-collapse:collapse;width:100%;background:#fff;font-size:14px}
th,td{border:1px solid #cfd8d3;padding:6px 8px;text-align:left;vertical-align:top}
th{background:#e9f0ec;cursor:pointer;user-select:none;white-space:nowrap}th:after{content:" ⇅";color:#999;font-size:11px}
th.asc:after{content:" ▲";color:#0C6B37}th.desc:after{content:" ▼";color:#0C6B37}
tr.row{cursor:pointer}tr.row:hover{background:#f6faf7}tr.cat td{background:#f0f4f2;font-weight:bold;cursor:default}
.st{display:inline-block;min-width:44px;text-align:center;border-radius:4px;padding:1px 6px;font-weight:bold;font-size:12px;color:#fff}
.NOTRUN{background:#bbb;color:#333}.envcol{background:#fffbe6}.PASS{background:#1a7f43}.FAIL{background:#c62828}.WARN{background:#b26a00}.INFO{background:#2a6fb0}.NA{background:#888}.ALL{background:#0C6B37}
.box{display:inline-block;margin-right:8px;white-space:nowrap}
pre{background:#1e2420;color:#dfe8e2;padding:10px;border-radius:4px;overflow:auto;max-height:420px;font-size:12.5px;white-space:pre-wrap;margin:6px 0}
.det td{background:#fbfcfb}.fix{background:#fff7e6;border-left:4px solid #b26a00;padding:6px 10px;margin:6px 0;white-space:pre-wrap;font-family:Consolas,monospace;font-size:13px}
.filters{margin:8px 0 10px}.filters button{margin-right:6px;padding:4px 10px;border:1px solid #b8c7bd;background:#fff;border-radius:14px;cursor:pointer;font-family:inherit}
.filters button.on{background:#0C6B37;color:#fff;border-color:#0C6B37}
.sign{margin-top:22px;display:grid;grid-template-columns:1fr 1fr;gap:10px 30px;font-size:15px}.sign div{border-bottom:1px solid #999;padding:18px 0 4px}
.note{color:#555;font-size:13px}ol.list li{margin:4px 0;cursor:pointer}ol.list li:hover{text-decoration:underline}
#data,#cats,#raw,#sopd,#fcbd,#fcbkb{display:none}
body{background:#eef2f0;font-size:15px}
header{background:linear-gradient(120deg,#064e2a 0%,#0C6B37 50%,#0f8a48 100%);padding:20px 28px 18px;position:relative;overflow:hidden}
header:after{content:"";position:absolute;right:-60px;top:-80px;width:320px;height:320px;border-radius:50%;background:radial-gradient(circle,rgba(255,255,255,.16),rgba(255,255,255,0) 70%)}
header h1{font-size:28px;letter-spacing:2px}header .sub{font-size:13px}
.hbadges{margin-top:12px;display:flex;gap:8px;flex-wrap:wrap;position:relative;z-index:1}
.hb{background:rgba(255,255,255,.16);border:1px solid rgba(255,255,255,.4);border-radius:999px;padding:4px 14px;font-size:14px;font-weight:bold}
.hb small{font-weight:normal;opacity:.8;margin-right:4px}
.hb.env-UAT{background:#F59E0B;border-color:#F59E0B;color:#3b2500}.hb.env-PROD{background:#C62828;border-color:#C62828}
nav{background:#fff;padding:10px 28px;gap:8px;border:0;box-shadow:0 2px 10px rgba(0,0,0,.06);position:sticky;top:0;z-index:5;flex-wrap:wrap}
nav button{border:0;border-radius:999px;padding:8px 18px;background:#eef4f0;color:#1f2d27;font-weight:bold;white-space:nowrap}
nav button:hover{background:#d8ebe0}
nav button.on{background:#0C6B37;color:#fff;border:0;box-shadow:0 3px 10px rgba(12,107,55,.35)}
main{max-width:1280px;padding:22px 28px}
.info{border:0;border-radius:14px;box-shadow:0 2px 12px rgba(0,0,0,.06);padding:12px 20px;font-size:14px}
.verdict{border-radius:16px;padding:18px 24px;margin:16px 0;display:flex;align-items:center;gap:28px;flex-wrap:wrap;color:#fff}
.verdict .vbig{font-size:40px;font-weight:800;letter-spacing:3px}
.verdict .vbig:before{margin-right:12px}
.verdict .vsub{display:flex;flex-direction:column;gap:6px;font-size:15px}
.verdict .vsub span{background:rgba(255,255,255,.18);border-radius:10px;padding:5px 12px;cursor:pointer}
.verdict .vsub span:hover{background:rgba(255,255,255,.3)}
.v-ng{background:#C62828}.v-ng .vbig:before{content:"✕"}
.v-warn{background:#B45309}.v-warn .vbig:before{content:"!"}
.v-ok{background:#0C6B37}.v-ok .vbig:before{content:"✓"}
.dash{display:grid;grid-template-columns:290px 1fr;gap:18px;margin:16px 0}
.tile{background:#fff;border-radius:16px;box-shadow:0 2px 14px rgba(0,0,0,.07);padding:18px 20px}
.tile h3{margin:0 0 12px;font-size:16px;color:#0C6B37}.tile h3.sgh{margin-top:20px}
.donut{display:block;margin:0 auto}.donut text{font-family:inherit}
.dnote{font-size:12.5px;color:#475569;text-align:center;margin-top:8px;line-height:1.6}
.bars .br{display:grid;grid-template-columns:160px 1fr 60px;align-items:center;gap:10px;margin:7px 0;font-size:13.5px}
.bars .lbl{white-space:nowrap;overflow:hidden;text-overflow:ellipsis;font-weight:bold;color:#1f2d27;cursor:pointer}
.bars .lbl:hover{color:#0C6B37;text-decoration:underline}
.bars .trk{display:flex;height:24px;border-radius:12px;overflow:hidden;background:#edf1ef}
.bars .trk div{cursor:pointer;font-size:12px;font-weight:bold;display:flex;align-items:center;justify-content:center;min-width:0;white-space:nowrap;overflow:hidden}
.bars .trk div:hover{filter:brightness(1.15)}
.bars .pct{text-align:right;font-weight:bold;color:#0C6B37}.bars .pct.muted{color:#64748B;font-weight:normal;font-size:12.5px}
.sopgrid{display:grid;grid-template-columns:repeat(23,minmax(0,1fr));gap:4px}
.sopgrid div{border-radius:7px;padding:5px 0;display:flex;flex-direction:column;align-items:center;cursor:pointer;transition:transform .12s;line-height:1.2}
.sopgrid div b{font-size:12px}.sopgrid div i{font-style:normal;font-size:12px;font-weight:bold}
.sopgrid div:hover{transform:translateY(-3px) scale(1.08);box-shadow:0 4px 10px rgba(0,0,0,.25)}
.sopgrid .g-FAIL{outline:2px solid #7f1d1d;outline-offset:-2px}
.sleg{margin-top:10px;font-size:13px;color:#334;display:flex;gap:14px;flex-wrap:wrap}
.sleg i{display:inline-block;width:16px;height:16px;border-radius:4px;font-style:normal;text-align:center;font-size:11px;line-height:16px;font-weight:bold;margin-right:5px;vertical-align:-3px}
.cards{gap:14px}
.card{border:0;border-radius:14px;box-shadow:0 2px 12px rgba(0,0,0,.07);padding:12px 16px;border-top:6px solid #0C6B37;transition:transform .12s}
.card:hover{transform:translateY(-3px);box-shadow:0 8px 20px rgba(0,0,0,.12)}
.card .n{font-size:34px}.card .t{color:#475569}
.card[data-s=FAIL]{border-top-color:#C62828;background:linear-gradient(180deg,#fff1f0,#fff 60%)}
.card[data-s=WARN]{border-top-color:#F59E0B;background:linear-gradient(180deg,#fff8e8,#fff 60%)}
.card[data-s=PASS]{border-top-color:#0C6B37;background:linear-gradient(180deg,#ecfbf1,#fff 60%)}
.card[data-s=INFO]{border-top-color:#1D4ED8;background:linear-gradient(180deg,#eef4ff,#fff 60%)}
.card[data-s=NA]{border-top-color:#64748B}.card[data-s=NOTRUN]{border-top-color:#6D28D9}
.st{border-radius:999px;padding:2px 10px;font-size:13px;font-weight:bold;letter-spacing:.3px}
.PASS{background:#0C6B37;color:#fff}.FAIL{background:#C62828;color:#fff}.WARN{background:#F59E0B;color:#3b2500}.INFO{background:#1D4ED8;color:#fff}.NA{background:#64748B;color:#fff}.NOTRUN{background:#6D28D9;color:#fff}.EXC{background:#0E7490;color:#fff}.ALL{background:#1f2d27;color:#fff}
table{border-radius:12px;box-shadow:0 2px 12px rgba(0,0,0,.06)}
th,td{border:0;border-bottom:1px solid #e6ece8;padding:8px 10px}
th{background:#0C6B37;color:#fff;position:sticky;top:var(--nav-h,56px);z-index:2}th:after{color:#bfe3cc}
th.asc,th.desc{background:#064e2a}th.asc:after,th.desc:after{color:#FDE68A}
th.envth{background:#FEF3C7!important;color:#78350F}th.envth:after{color:#92400E}
tbody tr.row:nth-of-type(even){background:#f8faf9}tr.row:hover{background:#e6f5ec!important}
tr.r-FAIL{background:#FEF2F2!important;box-shadow:inset 5px 0 0 #C62828}tr.r-WARN{background:#FFFBEB!important;box-shadow:inset 5px 0 0 #F59E0B}
tr.cat td{background:#dceee3;color:#0C6B37}
.envcol{background:#FEF3C7!important;font-weight:bold}
pre{background:#0f1a14;color:#b8f5c8;border-radius:10px;border-left:4px solid #0f8a48}
.filters button{border-radius:999px;padding:6px 14px;font-weight:bold}
.filters .chip{background:#1D4ED8!important;color:#fff;border-color:#1D4ED8}
.wintg{margin-left:12px;font-size:13px;color:#475569;cursor:pointer;user-select:none}
.winlist{background:#fff;border-radius:10px;padding:8px 12px;border-left:4px solid #64748B}
ol.list li{background:#fff;border-radius:10px;padding:8px 12px;margin:6px 0;box-shadow:0 1px 6px rgba(0,0,0,.05);list-style-position:inside}
ol.list li.more{list-style:none;color:#0C6B37;font-weight:bold}
.fix{border-radius:8px;border-left-width:6px}
#p3 h4{background:#fff;border-radius:10px;padding:10px 14px;margin:16px 0 6px;box-shadow:0 1px 6px rgba(0,0,0,.05)}
@media (max-width:980px){.dash{grid-template-columns:1fr}.info{grid-template-columns:1fr 1fr}.sopgrid{grid-template-columns:repeat(12,minmax(0,1fr))}
 .cards,#scards{grid-template-columns:repeat(3,minmax(0,1fr))!important}.tw{overflow-x:auto}th{position:static}.verdict .vbig{font-size:30px}}
@page{size:A4;margin:12mm}
@media print{*{-webkit-print-color-adjust:exact;print-color-adjust:exact}
 body{background:#fff;font-size:12px}main{padding:0;max-width:none}
 .panel:before{content:attr(data-title);display:block;font-size:18px;font-weight:bold;color:#0C6B37;border-bottom:2px solid #0C6B37;margin:0 0 8px}
 #p6{page-break-after:auto}#p4 pre{max-height:none}
 .cards,#scards{display:grid!important;grid-template-columns:repeat(6,1fr)!important;gap:6px}.card{display:block!important;box-shadow:none;border:1px solid #ccd}.card .n{font-size:20px}
 .dash{grid-template-columns:1fr}.sopgrid{grid-template-columns:repeat(12,1fr)}.tile{box-shadow:none;border:1px solid #ccd}
 th{position:static}thead{display:table-header-group}tr,.sign,.tile,.verdict{break-inside:avoid}
 table{box-shadow:none;font-size:11px}.tw{overflow:visible}
 pre{background:#fff;color:#111;border:1px solid #999}.wintg{display:none}}
.fsec{margin:8px 0;padding:8px 12px;background:#f8faf9;border-radius:10px;border-left:4px solid #0C6B37}.fsec h5{margin:0 0 6px;font-size:14px;color:#0C6B37}
.fnote2{background:#FFFBEB;border-left:4px solid #F59E0B;padding:6px 10px;border-radius:8px;margin:4px 0}
#fcards{grid-template-columns:repeat(5,minmax(0,1fr))}#fcards .card.on,#scards .card.on{outline:3px solid #0C6B37}
@media print{nav,.filters,.card{display:none}.panel{display:block!important;page-break-after:always}tr.det{display:none}pre{max-height:none}}
</style>
H1
    echo "<title>上線前檢查報告 $(h_esc "$HOST") $(h_esc "$DATE")</title></head><body>"
    echo "<header><h1>伺服器上線前檢查報告</h1><div class=\"sub\">依公司伺服器上線前檢查表（Linux 欄）＋新機安裝 SOP｜檢查工具 v1.6.7</div></header>"
    echo '<nav><button data-p="p1" class="on">1 結論</button><button data-p="p2">2 勾選表</button><button data-p="p3">3 修正建議</button><button data-p="p4">4 指令紀錄</button><button data-p="p5">5 SOP STEP 01～23</button><button data-p="p6">6 FCB 強化</button></nav><main>'
    echo '<section id="p1" class="panel on" data-title="1 結論"><div class="info">'
    echo "<div><b>主機名</b>$(h_esc "$HOST")</div><div><b>IP</b>$(h_esc "${ip_now:--}")</div><div><b>機房</b>$(h_esc "${SITE_NAME:-未知（新網段請問網路組）}")</div>"
    echo "<div><b>環境</b>$( [[ $GOLIVE_ENV == UAT ]] && echo 測試（UAT） || echo 正式（PROD） )</div><div><b>OS</b>$(h_esc "$OS_NAME")</div><div><b>檢查時間</b>$(date '+%F %T')</div><div><b>執行帳號</b>$(h_esc "${SUDO_USER:-root}")</div></div>"
    echo '<div id="verdict"></div><div class="cards" id="cards"></div>'
    echo '<h3>要處理的項目（FAIL／WARN）　<a href="#" id="seeall" style="font-size:14px;font-weight:normal">看全部檢查項目 →</a></h3><ol class="list" id="todo"></ol>'
    echo '<p class="note">修正方法見「修正建議」分頁與 SOP；修完重跑一次，全部 PASS 或 N/A 後將本報告附於上線申請單送簽。INFO 為僅收集或需人工確認之項目。</p>'
    if [[ -s ${FIXLOG:-} ]]; then echo '<h3>本次自動設定紀錄（上面的結果是設定後再檢查的）</h3><pre style="white-space:pre-wrap;background:#f6f6f6;padding:10px;border:1px solid #ddd">'; h_esc "$(cat "$FIXLOG")"; echo '</pre>'; fi
    echo '<div class="sign"><div>檢查人：</div><div>日期：</div><div>主管簽核：</div><div>日期：</div></div></section>'
    echo '<section id="p2" class="panel" data-title="2 勾選表"><div class="filters" id="flt"></div><div class="tw"><table id="tb"><thead><tr><th data-k="n">#</th><th data-k="id">項次</th><th data-k="cat">檢查表區</th><th data-k="desc">檢查項目</th><th data-k="st">結果</th><th data-k="val">現行值</th><th data-k="exp">合格標準</th></tr></thead><tbody></tbody></table></div><p class="note">點欄位標題排序（再點反向）；點任一列展開該項的檢查指令與輸出。# 為固定編號，排序後不變。項次與公司檢查表相同（1 基本設定…7 其他）；「補充」為檢查表外的 SOP 項目。</p></section>'
    echo '<section id="p3" class="panel" data-title="3 修正建議"><div id="fixes"></div><p class="note">以下僅為建議（用 -F／選單 A 執行時，白名單項目已自動設定，紀錄見「結論」頁）。逐條確認不影響 AP、先備份設定檔再執行。</p></section>'
    echo '<section id="p4" class="panel" data-title="4 指令紀錄"><p class="note">檢查時實際執行的指令與輸出（SNMP community 已遮罩）。</p><pre id="rawshow"></pre></section>'
    echo "<section id=\"p5\" class=\"panel\" data-title=\"5 SOP STEP 01～23\"><p class=\"note\">逐步對照主機組「[SOP]新機安裝步驟」STEP 01～23，證明這台每一步有沒有做到。本機環境：<b>$( [[ $GOLIVE_ENV == UAT ]] && echo '測試機（UAT）→ 看「測試機要求」欄' || echo '正式機（PROD）→ 看「正式機要求」欄' )</b>。有對應檢查表項次的直接引用該項結果；檢查表沒有、SOP 有明確值的另外驗（不算進檢查表統計）。密碼不比對明文。</p>"
    echo '<div class="cards" id="scards"></div><div class="tw"><table id="stb"><thead><tr><th data-k="n">編號</th><th data-k="step">STEP</th><th data-k="do">SOP 要做什麼</th><th data-k="prod" class="c-prod">正式機要求</th><th data-k="uat" class="c-uat">測試機要求</th><th data-k="ref">對應檢查表</th><th data-k="st">結果</th><th data-k="val">本機情況</th></tr></thead><tbody></tbody></table></div><p class="note">點卡片篩選；點欄位標題排序（再點反向）；點任一列展開本機證據（指令與輸出）。編號 S01～S23 固定不變。「未跑」＝對應的檢查區這次沒勾選。</p></section>'
    echo '<section id="p6" class="panel" data-title="6 FCB 強化"><p class="note" id="fnote"></p><div class="cards" id="fcards"></div><div class="tw"><table id="ftb"><thead><tr><th data-k="n">編號</th><th data-k="id">FCB 項次</th><th data-k="cat">類別</th><th data-k="name">項目</th><th data-k="st">結果</th><th data-k="note">說明／例外</th></tr></thead><tbody></tbody></table></div><p class="note">點卡片篩選；點欄位標題排序（再點反向）；點任一列展開「① 怎麼檢查 ② 怎麼變更 ③ 怎麼驗證」。編號 F001 起依 FCB 報告順序，固定不變。例外：核准前一律算不合格；核准寫在 golive_site.conf 的 FCB_EXC_APPROVED（主機、OS 版本、簽核單號、核准人、到期日），且要通過本工具的另外驗證。</p></section></main>'
    echo "<table id=\"sopd\" data-env=\"${GOLIVE_ENV:-PROD}\">"
    for i in "${!S_STEP[@]}"; do
        echo "<tr><td>$(h_esc "${S_STEP[$i]}")</td><td>$(h_esc "${S_DO[$i]}")</td><td>$(h_esc "${S_PROD[$i]}")</td><td>$(h_esc "${S_UAT[$i]}")</td><td>$(h_esc "$(sed -E 's/:[^ ]*//g' <<<"${S_REF[$i]}")")</td><td>$(h_esc "${S_ST[$i]}")</td><td>$(h_esc "${S_VAL[$i]}")</td><td>$(h_esc "${S_EV[$i]}")</td></tr>"
    done
    echo '</table>'
    local _h1 _h2 _h3 _h4 _h5 _h6 _h7 _cs
    _cs=$(sha256sum "$SITE_CONF" 2>/dev/null | cut -c1-64)
    echo "<table id=\"fcbd\" data-src=\"$(h_esc "$FCB_SRC")\" data-os=\"$(h_esc "$OS_TYPE $OS_FULLVER")\" data-bad=\"$(h_esc "$FCB_APPR_BAD")\" data-sus=\"$(h_esc "$FCB_SUSPECT")\" data-conf=\"$_cs\">"
    for i in "${!F_ID[@]}"; do
        hv _h1 "${F_ID[$i]}"; hv _h2 "${F_ST[$i]}"; hv _h3 "${F_CAT[$i]}"; hv _h4 "${F_NAME[$i]}"; hv _h5 "${F_DESC[$i]}"; hv _h6 "${F_NOTE[$i]}"; hv _h7 "${F_EV[$i]}"
        echo "<tr><td>$_h1</td><td>$_h2</td><td>$_h3</td><td>$_h4</td><td>$_h5</td><td>$_h6</td><td>$_h7</td></tr>"
    done
    echo '</table><table id="fcbkb">'
    for i in "${!FCB_KB_ID[@]}"; do hv _h1 "${FCB_KB_ID[$i]}"; hv _h2 "${FCB_KB_HOW[$i]}"; hv _h3 "${FCB_KB_VER[$i]}"; echo "<tr><td>$_h1</td><td>$_h2</td><td>$_h3</td></tr>"; done
    echo "</table><span id=\"fcbrerun\" hidden>$(h_esc "$FCB_RERUN")</span>"
    if fcb_trusted "$GCB_REF"; then echo '<script type="application/json" id="gcbref">'; sed -e 's#</#<\\/#g' -e 's#<!--#\\u003c!--#g' "$GCB_REF"; echo '</script>'; fi
    echo '<ol id="cats">'
    for i in "${!MENU_NAME[@]}"; do echo "<li>$(h_esc "${MENU_NAME[$i]}")</li>"; done
    echo '</ol><table id="data">'
    for i in "${!R_ID[@]}"; do
        echo "<tr$( [[ ${R_ST[$i]} == NA && ${R_VAL[$i]} == "Windows 項目" ]] && echo ' data-win="1"')><td>$(h_esc "${R_ID[$i]}")</td><td>$(h_esc "${R_DESC[$i]}")</td><td>$(h_esc "${R_ST[$i]}")</td><td>$(h_esc "${R_VAL[$i]}")</td><td>$(h_esc "${R_EXP[$i]}")</td><td>$(h_esc "${R_FIX[$i]}")</td></tr>"
    done
    echo '</table><pre id="raw">'
    sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' "$RPT"
    echo '</pre>'
cat <<'H2'
<script>
(function(){
var $=function(s,r){return (r||document).querySelector(s)},$$=function(s,r){return Array.prototype.slice.call((r||document).querySelectorAll(s))};
var cats=$$('#cats li').map(function(l){return l.textContent});
var raw=$('#raw').textContent, out={}, cur=null;
raw.split('\n').forEach(function(L){var m=L.match(/^##(\d+\.\d+) /);if(m){cur=m[1];out[cur]=out[cur]||'';return}
 if(/^={10,}/.test(L)){cur=null;return} if(cur!==null)out[cur]+=L+'\n'});
var D=$$('#data tr').map(function(tr,i){var c=$$('td',tr).map(function(td){return td.textContent});
 var maj=parseInt(c[0],10);var st=c[2]==='PASS'||c[2]==='FAIL'||c[2]==='WARN'||c[2]==='INFO'?c[2]:'NA';
 return {n:i+1,id:c[0],cat:maj>0&&cats[maj-1]?maj+' '+cats[maj-1]:'0 環境',desc:c[1],st:st,val:c[3],exp:c[4],fix:c[5],out:out[c[0]]||'',win:tr.getAttribute('data-win')==='1'}});
var NWIN=D.filter(function(r){return r.win}).length,SHOWWIN=false,CF='';
var esc=function(s){var d=document.createElement('div');d.textContent=s==null?'':s;return d.innerHTML.replace(/"/g,'&quot;').replace(/'/g,'&#39;')};
var cnt={PASS:0,FAIL:0,WARN:0,INFO:0,NA:0};D.forEach(function(r){if(!r.win)cnt[r.st]++});
var lab={ALL:'全部項目',PASS:'合格',FAIL:'不合格',WARN:'注意',INFO:'資訊／人工',NA:'不適用'};cnt.ALL=D.length-NWIN;
$('#cards').innerHTML=['ALL','FAIL','WARN','PASS','INFO','NA'].map(function(k){return '<div class="card" data-s="'+k+'"><div class="n"><span class="st '+k+'">'+(k==='NA'?'N/A':k==='ALL'?'全部':k)+'</span> '+cnt[k]+'</div><div class="t">'+lab[k]+' ›</div></div>'}).join('');
$$('#cards .card').forEach(function(c){c.onclick=function(){drill(c.dataset.s,'')}});
var todo=D.filter(function(r){return r.st==='FAIL'||r.st==='WARN'});
$('#todo').innerHTML=todo.length?todo.slice(0,5).map(function(r){return '<li data-n="'+r.n+'"><span class="st '+r.st+'">'+r.st+'</span> 第 '+r.n+' 項｜'+esc(r.id+' '+r.desc)+'：'+esc(r.val)+' → '+esc(r.exp)+'</li>'}).join('')+(todo.length>5?'<li id="todomore" class="more">還有 '+(todo.length-5)+' 項，看全部（修正建議頁）→</li>':''):'<li>沒有</li>';
if($('#todomore'))$('#todomore').onclick=function(){show('p3');window.scrollTo(0,0)};
$$('#todo li[data-n]').forEach(function(li){li.onclick=function(){show('p2');CF='';setF('ALL');open(+li.dataset.n)}});
$('#fixes').innerHTML=todo.length?todo.map(function(r){return '<h4><span class="st '+r.st+'">'+r.st+'</span> 第 '+r.n+' 項｜'+esc(r.id+' '+r.desc)+'</h4><div>現行：'+esc(r.val)+'　→　應為：'+esc(r.exp)+'</div>'+(r.fix?'<div class="fix">'+esc(r.fix)+'</div>':'<div class="note">（無自動建議，請依 SOP 處理）</div>')}).join(''):'<p>沒有需要修正的項目。</p>';
$('#rawshow').textContent=raw;
$('#seeall').onclick=function(e){e.preventDefault();show('p2');CF='';setF('ALL')};
var F='ALL',sk='n',sd=1,opened={};
function renderFlt(){var c={ALL:0,PASS:0,FAIL:0,WARN:0,INFO:0,NA:0};D.forEach(function(r){if((SHOWWIN||!r.win)&&(!CF||r.cat===CF)){c[r.st]++;c.ALL++}});
 $('#flt').innerHTML=['ALL','FAIL','WARN','PASS','INFO','NA'].map(function(k){return '<button data-f="'+k+'" class="'+(F===k?'on':'')+'">'+(k==='ALL'?'全部':k==='NA'?'N/A':k)+' '+c[k]+'</button>'}).join('')+
 (CF?'<button class="chip" id="cfx">區：'+esc(CF)+' ✕</button>':'')+
 (NWIN?'<label class="wintg"><input type="checkbox" id="wintg"'+(SHOWWIN?' checked':'')+'> 顯示 Windows 專用項目（'+NWIN+' 項，Linux 不適用、不算進統計）</label>':'');
 $$('#flt button[data-f]').forEach(function(b){b.onclick=function(){setF(b.dataset.f)}});
 if($('#cfx'))$('#cfx').onclick=function(){CF='';draw()};
 if($('#wintg'))$('#wintg').onchange=function(){SHOWWIN=this.checked;draw()}}
function setF(f){F=f;draw()}
function key(r,k){if(k==='n')return r.n;if(k==='id'||k==='cat'){var p=(k==='id'?r.id:r.cat).split(/[. ]/);return parseInt(p[0],10)*1000+(parseInt(p[1],10)||0)}
 if(k==='st')return ['FAIL','WARN','INFO','NA','PASS'].indexOf(r.st);return (r[k]||'').toLowerCase()}
function draw(){renderFlt();var rows=D.filter(function(r){return (SHOWWIN||!r.win)&&(F==='ALL'||r.st===F)&&(!CF||r.cat===CF)}).sort(function(a,b){var x=key(a,sk),y=key(b,sk);return (x<y?-1:x>y?1:a.n-b.n)*sd});
 var h='',lastCat=null;rows.forEach(function(r){if(sk==='n'&&sd===1&&F==='ALL'&&r.cat!==lastCat){h+='<tr class="cat"><td colspan="7">'+esc(r.cat)+'</td></tr>';lastCat=r.cat}
  h+='<tr class="row r-'+r.st+'" data-n="'+r.n+'"><td>'+r.n+'</td><td>'+esc(r.id)+'</td><td>'+esc(r.cat)+'</td><td>'+esc(r.desc)+'</td><td><span class="st '+r.st+'">'+(r.st==='NA'?'N/A':r.st)+'</span></td><td>'+esc(r.val)+'</td><td>'+esc(r.exp)+'</td></tr>';
  if(opened[r.n])h+='<tr class="det"><td></td><td colspan="6"><b>檢查指令與輸出</b><pre>'+esc(r.out||'（本項無指令輸出）')+'</pre>'+(r.fix?'<b>修正建議</b><div class="fix">'+esc(r.fix)+'</div>':'')+'</td></tr>'});
 $('#tb tbody').innerHTML=h||'<tr><td colspan="7">沒有符合的項目</td></tr>';
 $$('#tb tr.row').forEach(function(tr){tr.onclick=function(){var n=+tr.dataset.n;opened[n]=!opened[n];draw()}});
 $$('#tb th').forEach(function(th){th.className=th.dataset.k===sk?(sd===1?'asc':'desc'):''})}
function open(n){opened[n]=true;draw();var t=$('#tb tr.row[data-n="'+n+'"]');if(t)t.scrollIntoView({block:'center'})}
$$('#tb th').forEach(function(th){th.onclick=function(){if(sk===th.dataset.k)sd=-sd;else{sk=th.dataset.k;sd=1}draw()}});
function show(p){$$('nav button').forEach(function(b){b.classList.toggle('on',b.dataset.p===p)});$$('.panel').forEach(function(s){s.classList.toggle('on',s.id===p)})}
$$('nav button').forEach(function(b){b.onclick=function(){show(b.dataset.p)}});
var S=$$('#sopd tr').map(function(tr,i){var c=$$('td',tr).map(function(td){return td.textContent});
 return {n:i+1,step:c[0],do:c[1],prod:c[2],uat:c[3],ref:c[4],st:c[5]||'NOTRUN',val:c[6],ev:c[7]}});
var env=$('#sopd').getAttribute('data-env')==='UAT'?'UAT':'PROD';
var sc={ALL:S.length,FAIL:0,WARN:0,PASS:0,INFO:0,NA:0,NOTRUN:0};S.forEach(function(r){sc[r.st]=(sc[r.st]||0)+1});
var slab={ALL:'全部',FAIL:'FAIL',WARN:'WARN',PASS:'PASS',INFO:'INFO',NA:'N/A',NOTRUN:'未跑'};
$('#scards').innerHTML=['ALL','FAIL','WARN','PASS','INFO','NA','NOTRUN'].filter(function(k){return k==='ALL'||sc[k]}).map(function(k){return '<div class="card" data-s="'+k+'"><div class="n"><span class="st '+k+'">'+slab[k]+'</span> '+sc[k]+'</div><div class="t">點我看明細</div></div>'}).join('');
var SF='ALL',ssk='n',ssd=1,sop={};
$$('#scards .card').forEach(function(c){c.onclick=function(){SF=c.dataset.s;sdraw()}});
function smark(){$$('#scards .card').forEach(function(c){c.classList.toggle('on',c.dataset.s===SF)})}
function skey(r,k){if(k==='n')return r.n;if(k==='step')return parseInt(r.step,10);if(k==='st')return ['FAIL','WARN','NOTRUN','INFO','NA','PASS'].indexOf(r.st);return (r[k]||'').toLowerCase()}
function sdraw(){smark();var rows=S.filter(function(r){return SF==='ALL'||r.st===SF}).sort(function(a,b){var x=skey(a,ssk),y=skey(b,ssk);return (x<y?-1:x>y?1:a.n-b.n)*ssd});
 var h='';rows.forEach(function(r){var ec=env==='UAT'?4:3;
  h+='<tr class="row r-'+r.st+'" data-n="'+r.n+'"><td>S'+('0'+r.n).slice(-2)+'</td><td>STEP '+esc(r.step)+'</td><td>'+esc(r.do)+'</td><td'+(ec===3?' class="envcol"':'')+'>'+esc(r.prod)+'</td><td'+(ec===4?' class="envcol"':'')+'>'+esc(r.uat)+'</td><td>'+esc(r.ref||'檢查表沒有')+'</td><td><span class="st '+r.st+'">'+slab[r.st]+'</span></td><td>'+esc(r.val)+'</td></tr>';
  if(sop[r.n]){var ev=r.ev?'<b>本步驟另外驗的指令與輸出</b><pre>'+esc(r.ev)+'</pre>':'';
   (r.ref?r.ref.split(' '):[]).forEach(function(id){ev+='<b>檢查表 '+esc(id)+' 的指令與輸出</b><pre>'+esc(out[id]||'（無指令輸出，或這次沒執行該區）')+'</pre>'});
   h+='<tr class="det"><td></td><td colspan="7">'+(ev||'<span class="note">本步驟不檢查</span>')+'</td></tr>'}});
 $('#stb tbody').innerHTML=h||'<tr><td colspan="8">沒有符合的項目</td></tr>';
 $$('#stb tr.row').forEach(function(tr){tr.onclick=function(){var n=+tr.dataset.n;sop[n]=!sop[n];sdraw()}});
 $$('#stb th').forEach(function(th){th.className=(th.dataset.k==='prod'?'c-prod':th.dataset.k==='uat'?'c-uat':'')+(th.dataset.k===(env==='UAT'?'uat':'prod')?' envth':'')+(th.dataset.k===ssk?(ssd===1?' asc':' desc'):'')})}
$$('#stb th').forEach(function(th){th.onclick=function(){if(ssk===th.dataset.k)ssd=-ssd;else{ssk=th.dataset.k;ssd=1}sdraw()}});
sdraw();
var COL={FAIL:'#C62828',WARN:'#F59E0B',PASS:'#0C6B37',INFO:'#1D4ED8',NA:'#64748B',NOTRUN:'#6D28D9'},TXT={WARN:'#3b2500'};
var SYM={FAIL:'✕',WARN:'!',PASS:'✓',INFO:'i',NA:'–',NOTRUN:'?'};
var LAB2={FAIL:'不合格',WARN:'注意',PASS:'合格',INFO:'待人工確認',NA:'不適用',NOTRUN:'未跑'};
function drill(st,cat){show('p2');CF=cat||'';F=st||'ALL';draw();window.scrollTo(0,0)}
var inf={};$$('.info div').forEach(function(d){var b=$('b',d);if(b)inf[b.textContent]=d.textContent.slice(b.textContent.length)});
var hb=document.createElement('div');hb.className='hbadges';
hb.innerHTML='<span class="hb env-'+env+'">'+(env==='UAT'?'測試機 UAT':'正式機 PROD')+'</span>'+['主機名','IP','機房','檢查時間'].map(function(k){return inf[k]?'<span class="hb"><small>'+k+'</small>'+esc(inf[k])+'</span>':''}).join('');
$('header').appendChild(hb);
var bad=cnt.FAIL+sc.FAIL,warn=cnt.WARN+sc.WARN+sc.NOTRUN,lv=bad?'ng':warn?'warn':'ok';
$('#verdict').innerHTML='<div class="verdict v-'+lv+'"><div class="vbig">'+(bad?'不可上線':warn?'需確認後上線':'可以上線')+'</div><div class="vsub"><span data-go="chk">檢查表：FAIL '+cnt.FAIL+'｜WARN '+cnt.WARN+'｜待人工確認 '+cnt.INFO+' ›</span><span data-go="sop">SOP 23 步：FAIL '+sc.FAIL+'｜WARN '+sc.WARN+(sc.NOTRUN?'｜未跑 '+sc.NOTRUN:'')+' ›</span></div></div>';
$('#verdict [data-go=chk]').onclick=function(){drill(cnt.FAIL?'FAIL':cnt.WARN?'WARN':'ALL','')};
$('#verdict [data-go=sop]').onclick=function(){show('p5');SF=sc.FAIL?'FAIL':'ALL';sdraw();window.scrollTo(0,0)};
var DS=['FAIL','WARN','PASS'],dt=0;DS.forEach(function(k){dt+=cnt[k]});
var den=cnt.PASS+cnt.FAIL+cnt.WARN,rate=den?Math.round(cnt.PASS/den*100):null;
var a0=0,arcs='';function pt(a){return (90+70*Math.sin(a)).toFixed(2)+' '+(90-70*Math.cos(a)).toFixed(2)}
DS.forEach(function(k){if(!cnt[k])return;var a1=a0+cnt[k]/dt*2*Math.PI,t='<title>'+LAB2[k]+' '+cnt[k]+' 項（點我看明細）</title>';
 arcs+=(cnt[k]===dt?'<circle r="70" cx="90" cy="90" fill="none" stroke="'+COL[k]+'" stroke-width="26" data-s="'+k+'">'+t+'</circle>':'<path d="M '+pt(a0)+' A 70 70 0 '+(a1-a0>Math.PI?1:0)+' 1 '+pt(a1)+'" fill="none" stroke="'+COL[k]+'" stroke-width="26" data-s="'+k+'">'+t+'</path>');a0=a1});
var rc=lv==='ng'?COL.FAIL:lv==='warn'?'#B45309':COL.PASS;
var donut='<svg class="donut" width="180" height="180" viewBox="0 0 180 180">'+(dt?arcs:'<circle r="70" cx="90" cy="90" fill="none" stroke="#e2e8f0" stroke-width="26"/>')+'<text x="90" y="88" text-anchor="middle" font-size="34" font-weight="bold" fill="'+(rate===null?'#64748B':rc)+'">'+(rate===null?'—':rate+'%')+'</text><text x="90" y="110" text-anchor="middle" font-size="11.5" fill="#475569">自動檢核通過率</text></svg>';
var dnote='<div class="dnote">＝合格 ÷（合格＋不合格＋注意），圓環只畫這三種<br>待人工確認 '+cnt.INFO+' 項、不適用 '+cnt.NA+' 項不算進去'+(NWIN?'<br>另已排除 Windows 專用 '+NWIN+' 項':'')+'</div>';
var G={},GO=[];D.forEach(function(r){if(r.win)return;if(!G[r.cat]){G[r.cat]={};GO.push(r.cat)}G[r.cat][r.st]=(G[r.cat][r.st]||0)+1});
var BS=['FAIL','WARN','PASS','INFO','NA'];
var bars=GO.map(function(g){var t=0;BS.forEach(function(k){t+=G[g][k]||0});var p=G[g].PASS||0,dn=p+(G[g].FAIL||0)+(G[g].WARN||0);
 return '<div class="br"><div class="lbl" data-cat="'+esc(g)+'" title="看這區全部">'+esc(g)+'</div><div class="trk">'+BS.map(function(k){var v=G[g][k]||0,w=v/t*100;return v?'<div data-s="'+k+'" data-cat="'+esc(g)+'" style="width:'+w+'%;background:'+COL[k]+';color:'+(TXT[k]||'#fff')+'" title="'+esc(g)+'｜'+LAB2[k]+' '+v+' 項">'+(w>=8?SYM[k]+' '+v:'')+'</div>':''}).join('')+'</div><div class="pct'+(dn?'':' muted')+'">'+(dn?Math.round(p/dn*100)+'%':G[g].INFO?'待人工':'不適用')+'</div></div>'}).join('');
var sg=S.map(function(r){return '<div data-n="'+r.n+'" class="g-'+r.st+'" style="background:'+COL[r.st]+';color:'+(TXT[r.st]||'#fff')+'" title="S'+('0'+r.n).slice(-2)+' STEP '+esc(r.step)+' '+esc(r.do)+'：'+LAB2[r.st]+'"><b>'+esc(r.step)+'</b><i>'+SYM[r.st]+'</i></div>'}).join('');
var dash=document.createElement('div');dash.className='dash';
dash.innerHTML='<div class="tile"><h3>整體結果</h3>'+donut+dnote+'</div><div class="tile"><h3>各檢查區（點色塊看明細，點區名看整區）</h3><div class="bars">'+bars+'</div>'+(S.length?'<h3 class="sgh">SOP 新機安裝 STEP 01～23（點格子看該步證據）</h3><div class="sopgrid">'+sg+'</div><div class="sleg">'+['FAIL','WARN','NOTRUN','PASS','INFO','NA'].filter(function(k){return sc[k]}).map(function(k){return '<span><i style="background:'+COL[k]+';color:'+(TXT[k]||'#fff')+'">'+SYM[k]+'</i>'+LAB2[k]+' '+sc[k]+'</span>'}).join('')+'</div>':'')+'</div>';
var vd=$('#verdict'),cds=$('#cards');vd.parentNode.insertBefore(cds,vd.nextSibling);var tl=$('#todo');tl.parentNode.insertBefore(dash,tl.nextSibling);
$$('.info div').forEach(function(d){var b=$('b',d);if(b&&/^(主機名|IP|機房|檢查時間|環境)$/.test(b.textContent))d.style.display='none'});
$$('svg [data-s]',dash).forEach(function(e){e.style.cursor='pointer';e.onclick=function(){drill(e.getAttribute('data-s'),'')}});
$$('.trk div',dash).forEach(function(e){e.onclick=function(){drill(e.dataset.s,e.dataset.cat)}});
$$('.lbl',dash).forEach(function(e){e.onclick=function(){drill('ALL',e.dataset.cat)}});
$$('.sopgrid div',dash).forEach(function(e){e.onclick=function(){var n=+e.dataset.n;show('p5');SF='ALL';sop[n]=true;sdraw();var tr=$('#stb tr.row[data-n="'+n+'"]');if(tr)tr.scrollIntoView({block:'center'})}});
if(NWIN){var wn=document.createElement('p');wn.className='note winlist';
 wn.textContent='已隱藏 Windows 專用項次（公司檢查表 Linux 欄為 N/A，不算進統計）：'+D.filter(function(r){return r.win}).map(function(r){return r.id}).join('、')+'，共 '+NWIN+' 項。勾選上方「顯示 Windows 專用項目」可列出。';
 $('#p2').appendChild(wn);
 var cn=document.createElement('p');cn.className='note';cn.textContent='以上數字已排除 Windows 專用 '+NWIN+' 項（Linux 不適用，項次見勾選表下方）。';cds.parentNode.insertBefore(cn,cds.nextSibling)}
function navh(){document.documentElement.style.setProperty('--nav-h',$('nav').offsetHeight+'px')}navh();window.addEventListener('resize',navh);
var FR=$$('#fcbd tr').map(function(tr,i){var c=$$('td',tr).map(function(td){return td.textContent});return {n:i+1,id:c[0],st:c[1],cat:c[2],name:c[3],desc:c[4],note:c[5],ev:c[6]}});
var KB={};$$('#fcbkb tr').forEach(function(tr){var c=$$('td',tr).map(function(td){return td.textContent});KB[c[0]]={how:c[1],ver:c[2]}});
var GR=null;try{var gj=$('#gcbref');if(gj)GR=JSON.parse(gj.textContent)}catch(e){GR=null}
if(!(GR&&GR.items&&typeof GR.items==='object'&&typeof GR.sha256==='string'&&typeof GR.src==='string'))GR=null;
var fd=$('#fcbd'),fsrc=fd.getAttribute('data-src'),fos=fd.getAttribute('data-os'),fbad=fd.getAttribute('data-bad'),fconf=fd.getAttribute('data-conf')||'',fsus=fd.getAttribute('data-sus')||'',rerun=$('#fcbrerun').textContent;
var FL={ALL:'全部',FAIL:'不合格',EXC:'例外已核准',WARN:'無法辨識',PASS:'合格'};
var fc={ALL:FR.length,FAIL:0,EXC:0,WARN:0,PASS:0};FR.forEach(function(r){fc[r.st]=(fc[r.st]||0)+1});
$('#fnote').innerHTML=FR.length?'FCB 報告：<b>'+esc(fsrc)+'</b>｜本機 '+esc(fos)+'｜共 '+FR.length+' 項'+(fc.EXC?'<br><b>生效例外 '+fc.EXC+' 項：'+esc(FR.filter(function(r){return r.st==='EXC'}).map(function(r){return r.id+'：'+r.note.replace(/；另驗.*$/,'')}).join('、'))+'</b>':'')+(fsus?'<br><b style="color:#B45309">略過的 FCB 報告：'+esc(fsus)+'</b>':'')+(fconf?'<br>golive_site.conf SHA256：'+esc(fconf):'')+(fbad?'｜<b style="color:#C62828">核准清單有問題，未採用：'+esc(fbad)+'</b>':'')+'<br>'+(GR?'官方參考：'+esc(GR.src)+'（SHA256 '+esc(GR.sha256.slice(0,12))+'…）':'本機沒有官方參考檔 gcb_ref_rhel9.json，展開只看得到 FCB 報告內容；怎麼改請查 TWGCB-01-012 說明文件同一個項次')+(/^rhel 9/i.test(fos)||!/^(rhel|rocky|almalinux|centos|ol)/i.test(fos)?'':'｜<b style="color:#B45309">本機不是 RHEL 9，官方基準是 RHEL 9 版，指令路徑可能不同，先在測試機驗證</b>'):'這次沒有 FCB 結果（沒跑第 2 區，或找不到 FCB 報告，見勾選表 2.8）。';
$('#fcards').innerHTML=FR.length?['ALL','FAIL','EXC','WARN','PASS'].filter(function(k){return k==='ALL'||fc[k]}).map(function(k){return '<div class="card" data-s="'+(k==='EXC'?'NOTRUN':k)+'" data-f="'+k+'"><div class="n"><span class="st '+k+'">'+FL[k]+'</span> '+fc[k]+'</div><div class="t">'+(k==='ALL'?'點卡片篩選':'')+' ›</div></div>'}).join(''):'';
var FF='ALL',fsk='n',fsd=1,fop={};
$$('#fcards .card').forEach(function(c){c.onclick=function(){FF=c.dataset.f;fdraw()}});
function fkey(r,k){if(k==='n')return r.n;if(k==='st')return ['FAIL','WARN','EXC','PASS'].indexOf(r.st);return (r[k]||'').toLowerCase()}
function fdet(r){var g=GR&&GR.items[r.id];if(!(g&&g.length>=6))g=null;var kb=KB[r.id],h='';
 h+='<div class="fsec"><h5>① 怎麼檢查</h5><div>FCB 報告這一行：'+esc(r.id+'；'+r.cat+'；'+r.name)+(r.desc?'；'+esc(r.desc):'')+'</div>'+(g?'<div><b>官方說明（TWGCB 第 '+esc(g[5])+' 項）</b><pre>'+esc(g[2])+'</pre></div>':'')+(r.ev?'<div><b>本機 FCB 檢查腳本（/opt/fcb，前 40 行）</b><pre>'+esc(r.ev)+'</pre></div>':'')+'</div>';
 h+='<div class="fsec"><h5>② 怎麼變更</h5>'+(g?'<pre>'+esc(g[3])+'</pre><div>GCB 設定值：<b>'+esc(g[4])+'</b></div>':kb?'<pre>'+esc(kb.how)+'</pre>':'<div class="note">官方 TWGCB 文件沒有這一項（或本機沒有參考檔），請依 Word SOP「FCB 強化檢核」章處理。</div>')+'<div class="note">先在測試機做、先備份設定檔；SSH、PAM、開機（GRUB）相關的改動要留一個已登入的 root 視窗，避免把自己鎖在外面。離線主機用本機 Satellite repo 安裝套件。</div></div>';
 h+='<div class="fsec"><h5>③ 怎麼驗證</h5><pre>'+esc((kb?kb.ver+'\n':'')+'重跑 FCB：'+rerun+'\n看 '+(fsrc||'/tmp/FCB_<主機>_<IP>.txt')+' 裡 '+r.id+' 變成 Compliant，最後重跑本工具，2.8 與這一頁都要是合格')+'</pre></div>';
 if(r.note)h='<div class="fnote2">'+esc(r.note)+'</div>'+h;return h}
function fdraw(){$$('#fcards .card').forEach(function(c){c.classList.toggle('on',c.dataset.f===FF)});
 var rows=FR.filter(function(r){return FF==='ALL'||r.st===FF}).sort(function(a,b){var x=fkey(a,fsk),y=fkey(b,fsk);return (x<y?-1:x>y?1:a.n-b.n)*fsd}),h='';
 rows.forEach(function(r){h+='<tr class="row r-'+r.st+'" data-n="'+r.n+'"><td>F'+('00'+r.n).slice(-3)+'</td><td>'+esc(r.id)+'</td><td>'+esc(r.cat)+'</td><td>'+esc(r.name)+'</td><td><span class="st '+r.st+'">'+FL[r.st]+'</span></td><td>'+esc(r.note)+'</td></tr>';
  if(fop[r.n])h+='<tr class="det"><td></td><td colspan="5">'+fdet(r)+'</td></tr>'});
 $('#ftb tbody').innerHTML=h||'<tr><td colspan="6">沒有符合的項目</td></tr>';
 $$('#ftb tr.row').forEach(function(tr){tr.onclick=function(){var n=+tr.dataset.n;fop[n]=!fop[n];fdraw()}});
 $$('#ftb th').forEach(function(th){th.className=th.dataset.k===fsk?(fsd===1?'asc':'desc'):''})}
$$('#ftb th').forEach(function(th){th.onclick=function(){if(fsk===th.dataset.k)fsd=-fsd;else{fsk=th.dataset.k;fsd=1}fdraw()}});
fdraw();
if(FR.length){var fs=document.createElement('span');fs.textContent='FCB 強化 '+FR.length+' 項：不合格 '+fc.FAIL+'｜例外已核准 '+fc.EXC+' ›';
 fs.onclick=function(){show('p6');FF=fc.FAIL?'FAIL':'ALL';fdraw();window.scrollTo(0,0)};$('#verdict .vsub').appendChild(fs)}
window.addEventListener('beforeprint',function(){CF='';F='ALL';draw();SF='ALL';sdraw();if(typeof fdraw==='function'){FF='ALL';fdraw()}});
setF('ALL');
})();
</script></body></html>
H2
} > "$HTML"
}

# ============================================================
# SOP STEP 01～23 對照（v1.6.5）：主機組「[SOP]新機安裝步驟」每一步這台有沒有做到
#   有對應檢查表項次的 → 直接引用該項結果（取最差的）；檢查表沒有、但 SOP 有明確值的 → 這裡另外驗
#   這裡的新驗證只出現在 SOP 分頁，不算進檢查表統計（使用者規則：檢查表沒有的不混進去）
#   密碼一律不比對明文，只看「有沒有設」
# ============================================================
declare -a S_STEP S_DO S_PROD S_UAT S_REF S_ST S_VAL S_EV
st_rank() { case $1 in FAIL) echo 5;; WARN) echo 4;; PASS) echo 3;; INFO) echo 2;; NA) echo 1;; *) echo 0;; esac; }
sop_run() {   # 每個參數＝一個指令，回傳「$ 指令」＋輸出
    local c; for c in "$@"; do echo "\$ $c"; ( eval "$c" ) 2>&1 | head -40; done
}
sop_pkgs() {   # RHEL：用 --whatprovides（RHEL 9 起 dstat 由 pcp-system-tools 提供）；回傳缺的
    local p miss=""
    for p in "$@"; do
        rpm -q --whatprovides "$p" >/dev/null 2>&1 || command -v "$p" >/dev/null 2>&1 || miss+="$p "
    done
    echo "$miss"
}
# sop_add STEP 做什麼 正式機要求 測試機要求 "對應項次" [本步新驗證結果 本步結果說明 本步證據]
sop_add() {
    local refs=$5 st=${6:-} val=${7:-} ev=${8:-} r i best=0 rk hit=0 rv="" miss="" one
    for r in $refs; do   # 「項次」或「項次:說明關鍵字」（同項次有多個結果時只取相關那個）
        one=0
        for i in "${!R_ID[@]}"; do
            [[ ${R_ID[$i]} == "${r%%:*}" ]] || continue
            [[ $r != *:* || ${R_DESC[$i]} == *"${r#*:}"* ]] || continue
            hit=1; one=1; rk=$(st_rank "${R_ST[$i]}")
            (( rk > best )) && best=$rk
            rv+="${R_ID[$i]} ${R_DESC[$i]}：${R_ST[$i]}；"
        done
        (( one )) || miss+="${r%%:*} "
    done
    local manual=0; [[ $st == MANUAL ]] && { manual=1; st=INFO; }   # MANUAL＝要人工確認：最多只能 INFO，不讓別項的 PASS 蓋掉
    if [[ -n $st ]]; then rk=$(st_rank "$st"); (( rk > best )) && best=$rk; fi
    local fin
    case $best in 5) fin=FAIL;; 4) fin=WARN;; 3) fin=PASS;; 2) fin=INFO;; 1) fin=NA;; *) fin=NOTRUN;; esac
    miss=${miss% }
    (( manual )) && [[ $fin == PASS ]] && fin=INFO
    [[ -n $miss && ( $fin == PASS || $fin == INFO || $fin == NA ) ]] && fin=NOTRUN   # 有對應區沒跑，不能給綠燈
    [[ -n $refs && $hit == 0 && -z $st ]] && val="對應區這次沒勾選執行（$miss）"
    [[ -n $miss && ( $hit == 1 || -n $st ) ]] && val+="（對應區 $miss 這次沒執行）"
    S_STEP+=("$1"); S_DO+=("$2"); S_PROD+=("$3"); S_UAT+=("$4"); S_REF+=("$refs"); S_ST+=("$fin")
    rv=${rv%；}; S_VAL+=("$val${val:+${rv:+；}}$rv"); S_EV+=("$ev")
}
chk_sop() {
    S_STEP=(); S_DO=(); S_PROD=(); S_UAT=(); S_REF=(); S_ST=(); S_VAL=(); S_EV=()
    local same="同正式機" st val ev x m
    # STEP 01 另驗 /etc/hosts 有一筆「本機IP 短主機名 短主機名.網域」（使用者 2026-12-02 要求，範例格式：IP  SVR01  SVR01.<DNS_SEARCH>）
    local hn_s hn_f ips hip=""
    hn_s=$(hostname -s 2>/dev/null); hn_f="$hn_s${DNS_SEARCH:+.$DNS_SEARCH}"
    ips=$(ip -4 -o addr 2>/dev/null | awk '$2!="lo"{split($4,a,"/");print a[1]}' | xargs)
    for x in $ips; do   # 同一行要同時有短名與完整名（不分大小寫，# 之後不算）
        awk -v ip="$x" -v s="${hn_s,,}" -v f="${hn_f,,}" '$1==ip{a=0;b=0;for(i=2;i<=NF;i++){h=tolower($i); if(h ~ /^#/) break; if(h==s) a=1; if(h==f) b=1} if(a&&b) ok=1} END{exit !ok}' /etc/hosts 2>/dev/null && hip+="$x "
    done
    if [[ -n $hip ]]; then st=PASS; val="/etc/hosts 有：${hip% } $hn_s $hn_f"
    else st=FAIL; val="/etc/hosts 沒有「${ips%% *} $hn_s $hn_f」這一筆"; fi
    sop_add 01 "設定主機名稱（hostnamectl --static）；/etc/hosts 加一筆「IP 主機名 主機名.網域」" "設成規劃的主機名；/etc/hosts 有本機 IP＋短名＋完整名" "$same" "1.2" \
        "$st" "$val" "$(sop_run "hostnamectl --static" "timeout 5 hostname -f" "ip -4 -br addr" "grep -v '^\s*#' /etc/hosts")"
    sop_add 02 "網路確認；設定 root、系統帳號密碼" "root、系統帳號都有密碼" "$same" "1.5" \
        "$(x=$(passwd -S "$SYS_ACCOUNT" 2>/dev/null | awk '{print $2}'); [[ $x == P || $x == PS ]] && echo PASS || echo FAIL)" \
        "系統帳號密碼狀態：$(x=$(passwd -S "$SYS_ACCOUNT" 2>/dev/null | awk '{print $2}'); echo "${x:-沒有此帳號}")" \
        "$(sop_run "passwd -S root" "passwd -S ${SYS_ACCOUNT@Q}")"
    sop_add 03 "SSH 設定（sshd_config）" "停用弱加密（SOP 未寫改哪一行，以檢查表 3.1 為準）" "$same" "3.1"
    sop_add 04 "掛載安裝光碟" "安裝過程動作，不留設定，不檢查" "$same" "" NA "不檢查（安裝過程動作）" ""
    if [[ $OS_FAMILY == rhel ]]; then
        ev=$(sop_run "timeout 20 dnf -q -C repolist 2>/dev/null || timeout 20 yum -q -C repolist" "ls /etc/yum.repos.d/")
        val="只列出（Satellite 註冊後改用 Satellite repo，見 STEP 21）"
        sop_add 05 "建立 BaseOS repo（光碟）" "只列出、不判對錯" "$same" "" INFO "$val" "$ev"
        sop_add 06 "建立 AppStream repo（光碟）" "只列出、不判對錯" "$same" "" INFO "$val" "$ev"
        sop_add 07 "驗證 repo（dnf repolist）" "只列出、不判對錯" "$same" "" INFO "$val" "$ev"
        m=$(sop_pkgs net-tools chrony ftp telnet unzip net-snmp net-snmp-utils audispd-plugins sysstat bind-utils yum-utils sos)
        sop_add 08 "安裝套件（net-tools chrony ftp telnet unzip net-snmp(-utils) audispd-plugins sysstat bind-utils yum-utils sos）" "全部已裝" "$same" "1.11 1.20" \
            "$([[ -z $m ]] && echo PASS || echo FAIL)" "STEP 08 套件：${m:+缺 }${m:-全部已裝}" \
            "$(sop_run "rpm -q --whatprovides net-tools chrony ftp telnet unzip net-snmp net-snmp-utils audispd-plugins sysstat bind-utils yum-utils sos")"
    else
        for x in 05 06 07; do sop_add $x "建立／驗證光碟 repo（RHEL 步驟）" "RHEL 才適用" "$same" "" NA "Debian 系不適用" ""; done
        sop_add 08 "安裝套件" "全部已裝" "$same" "1.11 1.20"
    fi
    sop_add 09 "DNS（90-dns-none.conf、resolv.conf）" "依機房 DNS＋search" "$same" "1.3:DNS"
    sop_add 10 "Chrony 校時、時區 Asia/Taipei、maxdistance" "指向機房 NTP、時區台北" "$same" "2.6"
    sop_add 11 "SNMP（加 community、停 public）" "有公司 community、無 public" "$same" "1.10 3.4"
    sop_add 12 "停用 firewalld" "停用" "$same" "1.8:防火牆"
    sop_add 13 "GRUB 設定" "SOP 只寫 vi，未寫改什麼，不檢查" "$same" "" NA "不檢查（SOP 未寫內容）" ""
    st=PASS; svc_active postfix && st=FAIL
    sop_add 14 "停 postfix、SELinux 改 disabled" "SELinux disabled、postfix 停" "$same" "1.8:SELinux" "$st" \
        "postfix：$(systemctl is-active postfix 2>/dev/null || true)" "$(sop_run "systemctl is-active postfix" "command -v getenforce >/dev/null && getenforce" "grep -E '^SELINUX=' /etc/selinux/config")"
    x=$(getent shadow "$SYS_ACCOUNT" 2>/dev/null | cut -d: -f5)
    if ! id "$SYS_ACCOUNT" >/dev/null 2>&1; then st=FAIL; val="沒有系統帳號"
    elif [[ -z $(getent shadow "$SYS_ACCOUNT" 2>/dev/null) ]]; then st=WARN; val="系統帳號在，但讀不到 shadow（非本機帳號？）請人工確認不過期"
    elif [[ $x == 99999 || $x == -1 || -z $x ]]; then
        if [[ $GOLIVE_ENV == UAT ]]; then st=PASS; val="系統帳號在、密碼不過期（最長天數 ${x:-不限}）"
        else st=MANUAL; val="系統帳號在、密碼不過期（最長天數 ${x:-不限}）；固定密碼請人工確認"; fi
    else st=FAIL; val="系統帳號密碼最長天數 $x（應 99999）"; fi
    sop_add 15 "建立系統帳號、設固定密碼、chage -M 99999" "帳號在＋不過期；【要改成公司固定密碼】（工具不比對明文，人工確認）；不可 sudo" "帳號在＋不過期；【不改密碼】；可 sudo" "1.17" \
        "$st" "$val" "$(sop_run "id ${SYS_ACCOUNT@Q}" "chage -l ${SYS_ACCOUNT@Q}")"
    sop_add 16 "SUID shell" "存在且有 SUID" "$same" "1.18"
    local pmax pmin plen; pmax=$(awk '$1=="PASS_MAX_DAYS"{v=$2} END{print v}' /etc/login.defs 2>/dev/null)
    pmin=$(awk '$1=="PASS_MIN_DAYS"{v=$2} END{print v}' /etc/login.defs 2>/dev/null); plen=$(awk '$1=="PASS_MIN_LEN"{v=$2} END{print v}' /etc/login.defs 2>/dev/null)
    st=PASS; [[ ${pmax:-99999} =~ ^[0-9]+$ && ${pmax:-99999} -le 90 && ${pmax:-0} -ge 1 && ${pmin:-0} =~ ^[0-9]+$ && ${pmin:-0} -ge 1 && ${plen:-0} =~ ^[0-9]+$ && ${plen:-0} -ge 8 ]] || st=FAIL
    sop_add 17 "密碼原則（login.defs）" "最長 90 天、最短 1 天、長度 8 以上" "$same" "2.1" "$st" \
        "最長 ${pmax:-未設}／最短 ${pmin:-未設}／長度 ${plen:-未設}" "$(sop_run "grep -E '^PASS_(MAX_DAYS|MIN_DAYS|MIN_LEN)' /etc/login.defs")"
    if command -v authselect >/dev/null; then
        x=$(authselect current 2>/dev/null); m=""
        grep -qi 'sssd' <<<"$x" || m+="sssd "
        for ev in with-faillock without-nullok with-pwhistory with-sudo; do grep -qw -- "$ev" <<<"$x" || m+="$ev "; done
        sop_add 18 "authselect：sssd＋with-faillock、without-nullok、with-pwhistory、with-sudo" "全部啟用" "$same" "" \
            "$([[ -z $m ]] && echo PASS || echo FAIL)" "${m:+缺 }${m:-全部已啟用}" "$(sop_run "authselect current")"
    elif [[ $OS_FAMILY == rhel ]]; then
        sop_add 18 "authselect 設定" "全部啟用" "$same" "" FAIL "沒有 authselect 指令" ""
    else sop_add 18 "authselect 設定（RHEL 步驟）" "RHEL 才適用" "$same" "" NA "Debian 系不適用" ""; fi
    sop_add 19 "audit／rsyslog／faillock／pwquality" "auditd 執行中（SOP 只寫 vi，未寫內容）" "$same" "2.2:auditd"
    x=$(cat "$BASHRC" /etc/profile /etc/profile.d/*.sh 2>/dev/null | grep -vE '^\s*#'); m=""
    grep -Eq '^\s*(export\s+)?HISTSIZE=.?5000.?(\s|;|$)' <<<"$x" || m+="HISTSIZE=5000 "
    grep -Eq '^\s*(export\s+)?HISTFILESIZE=.?5000.?(\s|;|$)' <<<"$x" || m+="HISTFILESIZE=5000 "
    grep -Eq '^\s*(export\s+)?HISTTIMEFORMAT=' <<<"$x" || m+="HISTTIMEFORMAT "
    sop_add 20 "指令歷史（HISTSIZE、HISTFILESIZE=5000、HISTTIMEFORMAT）" "三個都設" "$same" "2.2:指令歷史" \
        "$([[ -z $m ]] && echo PASS || echo FAIL)" "${m:+缺 }${m:-三個都有}" "$(sop_run "grep -hE 'HIST(SIZE|FILESIZE|TIMEFORMAT)' $BASHRC /etc/profile /etc/profile.d/*.sh")"
    sop_add 21 "Satellite 註冊" "已註冊" "$same" "1.16"
    sop_add 22 "FCB 掃描＋排程" "排程在、報告無 Non-Compliant" "$same" "2.7 2.8"
    if [[ $OS_FAMILY == rhel ]]; then
        m=$(sop_pkgs sysstat dstat sos yum-utils)
        sop_add 23 "補裝 sysstat dstat sos yum-utils" "全部已裝" "$same" "1.20" \
            "$([[ -z $m ]] && echo PASS || echo FAIL)" "STEP 23 套件：${m:+缺 }${m:-全部已裝}" "$(sop_run "rpm -q --whatprovides sysstat dstat sos yum-utils" "command -v dstat")"
    else sop_add 23 "補裝套件" "全部已裝" "$same" "1.20"; fi
    # 文字報告＋終端機摘要
    local i c_f=0 c_w=0 c_p=0
    { echo; echo "==================== SOP STEP 01～23 對照（環境：$( [[ $GOLIVE_ENV == UAT ]] && echo 測試機，看「測試機要求」 || echo 正式機，看「正式機要求」 )）===================="
      for i in "${!S_STEP[@]}"; do
          printf "\n##S%s %s\n結果：%s｜對應檢查表：%s\n正式機：%s\n測試機：%s\n本機：%s\n" "${S_STEP[$i]}" "${S_DO[$i]}" "${S_ST[$i]}" "$(sed -E 's/:[^ ]*//g' <<<"${S_REF[$i]:-檢查表沒有}")" "${S_PROD[$i]}" "${S_UAT[$i]}" "${S_VAL[$i]}"
          [[ -n ${S_EV[$i]} ]] && echo "${S_EV[$i]}"
      done; } >> "$RPT"
    for i in "${!S_ST[@]}"; do case ${S_ST[$i]} in FAIL) ((c_f++));; WARN) ((c_w++));; PASS) ((c_p++));; esac; done
    echo; echo -e "${BG_Y} SOP STEP 01～23 對照 ${C_0}  ${C_G}PASS $c_p${C_0}  ${C_R}FAIL $c_f${C_0}  ${C_Y}WARN $c_w${C_0}（明細見 HTML「SOP STEP 01～23」分頁）"
    for i in "${!S_ST[@]}"; do
        [[ ${S_ST[$i]} == FAIL || ${S_ST[$i]} == WARN ]] && printf "  STEP %s %-5s %s：%s\n" "${S_STEP[$i]}" "${S_ST[$i]}" "${S_DO[$i]}" "${S_VAL[$i]}"
    done
}

# ============================================================
# 執行選取項目（每次執行一個新資料夾，結果互不覆蓋）
# ============================================================
MENU_KEYS=(1 2 3 4 5 6 7)
MENU_NAME=("基本設定" "基本設定（Policy）" "弱點修補" "WhatsUP" "ARCSight" "防網頁／檔案竄改" "其他")
declare -a SEL

run_selected() {   # $1 = 以空白分隔的區編號，例 "1 3 7"
    R_ID=(); R_DESC=(); R_ST=(); R_VAL=(); R_EXP=(); R_FIX=()
    F_ID=(); F_ST=(); F_CAT=(); F_NAME=(); F_DESC=(); F_NOTE=(); F_EV=(); FCB_SRC=""; FCB_SUSPECT=""; FCB_APPR_BAD=""
    CNT_PASS=0; CNT_FAIL=0; CNT_WARN=0; CNT_INFO=0; CNT_NA=0
    OUT_DIR=$(mktemp -d "/tmp/golive_${HOST}_$(date +%Y%m%d_%H%M%S)_XXXX") || { echo "無法建立輸出資料夾"; return 1; }
    chmod 700 "$OUT_DIR"
    RPT="$OUT_DIR/GoLive_Report_${HOST}_${DATE}.txt"
    REV="$OUT_DIR/GoLive_Review_${HOST}_${DATE}.txt"
    FIX="$OUT_DIR/GoLive_Fix_${HOST}_${DATE}.sh"
    HTML="$OUT_DIR/GoLive_Report_${HOST}_${DATE}.html"
    { echo "伺服器上線前檢查 v1.6.7 — ${HOST} — $(date '+%F %T')"; echo "OS: ${OS_NAME} (family=${OS_FAMILY})"
      echo "環境：$( [[ $GOLIVE_ENV == UAT ]] && echo 測試（UAT） || echo 正式（PROD） )"; echo "執行項目：$1"; } > "$RPT"
    if [[ -s ${FIXLOG:-} ]]; then { echo; echo "==================== 本次自動設定紀錄（以下檢查結果是設定後的）===================="; cat "$FIXLOG"; echo; } >> "$RPT"; fi
    resolve_site
    echo -e "\n${C_B}伺服器上線前檢查 v1.6.7${C_0}  ${HOST}  ${OS_NAME}  [${OS_FAMILY}]"
    if [[ $HAS_SYSTEMD == 0 ]]; then
        rpt_item "0.1" "systemd"
        done_item "0.1" "systemd 環境" WARN "沒有 systemd，服務類判定（防火牆/自動更新/各服務）不可靠" "systemd" ""
    fi
    local n; for n in $1; do "chk_$n"; done
    chk_sop
    write_outputs
}

# ============================================================
# --fix：第一次檢查 → 備份 → 自動套用「白名單」項次的修正 → 第二次檢查出最終報告
#   只自動做 AUTO_ALLOW 裡的項次；其他（防火牆、SELinux、帳號、密碼、金鑰、sudo…）一律列為人工
#   建議字串是 # 開頭或含「人工」的也不做。每項 timeout 30 分、stdin 關閉，不會卡在互動提示
# ============================================================
AUTO_ALLOW=" 1.10 1.11 1.15 1.20 2.2 2.6 2.7 2.8 5.4 "
run_fix() {   # $1 = yes 不問；回傳＝自動設定失敗的項數
    local all; all=$(seq -s' ' 1 ${#MENU_KEYS[@]})
    if [[ $1 != yes ]] && ! { : </dev/tty; } 2>/dev/null; then echo "沒有終端機可確認，要自動設定請加 -y"; return 2; fi
    local WD; WD=$(mktemp -d /tmp/golive_fix_XXXX) || return 2; chmod 700 "$WD"
    trap 'rm -rf "$WD"' RETURN
    echo -e "\n${C_B}【1/3】第一次檢查（設定前）${C_0}"; run_selected "$all" >"$WD/first.out" 2>&1
    local first_dir=$OUT_DIR
    local i cmd seen="" todo=() ids=() manual=()
    for i in "${!R_ID[@]}"; do
        [[ ${R_ST[$i]} == FAIL || ${R_ST[$i]} == WARN ]] || continue
        cmd=${R_FIX[$i]}
        if [[ -z $cmd || $cmd =~ ^[[:space:]]*# || $cmd == *人工* || $AUTO_ALLOW != *" ${R_ID[$i]} "* ]]; then
            manual+=("${R_ID[$i]} ${R_DESC[$i]}：${R_VAL[$i]}"); continue; fi
        [[ $seen == *"<$cmd>"* ]] && continue; seen+="<$cmd>"
        todo+=("$cmd"); ids+=("${R_ID[$i]} ${R_DESC[$i]}")
    done
    echo -e "設定前：FAIL $CNT_FAIL／WARN $CNT_WARN；可自動設定 ${#todo[@]} 項、要人工 ${#manual[@]} 項（設定前報告：$first_dir）"
    for i in "${!todo[@]}"; do echo "  [$((i+1))] ${ids[$i]}"; echo "      ${todo[$i]}"; done
    if (( ${#todo[@]} == 0 )); then cat "$WD/first.out"; echo -e "\n沒有可自動設定的項目，以上就是完整檢查結果（報告：$first_dir）。"; return 0; fi
    if [[ $1 != yes ]]; then
        local ans; read -r -p "以上 ${#todo[@]} 項會改這台的設定（請確認已有 VM snapshot），要執行嗎？(y/N) " ans </dev/tty || ans=n
        [[ $ans == y || $ans == Y ]] || { cat "$WD/first.out"; echo -e "\n不設定。以上就是完整檢查結果（報告：$first_dir）。"; return 0; }
    fi
    FIXLOG="$WD/fixlog"; : > "$FIXLOG"
    local BK="/root/golive_backup_$(date +%Y%m%d_%H%M%S)" f
    mkdir -p "$BK" && chmod 700 "$BK" || { echo "建不了備份資料夾 $BK，中止，什麼都沒改"; return 2; }
    for f in "$CHRONY_CONF" /etc/chrony.d /etc/rsyslog.conf /etc/rsyslog.d "$SNMP_CONF" "$BASHRC" /etc/apt/apt.conf.d; do
        [[ -e $f ]] || continue
        cp -a --parents "$f" "$BK/" || { echo "備份 $f 失敗（磁碟滿？），中止，什麼都沒改"; return 2; }
    done
    crontab -l -u root > "$BK/crontab.root" 2>/dev/null || : > "$BK/crontab.root"
    echo -e "\n${C_B}【2/3】自動設定${C_0}（設定檔已備份到 $BK）"
    { echo "設定前報告：$first_dir"; echo "設定前備份：$BK"
      echo "還原方式：cp -a $BK/etc/. /etc/ ； crontab $BK/crontab.root ； 再重啟 chronyd/rsyslog/snmpd"; echo; } >> "$FIXLOG"
    local rc nf=0
    for i in "${!todo[@]}"; do
        echo -e "  ${C_C}▶${C_0} ${ids[$i]}"
        rc=0; timeout 1800 bash -c "${todo[$i]}" </dev/null >"$WD/out" 2>&1 || rc=$?
        if (( rc == 0 )); then echo -e "    ${C_G}完成${C_0}"; else echo -e "    ${C_R}失敗 rc=$rc${C_0}"; ((nf++)); fi
        { echo "[$( ((rc==0)) && echo 完成 || echo "失敗 rc=$rc")] ${ids[$i]}"; echo "  # ${todo[$i]}"
          [[ -s $WD/out ]] && tail -n 20 "$WD/out" | sed 's/^/    /'; } >> "$FIXLOG"
    done
    if (( ${#manual[@]} > 0 )); then { echo; echo "要人工處理（本工具不自動改）："; printf '  - %s\n' "${manual[@]}"; } >> "$FIXLOG"; fi
    echo -e "\n${C_B}【3/3】設定後再檢查（最終報告）${C_0}"
    run_selected "$all"
    FIXLOG=""
    echo -e "自動設定：完成 $(( ${#todo[@]} - nf )) 項、失敗 $nf 項；要人工 ${#manual[@]} 項（清單在報告最上面）"
    return $nf
}

letters_to_nums() {  # "137" → "1 3 7"
    local s="$1" out="" i
    for i in "${!MENU_KEYS[@]}"; do [[ $s == *"${MENU_KEYS[$i]}"* ]] && out+="$((i+1)) "; done
    echo "$out"
}

# ============================================================
# 選單（類似 AIX smit：1-7 直接勾、↑↓ 移動、空白勾選、Enter 執行、F3/q 離開）
# ============================================================
draw_menu() {
    local i mark ptr
    printf '\033[H\033[2J'
    echo -e "${C_B} 伺服器上線前檢查 v1.6.7${C_0}   主機 ${HOST}   ${OS_NAME} [${OS_FAMILY}]"
    echo " ──────────────────────────────────────────────"
    for i in "${!MENU_KEYS[@]}"; do
        [[ ${SEL[$i]} == 1 ]] && mark="${C_G}[x]${C_0}" || mark="[ ]"
        [[ $i -eq $CUR ]] && ptr="${C_Y}>${C_0}" || ptr=" "
        echo -e " $ptr $mark ${C_B}${MENU_KEYS[$i]}${C_0}  ${MENU_NAME[$i]}"
    done
    echo " ──────────────────────────────────────────────"
    echo -e " ${C_C}1-7${C_0} 勾選/取消  ${C_C}↑↓${C_0} 移動  ${C_C}空白${C_0} 勾選  ${C_C}*${C_0} 全選/全不選"
    echo -e " ${C_C}Enter${C_0} 執行已勾選  ${C_C}R${C_0} 全部執行  ${C_C}F3 / q${C_0} 離開"
    [[ -n $MSG ]] && echo -e "\n ${C_Y}${MSG}${C_0}"
}

read_key() {   # 回傳：UP DOWN F3 ENTER SPACE 或單一字元
    local k rest
    IFS= read -rsn1 k || { echo F3; return; }   # EOF（連線斷了）→ 當離開，避免空轉
    if [[ $k == $'\e' ]]; then
        IFS= read -rsn2 -t 0.1 rest
        case "$rest" in
            '[A'|'OA') echo UP; return ;;
            '[B'|'OB') echo DOWN; return ;;
            'OR')      echo F3; return ;;           # xterm F3
            '[1')      IFS= read -rsn2 -t 0.1 k; [[ $k == '3~' ]] && { echo F3; return; } ;;  # PuTTY/vt F3
            '[[')      IFS= read -rsn1 -t 0.1 k; [[ $k == 'C' ]] && { echo F3; return; } ;;   # Linux console F3
            '')        echo F3; return ;;           # 單按 Esc 也當離開
        esac
        echo OTHER; return
    fi
    case "$k" in
        '') echo ENTER ;; ' ') echo SPACE ;; *) echo "$k" ;;
    esac
}

menu_loop() {
    CUR=0; MSG=""; local i k all picks
    for i in "${!MENU_KEYS[@]}"; do SEL[$i]=0; done
    while true; do
        draw_menu; MSG=""
        k=$(read_key)
        case "$k" in
            UP)    ((CUR > 0)) && ((CUR--)) ;;
            DOWN)  ((CUR < ${#MENU_KEYS[@]} - 1)) && ((CUR++)) ;;
            SPACE) SEL[$CUR]=$(( 1 - ${SEL[$CUR]} )) ;;
            '*')   all=1; for i in "${!SEL[@]}"; do [[ ${SEL[$i]} == 1 ]] || all=0; done
                   for i in "${!SEL[@]}"; do SEL[$i]=$(( 1 - all )); done ;;
            F3|q|Q) printf '\033[H\033[2J'; echo "離開。"; return ;;
            r|R)   picks=$(seq -s' ' 1 ${#MENU_KEYS[@]}) ;;
            ENTER) picks=""; for i in "${!SEL[@]}"; do [[ ${SEL[$i]} == 1 ]] && picks+="$((i+1)) "; done
                   [[ -z $picks ]] && MSG="還沒勾任何項目（按 1-7 或空白鍵勾選）" ;;
            [1-7]) for i in "${!MENU_KEYS[@]}"; do
                          [[ ${MENU_KEYS[$i]} == "$k" ]] && { SEL[$i]=$(( 1 - ${SEL[$i]} )); CUR=$i; }
                      done ;;
        esac
        if [[ -n $picks ]]; then
            printf '\033[H\033[2J'
            run_selected "$picks"
            echo; printf " 按任意鍵回選單（F3 / q 離開）..."; k=$(read_key); echo
            [[ $k == F3 || $k == q || $k == Q ]] && return
            picks=""
        fi
    done
}

# ============================================================
# 主程式：無參數＝選單；-a 全部；-c ACJ 指定項目
# ============================================================
# -e PROD|UAT 可放任何位置；沒給就看 golive_site.conf 的 GOLIVE_ENV；再沒有就問（沒終端機＝當正式機，最嚴）
GOLIVE_ENV=${GOLIVE_ENV:-}; _A=()
while (($#)); do case $1 in -e|--env) GOLIVE_ENV=$2; shift 2 || shift;; *) _A+=("$1"); shift;; esac; done
set -- "${_A[@]}"
GOLIVE_ENV=${GOLIVE_ENV^^}
if [[ $1 != -h && $1 != --help ]]; then
    if [[ -z $GOLIVE_ENV ]] && { : </dev/tty; } 2>/dev/null; then
        read -r -p "這台是 1) 正式機 PROD  2) 測試機 UAT ？[1/2] " _e </dev/tty
        case $_e in 2|u|U|uat|UAT) GOLIVE_ENV=UAT;; 1|p|P|prod|PROD) GOLIVE_ENV=PROD;; *) echo "請輸入 1 或 2"; exit 1;; esac
    fi
    [[ -z $GOLIVE_ENV ]] && { GOLIVE_ENV=PROD; echo "沒指定環境，以正式機（最嚴）檢查；測試機請加 -e UAT"; }
    [[ $GOLIVE_ENV == PROD || $GOLIVE_ENV == UAT ]] || { echo "環境只能是 PROD 或 UAT（收到 $GOLIVE_ENV）"; exit 1; }
fi
case "$1" in
    -a|--all) run_selected "$(seq -s' ' 1 ${#MENU_KEYS[@]})" ;;
    -F|--fix) [[ $EUID -eq 0 ]] || { echo "--fix 要 root"; exit 1; }
              case "$2" in -y|--yes) Y=yes;; "") Y="";; *) echo "未知參數 $2（-F 只接受 -y）"; exit 1;; esac
              run_fix "$Y"; exit $? ;;
    -c)       P=$(letters_to_nums "$2")
              if [[ -z $P ]]; then echo "用法：$0 -c 137（數字 1-7）"; exit 1; fi
              run_selected "$P" ;;
    -h|--help) echo "用法：$0          進選單"
               echo "      $0 -a       全部執行"
               echo "      $0 -c 137   只跑 1、3、7 區"
               echo "      $0 -F [-y]  檢查→備份→自動設定→再檢查出最終報告（-y 不問）"
               echo "      加 -e PROD 或 -e UAT 指定正式／測試機（不加會問）；測試機 WhatsUp、ArcSight 不需要，$SYS_ACCOUNT 可 sudo"
               for i in "${!MENU_KEYS[@]}"; do echo "        ${MENU_KEYS[$i]}  ${MENU_NAME[$i]}"; done ;;
    "")       if [[ -t 0 ]]; then menu_loop; else run_selected "$(seq -s' ' 1 ${#MENU_KEYS[@]})"; fi ;;
    *)        echo "未知參數 $1，用 -h 看用法"; exit 1 ;;
esac
