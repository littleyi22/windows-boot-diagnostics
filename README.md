奕鈞老師製作

# Windows 開機診斷 Skill

這是一個給各家 Agent 使用的 Windows 開機與登入後效能診斷 Skill。當電腦開機進入桌面後，需要等待很久才能正常操作，或最近出現開機變慢、服務逾時、開機程式過多、專案執行時當機等情況時，可以使用這個 Skill 進行有證據的檢查。

主網頁：<https://ijun-ai.com/>

## 這個 Skill 會檢查什麼

- Windows Diagnostics-Performance 與 System 事件，區分完整重開機、睡眠喚醒與單次更新造成的延遲。
- 開機程式、啟動資料夾、登入／開機排程工作與自動啟動服務。
- Microsoft Defender、Windows Update、Google Drive、手機連結／跨裝置服務與 Intel TPM Provisioning Service。
- CPU、記憶體、磁碟使用量、儲存空間、磁碟健康狀態與啟動後背景負載。
- 應用程式當機、服務逾時、驅動程式錯誤、WHEA、意外關機與 Windows Error Reporting 記錄。

## 安全原則

預設先做唯讀檢查，不會自行停止程序、停用服務、修改登錄、刪除服務、關閉防毒、清除 TPM、刪除同步快取或重新開機。只有在使用者明確授權後，才會提出或執行可復原的調整，並且記錄修改前狀態、驗證結果與復原方式。

這個 Skill 不會把 Defender 即時防護、竄改防護、TPM、BitLocker、Windows Update 核心服務、儲存驅動程式或防火牆列為一般優化項目。Google Drive 若是工作所需，也不會建議直接停用，而是先調整同步範圍、離線檔案、頻寬與繁重工作時段。

### 使用前警語

本 Skill 主要提供診斷與建議，不代表所有電腦都適用相同設定。涉及防毒、TPM、BitLocker、Windows Update、系統服務、登錄檔或同步資料的操作，請先確認用途並備份重要資料。除非清楚知道影響，請不要任意關閉 Defender 即時防護、竄改防護、TPM、BitLocker、核心更新服務，或刪除 Google Drive 同步快取。若需要修改系統設定，建議一次只改一項，並保留復原方式。

### 使用前警語

本 Skill 主要提供診斷與建議，不代表所有電腦都適用相同設定。涉及防毒、TPM、BitLocker、Windows Update、系統服務、登錄檔或同步資料的操作，請先確認用途並備份重要資料。除非清楚知道影響，請不要任意關閉 Defender 即時防護、竄改防護、TPM、BitLocker、核心更新服務，或刪除 Google Drive 同步快取。若需要修改系統設定，建議一次只改一項，並保留復原方式。

## 使用方式

將 `windows-boot-diagnostics` 資料夾放入 Agent 的 Skill 目錄，讓 Agent 載入其中的 `SKILL.md`。各家 Agent 可以忽略 `agents/openai.yaml`，直接依照標準 `SKILL.md`、參考文件與 PowerShell 腳本執行。

唯讀診斷腳本位於：

```text
scripts/collect_boot_diagnostics.ps1
```

它會產生 `windows-boot-diagnostics/v1` 格式的 JSON 快照，讓 Agent 能比較重開機前後的開機時間、延遲事件、服務與系統負載。

## 建議的使用流程

1. 先記錄症狀：是 BIOS／廠牌標誌停留久，還是進入桌面後很久不能操作。
2. 先做唯讀診斷，至少比較數次真正的完整重開機，不把睡眠喚醒當成新開機。
3. 依證據將原因分成更新、防毒掃描、必要同步、非必要啟動程式、服務／驅動程式逾時或應用程式當機。
4. 一次只調整一個小群組，重新開機後用相同指標驗證改善或退回。
5. 對 Defender、TPM、BitLocker、Windows Update 與 Google Drive 等重要功能，先確認使用需求與安全影響。

## 相關檔案

- `SKILL.md`：各家 Agent 可讀取的完整操作流程。
- `references/interpretation.md`：事件代碼、服務與常見原因的判讀參考。
- `scripts/collect_boot_diagnostics.ps1`：Windows 唯讀診斷腳本。

## 授權與使用

本專案提供給需要檢查 Windows 開機效能的使用者與 Agent 參考。執行任何會改變系統安全性、服務狀態或使用者資料的操作前，請先確認範圍、備份與復原方式。
