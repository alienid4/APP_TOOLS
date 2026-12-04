#!/usr/bin/ksh
# aix_check.ksh v0.2.2 — AIX 事故時段 OS 檢查：唯讀收集原始資料（不安裝、不改設定）
# 用法：ksh aix_check.ksh [-s HH:MM] [-e HH:MM] [-d YYYYMMDD] [-o /tmp] [-m]
#   -m 遮 IP（帶出公司前用）：同一 /24 換成同一個 10.99.N，保留最後一段；三段網段（netstat -in／-rn）整段換、兩段接 / 的換成 10.2xx；
#      1～9 開頭（版本號）、127、0 開頭不動；lslpp、oslevel 不遮
#   -s/-e 事故時段；-d 事故日期（預設今天）；-o 輸出上層目錄（預設 /tmp）
# 產出：<o>/aix_check_<host>_<YYYYMMDD_HHMMSS>_<pid>/ 底下 .json＋.html（單檔離線）＋.sum（檢查碼：有 openssl 用 SHA-256，否則 csum SHA1）
# 設計（2026-12-03 裁判＋Antigravity 檢核 13 點）：
#   - ksh 不做數值判讀，只收「指令原文＋時間＋rc」；判讀在網頁 JS／WEBIT3（同一份 JSON）。
#   - 每支指令：單一程式、nice 19、輸出邊寫邊截（head -c 上限 512KB，/tmp 不會被灌爆）、
#     逾時先 TERM 再 KILL、看門狗 sleep 收得乾淨。
#   - 易變的先收；累計計數（netstat -s、fcstat、entstat、vmstat -s）頭尾各收一次，網頁算增量。
#   - v0.2.2：有給 -s/-e 時，從系統內建效能錄製檔（/etc/perf/daily/*_YYMMDD.topas）讀出事故前後 30 分鐘
#     的報表（topasout -R summary/disk/adapter/lan，只印到畫面、不寫檔；錄製檔 >200MB、
#     多台檔名對不上、逾時都會停手；這幾項單筆上限放寬到 2MB）；沒給時段或找不到錄製檔就記一筆「略過」並寫明原因。
#   - JSON 跳脫只有一個 awk 函式 e()：\ " < tab 控制字元、>127 的位元組一律轉 \uXXXX（純 ASCII 輸出）。
export LC_ALL=C LANG=C
PATH=/usr/bin:/usr/sbin:/bin:/sbin:/etc:/usr/ucb:$PATH
VER="0.3.0"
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
      | head -c $((MAXKB*1024)) > "$W/$id.out" 2>/dev/null &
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
function mp(k){if(!(k in M)){n++; M[k]="10.99." n; print k, M[k] >> mf; close(mf)} return M[k]}
{o=""; s=$0; while(match(s,/[0-9]+([.][0-9]+)+/)){t=substr(s,RSTART,RLENGTH); nx=substr(s,RSTART+RLENGTH,1); c=split(t,q,"."); r=t; ok=(q[1]>=10&&q[1]!=127&&q[1]<255&&q[2]<=255)
 if(c>=4&&ok&&q[3]<=255&&q[4]<=255){r=mp(q[1] "." q[2] "." q[3]) "." q[4]; for(i=5;i<=c;i++) r=r "." q[i]}
 else if(c==3&&ok&&q[3]<=255) r=mp(q[1] "." q[2] "." q[3])
 else if(c==2&&ok&&nx=="/"){k=q[1] "." q[2] ".x"; if(!(k in M)){n++; M[k]="10." (200+n%50); print k, M[k] >> mf; close(mf)} r=M[k]}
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
# 檢查碼：AIX 7.2 的 csum 只有 MD5／SHA1（IBM 文件），有 openssl 就用 SHA-256
if [ -n "$(whence openssl 2>/dev/null)" ] && openssl dgst -sha256 "$BASE.json" "$BASE.html" > "$BASE.sum" 2>/dev/null && [ -s "$BASE.sum" ]; then :
elif [ -n "$(whence csum 2>/dev/null)" ]; then { print -r -- "SHA1"; csum -h SHA1 "$BASE.json" "$BASE.html"; } > "$BASE.sum" 2>/dev/null
fi
[ -s "$BASE.sum" ] || { rm -f "$BASE.sum"; print -r -- "（這台沒有 openssl／csum，未產生檢查碼）"; }
chmod 600 "$OD"/aix_check_* 2>/dev/null
print -r -- "== 完成：$N 支指令。用瀏覽器開 $BASE.html（原始資料 $BASE.json） =="
[ -s "$BASE.sum" ] && cat "$BASE.sum"
exit 0
#@@HTML_HEAD
<!doctype html><html lang="zh-Hant"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>AIX 事故時段 OS 檢查</title>
<style>
:root{color-scheme:dark;--bg:#081210;--card:#101c19;--ink:#e4efe9;--muted:#7f988e;--line:rgba(255,255,255,.08);--brand:#2fd6ac;--warn:#ffb867;--bad:#ff6b6b;--blue:#7fb3ea;--gray:#8a9a94}
body{margin:0;background:var(--bg);color:var(--ink);font:14px/1.5 "Microsoft JhengHei","Noto Sans TC",sans-serif}
.wrap{max-width:1300px;margin:0 auto;padding:16px}
.top{display:flex;gap:8px;flex-wrap:wrap;align-items:center;padding:12px 14px;border:1px solid var(--line);border-radius:12px;background:var(--card)}
.chip{padding:2px 10px;border:1px solid var(--line);border-radius:999px;font-size:12px;color:var(--muted)}
.tabs{display:flex;gap:4px;margin:12px 0;flex-wrap:wrap}.tabs button{background:var(--card);border:1px solid var(--line);color:var(--muted);border-radius:8px;padding:6px 14px;cursor:pointer}
.tabs button.on{color:var(--bg);background:var(--brand);border-color:var(--brand)}
.pane{display:none}.pane.on{display:block}
.kpi{display:flex;gap:10px;margin:12px 0;flex-wrap:wrap}
.k{flex:1;min-width:120px;padding:12px;border:1px solid var(--line);border-radius:12px;background:var(--card);cursor:pointer}
.k b{display:block;font-size:26px;font-family:"Space Grotesk",Consolas,sans-serif}
.k.red b{color:var(--bad)}.k.yellow b{color:var(--warn)}.k.blue b{color:var(--blue)}.k.gray b{color:var(--gray)}.k.green b{color:var(--brand)}
.box{padding:12px 14px;border:1px solid var(--line);border-radius:12px;background:var(--card);margin:10px 0}
.box h3{margin:0 0 6px;font-size:15px}
input{background:#0d1a17;color:var(--ink);border:1px solid var(--line);border-radius:8px;padding:6px 10px;width:260px}
table{width:100%;border-collapse:collapse;font-size:13px}
th{text-align:left;padding:8px;border-bottom:1px solid var(--line);color:var(--muted);cursor:pointer;white-space:nowrap}
th.asc:after{content:" ▲"}th.desc:after{content:" ▼"}
td{padding:7px 8px;border-bottom:1px solid rgba(255,255,255,.05);vertical-align:top}
tbody tr{cursor:pointer}tbody tr:hover{background:rgba(47,214,172,.06)}
.L{display:inline-block;min-width:44px;text-align:center;border-radius:6px;padding:0 6px;font-size:12px}
.L.red{background:rgba(255,107,107,.18);color:var(--bad)}.L.yellow{background:rgba(255,184,103,.18);color:var(--warn)}.L.blue{background:rgba(127,179,234,.18);color:var(--blue)}.L.gray{background:rgba(138,154,148,.18);color:var(--gray)}.L.green{background:rgba(47,214,172,.14);color:var(--brand)}
pre{white-space:pre-wrap;word-break:break-all;background:#060d0b;border:1px solid var(--line);border-radius:10px;padding:10px;font:12px/1.4 Consolas,monospace;max-height:55vh;overflow:auto}
.modal{position:fixed;inset:0;background:rgba(0,0,0,.6);display:none;align-items:center;justify-content:center}
.modal.on{display:flex}.mbox{width:min(1000px,95vw);max-height:90vh;overflow:auto;background:var(--card);border-radius:14px;padding:16px;border:1px solid var(--line)}
.x{background:none;border:1px solid var(--line);color:var(--ink);border-radius:8px;padding:3px 10px;cursor:pointer;float:right}
.foot{color:var(--muted);font-size:12px;margin-top:14px}
</style></head><body><div class="wrap">
<script type="application/json" id="data">
#@@HTML_MID
</script>
<div class="top" id="top"></div>
<div class="tabs" id="tabs"></div>
<div class="pane" id="p0"></div><div class="pane" id="p1"></div><div class="pane" id="p2"></div><div class="pane" id="p3"></div><div class="pane" id="p4"></div><div class="pane" id="p5"></div>
<div class="foot" id="foot"></div>
</div>
<div class="modal" id="m"><div class="mbox"><button class="x" onclick="m.classList.remove('on')">關閉</button><div id="mb"></div></div></div>
<script>
//@@JUDGE_START
// aix_check 判讀（純程式規則，不用 AI）。同一份給報告網頁與離線測試；WEBIT3 日後照同一份 RULES。
// 等級：red＝影響或即將影響營運；yellow＝要排程處理或趨勢變壞；blue＝設定差異／提醒；gray＝查不到（盲區）；green＝這項沒看到異常。
// v0.3 檢核（Antigravity 15 點）後：每項一定產出（查不到就灰，項次不飄）；截斷的證據不給綠；事後收集要明講只代表收集當下。
const RULES={version:"rules-2026.12-03",
 cpu_idle:{red:5,yellow:15}, runq_per_lcpu:{red:2,yellow:1}, entc_capped:{red:95},  app_free:{red:0.5},
 pgsp_pct:{red:90,yellow:70}, page_io_per_s:{red:100,yellow:1}, sr_fr:{yellow:4},
 fs_pct:{red:98,yellow:90}, fs_ipct:{red:98,yellow:90},
 disk_serv_ms:{red:50,yellow:20}, disk_busy_pct:{yellow:90},
 retrans_pct:{red:3,yellow:1}, retrans_min_pkts:100, close_wait:{red:200,yellow:50}, syn_rcvd:{yellow:100},
 ntp_offset_ms:{yellow:1000}, late_collect_min:15};
const RULE_NOTE="門檻為起始值（【推論】業界常用經驗值，非 IBM 官方）；收滿 2 週正常日資料後改成「平常尖峰×1.5～2」。數字一律「≥ 門檻」就算。時間以台灣時區（+08:00）計算。";

function num(s){if(s==null)return NaN;s=String(s).trim().replace(/%$/,"");const m=s.match(/^(-?[\d.]+)([KMGT]?)$/);if(!m)return NaN;return parseFloat(m[1])*({"":1,K:1e3,M:1e6,G:1e9,T:1e12})[m[2]]}
// iostat 服務時間：預設毫秒；≥1 秒時 AIX 會帶 S（秒）、更久帶 M／H
function ms(s){if(s==null)return NaN;const m=String(s).trim().match(/^([\d.]+)([SHM]?)$/);if(!m)return NaN;return parseFloat(m[1])*({"":1,S:1e3,M:6e4,H:36e5})[m[2]]}
const avg=a=>{a=a.filter(isFinite);return a.length?a.reduce((x,y)=>x+y,0)/a.length:NaN}, max=a=>{a=a.filter(isFinite);return a.length?Math.max(...a):NaN};
const r1=x=>isFinite(x)?Math.round(x*10)/10:"—";
function lvl(v,t,low){
 if(!isFinite(v))return"gray";
 if(low){if(t.red!=null&&v<t.red)return"red";if(t.yellow!=null&&v<t.yellow)return"yellow";return"green"}
 if(t.red!=null&&v>=t.red)return"red";if(t.yellow!=null&&v>=t.yellow)return"yellow";return"green"}
const ORDER=["red","yellow","blue","gray","green"];
const worst=ls=>ORDER.find(l=>ls.includes(l))||"green";
const tw=d=>{const x=new Date(+d+8*3600e3);const p=n=>String(n).padStart(2,"0");return`${x.getUTCFullYear()}/${p(x.getUTCMonth()+1)}/${p(x.getUTCDate())} ${p(x.getUTCHours())}:${p(x.getUTCMinutes())}`};
const runStart=D=>{const s=D.run&&D.run.start;return s?new Date(s.slice(0,19)+"+08:00"):null};
const incTime=(D,hm)=>{const d=D.incident&&D.incident.date;if(!d)return null;return new Date(`${d.slice(0,4)}-${d.slice(4,6)}-${d.slice(6,8)}T${hm||"00:00"}:00+08:00`)};

function judge(D){
 const I={};(D.items||[]).forEach(it=>I[it.id]=it);
 const ok=id=>!!(I[id]&&I[id].rc===0&&typeof I[id].out==="string");
 const out=id=>ok(id)?I[id].out:"";
 const C=[];
 const add=(area,name,level,value,ref,rule,ev,detail)=>{ev=ev.filter(e=>I[e]);
  const cut=ev.filter(e=>I[e].truncated);
  if(cut.length&&level==="green"){level="gray";value+="（輸出被截斷，只看到前段，不能算正常）"}
  C.push({area,name,level,value:String(value),ref,rule,ev,detail:detail||""})};
 const gray=(area,name,why,ev)=>add(area,name,"gray",why,"","",ev);

 // CPU：vmstat -wt 1 5（第一筆是開機以來平均，略過）
 const vrows=out("vmstat_t").split("\n").filter(l=>/^\s*\d+\s+\d+\s+\d+/.test(l)).map(l=>l.trim().split(/\s+/)).filter(r=>r.length>=17);
 const vs=vrows.length>1?vrows.slice(1):vrows;
 const lcpu=num((out("vmstat_t").match(/lcpu=(\d+)/)||out("lparstat_t").match(/lcpu=(\d+)/)||[])[1]);
 if(vs.length){
  const g=i=>avg(vs.map(r=>num(r[i])));const id=g(15),us=g(13),sy=g(14),wa=g(16),rq=g(0);
  add("CPU","CPU 閒置",lvl(id,RULES.cpu_idle,true),`閒置 ${r1(id)}%（使用者 ${r1(us)}、系統 ${r1(sy)}、等 I/O ${r1(wa)}）`,`紅 <${RULES.cpu_idle.red}%、黃 <${RULES.cpu_idle.yellow}%`,`vmstat 取樣 ${vs.length} 次平均（略過開機以來那筆）`,["vmstat_t"]);
  const q=rq/lcpu;
  add("CPU","等 CPU 的程式數",isFinite(q)?lvl(q,RULES.runq_per_lcpu):"gray",`平均 ${r1(rq)} 個／邏輯 CPU ${isFinite(lcpu)?lcpu:"?"} 顆`,`紅 ≥${RULES.runq_per_lcpu.red} 倍、黃 ≥${RULES.runq_per_lcpu.yellow} 倍邏輯 CPU`,"vmstat r 欄；SMT 下邏輯 CPU 多於實體，共用 CPU 另看「共用 CPU 池」",["vmstat_t"]);
  const pg=g(5)+g(6),fr=g(7),sr=g(8);const ratio=fr>0?sr/fr:(sr>0?Infinity:0);
  add("記憶體","換頁與記憶體回收",worst([lvl(pg,RULES.page_io_per_s),ratio>=RULES.sr_fr.yellow?"yellow":"green"]),`換頁進出 ${r1(pg)} 頁/秒（讀回 ${r1(g(5))}、寫出 ${r1(g(6))}）、掃描/回收比 ${ratio===Infinity?"只掃不回收":r1(ratio)}`,`換頁進出紅 ≥${RULES.page_io_per_s.red}、黃 ≥${RULES.page_io_per_s.yellow} 頁/秒；掃描/回收 ≥${RULES.sr_fr.yellow} 黃`,"vmstat pi、po、sr、fr",["vmstat_t","vmstat_v","svmon_g"]);
 } else {gray("CPU","CPU 閒置","讀不到",["vmstat_t"]);gray("CPU","等 CPU 的程式數","讀不到",["vmstat_t"]);gray("記憶體","換頁與記憶體回收","讀不到",["vmstat_t"]);}
 // 共用 CPU 池：lparstat 1 5（專用 CPU 不適用）
 {const t=out("lparstat_t");const mode=(t.match(/type=(\w+)/)||[])[1],cap=(t.match(/mode=(\w+)/)||[])[1]||"";
  const hl=t.split("\n").find(l=>/%user/.test(l));
  if(!t)gray("CPU","共用 CPU 池","讀不到",["lparstat_t"]);
  else if(!/Shared/i.test(mode||"")||!hl)add("CPU","共用 CPU 池","green",`${mode||"?"} 專用 CPU，不受共用池影響`,"不適用","lparstat",["lparstat_t","lparstat_h"]);
  else{const H=hl.trim().split(/\s+/).map(h=>h.replace(/^%/,""));const rows=t.split("\n").filter(l=>/^\s*[\d.]+\s+[\d.]+/.test(l)).map(l=>l.trim().split(/\s+/));
   const col=n=>H.includes(n)?avg(rows.map(r=>num(r[H.indexOf(n)]))):NaN;const entc=col("entc"),app=col("app");
   const capped=/^Capped$/i.test(cap);
   const lv=worst([capped&&entc>=RULES.entc_capped.red?"red":"green",isFinite(app)&&app<RULES.app_free.red?"red":"green"]);
   add("CPU","共用 CPU 池",lv,`${cap||"?"}，用到配額 ${r1(entc)}%${isFinite(app)?`、池內剩 ${r1(app)} 顆`:"（池剩餘量看不到）"}`,`固定配額用到 ≥${RULES.entc_capped.red}% 紅；池剩 <${RULES.app_free.red} 顆紅`,"lparstat %entc、app",["lparstat_t","lparstat_h"]);}}
 // 負載只呈現：SMT 下負載分母無 IBM 文件
 {const m=out("uptime").match(/load average:\s*([\d.]+),\s*([\d.]+),\s*([\d.]+)/);
  if(m)add("CPU","系統負載（1/5/15 分）","blue",`${m[1]} / ${m[2]} / ${m[3]}（邏輯 CPU ${isFinite(lcpu)?lcpu:"?"} 顆）`,"不判紅黃","SMT 下負載該比邏輯還是實體 CPU，查無 IBM 文件，只列數字",["uptime"]);
  else gray("CPU","系統負載（1/5/15 分）","讀不到",["uptime"]);}
 // 換頁空間
 {const m=out("svmon_g").match(/pg space\s+(\d+)\s+(\d+)/);
  if(m&&num(m[1])>0){const p=num(m[2])/num(m[1])*100;add("記憶體","換頁空間使用",lvl(p,RULES.pgsp_pct),`${r1(p)}%`,`紅 ≥${RULES.pgsp_pct.red}%、黃 ≥${RULES.pgsp_pct.yellow}%`,"svmon -G",["svmon_g","lsps"]);}
  else gray("記憶體","換頁空間使用","讀不到",["svmon_g","lsps"]);}
 // 開機以來 I/O 被擋（累計，只提醒）
 {const t=out("vmstat_v");const g=k=>num((t.match(new RegExp("(\\d+) "+k))||[])[1]);
  if(t){const pb=g("pending disk I/Os blocked with no pbuf"),fb=g("filesystem I/Os blocked with no fsbuf"),xb=g("external pager filesystem I/Os blocked with no fsbuf"),ps=g("paging space I/Os blocked with no psbuf");
   add("記憶體","開機以來 I/O 因緩衝不足被擋",(pb>0||fb>0||xb>0||ps>0)?"blue":"green",`pbuf ${pb}、fsbuf ${fb}、外部 fsbuf ${xb}、psbuf ${ps}`,"有就提醒","開機以來累計，不代表事故時段",["vmstat_v"]);}
  else gray("記憶體","開機以來 I/O 因緩衝不足被擋","讀不到",["vmstat_v"]);}
 // 檔案系統（排除光碟 cdrfs／udfs、/proc）
 {const cd=new Set(out("mount").split("\n").filter(l=>/\b(cdrfs|udfs)\b/.test(l)).map(l=>{const r=l.trim().split(/\s+/);const i=r.findIndex(x=>x==="cdrfs"||x==="udfs");return r[i-1]}));
  const rows=out("df").split("\n").slice(1).map(l=>l.trim().split(/\s+/)).filter(r=>r.length>=7&&/%$/.test(r[3])&&!/\/cd\d/.test(r[0])&&!cd.has(r[6])&&r[6]!=="/proc");
  if(rows.length){const fs=rows.map(r=>{const u=num(r[3]),i=num(r[5]);return{fs:r[6],u,i,l:worst([lvl(u,RULES.fs_pct),isFinite(i)?lvl(i,RULES.fs_ipct):"green"])}});
   const top=fs.slice().sort((a,b)=>ORDER.indexOf(a.l)-ORDER.indexOf(b.l)||Math.max(b.u,b.i||0)-Math.max(a.u,a.i||0))[0];
   add("磁碟","檔案系統空間",worst(fs.map(x=>x.l)),`最需注意 ${top.fs} 空間 ${top.u}%／inode ${isFinite(top.i)?top.i+"%":"—"}；黃紅 ${fs.filter(x=>x.l!=="green").length} 個`,`紅 ≥${RULES.fs_pct.red}%、黃 ≥${RULES.fs_pct.yellow}%（inode 同）`,"df -g（已排除光碟、/proc）",["df","mount"],fs.filter(x=>x.l!=="green").map(x=>`${x.fs} ${x.u}%／inode ${isFinite(x.i)?x.i+"%":"—"}`).join("\n"));}
  else gray("磁碟","檔案系統空間","讀不到",["df"]);}
 // 磁碟延遲：iostat -DlT 1 3（第一筆開機以來，略過）
 {const L=out("iostat_d").split("\n").filter(l=>/^[A-Za-z]+\d+\s+[\d.]/.test(l)).map(l=>l.trim().split(/\s+/)).filter(r=>r.length>=24);
  const per={};L.forEach(r=>(per[r[0]]=per[r[0]]||[]).push(r));
  const ds=Object.entries(per).map(([d,rs])=>{const s=rs.length>1?rs.slice(1):rs;const x={d,n:s.length,busy:max(s.map(r=>num(r[1]))),rs:max(s.map(r=>ms(r[7]))),ws:max(s.map(r=>ms(r[13]))),to:max(s.map(r=>num(r[10])+num(r[16]))),fail:max(s.map(r=>num(r[11])+num(r[17]))),qf:max(s.map(r=>num(r[23])))};
   const sv=Math.max(isFinite(x.rs)?x.rs:-1,isFinite(x.ws)?x.ws:-1);
   x.l=worst([sv<0?"gray":lvl(sv,RULES.disk_serv_ms),x.fail>0||x.to>0?"red":"green",x.qf>0||x.busy>=RULES.disk_busy_pct.yellow?"yellow":"green"]);x.sv=sv;return x});
  if(ds.length){const w=ds.slice().sort((a,b)=>ORDER.indexOf(a.l)-ORDER.indexOf(b.l)||b.sv-a.sv)[0];
   add("磁碟","磁碟回應時間",worst(ds.map(x=>x.l)),`最需注意 ${w.d} 讀 ${r1(w.rs)}ms／寫 ${r1(w.ws)}ms、逾時 ${w.to}、失敗 ${w.fail}（共 ${ds.length} 顆）${ds.some(x=>x.n<2)?"；只有一次取樣（可能是開機以來平均）":""}`,`紅 ≥${RULES.disk_serv_ms.red}ms 或有逾時/失敗、黃 ≥${RULES.disk_serv_ms.yellow}ms 或佇列滿`,"iostat -D 後兩次取樣",["iostat_d"],ds.map(x=>`${x.d}：忙 ${r1(x.busy)}% 讀 ${r1(x.rs)} 寫 ${r1(x.ws)}ms 逾時 ${x.to} 失敗 ${x.fail} 佇列滿 ${x.qf}`).join("\n"));}
  else gray("磁碟","磁碟回應時間","讀不到",["iostat_d"]);}
 // 多重路徑：Failed／Missing 才算壞；Defined 是沒設定的舊路徑，只提醒
 {const L=out("lspath").split("\n").map(l=>l.trim().split(/\s+/)).filter(r=>r.length>=3);
  if(L.length){const by={};L.forEach(r=>{const b=(by[r[1]]=by[r[1]]||{en:0,bad:[],def:[]});r[0]==="Enabled"?b.en++:/Failed|Missing/.test(r[0])?b.bad.push(r.join(" ")):b.def.push(r.join(" "))});
   const dead=Object.keys(by).filter(d=>by[d].en===0&&by[d].bad.length),bad=Object.values(by).flatMap(x=>x.bad),def=Object.values(by).flatMap(x=>x.def);
   add("磁碟","磁碟路徑",dead.length?"red":bad.length?"yellow":def.length?"blue":"green",dead.length?`${dead.join("、")} 沒有可用路徑`:bad.length?`${bad.length} 條路徑壞掉（Failed／Missing）`:def.length?`${def.length} 條 Defined（未啟用）`:`${L.length} 條全部 Enabled`,"整顆沒路徑紅、壞一條黃、Defined 提醒","lspath",["lspath"],bad.concat(def).join("\n"));}
  else gray("磁碟","磁碟路徑","讀不到",["lspath"]);}
 // 光纖卡：前後兩次增量；斷線類增加＝紅，資源不足＝黃
 {const ids=Object.keys(I).filter(k=>/^fcstat_.+_1$/.test(k));
  const RK=["Link Failure Count","Loss of Sync Count","Loss of Signal"],YK=["No DMA Resource Count","No Adapter Elements Count","No Command Resource Count"];
  if(!ids.length)gray("磁碟","光纖卡（收集期間增量）","這台沒有光纖卡或讀不到",[]);
  else{const rows=ids.map(k1=>{const k2=k1.replace(/_1$/,"_2"),n=k1.slice(7,-2);if(!ok(k1)||!ok(k2))return{n,l:"gray",txt:"前後兩次有一次失敗，無法比"};
    const g=(t,k)=>num((t.match(new RegExp(k+":\\s*(-?\\d+)"))||[])[1]);
    const inc=k=>{const x=g(out(k1),k),y=g(out(k2),k);return(!isFinite(x)||!isFinite(y)||x<0||y<0)?null:y-x};
    const r=RK.filter(k=>inc(k)>0),y=YK.filter(k=>inc(k)>0);
    return{n,l:r.length?"red":y.length?"yellow":"green",txt:r.concat(y).map(k=>k+" +"+inc(k)).join("、")||"無增加"}});
   add("磁碟","光纖卡（收集期間增量）",worst(rows.map(r=>r.l)),rows.map(r=>`${r.n} ${r.txt}`).join("；"),"斷線類增加紅、資源不足增加黃","fcstat 前後兩次；-1＝虛擬卡不提供",ids.flatMap(k=>[k,k.replace(/_1$/,"_2")]));}}
 // 網卡：前後兩次增量
 {const ids=Object.keys(I).filter(k=>/^entstat_.+_1$/.test(k));const keys=["Transmit Errors","Receive Errors","Packets Dropped","No Resource Errors","CRC Errors","S/W Transmit Queue Overflow","Hypervisor Send Failures","Hypervisor Receive Failures","No mbuf Errors","Adapter Reset Count"];
  const sum=t=>{const o={};keys.forEach(k=>{let s=0,f=false;const re=new RegExp(k.replace(/[/+]/g,"\\$&")+":\\s*(\\d+)","g");let m;while((m=re.exec(t))){s+=+m[1];f=true}o[k]=f?s:NaN});return o};
  if(!ids.length)gray("網路","網卡（收集期間增量）","讀不到",[]);
  else{const rows=ids.map(k1=>{const k2=k1.replace(/_1$/,"_2"),n=k1.slice(8,-2);if(!ok(k1)||!ok(k2))return{n,l:"gray",txt:"前後兩次有一次失敗，無法比",tot:[]};
    const a=sum(out(k1)),b=sum(out(k2));const inc=keys.filter(k=>b[k]-a[k]>0);
    return{n,l:inc.includes("Adapter Reset Count")?"red":inc.length?"yellow":"green",txt:inc.map(k=>k+" +"+(b[k]-a[k])).join("、")||"無增加",tot:keys.filter(k=>b[k]>0).map(k=>k+" "+b[k])}});
   add("網路","網卡（收集期間增量）",worst(rows.map(r=>r.l)),rows.map(r=>`${r.n} ${r.txt}`).join("；"),"網卡重置紅、錯誤／丟包增加黃","entstat -d 前後兩次",ids.flatMap(k=>[k,k.replace(/_1$/,"_2")]),rows.filter(r=>r.tot.length).map(r=>`${r.n} 開機以來：${r.tot.join("、")}`).join("\n"));}}
 // TCP 重傳率、listen 佇列滿：netstat -s 前後兩次（計數 0 時 AIX 可能省略該行＝當 0）
 {const a=out("netstat_s_1").replace(/\r/g,""),b=out("netstat_s_2").replace(/\r/g,"");
  if(a&&b){const g=(t,re)=>{const m=t.match(re);return m?num(m[1]):0};
   const S=/(\d+) data packets \(\d+ bytes\)(?! retransmitted)/,R=/(\d+) data packets \(\d+ bytes\) retransmitted/,Q=/(\d+) discarded due to listener's queue full/;
   const ds=g(b,S)-g(a,S),dr=g(b,R)-g(a,R),dq=g(b,Q)-g(a,Q);const p=ds>0?dr/ds*100:NaN;
   add("網路","TCP 重傳率（收集期間）",ds>=RULES.retrans_min_pkts?lvl(p,RULES.retrans_pct):"gray",ds>=RULES.retrans_min_pkts?`${r1(p)}%（送 ${ds}、重傳 ${dr}）`:`收集期間只送 ${ds} 包（<${RULES.retrans_min_pkts}），太少無法判斷`,`紅 ≥${RULES.retrans_pct.red}%、黃 ≥${RULES.retrans_pct.yellow}%（送出 ≥${RULES.retrans_min_pkts} 包才判）`,"netstat -s 前後相減",["netstat_s_1","netstat_s_2"]);
   add("網路","連線佇列滿被丟（收集期間）",dq>0?"yellow":"green",`增加 ${dq}`,"有增加黃","netstat -s listener's queue full",["netstat_s_1","netstat_s_2"]);}
  else{gray("網路","TCP 重傳率（收集期間）","讀不到",["netstat_s_1","netstat_s_2"]);gray("網路","連線佇列滿被丟（收集期間）","讀不到",["netstat_s_1","netstat_s_2"]);}}
 // 連線狀態
 const conns=[];
 {out("netstat_an").split("\n").filter(l=>/^tcp/.test(l)).map(l=>l.trim().split(/\s+/)).filter(r=>r.length>=6).forEach(r=>{
   const st=r[r.length-1];conns.push({st,lp:(r[3].match(/\.(\d+|\*)$/)||[])[1]||"",rh:r[4].replace(/\.(\d+|\*)$/,""),local:r[3],remote:r[4]})});
  if(conns.length){const n=s=>conns.filter(c=>c.st===s).length;const cw=n("CLOSE_WAIT"),sr=n("SYN_RCVD");
   add("連線","CLOSE_WAIT（對方已關、我方沒關）",lvl(cw,RULES.close_wait),`${cw} 條`,`紅 ≥${RULES.close_wait.red}、黃 ≥${RULES.close_wait.yellow}`,"netstat -an 單次快照",["netstat_an"]);
   add("連線","SYN_RCVD（連線建立中卡住）",lvl(sr,RULES.syn_rcvd),`${sr} 條`,`黃 ≥${RULES.syn_rcvd.yellow}`,"netstat -an 單次快照",["netstat_an"]);}
  else{gray("連線","CLOSE_WAIT（對方已關、我方沒關）","讀不到",["netstat_an"]);gray("連線","SYN_RCVD（連線建立中卡住）","讀不到",["netstat_an"]);}}
 // 錯誤紀錄（事故日起）：永久硬體紅；永久軟體／暫時／未知黃；資訊類提醒
 {const L=out("errpt").split("\n").filter(l=>/^[0-9A-F]{8}\s+\d{10}\s/.test(l)).map(l=>{const r=l.trim().split(/\s+/);return{id:r[0],ts:r[1],t:r[2],c:r[3],res:r[4],desc:r.slice(5).join(" ")}});
  if(ok("errpt")){const s=(D.incident.start||"").replace(":",""),e=(D.incident.end||"").replace(":","");
   L.forEach(x=>{const hm=x.ts.slice(4,8);x.inwin=!!(s&&e&&hm>=s&&hm<=e)});
   const ph=L.filter(x=>x.t==="P"&&x.c==="H"),ps=L.filter(x=>x.t==="P"&&x.c!=="H"),inf=L.filter(x=>x.t==="I"),oth=L.filter(x=>x.t!=="P"&&x.t!=="I");
   add("錯誤","系統錯誤紀錄（事故日起）",ph.length?"red":(ps.length||oth.length)?"yellow":inf.length?"blue":"green",L.length?`永久硬體 ${ph.length}、永久其他 ${ps.length}、暫時／未知 ${oth.length}、資訊 ${inf.length}；落在事故時段內 ${L.filter(x=>x.inwin).length} 筆`:"沒有錯誤紀錄","永久硬體紅、其他錯誤黃、資訊類提醒","errpt -s 事故日；時間 mmddHHMMyy；★＝事故時段內",["errpt","errpt_a"],L.map(x=>`${x.inwin?"★":"  "} ${x.ts} ${x.t}${x.c} ${x.res} ${x.desc}`).join("\n"));}
  else gray("錯誤","系統錯誤紀錄（事故日起）","讀不到",["errpt"]);}
 // 開機時間：事故日 00:00 之後才開機＝紅（含跨午夜）
 {const u=out("uptime");let mins=NaN;
  const m=u.match(/\bup\s+(.*?),\s+\d+\s+users?/);
  if(m){mins=0;const s=m[1];const d=s.match(/(\d+)\s+days?/),hm=s.match(/(\d+):(\d+)/),mi=s.match(/(\d+)\s+mins?/),hr=s.match(/(\d+)\s+hrs?/),se=s.match(/(\d+)\s+secs?/);
   if(d)mins+=(+d[1])*1440;if(hm)mins+=(+hm[1])*60+(+hm[2]);if(mi)mins+=+mi[1];if(hr)mins+=(+hr[1])*60;if(se)mins+=1;if(!d&&!hm&&!mi&&!hr&&!se)mins=NaN}
  const st=runStart(D),dd=incTime(D,"00:00");
  if(isFinite(mins)&&st&&dd){const boot=new Date(st-mins*60000);const after=boot>=dd;
   add("主機","開機時間",after?"red":"green",`約 ${tw(boot)} 開機（已開 ${Math.floor(mins/1440)} 天 ${Math.floor(mins%1440/60)} 小時）`,"事故日當天或之後重開機紅","uptime 推算（台灣時間）",["uptime"]);}
  else gray("主機","開機時間","讀不到",["uptime"]);}
 // 校時
 {if(!ok("lssrc"))gray("主機","校時服務 xntpd","讀不到",["lssrc","xntpd","ntpq"]);
  else{const run=out("lssrc").split("\n").some(l=>/\bxntpd\b/.test(l)&&/\sactive\b/.test(l));
   const pe=out("ntpq").split("\n").filter(l=>/^[*+#o\-x. ]\S+\s+\S+\s+\d+/.test(l));const sync=pe.find(l=>l.startsWith("*")||l.startsWith("o"));
   const off=sync?num(sync.trim().split(/\s+/)[8]):NaN;
   const lv=!run?"blue":!sync?"yellow":Math.abs(off)>=RULES.ntp_offset_ms.yellow?"yellow":"green";
   add("主機","校時服務 xntpd",lv,!run?"沒在跑（時間可能漂移，多台比對 log 時間要小心）":!sync?"在跑但沒有同步來源":`同步中，偏差 ${r1(off)}ms`,`沒跑提醒；沒同步來源或偏差 ≥${RULES.ntp_offset_ms.yellow}ms 黃`,"lssrc、ntpq -pn",["lssrc","xntpd","ntpq"]);}}
 // 誰在用 CPU：ps 兩次 CPU 時間相減
 const top=[];
 {const sec=t=>{const m=String(t).match(/^(?:(\d+)-)?(?:(\d+):)?(\d+):(\d+)$/);return m?(+(m[1]||0))*86400+(+(m[2]||0))*3600+(+m[3])*60+(+m[4]):NaN};
  const p=t=>{const o={};t.split("\n").slice(1).forEach(l=>{const r=l.trim().split(/\s+/);if(r.length<8)return;o[r[0]]={pid:r[0],user:r[2],cpu:sec(r[3]),pcpu:num(r[5]),vsz:num(r[6]),cmd:r.slice(7).join(" ")}});return o};
  const a=p(out("ps_t1")),b=p(out("ps_t2"));
  const secs=I.ps_t1&&I.ps_t2&&I.ps_t1.t1&&I.ps_t2.t1?(new Date(I.ps_t2.t1.slice(0,19))-new Date(I.ps_t1.t1.slice(0,19)))/1000:NaN;
  Object.values(b).forEach(x=>{const o=a[x.pid];if(o&&o.cmd===x.cmd&&x.cpu>=o.cpu)top.push({...x,used:x.cpu-o.cpu,secs,isNew:false});else if(!o&&isFinite(x.cpu))top.push({...x,used:x.cpu,secs,isNew:true})});
  top.sort((x,y)=>y.used-x.used||y.vsz-x.vsz);}
 // 事後收集提醒：收集開始距事故結束超過門檻
 const st=runStart(D),ie=incTime(D,D.incident&&D.incident.end);
 const lateMin=st&&ie&&D.incident.end?Math.round((st-ie)/60000):NaN;
 const blind=(D.items||[]).filter(it=>it.rc!==0||it.truncated).map(it=>({id:it.id,cmd:it.cmd,why:it.rc===124?"逾時":it.rc===127?"這台沒有這個指令":it.truncated?"輸出太大被截斷":"失敗（rc "+it.rc+"）"}));
 C.forEach((c,i)=>c.no="A"+(i+1));
 return{checks:C,top,conns,blind,lcpu,lateMin,late:isFinite(lateMin)&&lateMin>=RULES.late_collect_min};
}
if(typeof module!=="undefined")module.exports={judge,RULES,num,ms};

const D=JSON.parse(document.getElementById("data").textContent);
const J=judge(D);
const esc=s=>String(s==null?"":s).replace(/[&<>"]/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;"})[c]);
const LV={red:"紅",yellow:"黃",blue:"提醒",gray:"查不到",green:"正常"},ORD={red:0,yellow:1,blue:2,gray:3,green:4};
const I={};D.items.forEach(it=>I[it.id]=it);
const AREA={id:"主機身分",cpu:"CPU",mem:"記憶體",who:"誰在用",disk:"磁碟與路徑",net:"網路與連線",err:"錯誤",evt:"事件",clk:"時鐘",svc:"服務",lim:"上限",cfg:"組態",rec:"錄製資料"};
const rcTxt=r=>r.rc===0?'<span class="L green">成功</span>':r.rc===124?'<span class="L yellow">逾時</span>':r.rc===127?'<span class="L gray">沒有指令</span>':'<span class="L red">失敗 '+esc(r.rc)+'</span>';
document.getElementById("top").innerHTML=`<b>AIX 事故時段 OS 檢查</b><span class="chip">${esc(D.host)}</span><span class="chip">事故 ${esc(D.incident.date)} ${esc(D.incident.start||"未指定")}～${esc(D.incident.end||"未指定")}</span><span class="chip">收集 ${esc(D.run.start)}～${esc(D.run.end)}</span><span class="chip">執行者 ${esc(D.run.user)}</span>${D.ip_masked?'<span class="chip">IP 已遮</span>':''}`;
const TABS=["結論","檢查項目","誰在用 CPU","連線","證據與盲區","原始資料"];
document.getElementById("tabs").innerHTML=TABS.map((t,i)=>`<button data-i="${i}">${t}</button>`).join("");
function tab(i){document.querySelectorAll(".tabs button").forEach(b=>b.classList.toggle("on",+b.dataset.i===i));document.querySelectorAll(".pane").forEach((p,j)=>p.classList.toggle("on",j===i))}
document.querySelectorAll(".tabs button").forEach(b=>b.onclick=()=>tab(+b.dataset.i));
function modal(h){document.getElementById("mb").innerHTML=h;m.classList.add("on")}
function rawItem(id){const r=I[id];if(!r)return"";return`<h3>${r.no}. ${esc(r.cmd)}</h3><div>${rcTxt(r)}・${esc(r.t1)}～${esc(r.t2)}・${r.bytes} bytes${r.truncated?"（只留前 "+D.max_kb+"KB）":""}</div><pre>${esc(r.out)}</pre>`}
// 可排序表：rows 物件陣列、cols [key,標題,render]、預設依 no
function table(el,rows,cols,onRow){let k=null,d=1;const draw=()=>{const rs=rows.slice();if(k)rs.sort((a,b)=>{const x=a[k],y=b[k];return(typeof x==="number"&&typeof y==="number"?x-y:String(x).localeCompare(String(y),"zh-Hant",{numeric:true}))*d});
 el.innerHTML=`<table><thead><tr>${cols.map(c=>`<th data-k="${c[0]}" class="${k===c[0]?(d>0?"asc":"desc"):""}">${c[1]}</th>`).join("")}</tr></thead><tbody>${rs.map((r,i)=>`<tr data-i="${rows.indexOf(r)}">${cols.map(c=>`<td>${c[2]?c[2](r):esc(r[c[0]])}</td>`).join("")}</tr>`).join("")}</tbody></table>`;
 el.querySelectorAll("th").forEach(th=>th.onclick=()=>{d=k===th.dataset.k?-d:1;k=th.dataset.k;draw()});
 if(onRow)el.querySelectorAll("tbody tr").forEach(tr=>tr.onclick=()=>onRow(rows[+tr.dataset.i]))};draw()}
function checkDetail(c){modal(`<h3>${c.no} ${esc(c.name)} <span class="L ${c.level}">${LV[c.level]}</span></h3><div>值：${esc(c.value)}</div><div>判定標準：${esc(c.ref||"—")}</div><div>依據：${esc(c.rule)}</div>${c.detail?`<pre>${esc(c.detail)}</pre>`:""}${c.ev.map(rawItem).join("")}`)}
// 0 結論
const cnt=l=>J.checks.filter(c=>c.level===l);
const p0=document.getElementById("p0");
const reds=cnt("red"),ys=cnt("yellow"),greens=cnt("green"),grays=cnt("gray");
const head=reds.length?`OS 層有 ${reds.length} 項紅燈（影響或即將影響營運），請先看下面清單。`:ys.length?`OS 層沒有紅燈，有 ${ys.length} 項黃燈要排程處理。`:`這次檢查的 ${J.checks.length} 項 OS 指標中，沒有紅燈或黃燈。`;
const cause=reds.concat(ys);
const lateTxt=J.late?`收集時已過事故結束 ${J.lateMin>=120?Math.round(J.lateMin/60)+" 小時":J.lateMin+" 分鐘"}：下面燈號只代表「收集當下」，不代表事故時段。事故時段請看錯誤紀錄（★）與效能錄製資料。`:"";
p0.innerHTML=`${lateTxt?`<div class="box" style="border-color:var(--warn)"><h3 style="color:var(--warn)">⚠ ${esc(lateTxt)}</h3></div>`:""}<div class="box"><h3>${esc(head)}</h3><div>建議聯查：${reds.length||ys.length?"先處理下面的 OS 項目，同時請相關 AP／DB／網路窗口確認同時段狀況。":"OS 層未見異常指標；請依事故現象往 AP、DB、網路、儲存層聯查。"}</div></div>
<div class="kpi">${["red","yellow","blue","gray","green"].map(l=>`<div class="k ${l}" data-l="${l}"><b>${cnt(l).length}</b>${LV[l]}</div>`).join("")}<div class="k gray" data-l="blind"><b>${J.blind.length}</b>指令失敗／截斷</div></div>
<div class="box"><h3>要處理（${cause.length} 件）</h3><div id="cause"></div></div>
<div class="box"><h3>已檢查、沒看到異常（${greens.length} 項）</h3><div>${greens.map(c=>esc(c.no+" "+c.name)).join("、")||"無"}</div></div>
<div class="box"><h3>觀測盲區</h3><div>${grays.map(c=>esc(c.no+" "+c.name+"："+c.value)).concat(J.blind.map(b=>esc(b.cmd+"："+b.why))).join("<br>")||"無"}</div><div class="foot">本工具是收集當下的快照（加前後兩次相減的增量）；短於取樣間隔的抖動無法排除。</div></div>`;
if(cause.length)table(document.getElementById("cause"),cause,[["no","項次"],["level","燈號",r=>`<span class="L ${r.level}">${LV[r.level]}</span>`],["area","分區"],["name","項目"],["value","值"]],checkDetail);else document.getElementById("cause").textContent="沒有要你處理的事";
p0.querySelectorAll(".k").forEach(e=>e.onclick=()=>{if(e.dataset.l==="blind"){tab(4)}else{tab(1);filterLv=e.dataset.l;drawChecks()}});
// 1 檢查項目
let filterLv=null;const p1=document.getElementById("p1");
function drawChecks(){const rows=J.checks.filter(c=>!filterLv||c.level===filterLv).map(c=>({...c,ord:ORD[c.level]}));
 p1.innerHTML=`<div style="margin-bottom:8px">${filterLv?`只看「${LV[filterLv]}」 <a href="#" id="clr" style="color:var(--brand)">看全部</a>`:"全部 "+rows.length+" 項；點一列看判定標準與原始證據"}</div><div id="ct"></div>`;
 table(document.getElementById("ct"),rows,[["no","項次"],["ord","燈號",r=>`<span class="L ${r.level}">${LV[r.level]}</span>`],["area","分區"],["name","項目"],["value","值"],["ref","判定標準"]],checkDetail);
 const a=document.getElementById("clr");if(a)a.onclick=e=>{e.preventDefault();filterLv=null;drawChecks()}}
drawChecks();
// 2 誰在用 CPU
const p2=document.getElementById("p2");const secs=J.top[0]?J.top[0].secs:NaN;
p2.innerHTML=`<div style="margin-bottom:8px">收集時兩次 ps 相隔約 ${isFinite(secs)?Math.round(secs):"?"} 秒，「這段用掉」＝CPU 累計時間相減（秒，精度 1 秒）；「%CPU」是程式啟動以來的平均（IBM 文件），不是當下。</div><div id="tt"></div>`;
table(document.getElementById("tt"),J.top.slice(0,50).map((t,i)=>({...t,no:"P"+(i+1)})),[["no","項次"],["used","這段用掉(秒)"],["pcpu","%CPU(啟動以來)"],["vsz","虛擬記憶體KB"],["user","帳號"],["pid","PID"],["cmd","程式",r=>esc(r.cmd.slice(0,120))]],r=>modal(`<h3>${esc(r.pid)} ${esc(r.user)}</h3><pre>${esc(r.cmd)}</pre>`+rawItem("ps_t1")+rawItem("ps_t2")));
// 3 連線
const p3=document.getElementById("p3");const byS={};J.conns.forEach(c=>byS[c.st]=(byS[c.st]||0)+1);
const st=Object.entries(byS).map(([s,n],i)=>({no:"N"+(i+1),s,n}));
const byR={};J.conns.filter(c=>c.st==="ESTABLISHED").forEach(c=>{const k=c.rh+"→本機埠 "+c.lp;byR[k]=(byR[k]||0)+1});
p3.innerHTML=`<div class="box"><h3>連線狀態（點一列看是哪些連線）</h3><div id="cs"></div></div><div class="box"><h3>已建立連線：對方主機 × 本機埠</h3><div id="cr"></div></div>`;
table(document.getElementById("cs"),st,[["no","項次"],["s","狀態"],["n","條數"]],r=>modal(`<h3>${esc(r.s)}（${r.n} 條）</h3><pre>${esc(J.conns.filter(c=>c.st===r.s).map(c=>c.local+"  ←→  "+c.remote).join("\n"))}</pre>`));
table(document.getElementById("cr"),Object.entries(byR).sort((a,b)=>b[1]-a[1]).map(([k,n],i)=>({no:"R"+(i+1),k,n})),[["no","項次"],["k","對方 → 本機埠"],["n","條數"]]);
// 4 證據與盲區
const p4=document.getElementById("p4");
p4.innerHTML=`<div class="box"><h3>指令失敗、逾時、截斷（${J.blind.length}）</h3><div id="bl"></div></div><div class="box"><h3>判定標準</h3><div>${esc(RULE_NOTE)}</div><pre>${esc(JSON.stringify(RULES,null,1))}</pre></div>`;
table(document.getElementById("bl"),J.blind.map((b,i)=>({...b,no:"B"+(i+1)})),[["no","項次"],["cmd","指令"],["why","原因"]],r=>modal(rawItem(r.id)));
// 5 原始資料
const p5=document.getElementById("p5");p5.innerHTML=`<input id="q" placeholder="搜尋指令或輸出內容"><div id="rt" style="margin-top:8px"></div>`;
function drawRaw(){const q=document.getElementById("q").value.toLowerCase();table(document.getElementById("rt"),D.items.filter(r=>!q||(r.cmd+r.out).toLowerCase().includes(q)).map(r=>({...r,area2:AREA[r.area]||r.area})),[["no","項次"],["area2","分區"],["cmd","指令"],["rc","結果",rcTxt],["bytes","大小",r=>(r.bytes/1024).toFixed(1)+" KB"+(r.truncated?"（截斷）":"")],["t1","時間",r=>esc(String(r.t1).slice(11,19))]],r=>modal(rawItem(r.id)))}
document.getElementById("q").oninput=drawRaw;drawRaw();
document.getElementById("foot").textContent=`現場初判，正式口徑以 WEBIT3 為準・${D.schema}・判定標準 ${RULES.version}・工具 v${D.tool_version}・判讀全由程式規則，不用 AI`;
tab(0);
</script></body></html>
#@@HTML_END
