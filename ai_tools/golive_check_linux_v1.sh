#!/bin/bash
# ============================================================
# 伺服器上線前檢查 v1.3（測試版）
#   v1.1 2026-12-02：內部值移到 golive_site.conf、加 chrony maxdistance、防毒認不到改 WARN
#   v1.2 2026-12-02：依 Antigravity 檢核修 SELinux/TLS/FCB/sshd 誤判、/tmp 與 conf 權限、community 遮罩、選單 F3
#   v1.3 2026-12-02：加 HTML 報告
#   依據 1：公司「伺服器上線前檢查表」Linux 欄
#   依據 2：主機組「[SOP]新機安裝步驟」（2026-04-21 版 STEP 01~23）
#   強化項目（密碼/鎖定/稽核）以 FCB 強化檢核報告為準，不重複檢查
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
# 用法：sudo bash golive_check_linux_v1.sh        進選單（A-L 勾選、↑↓ 移動、Enter 執行、R 全部、F3/q 離開）
#       sudo bash golive_check_linux_v1.sh -a     全部執行
#       sudo bash golive_check_linux_v1.sh -c AJ  只跑 A、J 項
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
for v in NTP_SERVER DNS_SEARCH SNMP_COMMUNITY SYS_ACCOUNT SYS_UID SYS_GID SUID_SHELL SMTP_SERVER MGMT_HOSTS; do
    [[ -z ${!v} || ${!v} == *"<填入>"* ]] && MISS_CONF+="$v "
done
CHRONY_MAXDIST=${CHRONY_MAXDIST:-30.0}
AV_PROC_REGEX=${AV_PROC_REGEX:-ds_agent}
[[ $SYS_UID =~ ^[0-9]+$ && $SYS_GID =~ ^[0-9]+$ ]] || MISS_CONF+="SYS_UID/SYS_GID(要數字) "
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
SSH_KEY_MIN=3                         # 6.1  root authorized_keys 至少幾把（SOP：三台管理主機）
FCB_REPORT_GLOB="/opt/fcb/FCB_*.txt /opt/fcb/*/FCB_*.txt /root/FCB_*.txt"  # 10.x
FCB_MAX_AGE_DAYS=35                   # 10.2 FCB 報告最舊幾天內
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
    OS_TYPE="${ID,,}"; OS_NAME="${PRETTY_NAME}"; OS_VER="${VERSION_ID%%.*}"
else
    OS_TYPE="unknown"; OS_NAME="Linux (unknown)"; OS_VER=0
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
rpt_item()    { printf "\n--- [%s] %s ---\n" "$1" "$2" >> "$RPT"; show_progress "$1" "$2"; }
rpt_cmd()     {   # 指令與輸出寫進報告；SNMP community 一律遮罩
    local out; out=$( ( eval "$*" ) 2>&1 )
    { echo "# ${*//"$SNMP_COMMUNITY"/$SNMP_MASK}"; echo "${out//"$SNMP_COMMUNITY"/$SNMP_MASK}"; } >> "$RPT"
}
done_item()   { add_result "$@"; show_done "$1" "$2" "$3" "$4"; }
svc_active()  { systemctl is-active --quiet "$1" 2>/dev/null; }
svc_enabled() { systemctl is-enabled --quiet "$1" 2>/dev/null; }
pkg_ok() {
    if [[ $OS_FAMILY == deb ]]; then dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep -q 'install ok installed'
    else rpm -q "$1" >/dev/null 2>&1; fi
}
listening()   { ss -Htln 2>/dev/null | awk '{print $4}' | grep -Eq "[:.]$1\$"; }
conf_lines()  { grep -Ev '^\s*(#|$)' "$@" 2>/dev/null; }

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
# 類別1 主機識別（Word 基本設定／SOP STEP 01、02、09）
# ============================================================
chk_1() {
cat_header "類別1 主機識別"

rpt_item "1.0" "作業系統版本"; rpt_cmd "cat /etc/os-release | head -5; uname -r"
done_item "1.0" "作業系統版本" INFO "$OS_NAME" "-" ""

rpt_item "1.1" "主機名"; rpt_cmd "hostnamectl 2>/dev/null || hostname"
HN=$(hostname)
if [[ -z $EXPECT_HOSTNAME ]]; then done_item "1.1" "主機名" INFO "$HN" "-" ""
elif [[ ${HN,,} == "${EXPECT_HOSTNAME,,}" ]]; then done_item "1.1" "主機名" PASS "$HN" "$EXPECT_HOSTNAME" ""
else done_item "1.1" "主機名" FAIL "$HN" "$EXPECT_HOSTNAME" "hostnamectl set-hostname $EXPECT_HOSTNAME --static"; fi

rpt_item "1.2" "IP"; rpt_cmd "ip -4 -br addr"
IPS=$(ip -4 -o addr 2>/dev/null | awk '$2!="lo"{split($4,a,"/");print a[1]}' | xargs)
if [[ -z $EXPECT_IP ]]; then done_item "1.2" "IP" INFO "$IPS" "-" ""
elif [[ " $IPS " == *" $EXPECT_IP "* ]]; then done_item "1.2" "IP" PASS "$IPS" "$EXPECT_IP" ""
else done_item "1.2" "IP" FAIL "$IPS" "$EXPECT_IP" "# IP 不符，人工確認網卡設定"; fi

rpt_item "1.3" "DNS"; rpt_cmd "conf_lines /etc/resolv.conf; ls /etc/NetworkManager/conf.d/ 2>/dev/null"
DNS_NOW=$(awk '/^nameserver/{print $2}' /etc/resolv.conf 2>/dev/null | xargs); MISS=""
DNS_AT=$(dns_site_of "$DNS_NOW")
WANT_DNS=${EXPECT_DNS:-$SITE_DNS}
echo "# 地點判斷：IP=$IPS → ${SITE_CIDR:-網段表查無} ${SITE_NAME:-}；目前 DNS 屬：${DNS_AT:-不屬任何一地}" >> "$RPT"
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

rpt_item "1.4" "DNS search 網域"
SRCH=$(awk '/^(search|domain)/{$1="";print}' /etc/resolv.conf 2>/dev/null | xargs)
if [[ " $SRCH " == *" $DNS_SEARCH "* ]]; then done_item "1.4" "DNS search" PASS "$SRCH" "$DNS_SEARCH" ""
else done_item "1.4" "DNS search" FAIL "${SRCH:-未設}" "$DNS_SEARCH" "# resolv.conf 加 search $DNS_SEARCH"; fi

# ============================================================
# 類別2 校時（SOP STEP 10；Word：不需或 AP 決定）
# ============================================================
}
chk_2() {
cat_header "類別2 校時"

CHRONY_ALL="$CHRONY_CONF /etc/chrony.d/*.conf /etc/chrony/conf.d/*.conf /etc/chrony/sources.d/*.sources"
rpt_item "2.1" "chrony 校時來源"; rpt_cmd "systemctl is-active $CHRONY_SVC; conf_lines $CHRONY_ALL | grep -E '^(server|pool)'; chronyc sources 2>/dev/null; chronyc tracking 2>/dev/null"
if ! svc_active "$CHRONY_SVC"; then
    done_item "2.1" "chrony 校時" FAIL "$CHRONY_SVC 未執行" "執行中，指向 $NTP_SERVER" "systemctl enable --now $CHRONY_SVC"
elif conf_lines $CHRONY_ALL | awk -v s="$NTP_SERVER" '($1=="server"||$1=="pool") && $2==s{f=1} END{exit !f}'; then
    done_item "2.1" "chrony 校時" PASS "指向 $NTP_SERVER" "$NTP_SERVER" ""
else
    done_item "2.1" "chrony 校時" FAIL "未指向 $NTP_SERVER" "$NTP_SERVER" "# 照 SOP STEP 10 在 $CHRONY_CONF 加 pool $NTP_SERVER iburst 後重啟"
fi

rpt_item "2.2" "時區"; rpt_cmd "timedatectl 2>/dev/null"
TZ_NOW=$(timedatectl show -p Timezone --value 2>/dev/null)
if [[ $TZ_NOW == "$TIMEZONE" ]]; then done_item "2.2" "時區" PASS "$TZ_NOW" "$TIMEZONE" ""
else done_item "2.2" "時區" FAIL "${TZ_NOW:-未知}" "$TIMEZONE" "timedatectl set-timezone $TIMEZONE"; fi

rpt_item "2.3" "chrony maxdistance（SOP STEP 10）"; rpt_cmd "conf_lines $CHRONY_CONF | grep -E '^maxdistance'"
MD=$(conf_lines $CHRONY_ALL | awk '$1=="maxdistance"{print $2}' | tail -1)
if [[ -n $MD ]] && awk -v a="$MD" -v b="$CHRONY_MAXDIST" 'BEGIN{exit !(a+0==b+0)}'; then
    done_item "2.3" "chrony maxdistance" PASS "maxdistance $MD" "$CHRONY_MAXDIST" ""
else
    done_item "2.3" "chrony maxdistance" WARN "${MD:+maxdistance }${MD:-未設}" "$CHRONY_MAXDIST" "echo 'maxdistance $CHRONY_MAXDIST' >> $CHRONY_CONF && systemctl restart $CHRONY_SVC"
fi

# ============================================================
# 類別3 SNMP（Word SNMP/#Public；SOP STEP 11）
# ============================================================
}
chk_3() {
cat_header "類別3 SNMP"

rpt_item "3.1" "SNMP community"; rpt_cmd "systemctl is-active $SNMP_SVC; conf_lines $SNMP_CONF | grep -Ei 'community|com2sec'"
if [[ ! -f $SNMP_CONF ]]; then
    done_item "3.1" "SNMP community" FAIL "未安裝" "snmpd 執行中+$SNMP_MASK" "$PKG_INSTALL $( [[ $OS_FAMILY == deb ]] && echo snmpd || echo net-snmp )"
elif ! svc_active "$SNMP_SVC"; then
    done_item "3.1" "SNMP community" FAIL "未執行" "執行中" "systemctl enable --now $SNMP_SVC"
elif conf_lines "$SNMP_CONF" | awk -v c="$SNMP_COMMUNITY" '$1=="rocommunity" && $2==c{f=1} END{exit !f}'; then
    done_item "3.1" "SNMP community" PASS "執行中, rocommunity $SNMP_MASK" "$SNMP_MASK" ""
else
    done_item "3.1" "SNMP community" FAIL "缺 rocommunity $SNMP_MASK" "$SNMP_MASK" "# 照 SOP STEP 11 在 $SNMP_CONF 加 rocommunity <community>（值見 golive_site.conf）後重啟 $SNMP_SVC"
fi

rpt_item "3.2" "SNMP public 停用"; rpt_cmd "conf_lines $SNMP_CONF | grep -Ei 'public|notConfigUser'"
if conf_lines "$SNMP_CONF" | grep -Eqi '\bpublic\b|com2sec\s+notConfigUser'; then
    done_item "3.2" "SNMP public 停用" FAIL "仍有 public/notConfigUser" "無" "sed -i 's/^com2sec notConfigUser/#com2sec notConfigUser/' $SNMP_CONF  # public 行人工註解"
else done_item "3.2" "SNMP public 停用" PASS "無 public" "無" ""; fi

# ============================================================
# 類別4 防火牆／SELinux（Word 關閉防火牆；SOP STEP 12、14）
# ============================================================
}
chk_4() {
cat_header "類別4 防火牆與 SELinux"

rpt_item "4.1" "防火牆關閉"
if [[ $OS_FAMILY == rhel ]]; then
    rpt_cmd "systemctl is-active firewalld; systemctl is-enabled firewalld; systemctl is-active nftables iptables; nft list ruleset 2>/dev/null | head -20"
    FW=""
    { svc_active firewalld || svc_enabled firewalld; } && FW+="firewalld "
    svc_active nftables && FW+="nftables "; svc_active iptables && FW+="iptables "
    nft list ruleset 2>/dev/null | grep -Eq '\b(drop|reject)\b' && FW+="nft有drop規則 "
    if [[ -n $FW ]]; then
        done_item "4.1" "防火牆關閉" FAIL "$FW" "停用" "systemctl disable --now firewalld nftables iptables"
    else done_item "4.1" "防火牆關閉" PASS "firewalld/nftables 停用" "停用" ""; fi
else
    rpt_cmd "command -v ufw >/dev/null && ufw status; systemctl is-active nftables; nft list ruleset 2>/dev/null | head -20"
    FW=""
    command -v ufw >/dev/null && ufw status 2>/dev/null | grep -q 'Status: active' && FW+="ufw "
    svc_active nftables && FW+="nftables "
    nft list ruleset 2>/dev/null | grep -Eq '\b(drop|reject)\b' && FW+="nft有drop規則 "
    if [[ -z $FW ]]; then done_item "4.1" "防火牆關閉" PASS "未啟用" "停用" ""
    else done_item "4.1" "防火牆關閉" FAIL "$FW" "停用" "ufw disable; systemctl disable --now nftables"; fi
fi

rpt_item "4.2" "SELinux 關閉"
if [[ $OS_FAMILY == rhel ]]; then
    rpt_cmd "getenforce; grep ^SELINUX= /etc/selinux/config"
    SE_NOW=$(getenforce 2>/dev/null); SE_CFG=$(awk -F= '/^SELINUX=/{print $2}' /etc/selinux/config 2>/dev/null)
    if [[ $SE_CFG == disabled && $SE_NOW == Disabled ]]; then done_item "4.2" "SELinux 關閉" PASS "設定=$SE_CFG 目前=$SE_NOW" "disabled" ""
    elif [[ $SE_CFG == disabled ]]; then
        done_item "4.2" "SELinux 關閉" WARN "設定=disabled 但目前=$SE_NOW（尚未重開機？）" "目前=Disabled" ""
    else done_item "4.2" "SELinux 關閉" FAIL "設定=${SE_CFG:-無} 目前=$SE_NOW" "disabled" "sed -i 's/^SELINUX=.*/SELINUX=disabled/' /etc/selinux/config  # 需重開機$( (( OS_VER >= 9 )) && echo '；RHEL 9 另依官方文件用 grubby --update-kernel ALL --args selinux=0' )"; fi
else
    rpt_cmd "command -v aa-status >/dev/null && aa-status --enabled && echo AppArmor enabled"
    done_item "4.2" "SELinux 關閉" NA "Debian 系無 SELinux（AppArmor 不在 SOP 範圍）" "N/A" ""
fi

# ============================================================
# 類別5 帳號與權限（Word root/AP 帳號；SOP STEP 15、16）
# ============================================================
}
chk_5() {
cat_header "類別5 帳號與權限"

rpt_item "5.1" "$SYS_ACCOUNT 帳號"; rpt_cmd "id ${SYS_ACCOUNT@Q}; getent group ${SYS_ACCOUNT@Q}; chage -l ${SYS_ACCOUNT@Q}"
if ! id "$SYS_ACCOUNT" >/dev/null 2>&1; then
    done_item "5.1" "$SYS_ACCOUNT 帳號" FAIL "不存在" "uid/gid $SYS_UID" "groupadd -g $SYS_GID $SYS_ACCOUNT && useradd -u $SYS_UID -g $SYS_ACCOUNT $SYS_ACCOUNT  # 密碼人工設"
else
    U=$(id -u "$SYS_ACCOUNT"); G=$(id -g "$SYS_ACCOUNT")
    MAXD=$(chage -l "$SYS_ACCOUNT" 2>/dev/null | awk -F: '/Maximum|最長/{gsub(/ /,"",$2);print $2}')
    if [[ $U == "$SYS_UID" && $G == "$SYS_GID" ]]; then
        done_item "5.1" "$SYS_ACCOUNT 帳號" PASS "uid=$U gid=$G maxdays=${MAXD:-?}" "uid/gid $SYS_UID" ""
    else
        done_item "5.1" "$SYS_ACCOUNT 帳號" FAIL "uid=$U gid=$G" "uid/gid $SYS_UID" "# UID/GID 不符，人工處理（會影響檔案擁有者）"
    fi
fi

rpt_item "5.2" "root 密碼設定"; rpt_cmd "passwd -S root"
RST=$(passwd -S root 2>/dev/null | awk '{print $2}')
case "$RST" in
    P|PS) done_item "5.2" "root 密碼設定" PASS "已設($RST)" "已設密碼" "" ;;
    L|LK) done_item "5.2" "root 密碼設定" WARN "root 已鎖定($RST)" "已設密碼" "" ;;
    *)    done_item "5.2" "root 密碼設定" FAIL "${RST:-未知}" "已設密碼" "passwd root  # 人工輸入" ;;
esac

rpt_item "5.3" "SUID shell（SOP STEP 16）"; rpt_cmd "ls -l ${SUID_SHELL@Q}"
if [[ -u $SUID_SHELL ]]; then
    done_item "5.3" "SUID shell" PASS "$SUID_SHELL 有 SUID" "依 SOP STEP 16" ""
elif [[ -e $SUID_SHELL ]]; then
    done_item "5.3" "SUID shell" INFO "$SUID_SHELL 存在但無 SUID" "依 SOP" ""
else
    done_item "5.3" "SUID shell" INFO "$SUID_SHELL 不存在" "依 SOP" ""
fi

rpt_item "5.4" "AP 帳號無 root 權限"
rpt_cmd "awk -F: '\$3==0' /etc/passwd; getent group sudo wheel admin; conf_lines /etc/sudoers /etc/sudoers.d/* | grep -v ^Defaults"
UID0=$(awk -F: '$3==0 && $1!="root"{print $1}' /etc/passwd | xargs)
[[ -z $AP_ACCOUNTS ]] && AP_ACCOUNTS=$(awk -F: -v s="$SYS_ACCOUNT" '$3>=1000 && $3<60000 && $1!=s{print $1}' /etc/passwd | xargs)
PRIV=""
for u in $AP_ACCOUNTS; do
    id -nG "$u" 2>/dev/null | grep -Eqw 'sudo|wheel|admin|root' && PRIV+="$u(群組) "
    if command -v sudo >/dev/null; then   # 以 sudo 實際解析（含 %群組、別名），只認能變成 root/ALL 的
        sudo -n -l -U "$u" 2>/dev/null | grep -Eq '^\s+\((ALL|root)[^)]*\)' && PRIV+="$u(sudoers) "
    else
        conf_lines /etc/sudoers /etc/sudoers.d/* | grep -Eq "^\s*$u\s+\S+\s*=\s*\((ALL|root)" && PRIV+="$u(sudoers) "
    fi
done
if [[ -n $UID0 ]]; then done_item "5.4" "AP 帳號無 root 權限" FAIL "UID0: $UID0" "只有 root 為 UID0" "# 人工處理 $UID0"
elif [[ -n $PRIV ]]; then done_item "5.4" "AP 帳號無 root 權限" FAIL "$PRIV" "AP 無 sudo" "# gpasswd -d <帳號> wheel|sudo；檢查 sudoers.d"
else done_item "5.4" "AP 帳號無 root 權限" PASS "檢查: ${AP_ACCOUNTS:-無 AP 帳號}" "AP 無 sudo" ""; fi

# ============================================================
# 類別6 管理主機 SSH 金鑰（SOP 開頭 ssh-copy-id）
# ============================================================
}
chk_6() {
cat_header "類別6 SSH 金鑰"
rpt_item "6.1" "root authorized_keys"; rpt_cmd "awk '{print \$1, \$NF}' /root/.ssh/authorized_keys"
KEYRE='(^|[ ,"])(ssh-(rsa|ed25519|dss)|ecdsa-sha2-[a-z0-9-]+|sk-[a-z0-9@.-]+) AAAA'   # 含 from=/command= 前綴
NK=$(grep -Ev '^\s*#' /root/.ssh/authorized_keys 2>/dev/null | grep -Eo "(ssh-|ecdsa-|sk-)[^ ]+ AAAA[^ ]+" | sort -u | wc -l); NK=${NK:-0}   # 同一把重複貼只算一次
CMT=$(grep -Ev '^\s*#' /root/.ssh/authorized_keys 2>/dev/null | grep -E "$KEYRE" | awk '{print $NF}' | xargs)
if [[ $NK -ge $SSH_KEY_MIN ]]; then done_item "6.1" "管理主機 SSH 金鑰" PASS "$NK 把: $CMT" ">= $SSH_KEY_MIN 把" ""
else done_item "6.1" "管理主機 SSH 金鑰" FAIL "$NK 把: ${CMT:-無}" ">= $SSH_KEY_MIN 把" "# 從 $MGMT_HOSTS 各執行 ssh-copy-id root@<本機>"; fi

# ============================================================
# 類別7 套件與更新（Word Telnet/FTP Client、停用自動更新；SOP STEP 08、23）
# ============================================================
}
chk_7() {
cat_header "類別7 套件與更新"

rpt_item "7.1" "必裝套件"; MISS=""
for p in $PKGS; do pkg_ok "$p" || MISS+="$p "; done
echo "# 檢查套件：$PKGS" >> "$RPT"; echo "缺：${MISS:-無}" >> "$RPT"
if [[ -z $MISS ]]; then done_item "7.1" "必裝套件" PASS "全部已裝" "$(wc -w <<<"$PKGS") 個" ""
else done_item "7.1" "必裝套件" FAIL "缺 $MISS" "全部已裝" "$PKG_INSTALL $MISS"; fi

rpt_item "7.2" "停用自動更新"
if [[ $OS_FAMILY == deb ]]; then
    rpt_cmd "apt-config dump | grep -i Periodic; systemctl is-enabled apt-daily-upgrade.timer"
    AU=$(apt-config dump 2>/dev/null | awk -F'"' '/APT::Periodic::Unattended-Upgrade /{print $2}')
    if pkg_ok unattended-upgrades && [[ ${AU:-0} != 0 ]]; then
        done_item "7.2" "停用自動更新" FAIL "unattended-upgrade=$AU" "0" "echo 'APT::Periodic::Unattended-Upgrade \"0\";' > /etc/apt/apt.conf.d/99-golive-no-auto"
    else done_item "7.2" "停用自動更新" PASS "unattended-upgrade=${AU:-未設}" "0" ""; fi
else
    rpt_cmd "systemctl is-enabled dnf-automatic.timer dnf-automatic-install.timer"
    if svc_enabled dnf-automatic.timer || svc_enabled dnf-automatic-install.timer; then
        done_item "7.2" "停用自動更新" FAIL "dnf-automatic 啟用" "停用" "systemctl disable --now dnf-automatic.timer dnf-automatic-install.timer"
    else done_item "7.2" "停用自動更新" PASS "未啟用" "停用" ""; fi
fi

rpt_item "7.3" "Satellite 註冊（SOP STEP 21）"
if [[ $OS_FAMILY == rhel ]] && command -v subscription-manager >/dev/null; then
    rpt_cmd "subscription-manager identity; subscription-manager release --show; dnf repolist"
    if subscription-manager identity >/dev/null 2>&1; then
        done_item "7.3" "Satellite 註冊" PASS "已註冊" "已註冊" ""
    else done_item "7.3" "Satellite 註冊" FAIL "未註冊" "已註冊" "# 照 SOP STEP 21 執行 register_satellite.sh"; fi
elif [[ $OS_FAMILY == rhel ]]; then
    done_item "7.3" "Satellite 註冊" INFO "無 subscription-manager（非 RHEL？）" "RHEL 才需要" ""
else
    done_item "7.3" "Satellite 註冊" NA "Debian 系不適用" "N/A" ""
fi

rpt_item "7.4" "MAIL 轉送主機"; rpt_cmd "postconf relayhost 2>/dev/null; systemctl is-active postfix"
if command -v postconf >/dev/null; then
    RH=$(postconf -h relayhost 2>/dev/null); RHH=${RH#[}; RHH=${RHH%%]*}; RHH=${RHH%%:*}
    if [[ $RHH == "$SMTP_SERVER" ]]; then done_item "7.4" "MAIL 轉送主機" PASS "relayhost=$RH" "$SMTP_SERVER" ""
    else done_item "7.4" "MAIL 轉送主機" WARN "relayhost=${RH:-未設}" "$SMTP_SERVER" ""; fi
else done_item "7.4" "MAIL 轉送主機" INFO "未裝 postfix（不寄信可忽略）" "$SMTP_SERVER" ""; fi

# ============================================================
# 類別8 稽核紀錄（SOP STEP 19、20；Word 稽核原則）
# ============================================================
}
chk_8() {
cat_header "類別8 稽核紀錄"

rpt_item "8.1" "auditd"; rpt_cmd "systemctl is-active auditd; auditctl -l 2>/dev/null | head -20"
if svc_active auditd; then
    NR=$(auditctl -l 2>/dev/null | grep -vc '^No rules')
    if [[ $NR -gt 0 ]]; then done_item "8.1" "auditd" PASS "執行中, $NR 條規則" "執行中+規則" ""
    else done_item "8.1" "auditd" WARN "執行中, 0 條規則" "執行中+規則" ""; fi
else done_item "8.1" "auditd" FAIL "未執行" "執行中" "$PKG_INSTALL $( [[ $OS_FAMILY == deb ]] && echo auditd || echo audit ) && systemctl enable --now auditd"; fi

rpt_item "8.2" "bash 歷史帶時間（STEP 20）"; rpt_cmd "grep -E 'HIST(SIZE|FILESIZE|TIMEFORMAT)' $BASHRC /etc/profile /etc/profile.d/*.sh"
HTF=$(grep -lE '^\s*(export\s+)?HISTTIMEFORMAT=' "$BASHRC" /etc/profile /etc/profile.d/*.sh 2>/dev/null | head -1)
if [[ -n $HTF ]]; then
    done_item "8.2" "bash 歷史帶時間" PASS "$HTF 已設 HISTTIMEFORMAT" "已設" ""
else done_item "8.2" "bash 歷史帶時間" FAIL "未設" "HISTTIMEFORMAT='%F %T '" "printf '%s\n' 'HISTSIZE=5000' 'HISTFILESIZE=5000' \"HISTTIMEFORMAT='%F %T '\" >> $BASHRC"; fi

rpt_item "8.3" "ArcSight syslog 轉送"; rpt_cmd "conf_lines /etc/rsyslog.conf /etc/rsyslog.d/*.conf | grep -E '@'"
# 舊語法 *.* @ip:514 與新語法 action(type="omfwd" target="ip") 都認；目標取出後精確比對
FWD=$(conf_lines /etc/rsyslog.conf /etc/rsyslog.d/*.conf | grep -Eo '@@?[0-9.]+(:[0-9]+)?|target="[0-9.]+"' \
      | sed -E 's/^@@?//; s/:[0-9]+$//; s/^target="//; s/"$//' | sort -u | xargs)
ALL_ARC=$(for e in "${SITE_DNS_SETS[@]}"; do cut -d'|' -f4 <<<"$e"; done | xargs)
HIT=""; for a in $ALL_ARC; do [[ " $FWD " == *" $a "* ]] && HIT+="$a "; done
RSY=1; svc_active rsyslog || { RSY=0; FWD+=" （rsyslog 未執行）"; }
if [[ -n $SITE_ARC && " $HIT " == *" $SITE_ARC "* && $RSY == 0 ]]; then done_item "8.3" "ArcSight（${SITE_NAME}）" FAIL "$FWD" "rsyslog 執行中" "systemctl enable --now rsyslog"
elif [[ -n $SITE_ARC && " $HIT " == *" $SITE_ARC "* ]]; then done_item "8.3" "ArcSight（${SITE_NAME}）" PASS "$FWD" "*.* @$SITE_ARC:514" ""
elif [[ -n $SITE_ARC ]]; then done_item "8.3" "ArcSight（${SITE_NAME}）" FAIL "${FWD:-無轉送}" "*.* @$SITE_ARC:514" "echo '*.* @$SITE_ARC:514' >> /etc/rsyslog.conf && systemctl restart rsyslog"
elif [[ -n $HIT ]]; then done_item "8.3" "ArcSight（機房未知）" WARN "轉送到 $HIT" "依機房擇一" ""
else done_item "8.3" "ArcSight（機房未知）" FAIL "${FWD:-無轉送}" "$ALL_ARC 擇一" "# 依機房在 /etc/rsyslog.conf 加 *.* @<ArcSight>:514"; fi

# ============================================================
# 類別9 防毒／EDR（Word 趨勢防毒、EDR）
# ============================================================
}
chk_9() {
cat_header "類別9 防毒與 EDR"

# 公司 Linux 版 ApexOne 實際程序名未查證（2026-12-02）：先認 AV_PROC_REGEX，認不到只給 WARN，不判 FAIL
rpt_item "9.1" "趨勢防毒（ApexOne）"; rpt_cmd "systemctl is-active ds_agent; ls -d /opt/ds_agent /opt/TrendMicro 2>/dev/null; ps -eo comm,args | grep -Ei ${AV_PROC_REGEX@Q}'|trend' | grep -v grep"
AVP=$(ps -eo args= 2>/dev/null | grep -Ei "$AV_PROC_REGEX" | awk '{n=$1; sub(".*/","",n); if(n!="grep") print n}' | sort -u | xargs)
if svc_active ds_agent || [[ -n $AVP ]]; then done_item "9.1" "趨勢防毒" PASS "執行中：${AVP:-ds_agent}" "執行中" ""
elif [[ -d /opt/ds_agent || -d /opt/TrendMicro ]]; then done_item "9.1" "趨勢防毒" WARN "有安裝目錄，但沒認出執行中的程序" "執行中" "# 用 ps -ef | grep -i trend 確認程序名，必要時調 golive_site.conf 的 AV_PROC_REGEX"
else done_item "9.1" "趨勢防毒" WARN "沒認出防毒程序（程序名待確認）" "執行中" "# 安裝檔：$AV_INSTALL_HINT"; fi

rpt_item "9.2" "EDR"; rpt_cmd "ps -eo comm 2>/dev/null | grep -Ei 'edr|xdr|tmxbc|falcon|cbagent|sentinel|cyber' | sort -u"
EDR=$(ps -eo comm 2>/dev/null | grep -Ei 'edr|xdr|tmxbc|falcon|cbagent|sentinel|cyber' | sort -u | xargs)
if [[ -n $EDR ]]; then done_item "9.2" "EDR 端點防護" PASS "$EDR" "執行中" ""
else done_item "9.2" "EDR 端點防護" WARN "沒認出 EDR 程序" "執行中" ""; fi

# ============================================================
# 類別10 強化檢核 FCB（SOP STEP 22）— 密碼/鎖定等以 FCB 為準
# ============================================================
}
chk_10() {
cat_header "類別10 強化檢核 FCB"

rpt_item "10.1" "FCB 排程"; rpt_cmd "crontab -l 2>/dev/null | grep -i fcb; grep -il fcb /etc/crontab /etc/cron.d/* 2>/dev/null"
if [[ $OS_FAMILY == deb ]] && ! ls /opt/fcb >/dev/null 2>&1; then
    done_item "10.1" "FCB 排程" NA "Debian 系無 FCB 腳本（fcbrhel 僅 RHEL）" "N/A" ""
elif { crontab -l 2>/dev/null; cat /etc/crontab /etc/cron.d/* 2>/dev/null; } | grep -Ev '^\s*#' | grep -qi fcb; then
    done_item "10.1" "FCB 排程" PASS "crontab 有 FCB" "有排程" ""
else
    done_item "10.1" "FCB 排程" FAIL "crontab 無 FCB" "有排程" "# 照 SOP STEP 22：解 /tmp/fcb.tgz 到 /opt 並加 crontab"
fi

rpt_item "10.2" "FCB 最新報告 Non-Compliant"
FCB_LATEST=$(ls -t $FCB_REPORT_GLOB 2>/dev/null | head -1)
if [[ -z $FCB_LATEST ]]; then
    if [[ $OS_FAMILY == deb ]]; then done_item "10.2" "FCB 報告" WARN "Debian 系無 FCB 報告，強化項（密碼/鎖定/稽核）請人工確認" "人工確認" ""
    else done_item "10.2" "FCB 報告" FAIL "找不到 FCB 報告" "有報告且 0 筆 Non" "sh /opt/fcb/fcbrhel.sh"; fi
else
    AGE=$(( ( $(date +%s) - $(stat -c %Y "$FCB_LATEST") ) / 86400 ))
        # 【未查證】FCB 報告格式：排除「Non-Compliant: 數字」這類摘要行，只數單項列
    NON=$(grep 'Non-Compliant' "$FCB_LATEST" 2>/dev/null | grep -Evc 'Non-Compliant\s*[:=]\s*[0-9]+\s*$'); NON=${NON:-0}
    echo "# 報告：$FCB_LATEST（$AGE 天前）" >> "$RPT"; grep 'Non-Compliant' "$FCB_LATEST" >> "$RPT" 2>/dev/null
    if [[ $NON -gt 0 ]]; then
        done_item "10.2" "FCB 報告" FAIL "Non=$NON 筆（報告 $AGE 天前）" "Non=0" "# 見 $FCB_LATEST 的 Non-Compliant 項，照 SOP「修復強化」處理"
    elif [[ $AGE -gt $FCB_MAX_AGE_DAYS ]]; then
        done_item "10.2" "FCB 報告" WARN "報告 $AGE 天前, Non=0" "$FCB_MAX_AGE_DAYS 天內" "sh /opt/fcb/fcbrhel.sh  # 重跑取得新報告"
    else
        done_item "10.2" "FCB 報告" PASS "$AGE 天前, Non=0" "Non=0" ""
    fi
fi

# ============================================================
# 類別11 弱點修補（Word）
# ============================================================
}
chk_11() {
cat_header "類別11 弱點修補"

rpt_item "11.1" "OpenSSH 弱加密"; rpt_cmd "sshd -T 2>/dev/null | grep -E '^(ciphers|macs|kexalgorithms) '"
if command -v sshd >/dev/null; then
    SSHT=$(sshd -T 2>&1); SSHRC=$?
    WEAK=$(grep -E '^(ciphers|macs|kexalgorithms) ' <<<"$SSHT" | cut -d' ' -f2 | tr ',' '\n' \
        | grep -Ei '3des|arcfour|rc4|blowfish|cast128|-cbc|hmac-md5|diffie-hellman-group1-|group-exchange-sha1' | sort -u | xargs)
    if [[ $SSHRC -ne 0 ]] || ! grep -q '^ciphers ' <<<"$SSHT"; then
        done_item "11.1" "OpenSSH 弱加密停用" WARN "sshd -T 失敗，無法判定：$(head -1 <<<"$SSHT")" "sshd -T 正常" "sshd -t  # 先修 sshd_config 語法"
    elif [[ -z $WEAK ]]; then done_item "11.1" "OpenSSH 弱加密停用" PASS "無弱演算法" "無 DES/RC4/CBC/MD5" ""
    else done_item "11.1" "OpenSSH 弱加密停用" FAIL "$WEAK" "無 DES/RC4/CBC/MD5" "# sshd_config 明列 Ciphers/MACs/KexAlgorithms 去掉上列，sshd -t 後 reload"; fi
else done_item "11.1" "OpenSSH 弱加密停用" NA "未裝 sshd" "-" ""; fi

rpt_item "11.2" "Remote Telnet 停用"; rpt_cmd "ss -tlnp | grep -E ':23\b'; systemctl is-active telnet.socket"
if listening 23 || svc_active telnet.socket; then
    done_item "11.2" "Remote Telnet 停用" FAIL "port 23 開著" "停用" "systemctl disable --now telnet.socket"
else done_item "11.2" "Remote Telnet 停用" PASS "port 23 未開" "停用" ""; fi

rpt_item "11.3" "FTP 服務 DH 長度"; rpt_cmd "systemctl is-active vsftpd proftpd"
if svc_active vsftpd || svc_active proftpd || listening 21; then
    done_item "11.3" "FTP DH >= 2048" WARN "有 FTP 服務，憑證/DH 需人工看" ">=2048" ""
else done_item "11.3" "FTP DH >= 2048" PASS "無 FTP 服務" "無服務或>=2048" ""; fi

rpt_item "11.4" "TLS 1.0/1.1 停用"; OLD=""; TESTED=""
if command -v openssl >/dev/null; then
    for p in $TLS_PORTS; do
        # 連實際監聽位址（0.0.0.0/:: 才用 127.0.0.1）
        LA=$(ss -Htln 2>/dev/null | awk -v p=":$p" '$4 ~ p"$" {print $4; exit}'); [[ -z $LA ]] && continue
        LA=${LA%:*}; LA=${LA#[}; LA=${LA%]}; [[ $LA == "*" || $LA == 0.0.0.0 || $LA == "::" ]] && LA=127.0.0.1
        [[ $LA == *:* ]] && LA="[$LA]"
        TESTED+="$p "
        for v in tls1 tls1_1; do
            echo "# openssl s_client -connect $LA:$p -$v" >> "$RPT"
            timeout 5 openssl s_client -connect "$LA:$p" -"$v" -cipher 'DEFAULT@SECLEVEL=0' </dev/null >>"$RPT" 2>&1 && OLD+="$p/$v "
        done
    done
fi
CP=$(update-crypto-policies --show 2>/dev/null)
if ! command -v openssl >/dev/null; then done_item "11.4" "TLS1.0/1.1 停用" NA "未裝 openssl，無法測" "TLS1.2+" ""
elif [[ -z $TESTED ]]; then done_item "11.4" "TLS1.0/1.1 停用" NA "${TLS_PORTS} 沒有服務監聽" "TLS1.2+" ""
elif [[ -n $OLD ]]; then done_item "11.4" "TLS1.0/1.1 停用" FAIL "$OLD" "TLS1.2+" "# 調整該服務 ssl_protocols / SSLProtocol"
elif [[ -n $CP && $CP != LEGACY ]]; then done_item "11.4" "TLS1.0/1.1 停用" WARN "port $TESTED 本機測不到舊版，但本機 crypto-policy=$CP 可能擋住測試端，以弱掃為準" "TLS1.2+" ""
else done_item "11.4" "TLS1.0/1.1 停用" PASS "port $TESTED 無舊版" "TLS1.2+" ""; fi

# ============================================================
# 類別12 人工確認（腳本碰不到）
# ============================================================
}
chk_12() {
cat_header "類別12 人工確認"
done_item "12.1" "WhatsUp 新增裝置/PING/CPU" INFO "請到 WhatsUp 確認" "人工" ""
done_item "12.2" "ArcSight 主機表註記" INFO "請到 ArcSight 確認（syslog 轉送見 8.3）" "人工" ""
done_item "12.3" "伺服器資料表填寫" INFO "請人工確認" "人工" ""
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
.cards{display:grid;grid-template-columns:repeat(6,minmax(0,1fr));gap:10px;margin:16px 0}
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
.PASS{background:#1a7f43}.FAIL{background:#c62828}.WARN{background:#b26a00}.INFO{background:#2a6fb0}.NA{background:#888}.ALL{background:#0C6B37}
.box{display:inline-block;margin-right:8px;white-space:nowrap}
pre{background:#1e2420;color:#dfe8e2;padding:10px;border-radius:4px;overflow:auto;max-height:420px;font-size:12.5px;white-space:pre-wrap;margin:6px 0}
.det td{background:#fbfcfb}.fix{background:#fff7e6;border-left:4px solid #b26a00;padding:6px 10px;margin:6px 0;white-space:pre-wrap;font-family:Consolas,monospace;font-size:13px}
.filters{margin:8px 0 10px}.filters button{margin-right:6px;padding:4px 10px;border:1px solid #b8c7bd;background:#fff;border-radius:14px;cursor:pointer;font-family:inherit}
.filters button.on{background:#0C6B37;color:#fff;border-color:#0C6B37}
.sign{margin-top:22px;display:grid;grid-template-columns:1fr 1fr;gap:10px 30px;font-size:15px}.sign div{border-bottom:1px solid #999;padding:18px 0 4px}
.note{color:#555;font-size:13px}ol.list li{margin:4px 0;cursor:pointer}ol.list li:hover{text-decoration:underline}
#data,#cats,#raw{display:none}
@media print{nav,.filters,.card{display:none}.panel{display:block!important;page-break-after:always}tr.det{display:none}pre{max-height:none}}
</style>
H1
    echo "<title>上線前檢查報告 $(h_esc "$HOST") $(h_esc "$DATE")</title></head><body>"
    echo "<header><h1>伺服器上線前檢查報告</h1><div class=\"sub\">依公司「伺服器上線前檢查表」Linux 欄＋主機組新機安裝 SOP｜檢查工具 v1.3（只讀）｜項次與《伺服器上線前檢查 SOP》第六章、附錄 C 相同</div></header>"
    echo '<nav><button data-p="p1" class="on">1 結論</button><button data-p="p2">2 勾選表</button><button data-p="p3">3 修正建議</button><button data-p="p4">4 指令紀錄</button></nav><main>'
    echo '<section id="p1" class="panel on"><div class="info">'
    echo "<div><b>主機名</b>$(h_esc "$HOST")</div><div><b>IP</b>$(h_esc "${ip_now:--}")</div><div><b>機房</b>$(h_esc "${SITE_NAME:-未知（新網段請問網路組）}")</div>"
    echo "<div><b>OS</b>$(h_esc "$OS_NAME")</div><div><b>檢查時間</b>$(date '+%F %T')</div><div><b>執行帳號</b>$(h_esc "${SUDO_USER:-root}")</div></div>"
    echo '<div id="verdict"></div><div class="cards" id="cards"></div>'
    echo '<h3>要處理的項目（FAIL／WARN）　<a href="#" id="seeall" style="font-size:14px;font-weight:normal">看全部檢查項目 →</a></h3><ol class="list" id="todo"></ol>'
    echo '<p class="note">修正方法見 SOP 第六章同項次；修完重跑一次，全部 PASS 或 N/A 後將本報告附於上線申請單送簽。INFO 為僅收集或需人工確認之項目。</p>'
    echo '<div class="sign"><div>檢查人：</div><div>日期：</div><div>主管簽核：</div><div>日期：</div></div></section>'
    echo '<section id="p2" class="panel"><div class="filters" id="flt"></div><table id="tb"><thead><tr><th data-k="n">#</th><th data-k="id">項次</th><th data-k="cat">類別</th><th data-k="desc">檢查項目</th><th data-k="st">結果</th><th data-k="val">現行值</th><th data-k="exp">合格標準</th></tr></thead><tbody></tbody></table><p class="note">點欄位標題排序（再點反向）；點任一列展開該項的檢查指令與輸出。# 為固定編號，排序後不變。</p></section>'
    echo '<section id="p3" class="panel"><div id="fixes"></div><p class="note">以下僅為建議，腳本不會自動修改。逐條確認不影響 AP、先備份設定檔再執行。</p></section>'
    echo '<section id="p4" class="panel"><p class="note">檢查時實際執行的指令與輸出（SNMP community 已遮罩）。</p><pre id="rawshow"></pre></section></main>'
    echo '<ol id="cats">'
    for i in "${!MENU_NAME[@]}"; do echo "<li>$(h_esc "${MENU_NAME[$i]}")</li>"; done
    echo '</ol><table id="data">'
    for i in "${!R_ID[@]}"; do
        echo "<tr><td>$(h_esc "${R_ID[$i]}")</td><td>$(h_esc "${R_DESC[$i]}")</td><td>$(h_esc "${R_ST[$i]}")</td><td>$(h_esc "${R_VAL[$i]}")</td><td>$(h_esc "${R_EXP[$i]}")</td><td>$(h_esc "${R_FIX[$i]}")</td></tr>"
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
raw.split('\n').forEach(function(L){var m=L.match(/^--- \[(.+?)\] .* ---$/);if(m){cur=m[1];out[cur]=out[cur]||'';return}
 if(/^={10,}/.test(L)){cur=null;return} if(cur!==null)out[cur]+=L+'\n'});
var D=$$('#data tr').map(function(tr,i){var c=$$('td',tr).map(function(td){return td.textContent});
 var maj=parseInt(c[0],10);var st=c[2]==='PASS'||c[2]==='FAIL'||c[2]==='WARN'||c[2]==='INFO'?c[2]:'NA';
 return {n:i+1,id:c[0],cat:maj>0&&cats[maj-1]?maj+' '+cats[maj-1]:'0 環境',desc:c[1],st:st,val:c[3],exp:c[4],fix:c[5],out:out[c[0]]||''}});
var esc=function(s){var d=document.createElement('div');d.textContent=s;return d.innerHTML};
var cnt={PASS:0,FAIL:0,WARN:0,INFO:0,NA:0};D.forEach(function(r){cnt[r.st]++});
$('#verdict').innerHTML=cnt.FAIL?'<div class="verdict v-ng">不合格：'+cnt.FAIL+' 項 FAIL，需修正後重跑</div>':
 '<div class="verdict v-ok">無 FAIL'+(cnt.WARN?'（有 '+cnt.WARN+' 項 WARN 請人工確認）':'')+'</div>';
var lab={ALL:'全部項目',PASS:'合格',FAIL:'不合格',WARN:'注意',INFO:'資訊／人工',NA:'不適用'};cnt.ALL=D.length;
$('#cards').innerHTML=['ALL','FAIL','WARN','PASS','INFO','NA'].map(function(k){return '<div class="card" data-s="'+k+'"><div class="n"><span class="st '+k+'">'+(k==='NA'?'N/A':k==='ALL'?'全部':k)+'</span> '+cnt[k]+'</div><div class="t">'+lab[k]+'（點我看明細）</div></div>'}).join('');
$$('.card').forEach(function(c){c.onclick=function(){show('p2');setF(c.dataset.s)}});
var todo=D.filter(function(r){return r.st==='FAIL'||r.st==='WARN'});
$('#todo').innerHTML=todo.length?todo.map(function(r){return '<li data-n="'+r.n+'"><span class="st '+r.st+'">'+r.st+'</span> 第 '+r.n+' 項｜'+esc(r.id+' '+r.desc)+'：'+esc(r.val)+' → '+esc(r.exp)+'</li>'}).join(''):'<li>沒有</li>';
$$('#todo li[data-n]').forEach(function(li){li.onclick=function(){show('p2');setF('ALL');open(+li.dataset.n)}});
$('#fixes').innerHTML=todo.length?todo.map(function(r){return '<h4><span class="st '+r.st+'">'+r.st+'</span> 第 '+r.n+' 項｜'+esc(r.id+' '+r.desc)+'</h4><div>現行：'+esc(r.val)+'　→　應為：'+esc(r.exp)+'</div>'+(r.fix?'<div class="fix">'+esc(r.fix)+'</div>':'<div class="note">（無自動建議，請依 SOP 第六章 '+esc(r.id)+' 處理）</div>')}).join(''):'<p>沒有需要修正的項目。</p>';
$('#rawshow').textContent=raw;
$('#seeall').onclick=function(e){e.preventDefault();show('p2');setF('ALL')};
var F='ALL',sk='n',sd=1,opened={};
$('#flt').innerHTML=['ALL','FAIL','WARN','PASS','INFO','NA'].map(function(k){return '<button data-f="'+k+'">'+(k==='ALL'?'全部':k==='NA'?'N/A':k)+' '+(k==='ALL'?D.length:cnt[k])+'</button>'}).join('');
$$('#flt button').forEach(function(b){b.onclick=function(){setF(b.dataset.f)}});
function setF(f){F=f;$$('#flt button').forEach(function(b){b.classList.toggle('on',b.dataset.f===f)});draw()}
function key(r,k){if(k==='n')return r.n;if(k==='id'||k==='cat'){var p=(k==='id'?r.id:r.cat).split(/[. ]/);return parseInt(p[0],10)*1000+(parseInt(p[1],10)||0)}
 if(k==='st')return ['FAIL','WARN','INFO','NA','PASS'].indexOf(r.st);return (r[k]||'').toLowerCase()}
function draw(){var rows=D.filter(function(r){return F==='ALL'||r.st===F}).sort(function(a,b){var x=key(a,sk),y=key(b,sk);return (x<y?-1:x>y?1:a.n-b.n)*sd});
 var h='',lastCat=null;rows.forEach(function(r){if(sk==='n'&&sd===1&&F==='ALL'&&r.cat!==lastCat){h+='<tr class="cat"><td colspan="7">類別 '+esc(r.cat)+'</td></tr>';lastCat=r.cat}
  h+='<tr class="row" data-n="'+r.n+'"><td>'+r.n+'</td><td>'+esc(r.id)+'</td><td>'+esc(r.cat)+'</td><td>'+esc(r.desc)+'</td><td><span class="st '+r.st+'">'+(r.st==='NA'?'N/A':r.st)+'</span></td><td>'+esc(r.val)+'</td><td>'+esc(r.exp)+'</td></tr>';
  if(opened[r.n])h+='<tr class="det"><td></td><td colspan="6"><b>檢查指令與輸出</b><pre>'+esc(r.out||'（本項無指令輸出）')+'</pre>'+(r.fix?'<b>修正建議</b><div class="fix">'+esc(r.fix)+'</div>':'')+'</td></tr>'});
 $('#tb tbody').innerHTML=h||'<tr><td colspan="7">沒有符合的項目</td></tr>';
 $$('#tb tr.row').forEach(function(tr){tr.onclick=function(){var n=+tr.dataset.n;opened[n]=!opened[n];draw()}});
 $$('#tb th').forEach(function(th){th.className=th.dataset.k===sk?(sd===1?'asc':'desc'):''})}
function open(n){opened[n]=true;draw();var t=$('#tb tr.row[data-n="'+n+'"]');if(t)t.scrollIntoView({block:'center'})}
$$('#tb th').forEach(function(th){th.onclick=function(){if(sk===th.dataset.k)sd=-sd;else{sk=th.dataset.k;sd=1}draw()}});
function show(p){$$('nav button').forEach(function(b){b.classList.toggle('on',b.dataset.p===p)});$$('.panel').forEach(function(s){s.classList.toggle('on',s.id===p)})}
$$('nav button').forEach(function(b){b.onclick=function(){show(b.dataset.p)}});
setF('ALL');
})();
</script></body></html>
H2
} > "$HTML"
}

# ============================================================
# 執行選取項目（每次執行一個新資料夾，結果互不覆蓋）
# ============================================================
MENU_KEYS=(A B C D E F G H I J K L)
MENU_NAME=("主機識別（主機名/IP/DNS）" "校時（chrony/時區）" "SNMP（community/public）" \
           "防火牆與 SELinux" "帳號與權限（系統帳號/root/AP）" "管理主機 SSH 金鑰" \
           "套件、自動更新、Satellite、MAIL" "稽核紀錄（auditd/history）" "防毒與 EDR" \
           "強化檢核 FCB 報告" "弱點修補（SSH/Telnet/FTP/TLS）" "人工確認清單")
declare -a SEL

run_selected() {   # $1 = 以空白分隔的類別編號，例 "1 3 10"
    R_ID=(); R_DESC=(); R_ST=(); R_VAL=(); R_EXP=(); R_FIX=()
    CNT_PASS=0; CNT_FAIL=0; CNT_WARN=0; CNT_INFO=0; CNT_NA=0
    OUT_DIR=$(mktemp -d "/tmp/golive_${HOST}_$(date +%Y%m%d_%H%M%S)_XXXX") || { echo "無法建立輸出資料夾"; return 1; }
    chmod 700 "$OUT_DIR"
    RPT="$OUT_DIR/GoLive_Report_${HOST}_${DATE}.txt"
    REV="$OUT_DIR/GoLive_Review_${HOST}_${DATE}.txt"
    FIX="$OUT_DIR/GoLive_Fix_${HOST}_${DATE}.sh"
    HTML="$OUT_DIR/GoLive_Report_${HOST}_${DATE}.html"
    { echo "伺服器上線前檢查 v1.3 — ${HOST} — $(date '+%F %T')"; echo "OS: ${OS_NAME} (family=${OS_FAMILY})"
      echo "執行項目：$1"; } > "$RPT"
    resolve_site
    echo -e "\n${C_B}伺服器上線前檢查 v1.3（只讀）${C_0}  ${HOST}  ${OS_NAME}  [${OS_FAMILY}]"
    if [[ $HAS_SYSTEMD == 0 ]]; then
        rpt_item "0.1" "systemd"
        done_item "0.1" "systemd 環境" WARN "沒有 systemd，服務類判定（防火牆/自動更新/各服務）不可靠" "systemd" ""
    fi
    local n; for n in $1; do "chk_$n"; done
    write_outputs
}

letters_to_nums() {  # "ACJ" → "1 3 10"
    local s="${1^^}" out="" i
    for i in "${!MENU_KEYS[@]}"; do [[ $s == *"${MENU_KEYS[$i]}"* ]] && out+="$((i+1)) "; done
    echo "$out"
}

# ============================================================
# 選單（類似 AIX smit：A-L 直接勾、↑↓ 移動、空白勾選、Enter 執行、F3/q 離開）
# ============================================================
draw_menu() {
    local i mark ptr
    printf '\033[H\033[2J'
    echo -e "${C_B} 伺服器上線前檢查 v1.3${C_0}   主機 ${HOST}   ${OS_NAME} [${OS_FAMILY}]"
    echo " ──────────────────────────────────────────────"
    for i in "${!MENU_KEYS[@]}"; do
        [[ ${SEL[$i]} == 1 ]] && mark="${C_G}[x]${C_0}" || mark="[ ]"
        [[ $i -eq $CUR ]] && ptr="${C_Y}>${C_0}" || ptr=" "
        echo -e " $ptr $mark ${C_B}${MENU_KEYS[$i]}${C_0}  ${MENU_NAME[$i]}"
    done
    echo " ──────────────────────────────────────────────"
    echo -e " ${C_C}A-L${C_0} 勾選/取消  ${C_C}↑↓${C_0} 移動  ${C_C}空白${C_0} 勾選  ${C_C}*${C_0} 全選/全不選"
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
                   [[ -z $picks ]] && MSG="還沒勾任何項目（按 A-L 或空白鍵勾選）" ;;
            [a-lA-L]) for i in "${!MENU_KEYS[@]}"; do
                          [[ ${MENU_KEYS[$i]} == "${k^^}" ]] && { SEL[$i]=$(( 1 - ${SEL[$i]} )); CUR=$i; }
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
case "$1" in
    -a|--all) run_selected "$(seq -s' ' 1 ${#MENU_KEYS[@]})" ;;
    -c)       P=$(letters_to_nums "$2")
              if [[ -z $P ]]; then echo "用法：$0 -c ACJ（字母 A-L）"; exit 1; fi
              run_selected "$P" ;;
    -h|--help) echo "用法：$0          進選單"
               echo "      $0 -a       全部執行"
               echo "      $0 -c ACJ   只跑 A、C、J 項"
               for i in "${!MENU_KEYS[@]}"; do echo "        ${MENU_KEYS[$i]}  ${MENU_NAME[$i]}"; done ;;
    "")       if [[ -t 0 ]]; then menu_loop; else run_selected "$(seq -s' ' 1 ${#MENU_KEYS[@]})"; fi ;;
    *)        echo "未知參數 $1，用 -h 看用法"; exit 1 ;;
esac
