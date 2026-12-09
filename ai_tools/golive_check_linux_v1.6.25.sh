#!/bin/bash
# v1.6.20：用 sh 執行時（RHEL 的 sh＝bash 的 posix 模式，不支援 <( )；Ubuntu 的 sh＝dash）→ 自動改用 bash 重跑。
#   要放在第一個函式之前：bash 一次讀一個完整指令就執行，這段先 exec 走，後面的 <( ) 不會被 posix 模式解析到。
if [ -z "${BASH_VERSION:-}" ] || case ":${SHELLOPTS:-}:" in *:posix:*) true;; *) false;; esac; then
    if [ -z "${GL_BASH_REEXEC:-}" ] && [ -f "$0" ] && command -v bash >/dev/null 2>&1; then
        GL_BASH_REEXEC=1; export GL_BASH_REEXEC; unset POSIXLY_CORRECT
        exec bash "$0" "$@"
    fi
    echo "請用 bash 執行：sudo bash $0" >&2; exit 2
fi
unset GL_BASH_REEXEC
# ============================================================
# 伺服器上線前檢查 v1.6.21（測試版）
#   v1.6.25 2026-12-09（008T 新機）：①U20 /opt 沒有 fcb*.tgz／register_satellite*.tgz 時，-F／選單 A 到本程式所在資料夾找同名包，
#                        可信（root 擁有、別人不可寫、非連結；資料夾也要 root 專用）就複製到 /opt（不覆蓋），使用者不用再手動搬
#                      ②U21 FCB 報告的標題列（第一欄 TWGCB-ID）不再被當成「結果欄無法辨識」：項次規則改成 TWGCB-／FCB- 後面要接數字；讀報告先去 UTF-8 BOM
#                      ③（Antigravity 檢核）可信判定改單次 stat、失敗＝不可信；程式資料夾每一層上層都要 root 專用；Satellite 挑包只挑可信的
#   v1.6.24 2026-12-09（007T 交機後使用者：「修好 script，等等我們再來一遍」）：
#                      ①U16 RHEL 8 公司 FCB 6 條自動修（--fix-item fcb8：0007 攝影機、0008 IEEE1394、0009 藍牙 → modprobe；0016 Ctrl+Alt+Del、0020 登入警語 → dconf；
#                        0019 sudo 用本人密碼 → /etc/sudoers.d/99-stig-password-policy，visudo 驗過才放）。只做 RHEL 8；各自先備份、可重跑、改完驗證
#                      ②U18 本機光碟來源（baseurl=file://）啟用但沒掛 → 先停用該 repo（--fix-item localrepo，備份 .repo），不然 dnf 全部失敗；1.20 多查 dstat（RHEL 8/9）
#                      ③單獨執行沒給 -e、conf 沒 GOLIVE_ENV 時，先用本機網段（SITE_MAP 第三欄）判正式／測試，判不出來才問（跟選單 A 同規則）
#   v1.6.23 2026-12-07（007T）：③2.7 沒有 /opt/fcb/fcbrhel.sh 但 /opt 有 fcb*.tgz → -F／選單 A 自己解開（只收 fcb/ 底下、無連結／..／裝置檔、
#                      tgz 要 root 擁有別人不可寫）、補 /root/cronjob/logs 與 root 排程（--fix-item fcbinst），再接 2.8 FCB 流程（使用者 12-04 定）
#                      ⑤1.16 報告不再另外直接跑 subscription-manager status（沒逾時，沒註冊時選單 4 停在 1.16 兩分多，007T 12-07）
#                      ④1.22 EDR 沒填 EDR_PROC／EDR_BIN（公開版）→ 選單 A 列進報告最上面「沒做到」，不再只是一個 WARN
#   v1.6.23 2026-12-07：給 WEBITv3 呼叫（NB-Q6）：①-F 結果檔多寫 VERDICT（GO／CHECK／NOGO，跟 HTML 大字裁定同規則）、各類計數、ENV、ROOT_PW_STATE、工單號、版號
#                      ②GL_A_NOEDR=1（選單 --api --no-edr）＝這次不裝 EDR，列報告最上面
#   v1.6.22 2026-12-04（007T 實測）：指令紀錄設定檔 v3——每次登入跳「-bash: HISTSIZE: readonly variable」（範本 /etc/bashrc 自己也設 HISTSIZE、HISTTIMEFORMAT，
#                      在我們上鎖之後才讀到）→ 改成「第一次出現提示字元」才把 history 設定蓋回並上鎖；掛勾（PROMPT_COMMAND、PS0、函式）照舊一開始就鎖。
#                      第一次檢查（輸出收進檔案）改成畫面逐項列出「正在查哪一項」、同一項超過 15 秒每 15 秒印「還在查」（007T：原本像卡死）
#                      不改 /etc/bashrc、/etc/profile。舊版（v2）裝過的主機 2.2 會判「要更新」，-F／--install-cmdlog 自動換新
#                      同時加固（Antigravity 檢核＋裁判）：載入時已被別人鎖住的不硬改、留 syslog 警告；一律 builtin declare -g；開機檔改過 history 設定
#                      → 上鎖後重新載入舊紀錄；promptvars 被關掉會開回；子 shell 帶 export 的舊旗標照樣記；bash 4.4 以前沒有 PS0 改成跑完補送；
#                      登入時讀不到別人行程的 environ 不再印 Permission denied
#   v1.6.21 2026-12-04（007T 實測）：①沒註冊（沒有 /etc/pki/consumer/cert.pem）就不呼叫 subscription-manager（內網連不到 Red Hat，每次卡約 2 分鐘、A 會叫好幾次）；
#                      有註冊也最多等 30 秒，逾時寫「連不到註冊伺服器」算不合格 ②dnf／yum 安裝一律加逾時（單次連線 20 秒、整體 10 分鐘）
#                      ③等比較久的步驟（第一次檢查、查註冊、跑註冊、裝套件）畫面印「正在做什麼」④自動設定失敗時，原因（輸出最後 3 行）印到畫面
#   v1.6.20 2026-12-04：用 sh 執行（RHEL 的 sh＝bash posix 模式，不支援 <( )）→ 最前面自動改用 bash 重跑（007T 實測選單踩到）
#   v1.6.19 2026-12-04：目標「除了 IP，選單 A 全部搞定」（使用者 12-04 定）——-F／選單 A 再多自動設定（各自先備份、驗證失敗還原）：
#                      1.10 SNMP：沒裝就裝、註解 public、寫入 golive_site.conf 的 community（值不進任何報告／log）、啟動 snmpd（--fix-item snmp）
#                      1.16 Satellite：/opt/register_satellite*.tgz 解開跑 register_satellite.sh，輸出只寫 root 600 的 log（內含 token，不進報告）；找不到 tgz＝跳過寫報告
#                      3.1 SSH 弱加密：去掉弱演算法明列在 sshd_config 最前面；RHEL 8 的系統加密政策（CRYPTO_POLICY 從指令列帶 -o，比設定檔優先）
#                          → /etc/sysconfig/sshd 設 CRYPTO_POLICY= 才生效；sshd -t 過才重啟，起不來還原。檢查也改看「服務實際會用的」（含 RHEL 8 政策），舊版 RHEL 8 可能漏報 CBC
#                      root 密碼（只在選單 A）：golive_site.conf 的 ROOT_PW_PROD／ROOT_PW_UAT（明碼，使用者選的），chpasswd 走 stdin、不印值；
#                          正式／測試判斷不出來、沒填、conf 不是 600／400 → 跳過並寫報告；已經是同一個密碼就不改
#                      1.6 AP 帳號 sudo：只有正式機 FAIL；測試機有 sudo＝INFO 並列出帳號；判斷不出來＝WARN；非 root 的 UID 0 兩邊都 FAIL（只檢查不拿掉）
#                      2.8 FCB 逐項自動修第一批（只動低風險、可驗證、可還原的）：passwd／shadow／group／gshadow（含 - 備份檔）擁有者與權限、
#                          GRUB 設定檔權限（BIOS）、停用 cramfs／squashfs／udf／usb-storage／dccp／sctp／rds／tipc 模組、ASLR、ICMP／來源路由／log_martians／SYN cookies／IPv6 RA 等網路參數
#                          （rp_filter 只在單一網卡時；IP 轉送不動）；流程＝先重跑 FCB → 對不合格項逐項修＋驗證 → 再重跑 FCB → 最終報告
#                      1.3 DNS：/etc/resolv.conf 有 chattr +i 也能改（改完加回）；範本 dns=none＋舊手寫 resolv.conf 的情況照樣寫對
#                      -F 自動設定順序：/etc/hosts、DNS → Satellite → 其他（裝套件要先有 DNS 與 repo）；缺資料＝「跳過」不算失敗，原因列報告最上面
#                      環境變數 GL_A_RESULT＝選單 A 給的暫存檔：寫報告資料夾、tar.gz、SHA256SUMS 路徑（選單重開機前印出來）
#                      root 密碼紀錄（老賈 12-04）：設好 root 密碼後留 /root/.golive_rootpw（root 600；只記設定時間、shadow 第 3 欄、版號，不記密碼／雜湊）；
#                      --root-pw-state（只讀）與 --sitecheck-json 的 root_pw_state 回 set_by_golive／changed_since／unknown（WEBITv3：unknown 一律當已交 PAM）；
#                      選單 A 遇 changed_since 或紀錄檔壞掉 → 不做任何自動設定（含主機名、臨時帳號、防毒、EDR），只檢查出報告、不重開；沒有紀錄檔＝新機，照做
#                      修 v1.6.18 bug：--fix-item 只把第 2 個參數傳進去，「sysacct PROD」永遠收不到 PROD（1.17 自動拿掉其實沒做過）
#   （v1.6.18 經 Antigravity 檢核 11 點：DNS 必敗 bug、xinetd 整個停、容器網路、sudoers 續行／別名、群組還原、snmp 大小寫、postfix 誤啟動等照改）
#   v1.6.18 2026-12-03：設定＋檢查（使用者：「我的本意是 設定＋檢查」）——-F／選單 A 多自動設定 6 項（--fix-item，各自先備份、驗證失敗還原）：
#                      1.3 DNS（只寫 search＋本機房 nameserver，不動 IP；resolv.conf 是連結就不改）、1.8 停用主機防火牆＋SELinux disabled（setenforce 0，RHEL 9+ grubby selinux=0）、
#                      1.17 正式機系統帳號拿掉 sudo（正式／測試判斷不出來、或你正用它 sudo 時不做；visudo 沒過還原）、1.21 relayhost、3.4 註解 SNMP public、3.5 關 telnet 服務
#                      SELinux 已設 disabled 但還沒重開：目前 Permissive＝INFO、還 Enforcing＝WARN
#   v1.6.17 2026-12-03：HTML「本次自動設定紀錄」改深色字＋正黑體 15px（原本淺灰底淺綠字看不清楚）
#   v1.6.16 2026-12-03：1.23 臨時帳號沒設到期日、到期太久（正式／測試）都改 INFO（使用者：「放 WARN 好像不合理」）；逾期沒鎖、權限殘留、過期可 sudo 仍 FAIL
#   v1.6.15 2026-12-03：1.23 臨時帳號開放中（含正式機、環境判斷不出來）改 INFO；2.8 不合格 0 但有無法辨識的列改 INFO（使用者：「這算 OK」）
#   v1.6.14 2026-12-03：①1.6 不把臨時安裝帳號（appinstall，1.23 管）當 AP 帳號，不再因它有 sudo 判 FAIL
#                      ②1.23 臨時帳號還開著（正式機超過 7 天、或正式／測試判斷不出來）改 WARN，不擋上線（使用者 2026-12-03：「算 INFO 或 WARN」）；
#                        逾期沒鎖、帳號刪了權限檔還在、過期仍可 sudo 這類真的漏洞維持 FAIL
#                      ③SOP 對照拿掉不檢查的 STEP 04（掛載光碟）、13（GRUB），其餘連續編成 01～21，說明後附 SOP 原步驟號
#   v1.6.13 2026-12-03：①SOP STEP 01 /etc/hosts 沒那一行改 WARN（不擋上線；-F 照樣補）
#                      ②-F --auto（選單 A 用）：完全不問；EDR 沒裝就直接裝（機房代碼、同機房同環境只有一組才裝，否則跳過）；
#                        沒做到的（選單傳來的 GL_A_NOTES＋EDR 跳過原因）列在報告最上面；--print-env 印 PROD／UAT／UNKNOWN（conf GOLIVE_ENV → SITE_MAP 第三欄）
#                      ③主機概況帳號頁只列有風險的（可登入、有密碼、有 sudo、UID 0、過期沒鎖），其他系統帳號收成一行；
#                        「sudo 免密碼規則 N 條」點進去列出是哪幾條（帳號／指令／檔案）
#   v1.6.12 2026-12-03：-F（選單 A）多修兩項：①SOP STEP 01 /etc/hosts 沒有「本機IP 短名 完整名」→ 備份後在檔尾補一行（不動別人的行）
#                      ②2.8 FCB 不合格裡有已知修法的項次自動修再重跑 FCB：FCB-01-002-0017 Ctrl-Alt-Del、TWGCB-01-012-0132 audit 套件；其他（含 0144 例外候選）照舊人工
#                      備份多收 /etc/hosts、/etc/systemd/system.conf
#                      ③RHEL 10 內建例外（使用者 2026-12-03 定，原因：FCB 目前不支援 RHEL 10）：TWGCB-01-012-0132（audit 套件有裝才算）、TWGCB-01-012-0144（audit 核心工具都 root:root 才算）、
#                        FCB-01-002-0017 Ctrl-Alt-Del 直接算例外；不用在 golive_site.conf 簽核，報告標「RHEL 10 內建例外」
#   v1.1 2026-12-02：內部值移到 golive_site.conf、加 chrony maxdistance、防毒認不到改 WARN
#   v1.2 2026-12-02：依 Antigravity 檢核修 SELinux/TLS/FCB/sshd 誤判、/tmp 與 conf 權限、community 遮罩、選單 F3
#   v1.3 2026-12-02：加 HTML 報告
#   v1.4 2026-12-02：項次改成跟公司檢查表一樣（1 基本設定…7 其他）；報告每項「##項次 名稱」＋一行一個指令
#   v1.6.1 2026-12-02：1.6 不檢查自動化帳號（AUTO_ACCOUNTS，預設 ansible）
#   v1.6.2 2026-12-02：conf_lines 加 -h（多檔 grep 會帶檔名前綴，2.6 chrony／maxdistance、sudoers 判斷全被誤判）；chrony 修正改 sed $a（檔尾沒換行也不黏行）；2.8 加找 /tmp/FCB_*.txt、Non 改數第 2 欄、列出沒過的項次與名稱
#   v1.6.3 2026-12-02：-F 沒有可自動設定的項目、或回答不設定時，把第一次檢查的完整結果印出來（原本只印一行摘要，使用者以為沒全部檢查）
#   v1.6.4 2026-12-02：使用者「檢查表沒有就別加，亂加反而出事」→ 1.17 拿掉 UID/GID 比對（只留正式機不可 sudo）、1.19 管理主機金鑰整項拿掉；設定檔不再必填 SYS_UID/SYS_GID/MGMT_HOSTS；1.17 可 sudo 時列出授權來源（群組＋sudoers 檔名:設定行，文字報告另附 sudo -l）
#   v1.6.9 2026-12-03：2.2 指令紀錄（cmdlog）：每個人的 history 帶時間＋即時寫入＋不互蓋＋readonly，每個指令「執行前」（PS0）連同本人（sudo 後仍是本人）／來源 IP／tty／session 寫 syslog local6 → /var/log/cmdlog（密碼常見寫法遮罩、長指令切段）；
#                      2.2 改判「設定檔在＋rsyslog 規則在＋logrotate 在＋測試訊息寫得進去」；-F 自動設定（先備份）；也可單獨 --install-cmdlog；SOP STEP 20 HISTSIZE 改為 ≥5000 即可
#                      （經 Antigravity 檢核 14 點：接受 9 點、部分接受 1 點；不接受 5 點交 Antigravity 裁判，全判維持）
#   v1.6.10 2026-12-03：1.12 防毒改判 rpm -q ds_agent（095T 實查 Trend Micro Deep Security）＋服務執行中，有裝沒跑／沒裝＝FAIL、只認到他牌程序＝WARN；新增 1.23 臨時安裝帳號 appinstall（只查不改）：逾期沒移除（沒鎖或權限還在）、帳號刪了 sudoers.d 權限檔還在＝FAIL，正式機到期 >7 天或沒設＝FAIL、≤7 天＝WARN
#                      1.22 EDR：EDR_BIN 在＋程序 EDR_PROC 在跑＝PASS（舊 EDR 套件 EDR_OLD_PKG 還在＝WARN）；公開版沒有預設值，要在 golive_site.conf 填，沒填＝WARN；沒裝＋同目錄有合一支安裝檔 edr_install.sh（內部產生，含金鑰不進 git）
#                      → 互動執行時問要不要順便裝（預設不裝），依機房（golive_site.conf EDR_SITE_CODE）／正式測試選群組，裝完重跑檢查；-F -y、-s、--sitecheck-json、沒終端機不問
#   v1.6.11 2026-12-03：5.4 syslog 轉送 ArcSight：依本機 IP→機房→SITE_DNS_SETS 第 4 欄；同機房那行生效＋rsyslog 執行中＝PASS、轉到別的機房或同時開兩個以上＝WARN、
#                      沒設：正式機 FAIL／測試機 WARN（測試機也檢查，不再 N/A）；--install-arcsight（-F 白名單、選單）＝備份後只去掉範本註解行「#*.* @<本機房IP>:<埠>」的 #，
#                      沒有那行才在檔尾加，埠預設 15000（golive_site.conf ARCSIGHT_PORT），rsyslogd -N1 驗過才重啟，失敗還原；--install-edr（選單用）；
#                      1.23 臨時帳號改「到期自己鎖、AP 再申請就重新開放」：帳號已過期（PAM 擋登入與 sudo）＝已關閉＝PASS（sudoers.d 檔保留供重新開放，列 INFO）；標題版號改用同一個變數
#   v1.6.8 2026-12-03：①1.2 測試網段主機名要以 T 結尾（SITE_MAP 選填第三欄 正式/測試）②-r 需求單軟體清單（HTML 第 8 頁，缺＝不可上線）
#                      ③Site Check 主機概況（HTML 第 7 頁：硬體/系統、磁碟儲存、網路防火牆、軟體服務、排程、帳號 sudo；只資訊＋黃燈注意，不影響上線裁定）
#                      ⑤工單號（-t，正式報告）／測試備註（-m，測試報告：檔名帶 _TEST、報告大字標非正式）；結尾產 SHA256SUMS 並印出要貼進工單的雜湊值
#                      ④同一份 JSON（schema 1）：-s 只跑主機概況、--sitecheck-json 只印 JSON 到 stdout（給 Ansible／WEBITv3 直接呼叫）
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
# 性質：**只讀**。不改任何設定；Fix 檔只產生、不執行。（例外：2.2 會送一行測試訊息到 syslog local6，確認指令紀錄有在寫；-F／--install-cmdlog／--install-arcsight／--install-edr 才會改設定）
#
# 產出（OUT_DIR）：
#   1. GoLive_Report_<host>_<date>.txt — 逐項指令＋輸出（給主管/稽核）
#   2. GoLive_Review_<host>_<date>.txt — 勾選表＋不符合清單（自己看）
#   3. GoLive_Fix_<host>_<date>.sh     — 建議修正（只含 FAIL，全部註解）
#   4. GoLive_Report_<host>_<date>.html — 同上內容的網頁版（版面比照 SOP 附錄 C 勾選表，可排序、點開看指令輸出）
#   5. GoLive_<host>_<date>.tar.gz
#
# 用法：sudo bash golive_check_linux_v1.6.12.sh        進選單（1-7 勾選、↑↓ 移動、Enter 執行、R 全部、F3/q 離開）
#       sudo bash golive_check_linux_v1.6.12.sh -a     全部執行
#       sudo bash golive_check_linux_v1.6.12.sh -c 13  只跑 1、3 區
#       sudo bash golive_check_linux_v1.6.12.sh -a -r 需求單.txt   加檢查需求單指定的軟體
#       sudo bash golive_check_linux_v1.6.12.sh -a -t CHG123456   正式報告（帶工單號）；測試用 -m "備註"
#       sudo bash golive_check_linux_v1.6.12.sh -s     只跑主機概況（Site Check），產 HTML＋JSON
#       sudo bash golive_check_linux_v1.6.12.sh --sitecheck-json   只把主機概況 JSON 印到 stdout（其他訊息走 stderr）
#       sudo bash golive_check_linux_v1.6.12.sh --install-cmdlog   只安裝「每個人的指令紀錄」（2.2，先備份）
#       sudo bash golive_check_linux_v1.6.12.sh --install-arcsight [-n]   只設定 syslog 轉送本機房 ArcSight（5.4，先備份；-n 只列不改）
# ============================================================

# 不用 set -o pipefail：本腳本大量 `cmd | grep -q`，pipefail 會因 SIGPIPE 間歇誤判（v1.2 拿掉）
GL_VER="1.6.25"                     # 版號（標題、報告都用這個）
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
# v1.6.21（007T）：等比較久的步驟印「正在做什麼」——寫到終端機（第一次檢查、自動設定的輸出會被收進檔案，寫 stdout 看不到）；沒有終端機就寫 stderr
wait_msg() {   # JSON／只讀查詢模式不印（給 WEBITv3 讀的，不要多東西）
    [[ ${SC_MODE:-} == json || ${SC_MODE:-} == rootpw ]] && return 0
    { printf '      … %s\n' "$*" > /dev/tty; } 2>/dev/null || printf '      … %s\n' "$*" >&2; }
SM_TIMEOUT=30   # subscription-manager 最多等幾秒
sm_query() {   # 1.16 共用：設 SM_CODE（ok／none 沒裝／unreg 沒憑證／timeout／err 讀不到狀態／status 狀態不合格）、SM_ST、SM_WHY（給人看的一句）；回 0＝已註冊
    SM_ST=""; SM_OUT=""; SM_WHY=""; SM_CODE=err; local o r=0
    command -v subscription-manager >/dev/null 2>&1 || { SM_CODE=none; SM_WHY="沒有 subscription-manager"; return 1; }
    # 沒註冊就不問伺服器：內網連不到 subscription.rhsm.redhat.com，status 會卡約 2 分鐘才回（007T 實測）
    [[ -s /etc/pki/consumer/cert.pem ]] || { SM_CODE=unreg; SM_WHY="未註冊（沒有 /etc/pki/consumer/cert.pem，沒有問註冊伺服器）"; return 1; }
    wait_msg "查註冊狀態（subscription-manager status，最多 ${SM_TIMEOUT} 秒）"
    o=$(LC_ALL=C timeout -k 5 "$SM_TIMEOUT" subscription-manager status 2>&1) || r=$?
    SM_OUT=$o   # v1.6.23：給 1.16 報告用，不再另外跑一次
    if (( r == 124 || r == 137 )); then SM_CODE=timeout; SM_WHY="連不到註冊伺服器（subscription-manager status 等了 ${SM_TIMEOUT} 秒沒回應）"; return 1; fi
    SM_ST=$(awk -F: '/Overall Status/{gsub(/^ +| +$/,"",$2);print $2;exit}' <<<"$o")
    if [[ -z $SM_ST ]]; then   # 沒有 Overall Status：連線被拒、TLS、DNS 等立即失敗 → 帶出第一行錯誤（不當成未註冊，也不重跑註冊）
        SM_WHY="subscription-manager 讀不到註冊狀態（rc=$r）：$(grep -v '^[[:space:]]*$' <<<"$o" | head -n 1 | tr -d '\000-\037\177' | cut -c1-150)"; return 1; fi
    SM_CODE=status; SM_WHY="Overall Status: $SM_ST"
    [[ $SM_ST == Current || $SM_ST == Registered ]] || { [[ $SM_ST == Disabled ]] && grep -qi 'Simple Content Access' <<<"$o"; } || return 1
    SM_CODE=ok
}
PKG_TIMEOUT=600   # 裝套件整體最多幾秒；dnf／yum 另設單次連線 20 秒、只重試 1 次（沒有套件來源時不要卡很久）
SITE_CONF="$SCRIPT_DIR/golive_site.conf"   # 固定同目錄，不接受環境變數覆寫（裁判 2026-12-02）
# v1.6.8：只跑主機概況（-s／--sitecheck-json）時設定檔可以沒有（只少了機房／網段區分）；有的話照樣驗權限
SC_MODE=""; for _a in "$@"; do case $_a in -s|--sitecheck) SC_MODE=html;; --sitecheck-json) SC_MODE=json;; --root-pw-state) SC_MODE=rootpw;; --install-cmdlog) SC_MODE=cmdlog;; --install-arcsight) SC_MODE=arcsight;; --install-edr) SC_MODE=edr;; esac; done
if [[ $SC_MODE == json || $SC_MODE == rootpw ]]; then exec 3>&1 1>&2; fi   # JSON 模式：fd3＝JSON，其他輸出全部走 stderr，避免污染 stdout
if [[ ! -f $SITE_CONF && -n $SC_MODE ]]; then
    echo "（沒有 golive_site.conf：主機概況照跑，機房／網段區分顯示未知）"; SITE_MAP=(); SITE_DNS_SETS=(); NO_CONF=1
elif [[ ! -f $SITE_CONF ]]; then
    echo "找不到設定檔：$SITE_CONF"
    echo "建立方式：cp $SCRIPT_DIR/golive_site.conf.example $SCRIPT_DIR/golive_site.conf"
    echo "          再用 vi 把每個 <填入> 換成公司內部值（網段表轉檔方式寫在檔尾）。"
    exit 2
fi
# root 會 source 這個檔 → 檔案與所在資料夾必須 root 擁有、群組/其他人不可寫，否則拒跑
MISS_CONF=""
if [[ -z ${NO_CONF:-} ]]; then
for f in "$SITE_CONF" "$(dirname "$SITE_CONF")"; do
    if [[ $(stat -c %u "$f") != 0 ]] || (( 0$(stat -c %a "$f") & 022 )); then
        echo "設定檔或其資料夾權限不安全：$f（$(stat -c '%U %a' "$f")）"
        echo "請執行：chown root:root \"$f\" && chmod go-w \"$f\"（設定檔建議 chmod 600）"
        exit 2
    fi
done
# shellcheck source=/dev/null
. "$SITE_CONF"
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
    # v1.6.8：第三欄選填「正式|測試」（也接受 PROD|UAT），沒填＝不判主機名結尾
    [[ $e =~ ^$_ip/([0-9]|[12][0-9]|3[0-2])\|[^|\<]+(\|(正式|測試|PROD|UAT|prod|uat))?$ ]] || { MISS_CONF+="SITE_MAP[$e](第三欄只能 正式／測試) "; break; }
done
fi   # NO_CONF
AV_PROC_REGEX=${AV_PROC_REGEX:-ds_agent}
# 1.22 EDR（v1.6.10）：都有預設；值會進指令與 pgrep，限安全字元，不合就退回預設
EDR_PROC=${EDR_PROC:-}; [[ -z $EDR_PROC || $EDR_PROC =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]*$ ]] || EDR_PROC=""
EDR_BIN=${EDR_BIN:-}; [[ -z $EDR_BIN || $EDR_BIN =~ ^/[A-Za-z0-9._/-]+$ ]] || EDR_BIN=""
EDR_OLD_PKG=${EDR_OLD_PKG:-}; [[ -z $EDR_OLD_PKG || $EDR_OLD_PKG =~ ^[A-Za-z0-9_][A-Za-z0-9_.+-]*$ ]] || EDR_OLD_PKG=""
EDR_INSTALLER=${EDR_INSTALLER:-edr_install.sh}; [[ $EDR_INSTALLER =~ ^[A-Za-z0-9_][A-Za-z0-9._-]*$ ]] || EDR_INSTALLER=edr_install.sh
declare -p EDR_SITE_CODE >/dev/null 2>&1 || EDR_SITE_CODE=()
# 5.4 ArcSight 埠（v1.6.11）：公司範本 rsyslog.conf 是 15000，不是 514
ARC_PORT=${ARCSIGHT_PORT:-15000}
[[ $ARC_PORT =~ ^[1-9][0-9]{0,4}$ ]] && (( ARC_PORT <= 65535 )) || { MISS_CONF+="ARCSIGHT_PORT(要 1～65535) "; ARC_PORT=15000; }
PROD_T_WARN_REGEX=${PROD_T_WARN_REGEX:-'[0-9][Tt]$'}   # 1.2 正式網段主機名符合這個就提醒（可能放錯網段）；golive_site.conf 可改
if [[ -n $MISS_CONF ]]; then
    if [[ -n $SC_MODE ]]; then echo "（設定檔還沒填完：$MISS_CONF；主機概況照跑）"
    else echo "設定檔 $SITE_CONF 還沒填完或格式不對：$MISS_CONF"; exit 2; fi
fi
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
# 內建 OS 例外（不用簽核，v1.6.12 使用者定）：四個陣列同索引；FN 空＝不另驗
FCB_OSEXC_OS=(  'rhel 10' 'rhel 10' 'rhel 10' )
FCB_OSEXC_ID=(  'TWGCB-01-012-0132' 'TWGCB-01-012-0144' 'FCB-01-002-0017' )
FCB_OSEXC_WHY=( 'FCB 目前不支援 RHEL 10' 'FCB 目前不支援 RHEL 10' 'FCB 目前不支援 RHEL 10' )
FCB_OSEXC_FN=(  'exc_audit_pkg' 'exc_audit_tools_root' '' )
fcb_osexc() { local i; for i in "${!FCB_OSEXC_ID[@]}"; do [[ ${FCB_OSEXC_ID[$i]} == "$1" && ${FCB_OSEXC_OS[$i]} == "$OS_FAMILY $OS_VER" ]] && { echo "$i"; return 0; }; done; return 1; }
exc_audit_pkg() { if rpm -q audit audit-libs >/dev/null 2>&1; then echo "audit、audit-libs 已安裝"; return 0; fi; echo "audit／audit-libs 沒裝齊"; return 1; }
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
fcb_verify() { case $1 in exc_audit_tools_root) exc_audit_tools_root ;; exc_audit_pkg) exc_audit_pkg ;; *) echo "未知的另驗函式 $1"; return 1 ;; esac; }
fcb_trusted() {    # $1=檔案：一般檔、非連結、root 擁有、群組與其他人不可寫（v1.6.25：單次 stat，stat 失敗＝不可信）
    [[ -f $1 && ! -L $1 ]] || return 1
    local st u a; st=$(stat -c '%u %a' -- "$1" 2>/dev/null) || return 1; read -r u a <<<"$st"
    [[ $u == 0 && $a =~ ^[0-7]+$ ]] && (( (8#$a & 8#022) == 0 ))
}
dir_rootonly() {   # v1.6.25：$1=絕對路徑資料夾：它與每一層上層都不是連結、root 擁有、群組與其他人不可寫；stat 失敗＝不符合
    local d=$1 st u a
    [[ $d == /* ]] || return 1
    while :; do
        [[ -d $d && ! -L $d ]] || return 1
        st=$(stat -c '%u %a' -- "$d" 2>/dev/null) || return 1; read -r u a <<<"$st"
        [[ $u == 0 && $a =~ ^[0-7]+$ ]] && (( (8#$a & 8#022) == 0 )) || return 1
        [[ $d == / ]] && return 0
        d=${d%/*}; [[ -n $d ]] || d=/
    done
}
opt_tgz() {   # v1.6.25：$1=檔名開頭 → /opt 最新、可信的安裝包；不可信的不會遮住較舊的可信包（fcb 與 register_satellite 共用）
    local p best=""; shopt -s nullglob
    for p in /opt/"$1"*.tgz /opt/"$1"*.tar.gz; do fcb_trusted "$p" || continue; [[ -z $best || $p -nt $best ]] && best=$p; done
    shopt -u nullglob; [[ -n $best ]] && printf '%s\n' "$best"
}
# v1.6.25：程式資料夾的實際路徑（解開連結）
pkg_dir() { local d; d=$(cd -P -- "$SCRIPT_DIR" 2>/dev/null && pwd -P) && printf '%s\n' "$d"; }
pkg_local() {   # v1.6.25 U20：$1=檔名開頭（fcb／register_satellite）→ 程式資料夾裡最新、可信的安裝包（資料夾每一層要 root 專用、不是 /opt 本身）
    local d p best=""; d=$(pkg_dir) || return 1
    [[ $d != /opt ]] && dir_rootonly "$d" || return 1
    shopt -s nullglob
    for p in "$d/$1"*.tgz "$d/$1"*.tar.gz; do fcb_trusted "$p" || continue; [[ -z $best || $p -nt $best ]] && best=$p; done
    shopt -u nullglob; [[ -n $best ]] && printf '%s\n' "$best"
}
pkg_hint() {   # v1.6.25 U20：程式資料夾有同名包但沒被採用時，印一句原因（沒有就不印）
    local d p bad="" ok=1; d=$(pkg_dir) || return 0
    [[ $d != /opt ]] && dir_rootonly "$d" || ok=0
    shopt -s nullglob
    for p in "$d/$1"*.tgz "$d/$1"*.tar.gz; do (( ok )) && fcb_trusted "$p" || bad+="${p##*/} "; done
    shopt -u nullglob
    [[ -n $bad ]] && printf '（程式資料夾 %s 有 %s但沒採用：檔案要 root 擁有、別人不可寫、不是連結，資料夾每一層也要 root 專用；例 chown root:root 檔案 && chmod 600 檔案）' "$d" "$bad"
    return 0
}
fcb_tgz_ok() {   # v1.6.25（裁判）：$1=要驗的檔 $2=顯示名；0＝合格；1＝解不開；3＝內容不對（只能有 fcb/ 一般檔、要有 fcb/fcbrhel.sh、無連結或 ..）
    local f=$1 n=${2:-$1} lsv lst
    lsv=$(LC_ALL=C tar -tvzf "$f" 2>/dev/null) || { echo "$n 解不開（壞檔？）"; return 1; }
    lst=$(LC_ALL=C tar -tzf "$f" 2>/dev/null) || { echo "$n 解不開（壞檔？）"; return 1; }
    if grep -Eq '^[^-d]' <<<"$lsv" || grep -Evq '^(\./)?fcb(/|$)' <<<"$lst" || grep -Eq '(^|/)\.\.(/|$)' <<<"$lst" \
       || ! grep -Eq '^d.* (\./)?fcb/?$' <<<"$lsv" || ! grep -Eq '^-.* (\./)?fcb/fcbrhel\.sh$' <<<"$lsv"; then
        echo "SKIP：FCB 沒裝：$n 內容不對（要只有 fcb/ 資料夾的一般檔、要有 fcb/fcbrhel.sh、不可有連結或 ..），不解開"; return 3; fi
    return 0
}
sat_tgz_ok() {   # v1.6.25（裁判）：$1=要驗的檔 $2=顯示名；0＝合格；1＝解不開；3＝內容不對（只能有 register_satellite/、無連結或 ..）
    local f=$1 n=${2:-$1} x l
    x=$(LC_ALL=C tar -tvzf "$f" 2>/dev/null) || { echo "$n 解不開（壞檔？）"; return 1; }
    l=$(LC_ALL=C tar -tzf "$f" 2>/dev/null) || { echo "$n 解不開（壞檔？）"; return 1; }
    if grep -Eq '^[lh]' <<<"$x" || grep -Evq '^(\./)?register_satellite(/|$)' <<<"$l" || grep -Eq '(^|/)\.\.(/|$)' <<<"$l"; then
        echo "SKIP：Satellite 沒註冊：$n 裡面不是只有 register_satellite/ 資料夾（或有連結、..），不解開"; return 3; fi
    return 0
}
pkg_stage() {   # v1.6.25 U20：/opt 沒有可信的 $1 包時，把 pkg_local 找到的包複製到 /opt（不覆蓋、root 600）
    # $2＝內容驗證函式（fcb_tgz_ok／sat_tgz_ok）：驗過才放進 /opt，壞包不落地（裁判 12-09）
    # 回傳 0＝已複製；1＝不用或沒得複製；2＝有可信來源但沒複製成（原因已印）；3＝來源內容不對（原因已印，/opt 沒動）
    local src dst tmp
    [[ -n $(opt_tgz "$1") ]] && return 1
    src=$(pkg_local "$1") || return 1
    [[ -d /opt && ! -L /opt ]] && dir_rootonly /opt || { echo "程式資料夾有 $src，但 /opt 不是 root 專用，不複製"; return 2; }
    dst=/opt/${src##*/}
    [[ -e $dst || -L $dst ]] && { echo "程式資料夾有 $src，但 /opt 已有同名的 $dst（不可信、沒採用），不覆蓋；請人工確認"; return 2; }
    tmp=$(umask 077; mktemp /opt/.golive_pkg_XXXXXX) || { echo "/opt 建不了暫存檔，不複製 $src"; return 2; }
    # 先複製到暫存檔（-P 不跟連結）、驗過再 ln（目的已存在就失敗，不覆蓋；不用 cp -n，新版 coreutils 會印警告）
    if cp -P --preserve=timestamps -- "$src" "$tmp" && [[ -f $tmp && ! -L $tmp ]] && fcb_trusted "$src" \
       && chown root:root "$tmp" && chmod 600 "$tmp" && cmp -s -- "$src" "$tmp"; then
        local vr=0; [[ -n ${2:-} ]] && { "$2" "$tmp" "$src" || vr=$?; }
        (( vr )) && { rm -f -- "$tmp"; (( vr == 3 )) && return 3; return 2; }
        if ln -T -- "$tmp" "$dst"; then rm -f -- "$tmp"; echo "已從程式資料夾複製 $src → $dst"; return 0; fi
    fi
    rm -f -- "$tmp"; echo "從程式資料夾複製 $src 到 /opt 失敗"; return 2
}
# 公司自訂 FCB 項（官方 TWGCB 文件沒有）：三個陣列同索引
FCB_KB_ID=(  'FCB-01-002-0017' )
FCB_KB_HOW=( '停用 Ctrl-Alt-Del 重開機（RHEL 10 預設沒有 /etc/systemd/system.conf，FCB 腳本讀不到就判不過）：
[ -f /etc/systemd/system.conf ] || printf "[Manager]\n" > /etc/systemd/system.conf
grep -q "^CtrlAltDelBurstAction=none" /etc/systemd/system.conf || echo "CtrlAltDelBurstAction=none" >> /etc/systemd/system.conf
systemctl mask ctrl-alt-del.target
systemctl daemon-reexec' )
FCB_KB_VER=( 'grep -E "^\[Manager\]|^CtrlAltDelBurstAction" /etc/systemd/system.conf 要有 [Manager] 與 CtrlAltDelBurstAction=none；systemctl is-enabled ctrl-alt-del.target 要是 masked' )
# -F 可自動修的 FCB 項次（兩個陣列同索引）：只收「有官方／公司寫好的修法、可重跑、不會動到帳號密碼網路」的
FCB_AUTO_ID=(  'FCB-01-002-0017' 'TWGCB-01-012-0132' )
FCB_AUTO_CMD=( '{ [ -f /etc/systemd/system.conf ] || printf "[Manager]\n" > /etc/systemd/system.conf; } && { grep -q "^CtrlAltDelBurstAction=none" /etc/systemd/system.conf || echo "CtrlAltDelBurstAction=none" >> /etc/systemd/system.conf; } && systemctl mask ctrl-alt-del.target && systemctl daemon-reexec'
               'rpm -q audit audit-libs >/dev/null 2>&1 || if command -v dnf >/dev/null; then timeout -k 10 600 dnf -y --setopt=timeout=20 --setopt=retries=1 install audit audit-libs; else timeout -k 10 600 yum -y --setopt=timeout=20 --setopt=retries=1 install audit audit-libs; fi' )
GCB_REF="$SCRIPT_DIR/gcb_ref_rhel9.json"   # TWGCB-01-012 官方說明文件轉檔（公司內部才有；沒有時第 6 頁只顯示項次）
FCB_CRON='00 16 * * 1,4 /usr/bin/flock -w 0 /root/cronjob/logs/fcbrhel.lock sh /opt/fcb/fcbrhel.sh > /root/cronjob/logs/fcbrhel.log 2>&1'   # 2.7 排程範本（2026-12-02 測試機實查）；v1.6.23 移到全域給 --fix-item fcbinst 用
# v1.6.23：/opt 最新、可信的 FCB 安裝包（v1.6.25 改用共用 opt_tgz）
fcb_tgz() { opt_tgz fcb; }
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

# v1.6.8 工單號／測試備註（使用者 12/03）：有工單號＝正式報告；沒有＝測試報告（必打備註）。
#   檔名帶工單號或 _TEST；工單號不能事後改（填錯重跑）。-t 工單號、-m "備註" 可免互動。
TICKET=""; TEST_NOTE=""; FTAG=""
TICKET_RE='^[A-Za-z0-9][A-Za-z0-9._-]{0,39}$'
ticket_setup() {
    if [[ -z $TICKET && -z $TEST_NOTE ]] && { : </dev/tty; } 2>/dev/null; then
        while true; do
            read -r -p "工單號碼（正式報告必填；測試直接按 Enter）：" TICKET </dev/tty || TICKET=""
            TICKET=${TICKET//[[:space:]]/}
            [[ -z $TICKET || $TICKET =~ $TICKET_RE ]] && break
            echo "工單號只能用英數字與 . _ -（最多 40 字），請重打"
        done
        if [[ -z $TICKET ]]; then
            while [[ -z ${TEST_NOTE//[[:space:]]/} ]]; do
                read -r -p "這是測試報告，請打一句備註（例：095T 試跑新版）：" TEST_NOTE </dev/tty || break
            done
        fi
    fi
    if [[ -n $TICKET ]]; then
        [[ $TICKET =~ $TICKET_RE ]] || { echo "工單號只能用英數字與 . _ -，最多 40 字（收到：$TICKET）"; exit 1; }
        TEST_NOTE=""; FTAG="_$TICKET"
    else
        TEST_NOTE=$(printf '%s' "$TEST_NOTE" | tr -d '\000-\037\177')
        [[ -z ${TEST_NOTE//[[:space:]]/} ]] && TEST_NOTE="未填備註（非互動執行）"
        TEST_NOTE=${TEST_NOTE:0:100}; FTAG="_TEST"
    fi
}
ticket_text() { [[ -n $TICKET ]] && echo "工單號：$TICKET（正式報告）" || echo "★ 測試報告（非正式，不可當上線證明）｜備註：$TEST_NOTE"; }
# 雜湊值：存一份 SHA256SUMS，畫面印出要貼進工單的那行。雜湊值放在報告裡面證明不了沒被改，要存到工單才算數
write_sums() {   # $@ = 要算的檔案；第一個是「主要交付檔」（有 tar.gz 就是它）
    command -v sha256sum >/dev/null || { echo "沒有 sha256sum，略過雜湊值"; return; }
    local f names=(); for f in "$@"; do [[ -f $f ]] && names+=("$(basename "$f")"); done
    ((${#names[@]})) || return
    SUMS="$OUT_DIR/SHA256SUMS_${HOST}_${DATE}${FTAG}.txt"
    ( cd "$OUT_DIR" && sha256sum -- "${names[@]}" ) > "$SUMS"; chmod 600 "$SUMS"
    echo -e "${C_B}雜湊值（SHA-256）${C_0}全部檔案的雜湊值存在：${C_Y}$SUMS${C_0}"
    if [[ -n $TICKET ]]; then echo -e "${C_Y}★ 請把下面這行貼進工單 $TICKET（之後用 sha256sum 檔名 重算，跟工單上的比，一樣＝沒改過）：${C_0}"
    else echo "測試報告：雜湊值不用貼工單，需要的話記在備註"; fi
    if [[ $1 == *.tar.gz && -f $1 ]]; then grep -F -- "  $(basename "$1")" "$SUMS" | sed 's/^/  /'; else sed 's/^/  /' "$SUMS"; fi
}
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
    CHRONY_CONF="/etc/chrony/chrony.conf"; PKG_INSTALL="apt-get install -y"; PKG_RUN="timeout -k 10 $PKG_TIMEOUT apt-get install -y"
else
    BASHRC="/etc/bashrc"; PKGS="$PKGS_RHEL"; [[ $OS_VER == 8 || $OS_VER == 9 ]] && PKGS+=" dstat"; SNMP_SVC="snmpd"; CHRONY_SVC="chronyd"
    CHRONY_CONF="/etc/chrony.conf"; PKG_INSTALL="dnf install -y"; PKG_RUN="timeout -k 10 $PKG_TIMEOUT dnf install -y --setopt=timeout=20 --setopt=retries=1"
fi
SNMP_CONF="/etc/snmp/snmpd.conf"
SNMP_PUB_RE='^[[:space:]]*((ro|rw)community6?[[:space:]]+public([[:space:]]|$)|com2sec6?[[:space:]]+(-Cn[[:space:]]+[^[:space:]]+[[:space:]]+)?[^[:space:]]+[[:space:]]+[^[:space:]]+[[:space:]]+public([[:space:]]|$)|com2sec6?[[:space:]]+notConfigUser)'   # 3.4 檢查與自動設定共用（v1.6.18）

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
rpt_item()    { printf "\n##%s %s\n" "$1" "$2" >> "$RPT"; show_progress "$1" "$2"; [[ -n ${GL_LIVE:-} ]] && live_item "$1" "$2"; }
# v1.6.22（007T：第一次檢查畫面停在「逐項檢查中」好幾分鐘，像卡死）：輸出被收進檔案時，另外把「正在查哪一項」逐行印到終端機，
#   同一項超過 15 秒，每 15 秒再印一次「還在查」；GL_LIVE＝記目前項目的檔案（run_fix 設定）
live_tty() { { printf '%s\n' "$*" > /dev/tty; } 2>/dev/null || printf '%s\n' "$*" >&2; }
live_item() {
    local now; now=$(date +%s)
    printf '%s|%s %s\n' "$now" "$1" "$2" > "$GL_LIVE"
    live_tty "$(printf '      [%3d 秒] 檢查 %s %s' $(( now - GL_LIVE_T0 )) "$1" "$2")"
}
live_start() {   # $1 = 狀態檔；背景每 15 秒看一次，同一項跑超過 15 秒就印「還在查」
    GL_LIVE=$1; GL_LIVE_T0=$(date +%s); : > "$GL_LIVE"
    ( trap 'exit 0' TERM
      while sleep 15; do
          IFS='|' read -r t what < "$GL_LIVE" 2>/dev/null || continue
          [[ $t =~ ^[0-9]+$ ]] || continue
          (( $(date +%s) - t >= 15 )) && live_tty "               … 還在查 $what（這一項已 $(( $(date +%s) - t )) 秒）"
      done ) &
    GL_LIVE_PID=$!
}
live_stop() { [[ -n ${GL_LIVE_PID:-} ]] && { kill "$GL_LIVE_PID" 2>/dev/null; wait "$GL_LIVE_PID" 2>/dev/null; }; GL_LIVE=""; GL_LIVE_PID=""; }
rpt_cmd()     {   # 每個參數＝一個指令：先印指令一行、再印輸出；SNMP community 一律遮罩
    local c out show
    for c in "$@"; do
        out=$( ( eval "$c" ) 2>&1 )
        show=${c//conf_lines /"grep -hEv '^\s*(#|\$)' "}   # 報告上顯示真的指令，人可以直接複製去跑
        local _s; for _s in "${ROOT_PW_PROD:-}" "${ROOT_PW_UAT:-}" "${TEMP_ACCT_DEFAULT_PASS:-}"; do   # v1.6.19：conf 裡的密碼萬一出現在輸出也遮掉
            [[ ${#_s} -ge 4 && $_s != *"<填入>"* ]] && { out=${out//"$_s"/****}; show=${show//"$_s"/****}; }; done
        { echo "${show//"$SNMP_COMMUNITY"/$SNMP_MASK}"; [[ -n $out ]] && echo "${out//"$SNMP_COMMUNITY"/$SNMP_MASK}"; } >> "$RPT"
    done
}
done_item()   { add_result "$@"; show_done "$1" "$2" "$3" "$4"; }
svc_active()  { systemctl is-active --quiet "$1" 2>/dev/null; }
svc_enabled() { systemctl is-enabled --quiet "$1" 2>/dev/null; }
pkg_ok() {
    if [[ $OS_FAMILY == deb ]]; then dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep -q 'install ok installed'
    else rpm -q "$1" >/dev/null 2>&1 || rpm -q --whatprovides "$1" >/dev/null 2>&1; fi   # v1.6.24：dstat 在 RHEL 8/9 由 pcp-system-tools 提供
}
SSH_WEAK_RE='3des|arcfour|rc4|blowfish|cast128|-cbc|hmac-md5|diffie-hellman-group1-|group-exchange-sha1'   # 3.1 檢查與自動設定共用
ssh_weak_of() { grep -E '^(ciphers|macs|kexalgorithms) ' <<<"$1" | cut -d' ' -f2 | tr ',' '\n' | grep -Ei "$SSH_WEAK_RE" | sort -u | xargs; }
ssh_policy_args() {   # RHEL 8：sshd.service 的 ExecStart 帶 $CRYPTO_POLICY → 印出那串 -o 參數（/etc/sysconfig/sshd 設了 CRYPTO_POLICY= 就是空）；RHEL 9+／Debian 印空
    systemctl cat sshd 2>/dev/null | grep -q '^ExecStart=.*\$CRYPTO_POLICY' || return 0
    local v="" f l q="'" d='"'
    for f in /etc/crypto-policies/back-ends/opensshserver.config /etc/sysconfig/sshd; do   # 跟 systemd EnvironmentFile 同順序，後面的蓋前面
        [[ -f $f ]] || continue
        l=$(grep -E '^[[:space:]]*CRYPTO_POLICY=' "$f" | tail -n 1); [[ -n $l ]] || continue   # 沒有生效的那一行＝不蓋掉前面讀到的
        l=${l#*CRYPTO_POLICY=}; l=${l%"${l##*[![:space:]]}"}; l=${l#["$q$d"]}; l=${l%["$q$d"]}; v=$l
    done
    [[ $v =~ ^[-A-Za-z0-9@.,=_+\ ]*$ ]] || v=""   # 只收 -o 選項會用到的字元
    printf '%s' "$v"
}
snmp_has_comm() { conf_lines "$SNMP_CONF" | C="$SNMP_COMMUNITY" awk '$1=="rocommunity" && $2==ENVIRON["C"]{f=1} END{exit !f}'; }   # 值走環境變數，不出現在 ps
listening()   { ss -Htln 2>/dev/null | awk '{print $4}' | grep -Eq "[:.]$1\$"; }
conf_lines()  { grep -hEv '^\s*(#|$)' "$@" 2>/dev/null; }   # -h：多檔時不帶檔名前綴（否則 $1 會變成「檔名:pool」）
edr_site_code() {   # SITE_NAME → 安裝檔機房代碼（EDR_SITE_CODE；沒對應＝空，安裝檔會自己問）
    local e; [[ -n $SITE_NAME ]] || return 0
    for e in "${EDR_SITE_CODE[@]}"; do [[ ${e%%|*} == "$SITE_NAME" && ${e##*|} =~ ^(NH|DN|BQ)$ ]] && { echo "${e##*|}"; return; }; done
}
edr_installer_bad() {   # 安裝檔含金鑰、會以 root 執行 → 要 root 擁有、不是連結、群組／其他人沒有任何權限；印不合格原因（空＝合格）
    local f=$SCRIPT_DIR/$EDR_INSTALLER
    if [[ -L $f ]]; then echo "是連結"
    elif [[ $(stat -c %u "$f") != 0 ]]; then echo "不是 root 擁有（$(stat -c %U "$f")）"
    elif (( 0$(stat -c %a "$f") & 077 )); then echo "權限 $(stat -c %a "$f")（群組／其他人可讀或可寫）"; fi
}
edr_install_cmd() {   # 1.22 的 Fix：有合一支安裝檔（且權限安全）就給完整指令，否則是人工提示；$1＝附加參數（例 --force）
    local c f=$SCRIPT_DIR/$EDR_INSTALLER bad; c=$(edr_site_code)
    if [[ ! -e $f && ! -L $f ]]; then
        echo "# 人工：EDR 沒裝；把 $EDR_INSTALLER（edr_bundle_make.sh 產生，含金鑰）放到 $SCRIPT_DIR 後重跑本工具，或到共用資料夾 EDR\ 該機房取官方腳本"; return; fi
    bad=$(edr_installer_bad)
    if [[ -n $bad ]]; then echo "# 人工：安裝檔 $f $bad，為安全不執行；請 chown root:root 並 chmod 600 後重跑本工具"; return; fi
    printf 'bash %q%s%s%s\n' "$f" "${c:+ --site $c}" "${GOLIVE_ENV:+ --env $GOLIVE_ENV}" "${1:+ $1}"
}
edr_offer() {   # 檢查完發現 EDR 沒裝 → 有終端機、有安裝檔（權限安全）、是 root 才問要不要順便裝；$1＝裝好後要重跑的區（空＝不重跑）
    local i need=0 ans
    [[ -n ${EDR_OFFERED:-} || $EUID -ne 0 ]] && return 0
    for i in "${!R_ID[@]}"; do [[ ${R_ID[$i]} == 1.22 && ${R_ST[$i]} == FAIL && ${R_FIX[$i]} == bash\ * ]] && need=1; done
    (( need )) && { : </dev/tty; } 2>/dev/null || return 0
    [[ -z $(edr_installer_bad) ]] || return 0   # 檢查到現在之間被換掉／改權限就不執行
    EDR_OFFERED=1
    # 提問與安裝畫面一律直接走終端機：輸出被導到檔案（> out.txt 2>&1）時也看得到，不會看不到卻卡在等輸入（裁判 2026-12-03）
    printf '\nEDR（%s）沒裝。這跟上面的自動設定是兩回事：要現在用 %s 順便裝嗎？(y/N) ' "$EDR_PROC" "$EDR_INSTALLER" >/dev/tty
    read -r ans </dev/tty || ans=n
    [[ $ans == y || $ans == Y ]] || { echo "不裝（報告維持 1.22 不合格）。"; return 0; }
    local c; c=$(edr_site_code)
    bash "$SCRIPT_DIR/$EDR_INSTALLER" ${c:+--site "$c"} ${GOLIVE_ENV:+--env "$GOLIVE_ENV"} </dev/tty >/dev/tty 2>&1
    local rc=$?
    [[ -n ${FIXLOG:-} ]] && echo "[EDR 順便安裝] $EDR_INSTALLER ${c:+--site $c} ${GOLIVE_ENV:+--env $GOLIVE_ENV}：rc=$rc（0 成功／1 失敗／2 沒執行／3 取消／4 待確認；明細 /var/log/edr_install.log）" >> "$FIXLOG"
    case $rc in
        0) echo -e "${C_G}EDR 安裝完成${C_0}" ;;
        4) echo -e "${C_Y}EDR 在跑，但官方腳本回傳不是 0${C_0}，請看上面訊息確認；紀錄在 /var/log/edr_install.log" ;;
        3) echo "沒裝（在安裝檔那一步取消）。"; return 0 ;;
        2) echo "沒裝（安裝檔沒有執行，看上面訊息）。"; return 0 ;;
        *) echo -e "${C_R}EDR 安裝沒成功（rc=$rc）${C_0}，看上面訊息；紀錄在 /var/log/edr_install.log"; return 0 ;;
    esac
    [[ -n $1 ]] && { echo -e "\n重新檢查，讓報告反映安裝後的狀態…"; run_selected "$1"; }
}
edr_menu_install() {   # --install-edr（LINUX_init_menu 6) 用）：已裝在跑就不動；安裝檔要在同目錄且權限安全；依機房帶 --site、帶 --env
    local f=$SCRIPT_DIR/$EDR_INSTALLER bad c rc
    if [[ -n $EDR_BIN && -n $EDR_PROC && -x $EDR_BIN ]] && pgrep -x "$EDR_PROC" >/dev/null 2>&1; then
        echo "EDR 已安裝且在執行（$EDR_BIN、程序 $EDR_PROC），不用裝。"; return 0; fi
    if [[ ! -e $f && ! -L $f ]]; then
        echo "找不到 $f。"
        echo "產生方式：在放官方安裝腳本的電腦跑 bash edr_bundle_make.sh <官方腳本資料夾>，把產出的 $EDR_INSTALLER 傳到 $SCRIPT_DIR，"
        echo "          再 chown root:root $f; chmod 600 $f（檔案含金鑰，不可進 git）"; return 2; fi
    bad=$(edr_installer_bad)
    [[ -z $bad ]] || { echo "安裝檔 $f $bad，為安全不執行；請 chown root:root 並 chmod 600 後再做"; return 2; }
    c=$(edr_site_code)
    echo "機房：${SITE_NAME:-未知}${c:+（安裝檔代碼 $c）}；環境：$GOLIVE_ENV；${c:-機房代碼對不到，安裝檔會讓你選機房}"
    bash "$f" ${c:+--site "$c"} --env "$GOLIVE_ENV"; rc=$?
    case $rc in 0) echo "EDR 安裝完成";; 3) echo "沒裝（取消）";; 4) echo "EDR 在跑，但官方腳本回傳不是 0，請看上面訊息";; *) echo "EDR 沒裝成（rc=$rc），紀錄在 /var/log/edr_install.log";; esac
    return $rc
}
root_cron_has() { crontab -l -u root 2>/dev/null | grep -Ev '^\s*(#|$)' | grep -qF -- "$1"; }   # root 的 crontab -l 有沒有引用某路徑

# ============================================================
# v1.6.9 指令紀錄（cmdlog）：每個人的 history 帶時間、即時寫入、不互蓋；每個指令「執行前」連同本人／來源 IP／tty／session 送 syslog
#   檔案：/etc/profile.d/zz-cmdlog.sh、/etc/rsyslog.d/cmdlog.conf（local6 → /var/log/cmdlog，600）、/etc/logrotate.d/cmdlog
#   設定（golive_site.conf）：CMDLOG_KEEP_DAYS 本機保留天數（預設 180）、CMDLOG_FACILITY（預設 local6）
#   正式機另由 5.4 的 *.* 轉送 ArcSight（不加 stop，不會漏送）
#   安裝：bash golive_check_linux_v*.sh --install-cmdlog（先備份到 /root/golive_backup_cmdlog_<時間>；失敗全部還原）
# ============================================================
CMDLOG_MARK="golive cmdlog v3"   # v1.6.22 v2→v3：舊版裝的會被判「要更新」，-F 自動換新
CMDLOG_PROFILE=/etc/profile.d/zz-cmdlog.sh
CMDLOG_RSYS=/etc/rsyslog.d/cmdlog.conf
CMDLOG_ROT=/etc/logrotate.d/cmdlog
CMDLOG_FILE=/var/log/cmdlog
CMDLOG_KEEP_DAYS=${CMDLOG_KEEP_DAYS:-180}
CMDLOG_FACILITY=${CMDLOG_FACILITY:-local6}
SELF="$SCRIPT_DIR/$(basename "${BASH_SOURCE[0]}")"

cmdlog_profile_text() { sed "s/__FAC__/$CMDLOG_FACILITY/g" <<'__CMDLOG_PROFILE_EOF__'
# /etc/profile.d/zz-cmdlog.sh — golive cmdlog v3（由 golive_check 安裝，勿手改；改了下次 -F 會蓋回）
# 每個人的指令紀錄：history 帶時間、即時寫入、不互蓋；每個指令「執行前」另送 syslog（__FAC__ → /var/log/cmdlog）
# 注意：這是「方便查」的紀錄，不是防竄改的稽核。不會記到：bash --norc、非 bash shell、ssh host "指令"、排程與腳本內部、
#       set +o history 之後（只留一筆警告）。要完整且防竄改請用 auditd＋轉 ArcSight。
# 上鎖（readonly）分兩段：記錄用的掛勾（PROMPT_COMMAND、PS0、函式）這裡就鎖；HISTSIZE 這類 history 設定等「第一次出現提示字元」才鎖
#   ——後面還會讀 /etc/bashrc、~/.bashrc，裡面常有 HISTSIZE=…，太早鎖會每次登入跳「readonly variable」（v3，007T 實測）
# 指令列上的密碼：常見寫法（password=、--password 、sshpass -p、IDENTIFIED BY）送 syslog 前會遮成 ****；~/.bash_history 仍是原文
[ -n "${BASH_VERSION:-}" ] || return 0
case $- in *i*) ;; *) return 0 ;; esac
# 同一個 shell 只裝一次；比對 $$（被 export 到子 shell 的舊值擋不住子 shell 的紀錄）
[ "${__CMDLOG_ON:-}" = "$$" ] && return 0

__cmdlog_attr() {  # 印出變數屬性（r 唯讀、x export、n nameref…）；沒設＝空白
    local f; f=$(builtin declare -p "$1" 2>/dev/null) || return 0
    f=${f#declare -}; printf '%s' "${f%% *}"
}
__cmdlog_hset() {  # $1 名稱 $2 值 $3=lock 順便上鎖；已被別人鎖住：值一樣算成功，不一樣回 1（不硬改、不跳錯誤）
    local f; f=$(__cmdlog_attr "$1")
    case $f in *r*) [ "${!1}" = "$2" ]; return ;; esac
    case $f in *[naAiluc]*) builtin unset -n "$1" 2>/dev/null; builtin unset -v "$1" 2>/dev/null ;; esac
    if [ "${3:-}" = lock ]; then builtin declare -gr "$1=$2"; else builtin declare -g "$1=$2"; fi
    case $f in *x*) builtin export "$1" ;; esac
    return 0
}
# 一律寫到「目前帳號」自己的家目錄（su 不加 - 時 $HOME 還是原帳號，不能寫到別人的檔）
__CMDLOG_HF=$(getent passwd "$(id -u)" | cut -d: -f6)/.bash_history
[ "$__CMDLOG_HF" = /.bash_history ] && __CMDLOG_HF=$HOME/.bash_history
__CMDLOG_BAD=   # 開機檔先鎖住、我們改不了的設定（第一次提示字元時寫一筆警告）
__cmdlog_hset HISTTIMEFORMAT '%F %T ' || __CMDLOG_BAD="$__CMDLOG_BAD HISTTIMEFORMAT"
__cmdlog_hset HISTSIZE 10000 || __CMDLOG_BAD="$__CMDLOG_BAD HISTSIZE"
__cmdlog_hset HISTFILESIZE 10000 || __CMDLOG_BAD="$__CMDLOG_BAD HISTFILESIZE"
__cmdlog_hset HISTCONTROL '' || __CMDLOG_BAD="$__CMDLOG_BAD HISTCONTROL"
__cmdlog_hset HISTIGNORE '' || __CMDLOG_BAD="$__CMDLOG_BAD HISTIGNORE"
__cmdlog_hset HISTFILE "$__CMDLOG_HF" || __CMDLOG_BAD="$__CMDLOG_BAD HISTFILE"
builtin shopt -s histappend promptvars
# bash 4.4 以前沒有 PS0：改成回到提示字元時才送（指令跑完才記，斷線／卡住的指令會漏）
__CMDLOG_NOPS0=
[ "${BASH_VERSINFO[0]}" -lt 4 ] || { [ "${BASH_VERSINFO[0]}" -eq 4 ] && [ "${BASH_VERSINFO[1]}" -lt 4 ]; } && __CMDLOG_NOPS0=1
# 不要在這裡 set -o history：開機檔讀到一半打開，會把這個檔本身每一行都寫進 history

__cmdlog_who() {   # 本人：登入時核發的 loginuid（sudo／su 之後不變）→ SUDO_USER → logname
    local u="" id=""
    [ -r /proc/self/loginuid ] && read -r id < /proc/self/loginuid
    [ -n "$id" ] && [ "$id" != 4294967295 ] && u=$(id -nu "$id" 2>/dev/null)
    [ -z "$u" ] && u=${SUDO_USER:-}
    [ -z "$u" ] && u=$(logname 2>/dev/null)
    printf '%s' "${u:-$(id -nu)}"
}
__cmdlog_ip() {    # 來源：logind 的 RemoteHost → utmp（who -m）→ SSH_CLIENT → 父行程的 SSH_CLIENT → local
    local ip="" p e
    command -v loginctl >/dev/null 2>&1 && ip=$(loginctl show-session self -p RemoteHost --value 2>/dev/null)
    [ -z "$ip" ] && ip=$(who -m 2>/dev/null | sed -n 's/.*(\([^()]*\))[[:space:]]*$/\1/p')
    case $ip in *:S.*|*tmux*|*screen*) ip= ;; esac
    [ -z "$ip" ] && { ip=${SSH_CLIENT:-}; ip=${ip%% *}; }
    if [ -z "$ip" ]; then
        p=$PPID
        while [ -n "$p" ] && [ "$p" -gt 1 ] 2>/dev/null; do
            e=$(tr '\0' '\n' 2>/dev/null < "/proc/$p/environ" | sed -n 's/^SSH_CLIENT=\([^ ]*\).*/\1/p')
            [ -n "$e" ] && { ip=$e; break; }
            p=$(awk '/^PPid:/{print $2}' "/proc/$p/status" 2>/dev/null)
        done
    fi
    ip=${ip//[^0-9A-Za-z.:_-]/_}
    printf '%s' "${ip:-local}"
}
__CMDLOG_ON=$$
__CMDLOG_LOGIN=$(__cmdlog_who)
__CMDLOG_IP=$(__cmdlog_ip)
__CMDLOG_TTY=$(tty -s 2>/dev/null && tty); __CMDLOG_TTY=${__CMDLOG_TTY#/dev/}
__CMDLOG_SES=$(cat /proc/self/sessionid 2>/dev/null)
__CMDLOG_HEAD="login=$__CMDLOG_LOGIN user=$(id -nu) ip=$__CMDLOG_IP tty=${__CMDLOG_TTY:-none} ses=${__CMDLOG_SES:-none} pid=$$"
__CMDLOG_LAST=
__CMDLOG_FIRST=1
__CMDLOG_LK=
__CMDLOG_HOFF=

__cmdlog_send() {  # $1 = 指令文字；遮密碼、去控制字元，太長切段（UDP 轉 ArcSight 不超過一個封包）
    local cmd=$1 d n i=0 part
    cmd=${cmd//$'\n'/ \\n }
    cmd=$(printf '%s' "$cmd" | tr -d '\000-\010\013-\037' | sed -E \
        -e 's/((pass(word|wd)?|pwd|token|secret|api_?key)[A-Za-z_]*[=:])("[^"]*"|'"'"'[^'"'"']*'"'"'|[^[:space:]]+)/\1****/Ig' \
        -e 's/(--(pass(word|wd)?|token|secret)[[:space:]]+)("[^"]*"|'"'"'[^'"'"']*'"'"'|[^[:space:]]+)/\1****/Ig' \
        -e 's/(sshpass[[:space:]]+-p[[:space:]]*)[^[:space:]]+/\1****/g' \
        -e 's/(identified[[:space:]]+by[[:space:]]+)("[^"]*"|'"'"'[^'"'"']*'"'"'|[^[:space:]]+)/\1****/Ig')
    d=${PWD//[^[:print:]]/?}
    n=$(( (${#cmd} + 399) / 400 )); [ "$n" -lt 1 ] && n=1
    while [ $i -lt $n ]; do
        part=${cmd:$((i*400)):400}
        logger -p __FAC__.info -t cmdlog -- "$__CMDLOG_HEAD$([ "$n" -gt 1 ] && echo " part=$((i+1))/$n") pwd=$d cmd=$part" 2>/dev/null
        i=$((i+1))
    done
}
__cmdlog_pre() {   # PS0：讀到指令、執行之前（斷線、reboot、卡住的指令也記得到）；跑在子 shell，只能讀不能改狀態
    local line
    shopt -qo history || return 0
    line=$(builtin history 1)
    [ -n "$__CMDLOG_FIRST" ] && return 0
    [ -n "$line" ] && [ "$line" != "$__CMDLOG_LAST" ] || return 0
    [[ $line =~ ^\ *[0-9]+\*?\ +[0-9]{4}-[0-9]{2}-[0-9]{2}\ [0-9:]{8}\ (.*)$ ]] && line=${BASH_REMATCH[1]}
    __cmdlog_send "$line"
}
__cmdlog_lock() {    # 第一次出現提示字元（開機檔都讀完了）：history 設定蓋回我們的值再鎖（declare -g：一定鎖到全域）；
                     # 已被別人鎖住的不硬改（不跳錯誤），留一筆警告
    local bad=$__CMDLOG_BAD before
    [ -n "$__CMDLOG_LK" ] && return 0
    __CMDLOG_LK=1
    before="$HISTFILE|$HISTSIZE|$HISTTIMEFORMAT"
    __cmdlog_hset HISTTIMEFORMAT '%F %T ' lock || bad="$bad HISTTIMEFORMAT"
    __cmdlog_hset HISTSIZE 10000 lock || bad="$bad HISTSIZE"
    __cmdlog_hset HISTFILESIZE 10000 lock || bad="$bad HISTFILESIZE"
    __cmdlog_hset HISTCONTROL '' lock || bad="$bad HISTCONTROL"
    __cmdlog_hset HISTIGNORE '' lock || bad="$bad HISTIGNORE"
    __cmdlog_hset HISTFILE "$__CMDLOG_HF" lock || bad="$bad HISTFILE"
    builtin shopt -s histappend
    # 開機檔改過 HISTFILE／HISTSIZE／HISTTIMEFORMAT：bash 啟動時是照它們的值載入舊紀錄的 → 照我們的值重新載入一次
    #   （history -c 會把「本 session 新增筆數」歸零、-r 不算新增，之後 history -a 不會重複寫；裁判 12-04 判定＋test_cmdlog_ro 實測）
    if [ "$before" != "$HISTFILE|$HISTSIZE|$HISTTIMEFORMAT" ] && [ -r "$HISTFILE" ]; then
        builtin history -c; builtin history -r
    fi
    bad=$(printf '%s\n' $bad | sort -u | tr '\n' ' ')
    [ -n "${bad// /}" ] && logger -p __FAC__.warning -t cmdlog -- "$__CMDLOG_HEAD pwd=${PWD//[^[:print:]]/?} cmd=[cmdlog] 警告：開機檔先把 ${bad}設成唯讀，沒辦法套用指令紀錄的設定" 2>/dev/null
    return 0
}
__cmdlog_prompt() {  # 每次回到提示字元：把這次的指令寫進 ~/.bash_history，記下目前最後一筆
    local rc=$? line
    __cmdlog_lock
    builtin shopt -q promptvars || builtin shopt -s promptvars   # PS0 要靠它展開；被關掉就開回來
    # 有人 set +o history：從這裡沒辦法幫他打開（bash 跑完 PROMPT_COMMAND 會還原），只能留一筆警告
    if ! shopt -qo history; then
        [ -z "$__CMDLOG_HOFF" ] && logger -p __FAC__.warning -t cmdlog -- "$__CMDLOG_HEAD pwd=${PWD//[^[:print:]]/?} cmd=[cmdlog] 警告：history 被關閉（set +o history），之後的指令不會記錄，直到 set -o history 或重新登入" 2>/dev/null
        __CMDLOG_HOFF=1; return $rc
    fi
    __CMDLOG_HOFF=
    line=$(builtin history 1)
    if [ "$line" != "$__CMDLOG_LAST" ]; then
        if [ -z "$__CMDLOG_FIRST" ]; then
            builtin history -a
            if [ -n "$__CMDLOG_NOPS0" ]; then   # bash 4.4 以前沒有 PS0：跑完才補送
                if [[ $line =~ ^\ *[0-9]+\*?\ +[0-9]{4}-[0-9]{2}-[0-9]{2}\ [0-9:]{8}\ (.*)$ ]]; then __cmdlog_send "${BASH_REMATCH[1]}"; else __cmdlog_send "$line"; fi
            fi
        fi
        __CMDLOG_LAST=$line
    fi
    __CMDLOG_FIRST=
    return $rc
}

logger -p __FAC__.info -t cmdlog -- "$__CMDLOG_HEAD pwd=${PWD//[^[:print:]]/?} cmd=[cmdlog] 開始 session" 2>/dev/null
# 掛勾一開始就鎖（晚鎖會被後面的開機檔蓋掉，連紀錄都沒了）；已被別人鎖住就不硬改，留警告
case $(__cmdlog_attr PROMPT_COMMAND) in
    *r*) logger -p __FAC__.warning -t cmdlog -- "$__CMDLOG_HEAD pwd=${PWD//[^[:print:]]/?} cmd=[cmdlog] 警告：PROMPT_COMMAND 已被設成唯讀，history 即時寫入與上鎖都掛不上" 2>/dev/null ;;
    *) builtin declare -gr PROMPT_COMMAND="__cmdlog_prompt${PROMPT_COMMAND:+; $PROMPT_COMMAND}" ;;
esac
if [ -z "$__CMDLOG_NOPS0" ]; then
    case $(__cmdlog_attr PS0) in
        *r*) logger -p __FAC__.warning -t cmdlog -- "$__CMDLOG_HEAD pwd=${PWD//[^[:print:]]/?} cmd=[cmdlog] 警告：PS0 已被設成唯讀，指令執行前送 syslog 掛不上" 2>/dev/null ;;
        *) builtin declare -gr PS0='$(__cmdlog_pre)'"${PS0:-}" ;;
    esac
fi
builtin readonly __CMDLOG_ON __CMDLOG_LOGIN __CMDLOG_IP __CMDLOG_TTY __CMDLOG_SES __CMDLOG_HEAD __CMDLOG_HF __CMDLOG_NOPS0
builtin readonly -f __cmdlog_prompt __cmdlog_pre __cmdlog_send __cmdlog_who __cmdlog_ip __cmdlog_lock __cmdlog_hset __cmdlog_attr
__CMDLOG_PROFILE_EOF__
}

cmdlog_rsys_text() { cat <<EOF
# $CMDLOG_MARK（由 golive_check 安裝）：每個人的指令紀錄（$CMDLOG_FACILITY）另寫 $CMDLOG_FILE
# 不加 stop：照常進 messages／syslog，也照常被 *.* 轉送 ArcSight（不漏送）
$CMDLOG_FACILITY.*    action(type="omfile" file="$CMDLOG_FILE" fileCreateMode="0600")
EOF
}

cmdlog_rot_text() {   # $1 擁有者 $2 群組；/var/log 若群組可寫（Debian/Ubuntu），logrotate 要 su
local su=""; (( 0$(stat -c %a /var/log) & 022 )) && su="    su root $(stat -c %G /var/log)"
cat <<EOF
# $CMDLOG_MARK（由 golive_check 安裝）：每天切一份（超過 100M 也切），保留 $CMDLOG_KEEP_DAYS 天（golive_site.conf 的 CMDLOG_KEEP_DAYS）
$CMDLOG_FILE {
    daily
    maxsize 100M
    rotate $CMDLOG_KEEP_DAYS
    maxage $CMDLOG_KEEP_DAYS
    dateext
    dateformat -%Y%m%d-%s
    compress
    delaycompress
    missingok
    notifempty
    create 0600 $1 $2
${su:+$su
}    sharedscripts
    postrotate
        /usr/bin/systemctl kill -s HUP rsyslog.service >/dev/null 2>&1 || true
    endscript
}
EOF
}

cmdlog_owner() {   # rsyslog 若降權執行（Debian/Ubuntu 的 $PrivDropToUser），檔案要給那個帳號
    local u g
    u=$(conf_lines /etc/rsyslog.conf /etc/rsyslog.d/*.conf | awk '$1=="$PrivDropToUser"{print $2}' | tail -1)
    g=$(conf_lines /etc/rsyslog.conf /etc/rsyslog.d/*.conf | awk '$1=="$PrivDropToGroup"{print $2}' | tail -1)
    echo "${u:-root} ${g:-${u:-root}}"
}

cmdlog_selftest() {   # 送一行測試訊息（標明是自我測試），5 秒內出現在檔尾＝0
    local tok="golive_selftest_$$_${RANDOM}${RANDOM}" i
    logger -p "$CMDLOG_FACILITY.info" -t cmdlog -- "[golive 自我測試，非使用者指令] $tok" 2>/dev/null || return 1
    for i in 1 2 3 4 5 6 7 8 9 10; do tail -n 300 "$CMDLOG_FILE" 2>/dev/null | grep -qF -- "$tok" && return 0; sleep 0.5; done
    return 1
}

cmdlog_other_users() {   # 別的規則有沒有在用同一個 facility（local6.none 這種排除不算）
    grep -HnE "(^|[;[:space:]])$CMDLOG_FACILITY\.|syslogfacility-text.*$CMDLOG_FACILITY" /etc/rsyslog.conf /etc/rsyslog.d/*.conf 2>/dev/null \
        | grep -v "^$CMDLOG_RSYS:" | grep -Ev "^[^:]+:[0-9]+:\s*#" | grep -Ev "$CMDLOG_FACILITY\.none" | cut -d: -f1,2
}

cmdlog_status() {   # 印出缺什麼（空白＝全部都在、而且有在寫）
    local m=""
    grep -qF "$CMDLOG_MARK" "$CMDLOG_PROFILE" 2>/dev/null && grep -qF -- "-p $CMDLOG_FACILITY." "$CMDLOG_PROFILE" || m+="profile.d 設定檔（$CMDLOG_MARK）；"
    conf_lines /etc/rsyslog.conf /etc/rsyslog.d/*.conf | grep -Eq "^\s*$CMDLOG_FACILITY\.[^[:space:]]*\s.*$CMDLOG_FILE" || m+="rsyslog $CMDLOG_FACILITY→$CMDLOG_FILE 規則；"
    grep -qF "$CMDLOG_FILE" "$CMDLOG_ROT" 2>/dev/null || m+="logrotate 設定；"
    svc_active rsyslog || m+="rsyslog 沒在執行；"
    if [[ -f $CMDLOG_FILE ]]; then
        [[ $(stat -c %a "$CMDLOG_FILE") == 600 ]] || m+="$CMDLOG_FILE 權限不是 600；"
        cmdlog_selftest || m+="測試訊息 5 秒內沒寫進 $CMDLOG_FILE；"
    else m+="$CMDLOG_FILE 不存在；"; fi
    echo "${m%；}"
}

cmdlog_install() {
    [[ $EUID -eq 0 ]] || { echo "要 root"; return 1; }
    [[ $CMDLOG_KEEP_DAYS =~ ^[0-9]+$ ]] && (( CMDLOG_KEEP_DAYS >= 1 && CMDLOG_KEEP_DAYS <= 3650 )) \
        || { echo "CMDLOG_KEEP_DAYS 要是 1～3650 的整數（現在：$CMDLOG_KEEP_DAYS）"; return 1; }
    [[ $CMDLOG_FACILITY =~ ^local[0-7]$ ]] || { echo "CMDLOG_FACILITY 只能 local0～local7（現在：$CMDLOG_FACILITY）"; return 1; }
    command -v rsyslogd >/dev/null && command -v logger >/dev/null || { echo "沒有 rsyslog 或 logger，請先安裝 rsyslog（RHEL 官方套件）"; return 1; }
    local other; other=$(cmdlog_other_users)
    [[ -n $other ]] && { echo "$CMDLOG_FACILITY 已被其他規則使用（$other），為避免混在一起先不裝；可在 golive_site.conf 設 CMDLOG_FACILITY 換一個 local0～7"; return 1; }
    local BK f; BK="/root/golive_backup_cmdlog_$(date +%Y%m%d_%H%M%S)"
    mkdir -p "$BK" && chmod 700 "$BK" || { echo "建不了備份資料夾 $BK，中止，什麼都沒改"; return 1; }
    for f in "$CMDLOG_PROFILE" "$CMDLOG_RSYS" "$CMDLOG_ROT"; do
        [[ -e $f ]] && { cp -a --parents "$f" "$BK/" || { echo "備份 $f 失敗，中止，什麼都沒改"; return 1; }; }
    done
    echo "備份：$BK"
    cmdlog_rollback() {   # 三個檔還原成安裝前（原本沒有的就刪掉）
        local g; for g in "$CMDLOG_PROFILE" "$CMDLOG_RSYS" "$CMDLOG_ROT"; do
            if [[ -e $BK$g ]]; then cp -a "$BK$g" "$g"; else rm -f "$g"; fi; done
        rm -f "$CMDLOG_PROFILE.tmp"
        echo "已還原成安裝前（備份在 $BK）"
    }
    local own grp old_rsys; read -r own grp <<<"$(cmdlog_owner)"
    old_rsys=$(cat "$CMDLOG_RSYS" 2>/dev/null)
    cmdlog_profile_text > "$CMDLOG_PROFILE.tmp" && chmod 644 "$CMDLOG_PROFILE.tmp" && bash -n "$CMDLOG_PROFILE.tmp" \
        || { echo "設定檔產生或語法檢查失敗（不該發生）"; cmdlog_rollback; return 1; }
    mv -f "$CMDLOG_PROFILE.tmp" "$CMDLOG_PROFILE"
    cmdlog_rsys_text > "$CMDLOG_RSYS" && chmod 644 "$CMDLOG_RSYS"
    cmdlog_rot_text "$own" "$grp" > "$CMDLOG_ROT" && chmod 644 "$CMDLOG_ROT"
    [[ -e $CMDLOG_FILE ]] || : > "$CMDLOG_FILE"
    chown "$own:$grp" "$CMDLOG_FILE" && chmod 600 "$CMDLOG_FILE"
    command -v restorecon >/dev/null && restorecon -F "$CMDLOG_PROFILE" "$CMDLOG_RSYS" "$CMDLOG_ROT" "$CMDLOG_FILE" 2>/dev/null
    if ! rsyslogd -N1 >"$BK/rsyslog_check.txt" 2>&1; then
        echo "rsyslog 設定檢查失敗（見 $BK/rsyslog_check.txt），rsyslog 不重啟"; cmdlog_rollback; return 1
    fi
    if [[ $(cat "$CMDLOG_RSYS") != "$old_rsys" ]] || ! svc_active rsyslog; then
        systemctl restart rsyslog || { echo "rsyslog 重啟失敗：journalctl -u rsyslog -n 30"; cmdlog_rollback; systemctl restart rsyslog; return 1; }
        sleep 1
    else echo "rsyslog 規則沒變，不重啟 rsyslog"; fi
    local miss; miss=$(cmdlog_status)
    if [[ -z $miss ]]; then
        echo "指令紀錄已啟用：$CMDLOG_FILE（$CMDLOG_FACILITY，保留 $CMDLOG_KEEP_DAYS 天）。已經登入的連線要重新登入才會開始記。"
        echo "查某個 IP：grep 'ip=10.1.2.3 ' $CMDLOG_FILE   查某人：grep 'login=alice ' $CMDLOG_FILE"
        return 0
    fi
    echo "裝好了但檢查沒過：$miss（設定保留，備份在 $BK）"; return 1
}

# ============================================================
# v1.6.11 syslog 轉送 ArcSight（5.4）：本機 IP → SITE_MAP → 機房 → SITE_DNS_SETS 第 4 欄
#   公司範本 /etc/rsyslog.conf 已有各機房的註解行「#*.* @<ArcSight>:<埠>」→ 只去掉「本機房」那一行的 #（其他機房維持註解）；
#   沒有那行才在檔尾加「*.* @<IP>:<埠>」。埠預設 15000（golive_site.conf ARCSIGHT_PORT）。
#   先備份 → 改 → rsyslogd -N1 驗過才 systemctl restart rsyslog；驗不過或重啟失敗 → 還原備份並重啟。機房未知＝不改。
#   用法：bash golive_check_linux_v*.sh --install-arcsight [-n]（-n＝只列會改什麼，不改；-F 與 LINUX_init_menu 6) 都呼叫這裡）
#   回傳：0 完成／不用改（-n：有要改的）  1 失敗（已還原）  2 不改（機房未知、環境不符）  3（-n）不用改
# ============================================================
ARC_RSYS=/etc/rsyslog.conf
arc_active() {   # 生效中（沒註解）的轉送目標，一行一筆「IP 埠」；舊語法 @/@@ 與 omfwd target= 都認（omfwd 沒寫 port 印 ?）
    conf_lines "$ARC_RSYS" /etc/rsyslog.d/*.conf | awk '
      { l=$0
        if ($1 !~ /^\*\.\*/) l=""   # 舊語法只認 *.*（local6.* 這種只轉一部分，不算）
        while (match(l, /@@?(\([^)]*\))?[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+(:[0-9]+)?/)) {
            s=substr(l, RSTART, RLENGTH); l=substr(l, RSTART+RLENGTH)
            sub(/^@@?(\([^)]*\))?/, "", s); n=split(s, a, ":"); print a[1], (n > 1 ? a[2] : 514) }
        if (match($0, /target="[0-9.]+"/)) { t=substr($0, RSTART+8, RLENGTH-9); p="?"
            if (match($0, /port="[0-9]+"/)) p=substr($0, RSTART+6, RLENGTH-7)
            print t, p } }' | sort -u
}
arc_put() {   # $1＝新內容：先寫到同目錄暫存檔（沿用原檔權限／擁有者），寫完整才 mv 換上去（磁碟滿不會留半個檔），再 restorecon
    local n; n=$(mktemp "$ARC_RSYS.golive.XXXX") || return 1
    cat "$1" > "$n" && chown --reference="$ARC_RSYS" "$n" && chmod --reference="$ARC_RSYS" "$n" && mv -f "$n" "$ARC_RSYS" || { rm -f "$n"; return 1; }
    command -v restorecon >/dev/null && restorecon "$ARC_RSYS" 2>/dev/null; return 0
}
arc_restore() {   # $1＝備份資料夾：寫回原檔再重啟
    arc_put "$1/rsyslog.conf" && echo "已還原 $ARC_RSYS（備份在 $1）" || echo "★ 還原失敗，請手動：cp $1/rsyslog.conf $ARC_RSYS"
    systemctl reset-failed rsyslog >/dev/null 2>&1   # 剛失敗過一次，避免撞到 systemd 的啟動次數限制
    systemctl restart rsyslog || echo "★ rsyslog 重啟失敗，請看 journalctl -u rsyslog -n 30"
}
arc_install() {   # $1＝-n 只列不改
    local dry=0; [[ $1 == -n ]] && dry=1
    local port=$ARC_PORT ipre n="" live others="" a
    resolve_site
    if [[ -z $SITE_ARC ]]; then
        echo "機房未知（本機 IP 對不到 golive_site.conf 的 SITE_MAP，或該機房沒填 ArcSight）：不改。"
        echo "請人工確認要送哪一台 ArcSight，補好 SITE_MAP 後再做。"; return 2
    fi
    [[ $SITE_ARC =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || { echo "ArcSight IP 格式不對：$SITE_ARC，不改"; return 2; }
    command -v rsyslogd >/dev/null || { echo "沒有 rsyslog（RHEL 官方套件 rsyslog），請先安裝"; return 2; }
    [[ -f $ARC_RSYS && ! -L $ARC_RSYS ]] || { echo "$ARC_RSYS 不存在或是連結，不處理"; return 2; }
    live=$(arc_active)
    for a in $(for e in "${SITE_DNS_SETS[@]}"; do cut -d'|' -f4 <<<"$e"; done | sort -u); do
        [[ $a != "$SITE_ARC" ]] && awk -v ip="$a" '$1==ip{f=1} END{exit !f}' <<<"$live" && others+="$a "
    done
    echo "機房：$SITE_NAME（本機 $SITE_IP）→ ArcSight $SITE_ARC，埠 $port"
    [[ -n $others ]] && echo "★ 另外還有別的機房 ArcSight 生效中：${others% }（本功能不動它，請人工確認後在那行前面加 #）"
    if awk -v ip="$SITE_ARC" '$1==ip{f=1} END{exit !f}' <<<"$live" && ! awk -v ip="$SITE_ARC" -v p="$port" '$1==ip && ($2==p || $2=="?"){f=1} END{exit !f}' <<<"$live"; then
        echo "轉送到 $SITE_ARC 的行已生效，但埠是 $(awk -v ip="$SITE_ARC" '$1==ip{print $2}' <<<"$live" | xargs)，不是 $port：不自動改，請確認 ArcSight 收的埠後人工修正"; return 2
    fi
    if awk -v ip="$SITE_ARC" '$1==ip{f=1} END{exit !f}' <<<"$live"; then
        if svc_active rsyslog; then echo "已設定：轉送到 $SITE_ARC 的那行已生效、rsyslog 執行中，不用改。"; (( dry )) && return 3; return 0; fi
        echo "轉送設定已生效，但 rsyslog 沒在執行 → 會執行：systemctl enable --now rsyslog"
        (( dry )) && return 0
        systemctl enable --now rsyslog && svc_active rsyslog && { echo "rsyslog 已啟動"; return 0; }
        echo "rsyslog 啟動失敗：journalctl -u rsyslog -n 30"; return 1
    fi
    ipre=${SITE_ARC//./\.}
    n=$(grep -nE "^[[:space:]]*#[[:space:]]*\*\.\*[[:space:]]+@@?$ipre:$port[[:space:]]*$" "$ARC_RSYS" | head -1 | cut -d: -f1)
    if [[ -n $n ]]; then echo "會把 $ARC_RSYS 第 $n 行「$(sed -n "${n}p" "$ARC_RSYS")」前面的 # 去掉（其他機房的行維持註解）"
    else echo "$ARC_RSYS 沒有「#*.* @$SITE_ARC:$port」這行 → 會在檔尾加：*.* @$SITE_ARC:$port"; fi
    echo "然後：rsyslogd -N1 驗證設定 → systemctl restart rsyslog（驗不過或重啟失敗就還原備份並重啟）"
    (( dry )) && return 0
    rsyslogd -N1 >/dev/null 2>&1 || { echo "改之前 rsyslog 設定就驗不過（rsyslogd -N1），先不改；請先修好原本的設定"; return 1; }
    local BK; BK=$(mktemp -d "/root/golive_backup_arcsight_$(date +%Y%m%d_%H%M%S)_XXXX") || { echo "建不了備份資料夾，什麼都沒改"; return 1; }
    chmod 700 "$BK"; cp -a "$ARC_RSYS" "$BK/rsyslog.conf" || { echo "備份失敗（$BK），什麼都沒改"; return 1; }
    local tmp; tmp=$(mktemp "$BK/new.XXXX") || return 1
    if [[ -n $n ]]; then
        awk -v n="$n" 'NR==n{sub(/^[[:space:]]*#[[:space:]]*/, "")} {print}' "$BK/rsyslog.conf" > "$tmp"
    else
        { cat "$BK/rsyslog.conf"; [[ -s $BK/rsyslog.conf && $(tail -c1 "$BK/rsyslog.conf" | wc -l) -eq 0 ]] && echo
          echo "# golive_check v$GL_VER $(date +%F)：$SITE_NAME 機房 ArcSight"; echo "*.* @$SITE_ARC:$port"; } > "$tmp"
    fi
    arc_put "$tmp" || { echo "寫不進 $ARC_RSYS"; arc_restore "$BK"; return 1; }
    if ! rsyslogd -N1 > "$BK/rsyslog_check.txt" 2>&1; then
        echo "rsyslog 設定驗證失敗（見 $BK/rsyslog_check.txt），還原"; arc_restore "$BK"; return 1
    fi
    if ! systemctl restart rsyslog; then echo "rsyslog 重啟失敗，還原"; arc_restore "$BK"; return 1; fi
    systemctl enable rsyslog >/dev/null 2>&1 || echo "（systemctl enable rsyslog 失敗，重開機可能不會自己起來）"
    sleep 1
    if svc_active rsyslog && awk -v ip="$SITE_ARC" '$1==ip{f=1} END{exit !f}' <<<"$(arc_active)"; then
        echo "完成：$SITE_NAME → $SITE_ARC:$port 已生效、rsyslog 執行中（備份在 $BK）"
        command -v logger >/dev/null && logger -p user.info "golive_check: ArcSight 轉送測試 $(hostname -s) → $SITE_ARC:$port" && echo "已送一筆測試訊息，可請 ArcSight 管理者確認有收到"
        return 0
    fi
    echo "改完檢查沒過（rsyslog 沒在跑或設定沒生效），還原"; arc_restore "$BK"; return 1
}

# 依本機 IP 找地點（最長前綴相符）→ SITE_NAME / SITE_DNS / SITE_NTP
ip2int() { local a b c d; IFS=. read -r a b c d <<<"$1"; echo $(( (10#$a<<24)+(10#$b<<16)+(10#$c<<8)+10#$d )); }
edr_auto() {   # -F --auto（選單 A）：EDR 沒裝就不問直接裝；缺資料就跳過、原因記到 A_NOTES。回傳 0＝有裝（要重跑檢查）／1＝跳過／2＝裝失敗（算進失敗項數）
    local i need=0 f=$SCRIPT_DIR/$EDR_INSTALLER bad c n rc
    if [[ -z $EDR_PROC || -z $EDR_BIN ]]; then   # v1.6.23（007T）：公開版沒預設值，conf 沒填時 1.22 只給 WARN、A 不裝也沒講 → 列進報告最上面
        if [[ -n ${GL_A_NOEDR:-} ]]; then A_NOTES+=("EDR 沒裝：這次執行指定不裝（WEBITv3 表單「不裝 EDR」或 --no-edr）")
        else A_NOTES+=("EDR 沒判斷也沒裝：golive_site.conf 沒填 EDR_PROC／EDR_BIN（還有 EDR_SITE_CODE 機房代碼），填好後重按 A 或選單 6→7"); fi
        return 1; fi
    for i in "${!R_ID[@]}"; do [[ ${R_ID[$i]} == 1.22 && ${R_ST[$i]} == FAIL ]] && need=1; done
    (( need )) || return 1
    if [[ -n ${GL_A_NOEDR:-} ]]; then A_NOTES+=("EDR 沒裝：這次執行指定不裝（WEBITv3 表單「不裝 EDR」或 --no-edr）"); return 1; fi
    if [[ -n ${GL_A_NOENV:-} ]]; then A_NOTES+=("EDR 沒裝：正式／測試判斷不出來，不知道該註冊哪一組（golive_site.conf 補 SITE_MAP 第三欄或 GOLIVE_ENV 後重按 A，或選單 6→7）"); return 1; fi
    if [[ ! -e $f && ! -L $f ]]; then A_NOTES+=("EDR 沒裝：找不到安裝檔 $f（用 edr_bundle_make.sh 產生後放進來，root 600）"); return 1; fi
    bad=$(edr_installer_bad); [[ -z $bad ]] || { A_NOTES+=("EDR 沒裝：安裝檔 $f $bad（要 chown root:root、chmod 600）"); return 1; }
    c=$(edr_site_code)
    [[ -n $c ]] || { A_NOTES+=("EDR 沒裝：看不出機房代碼（機房 ${SITE_NAME:-未知}；golive_site.conf 的 EDR_SITE_CODE 補一行，例 \"${SITE_NAME:-NEIHU}|NH\"，或選單 6→7 手動選）"); return 1; }
    grep -qx '__MANIFEST_BEGIN__' "$f" && grep -qx '__MANIFEST_END__' "$f" || { A_NOTES+=("EDR 沒裝：安裝檔 $f 讀不到群組清單（不是 edr_bundle_make.sh 產的或檔案壞了，請重新產生）"); return 2; }
    n=$(sed -n '/^__MANIFEST_BEGIN__$/,/^__MANIFEST_END__$/p' "$f" | awk -F'|' -v s="$c" -v e="$GOLIVE_ENV" '$1==s && $2==e' | wc -l)   # 安裝檔內的群組清單：機房代碼|環境|群組|…
    if (( n != 1 )); then
        A_NOTES+=("EDR 沒裝：機房 $c $GOLIVE_ENV 在安裝檔裡有 $n 組，$( (( n == 0 )) && echo '沒有可裝的群組' || echo '要人工選哪一組（選單 6→7）')"); return 1; fi
    echo -e "  ${C_C}▶${C_0} 安裝 EDR（機房 $c $GOLIVE_ENV，唯一一組，不問直接裝）"
    timeout 1800 bash "$f" --site "$c" --env "$GOLIVE_ENV" -y </dev/null >"${EDR_AUTO_OUT:-/dev/null}" 2>&1; rc=$?
    [[ -n ${FIXLOG:-} ]] && { echo "[EDR 安裝] $EDR_INSTALLER --site $c --env $GOLIVE_ENV -y：rc=$rc（0 成功／1 失敗／2 沒執行／4 在跑但官方腳本 rc≠0；明細 /var/log/edr_install.log）"
        [[ -s ${EDR_AUTO_OUT:-} ]] && tail -n 15 "$EDR_AUTO_OUT" | sed 's/^/    /'; } >> "$FIXLOG"
    case $rc in
        0) echo -e "    ${C_G}完成${C_0}"; return 0 ;;
        4) echo -e "    ${C_Y}在跑，但官方腳本 rc≠0${C_0}"; A_NOTES+=("EDR 有在跑，但官方腳本回傳不是 0，請看 /var/log/edr_install.log 確認群組"); return 0 ;;
        124) echo -e "    ${C_R}逾時（30 分鐘）${C_0}"; A_NOTES+=("EDR 安裝超過 30 分鐘沒結束，已中止（可能連不到 EDR 管理主機），看 /var/log/edr_install.log"); return 2 ;;
        *) echo -e "    ${C_R}失敗 rc=$rc${C_0}"; A_NOTES+=("EDR 安裝失敗（rc=$rc），看本報告自動設定紀錄與 /var/log/edr_install.log"); return 2 ;;
    esac
}
a_notes_text() { local x; for x in "${A_NOTES[@]}"; do printf '  - %s\n' "$x"; done; }
site_field() {   # 機房 欄位(2=DNS 3=NTP 4=ArcSight)
    local ent; for ent in "${SITE_DNS_SETS[@]}"; do [[ ${ent%%|*} == "$1" ]] && cut -d'|' -f"$2" <<<"$ent"; done
}
resolve_site() {   # 本機 IP 對網段表（CIDR 最長相符）→ SITE_NAME/SITE_DNS/SITE_NTP/SITE_ARC
    # 多網卡：預設路由那張的 IP 排第一，第一個查得到網段的 IP 就定案（不跨網卡比最長）
    local ip ent cidr net bits mask ipi best=-1 defip z
    SITE_NAME=""; SITE_CIDR=""; SITE_ZONE=""; SITE_IP=""
    defip=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<NF;i++) if($i=="src"){print $(i+1);exit}}')
    for ip in $defip $(ip -4 -o addr 2>/dev/null | awk '$2!="lo"{split($4,a,"/");print a[1]}'); do
        [[ -n $SITE_NAME ]] && break
        ipi=$(ip2int "$ip")
        for ent in "${SITE_MAP[@]}"; do
            cidr=${ent%%|*}; net=${cidr%/*}; bits=${cidr#*/}
            mask=$(( bits == 0 ? 0 : (0xFFFFFFFF << (32 - bits)) & 0xFFFFFFFF ))
            if (( (ipi & mask) == ($(ip2int "$net") & mask) && bits > best )); then
                best=$bits; SITE_CIDR=$cidr; SITE_IP=$ip
                IFS='|' read -r _ SITE_NAME z <<<"$ent"
                case ${z^^} in 正式|PROD) SITE_ZONE=PROD;; 測試|UAT) SITE_ZONE=UAT;; *) SITE_ZONE="";; esac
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
# v1.6.8：期望主機名比對＋「網段區分」判主機名結尾（測試網段要以 T 結尾），取最差
local hn_st=INFO hn_exp="-" hn_fix="" hn_note="" hs zn
hs=$(hostname -s 2>/dev/null); hs=${hs:-$HN}
hn_worse() { (( $(st_rank "$1") > $(st_rank "$hn_st") )) && hn_st=$1; }
if [[ -n $EXPECT_HOSTNAME ]]; then
    hn_exp=$EXPECT_HOSTNAME
    if [[ ${HN,,} == "${EXPECT_HOSTNAME,,}" ]]; then hn_worse PASS
    else hn_worse FAIL; hn_fix="hostnamectl set-hostname $EXPECT_HOSTNAME --static"; fi
fi
zn=$( [[ $SITE_ZONE == UAT ]] && echo 測試 || echo 正式 )
if [[ -n $SITE_ZONE ]]; then
    echo "（網段區分：$SITE_IP 屬 $SITE_CIDR $SITE_NAME → ${zn}網段；短主機名 $hs）" >> "$RPT"
    [[ $hn_exp == "-" ]] && hn_exp=""
    if [[ $SITE_ZONE == UAT ]]; then
        hn_exp+="${hn_exp:+；}測試網段：主機名以 T 結尾"
        if [[ ${hs: -1} == [Tt] ]]; then hn_worse PASS
        else hn_worse FAIL; hn_note+="測試網段（$SITE_CIDR）主機名沒有以 T 結尾；"
             hn_fix+="${hn_fix:+ ; }# 人工：測試機主機名改成以 T 結尾（hostnamectl set-hostname <新名>T --static），並同步 /etc/hosts、DNS、CMDB"; fi
    else
        hn_exp+="${hn_exp:+；}正式網段：主機名不以 T 結尾"
        if [[ $hs =~ $PROD_T_WARN_REGEX ]]; then hn_worse WARN; hn_note+="正式網段（$SITE_CIDR）主機名卻像測試機（結尾 T），確認是不是放錯網段或命名錯；"
        else hn_worse PASS; fi
    fi
    if [[ -n $GOLIVE_ENV && $GOLIVE_ENV != "$SITE_ZONE" ]]; then
        hn_worse WARN; hn_note+="執行時選的是$( [[ $GOLIVE_ENV == UAT ]] && echo 測試機 || echo 正式機 )，但 IP 在${zn}網段；"
    fi
elif [[ -n $SITE_NAME ]]; then
    echo "（網段表沒填第三欄「正式／測試」，不判主機名結尾）" >> "$RPT"
fi
[[ -n $hn_note ]] && echo "（${hn_note%；}）" >> "$RPT"
done_item "1.2" "電腦名稱" "$hn_st" "$HN${hn_note:+（${hn_note%；}）}" "${hn_exp:--}" "$hn_fix"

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
    done_item "1.3" "DNS（${SITE_NAME:-指定}）" FAIL "${DNS_NOW:-無}（屬 ${DNS_AT:-無}）" "$WANT_DNS" "bash '$SELF' --fix-item dns"
elif [[ -n $DNS_AT ]]; then
    done_item "1.3" "DNS（地點未知）" WARN "屬 $DNS_AT：$DNS_NOW" "IP 網段不在對照表，請人工確認地點" ""
else
    done_item "1.3" "DNS（地點未知）" FAIL "${DNS_NOW:-無}" "$(for e in "${SITE_DNS_SETS[@]}"; do printf '%s/' "${e%%|*}"; done | sed 's#/$##')其中一組" "# 依所在地點設 DNS"
fi
SRCH=$(awk '/^(search|domain)/{$1="";print}' /etc/resolv.conf 2>/dev/null | xargs)
if [[ " $SRCH " == *" $DNS_SEARCH "* ]]; then done_item "1.3" "DNS search" PASS "$SRCH" "$DNS_SEARCH" ""
else done_item "1.3" "DNS search" FAIL "${SRCH:-未設}" "$DNS_SEARCH" "$( [[ -n $WANT_DNS ]] && echo "bash '$SELF' --fix-item dns" || echo "# resolv.conf 加 search $DNS_SEARCH（網段不在網段表，人工）" )"; fi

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
_TA1=${TEMP_ACCT_NAME:-appinstall}   # 臨時安裝帳號由 1.23 管（有 sudo 是設計），1.6 不算它
AP_ACCOUNTS=$(for u in $AP_ACCOUNTS; do [[ $u == "$_TA1" ]] || echo "$u"; done | xargs)
echo "（檢查的 AP 帳號：${AP_ACCOUNTS:-無}；不檢查：系統帳號 $SYS_ACCOUNT、自動化帳號 $AUTO_ACCOUNTS、臨時安裝帳號 $_TA1（見 1.23））" >> "$RPT"
PRIV=""
for u in $AP_ACCOUNTS; do
    id -nG "$u" 2>/dev/null | grep -Eqw 'sudo|wheel|admin|root' && PRIV+="$u(群組) "
    if command -v sudo >/dev/null; then   # 以 sudo 實際解析（含 %群組、別名），只認能變成 root/ALL 的
        sudo -n -l -U "$u" 2>/dev/null | grep -Eq '^\s+\((ALL|root)[^)]*\)' && PRIV+="$u(sudoers) "
    else
        conf_lines /etc/sudoers /etc/sudoers.d/* | grep -Eq "^\s*$u\s+\S+\s*=\s*\((ALL|root)" && PRIV+="$u(sudoers) "
    fi
done
# v1.6.19（使用者 12-04）：AP 帳號有 sudo 只有正式機不合格；測試機 INFO 並列出帳號；判斷不出正式／測試 WARN。非 root 的 UID 0 兩邊都 FAIL（只檢查，不自動拿掉）
if [[ -n $UID0 ]]; then done_item "1.6" "AP 帳號禁用 root 權限" FAIL "UID0: $UID0${PRIV:+；另有 sudo：$PRIV}" "只有 root 為 UID0" "# 人工處理 $UID0（UID 0 等於 root，正式／測試都不行）"
elif [[ -n $PRIV && $GOLIVE_ENV == UAT ]]; then done_item "1.6" "AP 帳號 sudo（測試機可以）" INFO "測試機 AP 帳號有 sudo：$PRIV" "測試機可有 sudo；正式機不行" ""
elif [[ -n $PRIV && -n ${GL_ENV_GUESSED:-} ]]; then done_item "1.6" "AP 帳號 sudo（正式／測試判斷不出來）" WARN "$PRIV" "正式機 AP 無 sudo；測試機可以" "# golive_site.conf 補 GOLIVE_ENV 或 SITE_MAP 第三欄後重跑；正式機要人工拿掉（gpasswd -d <帳號> wheel|sudo；檢查 sudoers.d）"
elif [[ -n $PRIV ]]; then done_item "1.6" "AP 帳號禁用 root 權限（正式機）" FAIL "$PRIV" "AP 無 sudo" "# 人工：gpasswd -d <帳號> wheel|sudo；檢查 sudoers.d（本工具不自動拿掉）"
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
        done_item "1.8" "關閉防火牆" FAIL "$FW" "停用" "bash '$SELF' --fix-item firewall"
    else done_item "1.8" "關閉防火牆" PASS "firewalld/nftables 停用" "停用" ""; fi
    rpt_cmd "getenforce" "grep ^SELINUX= /etc/selinux/config"
    SE_NOW=$(getenforce 2>/dev/null); SE_CFG=$(awk -F= '/^SELINUX=/{print $2}' /etc/selinux/config 2>/dev/null)
    if [[ $SE_CFG == disabled && $SE_NOW == Disabled ]]; then done_item "1.8" "SELinux 關閉" PASS "設定=$SE_CFG 目前=$SE_NOW" "disabled" ""
    elif [[ $SE_CFG == disabled ]]; then
        if [[ $SE_NOW == Enforcing ]]; then done_item "1.8" "SELinux 關閉" WARN "設定=disabled 但目前=Enforcing（還在擋，重開機後生效）" "目前=Disabled" "bash '$SELF' --fix-item selinux"
        else done_item "1.8" "SELinux 關閉" INFO "設定=disabled，目前=$SE_NOW（已不擋，重開機後完全關閉）" "目前=Disabled" "# 有空重開機一次"; fi
    else done_item "1.8" "SELinux 關閉" FAIL "設定=${SE_CFG:-無} 目前=$SE_NOW" "disabled" "bash '$SELF' --fix-item selinux"; fi
else
    rpt_cmd "ufw status" "systemctl is-active nftables" "nft list ruleset | head -20"
    FW=""
    command -v ufw >/dev/null && ufw status 2>/dev/null | grep -q 'Status: active' && FW+="ufw "
    svc_active nftables && FW+="nftables "
    nft list ruleset 2>/dev/null | grep -Eq '\b(drop|reject)\b' && FW+="nft有drop規則 "
    if [[ -z $FW ]]; then done_item "1.8" "關閉防火牆" PASS "未啟用" "停用" ""
    else done_item "1.8" "關閉防火牆" FAIL "$FW" "停用" "bash '$SELF' --fix-item firewall"; fi
    done_item "1.8" "SELinux 關閉" NA "Debian 系無 SELinux（AppArmor 不在 SOP 範圍）" "N/A" ""
fi

na_item "1.9" "加入網域" "Windows 項目"

# v1.6.19：報告裡 community 一律遮成前 2 碼（public 照列，3.4 要看得到）——不只遮 golive_site.conf 那個值，範本原有的其他 community 也遮
SNMP_SHOW_AWK='{ if (tolower($1) ~ /^(ro|rw)community6?$/ && tolower($2)!="public") $2=substr($2,1,2)"****"; else if (tolower($1) ~ /^com2sec6?$/ && tolower($NF)!="public") $NF=substr($NF,1,2)"****"; print }'
rpt_item "1.10" "SNMP（新增 community）"; rpt_cmd "systemctl is-active $SNMP_SVC" "conf_lines $SNMP_CONF | grep -Ei 'community|com2sec' | awk '$SNMP_SHOW_AWK'"
# v1.6.19：三種不合格都交 --fix-item snmp（沒裝就裝、寫 community、啟動）；community 值只從 golive_site.conf 讀，報告只顯示前 2 碼
SNMP_HAS=0; [[ -f $SNMP_CONF ]] && snmp_has_comm && SNMP_HAS=1
if [[ ! -f $SNMP_CONF ]]; then
    done_item "1.10" "SNMP community" FAIL "未安裝" "snmpd 執行中+$SNMP_MASK" "bash '$SELF' --fix-item snmp"
elif ! svc_active "$SNMP_SVC"; then
    done_item "1.10" "SNMP community" FAIL "未執行$( (( SNMP_HAS )) || echo "、缺 rocommunity $SNMP_MASK" )" "執行中+$SNMP_MASK" "bash '$SELF' --fix-item snmp"
elif (( SNMP_HAS )); then
    done_item "1.10" "SNMP community" PASS "執行中, rocommunity $SNMP_MASK" "$SNMP_MASK" ""
else
    done_item "1.10" "SNMP community" FAIL "缺 rocommunity $SNMP_MASK" "$SNMP_MASK" "bash '$SELF' --fix-item snmp"
fi

rpt_item "1.11" "Telnet／FTP Client 安裝"; rpt_cmd "command -v telnet ftp"
MISS=""; for p in telnet ftp; do pkg_ok "$p" || command -v "$p" >/dev/null || MISS+="$p "; done
if [[ -z $MISS ]]; then done_item "1.11" "Telnet／FTP Client" PASS "telnet、ftp 已裝" "已裝" ""
else done_item "1.11" "Telnet／FTP Client" FAIL "缺 $MISS" "已裝" "$PKG_INSTALL $MISS"; fi

# 1.12 防毒：2026-12-03 095T 實查官方 RPM＝套件 ds_agent（Trend Micro Deep Security Agent）、服務 ds_agent.service
#   有裝＋服務在跑（且開機自啟）＝PASS；在跑但沒設開機自啟＝WARN；有裝沒跑＝FAIL；沒裝但認到其他防毒程序（AV_PROC_REGEX，只比程式名）＝WARN；都沒有＝FAIL
AV_PKG=${AV_PKG:-ds_agent}; [[ $AV_PKG =~ ^[A-Za-z0-9][A-Za-z0-9_.+-]*$ ]] || AV_PKG=ds_agent
rpt_item "1.12" "Trend 防毒安裝"; rpt_cmd "rpm -q $AV_PKG" "systemctl is-active $AV_PKG" "systemctl is-enabled $AV_PKG" "ps -eo stat=,args= | grep -Ei ${AV_PROC_REGEX@Q} | grep -v grep"
# 只比程式名（args 第一欄去路徑），不比參數：避免 tail／vi 某個 ds_agent.log 被當成防毒在跑；殭屍／停止中的程序不算
AVP=$(ps -eo stat=,args= 2>/dev/null | awk -v re="$AV_PROC_REGEX" '$1!~/^[ZT]/{n=$2; sub(".*/","",n); if(tolower(n)~tolower(re)) print n}' | sort -u | paste -sd' ')
if pkg_ok "$AV_PKG"; then
    AVV=$(rpm -q -- "$AV_PKG" 2>/dev/null | head -1)
    if svc_active "$AV_PKG"; then
        if svc_enabled "$AV_PKG"; then done_item "1.12" "Trend 防毒" PASS "$AVV 已安裝、服務執行中、開機自啟" "已安裝且執行中" ""
        else done_item "1.12" "Trend 防毒" WARN "$AVV 執行中，但沒設開機自啟（重開機後防毒不會起來）" "已安裝且執行中、開機自啟" "# 人工：確認後 systemctl enable $AV_PKG"; fi
    else done_item "1.12" "Trend 防毒" FAIL "$AVV 已安裝，但服務 $AV_PKG 沒在跑" "已安裝且執行中" "# 人工：確認不是複製範本未重新註冊、也沒有他牌防毒在跑後 systemctl enable --now $AV_PKG"; fi
elif [[ -n $AVP ]]; then done_item "1.12" "Trend 防毒" WARN "沒裝 $AV_PKG，但認到防毒程序：$AVP（請確認是否公司核可的防毒）" "已安裝且執行中" "# 安裝檔：$AV_INSTALL_HINT"
else done_item "1.12" "Trend 防毒" FAIL "沒裝 $AV_PKG，也沒認到其他防毒程序" "已安裝且執行中" "# 人工：LINUX_init_menu 6) 設定 →「安裝防毒」（Agent-PGPCore-*.rpm 放本工具同目錄或 /root）；安裝檔：$AV_INSTALL_HINT"; fi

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
    # v1.6.23（007T 12-07：選單 4 停在 1.16 兩分多）：報告不再另外直接跑 subscription-manager status（沒逾時、沒註冊會卡約 2 分鐘）→ 只跑 sm_query 一次，輸出附進報告
    rpt_cmd "ls -l /etc/pki/consumer/cert.pem" "ls -l /opt/register_satellite/register_satellite.sh /opt/register_satellite*.tgz /opt/register_satellite*.tar.gz"
    _smok=0; sm_query && _smok=1
    { echo "subscription-manager status（最多 ${SM_TIMEOUT} 秒；沒有憑證就不問伺服器）"
      if [[ $SM_CODE == unreg || $SM_CODE == none ]]; then echo "（沒有執行：$SM_WHY）"; else [[ -n $SM_OUT ]] && echo "$SM_OUT"; (( _smok )) || echo "（$SM_WHY）"; fi; } >> "$RPT"
    if (( _smok )); then   # v1.6.21：沒註冊不問伺服器、有註冊最多等 30 秒；逾時＝不合格
        done_item "1.16" "註冊（Satellite）" PASS "$SM_WHY" "Current／Registered" ""
    else
        done_item "1.16" "註冊（Satellite）" FAIL "$SM_WHY" "Current／Registered" "bash '$SELF' --fix-item satellite"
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
    elif [[ -n $SP && -n ${GL_ENV_GUESSED:-} ]]; then done_item "1.17" "$SYS_ACCOUNT 提權（正式／測試判斷不出來）" WARN "可 sudo：${SPDET:-$SP}" "正式機不能 sudo；測試機可以" "# golive_site.conf 補 GOLIVE_ENV 或 SITE_MAP 第三欄後重跑（判斷不出來不自動拿掉）"
    elif [[ -n $SP ]]; then done_item "1.17" "$SYS_ACCOUNT 不可提權（正式機）" FAIL "可 sudo：${SPDET:-$SP}" "不能 sudo" "bash '$SELF' --fix-item sysacct PROD"
    else done_item "1.17" "$SYS_ACCOUNT 不可提權（正式機）" PASS "不能 sudo" "不能 sudo" ""; fi
fi

# 1.23 臨時安裝帳號（v1.6.10，2026-12-03 裁判附帶條件）：LINUX_init_menu 6) 建的 appinstall＋/etc/sudoers.d/90-appinstall
#   只查不改。v1.6.11（使用者 12/03「不用刪除，關閉即可，AP 申請再給它們使用」）：帳號已過期（chage -E 已過）＝已關閉＝PASS，
#   sudoers.d 檔保留供「重新開放」（帳號過期時 pam_unix 的 account 檢查會擋 ssh／console 登入、sudo、cron；root 自己 su 進去不算提權）；
#   帳號刪了權限還留著＝FAIL；未過期：正式機到期 >7 天或沒設＝FAIL、≤7 天＝WARN；測試機到期 >31 天或沒設＝WARN
#   日期一律用「本機日曆日」算（shadow 第 8 欄是 1970-01-01 起的天數；直接拿 epoch/86400 在 UTC+8 的 00:00～07:59 會差一天）
TA_NAME=${TEMP_ACCT_NAME:-appinstall}; [[ $TA_NAME =~ ^[a-z_][a-z0-9_-]*$ ]] || TA_NAME=appinstall
TA_SUDO=${TEMP_ACCT_SUDOERS:-/etc/sudoers.d/90-appinstall}; [[ $TA_SUDO =~ ^/etc/sudoers\.d/[A-Za-z0-9_-]+$ ]] || TA_SUDO=/etc/sudoers.d/90-appinstall
rpt_item "1.23" "臨時安裝帳號（補充）"; rpt_cmd "getent passwd $TA_NAME" "chage -l $TA_NAME" "passwd -S $TA_NAME" "ls -l $TA_SUDO" "grep 到期= $TA_SUDO" "grep -HE '^[[:space:]]*$TA_NAME[[:space:]]' /etc/sudoers /etc/sudoers.d/*"
TA_FIX="# 人工：到期會自動關閉；要提早關閉：chage -E 0 $TA_NAME。要重設期限：LINUX_init_menu 6) 設定 → 2 重新開放（正式機 7 天／測試機 1 個月）"
TA_TODAY=$(( $(date -u -d "$(date +%F)" +%s) / 86400 ))
TA_SEXIST=0; [[ -e $TA_SUDO || -L $TA_SUDO ]] && TA_SEXIST=1
TA_SNOTE=""; (( TA_SEXIST )) && TA_SNOTE=$(grep -o '到期=[0-9-]*' "$TA_SUDO" 2>/dev/null | head -1)
# 其他 sudoers 檔裡直接寫這個帳號名的授權行（不含註解）
TA_OTHER=$(grep -lE "^[[:space:]]*$TA_NAME[[:space:]]" /etc/sudoers /etc/sudoers.d/* 2>/dev/null | grep -vxF -- "$TA_SUDO" | paste -sd' ')
if ! getent passwd "$TA_NAME" >/dev/null 2>&1; then
    if (( TA_SEXIST )) || [[ -n $TA_OTHER ]]; then
        TA_LEFTF="$( (( TA_SEXIST )) && echo "$TA_SUDO" ) $TA_OTHER"; TA_LEFTF=${TA_LEFTF% }
        done_item "1.23" "臨時安裝帳號（補充）" FAIL "$TA_NAME 帳號已刪，但權限設定還在：${TA_LEFTF# }${TA_SNOTE:+（$TA_SNOTE）}；之後有人建同名帳號就直接有 root 權限" "沒有臨時帳號、沒有殘留權限設定" "# 人工：確認後先備份再刪（cp -p <檔> /root/），其他檔用 visudo -f 刪掉 $TA_NAME 那行，最後 visudo -c"
    else done_item "1.23" "臨時安裝帳號（補充）" PASS "沒有 $TA_NAME 帳號、沒有殘留權限設定" "沒有臨時帳號" ""; fi
else
    TA_SH=$(getent shadow "$TA_NAME" 2>/dev/null)
    if [[ -z $TA_SH ]]; then
        done_item "1.23" "臨時安裝帳號（補充）" WARN "$TA_NAME 帳號存在，但讀不到本機 shadow（可能是 LDAP／AD 帳號），到期日與鎖定無法判斷，請人工確認" "臨時帳號依規定到期關閉" "$TA_FIX"
    else
    TA_EXP=$(cut -d: -f8 <<<"$TA_SH"); TA_PW=$(cut -d: -f2 <<<"$TA_SH")
    TA_LOCK=0; [[ $TA_PW == '!'* || $TA_PW == '*'* ]] && TA_LOCK=1
    TA_GRP=$(id -nG "$TA_NAME" 2>/dev/null | tr ' ' '\n' | grep -Ex 'wheel|sudo|admin' | paste -sd' ')
    TA_PRIV=""; (( TA_SEXIST )) && TA_PRIV+="$TA_SUDO "; [[ -n $TA_OTHER ]] && TA_PRIV+="$TA_OTHER "; [[ -n $TA_GRP ]] && TA_PRIV+="群組 $TA_GRP "
    TA_PRIV=${TA_PRIV% }
    if [[ $TA_EXP =~ ^[0-9]+$ ]]; then
        TA_EXP=$(( 10#$TA_EXP ))
        if (( TA_EXP == 0 )); then TA_EXPD="已停用（chage -E 0）"; TA_LEFT=-1
        else TA_EXPD=$(date -u -d "@$(( TA_EXP * 86400 ))" +%F 2>/dev/null); TA_LEFT=$(( TA_EXP - TA_TODAY )); fi
    else TA_EXPD=""; TA_LEFT=""; fi
    TA_DESC="$TA_NAME 帳號存在；到期日：${TA_EXPD:-沒設}${TA_SNOTE:+（權限檔記 $TA_SNOTE）}；$( (( TA_LOCK )) && echo 密碼已鎖 || echo 密碼沒鎖 )${TA_PRIV:+；權限設定：$TA_PRIV}"
    # 已關閉＝跟 pam_unix 同一個算法：今天（UTC 日數）≥ shadow 第 8 欄（0＝立即停用）
    if [[ $TA_EXP =~ ^[0-9]+$ ]] && (( $(date +%s) / 86400 >= TA_EXP )); then
        TA_PAST="已停用（chage -E 0）"; (( TA_EXP > 0 )) && { (( TA_LEFT >= 0 )) && TA_PAST="今天到期，已關閉" || TA_PAST="已過期 $(( -TA_LEFT )) 天，已關閉"; }
        TA_UID=$(id -u "$TA_NAME" 2>/dev/null); TA_PN=0
        for _p in /proc/[0-9]*; do [[ $(cat "$_p/loginuid" 2>/dev/null) == "$TA_UID" || $(stat -c %u "$_p" 2>/dev/null) == "$TA_UID" ]] && ((TA_PN++)); done
        TA_NOACCT=$(grep -lE '^[[:space:]]*Defaults.*!pam_acct_mgmt' /etc/sudoers /etc/sudoers.d/* 2>/dev/null | paste -sd' ')
        if [[ -n $TA_NOACCT ]]; then done_item "1.23" "臨時安裝帳號（補充）" FAIL "$TA_PAST，但 sudo 設定有 !pam_acct_mgmt（$TA_NOACCT）：過期帳號仍可 sudo" "過期帳號 sudo 被 PAM 擋" "# 人工：拿掉 Defaults !pam_acct_mgmt（visudo），或刪 $TA_SUDO"
        elif (( TA_PN > 0 )); then done_item "1.23" "臨時安裝帳號（補充）" WARN "$TA_PAST，但還有 $TA_PN 個程序（到期前登入的連線、背景、或 sudo 成 root 的）：$TA_DESC" "到期後沒有殘留程序" "# 人工：ps -eo pid,user,lstart,args 確認後 loginctl terminate-user $TA_NAME 或 kill"
        else done_item "1.23" "臨時安裝帳號（補充）" PASS "$TA_PAST：$TA_DESC" "到期自動關閉（不能登入、不能 sudo）" ""; fi
        [[ -n $TA_PRIV ]] && done_item "1.23" "臨時安裝帳號 sudo 設定（保留）" INFO "帳號已過期，$TA_PRIV 保留供 AP 再申請時「重新開放」；帳號過期期間 sudo 會被 PAM 擋下" "帳號過期＝權限不生效" ""
    elif [[ $GOLIVE_ENV != UAT && -n ${GL_ENV_GUESSED:-} ]]; then   # v1.6.14：正式／測試判斷不出來（預設當正式機）時不判 FAIL
        done_item "1.23" "臨時安裝帳號（補充）" INFO "正式／測試判斷不出來，臨時帳號到期規則無法套用（正式機最多 7 天、測試機最多 1 個月）：$TA_DESC" "依環境確認到期日" "# golive_site.conf 補 GOLIVE_ENV=UAT|PROD 或 SITE_MAP 第三欄後重跑"
    elif [[ $GOLIVE_ENV != UAT ]]; then
        if [[ -z $TA_LEFT ]]; then done_item "1.23" "臨時安裝帳號（補充）" INFO "正式機臨時帳號沒設到期日（有 sudo、不會自己關）：$TA_DESC" "設到期日" "# 人工：chage -E <YYYY-MM-DD> $TA_NAME"
        elif (( TA_LEFT > 7 )); then done_item "1.23" "臨時安裝帳號（補充）" INFO "正式機臨時帳號建議最多 7 天，請確認：$TA_DESC" "正式機臨時帳號到期 ≤7 天" "$TA_FIX"
        else done_item "1.23" "臨時安裝帳號（補充）" INFO "正式機上還有開放中的臨時帳號（$TA_LEFT 天後到期自動關閉）：$TA_DESC" "正式機臨時帳號到期 ≤7 天" "$TA_FIX"; fi
    else
        if [[ -z $TA_LEFT ]]; then done_item "1.23" "臨時安裝帳號（補充）" INFO "測試機臨時帳號沒設到期日：$TA_DESC" "設到期日（最多 1 個月）" "# 人工：chage -E <YYYY-MM-DD> $TA_NAME"
        elif (( TA_LEFT > 31 )); then done_item "1.23" "臨時安裝帳號（補充）" INFO "測試機臨時帳號到期日超過 1 個月（$TA_LEFT 天後）：$TA_DESC" "最多 1 個月" "# 人工：chage -E <YYYY-MM-DD> $TA_NAME"
        else done_item "1.23" "臨時安裝帳號（補充）" INFO "測試機臨時帳號，$TA_LEFT 天後到期自動關閉：$TA_DESC" "到期自動關閉" ""; fi
    fi
    fi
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
    else done_item "1.21" "MAIL 轉送主機（補充）" WARN "relayhost=${RH:-未設}" "$SMTP_SERVER" "bash '$SELF' --fix-item mail"; fi
else done_item "1.21" "MAIL 轉送主機（補充）" INFO "未裝 postfix（不寄信可忽略）" "$SMTP_SERVER" ""; fi

# 1.22 EDR：程式位置 EDR_BIN、程序名 EDR_PROC、舊 EDR 套件 EDR_OLD_PKG 都在 golive_site.conf 設定（公開版無預設）
rpt_item "1.22" "EDR（補充）"; rpt_cmd "ls -l $EDR_BIN" "pgrep -ax $EDR_PROC" "rpm -q $EDR_OLD_PKG"
EDR_OLD=""; [[ -n $EDR_OLD_PKG ]] && pkg_ok "$EDR_OLD_PKG" && EDR_OLD="；舊 EDR $EDR_OLD_PKG 還裝著"
if [[ -z $EDR_PROC || -z $EDR_BIN ]]; then
    done_item "1.22" "EDR（補充）" WARN "未設定 EDR_PROC／EDR_BIN（golive_site.conf），無法判斷" "EDR 執行中" "# 人工：在 golive_site.conf 填 EDR_PROC=\"<程序名>\" 與 EDR_BIN=\"<程式完整路徑>\" 後重跑"
elif [[ -x $EDR_BIN ]] && pgrep -x "$EDR_PROC" >/dev/null 2>&1; then
    if [[ -n $EDR_OLD ]]; then done_item "1.22" "EDR（補充）" WARN "$EDR_PROC 執行中$EDR_OLD" "$EDR_PROC 執行中" "# 人工：確認後移除舊 EDR（rpm -e $EDR_OLD_PKG）"
    else done_item "1.22" "EDR（補充）" PASS "$EDR_PROC 執行中" "$EDR_PROC 執行中" ""; fi
elif [[ -e $EDR_BIN ]]; then
    EDR_RI=$(edr_install_cmd --force); [[ $EDR_RI == bash\ * ]] || EDR_RI="取得安裝檔 $EDR_INSTALLER 後加 --force 重裝（見 SOP 1.22）"
    done_item "1.22" "EDR（補充）" FAIL "有 $EDR_BIN 但 $EDR_PROC 沒在跑$EDR_OLD" "$EDR_PROC 執行中" "# 人工：systemctl start $EDR_PROC；起不來就重裝：$EDR_RI"
else
    done_item "1.22" "EDR（補充）" FAIL "沒裝（找不到 $EDR_BIN）$EDR_OLD" "$EDR_PROC 執行中" "$(edr_install_cmd)"
fi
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
rpt_cmd "grep -E 'HIST(SIZE|FILESIZE|TIMEFORMAT)' $BASHRC /etc/profile /etc/profile.d/*.sh" "ls -l $CMDLOG_PROFILE $CMDLOG_RSYS $CMDLOG_ROT $CMDLOG_FILE" "conf_lines /etc/rsyslog.conf /etc/rsyslog.d/*.conf | grep local6" "tail -3 $CMDLOG_FILE"
CLM=$(cmdlog_status)
if [[ -z $CLM ]]; then done_item "2.2" "指令歷史／每個人的指令紀錄（SOP STEP 20）" PASS "history 帶時間即時寫入；每個指令寫進 $CMDLOG_FILE（保留 $CMDLOG_KEEP_DAYS 天），測試訊息有寫進去" "設定在＋有在寫" ""
else done_item "2.2" "指令歷史／每個人的指令紀錄（SOP STEP 20）" FAIL "缺：$CLM" "設定在＋有在寫" "bash '$SELF' --install-cmdlog"; fi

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
rpt_item "2.7" "FCB 排程（補充，SOP STEP 22）"; rpt_cmd "ls -l /opt/fcb/fcbrhel.sh" "crontab -l | grep fcbrhel.sh" "ls -ld /root/cronjob/logs"
if [[ $OS_FAMILY == deb ]] && [[ ! -d /opt/fcb ]]; then
    done_item "2.7" "FCB 排程（補充）" NA "Debian 系無 FCB 腳本（fcbrhel 僅 RHEL）" "N/A" ""
elif [[ ! -f /opt/fcb/fcbrhel.sh ]]; then
    if [[ -n $(fcb_tgz) ]]; then done_item "2.7" "FCB 排程（補充）" FAIL "沒有 /opt/fcb/fcbrhel.sh（/opt 有 $(fcb_tgz)，-F／選單 A 會自己解開裝好）" "腳本在＋有排程＋log 目錄" "bash '$SELF' --fix-item fcbinst"
    elif _pl=$(pkg_local fcb); then done_item "2.7" "FCB 排程（補充）" FAIL "沒有 /opt/fcb/fcbrhel.sh（程式資料夾有 $_pl，-F／選單 A 會自己複製到 /opt 再裝好）" "腳本在＋有排程＋log 目錄" "bash '$SELF' --fix-item fcbinst"
    else done_item "2.7" "FCB 排程（補充）" FAIL "沒有 /opt/fcb/fcbrhel.sh，/opt 和程式資料夾都沒有可用的 fcb*.tgz$(pkg_hint fcb)" "腳本在＋有排程＋log 目錄" "# 把 fcb.tgz 放到 /opt 或本程式資料夾後重按 A（或照 SOP STEP 22 解到 /opt，再補 crontab：$FCB_CRON）"; fi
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
            _l=${_l%$'\r'}; _l=${_l#$'\xef\xbb\xbf'}; [[ $_l == *";"* ]] || continue
            _id=${_l%%;*}; _id=${_id//[[:space:]]/}
            if [[ ! $_id =~ ^(TWGCB|FCB)-[0-9][0-9A-Za-z-]*$ ]]; then        # 標題列（TWGCB-ID，v1.6.25 U21）、摘要列略過；看起來像結果卻不是正常項次 → 記異常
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
                        local _oi; _vo=""; _oi=$(fcb_osexc "$_id")
                        if [[ -n $_oi ]]; then
                            if [[ -z ${FCB_OSEXC_FN[$_oi]} ]] || _vo=$(fcb_verify "${FCB_OSEXC_FN[$_oi]}" 2>&1); then
                                _st=EXC; _note="RHEL 10 內建例外：${FCB_OSEXC_WHY[$_oi]}${_vo:+；另驗通過：$_vo}"; ((n_exc++)); exclist+="$_id（RHEL 10 內建） "
                            else _st=FAIL; _note="RHEL 10 內建例外，但另驗沒過：$_vo"; ((n_fail++)); failist+="$_id ${_n}、"; fi
                        elif [[ -n $_appr && -n $_ci ]]; then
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
            local _fx="" _fi _fa _fn="" _f8=""   # 有已知修法的不合格項次 → -F 自動修再重跑 FCB；其他列人工
            for _fi in "${!F_ID[@]}"; do
                [[ ${F_ST[$_fi]} == FAIL ]] || continue
                for _fa in "${!FCB_AUTO_ID[@]}"; do [[ ${FCB_AUTO_ID[$_fa]} == "${F_ID[$_fi]}" ]] && { _fx+="${FCB_AUTO_CMD[$_fa]} ; "; _fn+="${F_ID[$_fi]} "; }; done
                fcb8_has "${F_ID[$_fi]}" && [[ " $_f8" != *" ${F_ID[$_fi]##*-} "* ]] && { _f8+="${F_ID[$_fi]##*-} "; _fn+="${F_ID[$_fi]} "; }   # v1.6.24 U16
            done
            [[ -n $_f8 ]] && _fx+="bash '$SELF' --fix-item fcb8 ${_f8% } ; "
            if [[ -n $_fx ]]; then
                done_item "2.8" "FCB 報告（補充）" FAIL "$_sum：$failist${exclist:+；生效例外：$exclist}；可自動修：${_fn% }" "不合格 0（已核准例外除外）" "$_fx$FCB_RERUN"
            else
                done_item "2.8" "FCB 報告（補充）" FAIL "$_sum：$failist${exclist:+；生效例外：$exclist}" "不合格 0（已核准例外除外）" "# 每項怎麼改見 HTML「6 FCB 強化」分頁與 SOP 6.8；改完重跑：$FCB_RERUN"
            fi
        elif (( AGE > FCB_MAX_AGE_DAYS )); then
            done_item "2.8" "FCB 報告（補充）" FAIL "報告 $AGE 天前（超過 $FCB_MAX_AGE_DAYS 天）" "$FCB_MAX_AGE_DAYS 天內" "$FCB_RERUN"
        elif (( n_err > 0 )); then
            done_item "2.8" "FCB 報告（補充）" INFO "$_sum${exclist:+；生效例外：$exclist}" "不合格 0；無法辨識的列人工看一眼" "# 人工確認無法辨識的列（文字報告有列出內容）"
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

# v1.6.19：看「服務實際會用的」——RHEL 8 的 sshd.service 用 $CRYPTO_POLICY 從指令列帶 -oCiphers=…（比 sshd_config 優先），只跑 sshd -T 會漏報
SSHPOL=$(ssh_policy_args)
rpt_item "3.1" "OpenSSH 停用弱加密"; rpt_cmd "sshd -T $SSHPOL | grep -E '^(ciphers|macs|kexalgorithms) '"
[[ -n $SSHPOL ]] && echo "（RHEL 8 系統加密政策：sshd.service 從指令列帶入 $SSHPOL）" >> "$RPT"
if command -v sshd >/dev/null; then
    # shellcheck disable=SC2086
    SSHT=$(sshd -T $SSHPOL 2>&1); SSHRC=$?
    WEAK=$(ssh_weak_of "$SSHT")
    if [[ $SSHRC -ne 0 ]] || ! grep -q '^ciphers ' <<<"$SSHT"; then
        done_item "3.1" "OpenSSH 弱加密停用" WARN "sshd -T 失敗，無法判定：$(head -1 <<<"$SSHT")" "sshd -T 正常" "sshd -t  # 先修 sshd_config 語法"
    elif [[ -z $WEAK ]]; then done_item "3.1" "OpenSSH 弱加密停用" PASS "無弱演算法" "無 DES/RC4/CBC/MD5" ""
    else done_item "3.1" "OpenSSH 弱加密停用" FAIL "$WEAK${SSHPOL:+（來自 RHEL 8 系統加密政策）}" "無 DES/RC4/CBC/MD5" "bash '$SELF' --fix-item ssh"; fi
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

rpt_item "3.4" "#Public（SNMP 停用 public）"; rpt_cmd "conf_lines $SNMP_CONF | grep -Ei 'public|notConfigUser' | awk '$SNMP_SHOW_AWK'"
if grep -Eqi "$SNMP_PUB_RE" "$SNMP_CONF" 2>/dev/null; then
    done_item "3.4" "SNMP public 停用" FAIL "仍有 public/notConfigUser" "無" "bash '$SELF' --fix-item snmp-public"
else done_item "3.4" "SNMP public 停用" PASS "無 public" "無" ""; fi

rpt_item "3.5" "Remote Telnet 停用"; rpt_cmd "ss -tlnp | grep -E ':23\b'" "systemctl is-active telnet.socket"
if listening 23 || svc_active telnet.socket; then
    done_item "3.5" "Remote Telnet 停用" FAIL "port 23 開著" "停用" "bash '$SELF' --fix-item telnet"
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

# v1.6.11：測試機也檢查（使用者 12/03 要 095T 也設），但測試機沒設只算 WARN、不擋上線；正式機沒設＝FAIL
ARC_T="syslog 轉送 ArcSight"; [[ $GOLIVE_ENV == UAT ]] && ARC_T+="（測試機）"
rpt_item "5.4" "$ARC_T"; rpt_cmd "conf_lines $ARC_RSYS /etc/rsyslog.d/*.conf | grep -E '@|omfwd'" "grep -nE '^[[:space:]]*#[[:space:]]*\*\.\*[[:space:]]+@' $ARC_RSYS" "systemctl is-active rsyslog"
ARC_NOSET=FAIL; [[ $GOLIVE_ENV == UAT ]] && ARC_NOSET=WARN
ARC_LIVE=$(arc_active)
FWD=""; [[ -n $ARC_LIVE ]] && FWD=$(awk 'NF{printf "%s%s:%s", (NR>1?" ":""), $1, $2}' <<<"$ARC_LIVE")
ALL_ARC=$(for e in "${SITE_DNS_SETS[@]}"; do cut -d'|' -f4 <<<"$e"; done | sort -u | xargs)
HIT=""; for a in $ALL_ARC; do awk -v ip="$a" '$1==ip{f=1} END{exit !f}' <<<"$ARC_LIVE" && HIT+="$a "; done; HIT=${HIT% }
ARC_FIX="bash '$SELF' --install-arcsight"
ARC_EXP="*.* @${SITE_ARC:-<本機房ArcSight>}:$ARC_PORT 生效、rsyslog 執行中"
RSY=1; svc_active rsyslog || RSY=0
if [[ -z $SITE_ARC ]]; then
    if [[ -n $HIT ]]; then done_item "5.4" "$ARC_T（機房未知）" WARN "轉送到 $HIT，但本機 IP 對不到機房，無法判斷對不對" "依機房擇一" "# 人工：補 golive_site.conf 的 SITE_MAP 後重跑"
    else done_item "5.4" "$ARC_T（機房未知）" "$ARC_NOSET" "${FWD:-沒有轉送}；本機 IP 對不到機房" "$ALL_ARC 依機房擇一" "# 人工：本機 IP 對不到 golive_site.conf 的 SITE_MAP，不知道要送哪一台；補好 SITE_MAP 後用 -F 或選單設定"; fi
else
    ARC_OTH=$(for a in $HIT; do [[ $a != "$SITE_ARC" ]] && echo "$a"; done | xargs)
    ARC_SP=$(awk -v ip="$SITE_ARC" '$1==ip{print $2}' <<<"$ARC_LIVE" | xargs)   # 本機房那行的埠（? ＝omfwd 沒寫在同一行）
    ARC_EXTRA=$(awk -v l=" $ALL_ARC " 'NF && index(l, " " $1 " ")==0 {print $1}' <<<"$ARC_LIVE" | sort -u | xargs)   # 不在 ArcSight 清單的轉送目標
    if [[ -n $HIT ]] && (( ! RSY )); then done_item "5.4" "$ARC_T（${SITE_NAME}）" "$ARC_NOSET" "$FWD（rsyslog 沒在執行，等於沒轉送）" "$ARC_EXP" "systemctl enable --now rsyslog"
    elif [[ " $HIT " == *" $SITE_ARC "* ]]; then
        if [[ -n $ARC_OTH ]]; then done_item "5.4" "$ARC_T（${SITE_NAME}）" WARN "同時轉送到 ${SITE_ARC} 與別的機房 $ARC_OTH（$FWD）" "只送本機房 $SITE_ARC" "# 人工：$ARC_RSYS 裡 $ARC_OTH 那行前面加 #，rsyslogd -N1 驗過後 systemctl restart rsyslog"
        elif (( ! RSY )); then done_item "5.4" "$ARC_T（${SITE_NAME}）" "$ARC_NOSET" "$FWD（rsyslog 沒在執行）" "$ARC_EXP" "systemctl enable --now rsyslog"
        elif [[ " $ARC_SP " != *" $ARC_PORT "* && " $ARC_SP " != *" ? "* ]]; then done_item "5.4" "$ARC_T（${SITE_NAME}）" WARN "轉送到 $SITE_ARC 的埠是 $ARC_SP，公司範本是 $ARC_PORT" "$ARC_EXP" "# 人工：確認 ArcSight 收的埠後改 $ARC_RSYS 那行（rsyslogd -N1 驗過再重啟）"
        elif [[ " $ARC_SP " == *" ? "* ]]; then done_item "5.4" "$ARC_T（${SITE_NAME}）" WARN "轉送到 $SITE_ARC（omfwd 寫法，埠不在同一行，工具判斷不了）" "$ARC_EXP" "# 人工：確認 omfwd 的 port 是 $ARC_PORT"
        elif [[ -n $ARC_EXTRA ]]; then done_item "5.4" "$ARC_T（${SITE_NAME}）" WARN "本機房設定正確，但另外還轉送到不在 ArcSight 清單的 $ARC_EXTRA（$FWD）" "$ARC_EXP" "# 人工：確認 $ARC_EXTRA 是公司核可的收集主機，不是就加 # 註解"
        else done_item "5.4" "$ARC_T（${SITE_NAME}）" PASS "$FWD；rsyslog 執行中" "$ARC_EXP" ""; fi
    elif [[ -n $ARC_OTH ]]; then done_item "5.4" "$ARC_T（${SITE_NAME}）" WARN "轉送到別的機房 $ARC_OTH，本機房 $SITE_NAME 應送 $SITE_ARC" "$ARC_EXP" "# 人工：$ARC_RSYS 裡 $ARC_OTH 那行前面加 #，再用選單 6) 設定 →「syslog 轉送 ArcSight」或 $ARC_FIX"
    else done_item "5.4" "$ARC_T（${SITE_NAME}）" "$ARC_NOSET" "${FWD:-沒有轉送}" "$ARC_EXP" "$ARC_FIX"; fi
fi
[[ $GOLIVE_ENV == UAT ]] || done_item "5.4" "主機表註記" INFO "請到 ArcSight 主機表確認已註記" "人工確認" ""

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
calc_verdict() {   # v1.6.23：跟 HTML 大字裁定同規則 → VERDICT＝NOGO（不可上線）／CHECK（需確認後上線）／GO（可以上線）＋各類計數
    local i
    V_SF=0; V_SW=0; V_SN=0; V_QF=0; V_QW=0
    for i in "${!S_ST[@]}"; do case ${S_ST[$i]} in FAIL) ((V_SF++));; WARN) ((V_SW++));; NOTRUN) ((V_SN++));; esac; done
    for i in "${!Q_ST[@]}"; do case ${Q_ST[$i]} in FAIL) ((V_QF++));; WARN) ((V_QW++));; esac; done
    if (( CNT_FAIL + V_SF + V_QF > 0 )); then VERDICT=NOGO
    elif (( CNT_WARN + V_SW + V_SN + V_QW > 0 )) || [[ -n $REQ_FILE && -n $REQ_ERR ]]; then VERDICT=CHECK
    else VERDICT=GO; fi
    return 0
}
write_outputs() {
{
    echo "伺服器上線前檢查 Review — ${HOST} — $(date '+%F %T')"
    ticket_text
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
    echo; echo "SOP STEP 01～21 對照（新機安裝 SOP；環境 ${GOLIVE_ENV:-PROD}）："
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
TGZ="$OUT_DIR/GoLive_${HOST}_${DATE}${FTAG}.tar.gz"
if tar -czf "$TGZ" -C "$OUT_DIR" "$(basename "$RPT")" "$(basename "$REV")" "$(basename "$FIX")" "$(basename "$HTML")" ${SCJ:+"$(basename "$SCJ")"} 2>/dev/null; then
    chmod 600 "$TGZ"
else echo -e "${C_R}壓縮失敗，四個檔案仍在 $OUT_DIR${C_0}"; rm -f "$TGZ"; fi

echo
echo -e "${C_B}統計${C_0}  ${C_G}PASS $CNT_PASS${C_0}  ${C_R}FAIL $CNT_FAIL${C_0}  ${C_Y}WARN $CNT_WARN${C_0}  ${C_C}INFO $CNT_INFO${C_0}  N/A $CNT_NA"
echo -e "$(ticket_text)"
echo -e "產出：${C_Y}$OUT_DIR${C_0}"
echo -e "HTML 報告：${C_Y}$HTML${C_0}（下載到電腦用瀏覽器開）"
write_sums "$TGZ" "$RPT" "$REV" "$FIX" "$HTML" ${SCJ:+"$SCJ"}
}

# ============================================================
# HTML 報告（版面比照 SOP 附錄 C 勾選表；單一檔、不連外網）
# ============================================================
h_esc() { printf '%s' "$1" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' -e 's/"/\&quot;/g'; }
# 第 7 頁主機概況＋第 8 頁需求單（v1.6.8）：讀 #scj（JSON）與 #reqd，全部用 esc()／textContent 輸出
sc_html_js() {
cat <<'H3'
<script>
(function(){
var G=window.GL||{};var $=function(s,r){return (r||document).querySelector(s)},$$=function(s,r){return Array.prototype.slice.call((r||document).querySelectorAll(s))};
var esc=function(s){var d=document.createElement('div');d.textContent=s==null?'':String(s);return d.innerHTML.replace(/"/g,'&quot;').replace(/'/g,'&#39;')};
var show=G.show||function(p){$$('nav button').forEach(function(b){b.classList.toggle('on',b.dataset.p===p)});$$('.panel').forEach(function(s){s.classList.toggle('on',s.id===p)})};
if(!$('nav button[data-p="p1"]')){var eb=$('.hb[class*="env-"]');if(eb)eb.parentNode.removeChild(eb)}
(function(){if(!G.RQON||!$('#qtb'))return;var RQ=G.RQ,qc=G.qc;var QL={ALL:'全部',FAIL:'不合格',WARN:'注意',PASS:'合格'};
 $('#qcards').innerHTML=['ALL','FAIL','WARN','PASS'].map(function(k){return '<div class="card" data-s="'+k+'"><div class="n"><span class="st '+k+'">'+QL[k]+'</span> '+(qc[k]||0)+'</div><div class="t">點我篩選 ›</div></div>'}).join('');
 var QF='ALL',qk='n',qd=1,qo={};
 function qkey(r,k){if(k==='n')return r.n;if(k==='st')return ['FAIL','WARN','PASS'].indexOf(r.st);return (r[k]||'').toLowerCase()}
 function qdraw(){$$('#qcards .card').forEach(function(c){c.classList.toggle('on',c.dataset.s===QF)});
  var rows=RQ.filter(function(r){return QF==='ALL'||r.st===QF}).sort(function(a,b){var x=qkey(a,qk),y=qkey(b,qk);return (x<y?-1:x>y?1:a.n-b.n)*qd}),h='';
  rows.forEach(function(r){h+='<tr class="row r-'+r.st+'" data-n="'+r.n+'"><td>R'+('0'+r.n).slice(-2)+'</td><td>'+esc(r.spec)+'</td><td>'+esc(r.exp)+'</td><td><span class="st '+esc(r.st)+'">'+esc(QL[r.st]||r.st)+'</span></td><td>'+esc(r.val)+'</td></tr>';
   if(qo[r.n])h+='<tr class="det"><td></td><td colspan="4">'+(r.ev?'<b>檢查指令與輸出</b><pre>'+esc(r.ev)+'</pre>':'')+(r.fix?'<b>建議</b><div class="fix">'+esc(r.fix)+'</div>':'')+'</td></tr>'});
  $('#qtb tbody').innerHTML=h||'<tr><td colspan="5">沒有符合的項目</td></tr>';
  $$('#qtb tr.row').forEach(function(tr){tr.onclick=function(){var n=+tr.dataset.n;qo[n]=!qo[n];qdraw()}});
  $$('#qtb th').forEach(function(th){th.className=th.dataset.k===qk?(qd===1?'asc':'desc'):''})}
 $$('#qcards .card').forEach(function(c){c.onclick=function(){QF=c.dataset.s;qdraw()}});
 $$('#qtb th').forEach(function(th){th.onclick=function(){if(qk===th.dataset.k)qd=-qd;else{qk=th.dataset.k;qd=1}qdraw()}});
 qdraw();
 var vs=$('#verdict .vsub');if(vs){var s=document.createElement('span');s.textContent='需求單軟體 '+RQ.length+' 筆：不合格 '+(qc.FAIL||0)+(G.RQERR?'｜'+G.RQERR:'')+' ›';s.onclick=function(){show('p8');QF=qc.FAIL?'FAIL':'ALL';qdraw();window.scrollTo(0,0)};vs.appendChild(s)}
})();
var J=null;try{J=JSON.parse($('#scj').textContent)}catch(e){J=null}
if(!J||!J.sections){if($('#scnote'))$('#scnote').textContent='這次沒有主機概況資料。';return}
var S=J.sections;function D(k){return S[k]&&S[k].data?S[k].data:null}
function L(x){return x&&x.items?x.items:[]}
function TT(x){return x&&x.items&&x.total>x.items.length?'<p class="note">（共 '+x.total+' 筆，只列前 '+x.items.length+' 筆）</p>':''}
function mb(v){if(v==null)return '';return v>=1048576?(v/1048576).toFixed(1)+' TB':v>=1024?(v/1024).toFixed(1)+' GB':v+' MB'}
function ub(p){if(p==null)return '';var c=p>=90?' r':p>=80?' y':'';return '<div class="ub'+c+'"><div class="bb"><i style="width:'+Math.min(+p,100)+'%"></i></div><b>'+(+p)+'%</b></div>'}
function d2s(d){return d==null?'':new Date(d*86400000).toISOString().slice(0,10)}
var hw=D('hw')||{},os=D('os')||{},dk=D('disk')||{},nt=D('net')||{},cr=D('cron')||{},sw=D('sw')||{},sv=D('svc')||{},ac=D('acct')||{};
var AL=[];function al(tab,view,msg){AL.push({tab:tab,view:view,msg:msg})}
Object.keys(S).forEach(function(k){if(S[k].status!=='ok')al('!',null,'「'+k+'」收集不完整：'+(S[k].error||S[k].status))});
L(dk.fs).forEach(function(f){if(f.pct>=90)al('D','fs',f.mount+' 使用 '+f.pct+'%');if(f.ipct>=90)al('D','fs',f.mount+' inode 使用 '+f.ipct+'%')});
L(dk.fstab_unmounted).forEach(function(f){al('D','fstab','fstab 有寫但沒掛上：'+f.mount+'（'+f.src+'）')});
if(dk.multipath&&dk.multipath.failed>0)al('D','mp','多路徑有 '+dk.multipath.failed+' 條路徑失效');
L(dk.hba).forEach(function(h){if(h.state&&!/online/i.test(h.state))al('D','mp','HBA '+h.host+' 狀態 '+h.state)});
L(nt.ifaces).forEach(function(i){if(i.ipv4&&i.state&&i.state!=='up'&&i.state!=='unknown')al('N','if','網卡 '+i.name+' 有 IP 但狀態 '+i.state)});
(nt.bonds||[]).forEach(function(b){(b.slaves||[]).forEach(function(s){if(s.mii!=='up')al('N','bond','bonding '+b.name+' 成員 '+s.name+' MII '+s.mii)})});
L(sw.certs).forEach(function(c){if(c.days!=null&&c.days<30)al('W','cert','憑證'+(c.days<0?'已過期：':' '+c.days+' 天後到期：')+c.file)});
L(sv.failed).forEach(function(f){al('W','svc','服務失敗：'+f.unit)});
// sudoers 解析：User_List 可含「逗號＋空白」、User_Alias、%群組、#UID、ALL；指令段逐項看 NOPASSWD:/PASSWD: 標籤（標籤會延續到後面的指令）
var SUU={},SUG={},SUID={},SUALL=0,NOP=[],UALI={};
function sdCut(s){return s.replace(/(^|\s)#(?!\d).*$/,'').trim()}
L(ac.sudo).forEach(function(r){if(r.kind!=='alias')return;var m=sdCut(r.line||'').match(/^User_Alias\s+(.*)$/);if(!m)return;
 m[1].split(/\s*:\s*/).forEach(function(d){var e=d.indexOf('=');if(e<0)return;UALI[d.slice(0,e).trim()]=d.slice(e+1).split(',').map(function(x){return x.trim()}).filter(Boolean)})});
function sdExp(list,seen){var o=[];seen=seen||{};list.forEach(function(w){w=w.trim();if(!w||w.charAt(0)==='!')return;if(UALI[w]&&!seen[w]){seen[w]=1;o=o.concat(sdExp(UALI[w],seen))}else o.push(w)});return o}
function sdRule(ln){var s=sdCut(ln),e=s.indexOf('=');if(e<0)return null;var left=s.slice(0,e).replace(/\s*,\s*/g,',').trim().split(/\s+/);
 var who=left[0]||'',users=sdExp(who.split(',')),rhs=s.slice(e+1),np=false,nc=[];
 rhs.split(/,(?![^(]*\))/).forEach(function(c){c=c.trim().replace(/^\([^)]*\)\s*/,'');var t;while((t=c.match(/^([A-Z_]+):\s*/))){if(t[1]==='NOPASSWD')np=true;else if(t[1]==='PASSWD')np=false;c=c.slice(t[0].length)}
  c=c.trim();if(c&&np)nc.push(c)});
 return {who:who,users:users,nop:nc}}
L(ac.sudo).forEach(function(r){if(r.kind!=='rule')return;var ln=(r.line||'').trim(),p=sdRule(ln);if(!p)return;
 p.users.forEach(function(w){if(w==='ALL')SUALL=1;else if(w.charAt(0)==='%')SUG[w.replace(/^%:?/,'')]=1;else if(/^#\d+$/.test(w))SUID[+w.slice(1)]=1;else SUU[w]=1});
 if(p.nop.length)NOP.push({who:p.users.join(', ')||p.who,cmd:p.nop.join(', '),src:r.src,line:ln})});
if(NOP.length)al('A','nop','sudo 免密碼規則 '+NOP.length+' 條：'+NOP.map(function(x){return x.who}).filter(function(v,i,a){return a.indexOf(v)===i}).join('、'));
if(SUALL)al('A','sudo','有 sudo 規則的對象是 ALL（所有帳號都能 sudo），請看「sudo 設定（全部）」');
var PWNA=L(ac.users).length>0&&L(ac.users).every(function(u){return u.pw==null});   // shadow 整個讀不到
if(PWNA)al('A','user','讀不到 /etc/shadow：每個帳號的密碼狀態都看不到，帳號頁的「有密碼／空白密碼」判斷不完整');
function urisk(u){var r=[],gs=(u.groups||'').split(','),sd=SUALL||!!SUU[u.name]||!!SUID[u.uid]||gs.some(function(g){return g&&SUG[g]});
 if(u.uid===0&&u.name!=='root')r.push('UID 0');
 if(u.login)r.push(u.pw==='empty'?'可登入、空白密碼':u.pw==='locked'?'可登入（密碼鎖，可能用金鑰）':'可登入');
 else if(u.pw==='set')r.push('有密碼');
 else if(u.pw==='empty')r.push('空白密碼');
 else if(u.pw!=='locked'&&!PWNA)r.push('密碼狀態讀不到');
 if(sd)r.push('有 sudo');
 if(u.expire_day!=null&&ac.today_day!=null&&u.expire_day<=ac.today_day&&u.pw!=='locked')r.push('過期沒鎖');
 return r}
var UR=[],UQ=[];L(ac.users).forEach(function(u){u.risk=urisk(u).join('、');(u.risk?UR:UQ).push(u)});var uqOpen=false;
L(ac.users).forEach(function(u){if(u.pw==='empty')al('A','user',(u.login?'可登入帳號 ':'帳號 ')+u.name+' 是空白密碼');if(u.uid===0&&u.name!=='root')al('A','user','UID 0 的非 root 帳號：'+u.name)});
var TABS=[['H','硬體系統'],['D','磁碟儲存'],['N','網路防火牆'],['W','軟體服務'],['C','排程'],['A','帳號 sudo'],['!','注意事項']];
var VIEWS={H:[['hw','硬體與系統']],D:[['fs','檔案系統'],['blk','區塊裝置'],['lvm','LVM'],['netfs','NFS／CIFS'],['mp','多路徑／HBA'],['fstab','fstab 沒掛上']],
 N:[['if','網卡'],['bond','Bonding'],['lis','監聽埠'],['peer','連線對象'],['rt','路由／DNS'],['fw','防火牆']],
 W:[['ag','常用軟體'],['java','Java'],['cert','憑證'],['svc','服務']],C:[['cron','排程與熱度圖'],['timer','systemd timer'],['per','cron.daily 等']],
 A:[['user','有風險的帳號'],['nop','sudo 免密碼'],['sudo','sudo 設定（全部）']],'!':[['al','注意事項']]};
var tab='H',view='hw',ST={},hourSel=null,W='r-WARN';
function cntTab(t){return AL.filter(function(a){return a.tab===t}).length}
function tbl(id,cols,rows,pfx,det,rowCls){var s=ST[id]||(ST[id]={k:'n',d:1,o:{}});rows.forEach(function(r,i){if(r._n==null)r._n=i+1});
 var rs=rows.slice().sort(function(a,b){var x,y;if(s.k==='n'){x=a._n;y=b._n}else{x=a[s.k];y=b[s.k];if(typeof x!=='number'||typeof y!=='number'){x=x==null?'':String(x).toLowerCase();y=y==null?'':String(y).toLowerCase()}}return (x<y?-1:x>y?1:a._n-b._n)*s.d});
 var h='<div class="tw"><table data-t="'+id+'"><thead><tr><th data-k="n">編號</th>'+cols.map(function(c){return '<th data-k="'+c[0]+'">'+c[1]+'</th>'}).join('')+'</tr></thead><tbody>';
 rs.forEach(function(r){var cl=rowCls?rowCls(r):'';h+='<tr class="row'+(cl?' '+cl:'')+'" data-n="'+r._n+'"><td>'+pfx+('00'+r._n).slice(-3)+'</td>'+cols.map(function(c){return '<td>'+(c[2]?c[2](r):esc(r[c[0]]))+'</td>'}).join('')+'</tr>';
  if(det&&s.o[r._n])h+='<tr class="det"><td></td><td colspan="'+cols.length+'">'+det(r)+'</td></tr>'});
 h+=(rs.length?'':'<tr><td colspan="'+(cols.length+1)+'">沒有資料</td></tr>')+'</tbody></table></div>';return h}
function bindT(id){var s=ST[id],t=$('#scbody table[data-t="'+id+'"]');if(!t)return;
 $$('th',t).forEach(function(th){th.className=th.dataset.k===s.k?(s.d===1?'asc':'desc'):'';th.onclick=function(){if(s.k===th.dataset.k)s.d=-s.d;else{s.k=th.dataset.k;s.d=1}render()}});
 $$('tr.row',t).forEach(function(tr){tr.onclick=function(){if(view==='al'){var a=AL[+tr.dataset.n-1];if(a&&a.view)go(a.tab,a.view);return}var n=+tr.dataset.n;s.o[n]=!s.o[n];render()}})}
function hrs(sc){var w=(sc||'').trim().split(/\s+/);if(/^@/.test(w[0])){var m={'@hourly':'hf','@reboot':'boot','@daily':[0],'@midnight':[0],'@weekly':[0],'@monthly':[0],'@yearly':[0],'@annually':[0]};return m[w[0]]||'x'}
 if(w.length<5)return 'x';var h=w[1],mi=w[0];if(h==='*')return 'hf';var out={},ok=true;
 h.split(',').forEach(function(p){var st=1,m=p.match(/^(.*)\/(\d+)$/);if(m){p=m[1];st=+m[2]||1}var a,b;if(p==='*'){a=0;b=23}else if(/^\d+-\d+$/.test(p)){a=+p.split('-')[0];b=+p.split('-')[1]}else if(/^\d+$/.test(p)){a=+p;b=m?23:+p}else{ok=false;return}for(var x=a;x<=b&&x<24;x+=st)out[x]=1});
 if(!ok)return 'x';var r=Object.keys(out).map(Number);if(r.length>=24&&/^\*|\//.test(mi))return 'hf';return r.length?r:'x'}
var CE=L(cr.entries);CE.forEach(function(e,i){e._n=i+1;e._h=hrs(e.sched);e.kind=Array.isArray(e._h)?e._h.join(','):e._h==='hf'?'每小時以上':e._h==='boot'?'開機時':'看不懂'});
function viewHTML(){var h='';
 if(view==='hw'){var rows=[['CPU',hw.cpu_model],['CPU 數量',(hw.sockets||'?')+' 顆 × '+(hw.cores_per_socket||'?')+' 核 × '+(hw.threads_per_core||'?')+' 執行緒 ＝ '+(hw.cpus||'?')+' 個邏輯 CPU'],['記憶體','總共 '+mb(hw.mem_total_mb)+'，可用 '+mb(hw.mem_avail_mb)],['Swap','總共 '+mb(hw.swap_total_mb)+'，剩 '+mb(hw.swap_free_mb)],['虛擬化',(hw.virt==='none'?'實體機':hw.virt||'')+(hw.hypervisor?'（'+hw.hypervisor+'）':'')],['廠牌／型號／序號',[hw.vendor,hw.product,hw.serial].filter(Boolean).join('／')],
  ['作業系統',os.name],['核心',os.kernel],['開機時間（UTC）',os.boot_time],['已開機',os.uptime_days!=null?os.uptime_days+' 天':''],['SELinux',os.selinux],['最後一次更新套件（UTC）',os.last_patch],['已裝套件數',os.packages],['訂閱／Satellite',os.subscription],['時區',os.timezone],
  ['主機識別','machine-id '+(J.host.machine_id||'')+'；FQDN '+(J.host.fqdn||'')+'；IP '+(J.host.ips||'')],['收集時間',J.collected_at+'（UTC），花 '+J.duration_sec+' 秒；schema '+J.schema_version]].map(function(x){return {k:x[0],v:x[1]==null?'':String(x[1])}});
  h=tbl('hw',[['k','項目'],['v','值']],rows,'H')}
 else if(view==='fs')h=tbl('fs',[['mount','掛載點'],['dev','裝置'],['type','類型'],['size_mb','大小',function(r){return mb(r.size_mb)}],['used_mb','已用',function(r){return mb(r.used_mb)}],['avail_mb','可用',function(r){return mb(r.avail_mb)}],['pct','使用率',function(r){return ub(r.pct)}],['ipct','inode',function(r){return ub(r.ipct)}]],L(dk.fs),'DF',null,function(r){return r.pct>=90||r.ipct>=90?W:''})+TT(dk.fs);
 else if(view==='blk')h=tbl('blk',[['name','名稱'],['type','類型'],['size_mb','大小',function(r){return mb(r.size_mb)}],['fstype','檔案系統'],['mountpoint','掛載點'],['pkname','上層']],L(dk.blk),'DB')+TT(dk.blk);
 else if(view==='lvm')h='<h4>Volume Group</h4>'+tbl('vg',[['vg','VG'],['size_mb','大小',function(r){return mb(r.size_mb)}],['free_mb','剩餘',function(r){return mb(r.free_mb)}],['pvs','PV 數'],['lvs','LV 數']],L(dk.vg),'DV')+'<h4>Logical Volume</h4>'+tbl('lv',[['lv','LV'],['vg','VG'],['size_mb','大小',function(r){return mb(r.size_mb)}],['attr','屬性']],L(dk.lv),'DL');
 else if(view==='netfs')h=tbl('netfs',[['src','來源'],['mount','掛載點'],['type','類型'],['opts','選項（密碼已遮）']],L(dk.netfs),'DN');
 else if(view==='mp')h='<p>'+(dk.multipath?'多路徑：'+dk.multipath.devices+' 個裝置、'+dk.multipath.paths+' 條路徑、失效 <b>'+dk.multipath.failed+'</b> 條':'沒有安裝 multipath')+'</p>'+tbl('hba',[['host','HBA'],['wwpn','WWPN'],['state','狀態'],['speed','速度']],L(dk.hba),'DH',null,function(r){return r.state&&!/online/i.test(r.state)?W:''});
 else if(view==='fstab')h=tbl('fstab',[['mount','掛載點'],['src','來源'],['type','類型']],L(dk.fstab_unmounted),'DT',null,function(){return W});
 else if(view==='if')h=tbl('if',[['name','網卡'],['state','狀態'],['ipv4','IPv4'],['mac','MAC'],['speed_mbps','速度 Mbps'],['duplex','雙工'],['mtu','MTU'],['master','屬於'],['kind','種類'],['rx_err','收錯誤'],['tx_err','送錯誤'],['rx_drop','收丟棄'],['tx_drop','送丟棄']],L(nt.ifaces),'NI',null,function(r){return r.ipv4&&r.state!=='up'&&r.state!=='unknown'?W:''});
 else if(view==='bond'){var br=[];(nt.bonds||[]).forEach(function(b){(b.slaves||[]).forEach(function(s){br.push({bond:b.name,mode:b.mode,slave:s.name,mii:s.mii})});if(!(b.slaves||[]).length)br.push({bond:b.name,mode:b.mode,slave:'',mii:''})});
  h=tbl('bond',[['bond','Bond'],['mode','模式'],['slave','成員'],['mii','MII 狀態']],br,'NB',null,function(r){return r.mii&&r.mii!=='up'?W:''})}
 else if(view==='lis')h=tbl('lis',[['proto','協定'],['addr','位址'],['port','埠'],['proc','程式']],L(nt.listen),'NL')+TT(nt.listen);
 else if(view==='peer')h='<p class="note">當下已建立的 TCP 連線（不含本機 127.x），依「方向＋對象」彙總。in＝別台連進本機的服務埠；out＝本機連出去。只是這一刻的快照，偶發連線會漏。</p>'+tbl('peer',[['dir','方向'],['local_port','本機埠'],['remote','對方 IP'],['remote_port','對方埠'],['count','連線數']],L(nt.peers),'NP')+TT(nt.peers);
 else if(view==='rt')h='<h4>DNS</h4><p>nameserver：'+esc(((nt.dns||{}).nameservers||[]).join('、'))+'；search：'+esc((nt.dns||{}).search||'')+'</p><h4>路由</h4>'+tbl('rt',[['r','路由']],L(nt.routes).map(function(x){return {r:x}}),'NR');
 else if(view==='fw'){var f=nt.firewall||{};h=tbl('fw',[['k','項目'],['v','值']],[{k:'firewalld',v:f.firewalld||'沒有'},{k:'預設 zone',v:f.zone||''},{k:'nftables 規則數（約）',v:f.nft_rules==null?'沒有 nft':String(f.nft_rules)},{k:'iptables -A 規則數',v:f.iptables_rules==null?'沒有 iptables':String(f.iptables_rules)},{k:'iptables 預設政策',v:f.iptables_policy||''}],'NF')+(f.list_all?'<h4>firewall-cmd --list-all</h4><pre>'+esc(f.list_all)+'</pre>':'')}
 else if(view==='ag')h=tbl('ag',[['name','軟體'],['installed','已安裝套件與版本',function(r){return esc(r.installed||'沒有')}],['running','程序',function(r){return r.running==null?'（不看）':r.running?'執行中':'沒在跑'}]],(sw.agents||[]),'WA',null,function(r){return r.installed&&r.running===false?W:''})+'<p class="note">Python：'+esc(sw.python||'沒有')+'。清單可在 golive_site.conf 的 SC_AGENTS 增減。</p>';
 else if(view==='java')h='<p>JAVA_HOME（系統設定檔）：'+esc(sw.java_home||'沒有設定')+'</p>'+tbl('java',[['path','java 執行檔'],['home','Java 目錄'],['version','版本'],['cacerts','cacerts 位置']],(sw.java||[]),'WJ')+'<p class="note">只找常見路徑（/usr/lib/jvm、/usr/java、/opt、/app*、/u01），不全碟掃。</p>';
 else if(view==='cert')h='<h4>系統 CA 信任庫</h4>'+tbl('cab',[['path','檔案'],['count','憑證數']],L(sw.ca_bundles),'WB')+'<h4>自訂 CA 與服務憑證</h4>'+tbl('cert',[['kind','來源',function(r){return esc({anchor:'自訂 CA',server:'憑證目錄',web:'Web 設定引用'}[r.kind]||r.kind)}],['file','檔案'],['subject','主旨'],['not_after','到期（UTC）'],['days','剩幾天']],L(sw.certs),'WC',null,function(r){return r.days!=null&&r.days<30?W:''});
 else if(view==='svc')h='<h4>失敗的服務</h4>'+tbl('failed',[['unit','服務'],['desc','說明']],L(sv.failed),'WF',null,function(){return W})+'<h4>執行中（'+((sv.running||{}).total||0)+'）與開機啟動（'+((sv.enabled||{}).total||0)+'）</h4>'+tbl('svcl',[['u','服務'],['run','執行中'],['en','開機啟動']],SVL,'WS');
 else if(view==='cron'){var hc=[],i;for(i=0;i<24;i++)hc[i]=0;var hf=0,ot=0;CE.forEach(function(e){if(Array.isArray(e._h))e._h.forEach(function(x){hc[x]++});else if(e._h==='hf')hf++;else ot++});var mx=Math.max.apply(null,hc.concat([1]));
  h='<p class="hlab">24 小時排程熱度（只算有指定小時的排程；點格子篩出那個小時會跑的）。每小時以上的高頻排程 <b>'+hf+'</b> 筆、開機時／看不懂的 '+ot+' 筆不畫進格子；沒算星期與日期限制。</p><div class="heat">'+hc.map(function(c,i){var a=c/mx;return '<div data-h="'+i+'" class="'+(hourSel===i?'on':'')+'" style="background:rgba(12,107,55,'+(c?0.12+a*0.8:0).toFixed(2)+');color:'+(a>0.55?'#fff':'#1f2d27')+'"><b>'+c+'</b>'+i+' 時</div>'}).join('')+'</div>'+(hourSel!=null?'<p><button class="chip" id="hclr">只看 '+hourSel+' 時 ✕</button></p>':'');
  var rows=CE.filter(function(e){return hourSel==null||(Array.isArray(e._h)&&e._h.indexOf(hourSel)>=0)});
  h+=tbl('cron',[['user','帳號'],['sched','時間設定'],['kind','會在哪幾點跑'],['cmd','指令（密碼已遮）',function(r){return esc((r.cmd||'').length>90?r.cmd.slice(0,90)+'…':r.cmd)}],['src','來源']],rows,'C',function(r){return '<pre>'+esc(r.src+'\n'+r.sched+'  '+r.cmd)+'</pre>'})+TT(cr.entries)}
 else if(view==='timer')h=tbl('timer',[['timer','Timer'],['unit','觸發'],['calendar','時間設定'],['next','下次'],['last','上次']],L(cr.timers),'CT');
 else if(view==='per')h=tbl('per',[['period','週期'],['name','腳本']],L(cr.periodic),'CP');
 else if(view==='user')h=tbl('user',[['name','帳號'],['uid','UID'],['gid','GID'],['groups','群組'],['shell','Shell'],['login','可登入',function(r){return r.login?'是':''}],['pw','密碼',function(r){return {set:'有設',locked:'鎖定／無',empty:'<span class="tag">空白</span>'}[r.pw]||'讀不到'}],['pw_max','密碼最長天數'],['pw_lastchg_day','上次改密碼',function(r){return d2s(r.pw_lastchg_day)}],['expire_day','帳號到期',function(r){return d2s(r.expire_day)}],['last_login','最後登入'],['risk','為什麼列出',function(r){return r.risk.split('、').map(function(x){return '<span class="tag">'+esc(x)+'</span>'}).join('')}]],UR,'AU',null,function(r){return r.pw==='empty'||(r.uid===0&&r.name!=='root')||/過期沒鎖|讀不到/.test(r.risk)?W:''})
  +'<p class="note">只列有風險的帳號：可登入（有登入 shell）、有密碼、有 sudo（含群組）、UID 0、過期沒鎖。直接讀本機 /etc/passwd、group、shadow（不查 AD／LDAP，不輸出密碼雜湊）。</p>'
  +(UQ.length?'<p><button class="chip" id="uqtg">'+(uqOpen?'收起 ':'')+'其他系統帳號 '+UQ.length+' 個：'+(PWNA?'都不能登入、沒 sudo、密碼狀態讀不到':'都不能登入、沒密碼、沒 sudo')+'（'+esc(UQ.slice(0,6).map(function(u){return u.name}).join('、'))+(UQ.length>6?'…':'')+'）'+(uqOpen?'':' ›')+'</button></p>'+(uqOpen?tbl('uq',[['name','帳號'],['uid','UID'],['shell','Shell']],UQ,'AQ'):''):'');
 else if(view==='nop')h=NOP.length?tbl('nop',[['who','帳號／群組（% 開頭＝群組）'],['cmd','免密碼可執行的指令'],['src','檔案'],['line','原文']],NOP,'AN',null,function(r){return /(^|[\s,])ALL([\s,]|$)/.test(r.cmd)?W:''})+'<p class="note">sudoers 裡寫 NOPASSWD 的規則：這些帳號執行右邊的指令不用再打密碼。指令是 ALL（全部）的標黃。只提醒不判對錯。</p>':'<p>沒有 sudo 免密碼規則。</p>';
 else if(view==='sudo')h=tbl('sudo',[['src','檔案'],['kind','類型',function(r){return esc({rule:'授權',defaults:'Defaults',alias:'別名',include:'引入'}[r.kind]||r.kind)}],['line','設定內容'],['flag','注意',function(r){return r.flag?r.flag.split(' ').map(function(x){return '<span class="tag">'+esc(x)+'</span>'}).join(''):''}]],L(ac.sudo),'AS',null,function(r){return r.flag?W:''})+'<p class="note">逐行列出 /etc/sudoers 與 sudoers.d；NOPASSWD（免密碼）與 ALL（全部指令）標黃，只提醒不判對錯。</p>';
 else if(view==='al')h=AL.length?'<p class="note">點一列跳到那一項。</p>'+tbl('al',[['tab','分頁',function(r){var t=TABS.filter(function(x){return x[0]===r.tab})[0];return t?esc(t[1]):''}],['msg','注意什麼']],AL,'!',null,function(){return W}):'<p>沒有需要注意的項目。</p>';
 return h}
var SVL=(function(){var m={},o=[];L(sv.running).forEach(function(u){m[u]={u:u,run:'是',en:''}});L(sv.enabled).forEach(function(u){(m[u]||(m[u]={u:u,run:'',en:''})).en='是'});Object.keys(m).sort().forEach(function(k){o.push(m[k])});return o})();
function render(){
 $('#scsub').innerHTML=TABS.map(function(t){var c=t[0]==='!'?AL.length:cntTab(t[0]);return '<button data-t="'+t[0]+'" class="'+(tab===t[0]?'on':'')+'">'+(t[0]==='!'?'':t[0]+' ')+t[1]+(c?'<span class="bd">'+c+'</span>':'')+'</button>'}).join('');
 $('#scview').innerHTML=VIEWS[tab].length>1?VIEWS[tab].map(function(v){var c=AL.filter(function(a){return a.tab===tab&&a.view===v[0]}).length;return '<button data-v="'+v[0]+'" class="'+(view===v[0]?'on':'')+'">'+v[1]+(c?' ⚠'+c:'')+'</button>'}).join(''):'';
 $('#scbody').innerHTML=viewHTML();
 $$('#scsub button').forEach(function(b){b.onclick=function(){go(b.dataset.t)}});
 $$('#scview button').forEach(function(b){b.onclick=function(){view=b.dataset.v;render()}});
 Object.keys(ST).forEach(bindT);
 $$('#scbody .heat div').forEach(function(d){d.onclick=function(){var x=+d.dataset.h;hourSel=hourSel===x?null:x;render()}});
 if($('#hclr'))$('#hclr').onclick=function(){hourSel=null;render()};
 if($('#uqtg'))$('#uqtg').onclick=function(){uqOpen=!uqOpen;render()};
 $$('#sccards .card').forEach(function(c){c.classList.toggle('on',c.dataset.t===tab)})}
function go(t,v){tab=t;view=v||VIEWS[t][0][0];render()}
var maxfs=L(dk.fs).reduce(function(m,f){return (f.pct||0)>m.pct?f:m},{pct:-1,mount:''});
var cards=[['!','注意事項',AL.length+' 項',AL.length?'WARN':'PASS'],['H','CPU／記憶體',(hw.cpus||'?')+' CPU／'+mb(hw.mem_total_mb),'INFO'],['D','磁碟最滿'+(maxfs.mount?'（'+maxfs.mount+'）':''),maxfs.pct>=0?maxfs.pct+'%':'—',maxfs.pct>=90?'WARN':'PASS'],['N','網卡／監聽埠',L(nt.ifaces).length+'／'+((nt.listen||{}).total||0),'INFO'],['C','排程',((cr.entries||{}).total||0)+' 筆','INFO'],['A','有風險的帳號',UR.length+' 個','INFO']];
$('#sccards').innerHTML=cards.map(function(c){return '<div class="card" data-t="'+c[0]+'" data-s="'+c[3]+'"><div class="n" style="font-size:24px">'+esc(c[2])+'</div><div class="t">'+esc(c[1])+' ›</div></div>'}).join('');
$$('#sccards .card').forEach(function(c){c.onclick=function(){go(c.dataset.t)}});
$('#scnote').innerHTML='主機 <b>'+esc(J.host.hostname)+'</b>｜'+esc(os.name||'')+'｜收集 '+esc(J.collected_at)+'（UTC）花 '+esc(J.duration_sec)+' 秒'+(J.host.site?'｜機房 '+esc(J.host.site)+(J.host.zone?'（'+(J.host.zone==='UAT'?'測試':'正式')+'網段）':''):'');
go(AL.length?'!':'H');
var vs=$('#verdict .vsub');if(vs&&$('nav button[data-p="p1"]')){var s=document.createElement('span');s.textContent='主機概況注意 '+AL.length+' 項（不影響上線裁定） ›';s.onclick=function(){show('p7');go('!');window.scrollTo(0,0)};vs.appendChild(s)}
})();
</script>
H3
}
tkt_html() { if [[ -n $TICKET ]]; then echo "<div class=\"tkt ok\">工單號：$(h_esc "$TICKET")（正式報告）</div>"; else echo "<div class=\"tkt test\">★ 測試報告（非正式，不可當上線證明）｜備註：$(h_esc "$TEST_NOTE")</div>"; fi; }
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
#sccards,#qcards{grid-template-columns:repeat(6,minmax(0,1fr))}#sccards .card.on,#qcards .card.on{outline:3px solid #0C6B37}
.subnav{display:flex;gap:8px;flex-wrap:wrap;margin:6px 0 4px}.subnav button{border:0;border-radius:10px;padding:8px 14px;background:#fff;box-shadow:0 1px 6px rgba(0,0,0,.08);font-weight:bold;cursor:pointer;font-family:inherit;font-size:14px}
.subnav button.on{background:#0C6B37;color:#fff}.subnav button .bd{display:inline-block;background:#F59E0B;color:#3b2500;border-radius:999px;padding:0 7px;margin-left:6px;font-size:12px}
.chips{display:flex;gap:6px;flex-wrap:wrap;margin:6px 0 10px}.chips button{border:1px solid #b8c7bd;background:#fff;border-radius:999px;padding:4px 12px;cursor:pointer;font-family:inherit;font-size:13px}
.chips button.on{background:#1f2d27;color:#fff;border-color:#1f2d27}
.ub{display:flex;align-items:center;gap:6px}.ub .bb{flex:1;height:10px;border-radius:5px;background:#e6ece8;overflow:hidden;min-width:60px}.ub .bb i{display:block;height:100%;background:#0C6B37}
.ub.y .bb i{background:#F59E0B}.ub.r .bb i{background:#B45309}
.heat{display:grid;grid-template-columns:repeat(24,minmax(0,1fr));gap:3px;margin:8px 0 4px}.heat div{border-radius:6px;padding:6px 0;text-align:center;font-size:12px;cursor:pointer;border:1px solid #e2e8f0}
.heat div b{display:block;font-size:14px}.heat div.on{outline:3px solid #0C6B37}.hlab{font-size:12.5px;color:#475569}
.kvn{color:#64748B;font-size:12px}.tag{display:inline-block;border-radius:6px;padding:0 6px;margin:1px 2px;font-size:12px;font-weight:bold;background:#FEF3C7;color:#78350F}
@media (max-width:980px){#sccards,#qcards{grid-template-columns:repeat(3,minmax(0,1fr))!important}.heat{grid-template-columns:repeat(12,minmax(0,1fr))}}
.tkt{padding:9px 28px;font-size:15px;font-weight:700;border-bottom:1px solid #d9e2dc}.tkt.ok{background:#E8F5EC;color:#0C6B37}.tkt.test{background:#FFF4E5;color:#9A3412;font-size:18px}
</style>
H1
    echo "<title>$( [[ -n ${SC_ONLY:-} ]] && echo 主機概況 || echo 上線前檢查報告) $(h_esc "$HOST") $(h_esc "$DATE")</title></head><body>"
    if [[ -n ${SC_ONLY:-} ]]; then
        echo "<header><h1>伺服器主機概況</h1><div class=\"sub\">Site Check：硬體、磁碟、網路、軟體、排程、帳號（只讀收集，不判上線）｜檢查工具 v$GL_VER</div></header>"; tkt_html
        echo '<nav><button data-p="p7" class="on">主機概況</button></nav><main>'
        echo '<section id="p1" class="panel" data-title="1 結論"><div class="info">'
    else
        echo "<header><h1>伺服器上線前檢查報告</h1><div class=\"sub\">依公司伺服器上線前檢查表（Linux 欄）＋新機安裝 SOP｜檢查工具 v$GL_VER</div></header>"; tkt_html
        echo "<nav><button data-p=\"p1\" class=\"on\">1 結論</button><button data-p=\"p2\">2 勾選表</button><button data-p=\"p3\">3 修正建議</button><button data-p=\"p4\">4 指令紀錄</button><button data-p=\"p5\">5 SOP STEP 01～21</button><button data-p=\"p6\">6 FCB 強化</button><button data-p=\"p7\">7 主機概況</button>$( [[ -n $REQ_FILE ]] && echo '<button data-p="p8">8 需求單軟體</button>')</nav><main>"
        echo '<section id="p1" class="panel on" data-title="1 結論"><div class="info">'
    fi
    echo "<div><b>主機名</b>$(h_esc "$HOST")</div><div><b>IP</b>$(h_esc "${ip_now:--}")</div><div><b>機房</b>$(h_esc "${SITE_NAME:-未知（新網段請問網路組）}")</div>"
    echo "<div><b>環境</b>$( [[ $GOLIVE_ENV == UAT ]] && echo 測試（UAT） || echo 正式（PROD） )</div><div><b>OS</b>$(h_esc "$OS_NAME")</div><div><b>檢查時間</b>$(date '+%F %T')</div><div><b>執行帳號</b>$(h_esc "${SUDO_USER:-root}")</div></div>"
    if (( ${#A_NOTES[@]} )); then echo '<div style="border:3px solid #c0392b;background:#fdecea;padding:10px 14px;margin:10px 0;border-radius:8px"><b>選單 A 沒做到的項目（要人工補）</b><ol style="margin:6px 0 0 20px">'
        local x; for x in "${A_NOTES[@]}"; do echo "<li>$(h_esc "$x")</li>"; done; echo '</ol></div>'; fi
    echo '<div id="verdict"></div><div class="cards" id="cards"></div>'
    echo '<h3>要處理的項目（FAIL／WARN）　<a href="#" id="seeall" style="font-size:14px;font-weight:normal">看全部檢查項目 →</a></h3><ol class="list" id="todo"></ol>'
    echo '<p class="note">修正方法見「修正建議」分頁與 SOP；修完重跑一次，全部 PASS 或 N/A 後將本報告附於上線申請單送簽。INFO 為僅收集或需人工確認之項目。</p>'
    if [[ -s ${FIXLOG:-} ]]; then echo '<h3>本次自動設定紀錄（上面的結果是設定後再檢查的）</h3><pre style="white-space:pre-wrap;background:#f7f9f8;color:#1a1a1a;padding:12px 14px;border:1px solid #cfd8d3;border-left:4px solid #0f8a48;font-family:Microsoft JhengHei,PingFang TC,sans-serif;font-size:15px;line-height:1.8">'; h_esc "$(cat "$FIXLOG")"; echo '</pre>'; fi
    echo '<div class="sign"><div>檢查人：</div><div>日期：</div><div>主管簽核：</div><div>日期：</div></div></section>'
    echo '<section id="p2" class="panel" data-title="2 勾選表"><div class="filters" id="flt"></div><div class="tw"><table id="tb"><thead><tr><th data-k="n">#</th><th data-k="id">項次</th><th data-k="cat">檢查表區</th><th data-k="desc">檢查項目</th><th data-k="st">結果</th><th data-k="val">現行值</th><th data-k="exp">合格標準</th></tr></thead><tbody></tbody></table></div><p class="note">點欄位標題排序（再點反向）；點任一列展開該項的檢查指令與輸出。# 為固定編號，排序後不變。項次與公司檢查表相同（1 基本設定…7 其他）；「補充」為檢查表外的 SOP 項目。</p></section>'
    echo '<section id="p3" class="panel" data-title="3 修正建議"><div id="fixes"></div><p class="note">以下僅為建議（用 -F／選單 A 執行時，白名單項目已自動設定，紀錄見「結論」頁）。逐條確認不影響 AP、先備份設定檔再執行。</p></section>'
    echo '<section id="p4" class="panel" data-title="4 指令紀錄"><p class="note">檢查時實際執行的指令與輸出（SNMP community 已遮罩）。</p><pre id="rawshow"></pre></section>'
    echo "<section id=\"p5\" class=\"panel\" data-title=\"5 SOP STEP 01～21\"><p class=\"note\">逐步對照主機組「[SOP]新機安裝步驟」，證明這台每一步有沒有做到。SOP 原 23 步拿掉不檢查的 2 步（04 掛載光碟、13 GRUB），其餘連續編成 01～21，括號是 SOP 原步驟號。本機環境：<b>$( [[ $GOLIVE_ENV == UAT ]] && echo '測試機（UAT）→ 看「測試機要求」欄' || echo '正式機（PROD）→ 看「正式機要求」欄' )</b>。有對應檢查表項次的直接引用該項結果；檢查表沒有、SOP 有明確值的另外驗（不算進檢查表統計）。密碼不比對明文。</p>"
    echo '<div class="cards" id="scards"></div><div class="tw"><table id="stb"><thead><tr><th data-k="n">編號</th><th data-k="step">STEP</th><th data-k="do">SOP 要做什麼</th><th data-k="prod" class="c-prod">正式機要求</th><th data-k="uat" class="c-uat">測試機要求</th><th data-k="ref">對應檢查表</th><th data-k="st">結果</th><th data-k="val">本機情況</th></tr></thead><tbody></tbody></table></div><p class="note">點卡片篩選；點欄位標題排序（再點反向）；點任一列展開本機證據（指令與輸出）。編號 S01～S23 固定不變。「未跑」＝對應的檢查區這次沒勾選。</p></section>'
    echo '<section id="p6" class="panel" data-title="6 FCB 強化"><p class="note" id="fnote"></p><div class="cards" id="fcards"></div><div class="tw"><table id="ftb"><thead><tr><th data-k="n">編號</th><th data-k="id">FCB 項次</th><th data-k="cat">類別</th><th data-k="name">項目</th><th data-k="st">結果</th><th data-k="note">說明／例外</th></tr></thead><tbody></tbody></table></div><p class="note">點卡片篩選；點欄位標題排序（再點反向）；點任一列展開「① 怎麼檢查 ② 怎麼變更 ③ 怎麼驗證」。編號 F001 起依 FCB 報告順序，固定不變。例外：核准前一律算不合格；核准寫在 golive_site.conf 的 FCB_EXC_APPROVED（主機、OS 版本、簽核單號、核准人、到期日），且要通過本工具的另外驗證。</p></section>'
    echo "<section id=\"p7\" class=\"panel$( [[ -n ${SC_ONLY:-} ]] && echo ' on')\" data-title=\"7 主機概況\"><p class=\"note\" id=\"scnote\"></p><div class=\"cards\" id=\"sccards\"></div><div class=\"subnav\" id=\"scsub\"></div><div class=\"chips\" id=\"scview\"></div><div id=\"scbody\"></div><p class=\"note\">主機概況只是盤點資訊，<b>不影響上線裁定</b>；黃色＝建議注意（磁碟或 inode ≥90%、憑證 30 天內到期、服務失敗、多路徑失效、fstab 沒掛上、sudo 免密碼、可登入帳號沒密碼…）。點卡片或分頁切換；點欄位標題排序（再點反向）；點列展開明細。編號依收集順序固定不變。</p></section>"
    if [[ -n $REQ_FILE ]]; then
        echo "<section id=\"p8\" class=\"panel\" data-title=\"8 需求單軟體\"><p class=\"note\">需求單 <b>$(h_esc "$REQ_ID")</b>（清單檔 $(h_esc "$REQ_FILE")）指定的軟體。缺裝或版本不足＝不合格，會讓結論變「不可上線」。不算進檢查表統計。$( [[ -n $REQ_ERR ]] && echo "<br><b style=\"color:#C62828\">$(h_esc "$REQ_ERR")</b>")</p><div class=\"cards\" id=\"qcards\"></div><div class=\"tw\"><table id=\"qtb\"><thead><tr><th data-k=\"n\">編號</th><th data-k=\"spec\">需求單寫的</th><th data-k=\"exp\">要求</th><th data-k=\"st\">結果</th><th data-k=\"val\">本機情況</th></tr></thead><tbody></tbody></table></div><p class=\"note\">點卡片篩選；點欄位標題排序；點列展開指令輸出與建議。編號 R01 起依清單檔順序。本工具不自動安裝。</p></section>"
    fi
    echo '</main>'
    echo "<table id=\"reqd\" data-err=\"$(h_esc "$REQ_ERR")\" data-on=\"$( [[ -n $REQ_FILE ]] && echo 1)\">"
    for i in "${!Q_SPEC[@]}"; do
        hv _h1 "${Q_SPEC[$i]}"; hv _h2 "${Q_EXP[$i]}"; hv _h3 "${Q_ST[$i]}"; hv _h4 "${Q_VAL[$i]}"; hv _h5 "${Q_FIX[$i]}"; hv _h6 "${Q_EV[$i]}"
        echo "<tr><td>$_h1</td><td>$_h2</td><td>$_h3</td><td>$_h4</td><td>$_h5</td><td>$_h6</td></tr>"
    done
    echo '</table>'
    echo '<script type="application/json" id="scj">'; printf '%s\n' "${SC_JSON:-null}"; echo '</script>'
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
var RQ=$$('#reqd tr').map(function(tr,i){var c=$$('td',tr).map(function(td){return td.textContent});return {n:i+1,spec:c[0],exp:c[1],st:c[2],val:c[3],fix:c[4],ev:c[5]}}),RQON=$('#reqd').getAttribute('data-on')==='1',RQERR=$('#reqd').getAttribute('data-err')||'';
var qc={ALL:RQ.length,FAIL:0,WARN:0,PASS:0};RQ.forEach(function(r){qc[r.st]=(qc[r.st]||0)+1});
var bad=cnt.FAIL+sc.FAIL+qc.FAIL,warn=cnt.WARN+sc.WARN+sc.NOTRUN+qc.WARN+(RQON&&RQERR?1:0),lv=bad?'ng':warn?'warn':'ok';
$('#verdict').innerHTML='<div class="verdict v-'+lv+'"><div class="vbig">'+(bad?'不可上線':warn?'需確認後上線':'可以上線')+'</div><div class="vsub"><span data-go="chk">檢查表：FAIL '+cnt.FAIL+'｜WARN '+cnt.WARN+'｜待人工確認 '+cnt.INFO+' ›</span><span data-go="sop">SOP 21 步：FAIL '+sc.FAIL+'｜WARN '+sc.WARN+(sc.NOTRUN?'｜未跑 '+sc.NOTRUN:'')+' ›</span></div></div>';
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
dash.innerHTML='<div class="tile"><h3>整體結果</h3>'+donut+dnote+'</div><div class="tile"><h3>各檢查區（點色塊看明細，點區名看整區）</h3><div class="bars">'+bars+'</div>'+(S.length?'<h3 class="sgh">SOP 新機安裝 STEP 01～21（點格子看該步證據）</h3><div class="sopgrid">'+sg+'</div><div class="sleg">'+['FAIL','WARN','NOTRUN','PASS','INFO','NA'].filter(function(k){return sc[k]}).map(function(k){return '<span><i style="background:'+COL[k]+';color:'+(TXT[k]||'#fff')+'">'+SYM[k]+'</i>'+LAB2[k]+' '+sc[k]+'</span>'}).join('')+'</div>':'')+'</div>';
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
window.GL={$:$,$$:$$,esc:esc,show:show,RQ:RQ,qc:qc,RQON:RQON,RQERR:RQERR};
})();
</script>
H2
    sc_html_js
    echo '</body></html>'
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
    local _no; printf -v _no %02d $(( ${#S_STEP[@]} + 1 ))   # v1.6.14：拿掉不檢查的步驟後連續編號，SOP 原步驟號放說明後
    S_STEP+=("$_no"); S_DO+=("$2$([[ $_no != "$1" ]] && echo "（SOP 原 STEP $1）")"); S_PROD+=("$3"); S_UAT+=("$4"); S_REF+=("$refs"); S_ST+=("$fin")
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
    HOSTS_FIX=""
    if [[ -n $hip ]]; then st=PASS; val="/etc/hosts 有：${hip% } $hn_s $hn_f"
    else
        local hfip; hfip=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<NF;i++) if($i=="src"){print $(i+1); exit}}')
        [[ -n $hfip && " $ips " == *" $hfip "* ]] || hfip=${ips%% *}
        st=WARN; val="/etc/hosts 沒有「$hfip $hn_s $hn_f」這一筆（不擋上線；-F／選單 A 會自動補）"
        if [[ -n $hfip && -n $hn_s && $hn_s != localhost* ]]; then   # -F 用：只在檔尾補一行，不改別人的行
            local hl="$hfip	$hn_s"; [[ ${hn_f,,} != "${hn_s,,}" ]] && hl+=" $hn_f"
            printf -v HOSTS_FIX '{ [ -z "$(tail -c1 /etc/hosts)" ] || echo; echo %q; } >> /etc/hosts' "$hl"
            HOSTS_LINE=$hl
        fi
    fi
    sop_add 01 "設定主機名稱（hostnamectl --static）；/etc/hosts 加一筆「IP 主機名 主機名.網域」" "設成規劃的主機名；/etc/hosts 有本機 IP＋短名＋完整名" "$same" "1.2" \
        "$st" "$val" "$(sop_run "hostnamectl --static" "timeout 5 hostname -f" "ip -4 -br addr" "grep -v '^\s*#' /etc/hosts")"
    sop_add 02 "網路確認；設定 root、系統帳號密碼" "root、系統帳號都有密碼" "$same" "1.5" \
        "$(x=$(passwd -S "$SYS_ACCOUNT" 2>/dev/null | awk '{print $2}'); [[ $x == P || $x == PS ]] && echo PASS || echo FAIL)" \
        "系統帳號密碼狀態：$(x=$(passwd -S "$SYS_ACCOUNT" 2>/dev/null | awk '{print $2}'); echo "${x:-沒有此帳號}")" \
        "$(sop_run "passwd -S root" "passwd -S ${SYS_ACCOUNT@Q}")"
    sop_add 03 "SSH 設定（sshd_config）" "停用弱加密（SOP 未寫改哪一行，以檢查表 3.1 為準）" "$same" "3.1"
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
    hist_ge() { sed -nE "s/^\s*(export\s+)?$1=[\"']?([0-9]+).*/\2/p" <<<"$x" | awk -v n="$2" '$1>=n{ok=1} END{exit !ok}'; }
    hist_ge HISTSIZE 5000 || m+="HISTSIZE≥5000 "
    hist_ge HISTFILESIZE 5000 || m+="HISTFILESIZE≥5000 "
    grep -Eq '^\s*(export\s+)?HISTTIMEFORMAT=' <<<"$x" || m+="HISTTIMEFORMAT "
    sop_add 20 "指令歷史（HISTSIZE、HISTFILESIZE≥5000、HISTTIMEFORMAT）" "三個都設" "$same" "2.2:指令歷史" \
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
    { echo; echo "==================== SOP STEP 01～21 對照（環境：$( [[ $GOLIVE_ENV == UAT ]] && echo 測試機，看「測試機要求」 || echo 正式機，看「正式機要求」 )）===================="
      for i in "${!S_STEP[@]}"; do
          printf "\n##S%s %s\n結果：%s｜對應檢查表：%s\n正式機：%s\n測試機：%s\n本機：%s\n" "${S_STEP[$i]}" "${S_DO[$i]}" "${S_ST[$i]}" "$(sed -E 's/:[^ ]*//g' <<<"${S_REF[$i]:-檢查表沒有}")" "${S_PROD[$i]}" "${S_UAT[$i]}" "${S_VAL[$i]}"
          [[ -n ${S_EV[$i]} ]] && echo "${S_EV[$i]}"
      done; } >> "$RPT"
    for i in "${!S_ST[@]}"; do case ${S_ST[$i]} in FAIL) ((c_f++));; WARN) ((c_w++));; PASS) ((c_p++));; esac; done
    echo; echo -e "${BG_Y} SOP STEP 01～21 對照 ${C_0}  ${C_G}PASS $c_p${C_0}  ${C_R}FAIL $c_f${C_0}  ${C_Y}WARN $c_w${C_0}（明細見 HTML「SOP STEP 01～21」分頁）"
    for i in "${!S_ST[@]}"; do
        [[ ${S_ST[$i]} == FAIL || ${S_ST[$i]} == WARN ]] && printf "  STEP %s %-5s %s：%s\n" "${S_STEP[$i]}" "${S_ST[$i]}" "${S_DO[$i]}" "${S_VAL[$i]}"
    done
}

# ============================================================
# Site Check 主機概況收集器（v1.6.8）→ 一份 JSON（schema_version 1）
#   同一份 JSON：①嵌入 HTML 第 7 頁 ②-s 單獨產出 ③--sitecheck-json 印到 stdout（給 Ansible／WEBITv3）④v1.7 基準快照與多台彙總
#   原則：只讀；每個指令 timeout＋低優先；df 只看本機檔案系統（stale NFS 不卡）；帳號直接讀 /etc/passwd、group、shadow（不打 AD、不輸出密碼雜湊）
#   清單一律 {"total":總筆數,"items":[前 N 筆]}；每段 {"status":"ok|partial|error","error":…,"data":…}；容量 MiB、時間 ISO-8601
#   排程指令、掛載選項、程式參數裡疑似密碼先遮再存（sc_mask）
# ============================================================
SC_SCHEMA=1
SC_TMO=10
SC_AGENTS_DEFAULT=(
    "Nagios NRPE|nrpe nagios-nrpe-server|nrpe"
    "SNMP|net-snmp snmpd|snmpd"
    "防毒／EDR|ds_agent TmCCSF|${AV_PROC_REGEX:-ds_agent}"
    "Zabbix agent|zabbix-agent zabbix-agent2|zabbix_agent"
    "備份 NetBackup|VRTSnbclt|bpcd|vnetd"
    "備份 Commvault|commvault|cvd|cvlaunchd"
    "備份 Veeam|veeam|veeamservice"
    "Apache httpd|httpd apache2|httpd|apache2"
    "Nginx|nginx|nginx"
    "Tomcat|tomcat tomcat9 tomcat10|catalina"
    "Oracle client／DB|oracle-instantclient-basic|ora_pmon|tnslsnr"
    "Splunk forwarder|splunkforwarder|splunkd"
    "Ansible 帳號用 Python|python3|"
)
declare -p SC_AGENTS &>/dev/null || SC_AGENTS=("${SC_AGENTS_DEFAULT[@]}")   # golive_site.conf 可整組覆寫：「名稱|套件(空白分隔)|程序 regex」
SC_IONICE=""; command -v ionice >/dev/null && SC_IONICE="ionice -c3"
sct() {   # 低優先＋逾時；逾時的指令記到 SC_TOF（該段 status 變 partial）
    local rc; LC_ALL=C timeout "$SC_TMO" nice -n 19 $SC_IONICE "$@" 2>/dev/null; rc=$?
    (( rc == 124 )) && echo "$1" >> "$SC_TOF"; return $rc
}
sc_mask() {   # 疑似密碼遮罩（排程指令、fstab/mount 選項、程式參數共用）
    sed -E 's/((pass(word|wd)?|pwd|token|secret|api_?key|community|credentials?)[[:space:]]*[=:][[:space:]]*)[^[:space:],;&"'"'"']+/\1****/Ig; s#(://[^:/@[:space:]]+:)[^@[:space:]]+@#\1****@#g; s/(--password[= ])[^[:space:]]+/\1****/Ig'
}
js() {   # bash 字串 → JSON 字串（< > & 也跳脫，可安全嵌入 HTML）；bash 5.2 的 & 陷阱：替換字串一律用變數
    local s=$1 b='\\' q='\"' t='\t' n='\n' lt='\u003c' gt='\u003e' am='\u0026'
    s=${s//\\/"$b"}; s=${s//\"/"$q"}; s=${s//$'\t'/"$t"}; s=${s//$'\n'/"$n"}; s=${s//$'\r'/}
    s=${s//</"$lt"}; s=${s//>/"$gt"}; s=${s//&/"$am"}; s=${s//[[:cntrl:]]/ }
    printf '"%s"' "$s"
}
jn() { [[ $1 =~ ^-?[0-9]+(\.[0-9]+)?$ ]] && printf '%s' "$1" || printf 'null'; }   # 數字，否則 null
jsn() { [[ -n $1 ]] && js "$1" || printf 'null'; }                                  # 空字串 → null
iso_of() { local e; e=$(date -u -d "$1" +%FT%TZ 2>/dev/null) && printf '%s' "$e"; }  # 任意日期字串 → ISO UTC（失敗＝空）
# awk 共用：j()＝JSON 字串、nn()＝數字或 null、lst()＝{"total","items"}
SC_AWKJ='function j(s){gsub(/\\/,"\\\\",s);gsub(/"/,"\\\"",s);gsub(/\t/,"\\t",s);gsub(/\r/,"",s);gsub(/</,"\\u003c",s);gsub(/>/,"\\u003e",s);gsub(/&/,"\\u0026",s);gsub(/[\001-\037]/," ",s);return "\"" s "\""}
function nn(x){return (x ~ /^-?[0-9]+(\.[0-9]+)?$/) ? x+0 : "null"}
function lst(a,n,cap,  i,s){s="{\"total\":" n+0 ",\"items\":[";for(i=1;i<=n&&i<=cap;i++)s=s (i>1?",":"") a[i];return s "]}"}
'
sc_hw() {
    local cpu mem virt man prod ser
    cpu=$(sct lscpu | awk -F: "$SC_AWKJ"'{k=$1;v=$2;sub(/^[ \t]+/,"",v)} k=="Model name"&&!m{m=v} k=="Socket(s)"{s=v} k=="Core(s) per socket"{c=v} k=="Thread(s) per core"{t=v} k=="CPU(s)"{n=v} k=="Architecture"{a=v} k=="Hypervisor vendor"{h=v}
        END{printf "\"cpu_model\":%s,\"sockets\":%s,\"cores_per_socket\":%s,\"threads_per_core\":%s,\"cpus\":%s,\"arch\":%s,\"hypervisor\":%s",j(m),nn(s),nn(c),nn(t),nn(n),j(a),(h==""?"null":j(h))}')
    mem=$(awk '$1=="MemTotal:"{a=$2} $1=="MemAvailable:"{b=$2} $1=="SwapTotal:"{c=$2} $1=="SwapFree:"{d=$2} END{printf "\"mem_total_mb\":%d,\"mem_avail_mb\":%d,\"swap_total_mb\":%d,\"swap_free_mb\":%d",a/1024,b/1024,c/1024,d/1024}' /proc/meminfo)
    virt=$(sct systemd-detect-virt); [[ -z $virt ]] && virt=unknown
    if command -v dmidecode >/dev/null; then
        man=$(sct dmidecode -s system-manufacturer | head -1); prod=$(sct dmidecode -s system-product-name | head -1); ser=$(sct dmidecode -s system-serial-number | head -1)
    fi
    printf '{%s,%s,"virt":%s,"vendor":%s,"product":%s,"serial":%s}' "${cpu:-\"cpu_model\":null}" "$mem" "$(js "$virt")" "$(jsn "$man")" "$(jsn "$prod")" "$(jsn "$ser")"
}
sc_os() {
    local boot up se lp pk sub tz
    boot=$(iso_of "$(uptime -s 2>/dev/null)"); up=$(awk '{printf "%.1f",$1/86400}' /proc/uptime)
    se=$(command -v getenforce >/dev/null && getenforce 2>/dev/null)
    if [[ $OS_FAMILY == rhel ]]; then
        lp=$(sct rpm -qa --last | head -1 | awk '{$1="";print}'); pk=$(sct rpm -qa | wc -l)
        command -v subscription-manager >/dev/null && { sm_query; sub=${SM_ST:-Unknown}; }   # v1.6.21：沒註冊不問伺服器（原本會卡）
    else
        lp=$(grep -h ' upgrade ' /var/log/dpkg.log 2>/dev/null | tail -1 | cut -c1-19); pk=$(sct dpkg-query -W | wc -l)
    fi
    tz=$(timedatectl show -p Timezone --value 2>/dev/null || readlink /etc/localtime | sed 's#.*zoneinfo/##')
    printf '{"name":%s,"id":%s,"version":%s,"family":%s,"kernel":%s,"boot_time":%s,"uptime_days":%s,"selinux":%s,"last_patch":%s,"packages":%s,"subscription":%s,"timezone":%s}' \
        "$(js "$OS_NAME")" "$(js "$OS_TYPE")" "$(js "$OS_FULLVER")" "$(js "$OS_FAMILY")" "$(js "$(uname -r)")" "$(jsn "$boot")" "$(jn "$up")" "$(jsn "$se")" \
        "$(jsn "$(iso_of "$lp")")" "$(jn "$pk")" "$(jsn "$sub")" "$(jsn "$tz")"
}
sc_disk() {
    local X="-x tmpfs -x devtmpfs -x overlay -x squashfs -x efivarfs -x iso9660" fs blk vg lv fu nf mp hba
    fs=$(awk "$SC_AWKJ"'NR==FNR{if(FNR>1)ip[$7]=$6;next} FNR>1{p=$6;sub(/%/,"",p);q=ip[$7];sub(/%/,"",q);n++;a[n]="{\"mount\":" j($7) ",\"dev\":" j($1) ",\"type\":" j($2) ",\"size_mb\":" nn($3) ",\"used_mb\":" nn($4) ",\"avail_mb\":" nn($5) ",\"pct\":" nn(p) ",\"ipct\":" nn(q) "}"} END{print lst(a,n,300)}' \
        <(sct df -liPT $X) <(sct df -lPT -B1M $X))
    blk=$(sct lsblk -P -b -o NAME,TYPE,SIZE,FSTYPE,MOUNTPOINT,PKNAME | awk "$SC_AWKJ"'{o="";while(match($0,/[A-Z]+="[^"]*"/)){kv=substr($0,RSTART,RLENGTH);$0=substr($0,RSTART+RLENGTH);k=tolower(substr(kv,1,index(kv,"=")-1));v=substr(kv,index(kv,"=")+2);v=substr(v,1,length(v)-1);if(k=="size")o=o ",\"size_mb\":" int(v/1048576);else o=o ",\"" k "\":" j(v)}n++;a[n]="{" substr(o,2) "}"} END{print lst(a,n,500)}')
    if command -v vgs >/dev/null; then
        vg=$(sct vgs --noheadings --units m --nosuffix --separator '|' -o vg_name,vg_size,vg_free,pv_count,lv_count | awk -F'|' "$SC_AWKJ"'{gsub(/ /,"");n++;a[n]="{\"vg\":" j($1) ",\"size_mb\":" nn(int($2)) ",\"free_mb\":" nn(int($3)) ",\"pvs\":" nn($4) ",\"lvs\":" nn($5) "}"} END{print lst(a,n,200)}')
        lv=$(sct lvs --noheadings --units m --nosuffix --separator '|' -o lv_name,vg_name,lv_size,lv_attr | awk -F'|' "$SC_AWKJ"'{gsub(/ /,"");n++;a[n]="{\"lv\":" j($1) ",\"vg\":" j($2) ",\"size_mb\":" nn(int($3)) ",\"attr\":" j($4) "}"} END{print lst(a,n,500)}')
    fi
    fu=$(awk "$SC_AWKJ"'NR==FNR{m[$2]=1;next} /^[ \t]*#/||NF<3{next} $2=="none"||$2=="swap"||$3=="swap"||$4 ~ /(^|,)noauto(,|$)/{next} !($2 in m){n++;a[n]="{\"mount\":" j($2) ",\"src\":" j($1) ",\"type\":" j($3) "}"} END{print lst(a,n,100)}' /proc/mounts /etc/fstab 2>/dev/null)
    nf=$(sc_mask < /proc/mounts | awk "$SC_AWKJ"'$3 ~ /^(nfs|nfs4|cifs|smb3|smbfs|glusterfs|fuse\.sshfs)$/{n++;a[n]="{\"src\":" j($1) ",\"mount\":" j($2) ",\"type\":" j($3) ",\"opts\":" j($4) "}"} END{print lst(a,n,200)}')
    mp=null
    if command -v multipath >/dev/null; then
        mp=$(sct multipath -ll | awk '/^[^ |`]/&&/dm-[0-9]+/{d++} /[0-9]+:[0-9]+:[0-9]+:[0-9]+ /{p++; if(/failed|faulty|offline|shaky/)f++} END{printf "{\"devices\":%d,\"paths\":%d,\"failed\":%d}",d,p,f}')
    fi
    hba=$(for h in /sys/class/fc_host/host*; do [[ -d $h ]] || continue; printf '%s|%s|%s|%s\n' "${h##*/}" "$(cat "$h/port_name" 2>/dev/null)" "$(cat "$h/port_state" 2>/dev/null)" "$(cat "$h/speed" 2>/dev/null)"; done |
        awk -F'|' "$SC_AWKJ"'{n++;a[n]="{\"host\":" j($1) ",\"wwpn\":" j($2) ",\"state\":" j($3) ",\"speed\":" j($4) "}"} END{print lst(a,n,64)}')
    printf '{"fs":%s,"blk":%s,"vg":%s,"lv":%s,"fstab_unmounted":%s,"netfs":%s,"multipath":%s,"hba":%s}' "${fs:-null}" "${blk:-null}" "${vg:-null}" "${lv:-null}" "${fu:-null}" "${nf:-null}" "$mp" "${hba:-null}"
}
sc_net() {
    local ifs bond rt dns lis peer fw d f s fwd fz fl nft ipt ipp
    ifs=$(for d in /sys/class/net/*; do f=${d##*/}; [[ $f == lo ]] && continue
            s=""; for x in operstate address mtu speed duplex; do s+="$(cat "$d/$x" 2>/dev/null | head -1)|"; done
            for x in rx_errors tx_errors rx_dropped tx_dropped; do s+="$(cat "$d/statistics/$x" 2>/dev/null)|"; done
            s+="$(basename "$(readlink "$d/master" 2>/dev/null)" 2>/dev/null)|$( [[ -d $d/device ]] && echo phys || echo virt )|"
            s+="$(ip -4 -o addr show dev "$f" 2>/dev/null | awk '{printf "%s ",$4}')"
            echo "$f|$s"; done |
        awk -F'|' "$SC_AWKJ"'{sp=($5+0>0)?$5+0:"null";ip=$13;sub(/ +$/,"",ip);n++;a[n]="{\"name\":" j($1) ",\"state\":" j($2) ",\"mac\":" j($3) ",\"mtu\":" nn($4) ",\"speed_mbps\":" sp ",\"duplex\":" j($6) ",\"rx_err\":" nn($7) ",\"tx_err\":" nn($8) ",\"rx_drop\":" nn($9) ",\"tx_drop\":" nn($10) ",\"master\":" ($11==""||$11=="."?"null":j($11)) ",\"kind\":" j($12) ",\"ipv4\":" j(ip) "}"} END{print lst(a,n,200)}')
    bond=$(for f in /proc/net/bonding/*; do [[ -f $f ]] || continue; awk -v b="${f##*/}" "$SC_AWKJ"'/^Bonding Mode:/{sub(/^Bonding Mode: /,"");m=$0} /^Slave Interface:/{s=$3} /^MII Status:/&&s!=""{sl=sl (sl==""?"":",") "{\"name\":" j(s) ",\"mii\":" j($3) "}";s=""} END{print "{\"name\":" j(b) ",\"mode\":" j(m) ",\"slaves\":[" sl "]}"}' "$f"; done | paste -sd, -)
    rt=$(ip -4 route 2>/dev/null | head -200 | awk "$SC_AWKJ"'{n++;a[n]=j($0)} END{print lst(a,n,200)}')
    dns=$(awk "$SC_AWKJ"'$1=="nameserver"{ns=ns (ns==""?"":",") j($2)} $1=="search"||$1=="domain"{$1="";sub(/^ /,"");se=$0} END{printf "{\"nameservers\":[%s],\"search\":%s}",ns,j(se)}' /etc/resolv.conf 2>/dev/null)
    lis=$(sct ss -Htlnup | awk "$SC_AWKJ"'{loc=$5;p=loc;sub(/.*:/,"",p);ad=loc;sub(/:[^:]*$/,"",ad);pr="";if(match($0,/users:\(\("[^"]+"/)){pr=substr($0,RSTART+9,RLENGTH-10)}k=$1 "|" p "|" ad;if(k in seen)next;seen[k]=1;n++;a[n]="{\"proto\":" j($1) ",\"addr\":" j(ad) ",\"port\":" nn(p) ",\"proc\":" j(pr) "}"} END{print lst(a,n,300)}')
    peer=$( { sct ss -Htln | awk '{p=$4;sub(/.*:/,"",p);print "L|" p}'; sct ss -Htn state established | awk '{print "E|" $3 "|" $4}'; } |
        awk -F'|' '$1=="L"{L[$2]=1;next} {lp=$2;sub(/.*:/,"",lp);ra=$3;rp=ra;sub(/.*:/,"",rp);sub(/:[^:]*$/,"",ra);gsub(/^\[|\]$/,"",ra);sub(/^::ffff:/,"",ra)
             if(ra ~ /^127\./||ra=="::1")next; if(lp in L)k="in|" lp "|" ra "|"; else k="out||" ra "|" rp; c[k]++} END{for(k in c)print k "|" c[k]}' |
        sort -t'|' -k5,5nr | awk -F'|' "$SC_AWKJ"'{n++;a[n]="{\"dir\":" j($1) ",\"local_port\":" nn($2) ",\"remote\":" j($3) ",\"remote_port\":" nn($4) ",\"count\":" nn($5) "}"} END{print lst(a,n,300)}')
    fwd=$(systemctl is-active firewalld 2>/dev/null); fz=null; fl=null
    if [[ $fwd == active ]] && command -v firewall-cmd >/dev/null; then
        fz=$(jsn "$(sct firewall-cmd --get-default-zone)"); fl=$(jsn "$(sct firewall-cmd --list-all | head -c 4000)")
    fi
    nft=null; command -v nft >/dev/null && nft=$(sct nft list ruleset | grep -cE '^[[:space:]]+[a-z].*(accept|drop|reject|jump|goto|counter)')
    ipt=null; ipp=null; if command -v iptables >/dev/null; then ipt=$(sct iptables -S | grep -c '^-A'); ipp=$(jsn "$(sct iptables -S | grep '^-P' | xargs)"); fi
    printf '{"ifaces":%s,"bonds":[%s],"routes":%s,"dns":%s,"listen":%s,"peers":%s,"firewall":{"firewalld":%s,"zone":%s,"list_all":%s,"nft_rules":%s,"iptables_rules":%s,"iptables_policy":%s}}' \
        "${ifs:-null}" "$bond" "${rt:-null}" "${dns:-null}" "${lis:-null}" "${peer:-null}" "$(jsn "$fwd")" "$fz" "$fl" "$(jn "$nft")" "$(jn "$ipt")" "$ipp"
}
sc_cron() {
    local f u ent tim per sp
    sp=/var/spool/cron; [[ $OS_FAMILY == deb ]] && sp=/var/spool/cron/crontabs
    ent=$( { for f in "$sp"/*; do [[ -f $f ]] && awk -v src="$f" -v u="${f##*/}" '{print "U\t" src "\t" u "\t" $0}' "$f"; done
             for f in /etc/crontab /etc/cron.d/*; do [[ -f $f && $f != *~ && $f != *.rpm* && $f != *.dpkg* ]] && awk -v src="$f" '{print "S\t" src "\t-\t" $0}' "$f"; done; } 2>/dev/null | sc_mask |
        awk -F'\t' "$SC_AWKJ"'{l=$0;sub(/^[^\t]*\t[^\t]*\t[^\t]*\t/,"",l);sub(/^[ \t]+/,"",l);if(l==""||l ~ /^#/||l ~ /^[A-Za-z_][A-Za-z0-9_]*[ \t]*=/)next;
            m=split(l,w,/[ \t]+/);if(w[1] ~ /^@/){sc=w[1];i=2}else{if(m<6)next;sc=w[1] " " w[2] " " w[3] " " w[4] " " w[5];i=6}
            us=$3;if($1=="S"){us=w[i];i++} c="";for(k=i;k<=m;k++)c=c (c==""?"":" ") w[k];
            n++;a[n]="{\"src\":" j($2) ",\"user\":" j(us) ",\"sched\":" j(sc) ",\"cmd\":" j(c) "}"} END{print lst(a,n,500)}')
    per=$(for d in hourly daily weekly monthly; do for f in /etc/cron.$d/*; do [[ -f $f ]] && echo "$d|${f##*/}"; done; done |
        awk -F'|' "$SC_AWKJ"'{n++;a[n]="{\"period\":" j($1) ",\"name\":" j($2) "}"} END{print lst(a,n,200)}')
    tim=$(sct systemctl list-units --type=timer --all --no-legend --plain | awk '{print $1}' | head -100 | while read -r u; do
            printf '%s\t%s\n' "$u" "$(LC_ALL=C systemctl show "$u" -p TimersCalendar -p NextElapseUSecRealtime -p LastTriggerUSec -p Unit 2>/dev/null | tr '\n' '\t')"; done |
        awk -F'\t' "$SC_AWKJ"'{cal="";nx="";ls="";un="";for(i=2;i<=NF;i++){k=$i;v=k;sub(/=.*/,"",k);sub(/^[^=]*=/,"",v);if(k=="TimersCalendar"){if(match(v,/OnCalendar=[^;]*/))cal=substr(v,RSTART+11,RLENGTH-11)}else if(k=="NextElapseUSecRealtime")nx=v;else if(k=="LastTriggerUSec")ls=v;else if(k=="Unit")un=v}
            gsub(/^ +| +$/,"",cal);n++;a[n]="{\"timer\":" j($1) ",\"unit\":" j(un) ",\"calendar\":" j(cal) ",\"next\":" j(nx) ",\"last\":" j(ls) "}"} END{print lst(a,n,100)}')
    printf '{"entries":%s,"periodic":%s,"timers":%s}' "${ent:-null}" "${per:-null}" "${tim:-null}"
}
sc_cert() {   # $1=檔案 → 「檔案|主旨|到期 ISO|剩幾天」
    local e na
    na=$(sct openssl x509 -in "$1" -noout -enddate -subject -nameopt oneline,-esc_msb | awk -F= '/^notAfter=/{sub(/^notAfter=/,"");print}')
    [[ -z $na ]] && return
    e=$(date -d "$na" +%s 2>/dev/null) || return
    printf '%s|%s|%s|%s\n' "$1" "$(sct openssl x509 -in "$1" -noout -subject -nameopt oneline,-esc_msb | sed 's/^subject= *//; s/|/／/g')" "$(date -u -d "@$e" +%FT%TZ)" "$(( (e - $(date +%s)) / 86400 ))"
}
sc_sw() {
    local b r home ver jl="" seen=" " f c jh ca cu sv ag nm pk pr v run ps_all py
    shopt -s nullglob
    for b in /usr/bin/java /usr/lib/jvm/*/bin/java /usr/lib/jvm/*/jre/bin/java /usr/java/*/bin/java /usr/java/*/jre/bin/java \
             /opt/*/bin/java /opt/*/jre/bin/java /opt/*/*/bin/java /opt/*/*/jre/bin/java /app*/*/bin/java /app*/*/*/bin/java /u01/*/*/bin/java; do
        r=$(readlink -f "$b") || continue; [[ -x $r && $seen != *" $r "* ]] || continue; seen+="$r "
        home=${r%/bin/java}; home=${home%/jre}; ver=""
        [[ -f $home/release ]] && ver=$(awk -F= '$1=="JAVA_VERSION"{gsub(/"/,"",$2);print $2}' "$home/release")
        if [[ -z $ver ]] && fcb_trusted "$r"; then ver=$(LC_ALL=C timeout 5 nice -n 19 "$r" -version 2>&1 | head -1); fi
        [[ -z $ver ]] && ver="（不是 root 擁有或別人可寫，未執行查版本）"
        ca=""; for c in "$home/lib/security/cacerts" "$home/jre/lib/security/cacerts"; do [[ -e $c ]] && ca=$(readlink -f "$c") && break; done
        jl+="${jl:+,}{\"path\":$(js "$r"),\"home\":$(js "$home"),\"version\":$(js "$ver"),\"cacerts\":$(jsn "$ca")}"
    done
    jh=$(grep -hsE '^[[:space:]]*(export[[:space:]]+)?JAVA_HOME=' /etc/environment /etc/profile /etc/profile.d/*.sh "$BASHRC" | tail -1 | sed -E 's/.*JAVA_HOME=//; s/["'"'"']//g')
    ca=$(for f in /etc/pki/ca-trust/extracted/pem/tls-ca-bundle.pem /etc/ssl/certs/ca-certificates.crt /etc/pki/tls/certs/ca-bundle.crt; do
            [[ -f $f ]] && echo "$f|$(grep -c 'BEGIN CERTIFICATE' "$f")"; done | awk -F'|' "$SC_AWKJ"'{n++;a[n]="{\"path\":" j($1) ",\"count\":" nn($2) "}"} END{print lst(a,n,10)}')
    if command -v openssl >/dev/null; then
        cu=$( { for f in /etc/pki/ca-trust/source/anchors/* /usr/local/share/ca-certificates/*; do [[ -f $f ]] && echo "anchor|$f"; done
                for f in /etc/pki/tls/certs/*.crt /etc/pki/tls/certs/*.pem /etc/pki/tls/certs/*.cer /etc/ssl/certs/*.crt; do
                    [[ -f $f && ! -L $f && ${f##*/} != ca-bundle* && ${f##*/} != ca-certificates* ]] && echo "server|$f"; done
                grep -hsE '^[[:space:]]*(SSLCertificateFile|ssl_certificate)[[:space:]]' /etc/httpd/conf.d/*.conf /etc/httpd/conf/*.conf /etc/apache2/sites-enabled/* /etc/nginx/nginx.conf /etc/nginx/conf.d/*.conf /etc/nginx/sites-enabled/* |
                    awk '{gsub(/[";]/,"",$2);print "web|" $2}'; } | awk -F'|' '!s[$2]++' | head -200 | while IFS='|' read -r k f; do
                    [[ -f $f ]] || continue; x=$(sc_cert "$f"); [[ -n $x ]] && echo "$k|$x"; done |
            awk -F'|' "$SC_AWKJ"'NF>=5{n++;a[n]="{\"kind\":" j($1) ",\"file\":" j($2) ",\"subject\":" j($3) ",\"not_after\":" j($4) ",\"days\":" nn($5) "}"} END{print lst(a,n,200)}')
    fi
    shopt -u nullglob
    ps_all=$(ps -eo comm=,args= 2>/dev/null | sc_mask)
    for ag in "${SC_AGENTS[@]}"; do
        IFS='|' read -r nm pk pr <<<"$ag"; [[ $pr =~ ^[A-Za-z0-9_|.-]*$ ]] || pr=""
        v=""; for p in $pk; do [[ $p =~ ^[A-Za-z0-9._+-]+$ ]] || continue; v=$(pkg_vers "$p" | sort -V | tail -1); [[ -n $v ]] && { v="$p $v"; break; }; done
        run=null; [[ -n $pr ]] && { grep -Eq -- "$pr" <<<"$ps_all" && run=true || run=false; }
        sv+="${sv:+,}{\"name\":$(js "$nm"),\"installed\":$(jsn "$v"),\"running\":$run}"
    done
    py=$(for b in python3 /usr/libexec/platform-python python2 python; do command -v "$b" >/dev/null && echo "$b: $(LC_ALL=C timeout 5 "$b" --version 2>&1 | head -1)"; done | sort -u | paste -sd';' -)
    printf '{"java":[%s],"java_home":%s,"ca_bundles":%s,"certs":%s,"agents":[%s],"python":%s}' "$jl" "$(jsn "$jh")" "${ca:-null}" "${cu:-null}" "$sv" "$(jsn "$py")"
}
sc_svc() {
    local en ru fa
    en=$(sct systemctl list-unit-files --type=service --state=enabled --no-legend --plain | awk "$SC_AWKJ"'{n++;a[n]=j($1)} END{print lst(a,n,1000)}')
    ru=$(sct systemctl list-units --type=service --state=running --no-legend --plain | awk "$SC_AWKJ"'{n++;a[n]=j($1)} END{print lst(a,n,1000)}')
    fa=$(sct systemctl list-units --state=failed --no-legend --plain | awk "$SC_AWKJ"'{u=$1;$1=$2=$3=$4="";sub(/^ +/,"");n++;a[n]="{\"unit\":" j(u) ",\"desc\":" j($0) "}"} END{print lst(a,n,200)}')
    printf '{"enabled":%s,"running":%s,"failed":%s}' "${en:-null}" "${ru:-null}" "${fa:-null}"
}
sc_acct() {
    local ll us su f
    if command -v lastlog >/dev/null; then ll=$(sct lastlog); elif command -v lastlog2 >/dev/null; then ll=$(sct lastlog2); fi
    us=$( { echo "$ll" | awk 'NR==1{i=index($0,"Latest");next} i{v=substr($0,i);sub(/ +$/,"",v);if(v !~ /Never/ && v!="")print "L\t" $1 "\t" v}'
            awk -F: '{print "G\t" $1 "\t" $3 "\t" $4}' /etc/group; awk -F: '{print "S\t" $1 "\t" substr($2,1,1) "\t" length($2) "\t" $3 "\t" $5 "\t" $8}' /etc/shadow 2>/dev/null
            awk -F: '{print "P\t" $1 "\t" $3 "\t" $4 "\t" $6 "\t" $7}' /etc/passwd; } |
        awk -F'\t' "$SC_AWKJ"'$1=="L"{ll[$2]=$3;next} $1=="G"{gn[$3]=$2;m=split($4,x,",");for(i=1;i<=m;i++)if(x[i]!="")grp[x[i]]=grp[x[i]] (grp[x[i]]==""?"":",") $2;next}
            $1=="S"{ps=($4==0)?"empty":($3=="!"||$3=="*")?"locked":"set";pst[$2]=ps;chg[$2]=$5;mx[$2]=$6;ex[$2]=$7;next}
            $1=="P"{u=$2;g=gn[$4];gs=g;if(grp[u]!="")gs=gs (gs==""?"":",") grp[u];lg=($6 ~ /(nologin|false|sync|shutdown|halt)$/)?"false":"true"
              n++;a[n]="{\"name\":" j(u) ",\"uid\":" nn($3) ",\"gid\":" nn($4) ",\"group\":" j(g) ",\"groups\":" j(gs) ",\"home\":" j($5) ",\"shell\":" j($6) ",\"login\":" lg ",\"pw\":" (u in pst?j(pst[u]):"null") ",\"pw_lastchg_day\":" nn(chg[u]) ",\"pw_max\":" nn(mx[u]) ",\"expire_day\":" nn(ex[u]) ",\"last_login\":" (u in ll?j(ll[u]):"null") "}"} END{print lst(a,n,3000)}')
    su=$(for f in /etc/sudoers /etc/sudoers.d/*; do [[ -f $f ]] || continue
            [[ $f != /etc/sudoers && ( ${f##*/} == *.* || ${f##*/} == *~ ) ]] && continue   # sudo 自己也略過含 . 或 ~ 的檔
            awk -v src="$f" '{l=$0;while(l ~ /\\$/ && (getline nx)>0){sub(/\\$/,"",l);l=l " " nx} sub(/^[ \t]+/,"",l);if(l==""||(l ~ /^#/ && l !~ /^#include/))next;print src "\t" l}' "$f"; done 2>/dev/null |
        awk -F'\t' "$SC_AWKJ"'{k=($2 ~ /^Defaults/)?"defaults":($2 ~ /^(#|@)include/)?"include":($2 ~ /^[A-Z_]+_Alias/)?"alias":"rule";fl="";if($2 ~ /NOPASSWD/)fl=fl "NOPASSWD ";if(k=="rule"){r=substr($2,index($2,"=")+1);sub(/(^|[ \t])#[^0-9].*$/,"",r);gsub(/\([^)]*\)/,"",r);gsub(/[A-Z_]+:/,"",r);if(r ~ /(^|[ \t,])ALL([ \t,]|$)/)fl=fl "ALL"};sub(/ $/,"",fl)
            n++;a[n]="{\"src\":" j($1) ",\"kind\":" j(k) ",\"line\":" j($2) ",\"flag\":" j(fl) "}"} END{print lst(a,n,500)}')
    printf '{"users":%s,"sudo":%s,"today_day":%s}' "${us:-null}" "${su:-null}" "$(( $(date +%s) / 86400 ))"
}
sc_section() {   # $1=名稱 $2=函式 → "名稱":{"status","error","data"}
    local d st=ok err=null
    : > "$SC_TOF"; d=$("$2" 2>/dev/null)
    if [[ -z $d ]]; then st=error; err='"沒有輸出"'; d=null
    elif [[ -s $SC_TOF ]]; then st=partial; err=$(js "逾時：$(sort -u "$SC_TOF" | xargs)"); fi
    printf '"%s":{"status":"%s","error":%s,"data":%s}' "$1" "$st" "$err" "$d"
}
sc_collect() {   # 印出完整 JSON（一行）
    local t0 pip sec out
    t0=$(date +%s); SC_TOF=$(mktemp /tmp/golive_sc_XXXX); [[ -n ${SITE_NAME+x} ]] || resolve_site
    pip=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<NF;i++) if($i=="src"){print $(i+1);exit}}')
    out="{\"schema_version\":$SC_SCHEMA,\"tool\":\"golive_check_linux\",\"tool_version\":\"$GL_VER\",\"collected_at\":\"$(date -u +%FT%TZ)\""
    out+=",\"host\":{\"hostname\":$(js "$(hostname -s)"),\"fqdn\":$(jsn "$(timeout 5 hostname -f 2>/dev/null)"),\"machine_id\":$(jsn "$(cat /etc/machine-id 2>/dev/null)")"
    out+=",\"primary_ip\":$(jsn "$pip"),\"ips\":$(js "$(ip -4 -o addr 2>/dev/null | awk '$2!="lo"{split($4,a,"/");printf "%s ",a[1]}' | sed 's/ $//')")"
    out+=",\"site\":$(jsn "$SITE_NAME"),\"cidr\":$(jsn "$SITE_CIDR"),\"zone\":$(jsn "$SITE_ZONE"),\"env\":$(jsn "$GOLIVE_ENV")}"
    local rps; rps=$(root_pw_state)   # v1.6.19：root 密碼是不是還是 golive 設的（WEBITv3 判斷是否已交 PAM；unknown 一律當已回收）
    out+=",\"root_pw_state\":$(js "${rps%% *}"),\"root_pw_state_reason\":$(js "${rps#* * }")"
    out+=",\"sections\":{"
    for sec in hw os disk net cron sw svc acct; do
        [[ $SC_MODE != json ]] && printf "  ${C_D}主機概況：收集 %s ...${C_0}\r" "$sec" >&2
        out+="$(sc_section "$sec" "sc_$sec"),"
    done
    out="${out%,}},\"duration_sec\":$(( $(date +%s) - t0 ))}"
    rm -f "$SC_TOF"
    printf '%s\n' "$out" | { command -v iconv >/dev/null && iconv -c -f UTF-8 -t UTF-8 || cat; }
}

# ============================================================
# 需求單指定軟體（v1.6.8，-r 檔案）
#   檔案一行一筆：「套件名 [最低版本]」或「path:/絕對路徑」；# 開頭為註解。只讀、不執行檔案內容（沒有 cmd:）
#   缺／版本不足＝FAIL（列入結論「不可上線」）；套件自帶的服務已設開機啟動卻沒在跑＝WARN
#   不算進檢查表統計（HTML 第 8 頁）
# ============================================================
declare -a Q_SPEC Q_ST Q_VAL Q_EXP Q_FIX Q_EV
REQ_FILE=""; REQ_ID=""; REQ_ERR=""
pkg_vers() {   # 已安裝版本（多版本/multilib 一行一個，只取 VERSION；deb 取完整版本）
    if [[ $OS_FAMILY == deb ]]; then dpkg-query -W -f='${Status}|${Version}\n' "$1" 2>/dev/null | awk -F'|' '$1 ~ /install ok installed/{print $2}'
    else rpm -q --qf '%{VERSION}\n' "$1" 2>/dev/null | grep -v 'is not installed\|未安裝'; fi
}
ver_ge() {     # $1 已裝 ≥ $2 要求？（兩者都已驗過只含安全字元）
    if [[ $OS_FAMILY == deb ]]; then dpkg --compare-versions "$1" ge "$2"; return; fi
    local r; r=$(rpm --eval "%{lua: print(rpm.vercmp('$1','$2'))}" 2>/dev/null)
    case $r in -1) return 1;; 0|1) return 0;; esac
    [[ $(printf '%s\n%s\n' "$2" "$1" | sort -V | head -1) == "$2" ]]   # 舊版 rpm 沒有 rpm.vercmp：退回 sort -V
}
pkg_units() { # 套件自己帶的 .service（不含 @ 範本）
    { if [[ $OS_FAMILY == deb ]]; then dpkg -L "$1" 2>/dev/null; else rpm -ql "$1" 2>/dev/null; fi; } |
        grep -E '/lib/systemd/system/[^/@]+\.service$' | xargs -r -n1 basename | sort -u
}
chk_req() {
    Q_SPEC=(); Q_ST=(); Q_VAL=(); Q_EXP=(); Q_FIX=(); Q_EV=(); REQ_ERR=""
    [[ -z $REQ_FILE ]] && return 0
    local f=$REQ_FILE n=0 line name want vs best u bad st val ev fix inst
    REQ_ID=$(basename "$f"); REQ_ID=${REQ_ID%.*}
    if [[ ! -f $f || ! -r $f ]]; then REQ_ERR="讀不到需求單清單檔 $f"
    elif [[ $(stat -Lc %s "$f") -gt 65536 ]]; then REQ_ERR="需求單清單檔超過 64KB，拒讀：$f"
    elif [[ ! -f $(readlink -f "$f") ]]; then REQ_ERR="需求單清單檔不是一般檔案：$f"; fi
    inst=$( [[ $OS_FAMILY == deb ]] && echo "apt-get install -y" || echo "dnf install -y" )
    if [[ -z $REQ_ERR ]]; then
    while IFS= read -r line || [[ -n $line ]]; do
        line=${line%$'\r'}; line=${line%%#*}; read -r name want _ <<<"$line"
        [[ -z $name ]] && continue
        ((n++)); (( n > 500 )) && { REQ_ERR="超過 500 筆，後面不檢查"; break; }
        st=""; val=""; ev=""; fix=""
        if [[ $name == path:* ]]; then
            name=${name#path:}
            if [[ ! $name =~ ^/[A-Za-z0-9._/+@-]+$ ]]; then st=WARN; val="路徑格式看不懂（要絕對路徑、不含空白）"
            elif [[ -e $name ]]; then st=PASS; val="存在（$(stat -Lc '%U:%G %a' "$name" 2>/dev/null)）"
            elif [[ -L $name ]]; then st=FAIL; val="是捷徑但指向的地方不存在"
            else st=FAIL; val="不存在"; fix="# 人工：依需求單安裝，確認路徑 $name"; fi
            ev=$(sop_run "ls -ld ${name@Q}")
            Q_SPEC+=("path:$name"); Q_EXP+=("存在")
        else
            if [[ ! $name =~ ^[A-Za-z0-9._+-]+$ || ( -n $want && ! $want =~ ^[A-Za-z0-9._:~+-]+$ ) ]]; then
                Q_SPEC+=("$name${want:+ $want}"); Q_EXP+=("-"); Q_ST+=(WARN); Q_VAL+=("套件名或版本有看不懂的字元，未檢查"); Q_FIX+=(""); Q_EV+=(""); continue
            fi
            vs=$(pkg_vers "$name" | sort -V); best=$(tail -n1 <<<"$vs")
            ev=$( [[ $OS_FAMILY == deb ]] && sop_run "dpkg-query -W ${name@Q}" || sop_run "rpm -q ${name@Q}" )
            if [[ -z $best ]]; then st=FAIL; val="沒有安裝"; fix="$inst $name"
            elif [[ -n $want ]] && ! ver_ge "$best" "$want"; then st=FAIL; val="已裝 $(xargs <<<"$vs")，低於要求"; fix="$inst $name  # 要 ≥ $want，先確認 repo 有新版"
            else
                st=PASS; val="已裝 $(xargs <<<"$vs")"; bad=""
                for u in $(pkg_units "$name"); do
                    [[ $(systemctl is-enabled "$u" 2>/dev/null) == enabled ]] || continue
                    svc_active "$u" || bad+="$u "
                done
                [[ -n $bad ]] && { st=WARN; val+="；已設開機啟動但沒在跑：${bad% }"; fix="systemctl start ${bad% }  # 確認 AP 設定好再啟動"; }
            fi
            Q_SPEC+=("$name${want:+ $want}"); Q_EXP+=("已安裝${want:+，版本 ≥ $want}")
        fi
        Q_ST+=("$st"); Q_VAL+=("$val"); Q_FIX+=("$fix"); Q_EV+=("$ev")
    done < "$f"
    fi
    (( ${#Q_SPEC[@]} == 0 )) && [[ -z $REQ_ERR ]] && REQ_ERR="清單檔沒有任何一筆"
    # 文字報告＋終端機
    local i qf=0
    { echo; echo "==================== 需求單指定軟體（$REQ_ID，清單檔 $f）===================="
      [[ -n $REQ_ERR ]] && echo "！$REQ_ERR"
      for i in "${!Q_SPEC[@]}"; do printf "\n##R%02d %s\n結果：%s｜%s｜要求：%s\n" $((i+1)) "${Q_SPEC[$i]}" "${Q_ST[$i]}" "${Q_VAL[$i]}" "${Q_EXP[$i]}"; [[ -n ${Q_EV[$i]} ]] && echo "${Q_EV[$i]}"; done; } >> "$RPT"
    for i in "${!Q_ST[@]}"; do [[ ${Q_ST[$i]} == FAIL ]] && ((qf++)); done
    echo; echo -e "${BG_Y} 需求單軟體 $REQ_ID ${C_0}  共 ${#Q_SPEC[@]} 筆，${C_R}不合格 $qf${C_0}${REQ_ERR:+  ${C_R}$REQ_ERR${C_0}}"
    for i in "${!Q_ST[@]}"; do [[ ${Q_ST[$i]} == FAIL || ${Q_ST[$i]} == WARN ]] && printf "  R%02d %-5s %s：%s\n" $((i+1)) "${Q_ST[$i]}" "${Q_SPEC[$i]}" "${Q_VAL[$i]}"; done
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
    RPT="$OUT_DIR/GoLive_Report_${HOST}_${DATE}${FTAG}.txt"
    REV="$OUT_DIR/GoLive_Review_${HOST}_${DATE}${FTAG}.txt"
    FIX="$OUT_DIR/GoLive_Fix_${HOST}_${DATE}${FTAG}.sh"
    HTML="$OUT_DIR/GoLive_Report_${HOST}_${DATE}${FTAG}.html"
    { echo "伺服器上線前檢查 v$GL_VER — ${HOST} — $(date '+%F %T')"; echo "OS: ${OS_NAME} (family=${OS_FAMILY})"
      echo "環境：$( [[ $GOLIVE_ENV == UAT ]] && echo 測試（UAT） || echo 正式（PROD） )"; ticket_text; echo "執行項目：$1"; } > "$RPT"
    if (( ${#A_NOTES[@]} )); then { echo; echo "★★ 選單 A 沒做到的項目（要人工補）★★"; a_notes_text; } >> "$RPT"; fi
    if [[ -s ${FIXLOG:-} ]]; then { echo; echo "==================== 本次自動設定紀錄（以下檢查結果是設定後的）===================="; cat "$FIXLOG"; echo; } >> "$RPT"; fi
    resolve_site
    echo -e "\n${C_B}伺服器上線前檢查 v$GL_VER${C_0}  ${HOST}  ${OS_NAME}  [${OS_FAMILY}]"
    if [[ $HAS_SYSTEMD == 0 ]]; then
        rpt_item "0.1" "systemd"
        done_item "0.1" "systemd 環境" WARN "沒有 systemd，服務類判定（防火牆/自動更新/各服務）不可靠" "systemd" ""
    fi
    local n; for n in $1; do "chk_$n"; done
    chk_sop
    chk_req
    SC_JSON=$(sc_collect); SCJ="$OUT_DIR/SiteCheck_${HOST}_${DATE}${FTAG}.json"; printf '%s\n' "$SC_JSON" > "$SCJ"; chmod 600 "$SCJ"
    write_outputs
    echo -e "主機概況 JSON：${C_Y}$SCJ${C_0}"
}
run_sitecheck() {   # -s／選單 S：只跑主機概況 → HTML＋JSON 兩份檔（不跑檢查表、SOP、FCB，不下上線裁定）
    OUT_DIR=$(mktemp -d "/tmp/sitecheck_${HOST}_$(date +%Y%m%d_%H%M%S)_XXXX") || { echo "無法建立輸出資料夾"; return 1; }
    chmod 700 "$OUT_DIR"; RPT="$OUT_DIR/.raw"; : > "$RPT"
    R_ID=(); S_STEP=(); F_ID=(); Q_SPEC=(); REQ_FILE=""
    resolve_site
    echo -e "\n${C_B}主機概況（Site Check） v$GL_VER${C_0}  ${HOST}  ${OS_NAME}"
    SC_JSON=$(sc_collect)
    SCJ="$OUT_DIR/SiteCheck_${HOST}_${DATE}${FTAG}.json"; HTML="$OUT_DIR/SiteCheck_${HOST}_${DATE}${FTAG}.html"
    printf '%s\n' "$SC_JSON" > "$SCJ"
    SC_ONLY=1 write_html; rm -f "$RPT"; chmod 600 "$SCJ" "$HTML"
    echo -e "\033[K產出兩份：\n  HTML：${C_Y}$HTML${C_0}（下載到電腦用瀏覽器開）\n  JSON：${C_Y}$SCJ${C_0}（給彙總／WEBITv3）"
    echo -e "$(ticket_text)"; write_sums "$HTML" "$SCJ"
}

# ============================================================
# --fix：第一次檢查 → 備份 → 自動套用「白名單」項次的修正 → 第二次檢查出最終報告
#   只自動做 AUTO_ALLOW 裡的項次；其他（防火牆、SELinux、帳號、密碼、金鑰、sudo…）一律列為人工
#   建議字串是 # 開頭或含「人工」的也不做。每項 timeout 30 分、stdin 關閉，不會卡在互動提示
# ============================================================
AUTO_ALLOW=" 1.3 1.8 1.10 1.11 1.15 1.16 1.17 1.20 1.21 2.2 2.6 2.7 2.8 3.1 3.4 3.5 5.4 "   # v1.6.18 加 1.3 1.8 1.17 1.21 3.4 3.5；v1.6.19 加 1.16 3.1
fix_prio() { case $1 in hosts|1.3) echo 0;; 1.16) echo 1;; *) echo 5;; esac; }   # v1.6.19：/etc/hosts、DNS → Satellite → 其他（裝套件要先有 DNS 與 repo）
fcb_latest() {   # 本機可信、最新的 FCB 報告（規則同 2.8：root 擁有、別人不可寫、檔名有本機短名或 IP）
    local f bn m best=0 out="" hs=${HOST%%.*} ips=" $(hostname -I 2>/dev/null) " ip fl
    shopt -s nullglob; fl=( $FCB_REPORT_GLOB ); shopt -u nullglob
    for f in "${fl[@]}"; do
        bn=${f##*/}; m=0; [[ ${bn,,} == *"${hs,,}"* ]] && m=1
        for ip in $ips; do [[ $bn == *"_${ip}."* || $bn == *"_${ip}_"* ]] && m=1; done
        (( m )) && fcb_trusted "$f" || continue
        (( $(stat -c %Y "$f") > best )) && { best=$(stat -c %Y "$f"); out=$f; }
    done
    [[ -n $out ]] && printf '%s\n' "$out"
}
fcb_stage() {   # v1.6.19 2.8：重跑 FCB（反映前面的設定）→ 不合格項對照自動修表逐項修 → 再重跑 FCB。回傳 0＝沒有失敗
    local o=$1/fcb.out rc f l id st nm a acts=() pre=() f8=() hit="" nofix="" bad=0
    if [[ ! -f /opt/fcb/fcbrhel.sh ]]; then   # 缺資料＝跳過（不算失敗），原因列報告最上面
        echo -e "    ${C_Y}跳過：沒有 /opt/fcb/fcbrhel.sh（新機範本應該有 fcb.tgz，照 SOP 2.7 解開後重按 A）${C_0}"
        A_NOTES+=("FCB 沒自動修：沒有 /opt/fcb/fcbrhel.sh（照 SOP 2.7 解開 fcb.tgz 後重按 A）"); echo "[跳過] 2.8 FCB：沒有 /opt/fcb/fcbrhel.sh" >> "$FIXLOG"; return 3; fi
    echo -e "  ${C_C}▶${C_0} 2.8 FCB：先重跑一次（讓報告反映上面的設定）"
    rc=0; timeout 1800 bash -c "$FCB_RERUN" </dev/null >"$o" 2>&1 || rc=$?
    echo "[$( ((rc==0)) && echo 完成 || echo "失敗 rc=$rc")] 2.8 重跑 FCB（第 1 次）" >> "$FIXLOG"
    (( rc == 0 )) || { echo -e "    ${C_R}重跑 FCB 失敗 rc=$rc（/opt/fcb/fcbrhel.sh 不在或不是 root 專用？）${C_0}"; tail -n 5 "$o" | sed 's/^/    /' >> "$FIXLOG"; return 1; }
    f=$(fcb_latest) || { echo -e "    ${C_R}重跑後找不到本機 FCB 報告${C_0}"; echo "  重跑後找不到本機可信的 FCB 報告（$FCB_REPORT_GLOB）" >> "$FIXLOG"; return 1; }
    while IFS= read -r l || [[ -n $l ]]; do
        l=${l%$'\r'}; l=${l#$'\xef\xbb\xbf'}; [[ $l == *";"* ]] || continue
        IFS=';' read -r id st _ nm _ <<<"$l"; id=${id//[[:space:]]/}; st=${st//[[:space:]]/}
        nm=${nm#"${nm%%[![:space:]]*}"}; nm=${nm%"${nm##*[![:space:]]}"}
        [[ $st == Non-Compliant && $id =~ ^(TWGCB|FCB)-[0-9][0-9A-Za-z-]*$ ]] || continue
        local got=0
        for a in "${!FCB_AUTO_ID[@]}"; do [[ ${FCB_AUTO_ID[$a]} == "$id" ]] && { pre+=("${FCB_AUTO_CMD[$a]}"); got=1; }; done
        if a=$(fcbx_acts "$id" "$nm"); then for a in $a; do [[ " ${acts[*]} " == *" $a "* ]] || acts+=("$a"); done; got=1; fi
        fcb8_has "$id" && { [[ " ${f8[*]} " == *" ${id##*-} "* ]] || f8+=("${id##*-}"); got=1; }   # v1.6.24 U16：RHEL 8 公司 FCB 6 條
        if (( got )); then hit+="$id "; else nofix+="$id "; fi
    done < "$f"
    echo "  FCB 報告 $f：可自動修 $(wc -w <<<"$hit") 項${hit:+（${hit% }）}；不在自動修清單 $(wc -w <<<"$nofix") 項（照 HTML 第 6 頁人工改）" >> "$FIXLOG"
    [[ -n $hit ]] || { echo "    FCB 沒有可自動修的不合格項"; return 0; }
    echo -e "  ${C_C}▶${C_0} 2.8 FCB 逐項自動修：${hit% }"
    for a in "${pre[@]}"; do
        rc=0; timeout 1800 bash -c "$a" </dev/null >"$o" 2>&1 || rc=$?
        { echo "[$( ((rc==0)) && echo 完成 || echo "失敗 rc=$rc")] FCB 已知修法"; echo "  # $a"; tail -n 5 "$o" | sed 's/^/    /'; } >> "$FIXLOG"
        (( rc == 0 )) || bad=1
    done
    if (( ${#f8[@]} )); then
        rc=0; timeout 600 bash "$SELF" --fix-item fcb8 "${f8[@]}" </dev/null >"$o" 2>&1 || rc=$?
        { echo "[$( ((rc==0)) && echo 完成 || echo "有失敗 rc=$rc")] FCB RHEL 8 公司項（${f8[*]}）"; sed 's/^/    /' "$o" | tail -n 40; } >> "$FIXLOG"
        (( rc == 0 )) || bad=1
    fi
    if (( ${#acts[@]} )); then
        rc=0; timeout 1800 bash "$SELF" --fix-item fcb "${acts[@]}" </dev/null >"$o" 2>&1 || rc=$?
        { echo "[$( ((rc==0)) && echo 完成 || echo "有失敗 rc=$rc")] FCB 逐項（權限／模組／網路參數）"; sed 's/^/    /' "$o" | tail -n 60; } >> "$FIXLOG"
        (( rc == 0 )) || bad=1
    fi
    echo -e "  ${C_C}▶${C_0} 2.8 FCB：修完再重跑一次"
    rc=0; timeout 1800 bash -c "$FCB_RERUN" </dev/null >"$o" 2>&1 || rc=$?
    echo "[$( ((rc==0)) && echo 完成 || echo "失敗 rc=$rc")] 2.8 重跑 FCB（修完）" >> "$FIXLOG"
    (( rc == 0 )) || bad=1
    if (( bad )); then echo -e "    ${C_R}FCB 有項目沒修成（見報告自動設定紀錄）${C_0}"; else echo -e "    ${C_G}完成${C_0}"; fi
    return $bad
}
run_fix() {   # $1 = yes 不問／auto 選單 A（不問＋EDR 直接裝＋沒做到的列報告最上面）；回傳＝自動設定失敗的項數
    local all; all=$(seq -s' ' 1 ${#MENU_KEYS[@]})
    local AUTO=""; [[ $1 == auto ]] && AUTO=1
    if [[ $1 != yes && -z $AUTO ]] && ! { : </dev/tty; } 2>/dev/null; then echo "沒有終端機可確認，要自動設定請加 -y"; return 2; fi
    local WD; WD=$(mktemp -d /tmp/golive_fix_XXXX) || return 2; chmod 700 "$WD"
    trap 'rm -rf "$WD"' RETURN
    echo -e "\n${C_B}【1/3】第一次檢查（設定前）${C_0}"; echo "      … 逐項檢查中，約 1～3 分鐘；下面一項一項列出正在查什麼，結果最後一起列"
    live_start "$WD/live"; run_selected "$all" >"$WD/first.out" 2>&1; live_stop
    local first_dir=$OUT_DIR
    local i p cmd seen="" t_cmd=() t_id=() t_pr=() todo=() ids=() manual=() fcb_do=0
    for i in "${!R_ID[@]}"; do
        [[ ${R_ST[$i]} == FAIL || ${R_ST[$i]} == WARN ]] || continue
        cmd=${R_FIX[$i]}
        if [[ ${R_ID[$i]} == 2.8 && $OS_FAMILY == rhel ]]; then   # v1.6.19：2.8 交給 FCB 階段（重跑→逐項修→再重跑）；可疑報告、時間在未來這類仍人工
            if [[ $cmd =~ ^[[:space:]]*# && $cmd != *每項怎麼改見* ]]; then manual+=("${R_ID[$i]} ${R_DESC[$i]}：${R_VAL[$i]}"); else fcb_do=1; fi
            continue
        fi
        if [[ -z $cmd || $cmd =~ ^[[:space:]]*# || $cmd == *人工* || $AUTO_ALLOW != *" ${R_ID[$i]} "* ]]; then
            manual+=("${R_ID[$i]} ${R_DESC[$i]}：${R_VAL[$i]}"); continue; fi
        [[ $seen == *"<$cmd>"* ]] && continue; seen+="<$cmd>"
        t_cmd+=("$cmd"); t_id+=("${R_ID[$i]} ${R_DESC[$i]}"); t_pr+=("$(fix_prio "${R_ID[$i]}")")
    done
    [[ -n ${HOSTS_FIX:-} ]] && { t_cmd+=("$HOSTS_FIX"); t_id+=("SOP STEP 01 /etc/hosts 補一行：$HOSTS_LINE"); t_pr+=(0); }
    if [[ $OS_FAMILY == rhel ]] && local_repo_bad | grep -q .; then   # v1.6.24 U18：光碟來源沒掛 → 先停用，Satellite 註冊、裝套件才不會被它拖垮
        t_cmd+=("bash '$SELF' --fix-item localrepo"); t_id+=("停用沒掛載的本機光碟來源：$(local_repo_bad | cut -d'|' -f2 | paste -sd'、' -)（dnf 才不會整個失敗）"); t_pr+=(0); fi
    if [[ -n $AUTO ]]; then   # root 密碼（使用者 12-04 定只在選單 A 做）：環境判斷不出來就傳 UNKNOWN，由 --fix-item 跳過並寫報告
        t_cmd+=("bash '$SELF' --fix-item rootpw $( [[ -z ${GL_ENV_GUESSED:-}${GL_A_NOENV:-} ]] && echo "$GOLIVE_ENV" || echo UNKNOWN )")
        t_id+=("root 密碼設成 golive_site.conf 的$( [[ -n ${GL_ENV_GUESSED:-} ]] && echo "（環境判斷不出來，會跳過）" || { [[ $GOLIVE_ENV == UAT ]] && echo 測試機 || echo 正式機; } )密碼（值不顯示）"); t_pr+=(5)
    fi
    for p in 0 1 5; do for i in "${!t_cmd[@]}"; do [[ ${t_pr[$i]} == "$p" ]] && { todo+=("${t_cmd[$i]}"); ids+=("${t_id[$i]}"); }; done; done
    local rps gated=""
    rps=$(root_pw_state)   # 老賈 12-04：root 已被別人改過（可能已交 PAM）或紀錄檔壞掉 → 選單 A／-y 不做任何自動設定，只檢查出報告；有人在（-F 互動）就警告、讓人決定
    if [[ -z $AUTO && $1 != yes ]] && [[ $rps == changed_since* || $rps == "unknown mark=1"* ]]; then
        echo -e "${C_Y}注意：${rps#* * }。這台可能已上線並交 PAM，下面的自動設定可能跟現況衝突，請確認後再回答${C_0}"
    fi
    if [[ -n $AUTO || $1 == yes ]]; then
        if [[ $rps == changed_since* || $rps == "unknown mark=1"* ]]; then
            echo "[略過] 因 root 密碼狀態，原本可自動設定的 ${#todo[@]} 項$( (( fcb_do )) && echo "＋FCB 逐項" )都沒做：${ids[*]}" > "$WD/gated.txt"
            A_NOTES+=("這台沒做任何自動設定（只檢查；原本可自動設定的 ${#ids[@]} 項都略過）：${rps#* * }。root 可能已交 PAM 回收，自動改設定可能跟現況衝突；要重做請先確認再人工處理")
            gated=1; todo=(); ids=(); fcb_do=0
            echo -e "${C_Y}root 密碼狀態：${rps#* * } → 不做任何自動設定，只檢查出報告${C_0}"
        fi
    fi
    echo -e "設定前：FAIL $CNT_FAIL／WARN $CNT_WARN；可自動設定 ${#todo[@]} 項$( (( fcb_do )) && echo "＋FCB 逐項" )、要人工 ${#manual[@]} 項（設定前報告：$first_dir）"
    for i in "${!todo[@]}"; do echo "  [$((i+1))] ${ids[$i]}"; echo "      ${todo[$i]}"; done
    (( fcb_do )) && echo "  [FCB] 2.8 重跑 FCB → 不合格項裡在自動修清單的逐項修 → 再重跑"
    if (( ${#todo[@]} == 0 && ! fcb_do )) && [[ -z $AUTO ]]; then cat "$WD/first.out"; echo -e "\n沒有可自動設定的項目，以上就是完整檢查結果（報告：$first_dir）。"; [[ $1 != yes ]] && edr_offer "$all"; return 0; fi
    if [[ $1 != yes && -z $AUTO ]]; then
        local ans; read -r -p "以上 ${#todo[@]} 項$( (( fcb_do )) && echo "＋FCB 逐項" )會改這台的設定（請確認已有 VM snapshot），要執行嗎？(y/N) " ans </dev/tty || ans=n
        [[ $ans == y || $ans == Y ]] || { cat "$WD/first.out"; echo -e "\n不做自動設定，這台設定沒有被改。以上就是完整檢查結果（報告：$first_dir）。"; edr_offer "$all"; return 0; }
    fi
    FIXLOG="$WD/fixlog"; : > "$FIXLOG"
    local BK="/root/golive_backup_$(date +%Y%m%d_%H%M%S)" f
    mkdir -p "$BK" && chmod 700 "$BK" || { echo "建不了備份資料夾 $BK，中止，什麼都沒改"; return 2; }
    for f in "$CHRONY_CONF" /etc/chrony.d /etc/rsyslog.conf /etc/rsyslog.d "$SNMP_CONF" "$BASHRC" /etc/apt/apt.conf.d /etc/profile.d /etc/logrotate.d /etc/hosts /etc/systemd/system.conf /etc/resolv.conf /etc/NetworkManager/conf.d /etc/selinux/config /etc/sudoers /etc/sudoers.d /etc/postfix/main.cf \
             /etc/ssh/sshd_config /etc/sysconfig/sshd /etc/modprobe.d /etc/sysctl.conf /etc/sysctl.d /etc/dconf/db/local.d /etc/yum.repos.d; do
        [[ -e $f ]] || continue
        cp -a --parents "$f" "$BK/" || { echo "備份 $f 失敗（磁碟滿？），中止，什麼都沒改"; return 2; }
    done
    crontab -l -u root > "$BK/crontab.root" 2>/dev/null || : > "$BK/crontab.root"
    echo -e "\n${C_B}【2/3】自動設定${C_0}（設定檔已備份到 $BK）"
    { echo "設定前報告：$first_dir"; echo "設定前備份：$BK（各項另有自己的備份 /root/golive_backup_fix_<項目>_<時間>）"
      echo "還原方式：cp -a $BK/etc/. /etc/ ； crontab $BK/crontab.root ； 再重啟 chronyd/rsyslog/snmpd/sshd（root 密碼、Satellite 註冊、裝的套件不會因此還原）"
      echo "          這次新建的檔要另外刪：/etc/sysctl.d/99-zz-golive-fcb.conf、/etc/modprobe.d/<模組>.conf、/etc/NetworkManager/conf.d/90-dns-none.conf（備份裡沒有的就是新建的）"; echo; } >> "$FIXLOG"
    local rc nf=0 nskip=0 nok=0 last
    for i in "${!todo[@]}"; do
        echo -e "  ${C_C}▶${C_0} ${ids[$i]}"
        local t0=$SECONDS; rc=0; timeout 1800 bash -c "${todo[$i]}" </dev/null >"$WD/out" 2>&1 || rc=$?
        last=$(grep -v '^[[:space:]]*$' "$WD/out" | tail -n 1)
        if (( rc == 3 )) && [[ $last == SKIP：* ]]; then   # v1.6.19：缺資料跳過（不算失敗），原因列到報告最上面
            echo -e "    ${C_Y}跳過：${last#SKIP：}${C_0}"; ((nskip++)); A_NOTES+=("${last#SKIP：}")
            { echo "[跳過] ${ids[$i]}"; echo "  # ${todo[$i]}"; echo "    ${last#SKIP：}"; } >> "$FIXLOG"; continue; fi
        if (( rc == 0 )); then echo -e "    ${C_G}完成${C_0}"; ((nok++))
        else echo -e "    ${C_R}失敗 rc=$rc${C_0}$( (( (rc == 124 || rc == 137) && SECONDS - t0 >= 1790 )) && echo "（超過 30 分鐘被中止）" )"; ((nf++))   # v1.6.21：原因印到畫面（最後 3 行，先去色碼與進度行）
             [[ -s $WD/out ]] && sed -E 's/\x1b\[[0-9;?]*[ -\/]*[@-~]//g' "$WD/out" | grep -v -e '^[[:space:]]*$' -e '^      … ' | tail -n 3 | tr -d '\000-\010\013-\037\177' | sed 's/^/      /'; fi
        { echo "[$( ((rc==0)) && echo 完成 || echo "失敗 rc=$rc")] ${ids[$i]}"; echo "  # ${todo[$i]}"
          [[ -s $WD/out ]] && tail -n 20 "$WD/out" | sed 's/^/    /'; } >> "$FIXLOG"
    done
    if (( fcb_do )); then fcb_stage "$WD"; case $? in 0) ((nok++));; 3) ((nskip++));; *) ((nf++));; esac; fi
    if (( ${#manual[@]} > 0 )); then { echo; echo "要人工處理（本工具不自動改）："; printf '  - %s\n' "${manual[@]}"; } >> "$FIXLOG"; fi
    [[ -n $gated && -f $WD/gated.txt ]] && cat "$WD/gated.txt" >> "$FIXLOG"
    if [[ -n $gated ]]; then :   # 只檢查：EDR 也不裝
    elif [[ -n $AUTO ]]; then EDR_AUTO_OUT="$WD/edr.out" edr_auto; (( $? == 2 )) && ((nf++))   # R_* 還是第一次檢查的結果；2＝真的裝失敗，算進失敗項數
    elif [[ $1 != yes ]]; then edr_offer ""; fi   # EDR 要選群組，不能走白名單自動做，有人在才問
    echo -e "\n${C_B}【3/3】設定後再檢查（最終報告）${C_0}"
    run_selected "$all"
    FIXLOG=""
    echo -e "自動設定：完成 $nok 項、跳過 $nskip 項、失敗 $nf 項$( (( fcb_do )) && echo "（含 FCB 階段）" )；要人工 ${#manual[@]} 項（清單在報告最上面）"
    if (( ${#A_NOTES[@]} )); then echo -e "${C_Y}選單 A 沒做到的項目（也列在報告最上面）：${C_0}"; a_notes_text; fi
    # 給選單 A 讀（重開機前印報告位置與雜湊值）：只寫 root 擁有、別人不可寫、不是連結的檔
    if [[ -n ${GL_A_RESULT:-} && -f $GL_A_RESULT && ! -L $GL_A_RESULT && $(stat -c %u "$GL_A_RESULT") == 0 ]] && (( (8#$(stat -c %a "$GL_A_RESULT") & 8#022) == 0 )); then
        local _rp; _rp=$(root_pw_state 2>/dev/null | head -n 1); _rp=${_rp%% *}; [[ $_rp =~ ^(set_by_golive|changed_since|unknown)$ ]] || _rp=unknown
        calc_verdict
        local _cc=$'[\001-\037\177]'   # 值裡不留換行等控制字元（呼叫端一行一個 KEY=VALUE）
        { printf 'OUT_DIR=%s\nTGZ=%s\nSUMS=%s\nFAIL=%s\nFIXFAIL=%s\nGATED=%s\n' "${OUT_DIR//$_cc/}" "${TGZ//$_cc/}" "${SUMS//$_cc/}" "$CNT_FAIL" "$nf" "${gated:-0}"
          printf 'GL_VER=%s\nVERDICT=%s\nWARN=%s\nINFO=%s\nPASS=%s\nNA=%s\nSOP_FAIL=%s\nSOP_WARN=%s\nSOP_NOTRUN=%s\nREQ_FAIL=%s\nREQ_WARN=%s\n' "$GL_VER" "$VERDICT" "$CNT_WARN" "$CNT_INFO" "$CNT_PASS" "$CNT_NA" "$V_SF" "$V_SW" "$V_SN" "$V_QF" "$V_QW"
          printf 'ENV=%s\nENV_GUESSED=%s\nROOT_PW_STATE=%s\nTICKET=%s\nHOST=%s\nMANUAL=%s\nA_NOTES=%s\n' "$GOLIVE_ENV" "${GL_ENV_GUESSED:-0}" "$_rp" "${TICKET:-}" "$(tr -cd 'A-Za-z0-9._-' <<<"$HOST")" "${#manual[@]}" "${#A_NOTES[@]}"
        } > "$GL_A_RESULT"; fi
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
    echo -e "${C_B} 伺服器上線前檢查 v$GL_VER${C_0}   主機 ${HOST}   ${OS_NAME} [${OS_FAMILY}]"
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
            run_selected "$picks"; edr_offer "$picks"; EDR_OFFERED=""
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
GOLIVE_ENV=${GOLIVE_ENV:-}; _A=(); A_NOTES=()
while (($#)); do case $1 in -e|--env) GOLIVE_ENV=$2; shift 2 || shift;; -r|--req) REQ_FILE=$2; shift 2 || shift;; -t|--ticket) TICKET=${2//[[:space:]]/}; shift 2 || shift;; -m|--memo) TEST_NOTE=$2; shift 2 || shift;; *) _A+=("$1"); shift;; esac; done
set -- "${_A[@]}"
GOLIVE_ENV=${GOLIVE_ENV^^}
# ============================================================
# v1.6.18 第一批自動設定（使用者 2026-12-03：「我的本意是 設定＋檢查」）
#   bash 本檔 --fix-item <dns|firewall|selinux|sysacct|mail|snmp-public|telnet>
#   -F／選單 A 經白名單呼叫；每項先自己備份要改的檔（/root/golive_backup_fix_<項>_<時間>），改完驗證，驗證失敗還原
# ============================================================
# ---- v1.6.19 共用小函式 ----
ROOTPW_MARK=/root/.golive_rootpw   # v1.6.19（老賈 12-04）：golive 設過 root 密碼的紀錄；只記時間、shadow 第 3 欄（最後改密碼日）、machine-id、版號，不記密碼或雜湊
root_shadow_f() { awk -F: -v n="$1" '$1=="root"{print $n; exit}' /etc/shadow 2>/dev/null; }   # 直接讀本機 /etc/shadow（不走 NSS／SSSD）
root_pw_state() {   # 只讀。印一行「狀態 mark=0|1 原因」：set_by_golive／changed_since／unknown；mark=1＝紀錄檔存在（或曾存在但壞掉）→ 選單 A 當已回收
    local m=$ROOTPW_MARK rec cur pm mid h
    [[ $EUID -eq 0 ]] || { echo "unknown mark=1 不是 root，讀不到紀錄檔與 /etc/shadow，無法確認"; return 0; }
    if [[ ! -e $m && ! -L $m ]]; then echo "unknown mark=0 沒有紀錄檔（golive 沒設過 root 密碼，或紀錄被刪），無法確認"; return 0; fi
    pm=$(stat -c %a "$m" 2>/dev/null); [[ $pm =~ ^[0-7]+$ ]] || pm=777
    if [[ -L $m || ! -f $m || $(stat -c %u "$m" 2>/dev/null) != 0 ]] || (( 8#$pm & 8#077 )); then
        echo "unknown mark=1 紀錄檔 $m 不是 root 擁有的一般檔、或權限不是 600（可能被動過），無法確認"; return 0; fi
    rec=$(sed -n 's/^SHADOW_LASTCHG=\([0-9]\{1,6\}\)$/\1/p' "$m" 2>/dev/null | head -n 1)
    [[ -n $rec ]] || { echo "unknown mark=1 紀錄檔 $m 讀不到或格式不對，無法確認"; return 0; }
    mid=$(sed -n 's/^MACHINE_ID=//p' "$m" | head -n 1)
    if [[ -n $mid && -s /etc/machine-id && $mid != "$(cat /etc/machine-id)" ]]; then   # 範本殘留的紀錄（從別台 clone 來）＝這台沒被 golive 設過
        echo "unknown mark=0 紀錄檔是別台機器留下的（machine-id 不同，可能是範本殘留），當作這台沒設過"; return 0; fi
    cur=$(root_shadow_f 3); h=$(root_shadow_f 2)
    [[ $cur =~ ^[0-9]+$ ]] || { echo "unknown mark=1 讀不到 /etc/shadow 裡 root 的最後改密碼日，無法確認"; return 0; }
    if [[ -z $h || $h == [\!*]* ]]; then echo "changed_since mark=1 root 帳號在 golive 設定後被鎖住或密碼被拿掉，可能已交 PAM 回收"; return 0; fi
    if [[ $cur == "$rec" ]]; then echo "set_by_golive mark=1 root 密碼還是 golive 設的（$(sed -n 's/^SET_AT=//p' "$m" | head -n 1)；同一天內又被改過分辨不出來）"
    else echo "changed_since mark=1 root 密碼在 golive 設定後被改過（紀錄的最後改密碼日 $rec、現在 $cur），可能已交 PAM 回收"; fi
}
root_pw_mark() {   # root 密碼設好（或確認已是設定值）後留紀錄；已是 set_by_golive 就不重寫。原子替換，失敗不動舊檔
    local d t
    [[ $(root_pw_state) == set_by_golive* ]] && return 0
    [[ -d $ROOTPW_MARK && ! -L $ROOTPW_MARK ]] && { echo "$ROOTPW_MARK 是資料夾，紀錄檔寫不進去（請人工看）"; return 1; }
    d=$(root_shadow_f 3)
    [[ $d =~ ^[0-9]+$ ]] || { echo "/etc/shadow 的最後改密碼日是空的，紀錄檔沒寫"; return 1; }
    t=$(umask 077; mktemp /root/.golive_rootpw.XXXX) || { echo "紀錄檔建不起來（/root 不能寫？）"; return 1; }
    if printf '# golive_check：root 密碼由本工具設定的紀錄（不含密碼或雜湊；給之後判斷 root 是否已被改過／交 PAM）\nSET_AT=%s\nSHADOW_LASTCHG=%s\nMACHINE_ID=%s\nTOOL_VERSION=%s\n' "$(date '+%FT%T%z')" "$d" "$(cat /etc/machine-id 2>/dev/null)" "$GL_VER" > "$t" \
       && chown 0:0 "$t" && chmod 600 "$t" && mv -Tf -- "$t" "$ROOTPW_MARK"; then
        echo "已留紀錄 $ROOTPW_MARK（設定時間、最後改密碼日 $d、machine-id、工具版號；不含密碼）"
    else rm -f -- "$t"; echo "紀錄檔 $ROOTPW_MARK 寫不進去（磁碟滿？）"; return 1; fi
}
root_pw_same() {   # $1＝密碼：用 shadow 裡同一個 salt 重算比對（openssl passwd，密碼走 stdin 不進 ps）；比不了（yescrypt、rounds=、沒 openssl）回 1＝當作不同
    local h a; h=$(getent shadow root | cut -d: -f2)
    [[ $h =~ ^\$([156])\$([^\$]+)\$ ]] || return 1
    a=${BASH_REMATCH[1]}; [[ ${BASH_REMATCH[2]} == rounds=* ]] && return 1
    command -v openssl >/dev/null || return 1
    [[ $(printf '%s\n' "$1" | openssl passwd -"$a" -salt "${BASH_REMATCH[2]}" -stdin 2>/dev/null) == "$h" ]]
}

# ---- 2.8 FCB 逐項自動修第一批（v1.6.19）----
# 對照表：項次後 4 碼（TWGCB-01-012 = RHEL 9 版）|項目名稱（FCB 報告第 4 欄，RHEL 8 項次不同時靠名稱對）|動作（空白分隔）
#   只收：低風險、改完可以馬上驗證、可以還原的。帳號密碼、PAM、sshd、掛載選項、稽核規則、服務停用都不在這批
#   動作：own:<檔>:<擁有者>:<可接受群組,…>  mode:<檔>:<最高權限 3 碼>  mod:<核心模組>  sysctl:<鍵>=<值>  rp:<鍵>=<值>（只在單一網卡時做）  grub
FCBX=(
 '0001|cramfs檔案系統|mod:cramfs'            '0002|squashfs檔案系統|mod:squashfs'      '0003|udf檔案系統|mod:udf'
 '0031|USB儲存裝置|mod:usb-storage'
 '0038|開機載入程式設定檔之所有權|grub'       '0039|開機載入程式設定檔之權限|grub'
 '0043|記憶體位址空間配置隨機載入|sysctl:kernel.randomize_va_space=2'
 '0045|/etc/passwd檔案所有權|own:/etc/passwd:root:root'        '0046|/etc/passwd檔案權限|mode:/etc/passwd:644'
 '0047|/etc/shadow檔案所有權|own:/etc/shadow:root:root,shadow'  '0048|/etc/shadow檔案權限|mode:/etc/shadow:000'
 '0049|/etc/group檔案所有權|own:/etc/group:root:root'          '0050|/etc/group檔案權限|mode:/etc/group:644'
 '0051|/etc/gshadow檔案所有權|own:/etc/gshadow:root:root,shadow' '0052|/etc/gshadow檔案權限|mode:/etc/gshadow:000'
 '0053|/etc/passwd-檔案所有權|own:/etc/passwd-:root:root'      '0054|/etc/passwd-檔案權限|mode:/etc/passwd-:644'
 '0055|/etc/shadow-檔案所有權|own:/etc/shadow-:root:root,shadow' '0056|/etc/shadow-檔案權限|mode:/etc/shadow-:000'
 '0057|/etc/group-檔案所有權|own:/etc/group-:root:root'        '0058|/etc/group-檔案權限|mode:/etc/group-:644'
 '0059|/etc/gshadow-檔案所有權|own:/etc/gshadow-:root:root,shadow' '0060|/etc/gshadow-檔案權限|mode:/etc/gshadow-:000'
 '0109|所有網路介面禁止傳送ICMP重新導向封包|sysctl:net.ipv4.conf.all.send_redirects=0'
 '0110|預設網路介面禁止傳送ICMP重新導向封包|sysctl:net.ipv4.conf.default.send_redirects=0'
 '0111|所有網路介面阻擋來源路由封包|sysctl:net.ipv4.conf.all.accept_source_route=0 sysctl:net.ipv6.conf.all.accept_source_route=0'
 '0112|預設網路介面阻擋來源路由封包|sysctl:net.ipv4.conf.default.accept_source_route=0 sysctl:net.ipv6.conf.default.accept_source_route=0'
 '0113|所有網路介面阻擋ICMP重新導向封包|sysctl:net.ipv4.conf.all.accept_redirects=0 sysctl:net.ipv6.conf.all.accept_redirects=0'
 '0114|預設網路介面阻擋ICMP重新導向封包|sysctl:net.ipv4.conf.default.accept_redirects=0 sysctl:net.ipv6.conf.default.accept_redirects=0'
 '0115|所有網路介面阻擋安全之ICMP重新導向封包|sysctl:net.ipv4.conf.all.secure_redirects=0'
 '0116|預設網路介面阻擋安全之ICMP重新導向封包|sysctl:net.ipv4.conf.default.secure_redirects=0'
 '0117|所有網路介面記錄可疑封包|sysctl:net.ipv4.conf.all.log_martians=1'
 '0118|預設網路介面記錄可疑封包|sysctl:net.ipv4.conf.default.log_martians=1'
 '0119|不回應ICMP廣播要求|sysctl:net.ipv4.icmp_echo_ignore_broadcasts=1'
 '0120|忽略偽造之ICMP錯誤訊息|sysctl:net.ipv4.icmp_ignore_bogus_error_responses=1'
 '0121|所有網路介面啟用逆向路徑過濾功能|rp:net.ipv4.conf.all.rp_filter=1'
 '0122|預設網路介面啟用逆向路徑過濾功能|rp:net.ipv4.conf.default.rp_filter=1'
 '0123|TCP SYN cookies|sysctl:net.ipv4.tcp_syncookies=1'
 '0124|所有網路介面阻擋IPv6路由器公告訊息|sysctl:net.ipv6.conf.all.accept_ra=0'
 '0125|預設網路介面阻擋IPv6路由器公告訊息|sysctl:net.ipv6.conf.default.accept_ra=0'
 '0126|DCCP協定|mod:dccp' '0127|SCTP協定|mod:sctp' '0128|RDS協定|mod:rds' '0129|TIPC協定|mod:tipc'
)
FCB_SYSCTL_FILE=/etc/sysctl.d/99-zz-golive-fcb.conf   # 檔名排最後＝最後套用、蓋過別的檔
fcbx_acts() {   # $1 項次 $2 名稱 → 印對照到的動作（沒有＝空）；RHEL 9 版項次直接對，其他版本用名稱對
    local e id nm
    for e in "${FCBX[@]}"; do
        IFS='|' read -r id nm _ <<<"$e"
        if [[ $1 == "TWGCB-01-012-$id" || ( -n $2 && $2 == "$nm" ) ]]; then printf '%s\n' "${e#*|*|}"; return 0; fi
    done; return 1
}
fcb_act_ok() {   # 動作字串必須是對照表裡有的（--fix-item fcb 不接受表外的任意動作）
    local e a; for e in "${FCBX[@]}"; do for a in ${e#*|*|}; do [[ $a == "$1" ]] && return 0; done; done; return 1
}
fcb_act() {   # 做一個動作：先備份、改、驗證，沒過就還原。印一行結果
    local a=$1 f o g m cur nm bk k v old ff l
    fcb_act_ok "$a" || { echo "  ✗ $a 不在自動修對照表，不做"; return 1; }
    case $a in
    own:*)   IFS=: read -r _ f o g <<<"$a"
        [[ -e $f ]] || { echo "  - $f 不存在，略過"; return 0; }
        [[ -L $f ]] && { echo "  ✗ $f 是連結，不改"; return 1; }
        cur=$(stat -c '%U:%G' "$f"); [[ ${cur%%:*} == "$o" && ",$g," == *",${cur#*:},"* ]] && { echo "  ✓ $f 擁有者已是 $cur"; return 0; }
        chown "$o:${g%%,*}" "$f" && [[ $(stat -c '%U:%G' "$f") == "$o:${g%%,*}" ]] && { echo "  ✓ $f 擁有者 $cur → $o:${g%%,*}（還原：chown $cur $f）"; return 0; }
        chown "$cur" "$f"; echo "  ✗ $f 擁有者改不了，已還原 $cur"; return 1 ;;
    mode:*)  IFS=: read -r _ f m <<<"$a"
        [[ -e $f ]] || { echo "  - $f 不存在，略過"; return 0; }
        [[ -L $f ]] && { echo "  ✗ $f 是連結，不改"; return 1; }
        cur=$(stat -c %a "$f"); nm=$(printf '%03o' $(( 8#$cur & 8#$m & 8#777 )))
        (( (8#$cur & ~8#$m & 8#7777) == 0 )) && { echo "  ✓ $f 權限 $cur 已符合（≤$m）"; return 0; }
        chmod "$nm" "$f" && (( 8#$(stat -c %a "$f") == 8#$nm )) && { echo "  ✓ $f 權限 $cur → $nm（還原：chmod $cur $f）"; return 0; }
        chmod "$cur" "$f"; echo "  ✗ $f 權限改不了，已還原 $cur"; return 1 ;;
    grub)   local gf rc=0; for gf in /boot/grub2/grub.cfg /boot/grub2/grubenv /boot/grub2/user.cfg; do
            [[ -e $gf ]] || continue
            [[ -L $gf ]] && { echo "  ✗ $gf 是連結（UEFI？），不改，請人工照 FCB 說明改 /etc/fstab 的 /boot/efi 選項"; rc=1; continue; }
            [[ $(stat -f -c %T "$gf" 2>/dev/null) == msdos || $(stat -f -c %T "$gf" 2>/dev/null) == vfat ]] && { echo "  ✗ $gf 在 FAT（UEFI），權限要改 /etc/fstab 掛載選項，不自動改"; rc=1; continue; }
            fcb_act_raw_own "$gf" root root || rc=1; fcb_act_raw_mode "$gf" 600 || rc=1
        done; return $rc ;;
    mod:*)  m=${a#mod:}; [[ $m =~ ^[a-z0-9_-]+$ ]] || return 1
        f=/etc/modprobe.d/$m.conf; [[ -L $f ]] && { echo "  ✗ $f 是連結，不改"; return 1; }
        bk=$FCB_TMP/mod_$m; mkdir -p "$bk" && { [[ ! -e $f ]] || cp -a --parents "$f" "$bk/"; } || return 1
        [[ -s $f && -n $(tail -c1 "$f") ]] && echo >> "$f"   # 檔尾沒換行先補，不黏行
        { grep -qE "^[[:space:]]*install[[:space:]]+$m[[:space:]]+/bin/(true|false)" "$f" 2>/dev/null || echo "install $m /bin/true"
          grep -qE "^[[:space:]]*blacklist[[:space:]]+$m([[:space:]]|$)" "$f" 2>/dev/null || echo "blacklist $m"; } > "$f.golive_add" \
          && cat "$f.golive_add" >> "$f" && chmod 644 "$f"; rm -f "$f.golive_add"
        if modprobe -n -v "$m" 2>&1 | grep -Eq 'install /bin/(true|false)'; then
            l=""; lsmod 2>/dev/null | awk '{print $1}' | grep -qx "${m//-/_}" && { rmmod "${m//-/_}" 2>/dev/null && l="，已卸載" || l="，目前載入中、重開機後生效"; }
            echo "  ✓ 模組 $m 已停用（$f$l；還原：刪掉 $f 裡這兩行）"; return 0; fi
        if [[ -e $bk$f ]]; then cp -a "$bk$f" "$f"; else rm -f "$f"; fi
        echo "  ✗ 模組 $m 停用驗證沒過（modprobe -n -v $m 沒出現 install /bin/true），已還原"; return 1 ;;
    sysctl:*|rp:*) k=${a#*:}; v=${k#*=}; k=${k%%=*}
        [[ $k =~ ^[a-z0-9_.]+$ && $v =~ ^[0-9]+$ ]] || return 1
        if [[ $a == rp:* ]] && (( $(ip -4 -o addr show up scope global 2>/dev/null | awk '{print $2}' | grep -Ev '^(docker|veth|virbr|br-|cni|flannel|cali)' | sort -u | wc -l) > 1 )); then
            echo "  - $k：有 IP 的網卡不只一張，嚴格逆向路徑過濾可能擋掉不對稱路由的封包，略過（人工評估）"; return 0; fi
        old=$(sysctl -n "$k" 2>/dev/null) || { [[ $k == net.ipv6.* ]] && { echo "  - $k 不存在（IPv6 關閉），略過"; return 0; }; echo "  ✗ $k 不存在"; return 1; }
        bk=$FCB_TMP/sysctl_$k; mkdir -p "$bk" && cp -a --parents /etc/sysctl.conf /etc/sysctl.d "$bk/" 2>/dev/null; [[ -d $bk/etc/sysctl.d ]] || return 1
        # 別的檔把同一個鍵設成別的值 → 註解掉（FCB 也會檢查設定檔），我們的檔放最後
        local kr=${k//./\\.} wok=1
        for ff in /etc/sysctl.conf /etc/sysctl.d/*.conf; do   # 只註解「值不一樣」的那幾行（同一檔可能前面 0 後面 1）
            [[ -f $ff && ! -L $ff && $ff != "$FCB_SYSCTL_FILE" ]] || continue
            grep -Eq "^[[:space:]]*$kr[[:space:]]*=" "$ff" || continue
            grep -Ev "^[[:space:]]*$kr[[:space:]]*=[[:space:]]*$v[[:space:]]*$" "$ff" | grep -Eq "^[[:space:]]*$kr[[:space:]]*=" || continue
            sed -i -E "/^[[:space:]]*$kr[[:space:]]*=[[:space:]]*$v[[:space:]]*$/! s/^([[:space:]]*$kr[[:space:]]*=)/#golive-fcb# \1/" "$ff" && echo "    （$ff 裡 $k 設成別的值，已註解）" || wok=0
        done
        { touch "$FCB_SYSCTL_FILE" && chmod 644 "$FCB_SYSCTL_FILE" && sed -i -E "/^[[:space:]]*$kr[[:space:]]*=/d" "$FCB_SYSCTL_FILE" && echo "$k = $v" >> "$FCB_SYSCTL_FILE" \
          && grep -qx "$kr = $v" "$FCB_SYSCTL_FILE"; } || wok=0   # 寫不進檔（磁碟滿）＝重開機會失效，不能算成功
        if (( wok )) && sysctl -q -w "$k=$v" >/dev/null 2>&1 && [[ $(sysctl -n "$k" 2>/dev/null) == "$v" ]]; then
            [[ $k == net.ipv4.* ]] && sysctl -q -w net.ipv4.route.flush=1 >/dev/null 2>&1
            echo "  ✓ $k $old → $v（寫在 $FCB_SYSCTL_FILE）"; return 0; fi
        cp -a "$bk/etc/sysctl.conf" /etc/sysctl.conf 2>/dev/null; cp -a "$bk/etc/sysctl.d/." /etc/sysctl.d/ 2>/dev/null   # 只還原這個動作之前的樣子
        [[ -e $bk$FCB_SYSCTL_FILE ]] || rm -f "$FCB_SYSCTL_FILE"
        sysctl -q -w "$k=$old" >/dev/null 2>&1; echo "  ✗ $k 設不成 $v，已還原 $old"; return 1 ;;
    esac
}
fcb_act_raw_own()  { local c; c=$(stat -c '%U:%G' "$1"); [[ $c == "$2:$3" ]] && return 0; chown "$2:$3" "$1" && echo "  ✓ $1 擁有者 $c → $2:$3（還原：chown $c $1）" || { echo "  ✗ $1 擁有者改不了"; return 1; }; }
fcb_act_raw_mode() { local c n; c=$(stat -c %a "$1"); n=$(printf '%o' $(( 8#$c & 8#$2 ))); [[ $n == "$c" ]] && return 0; chmod "$n" "$1" && echo "  ✓ $1 權限 $c → $n（還原：chmod $c $1）" || { echo "  ✗ $1 權限改不了"; return 1; }; }

# ---------- v1.6.24 U16：RHEL 8 公司 FCB 6 條（判定照 /opt/fcb/FCB-01-002_RHEL/FCB-01-002-00{07,08,09,16,19,20}.sh；12-09 007T 手動這樣改 6 條全 Compliant）----------
#   本檔全域 umask 077：這裡新建的目錄／檔一律明講 755／644／440，不然 gdm、一般使用者讀不到（檢核 12-09）
FCB8_IDS=" 0007 0008 0009 0016 0019 0020 "
fcb8_has() { [[ $OS_FAMILY == rhel && $OS_VER == 8 && $1 == FCB-01-002-* && $FCB8_IDS == *" ${1##*-} "* ]]; }
fcb8_restore() {   # $1 檔：從 FCB8_BK 還原；備份裡沒有＝原本不存在 → 刪掉
    if [[ -n ${FCB8_BK:-} && -e $FCB8_BK$1 ]]; then cp -a "$FCB8_BK$1" "$1"; else rm -f "$1"; fi
    command -v restorecon >/dev/null && [[ -e $1 ]] && restorecon "$1" 2>/dev/null; return 0
}
fcb8_regular() {   # 不存在，或是一般檔（不是連結、目錄、裝置）才改
    [[ ! -e $1 && ! -L $1 ]] && return 0
    [[ -f $1 && ! -L $1 ]] || { echo "  ✗ $1 不是一般檔（連結／目錄／裝置），不改"; return 1; }
}
fcb8_line() {   # $1 檔 $2 整行：已有一模一樣的行就不加；檔尾沒換行先補
    local f=$1 l=$2
    fcb8_regular "$f" || return 1
    grep -qxF -- "$l" "$f" 2>/dev/null && return 0
    { [[ ! -s $f || -z $(tail -c1 "$f") ]] || echo >> "$f"; } && printf '%s\n' "$l" >> "$f" && chmod 644 "$f" || return 1
    command -v restorecon >/dev/null && restorecon "$f" 2>/dev/null; return 0
}
fcb8_ini() {   # $1 檔 $2 段落名 $3 key $4 value [$5=keep：key 已有就不改值]。段落沒有就加在檔尾；key 有就改值，沒有就加在段落最後；同名段落重複時每段都改
    local f=$1 d=${1%/*} t in
    fcb8_regular "$f" || return 1
    [[ -d $d ]] || { ( umask 022; mkdir -p "$d" ) && { command -v restorecon >/dev/null && restorecon -R "$d" 2>/dev/null; :; }; } || { echo "  ✗ 建不了 $d"; return 1; }
    in=$f; [[ -e $f ]] || in=/dev/null
    t=$(mktemp "$d/.golive_ini.XXXX") || return 1
    awk -v s="[$2]" -v k="$3" -v v="$4" -v keep="${5:-}" '
        function flush() { if (insec && !done) print k "=" v; done = 1 }
        { line = $0; sub(/\r$/, "", line); t = line; gsub(/^[ \t]+|[ \t]+$/, "", t) }
        t ~ /^\[/ { if (insec) flush(); insec = (t == s); if (insec) { seen = 1; done = 0; print s } else print line; next }
        insec && index(t, k) == 1 && substr(t, length(k) + 1) ~ /^[ \t]*=/ { if (!done) { print (keep == "keep" ? t : k "=" v); done = 1 }; next }
        { print line }
        END { if (insec) flush(); if (!seen) { print s; print k "=" v } }' "$in" > "$t" \
      && chmod 644 "$t" && mv -f "$t" "$f" || { rm -f "$t"; echo "  ✗ $f 寫不進去"; return 1; }
    command -v restorecon >/dev/null && restorecon "$f" 2>/dev/null; return 0
}
fcb8_one() {   # 修一條並驗證；沒過就把這一條動到的檔還原。印一行結果
    local f t want cur x
    case $1 in
    0007) f=/etc/modprobe.d/blacklist.conf
        fcb8_line "$f" "blacklist uvcvideo" && grep -qx 'blacklist uvcvideo' "$f" && { echo "  ✓ 0007 攝影機（uvcvideo）停用：$f"; return 0; } ;;
    0008) f=/etc/modprobe.d/blacklist.conf
        fcb8_line "$f" "install firewire-core /bin/false" && fcb8_line "$f" "blacklist firewire-core" \
          && grep -qx 'install firewire-core /bin/false' "$f" && grep -qx 'blacklist firewire-core' "$f" && { echo "  ✓ 0008 IEEE1394（firewire-core）停用：$f"; return 0; } ;;
    0009) f=/etc/modprobe.d/bluetooth.conf
        fcb8_line "$f" "install bluetooth /bin/false" && grep -qx 'install bluetooth /bin/false' "$f" && { echo "  ✓ 0009 藍牙停用：$f"; return 0; } ;;
    0016) f=/etc/dconf/db/local.d/00-disable-CAD
        fcb8_ini "$f" org/gnome/settings-daemon/plugins/media-keys logout "''" \
          && grep -qxF '[org/gnome/settings-daemon/plugins/media-keys]' "$f" && grep -qxF "logout=''" "$f" && { echo "  ✓ 0016 GUI 停用 Ctrl+Alt+Del：$f"; return 0; } ;;
    0020) f=/etc/dconf/db/local.d/01-banner-message
        fcb8_ini "$f" org/gnome/login-screen banner-message-enable true && fcb8_ini "$f" org/gnome/login-screen banner-message-text "'Authorized use only'" keep \
          && grep -qxF '[org/gnome/login-screen]' "$f" && grep -qxF 'banner-message-enable=true' "$f" && { echo "  ✓ 0020 GNOME 登入警語：$f"; return 0; } ;;
    0019) f=/etc/sudoers.d/99-stig-password-policy; want=$'Defaults !targetpw\nDefaults !rootpw\nDefaults !runaspw'
        fcb8_regular "$f" || return 1
        cur=$(grep -Ev '^[[:space:]]*(#|$)' "$f" 2>/dev/null)
        x=$(grep -Ev '^[[:space:]]*Defaults[[:space:]]+!?(targetpw|rootpw|runaspw)[[:space:]]*$' <<<"$cur" | grep -v '^$')
        [[ -n $x ]] && { echo "  ✗ 0019 $f 裡有這三行以外的 sudo 規則（$(head -n 1 <<<"$x")…），不覆蓋，請人工合併"; return 1; }
        if [[ $cur == "$want" ]]; then
            [[ $(stat -c '%a %U %G' "$f") == '440 root root' ]] || { chown root:root "$f" && chmod 440 "$f" || { echo "  ✗ 0019 $f 權限改不成 root 440"; return 1; }; }
            visudo -c >/dev/null 2>&1 && { echo "  ✓ 0019 sudo 用本人密碼：$f 已符合（root 440，visudo -c 通過）"; return 0; }
            echo "  ✗ 0019 $f 內容符合，但整體 visudo -c 沒過（別的 sudoers 檔有問題），請人工看"; return 1
        fi
        # 暫存檔放同目錄、檔名有「.」（sudo 不讀含點的檔）→ 驗過才 mv，同一檔案系統是原子換上
        t=$(mktemp /etc/sudoers.d/.golive_stig.XXXX) || { echo "  ✗ 0019 建不了暫存檔"; return 1; }
        if printf '%s\n' "$want" > "$t" && chown root:root "$t" && chmod 440 "$t" \
           && [[ $(grep -Ev '^[[:space:]]*(#|$)' "$t") == "$want" ]] && visudo -cf "$t" >/dev/null 2>&1; then :
        else rm -f "$t"; echo "  ✗ 0019 新內容寫不進暫存檔或 visudo 驗證沒過（磁碟滿？），沒放上去"; return 1; fi
        mv -f "$t" "$f" || { rm -f "$t"; echo "  ✗ 0019 放不上 $f"; return 1; }
        command -v restorecon >/dev/null && restorecon "$f" 2>/dev/null
        if [[ $(grep -Ev '^[[:space:]]*(#|$)' "$f") == "$want" ]] && visudo -c >/dev/null 2>&1; then echo "  ✓ 0019 sudo 用本人密碼：$f（三行 Defaults；visudo -c 通過）"; return 0; fi
        fcb8_restore "$f"; echo "  ✗ 0019 放上去後驗證沒過，已還原"; return 1 ;;
    *) echo "  ✗ $1 不在 RHEL 8 自動修清單（$FCB8_IDS）"; return 1 ;;
    esac
    [[ -L $f || ( -e $f && ! -f $f ) ]] && return 1   # 不是一般檔：上面已講原因，什麼都沒改，不還原
    [[ $1 == 0016 || $1 == 0020 || $1 == 0009 || ( $1 == 0007 && " ${FCB8_DONE:-} " != *" 0008 "* ) || ( $1 == 0008 && " ${FCB8_DONE:-} " != *" 0007 "* ) ]] && fcb8_restore "$f"   # blacklist.conf 兩條共用：另一條已成功就不還原
    echo "  ✗ $1 改完驗證沒過（$f$( [[ -e $f ]] && echo "，已還原" )）"; return 1
}
# ---------- v1.6.24 U18：本機光碟來源啟用但路徑不在或是空的 → 印「檔|repo id|路徑」（判定同選單 a_media_check）----------
#   保守（檢核 12-09）：只認單一個 file:// 路徑；有 $變數、多個網址、續行、同段另有 mirrorlist／metalink 的一律不算（不自動停用）
local_repo_bad() {
    local d=/etc/yum.repos.d id p f
    [[ -d $d ]] || return 0
    while IFS='|' read -r f id p; do
        [[ -d $p && -n $(ls -A "$p" 2>/dev/null) ]] || printf '%s|%s|%s\n' "$f" "$id" "$p"
    done < <(awk '
        function out() { if (id != "" && en && !odd && url ~ /^file:\/\// && url !~ /[$ ,]/) { u = url; sub(/^file:\/\/(localhost)?/, "", u); if (u ~ /^\//) print FN "|" id "|" u } }
        FNR == 1 { out(); id = ""; FN = FILENAME }
        { t = $0; sub(/\r$/, "", t); lt = tolower(t) }
        t ~ /^[ \t]*\[/ { out(); id = t; gsub(/^[ \t]*\[[ \t]*|[ \t]*\][ \t]*$/, "", id); en = 1; url = ""; odd = 0; inurl = 0; next }
        lt ~ /^[ \t]*(mirrorlist|metalink)[ \t]*=/ { odd = 1; inurl = 0; next }
        lt ~ /^[ \t]*enabled[ \t]*=/ { v = lt; sub(/^[^=]*=[ \t]*/, "", v); sub(/[ \t]+$/, "", v); en = (v == "1" || v == "yes" || v == "true"); inurl = 0; next }
        lt ~ /^[ \t]*baseurl[ \t]*=/ { v = t; sub(/^[^=]*=[ \t]*/, "", v); sub(/[ \t]+$/, "", v); url = v; inurl = 1; next }
        inurl && t ~ /^[ \t]+[^ \t]/ { odd = 1; next }
        { inurl = 0 }
        END { out() }' "$d"/*.repo 2>/dev/null)
}

fix_bk() {   # $1 項目名，其餘＝要備份的路徑；印出備份資料夾
    local d="/root/golive_backup_fix_$1_$(date +%Y%m%d_%H%M%S)_$$_$RANDOM" p; shift
    mkdir -p "$d" && chmod 700 "$d" || return 1
    for p in "$@"; do [[ -e $p || -L $p ]] && { cp -a --parents "$p" "$d/" || return 1; }; done
    echo "$d"
}
fix_item() {
    local bk rc=0 s g x r
    case $1 in
    dns)   # 1.3：只寫 search＋nameserver（本機房 DNS），不動 IP；RHEL 先設 NetworkManager dns=none 免被蓋回
        resolve_site; local want=${EXPECT_DNS:-$SITE_DNS}
        [[ -n $want ]] || { echo "本機網段不在網段表，不知道該用哪一組 DNS，不改"; return 2; }
        [[ -L /etc/resolv.conf ]] && { echo "/etc/resolv.conf 是連結（systemd-resolved／resolvconf 管理），不自動改，請人工"; return 2; }
        for x in $want $DNS_SEARCH; do [[ $x =~ ^[A-Za-z0-9.:-]+$ ]] || { echo "DNS 設定值格式不對（$x），不改"; return 2; }; done
        bk=$(fix_bk dns /etc/resolv.conf /etc/NetworkManager/conf.d) || return 1; echo "已備份到 $bk"
        # v1.6.19：範本常把手寫的 resolv.conf 加 chattr +i（不讓 NetworkManager 蓋）→ 先拿掉，寫完（或還原後）加回
        local imm=0; if [[ -f /etc/resolv.conf ]] && command -v lsattr >/dev/null && lsattr -d /etc/resolv.conf 2>/dev/null | awk '$1 ~ /i/{f=1} END{exit !f}'; then
            chattr -i /etc/resolv.conf && imm=1 && echo "resolv.conf 有 chattr +i（不可改），先拿掉，改完加回" || { echo "resolv.conf 有 chattr +i 且拿不掉，不改"; return 1; }; fi
        { [[ -n $DNS_SEARCH ]] && echo "search $DNS_SEARCH"; for x in $want; do echo "nameserver $x"; done
          grep -E '^[[:space:]]*options[[:space:]]' "$bk/etc/resolv.conf" 2>/dev/null || true; } > /etc/resolv.conf.golive_new \
          && chmod 644 /etc/resolv.conf.golive_new && mv -f /etc/resolv.conf.golive_new /etc/resolv.conf \
          || { rm -f /etc/resolv.conf.golive_new; cp -a "$bk/etc/resolv.conf" /etc/resolv.conf 2>/dev/null; (( imm )) && chattr +i /etc/resolv.conf; echo "寫 resolv.conf 失敗，已還原"; return 1; }
        command -v restorecon >/dev/null && restorecon /etc/resolv.conf 2>/dev/null
        local ok=0 ns; for ns in $want; do   # 驗證新的 DNS 有回應（裁判 2026-12-03）；有 dig／nslookup 查 search 網域，沒有就試 TCP 53
            if command -v dig >/dev/null; then timeout 6 dig +time=2 +tries=1 @"$ns" "${DNS_SEARCH:-.}" SOA >/dev/null 2>&1 && ok=1
            elif command -v nslookup >/dev/null; then timeout 6 nslookup -timeout=2 -type=soa "${DNS_SEARCH:-.}" "$ns" >/dev/null 2>&1 && ok=1
            else timeout 4 bash -c "exec 3<>/dev/tcp/$ns/53" 2>/dev/null && ok=1; fi
            (( ok )) && { echo "DNS $ns 有回應"; break; }
        done
        (( ok )) || { echo "新的 DNS 都沒回應，還原 resolv.conf"; cp -a "$bk/etc/resolv.conf" /etc/resolv.conf; (( imm )) && chattr +i /etc/resolv.conf; return 1; }
        (( imm )) && chattr +i /etc/resolv.conf && echo "chattr +i 已加回"
        if [[ $OS_FAMILY == rhel && -d /etc/NetworkManager/conf.d ]]; then   # resolv.conf 寫好才叫 NetworkManager 別蓋回
            printf '[main]\ndns=none\n' > /etc/NetworkManager/conf.d/90-dns-none.conf && chmod 644 /etc/NetworkManager/conf.d/90-dns-none.conf
            systemctl reload NetworkManager 2>/dev/null || true
        fi
        echo "resolv.conf 已寫入：$(grep -v '^options' /etc/resolv.conf | xargs)" ;;
    firewall)   # 1.8：主機組 SOP STEP 12 停用主機防火牆；有容器／K8s 時不碰 nftables／iptables（停掉會清掉它們的 NAT 規則）
        local ctr=""; for s in docker podman containerd kubelet crio; do systemctl is-active --quiet "$s" 2>/dev/null && ctr+="$s "; done
        for s in firewalld ufw nftables iptables; do
            systemctl cat "$s" >/dev/null 2>&1 || continue
            if [[ -n $ctr && ( $s == nftables || $s == iptables ) ]]; then echo "有 ${ctr% } 在跑，$s 不自動停（會清掉容器網路規則），請人工"; rc=1; continue; fi
            systemctl disable --now "$s" >/dev/null 2>&1 && echo "已停用 $s" || { echo "停用 $s 失敗"; rc=1; }
        done
        if command -v ufw >/dev/null; then ufw disable >/dev/null 2>&1 && echo "ufw disable" || rc=1; fi
        return $rc ;;
    selinux)   # 1.8：主機組 SOP STEP 14 SELinux 改 disabled；立刻 setenforce 0，重開機才完全生效
        [[ $OS_FAMILY == rhel && -f /etc/selinux/config ]] || { echo "沒有 SELinux 設定檔，不用改"; return 0; }
        bk=$(fix_bk selinux /etc/selinux/config) || return 1; echo "已備份到 $bk"
        if grep -q '^SELINUX=' /etc/selinux/config; then sed -i 's/^SELINUX=.*/SELINUX=disabled/' /etc/selinux/config || return 1
        else echo 'SELINUX=disabled' >> /etc/selinux/config || return 1; fi
        [[ $(getenforce 2>/dev/null) == Enforcing ]] && { setenforce 0 && echo "setenforce 0（現在起 Permissive，不擋）" || { echo "setenforce 0 失敗"; rc=1; }; }
        if (( OS_VER >= 9 )); then
            if command -v grubby >/dev/null; then
                cp -a /etc/default/grub "$bk/" 2>/dev/null; grubby --info=ALL > "$bk/grubby_info_before.txt" 2>/dev/null
                grubby --update-kernel ALL --args selinux=0 && echo "grubby 已加 selinux=0（RHEL 9 起官方做法；還原：grubby --update-kernel ALL --remove-args selinux=0）" || { echo "grubby 失敗"; rc=1; }
            else echo "沒有 grubby，RHEL 9 以上只改設定檔可能關不乾淨"; rc=1; fi
        fi
        echo "SELINUX=disabled 已設定，重開機後完全生效"; return $rc ;;
    sysacct)   # 1.17：正式機系統帳號不可 sudo——移出 sudo 類群組、註解 sudoers 裡它的行，visudo 驗過才留
        [[ $SYS_ACCOUNT =~ ^[a-z_][a-z0-9_-]*$ ]] || { echo "SYS_ACCOUNT 格式不對，不改"; return 2; }
        [[ $2 == PROD ]] || { echo "只有確定是正式機才拿掉（呼叫要帶 PROD）；判斷不出來或測試機不改"; return 2; }
        local lu; lu=$(id -nu "$(cat /proc/self/loginuid 2>/dev/null)" 2>/dev/null)
        [[ ${SUDO_USER:-} == "$SYS_ACCOUNT" || $lu == "$SYS_ACCOUNT" ]] && { echo "你現在是用 $SYS_ACCOUNT 登入再提權的，拿掉會讓你自己失去 root，不自動改（請用 root 登入再做）"; return 2; }
        for s in /etc/sudoers /etc/sudoers.d/*; do
            [[ -e $s ]] || continue
            [[ -L $s ]] && grep -qE "(^|[^A-Za-z0-9_-])$SYS_ACCOUNT([^A-Za-z0-9_-]|$)" "$s" && { echo "$s 是連結，不自動改，請人工"; return 2; }
            grep -E "(^|[^A-Za-z0-9_-])$SYS_ACCOUNT([^A-Za-z0-9_-]|$)" "$s" | grep -Eq '\\[[:space:]]*$|^[[:space:]]*User_Alias|,' && { echo "$s 有續行、User_Alias 或多帳號寫法含 $SYS_ACCOUNT，不自動改，請人工（visudo）"; return 2; }
        done
        bk=$(fix_bk sysacct /etc/sudoers /etc/sudoers.d /etc/group /etc/gshadow) || return 1; echo "已備份到 $bk"
        for g in $(id -nG "$SYS_ACCOUNT" 2>/dev/null); do
            case $g in sudo|wheel|admin) gpasswd -d "$SYS_ACCOUNT" "$g" >/dev/null && echo "已移出群組 $g" || rc=1;; esac
        done
        for s in /etc/sudoers /etc/sudoers.d/*; do
            [[ -f $s ]] || continue
            grep -qE "^[[:space:]]*$SYS_ACCOUNT[[:space:]]" "$s" || continue
            sed -i -E "s/^([[:space:]]*$SYS_ACCOUNT[[:space:]])/#golive-1.17# \1/" "$s" && echo "已註解 $s 裡 $SYS_ACCOUNT 的行" || rc=1
        done
        if ! visudo -c >/dev/null 2>&1; then
            echo "visudo 檢查沒過，還原 sudoers 與群組"; cp -a "$bk/etc/sudoers" /etc/sudoers 2>/dev/null
            [[ -d $bk/etc/sudoers.d ]] && cp -a "$bk/etc/sudoers.d/." /etc/sudoers.d/
            cp -a "$bk/etc/group" /etc/group 2>/dev/null; cp -a "$bk/etc/gshadow" /etc/gshadow 2>/dev/null; return 1
        fi
        return $rc ;;
    mail)   # 1.21：postfix 在跑才設 relayhost
        [[ $SMTP_SERVER =~ ^[A-Za-z0-9.-]+$ ]] || { echo "SMTP_SERVER 格式不對或沒設，不改"; return 2; }
        command -v postconf >/dev/null || { echo "沒有 postfix，不用改"; return 0; }
        bk=$(fix_bk mail /etc/postfix/main.cf) || return 1; echo "已備份到 $bk"
        postconf -e "relayhost = [$SMTP_SERVER]" && postfix check && systemctl try-restart postfix && echo "relayhost = [$SMTP_SERVER]" && return 0
        echo "設定或重啟失敗，還原 main.cf"; cp -a "$bk/etc/postfix/main.cf" /etc/postfix/main.cf; systemctl try-restart postfix; return 1 ;;
    snmp-public)   # 3.4：註解含 public 的行與 com2sec notConfigUser，重啟 snmpd
        [[ -f $SNMP_CONF ]] || { echo "沒有 $SNMP_CONF"; return 0; }
        bk=$(fix_bk snmp "$SNMP_CONF") || return 1; echo "已備份到 $bk"
        sed -i -E "/$SNMP_PUB_RE/I s/^/#golive-3.4# /" "$SNMP_CONF" || return 1
        echo "已註解：$(grep -c '^#golive-3.4# ' "$SNMP_CONF") 行"
        systemctl try-restart "$SNMP_SVC" && return 0
        echo "snmpd 重啟失敗，還原設定"; cp -a "$bk$SNMP_CONF" "$SNMP_CONF"; systemctl try-restart "$SNMP_SVC"; return 1 ;;
    telnet)   # 3.5：關 telnet 服務端（用戶端照 1.11 要裝）；xinetd／inetd 只關 telnet 那一項，不停整個服務
        if systemctl cat telnet.socket >/dev/null 2>&1; then systemctl disable --now telnet.socket >/dev/null 2>&1 && echo "已停用 telnet.socket" || rc=1; fi
        if grep -qsE 'disable[[:space:]]*=[[:space:]]*no' /etc/xinetd.d/telnet; then
            bk=$(fix_bk telnet /etc/xinetd.d/telnet) || return 1
            sed -i -E 's/(disable[[:space:]]*=[[:space:]]*)no/\1yes/' /etc/xinetd.d/telnet && systemctl reload xinetd 2>/dev/null || systemctl try-restart xinetd; echo "xinetd 的 telnet 改 disable = yes（備份 $bk）"
        fi
        if grep -qsE '^[[:space:]]*telnet[[:space:]]' /etc/inetd.conf; then
            bk=$(fix_bk telnet /etc/inetd.conf) || return 1
            sed -i -E 's/^([[:space:]]*telnet[[:space:]])/#golive-3.5# \1/' /etc/inetd.conf; systemctl try-restart openbsd-inetd inetutils-inetd 2>/dev/null; echo "inetd.conf 的 telnet 已註解（備份 $bk）"
        fi
        sleep 1; listening 23 && { echo "port 23 還開著（不是 telnet 服務端佔用？），請人工 ss -tlnp | grep :23"; rc=1; }
        return $rc ;;
    snmp)   # 1.10（v1.6.19）：沒裝就裝 → 註解 public（同 3.4 規則）→ 加 rocommunity <golive_site.conf 的值> → 啟動＋開機啟動；值不印、不進報告
        [[ -n $SNMP_COMMUNITY && $SNMP_COMMUNITY != *"<填入>"* ]] || { echo "SKIP：golive_site.conf 沒填 SNMP_COMMUNITY，SNMP 沒設"; return 3; }
        [[ $SNMP_COMMUNITY =~ ^[A-Za-z0-9_.@%+=:!-]{1,64}$ ]] || { echo "SKIP：SNMP_COMMUNITY 含空白、# 或特殊字元（只收英數與 _.@%+=:!-，最多 64 字），不自動寫"; return 3; }
        [[ ${SNMP_COMMUNITY,,} == public ]] && { echo "SKIP：SNMP_COMMUNITY 不可以是 public"; return 3; }
        local pm; pm=$(stat -c %a "$SITE_CONF" 2>/dev/null)   # 裁判 2026-12-04：community 跟 root 密碼一樣，conf 要 600 才用
        [[ ! -L $SITE_CONF && $(stat -c %u "$SITE_CONF" 2>/dev/null) == 0 && ( $pm == 600 || $pm == 400 ) ]] \
            || { echo "SKIP：SNMP 沒設：golive_site.conf 要 root 擁有、不是連結、權限 600（現在 ${pm:-?}；chmod 600 $SITE_CONF 後重按 A）"; return 3; }
        if [[ ! -f $SNMP_CONF ]]; then
            local sp="net-snmp net-snmp-utils"; [[ $OS_FAMILY == deb ]] && sp="snmpd snmp"
            echo "沒裝 SNMP，安裝 $sp"; wait_msg "安裝 $sp（最多 $((PKG_TIMEOUT/60)) 分鐘）"
            local po pr=0
            # shellcheck disable=SC2086
            po=$($PKG_RUN $sp 2>&1) || pr=$?
            tail -n 3 <<<"$po"
            (( pr == 124 || pr == 137 )) && { echo "裝 $sp 逾時（$((PKG_TIMEOUT/60)) 分鐘）：連不到套件來源（Satellite 註冊了嗎？），SNMP 沒設"; return 1; }
            [[ -f $SNMP_CONF ]] || { echo "裝不起來（rc=$pr；repo 沒設好？Satellite 註冊了嗎？），SNMP 沒設"; return 1; }
        fi
        [[ -L $SNMP_CONF ]] && { echo "$SNMP_CONF 是連結，不自動改"; return 2; }
        bk=$(fix_bk snmp "$SNMP_CONF") || return 1; echo "已備份到 $bk"
        sed -i -E "/$SNMP_PUB_RE/I s/^/#golive-3.4# /" "$SNMP_CONF" || return 1
        if snmp_has_comm; then echo "已有 rocommunity $SNMP_MASK，不重複加"
        else { [ -z "$(tail -c1 "$SNMP_CONF")" ] || echo; printf 'rocommunity %s\n' "$SNMP_COMMUNITY"; } >> "$SNMP_CONF" \
                 || { cp -a "$bk$SNMP_CONF" "$SNMP_CONF"; echo "寫入失敗，已還原"; return 1; }
             echo "已加 rocommunity $SNMP_MASK（值不顯示）"; fi
        [[ $(stat -c %a "$SNMP_CONF") =~ [1-7]$|[1-7].$ ]] && chmod go-rwx "$SNMP_CONF" && echo "（$SNMP_CONF 原本別人可讀，已改成只有擁有者能讀）"
        systemctl enable "$SNMP_SVC" >/dev/null 2>&1 || echo "（enable $SNMP_SVC 失敗，開機不會自動起來）"
        if systemctl restart "$SNMP_SVC" 2>/dev/null && sleep 1 && svc_active "$SNMP_SVC" && snmp_has_comm; then echo "$SNMP_SVC 執行中；community $SNMP_MASK"; return 0; fi
        echo "$SNMP_SVC 起不來，還原設定"; cp -a "$bk$SNMP_CONF" "$SNMP_CONF"; systemctl try-restart "$SNMP_SVC"; return 1 ;;
    fcbinst)   # 2.7（v1.6.23，使用者 12-04：「如果偵測沒有，請他自己解壓縮、自己安裝」）：/opt 的 fcb*.tgz 解到 /opt → 補 log 目錄與 root 排程
        [[ $OS_FAMILY == rhel ]] || { echo "SKIP：不是 RHEL，沒有 FCB 腳本（fcbrhel 只給 RHEL）"; return 3; }
        local fd=/opt/fcb fx=/opt/fcb/fcbrhel.sh tg lst lsv wd ct ce r
        if [[ ! -e $fx && ! -L $fx ]]; then
            [[ -e $fd || -L $fd ]] && { echo "SKIP：FCB 沒裝：$fd 已存在但沒有 fcbrhel.sh，不覆蓋，請人工看"; return 3; }
            [[ -d /opt && ! -L /opt && $(stat -c %U /opt) == root ]] && ! stat -c %A /opt | cut -c6,9 | grep -q w || { echo "SKIP：FCB 沒裝：/opt 不是 root 專用，不解開"; return 3; }
            if [[ -z $(fcb_tgz) ]]; then r=0; pkg_stage fcb fcb_tgz_ok || r=$?; (( r == 2 )) && return 1; (( r == 3 )) && return 3; fi   # v1.6.25 U20：/opt 沒有可信包 → 從程式資料夾複製
            tg=$(fcb_tgz)
            [[ -n $tg ]] || { echo "SKIP：FCB 沒裝：/opt 和程式資料夾都找不到 root 擁有、別人不可寫的 fcb*.tgz（新機範本應該有；放進其中一處後重按 A）$(pkg_hint fcb)"; return 3; }
            r=0; fcb_tgz_ok "$tg" || r=$?; (( r )) && return "$r"   # v1.6.25：驗證規則抽成 fcb_tgz_ok（跟複製前用同一份）
            wd=$(umask 077; mktemp -d /opt/.golive_fcb_XXXXXX) || { echo "建不了暫存資料夾"; return 1; }
            if ! tar -xzf "$tg" -C "$wd" --no-same-owner --no-same-permissions || [[ ! -d $wd/fcb || -L $wd/fcb || ! -f $wd/fcb/fcbrhel.sh ]] \
               || ! chown -R root:root "$wd/fcb" || ! chmod -R go-w,a-s "$wd/fcb" || ! chmod 755 "$wd/fcb" || ! mv -nT "$wd/fcb" "$fd" || [[ ! -f $fx ]]; then
                rm -rf "$wd"; echo "解開 $tg 失敗（沒有動 $fd）"; return 1; fi
            rmdir "$wd" 2>/dev/null; echo "已解開 $tg → $fd"
        fi
        [[ ! -L $fd && ! -L $fx && $(stat -c %U "$fd" 2>/dev/null) == root ]] && fcb_trusted "$fx" && ! stat -c %A "$fd" | cut -c6,9 | grep -q w \
            || { echo "SKIP：FCB 排程沒加：$fx 或 $fd 不是 root 專用（或是連結），不排程"; return 3; }
        mkdir -p /root/cronjob/logs || { echo "建不了 /root/cronjob/logs"; return 1; }
        if root_cron_has fcbrhel.sh; then echo "root 排程已有 fcbrhel.sh，不重複加"; return 0; fi
        ce=$(crontab -l -u root 2>&1 >/dev/null); ct=$(crontab -l -u root 2>/dev/null)
        if [[ -z $ct && -n $ce && $ce != *"no crontab for"* ]]; then echo "讀不到 root 現有排程（$ce），為了不蓋掉舊排程，不加"; return 1; fi
        { [[ -n $ct ]] && printf '%s\n' "$ct"; echo "$FCB_CRON"; } | crontab -u root - || { echo "寫 root 排程失敗"; return 1; }
        root_cron_has fcbrhel.sh || { echo "寫了排程但讀回來沒有 fcbrhel.sh"; return 1; }
        echo "已加 root 排程：$FCB_CRON"
        return 0 ;;
    satellite)   # 1.16（v1.6.19）：/opt 的 register_satellite*.tgz 解開跑 register_satellite.sh；腳本內含 token → 輸出只寫 root 600 的 log，成功就刪，不進報告
        [[ $OS_FAMILY == rhel ]] && command -v subscription-manager >/dev/null || { echo "不是 RHEL 或沒有 subscription-manager，不用註冊"; return 0; }
        sm_query && { echo "已註冊（$SM_WHY），不重跑"; return 0; }
        [[ $SM_CODE == timeout || $SM_CODE == err ]] && { echo "$SM_WHY；已有註冊憑證，不重跑註冊（請確認網路／DNS 能連到 Satellite）"; return 1; }
        [[ -n ${GL_SAT_TIMEDOUT:-} ]] && { echo "SKIP：Satellite 註冊在選單前面已跑滿 25 分鐘逾時，這次不重跑（紀錄 /var/log/golive_satellite_*.log）"; return 3; }
        local sd=/opt/register_satellite sx=/opt/register_satellite/register_satellite.sh tg lg r
        if [[ ! -e $sx && ! -L $sx ]]; then
            [[ -e $sd || -L $sd ]] && { echo "SKIP：Satellite 沒註冊：$sd 已存在但沒有 register_satellite.sh，請人工看"; return 3; }   # v1.6.25：先擋，才不會白複製含 token 的包
            [[ -d /opt && ! -L /opt ]] && dir_rootonly /opt || { echo "SKIP：Satellite 沒註冊：/opt 不是 root 專用，不解開"; return 3; }
            r=0; pkg_stage register_satellite sat_tgz_ok || r=$?; (( r == 2 )) && return 1; (( r == 3 )) && return 3   # v1.6.25 U20：/opt 沒有可信包才從程式資料夾複製
            tg=$(opt_tgz register_satellite)   # v1.6.25：只挑可信的（不可信的較新包不會遮住）
            [[ -n $tg ]] || { echo "SKIP：Satellite 沒註冊：/opt 和程式資料夾都找不到 root 擁有、別人不可寫的 register_satellite*.tgz（新機範本應該有；放進其中一處後重按 A）$(pkg_hint register_satellite)"; return 3; }
            fcb_trusted "$tg" || { echo "SKIP：Satellite 沒註冊：$tg 不是 root 擁有或別人可寫，不解開"; return 3; }
            r=0; sat_tgz_ok "$tg" || r=$?; (( r )) && return "$r"   # v1.6.25：驗證規則抽成 sat_tgz_ok（跟複製前用同一份）
            [[ -e $sd ]] && { echo "SKIP：Satellite 沒註冊：$sd 已存在但沒有 register_satellite.sh，請人工看"; return 3; }
            tar -xzf "$tg" -C /opt --no-same-owner --no-same-permissions || { echo "解開 $tg 失敗"; return 1; }
            chown -R root:root "$sd"; echo "已解開 $tg → $sd"
        fi
        chmod -R go-rwx "$sd" 2>/dev/null   # 腳本內含 token：只有 root 能讀
        [[ ! -L $sd && $(stat -c %U "$sd" 2>/dev/null) == root ]] && fcb_trusted "$sx" && ! stat -c %A "$sd" | cut -c6,9 | grep -q w \
            || { echo "SKIP：Satellite 沒註冊：$sx 或資料夾不是 root 專用，不執行"; return 3; }
        lg="/var/log/golive_satellite_$(date +%Y%m%d_%H%M%S).log"
        wait_msg "跑 Satellite 註冊（register_satellite.sh，最多 25 分鐘）"
        ( umask 077; cd "$sd" && timeout 1500 bash "$sx" </dev/null >"$lg" 2>&1 ); r=$?
        if sm_query; then rm -f "$lg"; echo "Satellite 註冊完成（$SM_WHY）"; return 0; fi
        chmod 600 "$lg" 2>/dev/null
        echo "register_satellite.sh 跑完（rc=$r）但還沒註冊（$SM_WHY）；執行紀錄 $lg（內含 token，root 600，只在本機看、看完刪掉）"; return 1 ;;
    ssh)   # 3.1（v1.6.19）：去掉弱演算法；sshd -t 過才重啟、起不來還原（已連著的 SSH 不會斷：sshd 重啟不殺既有連線）
        command -v sshd >/dev/null || { echo "沒有 sshd，不用改"; return 0; }
        local cfg=/etc/ssh/sshd_config sc=/etc/sysconfig/sshd svc=sshd pol np t k lst o newblk sc_new=0
        [[ -f $cfg && ! -L $cfg ]] || { echo "$cfg 不是一般檔，不自動改"; return 2; }
        systemctl cat sshd >/dev/null 2>&1 || svc=ssh
        pol=$(ssh_policy_args)
        # shellcheck disable=SC2086
        t=$(sshd -T $pol 2>&1) || { echo "sshd -T 失敗，先修 sshd_config 語法：$(head -n 1 <<<"$t")"; return 2; }
        [[ -n $(ssh_weak_of "$t") ]] || { echo "已經沒有弱演算法"; return 0; }
        [[ -e $sc ]] || sc_new=1
        bk=$(fix_bk ssh "$cfg" "$sc") || return 1; echo "已備份到 $bk"
        ssh_undo() { cp -a "$bk$cfg" "$cfg"; if (( sc_new )); then rm -f "$sc"; elif [[ -f $bk$sc ]]; then cp -a "$bk$sc" "$sc"; fi; }
        if [[ -n $pol ]]; then
            # RHEL 8：系統加密政策從指令列帶 -o（比 sshd_config 優先）→ 在 /etc/sysconfig/sshd 放一份「去掉弱演算法」的同一串，其他政策（主機金鑰等）不變
            np=""; for o in $pol; do
                case $o in -oCiphers=*|-oMACs=*|-oKexAlgorithms=*)
                    k=${o%%=*}; lst=$(tr ',' '\n' <<<"${o#*=}" | grep -Eiv "$SSH_WEAK_RE" | paste -sd, -)
                    [[ -n $lst ]] || { echo "${k#-o} 去掉弱的就沒有可用的，不改"; ssh_undo; return 2; }
                    o="$k=$lst";; esac
                np+="${np:+ }$o"
            done
            { [[ ! -f $sc ]] || { sed -i -E '/^[[:space:]]*CRYPTO_POLICY=/s/^/#golive-3.1# /' "$sc" && { [ -z "$(tail -c1 "$sc")" ] || echo >> "$sc"; }; }; } \
                && printf "# golive-3.1：sshd 用的系統加密政策去掉弱演算法（v%s 自動設定；還原＝刪這兩行、拿掉行首 #golive-3.1# ）\nCRYPTO_POLICY='%s'\n" "$GL_VER" "$np" >> "$sc" \
                || { ssh_undo; echo "寫 $sc 失敗，已還原"; return 1; }
            (( sc_new )) && chmod 640 "$sc"; echo "已在 $sc 設 CRYPTO_POLICY（系統政策去掉弱演算法，其他不變）"
        else
            newblk="# golive-3.1 BEGIN（v$GL_VER 自動設定：去掉弱加密；放最前面，sshd 第一個出現的設定才算）"
            for k in Ciphers MACs KexAlgorithms; do
                lst=$(awk -v k="${k,,}" '$1==k{print $2; exit}' <<<"$t" | tr ',' '\n' | grep -Eiv "$SSH_WEAK_RE" | paste -sd, -)
                [[ -n $lst ]] || { echo "$k 去掉弱的就沒有可用的，不改"; ssh_undo; return 2; }
                newblk+=$'\n'"$k $lst"
            done
            newblk+=$'\n'"# golive-3.1 END"
            if [[ $(grep -c '^# golive-3.1 BEGIN' "$cfg") != "$(grep -c '^# golive-3.1 END' "$cfg")" ]] \
               || awk '/^# golive-3.1 BEGIN/{if(o)bad=1;o=1} /^# golive-3.1 END/{if(!o)bad=1;o=0} END{exit !(bad||o)}' "$cfg"; then
                echo "$cfg 裡上次留下的 golive-3.1 區塊 BEGIN／END 不成對，不自動改（避免刪到後面的設定），請人工看"; ssh_undo; return 2; fi
            { printf '%s\n' "$newblk"; sed '/^# golive-3.1 BEGIN/,/^# golive-3.1 END/d' "$bk$cfg"; } > "$cfg.golive_new" \
                && chmod --reference="$bk$cfg" "$cfg.golive_new" && chown --reference="$bk$cfg" "$cfg.golive_new" && mv -f "$cfg.golive_new" "$cfg" \
                || { rm -f "$cfg.golive_new"; ssh_undo; echo "寫 $cfg 失敗，已還原"; return 1; }
            command -v restorecon >/dev/null && restorecon "$cfg" 2>/dev/null
            echo "已在 $cfg 最前面明列 Ciphers／MACs／KexAlgorithms（去掉弱的）"
        fi
        pol=$(ssh_policy_args)   # 用改完的政策（RHEL 8 改的是 /etc/sysconfig/sshd，要帶 -o 才測得到）
        # shellcheck disable=SC2086
        o=$(sshd -t $pol 2>&1) || { echo "sshd -t 沒過（$o），還原"; ssh_undo; return 1; }
        # shellcheck disable=SC2086
        t=$(sshd -T $pol 2>&1) && grep -q '^ciphers ' <<<"$t" || { echo "改完 sshd -T 讀不出設定（$(head -n 1 <<<"$t")），還原"; ssh_undo; return 1; }
        o=$(ssh_weak_of "$t")
        [[ -z $o ]] || { echo "改完還有弱演算法（$o），還原"; ssh_undo; return 1; }
        if systemctl restart "$svc" && sleep 2 && systemctl is-active --quiet "$svc"; then echo "$svc 已重啟，弱演算法已去掉（原本連著的 SSH 不受影響）"; return 0; fi
        echo "$svc 重啟後沒起來，還原並再重啟"; ssh_undo; systemctl restart "$svc"; systemctl is-active --quiet "$svc" && echo "已還原，$svc 執行中" || echo "★ 還原後 $svc 還是沒起來，請馬上從 vCenter 主控台處理"; return 1 ;;
    rootpw)   # 選單 A（v1.6.19，使用者 12-04 定用明碼）：root 密碼設成 golive_site.conf 的 ROOT_PW_PROD／ROOT_PW_UAT；不印值、chpasswd 走 stdin；設好留紀錄檔（不含密碼／雜湊）
        [[ $2 == PROD || $2 == UAT ]] || { echo "SKIP：root 密碼沒改：正式／測試判斷不出來（golive_site.conf 補 SITE_MAP 第三欄或 GOLIVE_ENV）"; return 3; }
        local pv="ROOT_PW_$2" pm pw zn; zn=$( [[ $2 == UAT ]] && echo 測試機 || echo 正式機 )
        x=$(root_pw_state)   # 每次改之前再查一次（A 從開頭到這裡可能隔十幾分鐘）；已被別人改過／紀錄壞掉就不碰
        [[ $x == changed_since* || $x == "unknown mark=1"* ]] && { echo "SKIP：root 密碼沒改：${x#* * }"; return 3; }
        pm=$(stat -c %a "$SITE_CONF" 2>/dev/null)
        [[ ! -L $SITE_CONF && $(stat -c %u "$SITE_CONF" 2>/dev/null) == 0 && ( $pm == 600 || $pm == 400 ) ]] \
            || { echo "SKIP：root 密碼沒改：golive_site.conf 要 root 擁有、不是連結、權限 600（現在 ${pm:-?}；chmod 600 $SITE_CONF 後重按 A）"; return 3; }
        pw=${!pv-}
        [[ -n $pw && $pw != *"<填入>"* ]] || { echo "SKIP：root 密碼沒改：golive_site.conf 沒填 $pv"; return 3; }
        [[ $pw != *[$'\n\r']* ]] || { echo "SKIP：root 密碼沒改：$pv 含換行"; return 3; }
        if root_pw_same "$pw"; then echo "root 密碼已經是${zn}的設定值，不改"; root_pw_mark || return 1; return 0; fi
        bk=$(fix_bk rootpw /etc/shadow) || return 1; echo "已備份 /etc/shadow 到 $bk"
        x=$(printf 'root:%s\n' "$pw" | chpasswd -c SHA512 2>&1); r=$?   # 固定 SHA512（RHEL 預設、FCB 要求）；下次才比得出「已經一樣」
        x=${x//"$pw"/****}
        (( r == 0 )) || { echo "chpasswd 失敗（rc=$r）：$(head -n 2 <<<"$x")；root 密碼沒變"; return 1; }
        x=$(getent shadow root | cut -d: -f2)   # 驗證：比得了（$1/$5/$6、沒有 rounds=、有 openssl）才比；login.defs 設 SHA_CRYPT_MIN_ROUNDS 時會是 $6$rounds=…，比不了就信 chpasswd 的結果
        if [[ $x == \$[156]\$* && $x != \$[156]\$rounds=* ]] && command -v openssl >/dev/null && ! root_pw_same "$pw"; then
            echo "改完比對不符，還原 /etc/shadow"; cp -a "$bk/etc/shadow" /etc/shadow; command -v restorecon >/dev/null && restorecon /etc/shadow 2>/dev/null; return 1; fi
        if ! root_pw_mark; then   # 沒紀錄＝之後判斷不出是誰改的 → 寧可還原，狀態一致
            echo "紀錄檔沒寫成，還原 /etc/shadow（root 密碼回到原本）"; cp -a "$bk/etc/shadow" /etc/shadow; command -v restorecon >/dev/null && restorecon /etc/shadow 2>/dev/null; return 1; fi
        echo "root 密碼已設成${zn}的設定值（值不顯示；上線後請照規定改掉）"; return 0 ;;
    fcb8)   # 2.8（v1.6.24 U16）RHEL 8 公司 FCB 6 條；參數＝項次末四碼（沒給＝6 條全做）
        [[ $OS_FAMILY == rhel && $OS_VER == 8 ]] || { echo "SKIP：RHEL 8 公司 FCB 自動修只做 RHEL 8（本機 $OS_TYPE $OS_FULLVER）"; return 3; }
        shift; (( $# )) || set -- $FCB8_IDS
        local i n_ok=0 n_bad=0 FCB8_BK need_dconf=0
        for i in "$@"; do [[ $FCB8_IDS == *" $i "* ]] || { echo "不在 RHEL 8 自動修清單：$i（只接受$FCB8_IDS）"; return 2; }; done
        FCB8_BK=$(fix_bk fcb8 /etc/modprobe.d/blacklist.conf /etc/modprobe.d/bluetooth.conf /etc/dconf/db/local.d /etc/sudoers.d/99-stig-password-policy) || { echo "備份失敗（磁碟滿？），什麼都沒改"; return 1; }
        echo "已備份到 $FCB8_BK（新建的檔備份裡沒有，還原時刪掉即可）"
        local FCB8_DONE="" seen=" "
        for i in "$@"; do
            [[ $seen == *" $i "* ]] && continue; seen+="$i "
            if fcb8_one "$i"; then ((n_ok++)); FCB8_DONE+=" $i"; else ((n_bad++)); fi
            [[ $i == 0016 || $i == 0020 ]] && need_dconf=1
        done
        if (( need_dconf )) && command -v dconf >/dev/null; then ( umask 022; dconf update ) 2>/dev/null && echo "  dconf update 完成" || echo "  （dconf update 失敗，GUI 重開機後生效；FCB 只看設定檔，不影響判定）"; fi
        echo "RHEL 8 FCB：完成 $n_ok、失敗 $n_bad（模組黑名單重開機後完全生效）"; (( n_bad == 0 )) ;;
    localrepo)   # v1.6.24 U18：本機光碟來源啟用但沒掛 → 該段改 enabled=0（先備份 .repo；任何一步失敗全部還原）；之後要用光碟：掛上後把 enabled 改回 1
        [[ $OS_FAMILY == rhel ]] || { echo "不是 RHEL，不用處理"; return 0; }
        local bad f id p lst="" files=() t
        bad=$(local_repo_bad); [[ -n $bad ]] || { echo "沒有「啟用但沒掛載」的本機光碟來源"; return 0; }
        while IFS='|' read -r f id p; do [[ " ${files[*]} " == *" $f "* ]] || files+=("$f"); done <<<"$bad"
        for f in "${files[@]}"; do [[ -f $f && ! -L $f ]] || { echo "$f 不是一般檔，不改"; return 2; }; done
        bk=$(fix_bk localrepo "${files[@]}") || { echo "備份失敗，什麼都沒改"; return 1; }; echo "已備份到 $bk"
        lr_undo() { local x; for x in "${files[@]}"; do cp -a "$bk$x" "$x"; done; command -v restorecon >/dev/null && restorecon "${files[@]}" 2>/dev/null; rm -f /etc/yum.repos.d/*.repo.golive.*; }
        while IFS='|' read -r f id p; do
            t=$(mktemp "$f.golive.XXXX") || { lr_undo; echo "建不了暫存檔，已全部還原"; return 1; }
            awk -v id="$id" '
                { line = $0; t = line; sub(/\r$/, "", t); gsub(/^[ \t]+|[ \t]+$/, "", t) }
                t ~ /^\[/ { if (insec && !done) print "enabled=0"; s = t; gsub(/^\[[ \t]*|[ \t]*\]$/, "", s); insec = (s == id); done = 0; print line; next }
                insec && tolower(t) ~ /^enabled[ \t]*=/ { if (!done) { print "enabled=0"; done = 1 }; next }
                { print line }
                END { if (insec && !done) print "enabled=0" }' "$f" > "$t" && chmod --reference="$f" "$t" && chown --reference="$f" "$t" && mv -f "$t" "$f" \
              || { rm -f "$t"; lr_undo; echo "改不了 $f，已全部還原"; return 1; }
            lst+="${lst:+、}$id（$p）"
        done <<<"$bad"
        command -v restorecon >/dev/null && restorecon "${files[@]}" 2>/dev/null
        if [[ -n $(local_repo_bad) ]]; then lr_undo; echo "停用後再查還有沒掛載的來源，已全部還原（備份 $bk）"; return 1; fi
        echo "已停用沒掛載的本機光碟來源：$lst（之後要用光碟：掛上再把 enabled 改回 1；原檔在 $bk）"; return 0 ;;
    fcb)   # 2.8（v1.6.19）FCB 逐項自動修第一批：參數＝fcb_actions 對照表的動作；每個動作先備份、改完驗證、沒過就還原
        shift; local a n_ok=0 n_bad=0 FCB_TMP
        (( $# )) || { echo "沒有要修的 FCB 項目"; return 0; }
        bk=$(fix_bk fcb /etc/modprobe.d /etc/sysctl.conf /etc/sysctl.d) || return 1
        for a in /etc/passwd /etc/shadow /etc/group /etc/gshadow /etc/passwd- /etc/shadow- /etc/group- /etc/gshadow- /boot/grub2/grub.cfg /boot/grub2/grubenv /boot/grub2/user.cfg; do
            [[ -e $a ]] && stat -c '%a %U:%G %n' "$a"; done > "$bk/權限_改之前.txt"
        echo "已備份到 $bk（檔案權限改之前的樣子在 權限_改之前.txt）"
        FCB_TMP=$(mktemp -d /tmp/golive_fcb_XXXX) || return 1
        for a in "$@"; do
            if fcb_act "$a"; then ((n_ok++)); else ((n_bad++)); fi
        done
        [[ $FCB_TMP == /tmp/golive_fcb_* ]] && rm -r -f -- "$FCB_TMP"
        echo "FCB 逐項：完成 $n_ok、失敗 $n_bad"; (( n_bad == 0 )) ;;
    *) echo "未知項目 $1（dns|firewall|selinux|sysacct|mail|snmp-public|telnet|snmp|satellite|ssh|rootpw|fcb|fcbinst|fcb8|localrepo）"; return 2 ;;
    esac
}
if [[ $1 == --fix-item ]]; then [[ $EUID -eq 0 ]] || { echo "--fix-item 要 root"; exit 2; }; fix_item "${@:2}"; exit $?; fi   # v1.6.19：原本只傳 $2，sysacct PROD 的 PROD 收不到
if [[ $1 == --install-cmdlog ]]; then cmdlog_install; exit $?; fi
if [[ $1 == --install-arcsight ]]; then
    case $2 in ""|-n) ;; *) echo "未知參數 $2（--install-arcsight 只接受 -n）"; exit 2;; esac
    arc_install "$2"; exit $?
fi
if [[ $1 == --print-env ]]; then   # 選單 A 用：印 PROD／UAT／UNKNOWN（conf 的 GOLIVE_ENV 優先，其次本機網段 SITE_MAP 第三欄）
    resolve_site
    case $GOLIVE_ENV in
        PROD|UAT) echo "$GOLIVE_ENV";;
        "") echo "${SITE_ZONE:-UNKNOWN}";;
        *) echo "golive_site.conf 的 GOLIVE_ENV=$GOLIVE_ENV 不是 PROD 或 UAT，判成環境不明" >&2; echo UNKNOWN; exit 3;;
    esac; exit 0
fi
if [[ $1 == --root-pw-state ]]; then   # 只讀：印一行「狀態 mark=0|1 原因」（狀態＝set_by_golive／changed_since／unknown；給選單 A 與 WEBITv3）
    root_pw_state >&3; exit 0   # 只有這一行走 stdout（fd3），其他訊息走 stderr
fi
if [[ $1 == --sitecheck-json ]]; then   # 不問環境、不產檔：JSON 走 fd3（開頭已把 stdout 導到 stderr）
    sc_collect >&3; exit 0
fi
GL_AUTO_ENVNOTE=""
# v1.6.19：選單 A 判斷不出正式／測試時會帶 -e PROD＋GL_A_NOENV=1 → 也要當「猜的」（舊版會當確定是正式機：1.17 可能自動拿掉系統帳號 sudo、1.6 判 FAIL）
[[ -n ${GL_A_NOENV:-} ]] && GL_ENV_GUESSED=1
if [[ $1 == -F || $1 == --fix ]] && [[ " ${*:2} " == *" --auto "* ]]; then   # --auto 一律不問：沒給 -e 就自己判，判不出來以正式機檢查但不裝 EDR、記進報告
    if [[ $GOLIVE_ENV != PROD && $GOLIVE_ENV != UAT ]]; then
        _bad=$GOLIVE_ENV; resolve_site; GOLIVE_ENV=${SITE_ZONE:-}
        if [[ -z $GOLIVE_ENV ]]; then GOLIVE_ENV=PROD; GL_A_NOENV=1; GL_ENV_GUESSED=1
            GL_AUTO_ENVNOTE="正式／測試判斷不出來${_bad:+（GOLIVE_ENV=$_bad 不是 PROD 或 UAT）}，以正式機檢查；golive_site.conf 補 GOLIVE_ENV 或 SITE_MAP 第三欄"; fi
    fi
fi
if [[ $1 != -h && $1 != --help && $1 != -s && $1 != --sitecheck ]]; then
    if [[ -z $GOLIVE_ENV ]]; then   # v1.6.24：conf 沒 GOLIVE_ENV → 先看本機網段（SITE_MAP 第三欄），跟選單 A／--print-env 同規則；判不出來才問
        resolve_site
        [[ -n $SITE_ZONE ]] && { GOLIVE_ENV=$SITE_ZONE; echo "環境依本機網段（${SITE_NAME:-?}）判定：$( [[ $SITE_ZONE == UAT ]] && echo 測試機 UAT || echo 正式機 PROD )（要改請加 -e PROD|UAT）"; }
    fi
    if [[ -z $GOLIVE_ENV ]] && { : </dev/tty; } 2>/dev/null; then
        read -r -p "這台是 1) 正式機 PROD  2) 測試機 UAT ？[1/2] " _e </dev/tty
        case $_e in 2|u|U|uat|UAT) GOLIVE_ENV=UAT;; 1|p|P|prod|PROD) GOLIVE_ENV=PROD;; *) echo "請輸入 1 或 2"; exit 1;; esac
    fi
    [[ -z $GOLIVE_ENV ]] && { GOLIVE_ENV=PROD; GL_ENV_GUESSED=1; echo "沒指定環境，以正式機（最嚴）檢查；測試機請加 -e UAT"; }
    [[ $GOLIVE_ENV == PROD || $GOLIVE_ENV == UAT ]] || { echo "環境只能是 PROD 或 UAT（收到 $GOLIVE_ENV）"; exit 1; }
fi
if [[ $1 == --install-edr ]]; then resolve_site; edr_menu_install; exit $?; fi
[[ $1 == -h || $1 == --help ]] || ticket_setup
case "$1" in
    -a|--all) run_selected "$(seq -s' ' 1 ${#MENU_KEYS[@]})"; edr_offer "$(seq -s' ' 1 ${#MENU_KEYS[@]})" ;;
    -s|--sitecheck) run_sitecheck ;;
    -F|--fix) [[ $EUID -eq 0 ]] || { echo "--fix 要 root"; exit 1; }
              Y=""; for _o in "${@:2}"; do case $_o in -y|--yes) [[ $Y == auto ]] || Y=yes;; --auto) Y=auto;; *) echo "未知參數 $_o（-F 只接受 -y、--auto）"; exit 1;; esac; done
              if [[ $Y == auto && -n ${GL_A_NOTES:-} && -f $GL_A_NOTES && ! -L $GL_A_NOTES && $(stat -c %u "$GL_A_NOTES") == 0 ]] && (( (8#$(stat -c %a "$GL_A_NOTES") & 8#022) == 0 )); then
                  mapfile -t A_NOTES < <(grep -v '^[[:space:]]*$' "$GL_A_NOTES" | tr -d '\000-\010\013-\037\177' | head -n 30); fi
              [[ $Y == auto && -n $GL_AUTO_ENVNOTE ]] && A_NOTES+=("$GL_AUTO_ENVNOTE")
              run_fix "$Y"; exit $? ;;
    -c)       P=$(letters_to_nums "$2")
              if [[ -z $P ]]; then echo "用法：$0 -c 137（數字 1-7）"; exit 1; fi
              run_selected "$P"; edr_offer "$P" ;;
    -h|--help) echo "用法：$0          進選單"
               echo "      $0 -a       全部執行"
               echo "      $0 -c 137   只跑 1、3、7 區"
               echo "      $0 -F [-y]  檢查→備份→自動設定→再檢查出最終報告（-y 不問）"
               echo "      $0 -F --auto -e PROD|UAT   選單 A 用：完全不問，EDR 沒裝也直接裝（缺資料就跳過，列在報告最上面）"
               echo "      $0 --print-env   印這台判定的環境 PROD／UAT／UNKNOWN"
               echo "      $0 -s       只跑主機概況（Site Check），產 HTML＋JSON"
               echo "      $0 --install-cmdlog   只安裝「每個人的指令紀錄」（2.2：history 帶時間＋每個指令寫 $CMDLOG_FILE，先備份）"
               echo "      $0 --install-arcsight [-n]   只設定 syslog 轉送本機房 ArcSight（5.4，先備份；-n 只列會改什麼）"
               echo "      $0 --fix-item <dns|firewall|selinux|sysacct PROD|mail|snmp-public|telnet>   單獨做一項自動設定（1.3／1.8／1.17／1.21／3.4／3.5，各自先備份）"
               echo "      $0 --fix-item fcbinst   v1.6.23：2.7 用 /opt 的 fcb*.tgz 解開裝好＋補 root 排程"
               echo "      $0 --fix-item fcb8 [0007 0008 0009 0016 0019 0020]   v1.6.24：RHEL 8 公司 FCB 6 條（沒給＝全做）"
               echo "      $0 --fix-item localrepo   v1.6.24：停用啟用中但沒掛載的本機光碟來源（baseurl=file://）"
               echo "      $0 --fix-item <snmp|satellite|ssh|rootpw PROD|UAT>   v1.6.19：1.10 SNMP community、1.16 Satellite 註冊、3.1 SSH 弱加密、root 密碼（golive_site.conf，值不顯示）"
               echo "      $0 --fix-item fcb <動作…>   2.8 FCB 逐項（只接受腳本內對照表的動作；-F／選單 A 會自己挑）"
               echo "      $0 --install-edr -e PROD|UAT   只安裝 EDR（同目錄 $EDR_INSTALLER，依機房選群組）"
               echo "      $0 --sitecheck-json   主機概況 JSON 印到 stdout（給 Ansible／WEBITv3；不需要 golive_site.conf）"
               echo "      $0 --root-pw-state    只讀：root 密碼是不是還是 golive 設的（set_by_golive／changed_since／unknown；unknown 請當已交 PAM）"
               echo "      加 -t 工單號 ＝正式報告（檔名、報告上都有工單號，結尾印雜湊值貼回工單）；沒工單＝測試報告，加 -m \"備註\"（不加會問）"
               echo "      加 -r 需求單.txt 檢查需求單指定軟體（一行一筆：套件名 [最低版本] 或 path:/絕對路徑）"
               echo "      加 -e PROD 或 -e UAT 指定正式／測試機（不加會問）；測試機 WhatsUp 不需要、ArcSight 沒設只算 WARN，$SYS_ACCOUNT 可 sudo"
               for i in "${!MENU_KEYS[@]}"; do echo "        ${MENU_KEYS[$i]}  ${MENU_NAME[$i]}"; done ;;
    "")       if [[ -t 0 ]]; then menu_loop; else run_selected "$(seq -s' ' 1 ${#MENU_KEYS[@]})"; fi ;;
    *)        echo "未知參數 $1，用 -h 看用法"; exit 1 ;;
esac
