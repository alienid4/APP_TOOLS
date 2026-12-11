# ============================================================
# golive_push v1.2（2026-12-11，U22／U24／U25：加 LINUX_init_vgcreate；送前查防毒 rpm 版本；子程式引用守門；安裝包收 .tar.gz）— 公司 PC 一行指令，把上線前檢查整包送到新機
#
# 用法（公司 PC PowerShell）：
#   powershell -ExecutionPolicy Bypass -File C:\alien\golive_kit\golive_push.ps1 <新機IP>
#   這台不裝防毒、只想更新工具：最後加 -NoAvCheck。
#   過程中會問兩次新機 root 密碼（傳檔一次、解開一次），其他不用動（只支援 root 登入）。
#   好了之後 PuTTY 登入新機：bash /root/golive/menu.sh → 選 A。
#
# 一次性準備（本程式所在資料夾，例如 C:\alien\golive_kit\）：
#   golive_site.conf           必要（內含密碼，只放公司 PC，不進 git、不放公開庫）
#   edr_install.sh             要裝 EDR 才放（內含金鑰，同上）
#   fcb*.tgz                   FCB 工具
#   register_satellite*.tgz    Satellite 註冊
#   Agent-PGPCore-*.rpm        防毒安裝檔（可放多支，選單自己挑適合的）
#   選單與檢查程式不用放：從 APP_TOOLS 抓本程式「釘死」的版本（固定 commit＋SHA256，見下方 $Pin），
#   GitHub 上的 main 被改也不會跟著換。出新版時本程式會一起更新：重新下載 golive_push.ps1 蓋掉舊的即可。
#
# 新機上：/root/golive 整個換新；原本的移到 /root/golive_old_<時間>_<編號>，裡面的 golive_site.conf、edr_install.sh
#   （含密碼／金鑰）會刪掉，只留程式。暫存一律清掉：PC 的 %TEMP% 暫存與新機的 /root/golive_kit_*.tgz、/root/.golive_in.*。
# ============================================================
param(
    [Parameter(Mandatory = $true, Position = 0)][string]$Ip,
    [string]$Base = 'https://raw.githubusercontent.com/alienid4/APP_TOOLS/4e39bdcf3ee2acde6638896158aa7cbadb31f58e/ai_tools/',   # 釘死的 commit；測試才另外給
    [switch]$NoSend,   # 只打包不送（測試用；打包檔留在畫面列出的位置）
    [switch]$NoAvCheck   # v1.2：解包前不查防毒安裝檔版本（這台不裝防毒、只更新工具時用）
)
$ErrorActionPreference = 'Stop'
$Ver = 'v1.2'
$Kit = $PSScriptRoot
$User = 'root'
# 釘死的程式版本與指紋（裁判 2026-12-09：不跟著 main 走，main 被改也比對不過）
$Pin = [ordered]@{
    'golive_check_linux_v1.6.25.sh' = '1ECB9529FAAF0A6B843E873B223414DD5EC01E0A4A08574749531C4C246B4F99'
    'LINUX_init_menu_v1.4.9.sh'     = 'FA0C0D4576298F0783A8C215DAF597D7E31F0F47C1B3BE7DDE0E24258D2D436B'
    'LINUX_init_vgcreate_v1.1.sh'   = 'B118FE2BBDCF3DB9B975C5FD497C28767F86028E3DB9A708E6BC4140409A5B9A'   # 選單 3（U24）
}
$script:work = $null
$script:keep = $false

function Fail([string]$m) { throw "GOLIVE_FAIL:$m" }
function Ok([string]$m) { Write-Host "  ✓ $m" -ForegroundColor Green }
function Invoke-Native([string]$exe, [string[]]$a) {   # 原生指令：stderr 不當成 PowerShell 錯誤，只看結束碼
    $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    $oe = [Console]::OutputEncoding
    try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { }   # 新機回的中文訊息是 UTF-8
    try { & $exe @a | Out-Host; return $LASTEXITCODE } finally { $ErrorActionPreference = $old; try { [Console]::OutputEncoding = $oe } catch { } }
}

$rc = 0
try {
    Write-Host "== golive_push $Ver：送上線前檢查整包到 $Ip ==" -ForegroundColor Cyan

    # ---- 0. 參數與工具（一律用 Windows 內建的，避免抓到 Git Bash 的同名程式）----
    if ($Ip -notmatch '^[A-Za-z0-9][A-Za-z0-9.-]{0,252}$') { Fail "主機「$Ip」格式不對（只收 IP 或主機名）" }
    $Tar = Join-Path $env:SystemRoot 'System32\tar.exe'
    $Ssh = Join-Path $env:SystemRoot 'System32\OpenSSH\ssh.exe'
    $Scp = Join-Path $env:SystemRoot 'System32\OpenSSH\scp.exe'
    foreach ($c in $Tar, $Ssh, $Scp) { if (-not (Test-Path -LiteralPath $c)) { Fail "這台 PC 沒有 $c（Windows 10 1803 以後內建；OpenSSH 用戶端要在「選用功能」裝）" } }

    # ---- 1. 本機資料夾裡的設定與安裝包 ----
    $conf = Join-Path $Kit 'golive_site.conf'
    if (-not (Test-Path -LiteralPath $conf -PathType Leaf)) { Fail "$Kit 沒有 golive_site.conf（從已驗收的機器複製一份放這裡，一次就好）" }
    $pick = New-Object System.Collections.Generic.List[string]
    $pick.Add($conf)
    $miss = @()
    # 每種取一支最新的（防毒 rpm 例外：EL8／EL9／EL10 可並存，選單自己挑適合的）
    $pats = [ordered]@{ 'edr_install.sh' = 'EDR 不會裝'; 'fcb*.tgz|fcb*.tar.gz' = 'FCB 不會裝'; 'register_satellite*.tgz|register_satellite*.tar.gz' = 'Satellite 不會註冊'; 'Agent-PGPCore-*.rpm' = '防毒：新機解包前會查，/root 也沒有這台版本就不換（-NoAvCheck 可跳過）' }
    foreach ($p in $pats.Keys) {
        $f = @(@(foreach ($q in ($p -split '\|')) { Get-ChildItem -LiteralPath $Kit -Filter $q -File -ErrorAction SilentlyContinue }) | Sort-Object LastWriteTime -Descending)   # v1.2：.tgz 與 .tar.gz 一起比，取最新
        if ($f.Count -eq 0) { $miss += "$($p -replace '[|]', ' 或 ')（$($pats[$p])）"; continue }
        if ($p -like '*.rpm') { foreach ($x in $f) { if ($x.Name -cnotlike 'Agent-PGPCore-*.rpm') { Write-Host "  ! $($x.Name) 大小寫跟 Agent-PGPCore-*.rpm 不同，Linux 上找不到，請改名" -ForegroundColor Yellow; continue }; $pick.Add($x.FullName) } }
        else {
            $pick.Add($f[0].FullName)
            if ($f.Count -gt 1) { Write-Host "  ! $p 有 $($f.Count) 支，只帶最新的 $($f[0].Name)" -ForegroundColor Yellow }
        }
    }
    foreach ($x in $pick) { if ((Get-Item -LiteralPath $x).Length -eq 0) { Fail "$(Split-Path $x -Leaf) 是空檔" } }
    foreach ($x in $pick) { Ok ("帶 " + (Split-Path $x -Leaf)) }
    foreach ($m in $miss) { Write-Host "  ! 沒放 $m" -ForegroundColor Yellow }

    # golive_site.conf：檢查編碼與必要內容，送過去的那份去掉 BOM、Windows 換行（本機檔不動）
    $cb = [IO.File]::ReadAllBytes($conf)
    if ([Array]::IndexOf($cb, [byte]0) -ge 0) { Fail "golive_site.conf 不是 UTF-8（像是 Unicode／UTF-16 存檔）：用 Notepad++ 另存成 UTF-8" }
    try { $ct = (New-Object System.Text.UTF8Encoding($false, $true)).GetString($cb) } catch { Fail "golive_site.conf 不是 UTF-8（像是 Big5 存檔）：用 Notepad++ 另存成 UTF-8" }
    $ct = $ct.TrimStart([char]0xFEFF)
    if ($ct.Contains("`r")) { $ct = $ct.Replace("`r`n", "`n").Replace("`r", "`n"); Write-Host "  ! golive_site.conf 有 Windows 換行，送過去的那份已改成 Linux 換行（本機檔沒動）" -ForegroundColor Yellow }
    if ($ct -notmatch '(?m)^\s*SITE_MAP=\(') { Fail "golive_site.conf 裡沒有 SITE_MAP=(…)，不像完整的設定檔" }

    # ---- 2. 抓釘死版本的選單與檢查程式，比對指紋 ----
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $stamp = (Get-Date -Format 'yyyyMMdd_HHmmss') + '_' + ([guid]::NewGuid().ToString('N').Substring(0, 6))
    $script:work = Join-Path $env:TEMP "golive_push_$stamp"   # 使用者自己的 %TEMP%（別的一般使用者讀不到）；結束一律刪
    $stage = Join-Path $script:work 'golive'
    New-Item -ItemType Directory -Path $stage -Force | Out-Null
    foreach ($name in $Pin.Keys) {
        $out = Join-Path $stage $name
        try { Invoke-WebRequest -UseBasicParsing -Uri ($Base + $name) -OutFile $out -TimeoutSec 60 } catch { Fail "下載 $name 失敗：$($_.Exception.Message)" }
        $h = (Get-FileHash -Algorithm SHA256 -LiteralPath $out).Hash
        if ($h -ne $Pin[$name]) { Fail "$name 指紋不對（應為 $($Pin[$name])，實際 $h），不送" }
        Ok "$name 指紋相符（釘死版本）"
    }
    # v1.2 U25 守門：選單／檢查程式會叫的子程式（run_sub X、sub_find X、X_v*.sh）一支都不能漏送，漏了就不送
    $need = New-Object System.Collections.Generic.SortedSet[string]
    foreach ($name in $Pin.Keys) {
        $txt = [IO.File]::ReadAllText((Join-Path $stage $name))
        foreach ($m in [regex]::Matches($txt, '\b(?:run_sub|sub_find)[ \t]+([A-Za-z][A-Za-z0-9_]*)')) { [void]$need.Add($m.Groups[1].Value) }
        foreach ($m in [regex]::Matches($txt, '\b([A-Za-z][A-Za-z0-9_]*)_v\*\.sh')) { [void]$need.Add($m.Groups[1].Value) }
    }
    if ($need.Count -eq 0) { Fail "守門沒抓到任何子程式引用（選單格式可能變了），不送；請檢查 golive_push.ps1 的守門規則" }
    $lack = @($need | Where-Object { $pre = $_; -not @($Pin.Keys | Where-Object { $_ -clike "${pre}_v*.sh" }).Count })
    if ($lack.Count) { Fail ("釘死版本缺子程式：" + ($lack -join '、') + "（選單會叫但本程式沒送；要改 golive_push.ps1 的 `$Pin 再發佈）") }
    Ok ("子程式齊全：" + ($need -join '、'))

    # ---- 3. 組包：設定檔＋安裝包（原樣）＋ menu.sh ＋ 新機上解開用的小程式 ----
    $lf = New-Object System.Text.UTF8Encoding($false)
    foreach ($x in $pick) {
        $dst = Join-Path $stage (Split-Path $x -Leaf)
        if ($x -eq $conf) { [IO.File]::WriteAllText($dst, $ct, $lf) } else { Copy-Item -LiteralPath $x -Destination $dst }
    }
    $menu = @(
        '#!/bin/bash',
        '# golive_push 產生：執行這個資料夾裡最新版的選單',
        'd=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)',
        'm=$(ls -1 "$d"/LINUX_init_menu_v*.sh 2>/dev/null | sort -V | tail -1)',
        '[ -n "$m" ] || { echo "找不到 $d/LINUX_init_menu_v*.sh"; exit 1; }',
        'exec bash "$m" "$@"'
    ) -join "`n"
    [IO.File]::WriteAllText((Join-Path $stage 'menu.sh'), $menu + "`n", $lf)
    $unpack = @(
        '#!/bin/bash',
        '# golive_push 產生：把送來的整包換成 /root/golive。先在暫存處設好權限，再換；換失敗把舊的放回去。',
        '# 舊的移到 /root/golive_old_<時間>_<編號>，並刪掉裡面含密碼／金鑰的 golive_site.conf*、edr_install.sh。',
        'set -u',
        't=$1; d=/root/golive; s=$t/golive; b=',
        '[ "$(id -u)" = 0 ] || { echo "要用 root 執行"; exit 1; }',
        'bash -n "$s/golive_site.conf" || { echo "golive_site.conf 語法錯，沒有換"; exit 1; }',
        'rm -f "$s/golive_unpack.sh"',
        '# v1.2 U25：RHEL 系先查防毒安裝檔有沒有這台版本（EL 主版號、架構）能用的；已裝 ds_agent 就不查。選單的挑法相同',
        'maj=$(. /etc/os-release 2>/dev/null; case " ${ID:-} ${ID_LIKE:-} " in *" rhel "*|*" centos "*|*" fedora "*|*" rocky "*|*" almalinux "*|*" ol "*) v=${VERSION_ID:-}; echo "${v%%.*}";; esac)',
        'if [ -n "$maj" ] && [ ! -e "$s/.no_av_check" ] && ! rpm -q ds_agent >/dev/null 2>&1; then',
        '  arch=$(uname -m); ok=; seen=',
        '  for f in "$s"/Agent-PGPCore-*.rpm /root/Agent-PGPCore-*.rpm; do',
        '    [ -f "$f" ] || continue',
        '    rel=; ra=; IFS=" " read -r rel ra < <(rpm -qp --qf "%{RELEASE} %{ARCH}\n" "$f" 2>/dev/null)',
        '    if [ -z "$rel" ] || [ -z "$ra" ]; then seen="$seen ${f##*/}(讀不出，檔案壞了？)"; continue; fi',
        '    if [ "$ra" != "$arch" ] && [ "$ra" != noarch ]; then seen="$seen ${f##*/}(架構 $ra)"; continue; fi',
        '    if [[ $rel =~ el([0-9]+) ]] && [ "${BASH_REMATCH[1]}" != "$maj" ]; then seen="$seen ${f##*/}(給 EL${BASH_REMATCH[1]})"; continue; fi',
        '    ok=$f; break',
        '  done',
        '  if [ -z "$ok" ]; then',
        '    echo "防毒安裝檔沒有這台能用的（這台 EL$maj／$arch；帶來的與 /root 裡有：${seen:- 無}）。"',
        '    echo "（這台不裝防毒、只想更新工具：公司 PC 加 -NoAvCheck 再跑）"',
        '    echo "請把 Agent-PGPCore-RedHat_EL$maj-*.rpm 放進公司 PC 的 golive_kit 資料夾再跑一次；原本的 /root/golive 沒動"',
        '    exit 1',
        '  fi',
        '  echo "防毒安裝檔可用：${ok##*/}"',
        'fi',
        'rm -f "$s/.no_av_check"',
        'chown -R root:root "$s" && chmod 700 "$s" && chmod 600 "$s"/* && chmod 700 "$s"/menu.sh "$s"/*_v*.sh || { echo "設權限失敗，沒有換"; exit 1; }',
        'if [ -e "$d" ] || [ -L "$d" ]; then',
        '  b=/root/golive_old_$(date +%Y%m%d_%H%M%S)_$$',
        '  mv "$d" "$b" || { echo "舊的 $d 移不走，沒有換"; exit 1; }',
        'fi',
        'if ! mv "$s" "$d"; then',
        '  echo "新的放不進 $d"; [ -n "$b" ] && mv "$b" "$d" && echo "已把舊的放回 $d"; exit 1',
        'fi',
        'if [ -n "$b" ]; then',
        '  [ -d "$b" ] && [ ! -L "$b" ] && rm -f "$b"/golive_site.conf* "$b"/edr_install.sh && chmod 700 "$b"',
        '  echo "原本的 $d 已移到 $b（已刪掉裡面的密碼設定檔、EDR 安裝檔）"',
        'fi',
        'ls -l "$d"',
        'echo "GOLIVE_PUSH_OK：好了，PuTTY 登入後執行 bash $d/menu.sh 選 A"'
    ) -join "`n"
    [IO.File]::WriteAllText((Join-Path $stage 'golive_unpack.sh'), $unpack + "`n", $lf)
    if ($NoAvCheck) { [IO.File]::WriteAllText((Join-Path $stage '.no_av_check'), "", $lf); Write-Host "  ! -NoAvCheck：新機解包前不查防毒安裝檔" -ForegroundColor Yellow }

    $tgzName = "golive_kit_$stamp.tgz"
    $tgz = Join-Path $script:work $tgzName
    $r = Invoke-Native $Tar @('-czf', $tgz, '-C', $script:work, 'golive')
    if ($r -ne 0) { Fail "打包失敗（tar rc=$r）" }
    Remove-Item -LiteralPath $stage -Recurse -Force   # 打包完就刪明文暫存
    Ok ("打包好 $tgzName（" + [math]::Round((Get-Item $tgz).Length / 1KB) + " KB）")

    if ($NoSend) { $script:keep = $true; Write-Host "NoSend：只打包，檔案在 $tgz（內含密碼，看完請刪）"; return }

    # ---- 4. 傳過去、解開（各問一次 root 密碼）；新機上的包與暫存不論成敗都刪 ----
    $sshOpt = @('-o', 'StrictHostKeyChecking=accept-new', '-o', 'ConnectTimeout=15')
    Write-Host "-- 傳檔到 $Ip（請輸入 $User 密碼）--" -ForegroundColor Cyan
    $r = Invoke-Native $Scp ($sshOpt + @($tgz, "${User}@${Ip}:/root/$tgzName"))
    if ($r -ne 0) { Fail "傳檔失敗（scp rc=$r）：IP、密碼、網路？新機上若有殘留 /root/$tgzName 請刪" }
    Write-Host "-- 在 $Ip 解開（再輸入一次 $User 密碼）--" -ForegroundColor Cyan
    # 遠端指令不用雙引號（PowerShell 5.1 傳給原生程式時不會跳脫）；路徑都沒有空白
    $remote = "umask 077; k=/root/$tgzName; t=`$(mktemp -d /root/.golive_in.XXXXXX) || { rm -f `$k; exit 1; }; trap 'rm -rf `$t `$k' EXIT; tar xzf `$k -C `$t --no-same-owner && bash `$t/golive/golive_unpack.sh `$t"
    $r = Invoke-Native $Ssh ($sshOpt + @("${User}@${Ip}", $remote))
    if ($r -ne 0) { Fail "新機上解開失敗（ssh rc=$r）：看上面訊息；包與暫存已自動刪掉，原本的 /root/golive 沒動或已放回" }
    Write-Host ""
    Write-Host "完成：PuTTY 登入 $Ip，執行  bash /root/golive/menu.sh  選 A" -ForegroundColor Green
}
catch {
    $m = "$($_.Exception.Message)"
    if ($m.StartsWith('GOLIVE_FAIL:')) { $m = $m.Substring(12) } else { $m = "未預期的錯誤：$m" }
    Write-Host "失敗：$m" -ForegroundColor Red
    $rc = 1
}
finally {
    if ($script:work -and -not $script:keep) { Remove-Item -LiteralPath $script:work -Recurse -Force -ErrorAction SilentlyContinue }
}
exit $rc
