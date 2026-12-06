<#
.SYNOPSIS
  生成一致性备份（详细设计08 §11.1）。备份目录含数据库、附件、配置、manifest 与 SHA256SUMS。
.EXAMPLE
  .\scripts\backup.ps1
  .\scripts\backup.ps1 -Prune        # 按 backup.keep 清理旧备份（需先确认恢复演练通过）
#>
[CmdletBinding()]
param(
    [string]$ConfigPath = "config/server.json",
    [string]$Destination,
    [switch]$Prune
)

$ErrorActionPreference = "Stop"
$scriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = Split-Path -Parent $scriptRoot

$configFile = if ([IO.Path]::IsPathRooted($ConfigPath)) { $ConfigPath } else { Join-Path $root $ConfigPath }
if (-not (Test-Path $configFile)) {
    throw "配置文件不存在: $configFile（可从 config/server.example.json 复制）"
}
$config = Get-Content -Raw -Encoding UTF8 -Path $configFile | ConvertFrom-Json
$baseDir = Split-Path -Parent $configFile

function Resolve-DataPath([string]$raw) {
    if ([IO.Path]::IsPathRooted($raw)) { return $raw }
    return (Join-Path $baseDir $raw)
}

$dbPath = Resolve-DataPath $config.database.path
$attachmentsDir = Resolve-DataPath $config.storage.attachments_dir
$backupRoot = Resolve-DataPath $config.backup.dir
$keep = [int]$config.backup.keep

$sqlite = Get-Command sqlite3 -ErrorAction SilentlyContinue
if (-not $sqlite) {
    throw "未找到 sqlite3.exe。请把 Android SDK platform-tools 或 SQLite 工具目录加入 PATH。"
}
if (-not (Test-Path $dbPath)) {
    throw "数据库不存在: $dbPath"
}

$stamp = Get-Date -Format "yyyyMMdd_HHmmss"
$dest = if ($Destination) { $Destination } else { Join-Path $backupRoot "backup_$stamp" }
New-Item -ItemType Directory -Path $dest -Force | Out-Null

$dbDest = Join-Path $dest "pricepair.db"
$dbSourceSqlite = ($dbPath -replace '\\', '/')
$dbDestSqlite = ($dbDest -replace '\\', '/')

# 在线一致性副本：sqlite3 .backup，而不是直接复制 WAL 中的数据库文件。
& $sqlite.Source $dbSourceSqlite ".backup '$dbDestSqlite'"
if ($LASTEXITCODE -ne 0 -or -not (Test-Path $dbDest)) {
    throw "sqlite3 .backup 失败（exit=$LASTEXITCODE）"
}

# 可读性校验：失败时保留现场并报错，避免生成“看起来成功”的备份。
$integrity = & $sqlite.Source $dbDestSqlite "PRAGMA integrity_check;"
if ($LASTEXITCODE -ne 0 -or (($integrity -join "`n").Trim() -ne "ok")) {
    throw "备份库 integrity_check 未通过: $($integrity -join ' ')"
}
$schemaCount = & $sqlite.Source $dbDestSqlite "SELECT COUNT(*) FROM schema_migrations;"
if ($LASTEXITCODE -ne 0 -or [int]($schemaCount[0]) -le 0) {
    throw "schema_migrations 为空或查询失败，备份不可用于恢复"
}

if (Test-Path $attachmentsDir) {
    Copy-Item -Path $attachmentsDir -Destination (Join-Path $dest "attachments") -Recurse -Force
}
Copy-Item -Path $configFile -Destination (Join-Path $dest "config.json") -Force

$versionMatch = Select-String -Path (Join-Path $root "rust/Cargo.toml") -Pattern '^version\s*=\s*"([^"]+)"' | Select-Object -First 1
$manifest = [ordered]@{
    createdAt      = (Get-Date).ToString("o")
    appVersion     = if ($versionMatch) { $versionMatch.Matches[0].Groups[1].Value } else { "unknown" }
    configPath     = $configFile
    configSha256   = (Get-FileHash -Path $configFile -Algorithm SHA256).Hash.ToLowerInvariant()
    database       = $config.database.path
    schemaVersion  = [int]($schemaCount[0])
    integrityCheck = "ok"
}
$manifestPath = Join-Path $dest "manifest.json"
$manifest | ConvertTo-Json -Depth 4 | Set-Content -Encoding UTF8 -Path $manifestPath

$hashes = @()
foreach ($file in @($dbDest, (Join-Path $dest "config.json"), $manifestPath)) {
    if (Test-Path $file) {
        $hash = (Get-FileHash -Path $file -Algorithm SHA256).Hash.ToLowerInvariant()
        $hashes += "$hash  $(Split-Path -Leaf $file)"
    }
}
$hashes | Set-Content -Encoding UTF8 -Path (Join-Path $dest "SHA256SUMS.txt")

if ($Prune) {
    Write-Warning "按备份保留策略清理：请先确认最近一次恢复演练通过（详细设计08 §11.2）。"
    $dirs = Get-ChildItem -Path $backupRoot -Directory -Filter "backup_*" -ErrorAction SilentlyContinue |
        Sort-Object Name -Descending
    if ($dirs.Count -gt $keep) {
        $dirs | Select-Object -Skip $keep | ForEach-Object {
            Write-Host "删除旧备份: $($_.FullName)"
            Remove-Item -Path $_.FullName -Recurse -Force
        }
    }
} else {
    Write-Warning "未指定 -Prune，旧备份未清理；确认恢复演练通过后再执行清理。"
}

Write-Host "备份完成: $dest"
Write-Host "下一步：至少一份复制到离线/异机；每季度或升级前执行 .\scripts\restore.ps1 演练。"
