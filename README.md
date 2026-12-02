# Set-YaHeiUIFont

在保留 Windows 显示语言的同时，让桌面、资源管理器图标和经典 Win32 界面优先使用微软雅黑。需要 Windows、PowerShell 7（`pwsh`）和已安装的微软雅黑字体。

## 使用

在仓库目录打开 PowerShell 7，先预览本机有哪些设置需要修改。加上 `-Verbose` 可以看到具体的注册表值名。

```powershell
.\Set-YaHeiUIFont.ps1 -WhatIf -Verbose
```

确认后，用**当前账户**以管理员身份打开 PowerShell 7，在同一目录运行脚本。

```powershell
.\Set-YaHeiUIFont.ps1
```

脚本会在写入前备份即将修改的值，并输出备份文件的完整路径。已有设置符合目标时，重复运行会直接结束。有改动时，保存工作并重启 Windows，让系统重新加载字体链接。

## 调整范围

| 设置 | 效果 |
| --- | --- |
| 当前账户的 `WindowMetrics\IconFont` | 将桌面和资源管理器图标标题的字体设为 `Microsoft YaHei UI`，保留原有字号、字重等属性。英文图标标题也会使用该字体。 |
| 系统的 `FontLink\SystemLink` | 对 Segoe UI、Tahoma、Microsoft Sans Serif 等非衬线界面字体，将链接列表中已有的雅黑条目移到最前，保留字重、缩放参数和其他候选的相对顺序。 |
| 系统的 `FontSubstitutes` | 将经典对话框使用的 `MS Shell Dlg` 和 `MS Shell Dlg 2` 两个别名指向 `Microsoft YaHei UI`。 |

64 位 Windows 会同时处理 64 位和 32 位程序使用的系统配置。Windows 11 新版右键菜单的 DirectWrite 排版有独立的字体回退规则，中文仍可能按菜单的排版语言选择其他字形。

## 备份和还原

默认备份目录为 `%LOCALAPPDATA%\YaHeiFontSettings\Backups`。也可以在应用时通过 `-BackupDirectory` 指定目录。

```powershell
.\Set-YaHeiUIFont.ps1 -BackupDirectory .\font-backups
```

要撤销某次修改，在原计算机、原账户下使用那次运行生成的 JSON 文件。先用 `-WhatIf` 预览，再执行还原。

```powershell
$backup = Read-Host '粘贴备份 JSON 文件的完整路径'
.\Set-YaHeiUIFont.ps1 -Restore $backup -WhatIf -Verbose
.\Set-YaHeiUIFont.ps1 -Restore $backup
```

如果某个值在备份后又被改成了第三种设置，脚本会停止并报告值名。还原写入后，同样需要重启 Windows。

## 许可证

[WTFPL v2](LICENSE)
