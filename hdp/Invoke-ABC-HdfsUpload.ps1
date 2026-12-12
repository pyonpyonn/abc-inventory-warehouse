param(
    [string] $ExportDirectory = (Join-Path (Split-Path -Parent $PSScriptRoot) 'data/export'),
    [ValidatePattern('^[a-zA-Z0-9][a-zA-Z0-9_.-]*$')][string] $Container = 'abc-hdp'
)

$ErrorActionPreference = 'Stop'

function Invoke-Docker {
    & docker @args
    if ($LASTEXITCODE -ne 0) { throw "Docker failed with exit code $($LASTEXITCODE): docker $($args -join ' ')" }
}

$source = (Resolve-Path -LiteralPath $ExportDirectory).Path
$manifest = Get-Content -LiteralPath (Join-Path $source 'manifest.json') -Raw | ConvertFrom-Json
$tableNames = @(
    'DimDate', 'DimLocation', 'DimProduct', 'DimSupplier',
    'FactDailyStockSnapshot', 'FactPurchaseOrderReceived', 'FactPurchaseOrderSent'
)
if ($manifest.database -ne 'ABCInventoryDW' -or
    @($manifest.tables.PSObject.Properties).Count -ne $tableNames.Count) {
    throw 'Choose the seven-table export from the revised warehouse.'
}
foreach ($tableName in $tableNames) {
    $fileName = "$tableName.csv"
    $entry = $manifest.tables.$tableName
    if ($entry.file -cne $fileName -or
        (Get-FileHash -LiteralPath (Join-Path $source $fileName) -Algorithm SHA256).Hash -ine $entry.sha256) {
        throw "The local file failed manifest validation: $fileName"
    }
}
Write-Output "Verified the seven local CSVs from $($manifest.database)."

$running = Invoke-Docker inspect --format '{{.State.Running}}' $Container
if ($running -eq 'false') { Invoke-Docker start $Container }

$workDir = '/tmp/abc-inventory-revised'
Invoke-Docker exec --user root $Container mkdir -p "$workDir/csv"
foreach ($tableName in $tableNames) {
    $fileName = "$tableName.csv"
    Invoke-Docker cp (Join-Path $source $fileName) "$($Container):$workDir/csv/$fileName"
}
Invoke-Docker cp (Join-Path $PSScriptRoot '01-upload-abc-hdfs.sh') "$($Container):$workDir/01-upload-abc-hdfs.sh"
Write-Output "Copied seven CSVs to $($Container):$workDir/csv"

$logPath = Join-Path $PSScriptRoot ('ABC-HDFS-Upload-' + [DateTimeOffset]::UtcNow.ToString('yyyyMMdd-HHmmss') + '.log')
Invoke-Docker exec --user root $Container bash "$workDir/01-upload-abc-hdfs.sh" "$workDir/csv" |
    Tee-Object -FilePath $logPath
Write-Output "HDFS output log: $logPath"
