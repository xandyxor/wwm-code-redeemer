param([switch]$SelfTest,[switch]$Elevated,[switch]$AppSelfTest)
$ErrorActionPreference='Stop'

function Get-ElevatedArguments([string]$LauncherPath) {
    return @('-NoLogo','-NoProfile','-STA','-ExecutionPolicy','Bypass','-File',('"'+$LauncherPath+'"'),'-Elevated')
}
function Write-LaunchLog([string]$Message) {
    try {
        $logDir=Join-Path $PSScriptRoot 'data'
        if (!(Test-Path -LiteralPath $logDir)) { $null=New-Item -ItemType Directory -Path $logDir }
        ('{0} [PID {1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'),$PID,$Message) |
            Add-Content -LiteralPath (Join-Path $logDir 'startup.log') -Encoding UTF8
    } catch { Write-Warning ('啟動紀錄無法寫入：'+$_.Exception.Message) }
}

try {
    if (!('RedeemRights' -as [type])) { Add-Type -Path (Join-Path $PSScriptRoot 'Rights.cs') }
    if ($SelfTest) {
        if (![RedeemRights]::NeedsElevation(0x2000,0x3000)) { throw 'Normal tool must elevate for administrator game.' }
        if ([RedeemRights]::NeedsElevation(0x3000,0x3000)) { throw 'Administrator tool must not elevate again.' }
        if ([RedeemRights]::NeedsElevation(0x2000,0x2000)) { throw 'Equal normal rights must not elevate.' }
        if ([RedeemRights]::NeedsElevation(-1,0x3000)) { throw 'Unknown rights must not cause elevation.' }
        if ([RedeemRights]::ProcessIntegrity(-1) -ne -1) { throw 'Invalid process must return unknown.' }
        $testPath='C:\測試 空間\Launch.ps1'
        $testArgs=@(Get-ElevatedArguments $testPath)
        if ($testArgs[-2] -cne ('"'+$testPath+'"') -or $testArgs[-1] -ne '-Elevated') { throw 'Elevated child must rerun quoted launcher path, not main script.' }
        if ($testArgs -notcontains '-STA') { throw 'Elevated child must use STA.' }
        Write-Output 'Launcher tests passed: integrity decisions, quoted Unicode path, elevated bootstrap routing, STA.'
        exit 0
    }
    $toolPath=Join-Path $PSScriptRoot 'Redeem.ps1'
    if (!(Test-Path -LiteralPath $toolPath)) { throw '找不到 Redeem.ps1。請將完整程式放在同一個資料夾。' }
    $own=[RedeemRights]::OwnIntegrity()
    if (!$AppSelfTest) { Write-LaunchLog ("Launcher entered; elevatedFlag=$Elevated; rights="+[RedeemRights]::Label($own)) }
    if ($Elevated -and $own -lt 0x3000) { throw '管理員啟動未成功取得較高權限，已停止重複升權。請對 Start.cmd 按右鍵，以系統管理員身分執行。' }
    $needsAdmin=$false
    if (!$Elevated -and !$AppSelfTest) {
        foreach ($game in @(Get-Process -Name wwm -ErrorAction SilentlyContinue)) {
            if ($game.MainWindowHandle -ne [IntPtr]::Zero -and [RedeemRights]::NeedsElevation($own,[RedeemRights]::ProcessIntegrity($game.Id))) { $needsAdmin=$true; break }
        }
    }
    if ($needsAdmin) {
        Write-Host '正在以管理員權限開啟工具，請自行完成 Windows 管理員確認。'
        Write-LaunchLog 'Requesting administrator bootstrap.'
        $powershellPath=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $arguments=@(Get-ElevatedArguments $PSCommandPath)
        $child=Start-Process -FilePath $powershellPath -ArgumentList $arguments -WorkingDirectory $PSScriptRoot -Verb RunAs -WindowStyle Hidden -PassThru
        Write-LaunchLog ("Administrator bootstrap created; childPID="+$child.Id)
        exit 0
    }
    if ($AppSelfTest) { & $toolPath -SelfTest }
    else { Write-LaunchLog 'Opening main interface.'; & $toolPath; Write-LaunchLog 'Main interface finished.' }
} catch {
    $failure=$_.Exception.GetBaseException().Message
    if ($SelfTest -or $AppSelfTest) { throw }
    Write-LaunchLog ("STARTUP FAILED: "+$_.Exception.ToString())
    Write-Host ('啟動失敗：'+$failure) -ForegroundColor Red
    try {
        Add-Type -AssemblyName System.Windows.Forms
        [void][Windows.Forms.MessageBox]::Show(("啟動失敗："+$failure+"`r`n`r`n詳細紀錄："+(Join-Path $PSScriptRoot 'data\startup.log')),'兌換助手啟動失敗')
    } catch { Write-Warning '無法顯示錯誤視窗，請查看 data\startup.log。' }
    exit 1
}
