param(
    [string]$PgBin = '',
    [int]$Port = 0
)

$ErrorActionPreference = 'Continue'

function Resolve-PgBin {
    param([string]$Requested)
    if ($Requested) {
        return (Resolve-Path -LiteralPath $Requested).Path
    }
    if ($env:PGBIN -and (Test-Path -LiteralPath $env:PGBIN)) {
        return (Resolve-Path -LiteralPath $env:PGBIN).Path
    }
    $candidates = @()
    if ($env:ProgramFiles) {
        $root = Join-Path $env:ProgramFiles 'PostgreSQL'
        if (Test-Path -LiteralPath $root) {
            $candidates = Get-ChildItem -LiteralPath $root -Directory |
                Sort-Object { [int]($_.Name -replace '\D', '') } -Descending |
                ForEach-Object { Join-Path $_.FullName 'bin' }
        }
    }
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath (Join-Path $candidate 'initdb.exe')) {
            return $candidate
        }
    }
    throw 'PostgreSQL binaries not found. Pass -PgBin or set PGBIN.'
}

function Get-FreePort {
    $listener = [System.Net.Sockets.TcpListener]::new(
        [System.Net.IPAddress]::Loopback,
        0
    )
    try {
        $listener.Start()
        return ([System.Net.IPEndPoint]$listener.LocalEndpoint).Port
    } finally {
        $listener.Stop()
    }
}

function Invoke-Checked {
    param(
        [string]$FilePath,
        [string[]]$Arguments,
        [string]$Label
    )
    & $FilePath @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Label failed (exit code $LASTEXITCODE)"
    }
}

$repoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..')).Path
$pgBin = Resolve-PgBin -Requested $PgBin
$initdb = Join-Path $pgBin 'initdb.exe'
$pgCtl = Join-Path $pgBin 'pg_ctl.exe'
$psql = Join-Path $pgBin 'psql.exe'
foreach ($binary in @($initdb, $pgCtl, $psql)) {
    if (-not (Test-Path -LiteralPath $binary)) {
        throw "Missing PostgreSQL binary: $binary"
    }
}

if ($Port -eq 0) {
    $Port = Get-FreePort
}

$runId = [Guid]::NewGuid().ToString('N')
$tempRoot = [System.IO.Path]::GetTempPath()
$dataDir = Join-Path $tempRoot "chatty-sql-tests-$runId"
$logFile = Join-Path $tempRoot "chatty-sql-tests-$runId.log"
$started = $false

$conn = @(
    '-h', '127.0.0.1',
    '-p', "$Port",
    '-U', 'postgres',
    '-d', 'postgres',
    '-v', 'ON_ERROR_STOP=1',
    '-X',
    '-q'
)

function Invoke-SqlFile {
    param(
        [string]$File,
        [string]$Label
    )
    $outputFile = Join-Path $tempRoot "chatty-sql-tests-$runId-$Label.out"
    & $psql @conn -f $File *> $outputFile
    if ($LASTEXITCODE -ne 0) {
        Write-Host "FAIL: $Label"
        Get-Content -LiteralPath $outputFile
        throw "$Label failed (exit code $LASTEXITCODE)"
    }
    Remove-Item -LiteralPath $outputFile -ErrorAction SilentlyContinue
    Write-Host "PASS: $Label"
}

try {
    Write-Host "Starting disposable PostgreSQL on 127.0.0.1:$Port"
    Invoke-Checked -FilePath $initdb -Arguments @(
        '-D', $dataDir,
        '-U', 'postgres',
        '--auth=trust',
        '--encoding=UTF8',
        '--locale=C',
        '--no-sync'
    ) -Label 'initdb'

    Invoke-Checked -FilePath $pgCtl -Arguments @(
        '-D', $dataDir,
        '-l', $logFile,
        '-o', "-p $Port -c listen_addresses=127.0.0.1",
        '-w',
        '-t', '30',
        'start'
    ) -Label 'pg_ctl start'
    $started = $true

    Invoke-SqlFile -File (Join-Path $PSScriptRoot 'local_bootstrap.sql') -Label 'bootstrap'
    $migrations = Get-ChildItem -LiteralPath (Join-Path $repoRoot 'supabase\migrations') -Filter '*.sql' |
        Sort-Object Name
    foreach ($migration in $migrations) {
        $isReconciliationMigration =
            $migration.Name -eq '20260301000006_social_graph_functions_and_block_isolation.sql'
        if ($isReconciliationMigration) {
            Invoke-SqlFile -File (Join-Path $PSScriptRoot 'reconciliation_fixture.sql') -Label 'reconciliation fixture'
        }
        Invoke-SqlFile -File $migration.FullName -Label "migration $($migration.Name)"
        if ($isReconciliationMigration) {
            Invoke-SqlFile -File (Join-Path $PSScriptRoot 'reconciliation_assert.sql') -Label 'reconciliation assertions'
        }
    }

    Invoke-SqlFile -File (Join-Path $PSScriptRoot 'social_graph_rpc_test.sql') -Label 'social_graph_rpc_test'
    Invoke-SqlFile -File (Join-Path $PSScriptRoot 'features_rls_test.sql') -Label 'features_rls_test'
    Invoke-SqlFile -File (Join-Path $PSScriptRoot 'session_security_test.sql') -Label 'session_security_test'
    Invoke-SqlFile -File (Join-Path $PSScriptRoot 'platform_expansion_test.sql') -Label 'platform_expansion_test'

    $verifyDir = Join-Path $repoRoot '.github\scripts\supabase-migrations'
    foreach ($version in @('13', '14', '15', '22', '23', '24', '25', '26', '27', '28', '29', '30', '31', '32')) {
        $verifyFile = Join-Path $verifyDir "verify_${version}.sql"
        if (-not (Test-Path -LiteralPath $verifyFile)) { continue }
        $verifyOut = Join-Path $tempRoot "chatty-verify-$runId-$version.out"
        & $psql @conn -A -t -f $verifyFile *> $verifyOut
        if ($LASTEXITCODE -ne 0) {
            Write-Host "FAIL: verify_${version}.sql"
            Get-Content -LiteralPath $verifyOut
            throw "verify_${version}.sql failed (exit code $LASTEXITCODE)"
        }
        $verifyText = Get-Content -LiteralPath $verifyOut -Raw
        if ($verifyText -notmatch "CHATTY_DEPLOY_VERIFY_${version}_OK") {
            Write-Host "FAIL: verify_${version}.sql marker"
            Get-Content -LiteralPath $verifyOut
            throw "verify_${version}.sql did not return the OK marker"
        }
        Remove-Item -LiteralPath $verifyOut -ErrorAction SilentlyContinue
        Write-Host "PASS: verify_${version}.sql"
    }

    $node = Get-Command node -ErrorAction Stop
    $previousEnv = @{
        PSQL = $env:PSQL
        PGHOST = $env:PGHOST
        PGPORT = $env:PGPORT
        PGUSER = $env:PGUSER
        PGDATABASE = $env:PGDATABASE
    }
    try {
        $env:PSQL = $psql
        $env:PGHOST = '127.0.0.1'
        $env:PGPORT = "$Port"
        $env:PGUSER = 'postgres'
        $env:PGDATABASE = 'postgres'
        & $node.Path (Join-Path $PSScriptRoot 'run-concurrency-tests.mjs')
        if ($LASTEXITCODE -ne 0) {
            throw "concurrency tests failed (exit code $LASTEXITCODE)"
        }
    } finally {
        foreach ($key in $previousEnv.Keys) {
            Set-Item -Path "Env:$key" -Value $previousEnv[$key]
        }
    }

    Write-Host 'All local SQL tests passed.'
} finally {
    if ($started) {
        & $pgCtl -D $dataDir -m immediate stop *> $null
    }
    if (Test-Path -LiteralPath $dataDir) {
        Remove-Item -LiteralPath $dataDir -Recurse -Force -ErrorAction SilentlyContinue
    }
    if (Test-Path -LiteralPath $logFile) {
        Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
    }
    Remove-Item -Path (Join-Path $tempRoot "chatty-sql-tests-$runId-*.out") -Force -ErrorAction SilentlyContinue
}
