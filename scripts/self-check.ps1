<#
  学而思学习机（TALIH-PD1）Windows 投屏 —— 升级 / 换线 / 换电脑 后一键自检
  用法：双击同目录的 self-check.bat
  性质：以只读为主；唯一写入是把平板亮度原值写回一次，用来验证权限是否还在
  说明：本项目为非官方工具，与学而思 / 好未来无关；仅使用 Android 标准 ADB 调试与开源 scrcpy。
#>

param([switch]$NoPause)

$ErrorActionPreference = 'Continue'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}

$script:ok = 0; $script:warn = 0; $script:fail = 0

function Say {
  param([string]$tag, [string]$msg, [string]$tip)
  switch ($tag) {
    'OK'   { Write-Host "[通过] $msg" -ForegroundColor Green;  $script:ok++ }
    'WARN' { Write-Host "[注意] $msg" -ForegroundColor Yellow; $script:warn++ }
    'FAIL' { Write-Host "[异常] $msg" -ForegroundColor Red;    $script:fail++ }
  }
  if ($tip) { Write-Host "       -> $tip" -ForegroundColor DarkGray }
}

$dir = $PSScriptRoot
if (-not $dir) { $dir = Split-Path -Parent $MyInvocation.MyCommand.Path }

Write-Host ""
Write-Host "======== 学而思学习机（TALIH-PD1）投屏 自检 ========" -ForegroundColor Cyan
Write-Host "目录: $dir"
Write-Host ("时间: " + (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'))
Write-Host "说明: 非官方开源工具，与学而思无关，仅使用标准 ADB 调试。" -ForegroundColor DarkGray
Write-Host ""

# ---------- 1. adb ----------
$adb = Join-Path $dir 'adb.exe'
if (Test-Path $adb) {
  Say 'OK' "adb.exe 存在"
} else {
  $cmd = Get-Command adb.exe -ErrorAction SilentlyContinue
  if ($cmd) { $adb = $cmd.Source; Say 'WARN' "本目录没有 adb.exe，改用系统里的：$adb" }
  else { Say 'FAIL' "找不到 adb.exe" "把本脚本放回 scrcpy 工具目录（与 adb.exe 同级）再运行；或先解压官方 scrcpy Windows 包" }
}
if (-not (Test-Path $adb)) {
  Write-Host ""
  Write-Host "缺少 adb，后续检查跳过。" -ForegroundColor Red
  if (-not $NoPause) { Read-Host "按回车退出" }
  exit 1
}

# ---------- 2. 设备状态 ----------
$devOut = (& $adb devices) 2>&1 | Out-String
$state = 'none'; $serial = ''
foreach ($l in ($devOut -split "`r?`n")) {
  if ($l -match '^(\S+)\s+(device|offline|unauthorized|authorizing|recovery|sideload)\s*$') {
    $serial = $matches[1]; $state = $matches[2]; break
  }
}
switch ($state) {
  'device'       { Say 'OK'   "设备已连接：$serial" }
  'unauthorized' { Say 'FAIL' "设备插上了但没授权" "平板上弹出「是否允许USB调试」时勾选「一律允许」再点允许；没弹窗就拔插一次数据线" }
  'offline'      { Say 'FAIL' "设备处于 offline 状态" "拔插数据线；关掉傲软投屏/手机助手等抢 ADB 端口的软件；仍不行就 adb kill-server 后重试" }
  'authorizing'  { Say 'WARN' "正在授权中，等几秒重新运行本脚本" }
  default        { Say 'FAIL' "没有检测到设备" "1) 数据线插主板直连的 USB 口，别插前面板或集线器 2) 平板开发者选项里「USB调试」打开 3) 换一根能传数据的线" }
}

if ($state -ne 'device') {
  Write-Host ""
  Write-Host ("结果：通过 $script:ok  注意 $script:warn  异常 $script:fail") -ForegroundColor Cyan
  if (-not $NoPause) { Read-Host "按回车退出" }
  exit 1
}

# ---------- 3. 平板基本信息 ----------
$model   = (& $adb shell getprop ro.product.model)   2>&1 | Out-String
$android = (& $adb shell getprop ro.build.version.release) 2>&1 | Out-String
$wmSize  = (& $adb shell wm size)    2>&1 | Out-String
$wmDens  = (& $adb shell wm density) 2>&1 | Out-String
Write-Host "机型: $($model.Trim())   Android: $($android.Trim())"
Write-Host "分辨率: $($wmSize.Trim() -replace "`r?`n", ' | ')   密度: $($wmDens.Trim() -replace "`r?`n", ' | ')"

# ---------- 4. 亮度控制权限 ----------
$br = ((& $adb shell settings get system screen_brightness) 2>&1 | Out-String).Trim()
if ($br -match '^\d+$') {
  $null = (& $adb shell settings put system screen_brightness $br) 2>&1
  $br2 = ((& $adb shell settings get system screen_brightness) 2>&1 | Out-String).Trim()
  if ($br2 -eq $br) { Say 'OK' "亮度可读可写（当前 $br/255）" }
  else { Say 'WARN' "亮度写入后读回不一致（$br -> $br2）" "省电助手的「关背光」可能失效，实际以摸平板是否变黑为准" }
} else {
  Say 'FAIL' "读不到屏幕亮度值：$br" "省电助手的关背光会失效；升级后系统可能收紧了该设置"
}

# ---------- 5. 触摸事件能否读取 ----------
$tmp = Join-Path $env:TEMP ('talih_selftest_' + [guid]::NewGuid().ToString('N') + '.txt')
$tmpErr = Join-Path $env:TEMP 'talih_selftest_err.txt'
try {
  $p = Start-Process -FilePath $adb -ArgumentList 'shell','getevent -lt' -RedirectStandardOutput $tmp -RedirectStandardError $tmpErr -PassThru -WindowStyle Hidden
  Start-Sleep -Seconds 3
  if (-not $p.HasExited) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
  Start-Sleep -Milliseconds 300
  $txt = ''
  if (Test-Path $tmp) { $txt = Get-Content $tmp -Raw -ErrorAction SilentlyContinue }
  if ($txt -and $txt -match '/dev/input/event') {
    $cnt = ([regex]::Matches($txt, '/dev/input/event')).Count
    Say 'OK' "能读到触摸事件流（3 秒 $cnt 行）" "摸平板点亮屏幕的功能可用"
  } else {
    Say 'FAIL' "读不到触摸事件" "「摸平板点亮」会失效；把平板拔插一次再试，仍不行需要在平板端重新确认调试授权"
  }
} catch {
  Say 'FAIL' "触摸事件检查出错：$($_.Exception.Message)" "「摸平板点亮」可能失效"
} finally {
  Remove-Item $tmp, $tmpErr -Force -ErrorAction SilentlyContinue
}

# ---------- 6. 媒体音量 ----------
$vol = (& $adb shell cmd media_session volume --stream 3 --get) 2>&1 | Out-String
if ($vol -match 'volume is\s*(\d+)') {
  Say 'OK' "能读媒体音量（当前 $($matches[1])/15）"
  $null = (& $adb shell cmd media_session volume --stream 3 --set 15) 2>&1
  Say 'OK' "媒体音量已拉到 15/15"
} else {
  Say 'WARN' "读不到媒体音量：$($vol.Trim())" "声音偏小时可在平板侧手动拉满音量"
}

# ---------- 7. scrcpy ----------
$sc = Join-Path $dir 'scrcpy.exe'
if (Test-Path $sc) {
  $v = (& $sc --version) 2>&1 | Out-String
  $ver = ($v -split "`r?`n")[0]
  Say 'OK' "scrcpy.exe 存在：$ver"
  if (-not (Test-Path (Join-Path $dir 'scrcpy-server'))) { Say 'WARN' '缺少 scrcpy-server' '补回这个文件，否则无法启动投屏' }
} else {
  Say 'FAIL' "本目录没有 scrcpy.exe" "从官方 Release 下载 scrcpy Windows x64 包并解压到本目录"
}

# ---------- 8. 抢端口的软件 ----------
$rivals = Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match 'Apowersoft|ApowerMirror|AirDroid|AirPlayer|MobileGo|手机助手|HiSuite' }
if ($rivals) {
  Say 'WARN' ("检测到可能抢 ADB 端口的软件：" + (($rivals | Select-Object -ExpandProperty ProcessName -Unique) -join ', ')) "投屏期间把它退出，否则 adb 会反复 offline"
} else {
  Say 'OK' "没有发现抢端口的投屏/手机助手软件"
}

# ---------- 9. 省电助手 ----------
$helper = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -and $_.CommandLine -match 'power-helper\.ps1' }
if ($helper) { Say 'OK' "省电助手正在运行" }
else { Say 'WARN' "省电助手没在运行" "关背光/摸平板点亮不会生效；双击启动脚本它会自动带起来" }

# ---------- 10. 桌面快捷方式（可选） ----------
$desktop = [Environment]::GetFolderPath('Desktop')
$foundLnk = $null; $foundTarget = ''
try {
  $ws = New-Object -ComObject WScript.Shell
  foreach ($f in (Get-ChildItem -Path $desktop -Filter '*.lnk' -ErrorAction SilentlyContinue)) {
    try {
      $scObj = $ws.CreateShortcut($f.FullName)
      $t = $scObj.TargetPath
      if (($t -and $t -match 'start-original\.bat|start-16by9\.bat') -or $f.Name -match '学而思|Xueersi') {
        $foundLnk = $f.FullName; $foundTarget = $t; break
      }
    } catch {}
  }
} catch {}
if ($foundLnk) {
  if ($foundTarget -and (Test-Path $foundTarget)) { Say 'OK' "桌面快捷方式指向正常：$foundTarget" }
  else { Say 'WARN' "桌面快捷方式指向失效：$foundTarget" "重新右键 start-original.bat -> 发送到 -> 桌面快捷方式" }
} else {
  Say 'WARN' "桌面没有找到投屏快捷方式（可选）" "需要的话右键 start-original.bat -> 发送到 -> 桌面快捷方式"
}

Write-Host ""
Write-Host ("======== 结果：通过 $script:ok   注意 $script:warn   异常 $script:fail ========") -ForegroundColor Cyan
if ($script:fail -gt 0) {
  Write-Host "有异常项，按上面每条的提示处理；处理完再运行一次本自检。" -ForegroundColor Yellow
} elseif ($script:warn -gt 0) {
  Write-Host "基本可用，注意项按提示确认一下即可。" -ForegroundColor Yellow
} else {
  Write-Host "全部通过，可以直接双击 start-original.bat（或桌面快捷方式）开始上课。" -ForegroundColor Green
}
Write-Host ""
if (-not $NoPause) { Read-Host "按回车退出" }