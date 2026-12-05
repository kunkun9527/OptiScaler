# 给 OptiScaler 的 dxgi.dll 签名，让带反作弊的游戏（如蓝色星原 ACE）放行。
# OptiScaler\plugins 里签名无效的 .asi / .dll（如 MFG Unlocker）也会用同一张证书一起签。
# 在你自己的电脑上生成一张只属于你的证书；签完立刻删除私钥，别人无法用它签任何东西。
# 用法：双击同目录的“一键签名.bat”；卸载证书：双击“删除签名证书.bat”。
param([switch]$Remove, [string]$Target)
$ErrorActionPreference = 'Stop'
$prefix = 'OptiScaler-LocalSign'

function Get-OurRootCerts {
    $s = New-Object Security.Cryptography.X509Certificates.X509Store('Root', 'CurrentUser')
    $s.Open('ReadOnly'); $c = @($s.Certificates | Where-Object { $_.Subject -like "CN=$prefix*" }); $s.Close(); $c
}
function Remove-RootCerts($certs) {
    if (-not $certs) { return }
    $s = New-Object Security.Cryptography.X509Certificates.X509Store('Root', 'CurrentUser')
    $s.Open('ReadWrite')
    foreach ($c in $certs) { $s.Remove($c); Write-Host "已删除证书：$($c.Subject)  $($c.Thumbprint)" }
    $s.Close()
}

if ($Remove) {
    $old = Get-OurRootCerts
    if (-not $old) { Write-Host '没有找到本工具生成的证书。' ; exit 0 }
    Write-Host 'Windows 会弹窗询问是否删除证书，请点“是”。'
    Remove-RootCerts $old
    Write-Host '完成。之后用它签过的 dxgi.dll 和插件会变成“不受信任”，带反作弊的游戏会拦截它们。'
    exit 0
}

# 找 dxgi.dll：先看参数，再看本工具所在目录和上一级目录（游戏目录）
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$candidates = @()
if ($Target) { $candidates += $Target }
$candidates += (Join-Path $here 'dxgi.dll'), (Join-Path (Split-Path -Parent $here) 'dxgi.dll')
$dll = $candidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $dll) {
    Write-Host '没找到 dxgi.dll。请把“签名工具”文件夹放在游戏目录（和 dxgi.dll 同一层）里再运行。' -ForegroundColor Red
    exit 1
}
$dll = (Resolve-Path -LiteralPath $dll).Path
$vi = (Get-Item -LiteralPath $dll).VersionInfo
if (("$($vi.ProductName) $($vi.FileDescription) $($vi.InternalName)") -notmatch 'Opti') {
    Write-Host "注意：$dll 看起来不是 OptiScaler（产品名：$($vi.ProductName)）。" -ForegroundColor Yellow
    if ((Read-Host '仍然要签名吗？输入 y 继续') -ne 'y') { exit 1 }
}
# plugins 里已有有效签名的文件（如 NVIDIA 官方签名）保留原签名，其余一起签
$files = @($dll)
$plugins = Join-Path (Split-Path -Parent $dll) 'OptiScaler\plugins'
if (Test-Path -LiteralPath $plugins) {
    $files += @(Get-ChildItem -LiteralPath $plugins -File | Where-Object { $_.Extension -in '.asi', '.dll' } |
        Where-Object { (Get-AuthenticodeSignature -LiteralPath $_.FullName).Status -ne 'Valid' } |
        ForEach-Object { $_.FullName })
}
foreach ($f in $files) {
    try { $fs = [IO.File]::Open($f, 'Open', 'ReadWrite', 'None'); $fs.Close() }
    catch { Write-Host "$f 正在被占用，请先完全退出游戏再运行。" -ForegroundColor Red; exit 1 }
}

Write-Host '要签名的文件：'
$files | ForEach-Object { Write-Host "  $_" }
Write-Host '接下来 Windows 会弹出“安全警告：是否安装此证书”，请点“是”。'
Write-Host '（这张证书只在你这台电脑生成、只信任给当前用户，私钥签完立即删除。）'

$old = @(Get-OurRootCerts)
$subject = "CN=$prefix-" + (Get-Date -Format 'yyyyMMdd-HHmmss')
$cert = New-SelfSignedCertificate -Type CodeSigningCert -Subject $subject -CertStoreLocation 'Cert:\CurrentUser\My' `
    -KeyExportPolicy NonExportable -KeyAlgorithm RSA -KeyLength 3072 -HashAlgorithm SHA256 -NotAfter (Get-Date).AddYears(10)
$ok = $false
try {
    $pub = New-Object Security.Cryptography.X509Certificates.X509Certificate2(, $cert.RawData)
    $s = New-Object Security.Cryptography.X509Certificates.X509Store('Root', 'CurrentUser')
    $s.Open('ReadWrite')
    try { $s.Add($pub) } catch { throw '你在弹窗里选了“否”，证书没有安装，签名中止。' } finally { $s.Close() }
    foreach ($f in $files) {
        $r = Set-AuthenticodeSignature -LiteralPath $f -Certificate $cert -HashAlgorithm SHA256
        if ($r.Status -ne 'Valid') { throw "签名失败：$f $($r.Status) $($r.StatusMessage)" }
    }
    $ok = $true
}
catch { Write-Host $_.Exception.Message -ForegroundColor Red }
finally {
    Remove-Item -LiteralPath ('Cert:\CurrentUser\My\' + $cert.Thumbprint) -DeleteKey
}
if (-not $ok) {
    # 失败时把刚装的证书也撤掉（如果装上了）
    Remove-RootCerts @(Get-OurRootCerts | Where-Object { $_.Thumbprint -eq $cert.Thumbprint })
    exit 1
}
foreach ($f in $files) {
    Write-Host "签名成功：$((Get-AuthenticodeSignature -LiteralPath $f).Status)   $(Split-Path -Leaf $f)" -ForegroundColor Green
}
Write-Host "证书 $subject"
Write-Host '私钥已删除。'
if ($old) {
    # 旧证书可能还在给别的游戏里签过的 dxgi.dll 撑腰，所以不自动删
    Write-Host "另有 $($old.Count) 张以前生成的证书。如果不再需要，可以运行“删除签名证书.bat”全部删除（删除后要重新签名）。"
}
exit 0
