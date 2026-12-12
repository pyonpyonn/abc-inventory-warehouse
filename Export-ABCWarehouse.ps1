param(
    [string] $OutputDirectory = (Join-Path $PSScriptRoot 'abc-csv-export'),
    [string] $Server = 'localhost\SQLEXPRESS',
    [string] $Database = 'ABCInventoryDW',
    [string] $SsmsReport
)

$ErrorActionPreference = 'Stop'
$invariant = [System.Globalization.CultureInfo]::InvariantCulture
$utf8 = [System.Text.UTF8Encoding]::new($false)
$primaryKeys = [ordered]@{
    DimDate = '[CalendarDate]'
    DimProduct = '[ProductKey]'
    DimSupplier = '[SupplierKey]'
    DimLocation = '[LocationKey]'
    FactPurchaseOrderSent = '[PurchaseOrderNo], [OrderLineNo]'
    FactPurchaseOrderReceived = '[PurchaseOrderNo], [OrderLineNo]'
    FactDailyStockSnapshot = '[SnapshotDate], [ProductKey], [LocationKey]'
}

function Read-Warehouse {
    $settings = [System.Data.SqlClient.SqlConnectionStringBuilder]::new()
    $settings['Data Source'] = $Server
    $settings['Initial Catalog'] = $Database
    $settings['Integrated Security'] = $true
    $settings['Encrypt'] = $true
    $settings['TrustServerCertificate'] = $Server -match '^(localhost|\.|127\.0\.0\.1)(\\[^,]+)?$'
    $connection = [System.Data.SqlClient.SqlConnection]::new($settings.ConnectionString)
    try {
        $connection.Open()
        $transaction = $connection.BeginTransaction([System.Data.IsolationLevel]::Serializable)
        try {
            $tables = [ordered]@{}
            foreach ($name in $primaryKeys.Keys) {
                $command = $connection.CreateCommand()
                try {
                    $command.Transaction = $transaction
                    $command.CommandText = "SELECT * FROM dbo.[$name] ORDER BY $($primaryKeys[$name]);"
                    $reader = $command.ExecuteReader()
                    try {
                        $columns = @(for ($i = 0; $i -lt $reader.FieldCount; $i++) { $reader.GetName($i) })
                        $rows = @(while ($reader.Read()) {
                            $row = [ordered]@{}
                            for ($i = 0; $i -lt $columns.Count; $i++) {
                                $row[$columns[$i]] = $reader.GetValue($i)
                            }
                            [pscustomobject]$row
                        })
                        $tables[$name] = @{ Columns = $columns; Rows = $rows }
                    } finally {
                        $reader.Dispose()
                    }
                } finally {
                    $command.Dispose()
                }
            }
            $transaction.Commit()
            $tables
        } finally {
            $transaction.Dispose()
        }
    } finally {
        $connection.Dispose()
    }
}

function Read-SsmsWarehouseReport {
    $path = (Resolve-Path -LiteralPath $SsmsReport).Path
    $text = [System.IO.File]::ReadAllText($path)
    if ($text.IndexOf([char]0) -ge 0) {
        $text = [System.Text.Encoding]::Unicode.GetString([System.IO.File]::ReadAllBytes($path))
    }
    $chunks = [regex]::Matches($text, '(?m)^ABC:(\d{8}):([A-Za-z0-9+/=]+)[ \t\r]*$')
    if ($chunks.Count -eq 0) { throw 'No warehouse payload was found in the SSMS results file.' }
    $encoded = [System.Text.StringBuilder]::new()
    for ($i = 0; $i -lt $chunks.Count; $i++) {
        $chunk = $chunks[$i]
        $value = $chunk.Groups[2].Value
        if ([int]$chunk.Groups[1].Value -ne (1 + $i * 192) -or
            ($i -lt ($chunks.Count - 1) -and $value.Length -ne 192)) {
            throw "The SSMS results are truncated or out of order at chunk $($i + 1)."
        }
        [void]$encoded.Append($value)
    }
    $json = [System.Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($encoded.ToString()))
    $payload = $json | ConvertFrom-Json
    if ($payload.database -ne $Database) {
        throw "Expected a report from $Database. The report identifies $($payload.database)."
    }

    $tables = [ordered]@{}
    foreach ($name in $primaryKeys.Keys) {
        $rows = @($payload.$name)
        if ($rows.Count -eq 0 -or $null -eq $rows[0]) { throw "The SSMS results contain no rows for $name." }
        $tables[$name] = @{ Columns = @($rows[0].PSObject.Properties.Name); Rows = $rows }
    }
    @{ Tables = $tables; ExportedAtUtc = $payload.exportedAtUtc }
}

function ConvertTo-CsvCell($Value) {
    if ($null -eq $Value -or $Value -is [System.DBNull]) { return '\N' }
    if ($Value -is [datetime]) {
        $cell = $Value.ToString('yyyy-MM-dd', $invariant)
    } elseif ($Value -is [bool]) {
        $cell = [string][int]$Value
    } else {
        $cell = [Convert]::ToString($Value, $invariant)
    }
    if ($cell -ceq '\N' -or $cell -match '[\r\n]') {
        throw 'A field contains the reserved null marker or a line break.'
    }
    '"' + $cell.Replace('"', '""') + '"'
}

$directory = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory)
if (Test-Path -LiteralPath $directory) { throw "Choose a new export directory: $directory" }

if ($SsmsReport) {
    $report = Read-SsmsWarehouseReport
    $tables = $report.Tables
    $exportedAtUtc = $report.ExportedAtUtc
} else {
    $tables = Read-Warehouse
    $exportedAtUtc = [datetime]::UtcNow.ToString('o')
}

$computed = @{
    FactPurchaseOrderSent = @('OrderedValue')
    FactPurchaseOrderReceived = @('QuantityShortfall', 'LeadTimeDays')
    FactDailyStockSnapshot = @('IsAtOrBelowMinimum')
}
foreach ($name in $computed.Keys) {
    foreach ($column in $computed[$name]) {
        if ($tables[$name].Columns -cnotcontains $column) {
            throw "Missing export column $name.$column. Select the revised warehouse."
        }
    }
}

$parent = Split-Path -Parent $directory
$temporary = Join-Path $parent ('.abc-export-' + [Guid]::NewGuid().ToString('N'))
$manifest = [ordered]@{
    format = 'abc-warehouse-csv-v1'
    database = $Database
    exportedAtUtc = $exportedAtUtc
    tables = [ordered]@{}
}
try {
    New-Item -ItemType Directory -Path $temporary | Out-Null
    foreach ($name in $primaryKeys.Keys) {
        $table = $tables[$name]
        $csvName = "$name.csv"
        $csvPath = Join-Path $temporary $csvName
        $writer = [System.IO.StreamWriter]::new($csvPath, $false, $utf8)
        $writer.NewLine = [string][char]10
        try {
            $writer.WriteLine(($table.Columns -join ','))
            foreach ($record in $table.Rows) {
                $cells = foreach ($column in $table.Columns) {
                    $property = $record.PSObject.Properties[$column]
                    if ($null -eq $property) { throw "Missing field $name.$column." }
                    ConvertTo-CsvCell $property.Value
                }
                $writer.WriteLine(($cells -join ','))
            }
        } finally {
            $writer.Dispose()
        }
        $manifest.tables[$name] = [ordered]@{
            file = $csvName
            rows = $table.Rows.Count
            sha256 = (Get-FileHash -LiteralPath $csvPath -Algorithm SHA256).Hash.ToLowerInvariant()
        }
        Write-Output "$name : $($table.Rows.Count) rows"
    }
    $manifestPath = Join-Path $temporary 'manifest.json'
    [System.IO.File]::WriteAllText($manifestPath, ($manifest | ConvertTo-Json -Depth 6), $utf8)
    [System.IO.Directory]::Move($temporary, $directory)
    $total = ($manifest.tables.Values | ForEach-Object { $_.rows } | Measure-Object -Sum).Sum
    Write-Output "Export complete: $($manifest.tables.Count) CSV files, $total data rows, manifest.json."
    Write-Output $directory
} finally {
    if (Test-Path -LiteralPath $temporary) {
        foreach ($file in Get-ChildItem -LiteralPath $temporary -File) {
            Remove-Item -LiteralPath $file.FullName
        }
        [System.IO.Directory]::Delete($temporary)
    }
}
