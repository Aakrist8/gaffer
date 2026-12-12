@echo off
REM Double-click this file ONLY when supabase/functions/simulate-match/index.ts changes.
REM App (Flutter) and SQL changes do NOT need this.
cd /d %~dp0
echo Deploying simulate-match to project odoxrehhukluvbmriwhc ...
echo When asked "Deploy 1 Function?", select Yes and press Enter.
call npx.cmd --yes supabase functions deploy simulate-match --project-ref odoxrehhukluvbmriwhc
echo.
echo Done. You can close this window.
pause
