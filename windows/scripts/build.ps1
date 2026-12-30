param(
    [ValidateSet('x64','ARM64')]
    [string]$Arch = $(if ([System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString() -eq 'Arm64') {'ARM64'} else {'x64'}),
    [switch]$Test
)
$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..')
$rid = 'win-' + $Arch.ToLowerInvariant()
$out = Join-Path $PWD "dist\$rid"
dotnet restore Vylmo.csproj --locked-mode "-p:Platform=$Arch"
if ($LASTEXITCODE) { throw 'NuGet restore failed.' }
dotnet publish Vylmo.csproj --no-restore -c Release "-p:Platform=$Arch" --self-contained true -o $out
if ($LASTEXITCODE) { throw 'Publish failed.' }
foreach ($name in 'Vylmo.exe','libmpv-2.dll','Microsoft.UI.Xaml.dll','Assets\EveningLight.mp4','Assets\Player.ico') {
    if (!(Test-Path -LiteralPath (Join-Path $out $name))) { throw "Missing $name" }
}
foreach ($name in 'Vylmo.exe','libmpv-2.dll') {
    $stream = [IO.File]::OpenRead((Join-Path $out $name))
    try {
        $reader = [IO.BinaryReader]::new($stream)
        $stream.Position = 60
        $stream.Position = $reader.ReadInt32() + 4
        $machine = $reader.ReadUInt16()
        $expected = if ($Arch -eq 'ARM64') { 0xAA64 } else { 0x8664 }
        if ($machine -ne $expected) { throw "Wrong architecture for $name" }
    } finally { $stream.Dispose() }
}
Write-Host "Built $out\Vylmo.exe"
if ($Test) {
    $report = Join-Path $env:TEMP ("Vylmo-" + [guid]::NewGuid() + ".txt")
    $env:VYLMO_W1_TEST_REPORT = $report
    try {
        $process = Start-Process -FilePath (Join-Path $out 'Vylmo.exe') -PassThru
        if (!$process.WaitForExit(30000)) {
            $process.Kill()
            throw 'Playback did not start or the test window did not close in 30 seconds.'
        }
        if ($process.ExitCode -ne 0 -or !(Test-Path $report)) { throw "No playback report. Exit code $($process.ExitCode)" }
        $result = Get-Content -Raw -LiteralPath $report
        Write-Host $result
        if ($result -notlike 'PASS *') { throw 'Playback failed.' }
    } finally { Remove-Item Env:\VYLMO_W1_TEST_REPORT -ErrorAction SilentlyContinue }
}
