# Signing is all-or-nothing. An empty secret pair is different from a broken signer.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Initialize-CandidateSigning {
    param([string] $Base64, [string] $Password, [Parameter(Mandatory)][string] $PfxPath)

    if ([string]::IsNullOrEmpty($Base64) -and [string]::IsNullOrEmpty($Password)) { return }
    if ([string]::IsNullOrWhiteSpace($Base64) -or [string]::IsNullOrWhiteSpace($Password)) {
        throw 'Configure both signing secrets or neither.'
    }
    try { $bytes = [Convert]::FromBase64String($Base64) }
    catch { throw 'Signing PFX is not valid base64.' }
    try {
        $cert = [Security.Cryptography.X509Certificates.X509Certificate2]::new(
            $bytes, $Password, [Security.Cryptography.X509Certificates.X509KeyStorageFlags]::EphemeralKeySet)
    } catch { throw 'Signing PFX could not be opened with the configured password.' }
    try {
        if (-not $cert.HasPrivateKey) { throw 'Signing certificate has no private key.' }
        if (-not $cert.Subject -or $cert.Subject -match '[\r\n]') { throw 'Invalid signing publisher.' }
        [IO.File]::WriteAllBytes($PfxPath, $bytes)
        return $cert.Subject
    } finally { $cert.Dispose() }
}

function Invoke-CandidateSign {
    param(
        [Parameter(Mandatory)][string] $SignTool,
        [Parameter(Mandatory)][string] $Path,
        [Parameter(Mandatory)][string] $PfxPath,
        [Parameter(Mandatory)][string] $Password
    )
    & $SignTool sign /fd SHA256 /f $PfxPath /p $Password /tr https://timestamp.digicert.com /td SHA256 $Path
    if ($LASTEXITCODE -ne 0) { throw "Signing failed for $Path (exit $LASTEXITCODE)." }
    & $SignTool verify /pa /all $Path
    if ($LASTEXITCODE -ne 0) { throw "Signature verification failed for $Path (exit $LASTEXITCODE)." }
}

# Read the final bytes, not just the credential configuration. No package is run or installed.
function Assert-PackageSignature {
    param(
        [Parameter(Mandatory)][string] $Path,
        [Parameter(Mandatory)][ValidateSet('signed', 'unsigned')][string] $Status,
        [string] $SignerSha256
    )
    if ($Status -eq 'unsigned' -and $SignerSha256) { throw 'Cannot trust an unsigned package.' }
    if ([IO.Path]::GetExtension($Path) -eq '.msix') {
        $zip = [IO.Compression.ZipFile]::OpenRead((Get-Item -LiteralPath $Path).FullName)
        try {
            $embedded = @($zip.Entries | Where-Object { $_.FullName -ieq 'AppxSignature.p7x' })
            if ($Status -eq 'unsigned') {
                if ($embedded.Count) { throw 'Expected an unsigned MSIX.' }
                return
            }
            if ($embedded.Count -ne 1 -or $embedded[0].Length -le 0) { throw 'Missing embedded MSIX signature.' }
        } finally { $zip.Dispose() }
    }
    $sig = Get-AuthenticodeSignature -LiteralPath $Path -ErrorAction Stop
    $expected = if ($Status -eq 'signed') { 'Valid' } else { 'NotSigned' }
    if ($sig.Status.ToString() -cne $expected) {
        throw "Expected $expected signature status for $Path; observed $($sig.Status)."
    }
    if ($SignerSha256 -and
        $sig.SignerCertificate.GetCertHashString([Security.Cryptography.HashAlgorithmName]::SHA256) -ine $SignerSha256) {
        throw 'MSIX signer does not match the independently configured trusted certificate.'
    }
}
