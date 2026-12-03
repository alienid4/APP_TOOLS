#!/bin/ksh
# aix_tmp_check_20261203.ksh  v1.0  (CL_WEBITv3 AIX 查占用 v3 實測；唯讀)
# 用法: ksh aix_tmp_check_20261203.ksh [目錄=/tmp] [逾時秒=30]
#   B3: ksh aix_tmp_check_20261203.ksh /tmp 30   預期 @@RC 0
#   A3: ksh aix_tmp_check_20261203.ksh /usr 2    預期 @@RC 124
# 只做 du / lparstat / uptime / ps，不寫任何檔案。
echo "== start $(date +%T)  dir=${1:-/tmp} timeout=${2:-30}"
lparstat -i 2>/dev/null | egrep "^Type|^Entitled Capacity *:|^Online Virtual CPUs"; uptime
( export LC_ALL=C; M=${1:-/tmp}; S=${2:-30}; n=$(lparstat -i 2>/dev/null | awk -F: '/^Type/{t=$2} /^Entitled Capacity *:/{e=$2+0} /^Online Virtual CPUs *:/{v=$2+0} END{if(t~/Shared/ && e>0)print int(e+0.999); else if(v>0)print v}'); [ -n "$n" ] || n=$(vmstat 1 1 2>/dev/null | sed -n 's/.*lcpu=\([0-9]*\).*/\1/p'); [ -n "$n" ] || n=1; l1=$(uptime 2>/dev/null | sed -n 's/.*load average: *\([0-9.]*\).*/\1/p'); if [ -n "$l1" ] && awk -v l="$l1" -v n="$n" 'BEGIN{exit !(l/n > 0.7)}'; then echo "@@BUSY $l1 $n"; echo @@END; exit 0; fi; k=$$.$RANDOM; echo @@DU; { nice -n 19 du -x -k "$M" 2>/dev/null & p=$!; ( sleep $S >/dev/null 2>&1; echo "@@TO $k"; exec >/dev/null 2>&1; kill $p; sleep 5; kill -9 $p ) & w=$!; wait $p; echo "@@RC $k $?"; kill $w 2>/dev/null; } | awk -v r="$M" -v k="$k" -v T=41 'BEGIN{sub(/\/+$/,"",r); n=0; rc=-1} $1=="@@TO" && $2==k && NF==2{to=1;next} $1=="@@RC" && $2==k && NF==3{rc=$3+0;next} {kb=$1+0; p=$0; sub(/^[0-9]+[ \t]+/,"",p); if(r!="" && index(p,r)!=1)next; rel=substr(p,length(r)+1); sub(/^\/+/,"",rel); d=(rel=="")?0:gsub(/\//,"/",rel)+1; if(d>2)next; if(n<T){n++; K[n]=kb; P[n]=p; next} mi=1; for(i=2;i<=n;i++) if(K[i]<K[mi]) mi=i; if(kb>K[mi]){K[mi]=kb; P[mi]=p}} END{for(i=1;i<=n;i++) print K[i] "\t" P[i]; if(rc<0) rc=1; if(to || rc>=128) rc=124; print "@@RC " rc}'; echo @@END
)
echo "== end $(date +%T)"
ps -ef | egrep "du -x|sleep (2|5|30)" | grep -v egrep