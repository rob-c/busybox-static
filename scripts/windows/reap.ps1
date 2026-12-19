# Stop every process running an executable from the test tree (~\bb\dist).
# Suites start servers in the background (inetd, tcpsvd, nmeter, catch...) and
# MSYS kill cannot reach native processes, so they outlive their suite, hold
# ~/bb open (the next push cannot replace it) and squat on ports. Only the
# test harness runs anything from ~\bb\dist, so nothing else is touched.
$root = Join-Path $env:USERPROFILE 'bb\dist\'
$p = @(Get-CimInstance Win32_Process | Where-Object {
	$_.ExecutablePath -and $_.ExecutablePath.StartsWith($root, [StringComparison]::OrdinalIgnoreCase)
})
foreach ($x in $p) { Stop-Process -Id $x.ProcessId -Force -ErrorAction SilentlyContinue }
"windows-vm: reaped $($p.Count) leftover test process(es)"
