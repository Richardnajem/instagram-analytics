@echo off
REM ===========================================================================
REM  SWA - Small World Analytics - release
REM  verify -> bump + Electron package (npm run dist) -> web preview (Vercel)
REM  The installer lands in dist\ (package.json build.directories.output), so the
REM  release uploads from dist\ - uploading from release\ shipped nothing, which
REM  is why v1.2.4 went out with no assets.
REM    -> commit + push (+ tag)
REM
REM  Usage:  release.bat [--yes] [--build-only] [--no-deploy] [--check]
REM    npm run dist bumps the version itself; do not bump twice.
REM ===========================================================================
setlocal EnableExtensions
pushd "%~dp0" >nul
title SWA - release
set "NAME=SWA (Small World Analytics)"
set "BRANCH=main"
set "YES=0"
set "BUILDONLY=0"
set "NODEPLOY=0"
set "PUBLISH=1"
set "CHECK=0"
if "%~1"=="" goto :args_done
:args
if /i "%~1"=="--yes"        set "YES=1"
if /i "%~1"=="-y"           set "YES=1"
if /i "%~1"=="--build-only" set "BUILDONLY=1"
if /i "%~1"=="--no-deploy"  set "NODEPLOY=1"
if /i "%~1"=="--no-publish" set "PUBLISH=0"
if /i "%~1"=="--check"      set "CHECK=1"
if /i "%~1"=="--help"       goto :help
shift
if not "%~1"=="" goto :args
:args_done

for /f "usebackq delims=" %%v in (`node -p "require('./package.json').version" 2^>nul`) do set "VER=%%v"
if not defined VER set "VER=(unknown)"

echo ===============================================================
echo   %NAME%  -  release
echo ===============================================================
echo   version: %VER%  (npm run dist bumps the patch)
echo   branch : %BRANCH%   skip-Vercel=%NODEPLOY%
echo.

where node >nul 2>nul || goto :no_node
where git  >nul 2>nul || goto :no_git
if "%PUBLISH%"=="1" (
  where gh >nul 2>nul || goto :no_gh
  gh auth status >nul 2>nul || goto :no_gh_auth
)
node -e "const s=require('./package.json').scripts||{};const need=['test','dist','build:web','deploy:web'];const miss=need.filter(k=>!s[k]);if(miss.length){console.error('missing npm scripts: '+miss.join(', '));process.exit(1)}"
if errorlevel 1 goto :fail

if "%CHECK%"=="1" (
  echo [check] scripts present: test, dist, build:web, deploy:web
  echo [check] outputs: dist\*.exe - electron-builder's directories.output - and web\ uploaded as-is
  echo [check] Vercel needs a one-time  npx vercel login.
  echo [check] nothing was built, committed, pushed or deployed.
  goto :built
)

echo [1/5] verify (tests)
call npm test
if errorlevel 1 goto :fail

echo.
REM Empty the artifact folder first: the release must carry this build only.
if exist "dist\*.exe" del /q "dist\*.exe"
if exist "dist\*.blockmap" del /q "dist\*.blockmap"
if exist "dist\latest.yml" del /q "dist\latest.yml"
if "%BUILDONLY%"=="1" (
  REM --build-only means "do not bump": package the current version directly.
  REM `npm run dist` bumps the patch first, which would leave a version on disk
  REM that no commit or release accounts for.
  echo [2/5] Electron package (build only - no version bump)
  call npx electron-builder
) else (
  echo [2/5] Electron package (npm run dist bumps the version)
  call npm run dist
)
if errorlevel 1 goto :fail
for /f "usebackq delims=" %%v in (`node -p "require('./package.json').version"`) do set "VER=%%v"
echo      now at %VER%

echo.
echo [3/5] web preview build
call npm run build:web
if errorlevel 1 goto :fail

if "%BUILDONLY%"=="1" goto :built

echo.
echo [4/5] commit + push
git rev-parse --is-inside-work-tree >nul 2>nul || goto :no_repo
git status --short
git status --porcelain | findstr /I /C:"/data/" /C:"ud-" /C:"opera-profile" /C:".env" /C:"/web/" >nul 2>nul
if not errorlevel 1 goto :secret_guard
if "%YES%"=="1" goto :do_push
echo.
set /p OK="Commit and push to origin %BRANCH%? [y/N] "
if /i not "%OK%"=="y" goto :built
:do_push
git add -A
git commit -m "chore(release): %VER%"
if errorlevel 1 echo      (nothing to commit - pushing the current tree)
git push origin %BRANCH%
if errorlevel 1 goto :fail

echo.
if "%NODEPLOY%"=="1" (
  echo [5/5] skipped Vercel. Run:  npm run deploy:web
  goto :gh_release
)
echo [5/5] web preview deploy (deploy + verify the live URL)
call npm run deploy:web
if errorlevel 1 goto :fail

:gh_release
REM ---- GitHub release (build artifacts) -------------------------------------
if "%PUBLISH%"=="0" (
  echo     skipped GitHub release. Run:  gh release create v%VER% --target %BRANCH% --generate-notes
  goto :built
)
echo.
echo     GitHub release v%VER% - uploading build artifacts
gh release view "v%VER%" >nul 2>nul || gh release create "v%VER%" --target %BRANCH% --title "%NAME% %VER%" --generate-notes
if errorlevel 1 goto :fail
for %%f in (dist\*.exe) do (
  echo        uploading %%~nxf
  gh release upload "v%VER%" "%%f" --clobber
  if errorlevel 1 goto :fail
)
if exist "dist\latest.yml" (
  echo        uploading latest.yml
  gh release upload "v%VER%" "dist\latest.yml" --clobber
  if errorlevel 1 goto :fail
)
echo      release: https://github.com/Richardnajem/instagram-analytics/releases/tag/v%VER%

:built
echo.
echo ===============================================================
echo   DONE - %NAME% %VER%
if "%BUILDONLY%"=="1" echo   (build only: nothing was committed, pushed or deployed)
echo ===============================================================
popd >nul
if "%CHECK%"=="1" exit /b 0
if "%YES%"=="1" exit /b 0
pause
exit /b 0

:help
echo Usage: release.bat [--yes] [--build-only] [--no-deploy] [--check]
popd >nul
exit /b 0
:no_node
echo [x] Node.js is not on PATH.
goto :fail
:no_git
echo [x] git is not on PATH.
goto :fail
:no_repo
echo [x] This folder is not a git repository - cannot push.
goto :fail
:secret_guard
echo [x] Refusing to commit: client data, a browser profile, an .env or the
echo     generated web\ folder is staged (web\ is built output).
goto :fail
:no_gh
echo [x] gh (GitHub CLI) is not on PATH - install it, or run with --no-publish.
goto :fail
:no_gh_auth
echo [x] gh is not signed in - run:  gh auth login   (or run with --no-publish)
goto :fail
:fail
echo.
echo [x] RELEASE STOPPED. Fix the error above and re-run.
popd >nul
if "%YES%"=="1" exit /b 1
pause
exit /b 1
