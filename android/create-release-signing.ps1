$ErrorActionPreference = 'Stop'

$androidDirectory = $PSScriptRoot
$keystorePath = Join-Path $androidDirectory 'app\upload-keystore.jks'
$keytoolPath = 'D:\Android-dev\jdk\bin\keytool.exe'

function ConvertTo-PropertiesValue([string]$value) {
    $escaped = [System.Text.StringBuilder]::new()
    for ($index = 0; $index -lt $value.Length; $index++) {
        $character = $value[$index]
        switch ([int]$character) {
            9 { [void]$escaped.Append('\t') }
            10 { [void]$escaped.Append('\n') }
            12 { [void]$escaped.Append('\f') }
            13 { [void]$escaped.Append('\r') }
            92 { [void]$escaped.Append('\\') }
            32 {
                if ($index -eq 0) {
                    [void]$escaped.Append('\ ')
                } else {
                    [void]$escaped.Append(' ')
                }
            }
            33 { [void]$escaped.Append('\!') }
            35 { [void]$escaped.Append('\#') }
            58 { [void]$escaped.Append('\:') }
            61 { [void]$escaped.Append('\=') }
            default {
                if ([int]$character -gt 0x7e) {
                    [void]$escaped.Append(('\u{0:X4}' -f [int]$character))
                } else {
                    [void]$escaped.Append($character)
                }
            }
        }
    }
    $escaped.ToString()
}

if (Test-Path -LiteralPath $keystorePath) {
    throw "Keystore already exists at $keystorePath"
}

$storePassword = Read-Host 'Enter keystore password' -AsSecureString
$keyPassword = Read-Host 'Enter key password (press Enter to use the same password)' -AsSecureString
if ($keyPassword.Length -eq 0) {
    $keyPassword = $storePassword.Copy()
}

$storePointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($storePassword)
$keyPointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($keyPassword)
try {
    $storePlaintext = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($storePointer)
    $keyPlaintext = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($keyPointer)
    $env:YYS_KEYSTORE_PASSWORD = $storePlaintext
    $env:YYS_KEY_PASSWORD = $keyPlaintext

    & $keytoolPath -genkeypair -v `
        -keystore $keystorePath `
        -storepass:env YYS_KEYSTORE_PASSWORD `
        -keypass:env YYS_KEY_PASSWORD `
        -alias yys-scanner `
        -keyalg RSA `
        -keysize 2048 `
        -validity 10000 `
        -dname 'CN=YYS Scanner Personal, OU=Personal, O=YYS Scanner, L=Personal, ST=Personal, C=CN'
    if ($LASTEXITCODE -ne 0) {
        throw "keytool failed with exit code $LASTEXITCODE"
    }

    $propertiesPath = Join-Path $androidDirectory 'local.properties'
    $existingLines = @()
    if (Test-Path -LiteralPath $propertiesPath) {
        $existingLines = @(Get-Content -LiteralPath $propertiesPath | Where-Object {
            $_ -notmatch '^\s*(releaseStorePassword|releaseKeyPassword|releaseKeyAlias|releaseStoreFile)\s*='
        })
    }
    $signingLines = @(
        'releaseStorePassword=' + (ConvertTo-PropertiesValue $storePlaintext)
        'releaseKeyPassword=' + (ConvertTo-PropertiesValue $keyPlaintext)
        'releaseKeyAlias=yys-scanner'
        'releaseStoreFile=app/upload-keystore.jks'
    )
    @($existingLines + $signingLines) | Set-Content -LiteralPath $propertiesPath -Encoding ascii
    Remove-Item -LiteralPath (Join-Path $androidDirectory 'key.properties') -ErrorAction SilentlyContinue

    Write-Host "Release signing configured. Keystore: $keystorePath"
}
finally {
    Remove-Item Env:YYS_KEYSTORE_PASSWORD -ErrorAction SilentlyContinue
    Remove-Item Env:YYS_KEY_PASSWORD -ErrorAction SilentlyContinue
    if ($storePointer -ne [IntPtr]::Zero) {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($storePointer)
    }
    if ($keyPointer -ne [IntPtr]::Zero) {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($keyPointer)
    }
}

Read-Host 'Press Enter to close this window' | Out-Null
