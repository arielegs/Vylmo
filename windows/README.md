# Vylmo for Windows · W1

Native C# and WinUI 3, Windows 10 (build 17763+) and Windows 11, x64 or ARM64. This first build plays one local video at a time in a native window with Mica where supported, a NavigationView sidebar and standard buttons. The bundled 12-second demo starts automatically and contains a quiet test tone. Use **Open file…** to replace it with an MP4, MKV, MOV, WebM, AVI or M4V.

## Compatibility

The minimum target is Windows 10 version 1809. The project still compiles against the newer 22621 SDK. Windows 10 uses the standard WinUI theme background. Verify playback on each target system before release.

## Build and test

On Windows 10 or 11 install the .NET 10 SDK and the Windows SDK 10.0.22621 or newer with the WinUI desktop build tools. Open PowerShell in this windows directory.

```powershell
.\scripts\build.cmd
```

The batch file works even when PowerShell scripts are disabled. For the optional playback test, use `.\scripts\build.ps1 -Test` where PowerShell scripts are permitted. The PowerShell script selects the OS architecture, restores the locked packages, publishes a self-contained folder and checks the executable and libmpv architectures. With -Test it opens a dedicated instance, checks video output configuration and an advancing clock, prints the decoder and closes. It does not measure rendered pixels or audible sound.

Run the app on Windows ARM64, including an ARM64 VMware Fusion guest, with

```powershell
.\dist\win-arm64\Vylmo.exe
```

For a regular Intel or AMD PC use

```powershell
.\dist\win-x64\Vylmo.exe
```

Keep the entire output folder together. Use -Arch x64 or -Arch ARM64 to cross-publish from Windows. Only run -Test on a compatible interactive Windows desktop.

## Package restore

The project uses NuGet.org through the local NuGet.Config. If restore fails with NU1100, run `dotnet nuget list source` in this directory. The online build needs access to api.nuget.org. The separate offline kit uses its own local feed. Extract the entire kit before running Build-ARM64.cmd.

## Playback checks

Verify the demo picture, audio, pause, replay, resize and opening a second video. The status shows libmpv's hwdec-current. D3D11VA means direct hardware decode. D3D11VA (copy) copies decoded frames to system memory. Software is a valid fallback for W1. A VM may expose only virtual graphics. Confirm D3D11VA, 4K and HDR on physical Windows hardware in W2.

## Build status

The C# sources were checked on macOS with Roslyn against .NET 10 and the restored WinUI references using a temporary stub for generated InitializeComponent. The Windows XAML compiler cannot run on macOS. No Windows executable or playback result has been verified yet. The optional GitHub workflow in the parent directory builds both architectures on manual dispatch. It does not run the graphical test or publish a public release.

This prototype uses the third-party Endpne.LibMPV.Windows 0.41.0 binary package. Review the build provenance, licensing and redistribution obligations before distributing it. The supplied Windows icon is in Assets. Regenerate Player.ico from Windows.png on macOS with `swift scripts/icon.swift`.
