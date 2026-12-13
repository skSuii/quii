<#
.SYNOPSIS
  恢复演练 / 恢复备份（详细设计08 §11.2）。默认只校验，不覆盖；必须显式 -Force。
.EXAMPLE
  .\scripts\restore.ps1 -BackupDir backup\backup_20261206_120000 -Force
  .\scripts\restore.ps1 -BackupDir ... -Force -RestoreConfig
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$BackupDir,
    [string]$ConfigPath = "config/server.json",
    [switch]$Force,
    [switch]$RestoreConfig
)

$ErrorActionPreference = "Stop"
$scriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = Split-Path -Parent $scriptRoot

$configFile = if ([IO.Path]::IsPathRooted($ConfigPath)) { $ConfigPath } else { Join-Path $root $ConfigPath }
if (-not (Test-Path $configFile)) {
    throw "配置文件不存在: $configFile"
}
$config = Get-Content -Raw -Encoding UTF8 -Path $configFile | ConvertFrom-Json
$baseDir = Split-Path -Parent $configFile
function Resolve-DataPath([string]$raw) {
    if ([IO.Path]::IsPathRooted($raw)) { return $raw }
    return (Join-Path $baseDir $raw)
}

$backup = if ([IO.Path]::IsPathRooted($BackupDir)) { $BackupDir } else { Join-Path $root $BackupDir }
$backupDb = Join-Path $backup "pricepair.db"
$sumsFile = Join-Path $backup "SHA256SUMS.txt"
$backupConfig = Join-Path $backup "config.json"
if (-not (Test-Path $backupDb)) { throw "备份数据库不存在: $backupDb" }
if (-not (Test-Path $sumsFile)) { throw "缺少 SHA256SUMS.txt，拒绝恢复: $backup" }

# 1. 校验哈希：文件缺失或不一致立即中止。
$checks = 0
foreach ($line in (Get-Content -Encoding UTF8 -Path $sumsFile)) {
    if ($line -match '^([0-9a-fA-F]{64})\s+(.+)$') {
        $expected = $Matches[1].ToLowerInvariant()
        $file = Join-Path $backup $Matches[2].Trim()
        if (-not (Test-Path $file)) { throw "校验文件缺失: $file" }
        $actual = (Get-FileHash -Path $file -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($actual -ne $expected) { throw "SHA256 不一致: $(Split-Path -Leaf $file)" }
        $checks++
    }
}
Write-Host "SHA256 校验通过: $checks 个文件"

# 2. 校验备份库可读性与迁移版本。
$sqlite = Get-Command sqlite3 -ErrorAction SilentlyContinue
if (-not $sqlite) { throw "未找到 sqlite3.exe，请加入 PATH" }
$dbSqlite = ($backupDb -replace '\\', '/')
$integrity = & $sqlite.Source $dbSqlite "PRAGMA integrity_check;"
if ($LASTEXITCODE -ne 0 -or (($integrity -join "`n").Trim() -ne "ok")) {
    throw "备份库 integrity_check 未通过，拒绝恢复"
}
$schemaCount = & $sqlite.Source $dbSqlite "SELECT COUNT(*) FROM schema_migrations;"
if ($LASTEXITCODE -ne 0 -or [int]($schemaCount[0]) -le 0) {
    throw "备份库无迁移记录，拒绝恢复"
}
Write-Host "数据库校验通过: integrity_check=ok, 迁移版本数=$($schemaCount[0])"

# 3. 服务必须停止，否则复制可能得到不完整文件。
if (
    (Get-Process -Name Quote -ErrorAction SilentlyContinue) -or
    (Get-Process -Name electron -ErrorAction SilentlyContinue)
) {
    throw "Quote 仍在运行，必须先退出应用再恢复"
}
if (-not $Force) {
    Write-Warning "当前为演练模式（未指定 -Force），已完成校验但未覆盖任何文件。"
    Write-Host "恢复演练步骤：启动服务 → 抽查任务/附件/需求卡/证据/审计 → 记录 RTO 与 RPO。"
    return
}

$targetDb = Resolve-DataPath $config.database.path
$parent = Split-Path -Parent $targetDb
if (-not (Test-Path $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
Copy-Item -Path $backupDb -Destination $targetDb -Force
Write-Host "数据库已恢复: $targetDb"

if ($RestoreConfig) {
    if (-not (Test-Path $backupConfig)) { throw "备份中缺少 config.json" }
    Copy-Item -Path $backupConfig -Destination $configFile -Force
    Write-Host "配置已恢复: $configFile"
}

# 4. WAL/SHM 残留可能导致旧数据回放，恢复后必须清掉。
foreach ($suffix in @("-wal", "-shm")) {
    $sidecar = "$targetDb$suffix"
    if (Test-Path $sidecar) {
        Remove-Item -Path $sidecar -Force
        Write-Warning "已清理残留文件: $sidecar"
    }
}

Write-Host "恢复完成。请启动服务并抽查：任务 1001、附件 101、需求卡字段、草稿 7001 的 6 条证据、审计记录。"
Write-Host "请记录恢复耗时（RTO）与数据丢失窗口（RPO）；任一抽查失败即判定演练失败。"
