@echo off
rem Las Vegas - lanzador de 1lence. Copyright (c) 2026 1lence. Todos los derechos reservados.
cd /d "%~dp0"
start "" powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0app\LasVegas.ps1"
