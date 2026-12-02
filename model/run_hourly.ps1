# Runs one FloodSense forecast. Called every hour by Windows Task Scheduler
# (see register_task.ps1). Output is appended to model\output\predict.log.

$ErrorActionPreference = "Continue"
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$log = Join-Path $here "output\predict.log"
New-Item -ItemType Directory -Force -Path (Join-Path $here "output") | Out-Null

$python = (Get-Command python -ErrorAction SilentlyContinue).Source
if (-not $python) { $python = "py" }

Set-Location $here
"`n===== $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') =====" | Out-File -Append -Encoding utf8 $log
& $python -u predict.py *>&1 | Out-File -Append -Encoding utf8 $log
"exit code: $LASTEXITCODE" | Out-File -Append -Encoding utf8 $log
