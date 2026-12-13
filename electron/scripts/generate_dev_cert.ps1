<#
.SYNOPSIS
  生成开发/受控内网用的自签证书（TLS 1.2+）。不要用于公网；生产用内网 CA 签发。
.EXAMPLE
  .\scripts\generate_dev_cert.ps1
  .\scripts\generate_dev_cert.ps1 -DnsName pq.local -Days 365 -Force
#>
[CmdletBinding()]
param(
    [string]$OutDir = "config/certs",
    [string]$DnsName = "localhost",
    [ValidateRange(1, 3650)]
    [int]$Days = 365,
    [switch]$Force
)

$ErrorActionPreference = "Stop"
$scriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = Split-Path -Parent $scriptRoot
$out = if ([IO.Path]::IsPathRooted($OutDir)) { $OutDir } else { Join-Path $root $OutDir }

$openssl = Get-Command openssl -ErrorAction SilentlyContinue
if (-not $openssl) {
    foreach ($candidate in @(
        "C:\Program Files\Git\usr\bin\openssl.exe",
        "C:\Program Files\Git\mingw64\bin\openssl.exe"
    )) {
        if (Test-Path $candidate) { $openssl = Get-Command $candidate; break }
    }
}
if (-not $openssl) {
    throw "未找到 openssl.exe：请安装 Git for Windows（自带 openssl）或将其加入 PATH。"
}

New-Item -ItemType Directory -Path $out -Force | Out-Null
$cert = Join-Path $out "cert.pem"
$key = Join-Path $out "key.pem"
if ((Test-Path $cert) -or (Test-Path $key)) {
    if (-not $Force) { throw "证书或私钥已存在；确认覆盖请加 -Force" }
}

& $openssl.Source req -x509 -newkey rsa:2048 -sha256 -nodes -days $Days `
    -keyout $key -out $cert `
    -subj "/CN=$DnsName" `
    -addext "subjectAltName=DNS:$DnsName,IP:127.0.0.1"
if ($LASTEXITCODE -ne 0 -or -not (Test-Path $cert) -or -not (Test-Path $key)) {
    throw "openssl 生成证书失败（exit=$LASTEXITCODE）"
}

Write-Host "已生成: $cert"
Write-Host "已生成: $key（无口令；请限制文件权限，不要提交到仓库）"
Write-Host "在 config/server.json 的 server 节点填入："
Write-Host "  `"tls_cert`": `"certs/cert.pem`","
Write-Host "  `"tls_key`": `"certs/key.pem`""
Write-Warning "自签证书仅用于开发或受控内网；客户端需受控信任，生产环境请使用内网 CA 证书。"
