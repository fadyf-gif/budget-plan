# Launches the release build and records what is on screen.
$ErrorActionPreference = 'Stop'
$app = Start-Process -FilePath build\windows\x64\runner\Release\budget_plan.exe -PassThru
Start-Sleep -Seconds 20
if ($app.HasExited) { throw "The app exited with code $($app.ExitCode)." }
$app.Refresh()
Write-Host "Window title: $($app.MainWindowTitle)"
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$bounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
$image = New-Object System.Drawing.Bitmap $bounds.Width, $bounds.Height
$graphics = [System.Drawing.Graphics]::FromImage($image)
$graphics.CopyFromScreen($bounds.Location, [System.Drawing.Point]::Empty, $bounds.Size)
New-Item -ItemType Directory -Force shots | Out-Null
$image.Save("$PWD\shots\windows-release-launch.png")
Stop-Process -Id $app.Id
