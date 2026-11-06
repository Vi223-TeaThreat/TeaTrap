# Warnings check without touching anyone else's Godot (04.11.2026).
#
# Her editor may be open and holds port 6005. So: start OUR OWN headless editor
# on a separate port (the real exe, not the console wrapper, so the process id we
# get is the one that listens), make sure that very process owns the port, ask it
# for warnings, and stop it BY ID. Never stop Godot by name - that kills hers too.
#
# Run:  powershell -NoProfile -ExecutionPolicy Bypass -File tools\warnings_run.ps1 <out_dir>

param([string]$out = ".")

$godot   = 'E:\vi\Godot\Godot_v4.7.1-stable_win64.exe'
$console = 'E:\vi\Godot\Godot_v4.7.1-stable_win64_console.exe'
$project = 'E:\vi\pilot'
$port    = 6017

$busy = Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue
if ($busy) { "port $port is already taken by process $($busy.OwningProcess) - not starting"; exit 2 }

$p = Start-Process -FilePath $godot -PassThru -WindowStyle Hidden `
	-ArgumentList '--headless', '--editor', '--lsp-port', "$port", '--path', $project
"editor started, process $($p.Id)"

$ok = $false
for ($i = 0; $i -lt 60; $i++) {
	Start-Sleep -Seconds 2
	if ($p.HasExited) { break }
	$c = Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue |
		Where-Object { $_.OwningProcess -eq $p.Id }
	if ($c) { $ok = $true; break }
}

if ($ok) {
	"port $port opened by our editor after $(($i + 1) * 2) s"
	# Start-Process writes the bytes as they come (UTF-8); `*>` would re-encode to UTF-16.
	$w = Start-Process -FilePath $console -NoNewWindow -Wait -PassThru `
		-ArgumentList '--headless', '--path', $project, '--script', 'res://tools/warnings.gd', '--', "--port=$port" `
		-RedirectStandardOutput (Join-Path $out 'warnings.txt') -RedirectStandardError (Join-Path $out 'warnings-err.txt')
	"warnings exit=$($w.ExitCode)"
} else {
	"our editor did not open port $port"
}

if (-not $p.HasExited) { Stop-Process -Id $p.Id -Force }
"stopped only our editor, process $($p.Id)"
