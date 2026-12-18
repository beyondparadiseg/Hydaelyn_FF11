@echo off
rem Runs get_ffxiv_icons.ps1. Extra options pass through, e.g.:
rem   get_ffxiv_icons.bat -Jobs WHM,RDM,BLM
rem   get_ffxiv_icons.bat -Flat
rem   get_ffxiv_icons.bat -Removed   (looks up names in removed_actions.txt)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0get_ffxiv_icons.ps1" %*
pause
