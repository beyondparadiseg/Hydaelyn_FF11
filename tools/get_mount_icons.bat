@echo off
rem Downloads mount pictures from BG-Wiki into icons\custom (personal use only).
rem Uses PowerShell 7 if you have it (better at modern secure connections), else Windows PowerShell.
where pwsh >nul 2>nul
if %errorlevel%==0 (
  pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0get_mount_icons.ps1" %*
) else (
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0get_mount_icons.ps1" %*
)
pause
