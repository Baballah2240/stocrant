# Poll the supported Windows notification listener. Only emit new toast banners from this session.
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
Add-Type -AssemblyName System.Runtime.WindowsRuntime
$asTask = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
    $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
})[0]
$listener = [Windows.UI.Notifications.Management.UserNotificationListener, Windows.UI.Notifications, ContentType=WindowsRuntime]::Current
$item = [Windows.UI.Notifications.UserNotification, Windows.UI.Notifications, ContentType=WindowsRuntime]
$toasts = [Windows.UI.Notifications.NotificationKinds, Windows.UI.Notifications, ContentType=WindowsRuntime]::Toast
$template = [Windows.UI.Notifications.KnownNotificationBindings, Windows.UI.Notifications, ContentType=WindowsRuntime]::ToastGeneric
$listType = [System.Collections.Generic.IReadOnlyList[object]].GetGenericTypeDefinition().MakeGenericType($item)
$convert = $asTask.MakeGenericMethod($listType)
$seen = [Collections.Generic.HashSet[string]]::new()
$baseline = $true
$lastStatus = ''

function Send($event) {
    [Console]::WriteLine(($event | ConvertTo-Json -Compress))
    [Console]::Out.Flush()
}

while ($true) {
    try {
        $status = 'blocked'
        if ($listener.GetAccessStatus() -eq 'Allowed') {
            $task = $convert.Invoke($null, @($listener.GetNotificationsAsync($toasts)))
            if (-not $task.Wait(3500)) { throw 'Windows notification query timed out.' }
            $status = 'allowed'
            $current = [Collections.Generic.HashSet[string]]::new()
            foreach ($toast in $task.Result) {
                try {
                    $key = "$($toast.Id):$($toast.CreationTime.ToUnixTimeMilliseconds())"
                    $null = $current.Add($key)
                    if ($baseline -or $seen.Contains($key) -or $toast.CreationTime -lt [DateTimeOffset]::Now.AddSeconds(-30)) { continue }
                    if ($toast.AppInfo.AppUserModelId -eq 'studio.islanddesk.desktop') { continue }
                    $binding = $toast.Notification.Visual.GetBinding($template)
                    if ($null -eq $binding) { continue }
                    $lines = @($binding.GetTextElements() | ForEach-Object { $_.Text } | Where-Object { $_ })
                    if ($lines.Count -eq 0) { continue }
                    $app = $toast.AppInfo.DisplayInfo.DisplayName
                    Send @{ app = "$app"; title = "$($lines[0])"; text = ($lines | Select-Object -Skip 1) -join ' ' }
                } catch { continue }
            }
            $seen = $current
            $baseline = $false
        } else {
            $seen.Clear()
            $baseline = $true
        }
    } catch { $status = 'unavailable'; $baseline = $true }
    if ($status -ne $lastStatus) { Send @{ status = $status }; $lastStatus = $status }
    Start-Sleep -Milliseconds 900
}
