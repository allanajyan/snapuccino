param(
    [ValidateSet("win-x64", "win-arm64")]
    [string]$Runtime = "win-x64"
)
$ErrorActionPreference = "Stop"
$project = Join-Path $PSScriptRoot "Snapuccino.csproj"
$output = Join-Path $PSScriptRoot "dist/$Runtime"
dotnet publish $project -c Release -r $Runtime --self-contained true -o $output
if ($LASTEXITCODE -ne 0) { throw "Snapuccino build failed." }
Write-Host "Built: $output/Snapuccino.exe"
