#requires -Version 7.0
<#
.SYNOPSIS
配置 Windows 图标标题字体、经典界面字体链接和对话框字体别名。
.DESCRIPTION
在当前账户的 IconFont 中只替换字体名称。把系统已有非衬线界面字体链中的雅黑
条目前移，保留缩放参数、字重和其他字体的相对顺序。将 MS Shell Dlg 和
MS Shell Dlg 2 指向 Microsoft YaHei UI。64 位 Windows 同时处理两种注册表视图。
仅在有实际改动时写备份；默认保存在当前用户的 LocalAppData\YaHeiFontSettings\Backups。
写入时请用当前账户的管理员 PowerShell 7。全部修改为持久设置，可保存工作后重启
以加载新的字体链接。新版菜单中的 DirectWrite 回退由其排版语言和应用决定。
.EXAMPLE
.\Set-YaHeiUIFont.ps1 -WhatIf
.EXAMPLE
.\Set-YaHeiUIFont.ps1
.EXAMPLE
.\Set-YaHeiUIFont.ps1 -BackupDirectory .\font-backups
.EXAMPLE
.\Set-YaHeiUIFont.ps1 -Restore .\font-backups\before-example.json -WhatIf
.EXAMPLE
.\Set-YaHeiUIFont.ps1 -Restore .\font-backups\before-example.json
#>
[CmdletBinding(SupportsShouldProcess, DefaultParameterSetName='Apply')]
param(
    [Parameter(ParameterSetName='Apply')]
    [string]$BackupDirectory,
    [Parameter(Mandatory, ParameterSetName='Restore')]
    [ValidateNotNullOrEmpty()][string]$Restore
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
if (-not $IsWindows) { throw '此脚本需要 Windows 和 PowerShell 7。' }

$font = 'Microsoft YaHei UI'
$dialogNames = 'MS Shell Dlg', 'MS Shell Dlg 2'
$sans = '^(?:Dotum(?:Che)?|Ebrima|Gadugi|Gulim(?:Che)?|Khmer UI|Lao UI|Leelawadee|Lucida Sans Unicode|Malgun Gothic|Meiryo|Microsoft JhengHei|Microsoft Sans Serif|MS (?:Gothic|PGothic|UI Gothic)|Nirmala UI|Segoe UI|Tahoma|Yu Gothic UI)(?: |$)'
$special = '\b(?:Symbols?|Emoji|Icons?|Historic|Math)\b'
$yahei = '^MSYH(?:BD|L)?\.TTC,Microsoft YaHei(?: UI)?(?: Bold| Light)?(?:,|$)'
$views = if ([Environment]::Is64BitOperatingSystem) { 'Registry64','Registry32' } else { 'Registry32' }
$paths = @{
    Icon   = 'Control Panel\Desktop\WindowMetrics'
    Link   = 'SOFTWARE\Microsoft\Windows NT\CurrentVersion\FontLink\SystemLink'
    Dialog = 'SOFTWARE\Microsoft\Windows NT\CurrentVersion\FontSubstitutes'
}
$kinds = @{Icon='Binary'; Link='MultiString'; Dialog='String'}
$userSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value

function Open-FontKey($group, $view, [bool]$writable) {
    $hive = if ($group -eq 'Icon') { 'CurrentUser' } else { 'LocalMachine' }
    $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey($hive, $view)
    try { $key = $base.OpenSubKey($paths[$group], $writable) } finally { $base.Dispose() }
    if ($null -eq $key) { throw "找不到注册表项 $hive\$($paths[$group]) ($view)。" }
    return $key
}

# JSON 用 Base64 保存完整的 LOGFONTW，用数组保存 REG_MULTI_SZ（包括单元素数组）。
function Read-FontValue($key, $group, $name) {
    $value = $key.GetValue($name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
    if ($null -eq $value) { return $null }
    if ($key.GetValueKind($name).ToString() -ne $kinds[$group]) { throw "注册表值类型异常：$name" }
    if ($group -eq 'Icon') { return [Convert]::ToBase64String($value) }
    if ($group -eq 'Link') { return ,([string[]]$value) }
    return $value
}

function Test-EqualValue($a, $b) {
    if ($null -eq $a -or $null -eq $b) { return ($null -eq $a -and $null -eq $b) }
    return [string]::Equals(
        (ConvertTo-Json -Compress -InputObject $a),
        (ConvertTo-Json -Compress -InputObject $b), [StringComparison]::Ordinal)
}

function Get-DesiredValue($group, $before) {
    switch ($group) {
        Icon {
            if ($null -eq $before) { throw '缺少 IconFont，无法保留现有字号等属性。' }
            $bytes = [Convert]::FromBase64String($before)
            if ($bytes.Length -ne 92) { throw 'IconFont 并非预期的 92 字节 LOGFONTW。' }
            $nameBytes = [Text.Encoding]::Unicode.GetBytes($font)
            [Array]::Clear($bytes, 28, 64)
            $nameBytes.CopyTo($bytes, 28)
            return [Convert]::ToBase64String($bytes)
        }
        Link {
            [string[]]$first = @($before -match $yahei)
            return ,([string[]]($first + @($before -notmatch $yahei)))
        }
        Dialog { return $font }
    }
}

function Write-FontValue($key, $item, $data) {
    if ($null -eq $data) {
        $key.DeleteValue($item.Name, $false)
        return
    }
    switch ($item.Group) {
        Icon   { $key.SetValue($item.Name,[Convert]::FromBase64String($data),'Binary') }
        Link   { $key.SetValue($item.Name,[string[]]$data,'MultiString') }
        Dialog { $key.SetValue($item.Name,[string]$data,'String') }
    }
}

function Get-FontPlan {
    $fontDir = Join-Path $env:WINDIR 'Fonts'
    if (-not [IO.File]::Exists((Join-Path $fontDir 'msyh.ttc'))) { throw '系统中缺少微软雅黑字体文件 msyh.ttc。' }
    foreach ($group in 'Icon','Link','Dialog') {
        $groupViews = if ($group -eq 'Icon') { 'Default' } else { $views }
        foreach ($view in $groupViews) {
            $key = Open-FontKey $group $view $false
            try {
                $names = switch ($group) {
                    Icon { 'IconFont' }
                    Link { $key.GetValueNames() | Where-Object { $_ -match $sans -and $_ -notmatch $special } | Sort-Object }
                    Dialog { $dialogNames }
                }
                foreach ($name in $names) {
                    $before = Read-FontValue $key $group $name
                    if ($group -eq 'Link') {
                        $linked = @($before -match $yahei)
                        if (!$linked.Count) { Write-Verbose "$view $name 没有已有的雅黑候选。"; continue }
                        foreach ($entry in $linked) {
                            $file = ($entry -split ',',2)[0]
                            if (-not [IO.File]::Exists((Join-Path $fontDir $file))) { throw "缺少字体文件 $file。" }
                        }
                    }
                    $after = Get-DesiredValue $group $before
                    if (-not (Test-EqualValue $before $after)) {
                        [pscustomobject]@{ Group=$group; View=$view; Name=$name; Before=$before; After=$after }
                    }
                }
            } finally { $key.Dispose() }
        }
    }
}

function Read-RestorePlan($path) {
    $document = Get-Content -LiteralPath $path -Raw -Encoding utf8 | ConvertFrom-Json
    if ($document.Format -cne 'YaHeiFontSettings/1' -or $document.UserSid -ne $userSid -or
        $document.Computer -ne [Environment]::MachineName) { throw '备份格式、计算机或用户与当前环境不符。' }
    $seen = @{}
    foreach ($item in $document.Changes) {
        $allowed = switch -CaseSensitive ($item.Group) {
            Icon { $item.View -ceq 'Default' -and $item.Name -ceq 'IconFont' -and $item.Before -is [string] }
            Link { $item.View -cin $views -and $item.Name -match $sans -and $item.Name -notmatch $special -and $item.Before -is [array] }
            Dialog { $item.View -cin $views -and $item.Name -cin $dialogNames -and ($null -eq $item.Before -or $item.Before -is [string]) }
            default { $false }
        }
        $id = "$($item.Group)/$($item.View)/$($item.Name)"
        if (!$allowed -or $seen.ContainsKey($id)) { throw "备份包含意外项目：$id" }
        $seen[$id] = $true
        if (-not (Test-EqualValue (Get-DesiredValue $item.Group $item.Before) $item.After)) { throw "备份中的值不一致：$id" }
        $key = Open-FontKey $item.Group $item.View $false
        try { $current = Read-FontValue $key $item.Group $item.Name } finally { $key.Dispose() }
        if (Test-EqualValue $current $item.Before) { continue }
        if (-not (Test-EqualValue $current $item.After)) { throw "这项设置后来又被修改过，已停止恢复：$id" }
        [pscustomobject]@{ Group=$item.Group; View=$item.View; Name=$item.Name; Before=$item.After; After=$item.Before }
    }
}

function Save-FontBackup($changes) {
    $dir = if ($BackupDirectory) {
        $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($BackupDirectory)
    } else {
        Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'YaHeiFontSettings\Backups'
    }
    $null = [IO.Directory]::CreateDirectory($dir)
    $file = Join-Path $dir ('before-{0}-{1}.json' -f (Get-Date -Format 'yyyyMMdd-HHmmss'),[guid]::NewGuid().ToString('N').Substring(0,8))
    $data = [ordered]@{ Format='YaHeiFontSettings/1'; Computer=[Environment]::MachineName; UserSid=$userSid; Changes=@($changes) }
    $json = ConvertTo-Json -InputObject $data -Depth 7
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($json)
    $stream = [IO.File]::Open($file,'CreateNew','Write','None')
    try { $stream.Write($bytes,0,$bytes.Length); $stream.Flush($true) } finally { $stream.Dispose() }
    return $file
}

function Set-FontPlan($changes, [bool]$saveBackup) {
    $completed = [Collections.Generic.List[object]]::new()
    $handles = @{}
    try {
        # 先验证写权限，避免只改了用户字体才发现机器级配置不可写。
        foreach ($item in $changes) {
            $id = "$($item.Group)/$($item.View)"
            if (!$handles.ContainsKey($id)) { $handles[$id] = Open-FontKey $item.Group $item.View $true }
        }
        if ($saveBackup) { Write-Host "还原备份：$(Save-FontBackup $changes)" }
        foreach ($item in $changes) {
            $key = $handles["$($item.Group)/$($item.View)"]
            $current = Read-FontValue $key $item.Group $item.Name
            if (Test-EqualValue $current $item.After) { continue }
            if (-not (Test-EqualValue $current $item.Before)) { throw "设置在执行期间发生变化：$($item.Name)" }
            Write-FontValue $key $item $item.After
            $completed.Add($item)
        }
        foreach ($item in $changes) {
            $key = $handles["$($item.Group)/$($item.View)"]
            if (-not (Test-EqualValue (Read-FontValue $key $item.Group $item.Name) $item.After)) { throw "回读验证失败：$($item.Name)" }
        }
    } catch {
        for ($i=$completed.Count-1; $i -ge 0; $i--) {
            $item = $completed[$i]
            $key = $handles["$($item.Group)/$($item.View)"]
            try {
                if (Test-EqualValue (Read-FontValue $key $item.Group $item.Name) $item.After) { Write-FontValue $key $item $item.Before }
            } catch { Write-Warning "自动回滚失败：$($item.Name)；请使用备份核对。" }
        }
        throw
    } finally { foreach ($key in $handles.Values) { $key.Dispose() } }
}

$restoring = $PSCmdlet.ParameterSetName -eq 'Restore'
$changes = @(if ($restoring) { Read-RestorePlan $Restore } else { Get-FontPlan })
if (!$changes.Count) { Write-Host '已核对，所有目标值均符合要求，无需写入。'; return }
foreach ($item in $changes) { Write-Verbose "$($item.Group) / $($item.View) / $($item.Name)" }
$action = if ($restoring) { '从备份恢复' } else { '应用微软雅黑设置' }
$summary = ($changes | Group-Object Group | ForEach-Object { "$($_.Name)=$($_.Count)" }) -join ', '
if (!$PSCmdlet.ShouldProcess("$($changes.Count) 项字体设置 ($summary)", $action)) { return }
$principal = [Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())
if (($changes.Group -contains 'Link' -or $changes.Group -contains 'Dialog') -and
    !$principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw '请使用当前账户的管理员 PowerShell 7 执行，或加 -WhatIf 预览。' }
Set-FontPlan $changes (!$restoring)
Write-Host "已完成并回读核对 $($changes.Count) 项。保存工作后重启 Windows 以重新加载字体配置。"
