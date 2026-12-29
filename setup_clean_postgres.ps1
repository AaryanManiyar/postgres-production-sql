<#
.SYNOPSIS
    Safely removes all existing user databases from your local PostgreSQL 18 server
    and creates a single clean database (`sql_project`) for your January SQL Project.

.EXAMPLE
    .\setup_clean_postgres.ps1
#>
param(
    [string]$TargetDb = "sql_project",
    [string]$PgUser = "postgres",
    [string]$PgHost = "localhost",
    [int]$PgPort = 5432,
    [string]$PsqlPath = "C:\Program Files\PostgreSQL\18\bin\psql.exe"
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path $PsqlPath)) {
    $found = Get-Command psql -ErrorAction SilentlyContinue
    if ($found) { $PsqlPath = $found.Source }
    else { throw "Could not find psql.exe at '$PsqlPath'. Pass -PsqlPath with your PostgreSQL bin path." }
}

$sec = Read-Host "Enter PostgreSQL password for user '$PgUser'" -AsSecureString
$bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
try {
    $env:PGPASSWORD = [Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr)
} finally {
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
}

try {
    # List all non-template, non-system databases
    $raw = & $PsqlPath -h $PgHost -p $PgPort -U $PgUser -d postgres -t -A -c "SELECT datname FROM pg_database WHERE datistemplate = false AND datname <> 'postgres' ORDER BY datname;"
    if ($LASTEXITCODE -ne 0) { throw "Failed to connect to PostgreSQL. Check password and that postgresql-x64-18 service is running." }

    $userDbs = @($raw | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" })

    Write-Host ""
    Write-Host "Connected to PostgreSQL at ${PgHost}:${PgPort}." -ForegroundColor Green
    if ($userDbs.Count -eq 0) {
        Write-Host "No existing user databases found." -ForegroundColor Yellow
    } else {
        Write-Host "Existing user databases that will be DROPPED:" -ForegroundColor Yellow
        $userDbs | ForEach-Object { Write-Host "  - $_" -ForegroundColor Red }
        Write-Host ""
        $confirm = Read-Host "Type YES to permanently drop these $($userDbs.Count) database(s) and recreate ONLY '$TargetDb'"
        if ($confirm -ne "YES") {
            Write-Host "Cancelled — no databases were modified." -ForegroundColor Cyan
            exit 0
        }

        foreach ($dbName in $userDbs) {
            $safeIdent = $dbName.Replace('"', '""')
            $safeLit = $dbName.Replace("'", "''")
            Write-Host "Dropping database '$dbName'..." -ForegroundColor Yellow
            & $PsqlPath -h $PgHost -p $PgPort -U $PgUser -d postgres -v ON_ERROR_STOP=1 -c "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname = '$safeLit' AND pid <> pg_backend_pid();" | Out-Null
            & $PsqlPath -h $PgHost -p $PgPort -U $PgUser -d postgres -v ON_ERROR_STOP=1 -c "DROP DATABASE `"$safeIdent`";" | Out-Null
        }
    }

    $targetIdent = $TargetDb.Replace('"', '""')
    Write-Host "Creating clean database '$TargetDb'..." -ForegroundColor Cyan
    & $PsqlPath -h $PgHost -p $PgPort -U $PgUser -d postgres -v ON_ERROR_STOP=1 -c "CREATE DATABASE `"$targetIdent`";" | Out-Null

    Write-Host ""
    Write-Host "==> Done! Current databases on local PostgreSQL:" -ForegroundColor Green
    & $PsqlPath -h $PgHost -p $PgPort -U $PgUser -d postgres -c "\l"
    Write-Host "Connect anytime with:" -ForegroundColor Cyan
    Write-Host "  & `"$PsqlPath`" -U $PgUser -d $TargetDb"
} finally {
    Remove-Item Env:\PGPASSWORD -ErrorAction SilentlyContinue
}
