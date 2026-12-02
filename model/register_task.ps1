# Registers (or removes) the hourly FloodSense forecast in Windows Task Scheduler.
# Runs as the current user, only while you are logged in, every hour at :10
# (JPS readings for the hour are in by then). No admin rights needed.
#
#   powershell -ExecutionPolicy Bypass -File register_task.ps1            # register
#   powershell -ExecutionPolicy Bypass -File register_task.ps1 -Remove    # remove

param([switch]$Remove)

$name = "FloodSense hourly forecast"

if ($Remove) {
    Unregister-ScheduledTask -TaskName $name -Confirm:$false -ErrorAction SilentlyContinue
    Write-Output "Removed '$name'."
    return
}

$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$script = Join-Path $here "run_hourly.ps1"

$action = New-ScheduledTaskAction -Execute "powershell.exe" `
    -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$script`"" `
    -WorkingDirectory $here
$start = (Get-Date).Date.AddHours((Get-Date).Hour + 1).AddMinutes(10)
$trigger = New-ScheduledTaskTrigger -Once -At $start -RepetitionInterval (New-TimeSpan -Hours 1)
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -DontStopOnIdleEnd `
    -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
    -ExecutionTimeLimit (New-TimeSpan -Minutes 20) -MultipleInstances IgnoreNew

Register-ScheduledTask -TaskName $name -Action $action -Trigger $trigger `
    -Settings $settings -Description "FloodSense: fetch JPS + Open-Meteo, run the LSTM, publish to Supabase." `
    -Force | Out-Null

Write-Output "Registered '$name': every hour from $($start.ToString('HH:mm')). Log: $here\output\predict.log"
