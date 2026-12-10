param(
    [Parameter(Mandatory = $true)][string] $OutputDirectory,
    [string] $Server = 'localhost\SQLEXPRESS',
    [string] $Database = 'ABCInventoryDW'
)

$ErrorActionPreference = 'Stop'
$schema = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'warehouse-schema.json') -Raw | ConvertFrom-Json
$directory = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory)
if (Test-Path -LiteralPath $directory) { throw "Choose a new export directory: $directory" }

$connectionString = [System.Data.SqlClient.SqlConnectionStringBuilder]::new()
$connectionString['Data Source'] = $Server
$connectionString['Initial Catalog'] = $Database
$connectionString['Integrated Security'] = $true
$connectionString['Encrypt'] = $true
$connectionString['TrustServerCertificate'] = $Server -match '^(localhost|\.|127\.0\.0\.1)(\\[^,]+)?$'
$databaseConnection = [System.Data.SqlClient.SqlConnection]::new($connectionString.ConnectionString)
$manifest = [ordered]@{ format = 'abc-warehouse-csv-v1'; database = $Database; tables = [ordered]@{} }

try {
    $databaseConnection.Open()
    $transaction = $databaseConnection.BeginTransaction([System.Data.IsolationLevel]::Serializable)
    New-Item -ItemType Directory -Path $directory | Out-Null
    foreach ($table in $schema.PSObject.Properties) {
        $name = $table.Name
        $columns = @($table.Value.columns | ForEach-Object { $_.name })
        $selectList = ($columns | ForEach-Object { '[' + $_ + ']' }) -join ', '
        $orderBy = ($table.Value.primaryKey | ForEach-Object { '[' + $_ + ']' }) -join ', '
        $command = $databaseConnection.CreateCommand()
        $command.Transaction = $transaction
        $command.CommandTimeout = 120
        $command.CommandText = "SELECT $selectList FROM [dbo].[$name] ORDER BY $orderBy;"
        $reader = $null
        $writer = $null
        $rowCount = [long]0
        $csvPath = Join-Path $directory "$name.csv"
        try {
            $reader = $command.ExecuteReader()
            $writer = [System.IO.StreamWriter]::new($csvPath, $false, [System.Text.UTF8Encoding]::new($false))
            $writer.WriteLine(($columns -join ','))
            while ($reader.Read()) {
                $cells = for ($i = 0; $i -lt $reader.FieldCount; $i++) {
                    if ($reader.IsDBNull($i)) { '\N'; continue }
                    $value = $reader.GetValue($i)
                    if ($value -is [datetime]) {
                        $value = $value.ToString('yyyy-MM-dd', [System.Globalization.CultureInfo]::InvariantCulture)
                    } else {
                        $value = [string]$value
                    }
                    if ($value -ceq '\N') { throw "Reserved CSV null marker found in $name." }
                    '"' + $value.Replace('"', '""') + '"'
                }
                $writer.WriteLine(($cells -join ','))
                $rowCount++
            }
        } finally {
            if ($writer) { $writer.Dispose() }
            if ($reader) { $reader.Dispose() }
            $command.Dispose()
        }
        $manifest.tables[$name] = [ordered]@{
            file = "$name.csv"
            rows = $rowCount
            sha256 = (Get-FileHash -LiteralPath $csvPath -Algorithm SHA256).Hash.ToLowerInvariant()
        }
        Write-Output "$name : $rowCount rows"
    }
    $transaction.Commit()
    $manifest.exportedAtUtc = [datetime]::UtcNow.ToString('o')
    $manifestJson = $manifest | ConvertTo-Json -Depth 6
    [System.IO.File]::WriteAllText((Join-Path $directory 'manifest.json'), $manifestJson, [System.Text.UTF8Encoding]::new($false))
    Write-Output "Export complete: $directory"
} finally {
    $databaseConnection.Dispose()
}
