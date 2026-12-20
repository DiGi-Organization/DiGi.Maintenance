<#
.SYNOPSIS
    One-time setup of the database node_main, its schema node and the role digi_node (DiGi.Maintenance#23).

.DESCRIPTION
    Creates what DiGi.Node needs before any table exists (decision Q9, D10 - DiGi.Node documentation 05,
    section 1): the database node_main, the schema node inside it and the role digi_node that owns both.

    Nothing else: no tables (the converter of DiGi.Node#5 creates them), no grants or revokes anywhere, and
    not one statement against the user database - digi_node gets every right from ownership alone, which is
    what keeps node code away from password hashes and access tokens.

    Run it once per server. A second run finds everything in place, changes nothing and exits 0. An existing
    database, schema or role is kept, never recreated or dropped; one found with the wrong owner or with more
    rights than digi_node may have is reported with the command that fixes it, and the script exits 1 without
    changing it - it never alters what it finds.

    This script is never run against production without the owner. It asks for a confirmation naming the
    server before it opens a connection, and the production conf is the owner's to run in person.

    The target connection comes from Node_PostgreSQL_Main.conf (production) or Node_PostgreSQL_Test.conf
    (the facts), with the keys HOST, PORT, USERNAME, PASSWORD, DATABASE. USERNAME must be digi_node and
    DATABASE must be node_main, so a user-database conf is refused before any connection is opened. The owner
    writes the conf: PASSWORD is read from it, passed to psql through the process environment only, and is
    never printed and never written to a file. The privileged connection (default postgres) is prompted for,
    hidden, and only when something is missing. psql 15 or newer is required for the role password.

.PARAMETER ConfPath
    Path to the Node_PostgreSQL_Main.conf or Node_PostgreSQL_Test.conf to use; skips the search under -Root.

.PARAMETER Root
    Workspace searched for a Node_PostgreSQL_*.conf in a 'user files' folder when -ConfPath is not given
    (default: two folders above this script).

.PARAMETER AdminUsername
    Role that may create roles and databases (default postgres). Its password is prompted for, hidden.

.PARAMETER PsqlPath
    Path to psql.exe when it is neither on PATH nor under C:\Program Files\PostgreSQL\<version>\bin.

.PARAMETER Database
    Database name the conf has to name (default node_main).

.PARAMETER Schema
    Schema to create and verify (default node).

.PARAMETER Role
    Role to create and verify; has to be the conf's USERNAME (default digi_node).

.NOTES
    Exit codes: 0 success or cancelled by the user, 1 the server refused or an object is wrong (nothing was
    changed), 2 invalid invocation (conf, keys, names, psql).

.EXAMPLE
    .\SetupNodeDatabase.ps1 -ConfPath "<workspace>\DiGi.Test\user files\Node_PostgreSQL_Test.conf"

.EXAMPLE
    .\SetupNodeDatabase.ps1 -ConfPath "<workspace>\DiGi.Node\user files\Node_PostgreSQL_Main.conf"
#>
param(
    [string]$ConfPath,
    [string]$Root = "$PSScriptRoot\..\..",
    [string]$AdminUsername = "postgres",
    [string]$PsqlPath,
    [string]$Database = "node_main",
    [string]$Schema = "node",
    [string]$Role = "digi_node"
)

$ErrorActionPreference = 'Stop'

# ---- 1. the connection file -------------------------------------------------------------------

if (-not $ConfPath) {
    if (-not $Root -or -not (Test-Path -LiteralPath $Root)) {
        Write-Host "No -ConfPath given and -Root '$Root' does not exist." -ForegroundColor Red
        exit 2
    }

    $confs = @(
        Get-ChildItem -LiteralPath $Root -Directory -Filter 'DiGi.*' -ErrorAction SilentlyContinue |
            ForEach-Object {
                $userFiles = Join-Path $_.FullName 'user files'
                if (Test-Path -LiteralPath $userFiles) {
                    Get-ChildItem -LiteralPath $userFiles -File -Filter 'Node_PostgreSQL_*.conf' -ErrorAction SilentlyContinue
                }
            }
    )

    if ($confs.Count -eq 0) {
        Write-Host "No Node_PostgreSQL_*.conf found in a 'user files' folder under $Root; pass -ConfPath." -ForegroundColor Red
        exit 2
    }

    if ($confs.Count -gt 1) {
        foreach ($conf in $confs) { Write-Host "  $($conf.FullName)" }
        Write-Host 'More than one Node_PostgreSQL_*.conf found; pass the one to use with -ConfPath.' -ForegroundColor Red
        exit 2
    }

    $ConfPath = $confs[0].FullName
}

if (-not (Test-Path -LiteralPath $ConfPath)) {
    Write-Host "$ConfPath not found." -ForegroundColor Red
    exit 2
}

$settings = @{}
foreach ($line in Get-Content -LiteralPath $ConfPath -Encoding UTF8) {
    $trimmed = $line.Trim()
    if (-not $trimmed -or $trimmed.StartsWith('#')) { continue }
    $separator = $trimmed.IndexOf('=')
    if ($separator -lt 1) { continue }
    $key = $trimmed.Substring(0, $separator).Trim().ToUpperInvariant()
    $value = $trimmed.Substring($separator + 1).Trim().Trim('"')
    $settings[$key] = $value
}

foreach ($key in 'HOST', 'PORT', 'USERNAME', 'PASSWORD', 'DATABASE') {
    if (-not $settings.ContainsKey($key) -or [string]::IsNullOrWhiteSpace($settings[$key])) {
        Write-Host "$ConfPath has no $key." -ForegroundColor Red
        exit 2
    }
}

# The conf has to be a node conf: anything else (a user-database conf above all) is refused here, before
# a connection is opened, so no run can reach the user database by pointing the script at the wrong file.
if (-not [string]::Equals($settings['USERNAME'], $Role, [System.StringComparison]::OrdinalIgnoreCase)) {
    Write-Host "$ConfPath names USERNAME '$($settings['USERNAME'])'. This script only runs as '$Role'; a user-database conf is refused here." -ForegroundColor Red
    exit 2
}

if (-not [string]::Equals($settings['DATABASE'], $Database, [System.StringComparison]::OrdinalIgnoreCase)) {
    Write-Host "$ConfPath names DATABASE '$($settings['DATABASE'])', expected '$Database'. Pass -Database to change the expectation." -ForegroundColor Red
    exit 2
}

foreach ($name in $Database, $Schema, $Role) {
    if ($name -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') {
        Write-Host "'$name' is not a plain PostgreSQL identifier." -ForegroundColor Red
        exit 2
    }
}

# ---- 2. psql ----------------------------------------------------------------------------------

if (-not $PsqlPath) {
    $command = Get-Command psql -ErrorAction SilentlyContinue
    if ($command) { $PsqlPath = $command.Source }
    else {
        $PsqlPath = Get-ChildItem 'C:\Program Files\PostgreSQL\*\bin\psql.exe' -ErrorAction SilentlyContinue | Sort-Object FullName -Descending | Select-Object -First 1 -ExpandProperty FullName
    }
}

if (-not $PsqlPath -or -not (Test-Path -LiteralPath $PsqlPath)) {
    Write-Host 'psql.exe not found; pass -PsqlPath.' -ForegroundColor Red
    exit 2
}

# ---- 3. what is asked of the server, and the confirmation --------------------------------------

Write-Host "Conf:     $ConfPath"
Write-Host "Server:   $($settings['HOST']):$($settings['PORT'])"
Write-Host "Database: $Database"
Write-Host "Schema:   $Schema"
Write-Host "Role:     $Role"
Write-Host 'This script is never run against production without the owner.' -ForegroundColor Yellow

$answer = Read-Host "Create or verify $Database / $Schema / $Role on $($settings['HOST']):$($settings['PORT'])? Type Y to continue"
if ($answer -notmatch '^(Y|y|Yes|yes)$') {
    Write-Host 'Cancelled - nothing was changed.' -ForegroundColor Yellow
    exit 0
}

# ---- 4. the statements ------------------------------------------------------------------------

$nodeStateSql = @"
SELECT current_user,
       COALESCE((SELECT schema_owner FROM information_schema.schemata WHERE catalog_name = :'node_database' AND schema_name = :'node_schema'), '<none>'),
       COALESCE((SELECT CASE WHEN pg_get_userbyid(datdba) = :'node_role' THEN 't' ELSE 'f' END FROM pg_database WHERE datname = :'node_database'), '<nodatabase>'),
       COALESCE((SELECT CASE WHEN NOT rolcanlogin OR rolsuper OR rolcreatedb OR rolcreaterole OR rolbypassrls THEN 't' ELSE 'f' END FROM pg_roles WHERE rolname = :'node_role'), '<norole>'),
       CASE WHEN EXISTS (SELECT 1 FROM information_schema.schemata WHERE catalog_name = :'node_database' AND schema_name = :'node_schema')
            THEN has_schema_privilege(:'node_schema'::text, 'USAGE') AND has_schema_privilege(:'node_schema'::text, 'CREATE')
            ELSE false END;
"@

$adminStateSql = @"
SELECT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = :'node_role'),
       COALESCE((SELECT pg_get_userbyid(datdba) FROM pg_database WHERE datname = :'node_database'), '<none>');
"@

# The password of digi_node enters this file through the environment only: \getenv reads it, :'node_password'
# quotes it, and no line of this script writes it to a file or to the screen.
$createRoleSql = @"
\getenv node_password DIGI_NODE_PASSWORD
CREATE ROLE :"node_role" LOGIN PASSWORD :'node_password' NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS;
"@

$createDatabaseSql = 'CREATE DATABASE :"node_database" OWNER :"node_role";'

$createSchemaSql = 'CREATE SCHEMA IF NOT EXISTS :"node_schema" AUTHORIZATION :"node_role";'

# ---- 5. helpers -------------------------------------------------------------------------------

function Invoke-Psql {
    param(
        [Parameter(Mandatory = $true)][string]$Sql,
        [Parameter(Mandatory = $true)][string]$TargetDatabase,
        [Parameter(Mandatory = $true)][string]$UserName,
        [Parameter(Mandatory = $true)][string]$Secret,
        [switch]$TuplesOnly
    )

    $path = Join-Path ([System.IO.Path]::GetTempPath()) ("setup_node_database_{0}.sql" -f [guid]::NewGuid().ToString('N'))
    [System.IO.File]::WriteAllText($path, $Sql, (New-Object System.Text.UTF8Encoding($false)))

    try {
        $env:PGPASSWORD = $Secret

        $arguments = @(
            '-h', $settings['HOST'],
            '-p', $settings['PORT'],
            '-U', $UserName,
            '-d', $TargetDatabase,
            '-X', '-q', '-w',
            '-v', 'ON_ERROR_STOP=1',
            '-v', "node_role=$Role",
            '-v', "node_database=$Database",
            '-v', "node_schema=$Schema"
        )

        if ($TuplesOnly) { $arguments += @('-t', '-A', '-F', '|') }

        $arguments += @('-f', $path)

        $output = & $PsqlPath @arguments
        return [PSCustomObject]@{ Output = $output; ExitCode = $LASTEXITCODE }
    }
    finally {
        Remove-Item Env:PGPASSWORD -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $path -ErrorAction SilentlyContinue
    }
}

function Test-NodeConnection {
    $result = Invoke-Psql -Sql 'SELECT current_user;' -TargetDatabase $Database -UserName $Role -Secret $settings['PASSWORD']
    return ($result.ExitCode -eq 0)
}

function Get-NodeState {
    $result = Invoke-Psql -Sql $nodeStateSql -TargetDatabase $Database -UserName $Role -Secret $settings['PASSWORD'] -TuplesOnly
    if ($result.ExitCode -ne 0) { return $null }

    $line = @($result.Output) | Where-Object { $_ -and "$_".Trim() } | Select-Object -Last 1
    if (-not $line) { return $null }

    $parts = "$line" -split '\|', 5
    if ($parts.Count -lt 5) { return $null }

    return [PSCustomObject]@{
        CurrentUser = $parts[0]
        SchemaOwner = $parts[1]
        DatabaseOwnedByRole = $parts[2]
        RoleOutsideLimits = $parts[3]
        CanCreateInSchema = $parts[4]
    }
}

# ---- 6. the run -------------------------------------------------------------------------------

Write-Host "Connecting as $Role to $Database..." -ForegroundColor Cyan
$connected = Test-NodeConnection

if (-not $connected) {
    Write-Host "$Role cannot reach $Database yet - the privileged connection is needed." -ForegroundColor Cyan

    $secureAdminPassword = Read-Host "Password for <$AdminUsername> on $($settings['HOST']):$($settings['PORT'])" -AsSecureString
    $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($secureAdminPassword)
    try {
        $adminPassword = [System.Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
    }
    finally {
        [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
    }

    $adminState = Invoke-Psql -Sql $adminStateSql -TargetDatabase 'postgres' -UserName $AdminUsername -Secret $adminPassword -TuplesOnly
    if ($adminState.ExitCode -ne 0) {
        Write-Host "The privileged connection to $($settings['HOST']):$($settings['PORT']) failed as <$AdminUsername>." -ForegroundColor Red
        exit 1
    }

    $adminLine = @($adminState.Output) | Where-Object { $_ -and "$_".Trim() } | Select-Object -Last 1
    $adminParts = "$adminLine" -split '\|', 2
    if ($adminParts.Count -lt 2) {
        Write-Host 'The privileged connection answered something this script does not understand.' -ForegroundColor Red
        exit 1
    }

    if ($adminParts[0] -ne 't') {
        Write-Host "Creating role $Role..." -ForegroundColor Cyan
        $env:DIGI_NODE_PASSWORD = $settings['PASSWORD']
        try {
            $createRole = Invoke-Psql -Sql $createRoleSql -TargetDatabase 'postgres' -UserName $AdminUsername -Secret $adminPassword
        }
        finally {
            Remove-Item Env:DIGI_NODE_PASSWORD -ErrorAction SilentlyContinue
        }

        if ($createRole.ExitCode -ne 0) {
            Write-Host "Creating role $Role failed." -ForegroundColor Red
            exit 1
        }

        Write-Host "Created role $Role as a least-privilege login role." -ForegroundColor Cyan
    }
    else {
        Write-Host "Role $Role already exists - kept as it is." -ForegroundColor Cyan
    }

    if ($adminParts[1] -eq '<none>') {
        Write-Host "Creating database $Database owned by $Role..." -ForegroundColor Cyan
        $createDatabase = Invoke-Psql -Sql $createDatabaseSql -TargetDatabase 'postgres' -UserName $AdminUsername -Secret $adminPassword
        if ($createDatabase.ExitCode -ne 0) {
            Write-Host "Creating database $Database failed." -ForegroundColor Red
            exit 1
        }

        Write-Host "Created database $Database owned by $Role." -ForegroundColor Cyan
    }
    else {
        Write-Host "Database $Database already exists - kept as it is (owner: $($adminParts[1]))." -ForegroundColor Cyan
    }

    $adminPassword = $null

    $connected = Test-NodeConnection
    if (-not $connected) {
        Write-Host "Still no connection as $Role to $Database. When the role already existed, its password differs from PASSWORD in $ConfPath - the conf is the owner's to fix." -ForegroundColor Red
        exit 1
    }
}

$state = Get-NodeState
if ($null -eq $state) {
    Write-Host "The verification query failed as $Role in $Database." -ForegroundColor Red
    exit 1
}

$problems = @()
if (-not [string]::Equals($state.CurrentUser, $Role, [System.StringComparison]::OrdinalIgnoreCase)) {
    $problems += "connected as '$($state.CurrentUser)', expected '$Role'"
}
if ($state.DatabaseOwnedByRole -ne 't') {
    $problems += "database $Database is not owned by $Role - fix it with: ALTER DATABASE $Database OWNER TO $Role"
}
if ($state.RoleOutsideLimits -ne 'f') {
    $problems += "role $Role is not the least-privilege login role - fix it with: ALTER ROLE $Role LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS"
}

if ($problems.Count -gt 0) {
    foreach ($problem in $problems) { Write-Host "WARN $problem" -ForegroundColor Yellow }
    Write-Host 'Nothing was changed - decide the fix, apply it and run this script again.' -ForegroundColor Yellow
    exit 1
}

if ($state.SchemaOwner -eq '<none>') {
    Write-Host "Creating schema $Schema in $Database as $Role..." -ForegroundColor Cyan
    $createSchema = Invoke-Psql -Sql $createSchemaSql -TargetDatabase $Database -UserName $Role -Secret $settings['PASSWORD']
    if ($createSchema.ExitCode -ne 0) {
        Write-Host "Creating schema $Schema failed." -ForegroundColor Red
        exit 1
    }

    Write-Host "Created schema $Schema." -ForegroundColor Cyan

    $state = Get-NodeState
    if ($null -eq $state) {
        Write-Host "The verification query failed as $Role in $Database." -ForegroundColor Red
        exit 1
    }
}
else {
    Write-Host "Schema $Schema already exists - kept as it is (owner: $($state.SchemaOwner))." -ForegroundColor Cyan
}

if (-not [string]::Equals($state.SchemaOwner, $Role, [System.StringComparison]::OrdinalIgnoreCase)) {
    Write-Host "WARN schema $Schema is owned by '$($state.SchemaOwner)', not '$Role' - fix it with: ALTER SCHEMA $Schema OWNER TO $Role" -ForegroundColor Yellow
    Write-Host 'Nothing was changed - decide the fix, apply it and run this script again.' -ForegroundColor Yellow
    exit 1
}

if ($state.CanCreateInSchema -ne 't') {
    Write-Host "WARN $Role owns schema $Schema but has no CREATE right in it - nothing was changed." -ForegroundColor Yellow
    exit 1
}

Write-Host "PASS $Database (owner $Role), schema $Schema (owner $Role), role $Role least-privilege; no statement touched the user database." -ForegroundColor Green
exit 0
