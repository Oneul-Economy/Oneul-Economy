param(
    [string]$ApiBaseUrl = 'https://136-66-83-153.sslip.io',
    [string]$JavaHome = $env:JAVA_HOME,
    [switch]$InitializeSigningKey
)
$ErrorActionPreference = 'Stop'
if (([uri]$ApiBaseUrl).Scheme -ne 'https') { throw 'Use an HTTPS API_BASE_URL.' }
if ($JavaHome) {
    if (!(Test-Path -LiteralPath (Join-Path $JavaHome 'bin/jlink.exe'))) {
        throw 'Android releases require a full JDK containing bin/jlink.exe; an IDE runtime alone is not sufficient.'
    }
    $env:JAVA_HOME = $JavaHome
    $env:PATH = (Join-Path $JavaHome 'bin') + ';' + $env:PATH
}
$frontendRoot = Split-Path -Parent $PSScriptRoot
Push-Location $frontendRoot
try {
    $keyPath = Join-Path $frontendRoot 'android/release-keystore.jks'
    $propertiesPath = Join-Path $frontendRoot 'android/key.properties'
    if (!(Test-Path -LiteralPath $keyPath) -and !(Test-Path -LiteralPath $propertiesPath)) {
        if (!$InitializeSigningKey) {
            throw 'Restore the existing release signing files. Only for the very first release, use -InitializeSigningKey to create a new signing key.'
        }
        $keytool = (Get-Command keytool -ErrorAction Stop).Source
        $bytes = New-Object byte[] 32
        $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
        try { $rng.GetBytes($bytes) } finally { $rng.Dispose() }
        $env:ONEUL_KEYSTORE_PASSWORD = [Convert]::ToBase64String($bytes)
        try {
            & $keytool -genkeypair -keystore $keyPath -storetype JKS -alias oneul-release -keyalg RSA -keysize 2048 -validity 10000 -storepass:env ONEUL_KEYSTORE_PASSWORD -keypass:env ONEUL_KEYSTORE_PASSWORD -dname 'CN=Oneul Economy, O=Oneul Economy, C=KR' -noprompt
            if ($LASTEXITCODE -ne 0) { throw 'Release keystore creation failed.' }
            $properties = "storePassword=$env:ONEUL_KEYSTORE_PASSWORD`nkeyPassword=$env:ONEUL_KEYSTORE_PASSWORD`nkeyAlias=oneul-release`nstoreFile=../release-keystore.jks`n"
            [IO.File]::WriteAllText($propertiesPath, $properties, (New-Object Text.UTF8Encoding($false)))
        } finally { Remove-Item Env:ONEUL_KEYSTORE_PASSWORD -ErrorAction SilentlyContinue }
    } elseif (!(Test-Path -LiteralPath $keyPath) -or !(Test-Path -LiteralPath $propertiesPath)) {
        throw 'Restore the matching release-keystore.jks and key.properties before building. Existing keys will not be overwritten.'
    }
    & flutter build apk --release "--dart-define=API_BASE_URL=$($ApiBaseUrl.TrimEnd('/'))"
    if ($LASTEXITCODE -ne 0) { throw 'APK build failed.' }
    $apkPath = Join-Path $frontendRoot 'build/app/outputs/flutter-apk/app-release.apk'
    $downloadDir = Join-Path $frontendRoot 'hosting/downloads'
    New-Item -ItemType Directory -Path $downloadDir -Force | Out-Null
    $downloadPath = Join-Path $downloadDir 'oneul-economy.apk'
    Copy-Item -LiteralPath $apkPath -Destination $downloadPath -Force
    $versionLine = Get-Content pubspec.yaml | Where-Object { $_ -match '^version:\s*(\S+)' } | Select-Object -First 1
    $version = ($versionLine -replace '^version:\s*', '').Trim()
    $metadata = @{
        version = ($version -split '\+')[0]
        build = ($version -split '\+')[1]
        sizeBytes = (Get-Item -LiteralPath $downloadPath).Length
        sha256 = (Get-FileHash -LiteralPath $downloadPath -Algorithm SHA256).Hash.ToLowerInvariant()
        minAndroidVersion = '7.0'
    }
    [IO.File]::WriteAllText((Join-Path $downloadDir 'release.json'), ($metadata | ConvertTo-Json), (New-Object Text.UTF8Encoding($false)))
    Write-Output 'Release APK and download metadata prepared in hosting/downloads.'
    Write-Output 'Keep android/release-keystore.jks and android/key.properties backed up privately for future updates.'
} finally { Pop-Location }
