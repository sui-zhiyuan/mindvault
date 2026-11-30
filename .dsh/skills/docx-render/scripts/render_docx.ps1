param(
    [Parameter(Mandatory=$true)][string]$SrcB64,
    [Parameter(Mandatory=$true)][string]$Slug
)
# Launcher: copy the .docx to a Windows scratch dir and hand it to cscript + Word.
# NO COM calls here on purpose - PowerShell's COM adapter deadlocks on Word save/export.
# This file MUST stay pure ASCII (PowerShell 5.1 reads BOM-less .ps1 as ANSI).

$ErrorActionPreference = 'Stop'
$sw = [Diagnostics.Stopwatch]::StartNew()

function Dec([string]$b64) { [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($b64)) }

$src  = Dec $SrcB64
$work = Join-Path $env:TEMP ("docx-render\" + $Slug)
$copy = Join-Path $work "copy.docx"
$pdf  = Join-Path $work ("doc-" + $Slug + ".pdf")
$txt  = Join-Path $work "text.utf16.txt"

if (-not (Test-Path -LiteralPath $src)) { Write-Output "ERROR=NO_SOURCE"; exit 3 }

# wipe the scratch root so only this run's copy survives
$root = Split-Path -Parent $work
if ($root -and (Split-Path -Leaf $root) -eq 'docx-render' -and (Test-Path $root)) {
    Remove-Item -Recurse -Force $root -ErrorAction SilentlyContinue
}
New-Item -ItemType Directory -Force -Path $work | Out-Null
Write-Output ("WORK=" + $work)

Copy-Item -LiteralPath $src -Destination $copy -Force
Write-Output "STATUS=COPIED"
Write-Output ("WINWORD_WAS_RUNNING=" + @(Get-Process WINWORD -ErrorAction SilentlyContinue).Count)

$vbs = Join-Path $work "render.vbs"
Copy-Item -LiteralPath (Join-Path $PSScriptRoot "render_docx.vbs") -Destination $vbs -Force

$env:DOCX_SRC = $copy
$env:DOCX_PDF = $pdf
$env:DOCX_TXT = $txt

$out = & cscript //nologo //T:180 $vbs 2>&1
$code = $LASTEXITCODE
$out | ForEach-Object { "$_" }

if ($code -ne 0) { Write-Output "STATUS=FAILED"; exit $code }
if (-not (Test-Path -LiteralPath $pdf)) { Write-Output "ERROR=NO_PDF"; Write-Output "STATUS=FAILED"; exit 4 }

Write-Output ("PDF=" + $pdf)
Write-Output ("TEXT=" + $txt)
$sw.Stop()
Write-Output ("ELAPSED_MS=" + $sw.ElapsedMilliseconds)
Write-Output "STATUS=DONE"
exit 0
