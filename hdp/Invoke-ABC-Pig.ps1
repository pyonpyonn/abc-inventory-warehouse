param(
    [switch] $Status,
    [ValidatePattern('^[a-zA-Z0-9][a-zA-Z0-9_.-]*$')][string] $Container = 'abc-hdp'
)

$ErrorActionPreference = 'Stop'

function Invoke-Docker {
    & docker @args
    if ($LASTEXITCODE -ne 0) { throw "Docker failed with exit code $($LASTEXITCODE): docker $($args -join ' ')" }
}

$stateFile = Join-Path $PSScriptRoot 'latest-pig-run.txt'
$containerRunning = Invoke-Docker inspect --format '{{.State.Running}}' $Container
if ($containerRunning -ne 'true') { throw 'Start the existing abc-hdp sandbox before running Pig.' }

if ($Status) {
    if (-not (Test-Path -LiteralPath $stateFile)) { throw 'Start a Pig run before checking its status.' }
    $remoteDir = (Get-Content -LiteralPath $stateFile -Raw).Trim()
    if ($remoteDir -cnotmatch '^/tmp/abc-inventory-revised/pig-[0-9]{8}T[0-9]{6}Z-[0-9a-f]{8}$') {
        throw 'The saved Pig run path is invalid.'
    }
    $tail = @(Invoke-Docker exec -w $remoteDir $Container bash -c 'if test -f run.log; then tail -n 35 run.log; else echo Pig is starting.; fi')
    $tail | Write-Output
    $completion = $tail | Select-String -Pattern '^PIG_EXIT=([0-9]+)$' | Select-Object -Last 1
    if ($null -eq $completion) { return }

    $runName = ($remoteDir -split '/')[-1]
    $evidence = Join-Path (Join-Path $PSScriptRoot 'evidence') $runName
    New-Item -ItemType Directory -Path $evidence -Force | Out-Null
    Invoke-Docker cp "$($Container):$remoteDir/run.log" (Join-Path $evidence 'ABC-Pig-Run.log')
    $exitCode = [int]$completion.Matches[0].Groups[1].Value
    if ($exitCode -ne 0) { throw "The run failed with exit code $exitCode. Log saved in $evidence." }

    $actual = Join-Path $evidence 'actual'
    New-Item -ItemType Directory -Path $actual -Force | Out-Null
    Invoke-Docker cp "$($Container):$remoteDir/actual/." $actual
    Write-Output "Pig evidence saved: $evidence"
    return
}

$utc = [DateTimeOffset]::UtcNow.ToString('yyyyMMddTHHmmssZ')
$suffix = [guid]::NewGuid().ToString('N').Substring(0, 8)
$remoteDir = "/tmp/abc-inventory-revised/pig-$utc-$suffix"
$expected = Join-Path $PSScriptRoot 'expected'
if (-not (Test-Path -LiteralPath (Join-Path $expected 'stock_date.txt'))) {
    throw 'Generate the expected output from the source CSVs with make_expected.py first.'
}

Invoke-Docker exec --user root $Container mkdir -p "$remoteDir/expected"
foreach ($name in @('02-inventory-analysis.pig', '03-run-hdp-pig.sh')) {
    Invoke-Docker cp (Join-Path $PSScriptRoot $name) "$($Container):$remoteDir/$name"
}
foreach ($file in Get-ChildItem -LiteralPath $expected -File) {
    Invoke-Docker cp $file.FullName "$($Container):$remoteDir/expected/$($file.Name)"
}
Invoke-Docker exec -d --user root -w $remoteDir $Container bash ./03-run-hdp-pig.sh --background
Set-Content -LiteralPath $stateFile -Value $remoteDir -Encoding Ascii
Write-Output "Pig started in the background. Run this same script with -Status to check the result."
Write-Output "Run path: $remoteDir"
