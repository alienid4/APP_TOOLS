#!/usr/bin/ksh
# aix_check.ksh v0.2.2 — AIX 事故時段 OS 檢查：唯讀收集原始資料（不安裝、不改設定）
# 用法：ksh aix_check.ksh [-s HH:MM] [-e HH:MM] [-d YYYYMMDD] [-o /tmp] [-m]
#   -m 遮 IP（帶出公司前用）：同一 /24 換成同一個 10.99.N，保留最後一段；127/0/255 開頭不動
#   -s/-e 事故時段；-d 事故日期（預設今天）；-o 輸出上層目錄（預設 /tmp）
# 產出：<o>/aix_check_<host>_<YYYYMMDD_HHMMSS>_<pid>/ 底下 .json＋.html（單檔離線）＋.sha256
# 設計（2026-12-03 裁判＋Antigravity 檢核 13 點）：
#   - ksh 不做數值判讀，只收「指令原文＋時間＋rc」；判讀在網頁 JS／WEBIT3（同一份 JSON）。
#   - 每支指令：單一程式、nice 19、輸出邊寫邊截（dd 上限 512KB，/tmp 不會被灌爆）、
#     逾時先 TERM 再 KILL、看門狗 sleep 收得乾淨。
#   - 易變的先收；累計計數（netstat -s、fcstat、entstat、vmstat -s）頭尾各收一次，網頁算增量。
#   - v0.2.2：有給 -s/-e 時，從系統內建效能錄製檔（/etc/perf/daily/*_YYMMDD.topas）讀出事故前後 30 分鐘
#     的報表（topasout -R summary/disk/adapter/lan，只印到畫面、不寫檔；錄製檔 >200MB、
#     多台檔名對不上、逾時都會停手；這幾項單筆上限放寬到 2MB）；沒給時段或找不到錄製檔就記一筆「略過」並寫明原因。
#   - JSON 跳脫只有一個 awk 函式 e()：\ " < tab 控制字元、>127 的位元組一律轉 \uXXXX（純 ASCII 輸出）。
export LC_ALL=C LANG=C
PATH=/usr/bin:/usr/sbin:/bin:/sbin:/etc:/usr/ucb:$PATH
VER="0.2.2"
S=""; E=""; D=""; OUT=/tmp; MASK=0
usage() { print -r -- "用法：ksh aix_check.ksh [-s HH:MM] [-e HH:MM] [-d YYYYMMDD] [-o /tmp] [-m]"; exit 2; }
while getopts "s:e:d:o:m" o; do
  case $o in s) S=$OPTARG;; e) E=$OPTARG;; d) D=$OPTARG;; o) OUT=$OPTARG;; m) MASK=1;; *) usage;; esac
done
for t in "$S" "$E"; do
  case "$t" in "") ;; [01][0-9]:[0-5][0-9]|2[0-3]:[0-5][0-9]) ;; *) print -r -- "時間格式要 HH:MM（00:00～23:59）"; exit 2;; esac
done
[ -n "$D" ] || D=$(date +%Y%m%d)
case "$D" in 20[0-9][0-9][01][0-9][0-3][0-9]) ;; *) print -r -- "日期格式要 YYYYMMDD"; exit 2;; esac
[ -d "$OUT" ] && [ -w "$OUT" ] || { print -r -- "輸出目錄 $OUT 不存在或不能寫"; exit 2; }
SELF=$0
grep -q '^#@@HTML_HEAD$' "$SELF" 2>/dev/null || { print -r -- "請用 ksh aix_check.ksh 執行（找不到程式本身，無法產生網頁）"; exit 2; }

# 空間檢查：輸出目錄所在檔案系統至少 200MB 可用
FREEKB=$(df -k "$OUT" 2>/dev/null | awk 'NR==2{print $3}')
case "$FREEKB" in ""|*[!0-9]*) FREEKB=0;; esac
[ "$FREEKB" -ge 204800 ] || { print -r -- "$OUT 可用空間不足 200MB（目前 ${FREEKB}KB），不執行"; exit 3; }

umask 077
ulimit -c 0 2>/dev/null   # 子程式異常時不在目前目錄吐 core 檔
H=$(hostname 2>/dev/null | sed 's/\..*//; s/[^A-Za-z0-9_-]/_/g'); [ -n "$H" ] || H=unknown
STAMP=$(date +%Y%m%d_%H%M%S)
OD="$OUT/aix_check_${H}_${STAMP}_$$"
mkdir "$OD" || { print -r -- "建不了輸出目錄 $OD"; exit 2; }
W="$OD/work"
mkdir "$W" || exit 2
BASE="$OD/aix_check_${H}_${STAMP}"
cleanup() { for f in "$W"/*.cpid "$W"/*.sp; do [ -f "$f" ] && kill -9 $(cat "$f") 2>/dev/null; done; [ -n "$W" ] && [ -d "$W" ] && rm -rf "$W"; }
trap 'cleanup' EXIT
trap 'print -r -- "== 中斷，已清掉暫存 =="; cleanup; trap - EXIT; exit 130' INT TERM HUP
UID0=$(id -u 2>/dev/null)
MAXKB=512
N=0

# ---- 跑一支指令：run <id> <逾時秒> <分區> <指令...>（單一程式，不可含管線／轉向） ----
run() {
  id=$1; to=$2; area=$3; shift 3
  N=$((N+1))
  t1=$(date +%Y-%m-%dT%H:%M:%S%z)
  cp=$(whence "$1" 2>/dev/null)
  case "$cp" in
  /*)
    ( nice -n 19 "$@" 2>&1 & c=$!; print -r -- $c > "$W/$id.cpid"; wait $c; print -r -- $? > "$W/$id.rc" ) \
      | dd of="$W/$id.out" bs=1024 count=$MAXKB 2>/dev/null &
    p=$!
    ( sleep "$to" & s=$!; print -r -- $s > "$W/$id.sp"; wait $s
      [ -f "$W/$id.done" ] && exit 0
      : > "$W/$id.to"; c=$(cat "$W/$id.cpid" 2>/dev/null)
      [ -n "$c" ] && kill "$c" 2>/dev/null; sleep 3; [ -n "$c" ] && kill -9 "$c" 2>/dev/null; kill "$p" 2>/dev/null
    ) >/dev/null 2>&1 &
    w=$!
    wait "$p"
    : > "$W/$id.done"
    kill $(cat "$W/$id.sp" 2>/dev/null) 2>/dev/null
    wait "$w" 2>/dev/null
    rc=$(cat "$W/$id.rc" 2>/dev/null); case "$rc" in ""|*[!0-9]*) rc=1;; esac
    [ -f "$W/$id.to" ] && rc=124
    rm -f "$W/$id.cpid" "$W/$id.sp"
    ;;
  *) print -r -- "（這台沒有 $1 這個指令）" > "$W/$id.out"; rc=127;;
  esac
  t2=$(date +%Y-%m-%dT%H:%M:%S%z)
  sz=$(wc -c < "$W/$id.out" 2>/dev/null | tr -d ' '); case "$sz" in ""|*[!0-9]*) sz=0;; esac
  tr=0; [ "$sz" -ge $((MAXKB*1024)) ] && tr=1
  print -r -- "$N|$id|$area|$rc|$t1|$t2|$sz|$tr|$*" >> "$W/index"
  printf '  %3d %-22s rc=%s\n' "$N" "$id" "$rc"
}
note() { N=$((N+1)); t=$(date +%Y-%m-%dT%H:%M:%S%z); print -r -- "$3" > "$W/$1.out"
  print -r -- "$N|$1|$2|0|$t|$t|$(wc -c < "$W/$1.out" | tr -d ' ')|0|（說明，非指令）" >> "$W/index"; printf '  %3d %-22s 略過
' "$N" "$1"; }
hm2m() { h=$(expr "${1%:*}" + 0); m=$(expr "${1#*:}" + 0); print $((h*60+m)); }   # HH:MM → 分鐘（避開 08 被當八進位）
m2hm() { x=$1; [ $x -lt 0 ] && x=0; [ $x -gt 1439 ] && x=1439; printf '%02d%02d' $((x/60)) $((x%60)); }
names() { [ -f "$W/$1.out" ] && grep -E '^[A-Za-z0-9_]+$' "$W/$1.out"; }   # 從前一支指令的輸出取裝置名（不另跑沒逾時保護的子指令）

print -r -- "== aix_check v$VER：$H，事故時段 $D ${S:-（未指定）}～${E:-（未指定）}，輸出 $OD =="
T_START=$(date +%Y-%m-%dT%H:%M:%S%z); T_START_UTC=$(date -u +%Y-%m-%dT%H:%M:%SZ)

# 1 主機身分（快的）
run uname       10 id   uname -a
run uname_ul    10 id   uname -uL
run whoami      10 id   id
run uptime      10 id   uptime
# 2 易變的即時快照（先收）
run vmstat_t    20 cpu  vmstat -wt 1 5
run lparstat_t  20 cpu  lparstat 1 5
run lparstat_h  20 cpu  lparstat -h 1 2
run iostat_d    30 disk iostat -DlT 1 3
run netstat_an  30 net  netstat -an
run ps_t1       20 who  ps -eo pid,ppid,user,time,etime,pcpu,vsz,args
run ps_aux      20 who  ps aux
# 3 累計計數 第一次（T1）
run adp_names   10 disk lsdev -Cc adapter -S a -F name
run netstat_s_1 20 net  netstat -s
run netstat_m_1 20 net  netstat -m
run vmstat_s_1  10 mem  vmstat -s
run vmstat_f_1  10 cpu  vmstat -f
for a in $(names adp_names | grep '^fcs'); do run "fcstat_${a}_1" 20 disk fcstat "$a"; done
for a in $(names adp_names | grep '^ent'); do run "entstat_${a}_1" 20 net entstat -d "$a"; done
sleep 5
run ps_t2       20 who  ps -eo pid,ppid,user,time,etime,pcpu,vsz,args
# 4 錯誤與事件
MM=$(print -r -- "$D" | cut -c5-6); DD=$(print -r -- "$D" | cut -c7-8); YY=$(print -r -- "$D" | cut -c3-4)
run errpt       30 err  errpt -s "${MM}${DD}0000${YY}"
run errpt_a     30 err  errpt -a -s "${MM}${DD}0000${YY}"
run errpt_all   30 err  errpt
run alog_cons   20 err  alog -o -t console
run syslog_conf 10 evt  cat /etc/syslog.conf
run last        20 evt  last
run crontab     10 evt  crontab -l
# 5 組態與狀態
run lparstat_i  20 id   lparstat -i
run sys0        10 id   lsattr -El sys0
run vmstat_v    10 mem  vmstat -v
run lsps        10 mem  lsps -a
run svmon_g     20 mem  svmon -G
run ipcs        20 lim  ipcs -a
run limits      10 lim  cat /etc/security/limits
run lspath      10 disk lspath
run lsdev_disk  10 disk lsdev -Cc disk
run lsdev_adp   10 disk lsdev -Cc adapter
run lsvg_o      20 disk lsvg -o
for v in $(names lsvg_o); do run "lsvg_${v}" 20 disk lsvg "$v"; run "lsvgl_${v}" 20 disk lsvg -l "$v"; done
run mount       10 disk mount
run bootlist    10 disk bootlist -m normal -o
run netstat_rn  10 net  netstat -rn
run netstat_in  10 net  netstat -in
run resolv      10 net  cat /etc/resolv.conf
run no_a        20 cfg  no -a
run vmo         20 cfg  vmo -a
run ioo         20 cfg  ioo -a
run schedo      20 cfg  schedo -a
run lssrc       20 svc  lssrc -a
run ctrmc       10 svc  lssrc -s ctrmc
run xntpd       10 clk  lssrc -ls xntpd
run ntpq        15 clk  ntpq -pn
run perf_etc    10 rec  ls -l /etc/perf/daily
run perf_var    10 rec  ls -l /var/perf/daily
run lslpp_h     60 cfg  lslpp -h
run oslevel     60 id   oslevel -s
run df          20 disk df -g
# 6 累計計數 第二次（T2）
run netstat_s_2 20 net  netstat -s
run netstat_m_2 20 net  netstat -m
run vmstat_s_2  10 mem  vmstat -s
run vmstat_f_2  10 cpu  vmstat -f
for a in $(names adp_names | grep '^fcs'); do run "fcstat_${a}_2" 20 disk fcstat "$a"; done
for a in $(names adp_names | grep '^ent'); do run "entstat_${a}_2" 20 net entstat -d "$a"; done
# 7 事故時段的效能錄製（放在 T2 之後，不拉長頭尾計數的間隔；只讀、不寫檔）
#   -i 5 是 topasout -R 允許的最小值（IBM 文件），短於 5 分鐘的尖峰會被平均掉，秒級閃斷要看 errpt＼console。
YMD=$(print -r -- "$D" | cut -c3-8); TF=""; TFN=0; TFL=""
PRC=$(awk -F'|' '$2=="perf_etc"{print $4}' "$W/index" 2>/dev/null)
if [ "$PRC" != 124 ]; then
  for f in /etc/perf/daily/${H}_${YMD}.topas; do [ -f "$f" ] && [ -s "$f" ] && [ -r "$f" ] && TF=$f; done
  if [ -z "$TF" ]; then
    for f in /etc/perf/daily/*_${YMD}.topas /var/perf/daily/*_${YMD}.topas /etc/perf/daily/xmwlm.${YMD} /var/perf/daily/xmwlm.${YMD}; do
      [ -f "$f" ] && [ -s "$f" ] && [ -r "$f" ] && { TFN=$((TFN+1)); TFL="$TFL $f"; TF=$f; }
    done
    [ $TFN -gt 1 ] && TF=""
  fi
fi
TFKB=0; [ -n "$TF" ] && TFKB=$(ls -l "$TF" 2>/dev/null | awk '{print int($5/1024)}'); case "$TFKB" in ""|*[!0-9]*) TFKB=0;; esac
if [ -z "$S" ] || [ -z "$E" ]; then
  note topas_skip rec "沒有給事故時段（-s/-e），不讀效能錄製檔"
elif [ "$PRC" = 124 ]; then
  note topas_skip rec "列 /etc/perf/daily 逾時（可能掛 NFS 卡住），不讀效能錄製檔"
elif [ $TFN -gt 1 ]; then
  note topas_skip rec "$D 有多個錄製檔、主機名對不上 ${H}，為避免讀錯機器不讀：$TFL"
elif [ -z "$TF" ]; then
  note topas_skip rec "預設位置（/etc/perf/daily、/var/perf/daily）找不到 $D 的錄製檔：可能沒開 xmwlm／topasrec，或錄到別的目錄、已被壓縮"
elif [ "$TFKB" -gt 204800 ]; then
  note topas_skip rec "錄製檔 $TF 超過 200MB（${TFKB}KB），怕拖累出事中的正式機，不讀；需要時事後另跑 topasout"
else
  SM=$(hm2m "$S"); EM=$(hm2m "$E"); TNOTE=""
  [ $EM -lt $SM ] && { EM=1439; TNOTE="事故跨午夜：本次只讀到 23:59，隔天部分請用 -d 隔天日期 -s 00:00 再跑一次。"; }
  [ $((SM-30)) -lt 0 ] && TNOTE="${TNOTE}事故前 30 分鐘落在前一天，前一天部分請用 -d 前一天另跑。"
  TB=$(m2hm $((SM-30))); TE=$(m2hm $((EM+30)))
  note topas_info rec "錄製檔 $TF（${TFKB}KB），讀 $TB～$TE（事故前後各 30 分鐘），5 分鐘平均。當天檔案還在錄，事故剛結束就跑的話最後幾分鐘可能還沒寫進檔。${TNOTE}"
  MAXKB=2048
  for r in summary disk adapter lan; do
    run "topas_$r" 120 rec topasout -R "$r" -i 5 -b "$TB" -e "$TE" "$TF"
    [ -f "$W/topas_$r.to" ] && { note topas_stop rec "topasout 逾時 120 秒，後面的錄製報表不跑了（保護正式機）"; break; }
  done
  MAXKB=512
fi
T_END=$(date +%Y-%m-%dT%H:%M:%S%z)

# ---- 組 JSON（唯一跳脫點：awk 函式 e） ----
AWKE='BEGIN{bs=sprintf("%c",92); q=sprintf("%c",34); for(i=1;i<32;i++) C[sprintf("%c",i)]=1; C[sprintf("%c",127)]=1; for(i=128;i<256;i++) X[sprintf("%c",i)]=sprintf("%02x",i)}
function e(s,  o,i,c,n){o=""; n=length(s); for(i=1;i<=n;i++){c=substr(s,i,1); if(c==bs) o=o bs bs; else if(c==q) o=o bs q; else if(c=="<") o=o bs "u003c"; else if(c=="\t") o=o bs "t"; else if(c in X) o=o bs "u00" X[c]; else if(c in C) ; else o=o c} return o}'
# 遮 IP：逐行（fold 之前，IP 不會被切斷）；對照表存在工作目錄，跑完隨工作目錄刪除
AWKM='BEGIN{while((getline l < mf)>0){split(l,a," "); M[a[1]]=a[2]; n++}}
{o=""; s=$0; while(match(s,/[0-9]+[.][0-9]+[.][0-9]+[.][0-9]+/)){ip=substr(s,RSTART,RLENGTH); split(ip,q,"."); k=q[1] "." q[2] "." q[3]
 if(q[1]<10||q[1]=="127"||q[1]=="0"||q[1]=="255"||q[1]>255||q[2]>255||q[3]>255||q[4]>255) r=ip; else {if(!(k in M)){n++; M[k]="10.99." n; print k, M[k] >> mf; close(mf)} r=M[k] "." q[4]}
 o=o substr(s,1,RSTART-1) r; s=substr(s,RSTART+RLENGTH)} print o s}'
mask() { case "$MASK:$2" in 1:lslpp*|1:oslevel*|0:*) cat "$1";; *) awk -v mf="$W/ipmap" "$AWKM" "$1";; esac; }
jesc() { mask "$1" "$2" 2>/dev/null | fold -b -w 2000 | awk "$AWKE"'{printf "%s%sn", e($0), bs}'; }
jstr() { print -r -- "$1" | awk "$AWKE"'{printf "%s%s", (NR>1 ? bs "n" : ""), e($0)}'; }
{
  printf '{"schema":"aix_check/1","rule_version":"rules-2026.12-01","tool_version":"%s","fold":2000,"max_kb":%s,"ip_masked":%s,' "$VER" "$MAXKB" "$([ $MASK = 1 ] && print true || print false)"
  printf '"host":"%s","is_root":%s,"tz":"%s",' "$(jstr "$H")" "$([ "$UID0" = 0 ] && print true || print false)" "$(jstr "${TZ:-}")"
  printf '"incident":{"date":"%s","start":"%s","end":"%s"},' "$D" "$S" "$E"
  printf '"run":{"start":"%s","start_utc":"%s","end":"%s","user":"%s"},"items":[' "$T_START" "$T_START_UTC" "$T_END" "$(jstr "$(id -un 2>/dev/null)")"
  first=1
  while IFS='|' read -r n id area rc t1 t2 sz tr cmd; do
    [ $first = 1 ] || printf ','; first=0
    printf '{"no":%s,"id":"%s","area":"%s","rc":%s,"t1":"%s","t2":"%s","bytes":%s,"truncated":%s,"cmd":"%s","out":"' \
      "$n" "$(jstr "$id")" "$area" "$rc" "$t1" "$t2" "$sz" "$([ "$tr" = 1 ] && print true || print false)" "$(jstr "$cmd")"
    jesc "$W/$id.out" "$id"
    printf '"}'
  done < "$W/index"
  printf ']}\n'
} > "$BASE.json"

# ---- 組 HTML（JSON 原樣內嵌；JSON 內已無 < 字元，不會破版） ----
{
  sed -n '/^#@@HTML_HEAD$/,/^#@@HTML_MID$/p' "$SELF" | sed '1d;$d'
  cat "$BASE.json"
  sed -n '/^#@@HTML_MID$/,/^#@@HTML_END$/p' "$SELF" | sed '1d;$d'
} > "$BASE.html"
if [ -n "$(whence csum 2>/dev/null)" ]; then csum -h SHA256 "$BASE.json" "$BASE.html" > "$BASE.sha256" 2>/dev/null; fi
chmod 600 "$OD"/aix_check_* 2>/dev/null
print -r -- "== 完成：$N 支指令。用瀏覽器開 $BASE.html（原始資料 $BASE.json） =="
[ -s "$BASE.sha256" ] && cat "$BASE.sha256"
exit 0
#@@HTML_HEAD
<!doctype html><html lang="zh-Hant"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>AIX 檢查原始資料</title>
<style>
:root{color-scheme:dark;--bg:#081210;--card:#101c19;--ink:#e4efe9;--muted:#7f988e;--line:rgba(255,255,255,.08);--brand:#2fd6ac;--warn:#ffb867;--bad:#ff6b6b}
body{margin:0;background:var(--bg);color:var(--ink);font:14px/1.5 "Microsoft JhengHei","Noto Sans TC",sans-serif}
.wrap{max-width:1300px;margin:0 auto;padding:16px}
.top{display:flex;gap:10px;flex-wrap:wrap;align-items:center;padding:12px 14px;border:1px solid var(--line);border-radius:12px;background:var(--card)}
.chip{padding:2px 10px;border:1px solid var(--line);border-radius:999px;font-size:12px;color:var(--muted)}
.kpi{display:flex;gap:10px;margin:12px 0;flex-wrap:wrap}
.k{flex:1;min-width:120px;padding:12px;border:1px solid var(--line);border-radius:12px;background:var(--card);cursor:pointer}
.k b{display:block;font-size:24px;font-family:"Space Grotesk",Consolas,sans-serif}
.k.ok b{color:var(--brand)}.k.w b{color:var(--warn)}.k.r b{color:var(--bad)}
input{background:#0d1a17;color:var(--ink);border:1px solid var(--line);border-radius:8px;padding:6px 10px;width:260px}
table{width:100%;border-collapse:collapse;font-size:13px}
th{text-align:left;padding:8px;border-bottom:1px solid var(--line);color:var(--muted);cursor:pointer;white-space:nowrap}
th.asc:after{content:" ▲"}th.desc:after{content:" ▼"}
td{padding:7px 8px;border-bottom:1px solid rgba(255,255,255,.05)}
tbody tr{cursor:pointer}tbody tr:hover{background:rgba(47,214,172,.06)}
.rc0{color:var(--brand)}.rcx{color:var(--bad)}.rct{color:var(--warn)}
pre{white-space:pre-wrap;word-break:break-all;background:#060d0b;border:1px solid var(--line);border-radius:10px;padding:10px;font:12px/1.4 Consolas,monospace;max-height:60vh;overflow:auto}
.modal{position:fixed;inset:0;background:rgba(0,0,0,.6);display:none;align-items:center;justify-content:center}
.modal.on{display:flex}.box{width:min(1000px,95vw);max-height:90vh;overflow:auto;background:var(--card);border-radius:14px;padding:16px;border:1px solid var(--line)}
button{background:none;border:1px solid var(--line);color:var(--ink);border-radius:8px;padding:3px 10px;cursor:pointer;float:right}
</style></head><body><div class="wrap">
<script type="application/json" id="data">
#@@HTML_MID
</script>
<div class="top" id="top"></div>
<div class="kpi" id="kpi"></div>
<div><input id="q" placeholder="搜尋指令或輸出內容"></div>
<table id="t"><thead><tr><th data-k="no">項次</th><th data-k="area">分區</th><th data-k="cmd">指令</th><th data-k="rc">結果</th><th data-k="bytes">大小</th><th data-k="t1">時間</th></tr></thead><tbody></tbody></table>
</div>
<div class="modal" id="m"><div class="box"><button onclick="m.classList.remove('on')">關閉</button><div id="mb"></div></div></div>
<script>
const D=JSON.parse(document.getElementById("data").textContent);
const AREA={id:"主機身分",cpu:"CPU",mem:"記憶體",who:"誰在用",disk:"磁碟與路徑",net:"網路與連線",err:"錯誤",evt:"事件",clk:"時鐘",svc:"服務",lim:"上限",cfg:"組態",rec:"錄製資料"};
const esc=s=>String(s).replace(/[&<>"]/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;"})[c]);
const rcTxt=r=>r.truncated&&r.rc>=128?'<span class="rct">截斷（輸出超過上限，指令被停下）</span>':r.rc===0?'<span class="rc0">成功</span>':r.rc===124?'<span class="rct">逾時</span>':r.rc===127?'<span class="rcx">沒有這個指令</span>':'<span class="rcx">失敗（'+esc(r.rc)+'）</span>';
document.getElementById("top").innerHTML=`<b>AIX 檢查原始資料</b><span class="chip">${esc(D.host)}</span><span class="chip">事故 ${esc(D.incident.date)} ${esc(D.incident.start||"未指定")}～${esc(D.incident.end||"未指定")}</span><span class="chip">收集 ${esc(D.run.start)} ～ ${esc(D.run.end)}（UTC ${esc(D.run.start_utc)}）</span><span class="chip">執行者 ${esc(D.run.user)}${D.is_root?"（root）":"（非 root，部分項目可能看不到）"}</span><span class="chip">${esc(D.schema)}・${esc(D.rule_version)}・工具 v${esc(D.tool_version)}</span>`;
const groups={all:D.items,ok:D.items.filter(r=>r.rc===0),fail:D.items.filter(r=>r.rc!==0&&r.rc!==124),to:D.items.filter(r=>r.rc===124),cut:D.items.filter(r=>r.truncated)};
let view=groups.all,sortK="no",dir=1;
document.getElementById("kpi").innerHTML=[["all","全部指令",""],["ok","成功","ok"],["fail","失敗／沒有指令","r"],["to","逾時","w"],["cut","輸出被截斷","w"]].map(([k,l,c])=>`<div class="k ${c}" data-g="${k}"><b>${groups[k].length}</b>${l}</div>`).join("");
document.querySelectorAll(".k").forEach(e=>e.onclick=()=>{view=groups[e.dataset.g];draw()});
document.querySelectorAll("th").forEach(th=>th.onclick=()=>{const k=th.dataset.k;dir=sortK===k?-dir:1;sortK=k;document.querySelectorAll("th").forEach(x=>x.className="");th.className=dir>0?"asc":"desc";draw()});
document.getElementById("q").oninput=draw;
function draw(){const q=document.getElementById("q").value.toLowerCase();
 const rows=view.filter(r=>!q||(r.cmd+r.out).toLowerCase().includes(q)).sort((a,b)=>{const x=a[sortK],y=b[sortK];return (typeof x==="number"?x-y:String(x).localeCompare(String(y)))*dir});
 const tb=document.querySelector("#t tbody");tb.innerHTML="";
 rows.forEach(r=>{const tr=document.createElement("tr");tr.innerHTML=`<td>${r.no}</td><td>${esc(AREA[r.area]||r.area)}</td><td>${esc(r.cmd)}</td><td>${rcTxt(r)}</td><td>${(r.bytes/1024).toFixed(1)} KB${r.truncated?"（截斷）":""}</td><td>${esc(String(r.t1).slice(11,19))}</td>`;tr.onclick=()=>show(r);tb.appendChild(tr)});}
function show(r){document.getElementById("mb").innerHTML=`<h3>${r.no}. ${esc(r.cmd)}</h3><div>${rcTxt(r)}・${esc(r.t1)} ～ ${esc(r.t2)}・${r.bytes} bytes${r.truncated?"（只留前 "+D.max_kb+"KB）":""}</div><pre>${esc(r.out)}</pre>`;m.classList.add("on")}
draw();
</script></body></html>
#@@HTML_END
