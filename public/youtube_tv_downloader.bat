@echo off
title Kachaem CLI v3.39
set "SELF=%~f0"
set "ERR_LOG=%~dp0youtube_tv_downloader_error.log"
set "TMP_PS1=%TEMP%\yt_tv_dl_%RANDOM%%RANDOM%.ps1"
set "TMP_ERR=%TEMP%\yt_tv_dl_%RANDOM%%RANDOM%.err"
set "PS_EXE=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%PS_EXE%" set "PS_EXE=powershell.exe"
"%PS_EXE%" -NoProfile -ExecutionPolicy Bypass -Command "$t=[IO.File]::ReadAllText($env:SELF,[Text.Encoding]::UTF8);$m='#@@'+'PS@@#';$i=$t.IndexOf($m);if($i -lt 0){throw 'Marker not found'};[IO.File]::WriteAllText($env:TMP_PS1,$t.Substring($i+$m.Length),(New-Object Text.UTF8Encoding($true)))" 2>"%TMP_ERR%"
if errorlevel 1 goto :fail_extract
chcp 65001 >nul
"%PS_EXE%" -NoProfile -ExecutionPolicy Bypass -STA -File "%TMP_PS1%" 2>"%TMP_ERR%"
set "RC=%ERRORLEVEL%"
if exist "%TMP_PS1%" del /f /q "%TMP_PS1%" >nul 2>&1
if not "%RC%"=="0" goto :fail_run
if exist "%TMP_ERR%" del /f /q "%TMP_ERR%" >nul 2>&1
exit /b 0
:fail_extract
set "RC=%ERRORLEVEL%"
:fail_run
echo.
echo [ERROR] Kachaem CLI stopped with code %RC%.
if exist "%TMP_ERR%" copy /y "%TMP_ERR%" "%ERR_LOG%" >nul 2>&1
if exist "%TMP_ERR%" type "%TMP_ERR%"
if exist "%TMP_ERR%" del /f /q "%TMP_ERR%" >nul 2>&1
echo.
echo Log saved to: %ERR_LOG%
pause
exit /b %RC%
#@@PS@@#

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
[Console]::InputEncoding  = [System.Text.Encoding]::UTF8
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$Host.UI.RawUI.WindowTitle = "Качаем CLI v3.39 — Профили, аудио, потоки, именование, Mihomo"

$scriptVersion = "v3.39"
$script:mihomoSession = $null
$scriptDir     = Split-Path -Parent $env:SELF
$toolsDir      = Join-Path $scriptDir "tools"
$configPath    = Join-Path $scriptDir "youtube_tv_settings.json"
$defaultArchivePath = Join-Path $scriptDir "youtube_tv_archive.txt"

function Write-Info($msg) { Write-Host $msg -ForegroundColor Cyan }
function Write-Ok($msg)   { Write-Host $msg -ForegroundColor Green }
function Write-Warn($msg) { Write-Host $msg -ForegroundColor Yellow }
function Write-Err($msg)  { Write-Host $msg -ForegroundColor Red }

function Refresh-EnvPath {
    $machine = [Environment]::GetEnvironmentVariable("Path", "Machine")
    $user    = [Environment]::GetEnvironmentVariable("Path", "User")
    $parts   = @($machine, $user, $env:Path) -join ';' -split ';' |
               Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
               Select-Object -Unique
    $env:Path = $parts -join ';'
}

function Add-ToSessionPath([string]$dir) {
    if ([string]::IsNullOrWhiteSpace($dir) -or -not (Test-Path -LiteralPath $dir)) { return }
    $items = $env:Path -split ';' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
    if ($items -notcontains $dir) {
        $env:Path = "$dir;$env:Path"
    }
}

function Find-Tool([string]$exeName) {
    $cmd = Get-Command $exeName -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd -and $cmd.Source -and (Test-Path -LiteralPath $cmd.Source)) {
        return $cmd.Source
    }

    $candidates = @(
        (Join-Path $toolsDir $exeName),
        (Join-Path $scriptDir $exeName),
        (Join-Path $env:LOCALAPPDATA "Microsoft\WinGet\Links\$exeName"),
        (Join-Path $env:USERPROFILE ".deno\bin\$exeName"),
        "C:\ffmpeg\bin\$exeName",
        (Join-Path $env:ProgramFiles "ffmpeg\bin\$exeName"),
        (Join-Path $env:ProgramFiles "nodejs\$exeName")
    )
    foreach ($c in $candidates) {
        if ($c -and (Test-Path -LiteralPath $c)) { return $c }
    }

    $wingetPkgs = Join-Path $env:LOCALAPPDATA "Microsoft\WinGet\Packages"
    if (Test-Path -LiteralPath $wingetPkgs) {
        $filterDir = if ($exeName -like "ffmpeg*") { "*FFmpeg*" }
                     elseif ($exeName -like "deno*") { "*Deno*" }
                     else { "*yt-dlp*" }
        $pkgDirs = Get-ChildItem -LiteralPath $wingetPkgs -Directory -Filter $filterDir -ErrorAction SilentlyContinue
        foreach ($d in $pkgDirs) {
            $found = Get-ChildItem -LiteralPath $d.FullName -Recurse -File -Filter $exeName -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($found) { return $found.FullName }
        }
    }
    return $null
}

function Get-ToolVersion([string]$exePath, [string]$kind) {
    if (-not $exePath) { return $null }
    try {
        if ($kind -eq "yt-dlp" -or $kind -eq "deno" -or $kind -eq "node") {
            return ((& $exePath --version 2>$null) | Select-Object -First 1)
        } else {
            $line = (& $exePath -version 2>$null) | Select-Object -First 1
            if ($line -match 'ffmpeg version\s+([^\s]+)') { return $Matches[1] }
            return $line
        }
    } catch { return "установлен" }
}

function Ensure-ToolsDir {
    if (-not (Test-Path -LiteralPath $toolsDir)) {
        New-Item -ItemType Directory -Path $toolsDir -Force | Out-Null
    }
}

function Install-PortableYtDlp {
    Ensure-ToolsDir
    $dest = Join-Path $toolsDir "yt-dlp.exe"
    $url  = "https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp.exe"
    Write-Info "  Скачиваю yt-dlp.exe в $toolsDir ..."
    $prev = $ProgressPreference
    $ProgressPreference = 'Continue'
    try {
        Invoke-WebRequest -Uri $url -OutFile $dest -UseBasicParsing
        Write-Ok "  yt-dlp.exe успешно загружен!"
        return $true
    } catch {
        Write-Err "  Не удалось скачать yt-dlp.exe: $($_.Exception.Message)"
        return $false
    } finally {
        $ProgressPreference = $prev
    }
}

function Install-PortableFfmpeg {
    Ensure-ToolsDir
    $zipPath    = Join-Path $env:TEMP ("ffmpeg_dl_" + [guid]::NewGuid().ToString("N").Substring(0,6) + ".zip")
    $extractDir = Join-Path $env:TEMP ("ffmpeg_ex_" + [guid]::NewGuid().ToString("N").Substring(0,6))
    $url        = "https://www.gyan.dev/ffmpeg/builds/ffmpeg-release-essentials.zip"
    Write-Info "  Скачиваю ffmpeg (~90 МБ), подождите..."
    $prev = $ProgressPreference
    $ProgressPreference = 'Continue'
    try {
        Invoke-WebRequest -Uri $url -OutFile $zipPath -UseBasicParsing
        Write-Info "  Распаковываю ffmpeg.exe и ffprobe.exe..."
        Expand-Archive -LiteralPath $zipPath -DestinationPath $extractDir -Force
        $ff  = Get-ChildItem -LiteralPath $extractDir -Recurse -File -Filter "ffmpeg.exe"  | Select-Object -First 1
        $ffp = Get-ChildItem -LiteralPath $extractDir -Recurse -File -Filter "ffprobe.exe" | Select-Object -First 1
        if (-not $ff) { throw "ffmpeg.exe не найден внутри архива." }
        Copy-Item -LiteralPath $ff.FullName -Destination (Join-Path $toolsDir "ffmpeg.exe") -Force
        if ($ffp) {
            Copy-Item -LiteralPath $ffp.FullName -Destination (Join-Path $toolsDir "ffprobe.exe") -Force
        }
        Write-Ok "  ffmpeg успешно установлен в $toolsDir !"
        return $true
    } catch {
        Write-Err "  Не удалось установить ffmpeg: $($_.Exception.Message)"
        return $false
    } finally {
        $ProgressPreference = $prev
        Remove-Item -LiteralPath $zipPath -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $extractDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Install-PortableDeno {
    Ensure-ToolsDir
    $zipPath    = Join-Path $env:TEMP ("deno_dl_" + [guid]::NewGuid().ToString("N").Substring(0,6) + ".zip")
    $extractDir = Join-Path $env:TEMP ("deno_ex_" + [guid]::NewGuid().ToString("N").Substring(0,6))
    $url        = "https://github.com/denoland/deno/releases/latest/download/deno-x86_64-pc-windows-msvc.zip"
    Write-Info "  Скачиваю deno (~40 МБ)..."
    $prev = $ProgressPreference
    $ProgressPreference = 'Continue'
    try {
        Invoke-WebRequest -Uri $url -OutFile $zipPath -UseBasicParsing
        Expand-Archive -LiteralPath $zipPath -DestinationPath $extractDir -Force
        $dn = Get-ChildItem -LiteralPath $extractDir -Recurse -File -Filter "deno.exe" | Select-Object -First 1
        if (-not $dn) { throw "deno.exe не найден внутри архива." }
        Copy-Item -LiteralPath $dn.FullName -Destination (Join-Path $toolsDir "deno.exe") -Force
        Write-Ok "  deno успешно установлен в $toolsDir !"
        return $true
    } catch {
        Write-Err "  Не удалось установить deno: $($_.Exception.Message)"
        return $false
    } finally {
        $ProgressPreference = $prev
        Remove-Item -LiteralPath $zipPath -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $extractDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Update-YtDlpNow([string]$ytdlpPath, [bool]$nightly = $false) {
    $hasWinget = [bool](Get-Command winget -ErrorAction SilentlyContinue)
    $isPip = ($ytdlpPath -match '\\Python\\.*\\Scripts\\yt-dlp\.exe$' -or $ytdlpPath -match '\\site-packages\\')
    $pyExe = $null
    if ($isPip) {
        $candPy = Join-Path (Split-Path -Parent (Split-Path -Parent $ytdlpPath)) "python.exe"
        if (Test-Path -LiteralPath $candPy) { $pyExe = $candPy }
        elseif (Get-Command python -ErrorAction SilentlyContinue) { $pyExe = "python" }
    }

    if ($isPip -and $pyExe) {
        if ($nightly) {
            Write-Info "`nОбновляю yt-dlp (pip) до свежей nightly-сборки..."
            & $pyExe -m pip install -U --pre "yt-dlp[default]"
        } else {
            Write-Info "`nОбновляю yt-dlp (pip)..."
            & $pyExe -m pip install -U "yt-dlp[default]"
        }
        Write-Host ""
        return
    }

    if ($nightly) {
        Write-Info "`nОбновляю yt-dlp до свежей nightly-сборки..."
        & $ytdlpPath --update-to nightly
        if ($LASTEXITCODE -ne 0) {
            Write-Warn "  Не удалось обновиться через --update-to nightly. Пробую обычное обновление..."
            if ($ytdlpPath.StartsWith($toolsDir, [StringComparison]::OrdinalIgnoreCase)) {
                [void](Install-PortableYtDlp)
            } elseif ($hasWinget) {
                & winget upgrade --id yt-dlp.yt-dlp -e --accept-source-agreements --accept-package-agreements
            }
        }
        Write-Host ""
        return
    }
    Write-Info "`nОбновляю yt-dlp..."
    if ($ytdlpPath.StartsWith($toolsDir, [StringComparison]::OrdinalIgnoreCase)) {
        [void](Install-PortableYtDlp)
    } elseif ($hasWinget) {
        & winget upgrade --id yt-dlp.yt-dlp -e --accept-source-agreements --accept-package-agreements
        if ($LASTEXITCODE -ne 0) { & $ytdlpPath -U }
    } else {
        & $ytdlpPath -U
    }
    Write-Host ""
}

function Get-FreeSpaceGB([string]$path) {
    try {
        $root = [System.IO.Path]::GetPathRoot([System.IO.Path]::GetFullPath($path))
        if (-not $root) { return -1 }
        $drv = New-Object System.IO.DriveInfo($root)
        return [math]::Round($drv.AvailableFreeSpace / 1GB, 2)
    } catch {
        return -1
    }
}

function Invoke-DependencyCheck {
    $hasWinget = [bool](Get-Command winget -ErrorAction SilentlyContinue)

    while ($true) {
        Refresh-EnvPath
        $ytdlpPath  = Find-Tool "yt-dlp.exe"
        $ffmpegPath = Find-Tool "ffmpeg.exe"
        $denoPath   = Find-Tool "deno.exe"
        $nodePath   = if (-not $denoPath) { Find-Tool "node.exe" } else { $null }

        if ($ytdlpPath)  { Add-ToSessionPath (Split-Path -Parent $ytdlpPath) }
        if ($ffmpegPath) { Add-ToSessionPath (Split-Path -Parent $ffmpegPath) }
        if ($denoPath)   { Add-ToSessionPath (Split-Path -Parent $denoPath) }
        if ($nodePath)   { Add-ToSessionPath (Split-Path -Parent $nodePath) }

        Write-Host "Проверка программ:" -ForegroundColor White
        if ($ytdlpPath)  { Write-Ok "  [OK]  yt-dlp  — $(Get-ToolVersion $ytdlpPath 'yt-dlp')" }
        else             { Write-Err "  [НЕТ] yt-dlp  — не найден" }

        if ($ffmpegPath) { Write-Ok "  [OK]  ffmpeg  — $(Get-ToolVersion $ffmpegPath 'ffmpeg')" }
        else             { Write-Err "  [НЕТ] ffmpeg  — не найден" }

        if ($denoPath)       { Write-Ok   "  [OK]  deno    — $(Get-ToolVersion $denoPath 'deno') (JS runtime)" }
        elseif ($nodePath)   { Write-Ok   "  [OK]  node    — $(Get-ToolVersion $nodePath 'node') (--js-runtimes node)" }
        else                 { Write-Warn "  [НЕТ] deno    — не найден (нужен для YouTube)" }

        $jsOk = [bool]($denoPath -or $nodePath)
        if ($ytdlpPath -and $ffmpegPath -and $jsOk) {
            $ffprobePath = Find-Tool "ffprobe.exe"
            return @{
                YtDlpPath   = $ytdlpPath
                YtDlpDir    = (Split-Path -Parent $ytdlpPath)
                FfmpegPath  = $ffmpegPath
                FfmpegDir   = (Split-Path -Parent $ffmpegPath)
                FfprobePath = $ffprobePath
                JsDir       = if ($denoPath) { Split-Path -Parent $denoPath } elseif ($nodePath) { Split-Path -Parent $nodePath } else { "" }
                JsMode      = if ($denoPath) { "deno" } elseif ($nodePath) { "node" } else { "none" }
            }
        }

        Write-Host "`nКак установить недостающие компоненты?" -ForegroundColor Yellow
        if ($hasWinget) {
            Write-Host "  [1] Автоустановка через winget (в систему)"
            Write-Host "  [2] Скачать портативно в папку tools рядом со скриптом (без прав админа)"
        } else {
            Write-Host "  [1] Скачать портативно в папку tools рядом со скриптом (winget не найден)"
        }
        if ($ytdlpPath -and $ffmpegPath -and -not $jsOk) {
            Write-Host "  [P] Пропустить установку deno (риск ошибок на YouTube)"
        }
        Write-Host "  [3] Выйти"
        $choice = Read-Host "Ваш выбор [Enter = 1]"
        if ($choice -eq "3") { exit 0 }
        if ($choice -match '^(p|P|з|З)$' -and $ytdlpPath -and $ffmpegPath) {
            $ffprobePath = Find-Tool "ffprobe.exe"
            return @{
                YtDlpPath   = $ytdlpPath
                YtDlpDir    = (Split-Path -Parent $ytdlpPath)
                FfmpegPath  = $ffmpegPath
                FfmpegDir   = (Split-Path -Parent $ffmpegPath)
                FfprobePath = $ffprobePath
                JsDir       = ""
                JsMode      = "none"
            }
        }

        $usePortable = (-not $hasWinget) -or ($choice -eq "2")

        if (-not $usePortable) {
            if (-not $ytdlpPath) {
                Write-Info "`nУстанавливаю yt-dlp через winget..."
                & winget install --id yt-dlp.yt-dlp -e --accept-source-agreements --accept-package-agreements
            }
            if (-not $ffmpegPath) {
                Write-Info "`nУстанавливаю ffmpeg через winget..."
                & winget install --id Gyan.FFmpeg -e --accept-source-agreements --accept-package-agreements
            }
            if (-not $jsOk) {
                Write-Info "`nУстанавливаю deno через winget..."
                & winget install --id DenoLand.Deno -e --accept-source-agreements --accept-package-agreements
            }
        } else {
            Write-Host ""
            if (-not $ytdlpPath)  { [void](Install-PortableYtDlp) }
            if (-not $ffmpegPath) { [void](Install-PortableFfmpeg) }
            if (-not $jsOk)       { [void](Install-PortableDeno) }
        }

        Write-Host "`nПерепроверяю установку...`n" -ForegroundColor Cyan
        Refresh-EnvPath
    }
}

function Select-CookiesFile([string]$initialDir) {
    try {
        Add-Type -AssemblyName System.Windows.Forms | Out-Null
        $form = New-Object System.Windows.Forms.Form
        $form.TopMost = $true
        $form.StartPosition = 'CenterScreen'
        $dlg = New-Object System.Windows.Forms.OpenFileDialog
        $dlg.Title = "Выберите файл cookies.txt (Netscape format)"
        $dlg.Filter = "Cookies (*.txt)|*.txt|Все файлы (*.*)|*.*"
        $dlg.InitialDirectory = $initialDir
        $res = $dlg.ShowDialog($form)
        $file = $dlg.FileName
        $form.Dispose()
        if ($res -eq [System.Windows.Forms.DialogResult]::OK -and (Test-Path -LiteralPath $file)) {
            return $file
        }
    } catch {}
    $manual = Read-Host "Введите путь к cookies.txt"
    if (-not [string]::IsNullOrWhiteSpace($manual)) {
        $p = $manual.Trim('"')
        if (Test-Path -LiteralPath $p) { return $p }
    }
    return $null
}

function Test-YouTubeCookiesFile([string]$filePath) {
    if (-not $filePath -or -not (Test-Path -LiteralPath $filePath)) {
        return @{ Ok = $false; HasYoutube = $false; HasLogin = $false; Reason = "Файл не найден." }
    }
    try {
        $lines = Get-Content -LiteralPath $filePath -Encoding UTF8 -ErrorAction Stop
        $ytLines = @($lines | Where-Object { $_ -notmatch '^\s*#' -and $_ -match 'youtube\.com\s' })
        if ($ytLines.Count -eq 0) {
            return @{
                Ok = $false
                HasYoutube = $false
                HasLogin = $false
                Reason = "В файле НЕТ cookies от youtube.com! Похоже, экспорт сделан со вкладки другого сайта (например, chromewebstore.google.com). Откройте именно youtube.com (во вкладке с входом в аккаунт) и экспортируйте cookies снова."
            }
        }
        $hasLogin = (@($ytLines | Where-Object { $_ -match '\b(LOGIN_INFO|SID|SAPISID|__Secure-1PSID|__Secure-3PSID)\b' }).Count -gt 0)
        if (-not $hasLogin) {
            return @{
                Ok = $true
                HasYoutube = $true
                HasLogin = $false
                Reason = "В файле есть cookies youtube.com ($($ytLines.Count) шт.), но нет признаков входа в аккаунт (SID / LOGIN_INFO). Если YouTube откажет — войдите в аккаунт и экспортируйте заново."
            }
        }
        return @{
            Ok = $true
            HasYoutube = $true
            HasLogin = $true
            Reason = "OK: найдено $($ytLines.Count) записей youtube.com (с сессией входа)."
        }
    } catch {
        return @{ Ok = $false; HasYoutube = $false; HasLogin = $false; Reason = "Не удалось прочитать файл: $($_.Exception.Message)" }
    }
}

function Find-BestCookiesFile {
    $dlDir = Join-Path ([Environment]::GetFolderPath('UserProfile')) "Downloads"
    $searchDirs = @($scriptDir, $dlDir) | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -Unique

    $foundFiles = @()
    foreach ($d in $searchDirs) {
        $exact = Join-Path $d "cookies.txt"
        if (Test-Path -LiteralPath $exact) {
            $foundFiles += (Get-Item -LiteralPath $exact)
        }
        $ytMatches = Get-ChildItem -LiteralPath $d -File -Filter "*youtube*cookies*.txt" -ErrorAction SilentlyContinue
        if ($ytMatches) { $foundFiles += $ytMatches }
    }

    $foundFiles = @($foundFiles | Sort-Object -Property LastWriteTime -Descending | Select-Object -Unique)
    foreach ($f in $foundFiles) {
        $chk = Test-YouTubeCookiesFile $f.FullName
        if ($chk.HasYoutube) { return $f.FullName }
    }
    return $null
}

function Select-CookiesConfig {
    $autoCookies = Find-BestCookiesFile
    $hasAuto = [bool]$autoCookies

    Write-Host "`nАвторизация YouTube (обход 'Sign in to confirm you're not a bot'):" -ForegroundColor White
    if ($hasAuto) {
        Write-Ok "  [1] Использовать найденный файл: $autoCookies"
        Write-Host "  [2] Выбрать другой файл cookies.txt"
        Write-Host "  [3] Взять cookies из Firefox"
        Write-Host "  [4] Взять cookies из Chrome / Edge / Brave / Opera (на Windows часто блокируется)"
        Write-Host "  [5] Без cookies"
        $cChoice = Read-Host "Ваш выбор [Enter = 1]"
        if ([string]::IsNullOrWhiteSpace($cChoice)) { $cChoice = "1" }
    } else {
        Write-Host "  [1] Без cookies"
        Write-Host "  [2] Указать файл cookies.txt (экспорт именно со вкладки youtube.com!)"
        Write-Host "  [3] Взять cookies из Firefox (самый надёжный браузерный вариант на Windows)"
        Write-Host "  [4] Взять cookies из Chrome / Edge / Brave / Opera (на Windows часто блокируется)"
        $cChoice = Read-Host "Ваш выбор [Enter = 1]"
        if ([string]::IsNullOrWhiteSpace($cChoice)) { $cChoice = "1" }
    }

    if ($hasAuto -and $cChoice -eq "1") {
        $chk = Test-YouTubeCookiesFile $autoCookies
        if ($chk.HasLogin) { Write-Ok "  $($chk.Reason)" } else { Write-Warn "  $($chk.Reason)" }
        return @{ Mode = "file"; File = $autoCookies; Browser = "" }
    }
    if ($cChoice -eq "2") {
        $dlDir = Join-Path ([Environment]::GetFolderPath('UserProfile')) "Downloads"
        $picked = Select-CookiesFile $dlDir
        if ($picked) {
            $chk = Test-YouTubeCookiesFile $picked
            if (-not $chk.HasYoutube) {
                Write-Err "`n  [НЕ ПОДХОДИТ] $($chk.Reason)"
                Write-Host "  Файл: $picked" -ForegroundColor DarkRed
                $keep = Read-Host "  Всё равно использовать этот файл? (Y/N) [Enter = N]"
                if ($keep -notmatch '^(y|Y|д|Д|yes|да)$') {
                    return (Select-CookiesConfig)
                }
            } elseif ($chk.HasLogin) {
                Write-Ok "  $($chk.Reason)"
            } else {
                Write-Warn "  $($chk.Reason)"
            }
            Write-Ok "Использую: $picked"
            return @{ Mode = "file"; File = $picked; Browser = "" }
        }
        Write-Warn "Файл не выбран — продолжаю без cookies."
        return @{ Mode = "none"; File = ""; Browser = "" }
    }
    if ($cChoice -eq "3") {
        Write-Info "Использую cookies из Firefox (если база заблокирована — закройте Firefox)."
        return @{ Mode = "browser"; File = ""; Browser = "firefox" }
    }
    if ($cChoice -eq "4") {
        $b = Read-Host "Введите браузер (chrome / edge / brave / opera) [Enter = chrome]"
        if ([string]::IsNullOrWhiteSpace($b)) { $b = "chrome" }
        Write-Warn "Примечание: на Windows Chrome/Edge могут блокировать чтение cookies (App-Bound Encryption)."
        return @{ Mode = "browser"; File = ""; Browser = $b.Trim().ToLower() }
    }
    return @{ Mode = "none"; File = ""; Browser = "" }
}

function Build-CookieArgs([string]$mode, [string]$filePath, [string]$browser, [ref]$tempCopyOut) {
    $tempCopyOut.Value = ""
    if ($mode -eq "file" -and $filePath -and (Test-Path -LiteralPath $filePath)) {
        $copy = Join-Path $env:TEMP ("yt_check_ck_" + [guid]::NewGuid().ToString("N").Substring(0, 8) + ".txt")
        Copy-Item -LiteralPath $filePath -Destination $copy -Force
        $tempCopyOut.Value = $copy
        return @("--cookies", $copy)
    }
    if ($mode -eq "browser" -and $browser) {
        return @("--cookies-from-browser", $browser)
    }
    return @()
}

function Find-LocalProxies {
    $candidates = @(
        @{ Port = 7890;  Scheme = "http";   Label = "Clash / Mihomo (HTTP 7890)" },
        @{ Port = 7897;  Scheme = "http";   Label = "Clash Verge (HTTP 7897)" },
        @{ Port = 10809; Scheme = "http";   Label = "v2rayN / Happ (HTTP 10809)" },
        @{ Port = 10808; Scheme = "socks5"; Label = "v2rayN / Happ (SOCKS5 10808)" },
        @{ Port = 2081;  Scheme = "http";   Label = "Nekoray (HTTP 2081)" },
        @{ Port = 2080;  Scheme = "socks5"; Label = "Nekoray (SOCKS5 2080)" },
        @{ Port = 8888;  Scheme = "http";   Label = "Локальный HTTP (8888)" }
    )
    $found = New-Object System.Collections.Generic.List[object]
    foreach ($c in $candidates) {
        $tcp = New-Object System.Net.Sockets.TcpClient
        try {
            $ar = $tcp.BeginConnect("127.0.0.1", $c.Port, $null, $null)
            $ok = $ar.AsyncWaitHandle.WaitOne(120, $false)
            if ($ok -and $tcp.Connected) {
                $found.Add([PSCustomObject]@{
                    Url   = "$($c.Scheme)://127.0.0.1:$($c.Port)"
                    Port  = $c.Port
                    Label = $c.Label
                })
            }
        } catch {} finally {
            $tcp.Close()
        }
    }
    return $found
}

function Get-FreeLocalPort([int]$preferred) {
    foreach ($p in @($preferred, 0)) {
        $listener = $null
        try {
            $listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, $p)
            $listener.Start()
            $actual = ([System.Net.IPEndPoint]$listener.LocalEndpoint).Port
            return $actual
        } catch {} finally {
            if ($listener) { try { $listener.Stop() } catch {} }
        }
    }
    return $preferred
}

function Install-PortableMihomo {
    Ensure-ToolsDir
    $dest = Join-Path $toolsDir "mihomo.exe"
    if (Test-Path -LiteralPath $dest) { return $dest }

    $zipPath    = Join-Path $env:TEMP ("mihomo_dl_" + [guid]::NewGuid().ToString("N").Substring(0,6) + ".zip")
    $extractDir = Join-Path $env:TEMP ("mihomo_ex_" + [guid]::NewGuid().ToString("N").Substring(0,6))
    Write-Info "  Скачиваю портативный mihomo.exe в $toolsDir ..."
    try {
        $headers = @{ "User-Agent" = "YouTubeTVDownloader" }
        $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/MetaCubeX/mihomo/releases/latest" -Headers $headers -TimeoutSec 20
        $asset = $rel.assets | Where-Object { $_.name -match '^mihomo-windows-amd64-v1-.*\.zip$' } | Select-Object -First 1
        if (-not $asset) {
            $asset = $rel.assets | Where-Object { $_.name -match '^mihomo-windows-amd64-compatible-.*\.zip$' } | Select-Object -First 1
        }
        if (-not $asset) {
            $asset = $rel.assets | Where-Object { $_.name -match '^mihomo-windows-amd64-.*\.zip$' -and $_.name -notmatch 'go120|alpha' } | Select-Object -First 1
        }
        if (-not $asset -or -not $asset.browser_download_url) {
            throw "Не найден zip-архив mihomo-windows-amd64 в последнем релизе GitHub."
        }
        Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $zipPath -UseBasicParsing -TimeoutSec 60
        Expand-Archive -LiteralPath $zipPath -DestinationPath $extractDir -Force
        $exe = Get-ChildItem -LiteralPath $extractDir -Recurse -File -Filter "mihomo*.exe" | Select-Object -First 1
        if (-not $exe) { throw "mihomo.exe не найден внутри архива." }
        Copy-Item -LiteralPath $exe.FullName -Destination $dest -Force
        Write-Ok "  mihomo.exe установлен ($($rel.tag_name))!"
        return $dest
    } catch {
        Write-Err "  Не удалось установить mihomo.exe: $($_.Exception.Message)"
        return $null
    } finally {
        Remove-Item -LiteralPath $zipPath -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $extractDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Extract-YamlTopSection([string]$yamlText, [string]$sectionKey) {
    $lines = $yamlText -split '\r?\n'
    $inSection = $false
    $collected = New-Object System.Collections.Generic.List[string]
    foreach ($ln in $lines) {
        if (-not $inSection) {
            if ($ln -match ("^" + [regex]::Escape($sectionKey) + ":\s*(#.*)?$")) {
                $inSection = $true
                $collected.Add($ln)
            }
        } else {
            if ($ln -match '^(\.\.\.|---)\s*$') { break }
            if ($ln -match '^[a-zA-Z0-9_-]+:\s*') { break }
            $collected.Add($ln)
        }
    }
    return ($collected -join "`r`n").TrimEnd()
}

function Build-MihomoConfigFromSub([string]$subSource, [int]$activePort, [int]$probePort, [int]$apiPort, [string]$secret) {
    $rawYaml = ""
    if (Test-Path -LiteralPath $subSource) {
        $rawYaml = [System.IO.File]::ReadAllText($subSource, [System.Text.Encoding]::UTF8)
    } else {
        Write-Info "  Загружаю подписку: $subSource ..."
        $wc = New-Object System.Net.WebClient
        $wc.Encoding = [System.Text.Encoding]::UTF8
        $wc.Headers.Add("User-Agent", "clash.meta/1.19")
        try {
            $rawBytes = $wc.DownloadData($subSource)
            $rawYaml = [System.Text.Encoding]::UTF8.GetString($rawBytes)
        } finally {
            $wc.Dispose()
        }
    }
    if (-not [string]::IsNullOrEmpty($rawYaml) -and $rawYaml[0] -eq [char]0xFEFF) {
        $rawYaml = $rawYaml.Substring(1)
    }
    if ([string]::IsNullOrWhiteSpace($rawYaml)) {
        throw "Подписка пуста или не загрузилась."
    }

    $proxiesBlock = Extract-YamlTopSection $rawYaml "proxies"
    $providersBlock = Extract-YamlTopSection $rawYaml "proxy-providers"
    if ([string]::IsNullOrWhiteSpace($proxiesBlock) -and [string]::IsNullOrWhiteSpace($providersBlock)) {
        throw "В подписке не найден блок proxies: или proxy-providers: (нужен формат Clash/Mihomo YAML, например clash_final.yaml)."
    }

    $cfgOut = @"
mixed-port: $activePort
allow-lan: false
mode: rule
log-level: warning
ipv6: false
unified-delay: true
external-controller: 127.0.0.1:$apiPort
secret: $secret

dns:
  enable: true
  ipv6: false
  enhanced-mode: normal
  default-nameserver:
    - 77.88.8.8
    - 1.1.1.1
    - 8.8.8.8
  nameserver:
    - 77.88.8.8
    - 1.1.1.1
    - 8.8.8.8

listeners:
  - name: yt-probe-in
    type: mixed
    port: $probePort
    proxy: YT_PROBE

$proxiesBlock

$providersBlock

proxy-groups:
  - name: YT_ACTIVE
    type: select
    include-all: true
  - name: YT_PROBE
    type: select
    include-all: true

rules:
  - MATCH,YT_ACTIVE
"@

    $cfgFile = Join-Path $env:TEMP ("mihomo_yt_cfg_" + [guid]::NewGuid().ToString("N").Substring(0, 8) + ".yaml")
    [System.IO.File]::WriteAllText($cfgFile, $cfgOut, (New-Object System.Text.UTF8Encoding -ArgumentList @($false)))
    return $cfgFile
}

function Invoke-MihomoApi([string]$baseUrl, [string]$secret, [string]$method, [string]$path, $bodyObj = $null, [int]$timeoutSec = 6) {
    $uri = "$baseUrl$path"
    $req = [System.Net.HttpWebRequest]::Create($uri)
    $req.Method = $method
    $req.Proxy = $null
    $req.Timeout = [Math]::Max(1000, $timeoutSec * 1000)
    $req.ReadWriteTimeout = [Math]::Max(1000, $timeoutSec * 1000)
    $req.Headers.Add("Authorization", "Bearer $secret")
    $reqStream = $null
    $resp = $null
    $sr = $null
    try {
        if ($null -ne $bodyObj) {
            $json = $bodyObj | ConvertTo-Json -Compress
            $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
            $req.ContentType = "application/json; charset=utf-8"
            $req.ContentLength = $bytes.Length
            $reqStream = $req.GetRequestStream()
            $reqStream.Write($bytes, 0, $bytes.Length)
            $reqStream.Close()
            $reqStream = $null
        }
        $resp = $req.GetResponse()
        $sr = New-Object System.IO.StreamReader($resp.GetResponseStream(), [System.Text.Encoding]::UTF8)
        $text = $sr.ReadToEnd()
        if ([string]::IsNullOrWhiteSpace($text)) { return $null }
        return ($text | ConvertFrom-Json)
    } finally {
        if ($sr) { try { $sr.Close() } catch {} }
        if ($resp) { try { $resp.Close() } catch {} }
        if ($reqStream) { try { $reqStream.Close() } catch {} }
    }
}

function Get-NodeAdvertisedMbps([string]$name) {
    if ($name -match '(\d+(?:[.,]\d+)?)\s*Mbps') {
        $v = 0.0
        if ([double]::TryParse($Matches[1].Replace(',', '.'), [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$v)) {
            return $v
        }
    }
    return -1.0
}

function Show-MihomoLogTail([string]$label, [string[]]$logPaths) {
    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($lp in $logPaths) {
        if ($lp -and (Test-Path -LiteralPath $lp)) {
            try {
                $content = [System.IO.File]::ReadAllText($lp, [System.Text.Encoding]::UTF8)
                foreach ($ln in ($content -split '\r?\n')) {
                    if (-not [string]::IsNullOrWhiteSpace($ln)) { $lines.Add($ln.Trim()) }
                }
            } catch {}
        }
    }
    if ($lines.Count -gt 0) {
        Write-Host "  Детали ($label):" -ForegroundColor DarkYellow
        foreach ($ln in ($lines | Select-Object -Last 8)) {
            Write-Host "    $ln" -ForegroundColor DarkRed
        }
    }
}

function Start-MihomoAutoProxy([string]$subSource, [double]$switchStepMBs, [bool]$bgSearch = $true) {
    $mihomoExe = Find-Tool "mihomo.exe"
    if (-not $mihomoExe) {
        $mihomoExe = Install-PortableMihomo
    }
    if (-not $mihomoExe) {
        Write-Err "  Не удалось запустить автоподбор прокси: отсутствует mihomo.exe."
        return $null
    }

    $activePort = Get-FreeLocalPort 17890
    $probePort  = Get-FreeLocalPort 17891
    if ($probePort -eq $activePort) { $probePort = Get-FreeLocalPort 0 }
    $apiPort    = Get-FreeLocalPort 19090
    $secret     = [guid]::NewGuid().ToString("N").Substring(0, 16)
    $mihomoData = Join-Path (Split-Path -Parent $mihomoExe) "mihomo_data"
    if (-not (Test-Path -LiteralPath $mihomoData)) {
        try { New-Item -ItemType Directory -Path $mihomoData -Force | Out-Null } catch {}
    }

    $cfgFile = $null
    $proc = $null
    $logBase = Join-Path $env:TEMP ("mihomo_yt_" + [guid]::NewGuid().ToString("N").Substring(0, 8))
    $outLog  = "$logBase.out.log"
    $errLog  = "$logBase.err.log"
    try {
        $cfgFile = Build-MihomoConfigFromSub $subSource $activePort $probePort $apiPort $secret
    } catch {
        Write-Err "  Ошибка подписки: $($_.Exception.Message)"
        return $null
    }

    # Быстрая проверка конфигурации перед запуском демона — покажет точную причину, если YAML/узел с ошибкой
    try {
        $testPsi = New-Object System.Diagnostics.ProcessStartInfo
        $testPsi.FileName = $mihomoExe
        $testPsi.Arguments = "-t -f `"$cfgFile`" -d `"$mihomoData`""
        $testPsi.WorkingDirectory = (Split-Path -Parent $mihomoExe)
        $testPsi.UseShellExecute = $false
        $testPsi.CreateNoWindow = $true
        $testPsi.RedirectStandardOutput = $true
        $testPsi.RedirectStandardError = $true
        $testPsi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
        $testPsi.StandardErrorEncoding = [System.Text.Encoding]::UTF8
        $tp = [System.Diagnostics.Process]::Start($testPsi)
        $tOutTask = $tp.StandardOutput.ReadToEndAsync()
        $tErrTask = $tp.StandardError.ReadToEndAsync()
        if ($tp.WaitForExit(15000)) {
            $tOut = $tOutTask.GetAwaiter().GetResult()
            $tErr = $tErrTask.GetAwaiter().GetResult()
            if ($tp.ExitCode -ne 0) {
                Write-Err "  Проверка конфига Mihomo не прошла (код $($tp.ExitCode))."
                $diagLines = @(("$tOut`n$tErr" -split '\r?\n') | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Last 8)
                foreach ($dl in $diagLines) { Write-Host "    $dl" -ForegroundColor DarkRed }
                Remove-Item -LiteralPath $cfgFile -Force -ErrorAction SilentlyContinue
                $tp.Dispose()
                return $null
            }
        } else {
            try { $tp.Kill() } catch {}
        }
        $tp.Dispose()
    } catch {}

    Write-Info "  Запускаю локальный mihomo (активный порт $activePort, поиск $probePort)..."
    try {
        $proc = Start-Process -FilePath $mihomoExe -ArgumentList @("-f", "`"$cfgFile`"", "-d", "`"$mihomoData`"") -WorkingDirectory (Split-Path -Parent $mihomoExe) -WindowStyle Hidden -RedirectStandardOutput $outLog -RedirectStandardError $errLog -PassThru
    } catch {
        Write-Err "  Не удалось запустить mihomo.exe: $($_.Exception.Message)"
        Remove-Item -LiteralPath $cfgFile -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $outLog -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $errLog -Force -ErrorAction SilentlyContinue
        return $null
    }

    $apiBase = "http://127.0.0.1:$apiPort"
    $apiReady = $false
    $proxiesResp = $null
    for ($attempt = 0; $attempt -lt 40; $attempt++) {
        if ($proc.HasExited) { break }
        Start-Sleep -Milliseconds 350
        try {
            $proxiesResp = Invoke-MihomoApi $apiBase $secret "GET" "/proxies" $null 3
            if ($proxiesResp -and $proxiesResp.proxies -and $proxiesResp.proxies.PSObject.Properties['YT_ACTIVE']) {
                $apiReady = $true
                break
            }
        } catch {}
    }

    if (-not $apiReady) {
        $exitNote = if ($proc -and $proc.HasExited) { " (процесс завершился с кодом $($proc.ExitCode))" } else { "" }
        Write-Err "  Mihomo не ответил на API$exitNote."
        if ($proc -and -not $proc.HasExited) {
            try { $proc.Kill(); $proc.WaitForExit(1000) | Out-Null } catch {}
        }
        Show-MihomoLogTail "mihomo" @($outLog, $errLog)
        if ($cfgFile) { Remove-Item -LiteralPath $cfgFile -Force -ErrorAction SilentlyContinue }
        Remove-Item -LiteralPath $outLog -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $errLog -Force -ErrorAction SilentlyContinue
        return $null
    }

    $rawList = @($proxiesResp.proxies.YT_ACTIVE.all)
    $ignoreNames = @('DIRECT', 'REJECT', 'COMPATIBLE', 'PASS', 'GLOBAL', 'YT_ACTIVE', 'YT_PROBE')
    $nodes = @($rawList | Where-Object { $_ -and ($ignoreNames -notcontains $_) })
    if ($nodes.Count -eq 0) {
        Write-Err "  В подписке не найдено ни одного прокси-узла."
        if ($proc -and -not $proc.HasExited) { try { $proc.Kill() } catch {} }
        if ($cfgFile) { Remove-Item -LiteralPath $cfgFile -Force -ErrorAction SilentlyContinue }
        return $null
    }

    # Если в названиях узлов указана скорость (Mbps) — сначала пробуем самые быстрые, медленные (<1 Mbps) в конец
    $hasMbpsHint = $false
    foreach ($nm in $nodes) {
        if ((Get-NodeAdvertisedMbps $nm) -ge 0) { $hasMbpsHint = $true; break }
    }
    if ($hasMbpsHint) {
        $nodes = @($nodes | Sort-Object -Descending -Property @{ Expression = {
            $m = Get-NodeAdvertisedMbps $_
            if ($m -ge 1.0) { 2000.0 + $m }
            elseif ($m -lt 0) { 1000.0 }
            else { $m }
        }})
    }

    Write-Ok "  Найдено узлов в подписке: $($nodes.Count). Ищу первый рабочий для старта..."
    $firstNode = $null
    $firstDelay = 0
    $maxQuickTry = [Math]::Min($nodes.Count, 40)
    for ($i = 0; $i -lt $maxQuickTry; $i++) {
        $cand = [string]$nodes[$i]
        $enc = [System.Uri]::EscapeDataString($cand)
        try {
            $d = Invoke-MihomoApi $apiBase $secret "GET" "/proxies/$enc/delay?timeout=2500&url=https://www.gstatic.com/generate_204" $null 4
            if ($d -and $d.delay -gt 0) {
                $firstNode = $cand
                $firstDelay = [int]$d.delay
                break
            }
        } catch {}
    }
    if (-not $firstNode) {
        $firstNode = [string]$nodes[0]
        Write-Warn "  Ни один из первых $maxQuickTry узлов не ответил на быстрый пинг — стартую с '$firstNode', фон продолжит поиск."
    } else {
        if ($bgSearch) {
            Write-Ok "  Стартовый узел: $firstNode ($firstDelay мс). Запускаю фоновый поиск (шаг переключения: +$switchStepMBs МБ/с)..."
        } else {
            Write-Ok "  Стартовый узел: $firstNode ($firstDelay мс). Фоновый перебор серверов отключён."
        }
    }

    try { Invoke-MihomoApi $apiBase $secret "PUT" "/proxies/YT_ACTIVE" @{ name = $firstNode } 4 | Out-Null } catch {}

    $events = [System.Collections.Queue]::Synchronized((New-Object System.Collections.Queue))
    $sync = [hashtable]::Synchronized(@{
        Stop         = $false
        ApiBase      = $apiBase
        Secret       = $secret
        ProbePort    = $probePort
        SwitchStep   = [double]$switchStepMBs
        Nodes        = [string[]]$nodes
        ActiveNode   = $firstNode
        ActiveMBs    = 0.0
        ActiveAlive  = $true
        Checked      = 0
        Total        = $nodes.Count
        Round        = 1
        CurrentNode  = ""
        Switches     = 0
        Events       = $events
    })

    $rs = [runspacefactory]::CreateRunspace()
    $rs.Open()
    $ps = [powershell]::Create()
    $ps.Runspace = $rs
    [void]$ps.AddScript({
        param($sync)
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $headers = @{ Authorization = "Bearer $($sync.Secret)" }
        $apiBase = [string]$sync.ApiBase
        $probeProxy = New-Object System.Net.WebProxy("http://127.0.0.1:$($sync.ProbePort)")
        $nodes = [string[]]$sync.Nodes
        $step = [double]$sync.SwitchStep
        $bestBackupNode = ""
        $bestBackupMBs  = 0.0

        function Set-GroupNode([string]$group, [string]$nodeName) {
            $reqStream = $null; $resp = $null
            try {
                $body = (@{ name = $nodeName } | ConvertTo-Json -Compress)
                $bytes = [System.Text.Encoding]::UTF8.GetBytes($body)
                $req = [System.Net.HttpWebRequest]::Create("$apiBase/proxies/$group")
                $req.Method = "PUT"
                $req.Proxy = $null
                $req.Timeout = 4000
                $req.ReadWriteTimeout = 4000
                $req.Headers.Add("Authorization", "Bearer $($sync.Secret)")
                $req.ContentType = "application/json; charset=utf-8"
                $req.ContentLength = $bytes.Length
                $reqStream = $req.GetRequestStream()
                $reqStream.Write($bytes, 0, $bytes.Length)
                $reqStream.Close()
                $reqStream = $null
                $resp = $req.GetResponse()
                return $true
            } catch { return $false } finally {
                if ($resp) { try { $resp.Close() } catch {} }
                if ($reqStream) { try { $reqStream.Close() } catch {} }
            }
        }

        function Test-NodeDelay([string]$nodeName) {
            $resp = $null; $sr = $null
            try {
                $enc = [System.Uri]::EscapeDataString($nodeName)
                $req = [System.Net.HttpWebRequest]::Create("$apiBase/proxies/$enc/delay?timeout=2500&url=https://www.gstatic.com/generate_204")
                $req.Method = "GET"
                $req.Proxy = $null
                $req.Timeout = 4000
                $req.ReadWriteTimeout = 4000
                $req.Headers.Add("Authorization", "Bearer $($sync.Secret)")
                $resp = $req.GetResponse()
                $sr = New-Object System.IO.StreamReader($resp.GetResponseStream(), [System.Text.Encoding]::UTF8)
                $text = $sr.ReadToEnd()
                if ($text) {
                    $res = $text | ConvertFrom-Json
                    if ($res -and $res.delay -gt 0) { return [int]$res.delay }
                }
            } catch {} finally {
                if ($sr) { try { $sr.Close() } catch {} }
                if ($resp) { try { $resp.Close() } catch {} }
            }
            return 0
        }

        function Measure-NodeSpeedMBs([string]$probeUrl) {
            $resp = $null
            $stream = $null
            $sw = [System.Diagnostics.Stopwatch]::StartNew()
            try {
                $req = [System.Net.HttpWebRequest]::Create($probeUrl)
                $req.Proxy = $probeProxy
                $req.Timeout = 4500
                $req.ReadWriteTimeout = 4500
                $req.AllowAutoRedirect = $true
                $req.UserAgent = "Mozilla/5.0"
                $resp = $req.GetResponse()
                $stream = $resp.GetResponseStream()
                $buf = New-Object byte[] 65536
                $total = 0L
                $sw.Restart()
                while (-not $sync.Stop -and $sw.Elapsed.TotalSeconds -lt 4.5) {
                    $read = $stream.Read($buf, 0, $buf.Length)
                    if ($read -le 0) { break }
                    $total += $read
                    if ($total -ge 4194304) { break }
                }
                $sw.Stop()
                $sec = $sw.Elapsed.TotalSeconds
                if ($total -ge 131072 -and $sec -ge 0.25) {
                    return [Math]::Round(($total / 1048576.0) / $sec, 2)
                }
            } catch {} finally {
                if ($stream) { try { $stream.Close() } catch {} }
                if ($resp)   { try { $resp.Close() } catch {} }
            }
            return 0.0
        }

        $testUrl = "https://speed.cloudflare.com/__down?bytes=4000000"
        $hasActiveSpeed = $false

        while (-not $sync.Stop) {
            $sync.Checked = 0
            for ($i = 0; $i -lt $nodes.Count; $i++) {
                if ($sync.Stop) { break }
                $node = $nodes[$i]
                $sync.CurrentNode = $node
                $sync.Checked = ($i + 1)

                $delay = Test-NodeDelay $node
                if ($delay -le 0) {
                    if ($node -eq $sync.ActiveNode -and $bestBackupNode -and $bestBackupNode -ne $node) {
                        if (Set-GroupNode "YT_ACTIVE" $bestBackupNode) {
                            $old = $sync.ActiveNode
                            $sync.ActiveNode = $bestBackupNode
                            $sync.ActiveMBs = $bestBackupMBs
                            $sync.Switches = ($sync.Switches + 1)
                            $sync.Events.Enqueue("[⇄] Активный узел '$old' отвалился -> переключение на '$bestBackupNode' ($bestBackupMBs МБ/с)")
                        }
                    }
                    continue
                }

                if (-not (Set-GroupNode "YT_PROBE" $node)) { continue }
                $spd = Measure-NodeSpeedMBs $testUrl
                if ($sync.Stop) { break }
                if ($spd -le 0) { continue }

                if ($spd -gt $bestBackupMBs) {
                    $bestBackupNode = $node
                    $bestBackupMBs = $spd
                }

                if ($node -eq $sync.ActiveNode) {
                    $sync.ActiveMBs = $spd
                    $hasActiveSpeed = $true
                    continue
                }

                if (-not $hasActiveSpeed) {
                    $sync.ActiveMBs = $spd
                    $hasActiveSpeed = $true
                    if (Set-GroupNode "YT_ACTIVE" $node) {
                        $old = $sync.ActiveNode
                        $sync.ActiveNode = $node
                        $sync.Switches = ($sync.Switches + 1)
                        $sync.Events.Enqueue("[⇄] Выбран первый замер: '$old' -> '$node' ($spd МБ/с)")
                    }
                    continue
                }

                if ($spd -ge ($sync.ActiveMBs + $step)) {
                    $diff = [Math]::Round($spd - $sync.ActiveMBs, 1)
                    if (Set-GroupNode "YT_ACTIVE" $node) {
                        $old = $sync.ActiveNode
                        $oldSpd = $sync.ActiveMBs
                        $sync.ActiveNode = $node
                        $sync.ActiveMBs = $spd
                        $sync.Switches = ($sync.Switches + 1)
                        $sync.Events.Enqueue("[⇄] Быстрее на +$diff МБ/с: '$old' ($oldSpd МБ/с) -> '$node' ($spd МБ/с)")
                    }
                }
            }
            $sync.Round = ($sync.Round + 1)
            $sync.CurrentNode = ""
            for ($w = 0; $w -lt 20 -and -not $sync.Stop; $w++) { Start-Sleep -Milliseconds 150 }
        }
    }).AddArgument($sync)

    $handle = $null
    if ($bgSearch) {
        $handle = $ps.BeginInvoke()
    }
    return [PSCustomObject]@{
        ProxyUrl   = "http://127.0.0.1:$activePort"
        ActivePort = $activePort
        ProbePort  = $probePort
        ApiPort    = $apiPort
        Process    = $proc
        ConfigFile = $cfgFile
        OutLog     = $outLog
        ErrLog     = $errLog
        Sync       = $sync
        PowerShell = $ps
        Runspace   = $rs
        Handle     = $handle
    }
}

function Switch-MihomoNextNode($session, [string[]]$skipNodes = @()) {
    if (-not $session -or -not $session.Sync) { return $null }
    $sy = $session.Sync
    $nodes = @($sy.Nodes)
    if ($nodes.Count -le 1) { return $null }
    $apiBase = [string]$sy.ApiBase
    $secret  = [string]$sy.Secret
    $skipSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
    foreach ($sn in $skipNodes) { if ($sn) { [void]$skipSet.Add([string]$sn) } }
    if ($sy.ActiveNode) { [void]$skipSet.Add([string]$sy.ActiveNode) }

    $candidates = @($nodes | Where-Object { -not $skipSet.Contains([string]$_) })
    if ($candidates.Count -eq 0) { return $null }

    $maxCheck = [Math]::Min($candidates.Count, 25)
    for ($i = 0; $i -lt $maxCheck; $i++) {
        $cand = [string]$candidates[$i]
        $enc = [System.Uri]::EscapeDataString($cand)
        try {
            $d = Invoke-MihomoApi $apiBase $secret "GET" "/proxies/$enc/delay?timeout=2500&url=https://www.gstatic.com/generate_204" $null 4
            if ($d -and $d.delay -gt 0) {
                Invoke-MihomoApi $apiBase $secret "PUT" "/proxies/YT_ACTIVE" @{ name = $cand } 4 | Out-Null
                $sy.ActiveNode = $cand
                $sy.ActiveAlive = $true
                $sy.ActiveMBs = 0.0
                $sy.Switches = ($sy.Switches + 1)
                return $cand
            }
        } catch {}
    }
    return $null
}

function Stop-MihomoAutoProxy($session) {
    if (-not $session) { return }
    try { $session.Sync.Stop = $true } catch {}
    try {
        if ($session.PowerShell) {
            try { $session.PowerShell.Stop() } catch {}
            $session.PowerShell.Dispose()
        }
    } catch {}
    try {
        if ($session.Runspace) {
            $session.Runspace.Close()
            $session.Runspace.Dispose()
        }
    } catch {}
    try {
        if ($session.Process -and -not $session.Process.HasExited) {
            $session.Process.Kill()
            $session.Process.WaitForExit(2000) | Out-Null
        }
    } catch {}
    foreach ($tmpF in @($session.ConfigFile, $session.OutLog, $session.ErrLog)) {
        try {
            if ($tmpF -and (Test-Path -LiteralPath $tmpF)) {
                Remove-Item -LiteralPath $tmpF -Force -ErrorAction SilentlyContinue
            }
        } catch {}
    }
}

function Select-ProxyConfig([string]$currentProxy, [string]$currentSubUrl = "", [double]$currentStep = 3.0, [bool]$currentBgSearch = $true) {
    $detected = @(Find-LocalProxies)
    Write-Host "`nПрокси для yt-dlp:" -ForegroundColor White
    Write-Host "  [1] Без прокси (напрямую)"
    $nextIdx = 2
    $map = @{}
    foreach ($p in $detected) {
        Write-Ok "  [$nextIdx] Запущенный локальный прокси: $($p.Label) -> $($p.Url)"
        $map["$nextIdx"] = $p.Url
        $nextIdx++
    }
    $bgStateTxt = if ($currentBgSearch) { "ВКЛ" } else { "ВЫКЛ" }
    Write-Ok   "  [S] Автоподбор из подписки Clash/Mihomo (.yaml / URL) (шаг +$currentStep МБ/с, фон: $bgStateTxt)"
    Write-Host "  [M] Ввести свой прокси вручную (http://... или socks5://...)"
    $defaultHint = if ($currentSubUrl) { "Enter = оставить подписку" } elseif ($currentProxy) { "Enter = оставить $currentProxy" } else { "Enter = 1" }
    $choice = Read-Host "Ваш выбор [$defaultHint]"
    if ([string]::IsNullOrWhiteSpace($choice)) {
        if ($currentSubUrl) { return @{ Mode = "mihomo_sub"; ProxyUrl = ""; SubUrl = $currentSubUrl; SwitchStep = $currentStep; BgSearch = $currentBgSearch } }
        if ($currentProxy)  { return @{ Mode = "local"; ProxyUrl = $currentProxy; SubUrl = ""; SwitchStep = $currentStep; BgSearch = $currentBgSearch } }
        return @{ Mode = ""; ProxyUrl = ""; SubUrl = ""; SwitchStep = $currentStep; BgSearch = $currentBgSearch }
    }
    if ($choice -eq "1") {
        return @{ Mode = ""; ProxyUrl = ""; SubUrl = ""; SwitchStep = $currentStep; BgSearch = $currentBgSearch }
    }
    if ($map.ContainsKey($choice)) {
        Write-Ok "Использую прокси: $($map[$choice])"
        return @{ Mode = "local"; ProxyUrl = $map[$choice]; SubUrl = ""; SwitchStep = $currentStep; BgSearch = $currentBgSearch }
    }
    if ($choice -match '^(s|S|ы|Ы)$') {
        $subHint = if ($currentSubUrl) { " [Enter = оставить $currentSubUrl]" } else { " (URL или путь к clash_final.yaml)" }
        $subInput = Read-Host "Ссылка или путь к подписке Clash/Mihomo$subHint"
        $subUrl = if ([string]::IsNullOrWhiteSpace($subInput)) { $currentSubUrl } else { $subInput.Trim().Trim('"') }
        if ([string]::IsNullOrWhiteSpace($subUrl)) {
            Write-Warn "Подписка не указана — продолжаю без прокси."
            return @{ Mode = ""; ProxyUrl = ""; SubUrl = ""; SwitchStep = $currentStep; BgSearch = $currentBgSearch }
        }
        $stepIn = Read-Host "Шаг переключения на более быстрый сервер, МБ/с [Enter = $currentStep]"
        $stepVal = $currentStep
        if (-not [string]::IsNullOrWhiteSpace($stepIn)) {
            $norm = $stepIn.Trim().Replace(',', '.')
            $tmp = 0.0
            if ([double]::TryParse($norm, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$tmp) -and $tmp -gt 0) {
                $stepVal = $tmp
            }
        }
        $bgDef = if ($currentBgSearch) { "Y" } else { "N" }
        $bgIn = Read-Host "Фоновый поиск самого быстрого сервера по кругу? (Y/N) [Enter = $bgDef]"
        $bgVal = $currentBgSearch
        if ($bgIn -match '^(y|Y|д|Д|yes|да)$') { $bgVal = $true }
        elseif ($bgIn -match '^(n|N|н|Н|no|нет)$') { $bgVal = $false }
        Write-Warn "  [Безопасность] При автоподборе узлов из подписки cookies.txt будут отключены автоматически."
        return @{ Mode = "mihomo_sub"; ProxyUrl = ""; SubUrl = $subUrl; SwitchStep = $stepVal; BgSearch = $bgVal }
    }
    if ($choice -match '^(m|M|ь|Ь)$') {
        $manual = Read-Host "Введите адрес прокси (например, http://127.0.0.1:7890 или socks5://127.0.0.1:10808)"
        $m = $manual.Trim()
        if ($m) { return @{ Mode = "local"; ProxyUrl = $m; SubUrl = ""; SwitchStep = $currentStep; BgSearch = $currentBgSearch } }
        return @{ Mode = ""; ProxyUrl = ""; SubUrl = ""; SwitchStep = $currentStep; BgSearch = $currentBgSearch }
    }
    if ($currentSubUrl) { return @{ Mode = "mihomo_sub"; ProxyUrl = ""; SubUrl = $currentSubUrl; SwitchStep = $currentStep; BgSearch = $currentBgSearch } }
    if ($currentProxy)  { return @{ Mode = "local"; ProxyUrl = $currentProxy; SubUrl = ""; SwitchStep = $currentStep; BgSearch = $currentBgSearch } }
    return @{ Mode = ""; ProxyUrl = ""; SubUrl = ""; SwitchStep = $currentStep; BgSearch = $currentBgSearch }
}

function Select-DownloadFolder([string]$defaultPath) {
    Write-Info "`nОткрываю окно выбора папки (если нажать Отмена — можно ввести путь вручную)..."
    try {
        Add-Type -AssemblyName System.Windows.Forms | Out-Null
        $form = New-Object System.Windows.Forms.Form
        $form.TopMost = $true
        $form.StartPosition = 'CenterScreen'
        $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
        $dialog.Description = "Выберите папку для сохранения видео"
        $dialog.SelectedPath = if (Test-Path -LiteralPath $defaultPath) { $defaultPath } else { [Environment]::GetFolderPath('UserProfile') }
        $dialog.ShowNewFolderButton = $true
        $result = $dialog.ShowDialog($form)
        $selected = $dialog.SelectedPath
        $form.Dispose()
        if ($result -eq [System.Windows.Forms.DialogResult]::OK -and -not [string]::IsNullOrWhiteSpace($selected)) {
            return $selected
        }
    } catch {}

    $manual = Read-Host "Введите путь к папке [Enter = $defaultPath]"
    if ([string]::IsNullOrWhiteSpace($manual)) { return $defaultPath }
    return $manual.Trim('"')
}

function Format-WinArg([string]$a) {
    if ([string]::IsNullOrEmpty($a)) { return '""' }
    if ($a -notmatch '[\s"]') { return $a }
    $escaped = $a -replace '(\\*)"', '$1$1\"'
    $escaped = $escaped -replace '(\\+)$', '$1$1'
    return '"' + $escaped + '"'
}

function Test-FfmpegEncoder([string]$ffmpegPath, [string[]]$codecArgs) {
    $allArgs = @(@("-hide_banner", "-loglevel", "error", "-f", "lavfi", "-i", "color=c=black:s=256x256:r=30:d=0.25", "-frames:v", "6") + $codecArgs + @("-f", "null", "-") | Where-Object { -not [string]::IsNullOrEmpty($_) })
    $argLine = ($allArgs | ForEach-Object { Format-WinArg $_ }) -join ' '
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $ffmpegPath
    $psi.Arguments = $argLine
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $proc = $null
    try {
        $proc = [System.Diagnostics.Process]::Start($psi)
        $outTask = $proc.StandardOutput.ReadToEndAsync()
        $errTask = $proc.StandardError.ReadToEndAsync()
        if (-not $proc.WaitForExit(8000)) {
            try { $proc.Kill() } catch {}
            return $false
        }
        [void]$outTask.GetAwaiter().GetResult()
        [void]$errTask.GetAwaiter().GetResult()
        return ($proc.ExitCode -eq 0)
    } catch {
        return $false
    } finally {
        if ($proc) { $proc.Dispose() }
    }
}

function Get-CpuCodecArgs([string]$preset, [int]$threads = 0) {
    $thVal = if ($threads -gt 0) { [string]$threads } else { "0" }
    switch ($preset) {
        "superfast" { return @("-c:v", "libx264", "-preset", "superfast", "-crf", "22", "-threads", $thVal, "-pix_fmt", "yuv420p") }
        "fast"      { return @("-c:v", "libx264", "-preset", "fast",      "-crf", "20", "-threads", $thVal, "-pix_fmt", "yuv420p") }
        default     { return @("-c:v", "libx264", "-preset", "veryfast",  "-crf", "21", "-threads", $thVal, "-pix_fmt", "yuv420p") }
    }
}

function Get-HardwareProfile([string]$ffmpegPath) {
    Write-Host "`nПроверка возможностей ноутбука (ускорение конвертации):" -ForegroundColor White
    $cpuName = "Неизвестный CPU"
    $threads = [Environment]::ProcessorCount
    try {
        $cpuObj = Get-CimInstance Win32_Processor -ErrorAction Stop | Select-Object -First 1
        if ($cpuObj -and $cpuObj.Name) { $cpuName = $cpuObj.Name.Trim() -replace '\s+', ' ' }
        if ($cpuObj -and $cpuObj.NumberOfLogicalProcessors) { $threads = [int]$cpuObj.NumberOfLogicalProcessors }
    } catch {}

    $gpus = @()
    try {
        $gpus = @(Get-CimInstance Win32_VideoController -ErrorAction Stop | ForEach-Object { $_.Name } | Where-Object { $_ } | Select-Object -Unique)
    } catch {}

    Write-Host "  CPU: $cpuName ($threads потоков)" -ForegroundColor Gray
    if ($gpus.Count -gt 0) {
        Write-Host "  GPU: $($gpus -join ' / ')" -ForegroundColor Gray
    }

    $encoders = @{}
    $availableHw = New-Object System.Collections.Generic.List[object]

    $nvencCandidates = @(
        @{ Variant = "p4_vbr";   Args = @("-c:v", "h264_nvenc", "-preset", "p4", "-rc", "vbr", "-cq", "26", "-b:v", "3500k", "-maxrate", "4700k", "-bufsize", "4700k", "-pix_fmt", "yuv420p") },
        @{ Variant = "fast_vbr"; Args = @("-c:v", "h264_nvenc", "-preset", "fast", "-cq", "26", "-b:v", "3500k", "-maxrate", "4700k", "-bufsize", "4700k", "-pix_fmt", "yuv420p") }
    )
    $nvencPick = $null
    foreach ($cand in $nvencCandidates) {
        if (Test-FfmpegEncoder $ffmpegPath $cand.Args) { $nvencPick = $cand; break }
    }
    if ($nvencPick) {
        $info = [PSCustomObject]@{ Mode = "nvenc"; Codec = "h264_nvenc"; Label = "GPU NVIDIA NVENC"; Args = $nvencPick.Args; Variant = $nvencPick.Variant; Hint = "в 5–12x быстрее CPU" }
        $encoders["nvenc"] = $info
        $availableHw.Add($info)
        Write-Ok "  [OK]  h264_nvenc (NVIDIA NVENC) — $($info.Hint)"
    } else {
        Write-Host "  [—]   h264_nvenc (NVIDIA NVENC) — недоступен" -ForegroundColor DarkGray
    }

    $qsvCandidates = @(
        @{ Variant = "vbr_preset"; Args = @("-c:v", "h264_qsv", "-preset", "veryfast", "-b:v", "3500k", "-maxrate", "4700k", "-bufsize", "4700k", "-pix_fmt", "nv12") },
        @{ Variant = "vbr_basic";  Args = @("-c:v", "h264_qsv", "-b:v", "3500k", "-maxrate", "4700k", "-bufsize", "4700k", "-pix_fmt", "nv12") }
    )
    $qsvPick = $null
    foreach ($cand in $qsvCandidates) {
        if (Test-FfmpegEncoder $ffmpegPath $cand.Args) { $qsvPick = $cand; break }
    }
    if ($qsvPick) {
        $info = [PSCustomObject]@{ Mode = "qsv"; Codec = "h264_qsv"; Label = "GPU Intel QuickSync"; Args = $qsvPick.Args; Variant = $qsvPick.Variant; Hint = "в 4–8x быстрее CPU" }
        $encoders["qsv"] = $info
        $availableHw.Add($info)
        Write-Ok "  [OK]  h264_qsv   (Intel QuickSync) — $($info.Hint)"
    } else {
        Write-Host "  [—]   h264_qsv   (Intel QuickSync) — недоступен" -ForegroundColor DarkGray
    }

    $amfCandidates = @(
        @{ Variant = "qvbr_bf2";      Args = @("-c:v", "h264_amf", "-profile:v", "high", "-level:v", "4.0", "-quality", "balanced", "-rc", "qvbr", "-qvbr_quality_level", "23", "-bf", "2", "-b:v", "3500k", "-maxrate", "4725k", "-bufsize", "7000k", "-preanalysis", "0", "-pix_fmt", "nv12") },
        @{ Variant = "qvbr";          Args = @("-c:v", "h264_amf", "-profile:v", "high", "-level:v", "4.0", "-quality", "balanced", "-rc", "qvbr", "-qvbr_quality_level", "23", "-b:v", "3500k", "-maxrate", "4725k", "-bufsize", "7000k", "-preanalysis", "0", "-pix_fmt", "nv12") },
        @{ Variant = "vbr_peak_safe"; Args = @("-c:v", "h264_amf", "-profile:v", "high", "-level:v", "4.0", "-rc", "vbr_peak", "-quality", "balanced", "-b:v", "3500k", "-maxrate", "4725k", "-bufsize", "7000k", "-preanalysis", "0", "-pix_fmt", "nv12") },
        @{ Variant = "vbr_peak";      Args = @("-c:v", "h264_amf", "-profile:v", "high", "-level:v", "4.0", "-rc", "vbr_peak", "-quality", "balanced", "-b:v", "3500k", "-maxrate", "4725k", "-bufsize", "7000k", "-pix_fmt", "nv12") },
        @{ Variant = "b_only";        Args = @("-c:v", "h264_amf", "-quality", "balanced", "-b:v", "3500k", "-pix_fmt", "nv12") }
    )
    $amfPick = $null
    foreach ($cand in $amfCandidates) {
        if (Test-FfmpegEncoder $ffmpegPath $cand.Args) { $amfPick = $cand; break }
    }
    if ($amfPick) {
        $amfTag = switch ($amfPick.Variant) {
            "qvbr_bf2"      { "QVBR + B-frames" }
            "qvbr"          { "QVBR" }
            "vbr_peak_safe" { "VBR Peak safe" }
            "vbr_peak"      { "VBR Peak" }
            default         { "базовый" }
        }
        $info = [PSCustomObject]@{ Mode = "amf"; Codec = "h264_amf"; Label = "GPU AMD AMF ($amfTag)"; Args = $amfPick.Args; Variant = $amfPick.Variant; Hint = "в 3–7x быстрее CPU" }
        $encoders["amf"] = $info
        $availableHw.Add($info)
        Write-Ok "  [OK]  h264_amf   (AMD AMF, $amfTag) — $($info.Hint)"
    } else {
        Write-Host "  [—]   h264_amf   (AMD AMF) — недоступен" -ForegroundColor DarkGray
    }

    $vceEncPath = ""
    foreach ($candPath in @((Join-Path $toolsDir "VCEEncC64.exe"), (Join-Path $scriptDir "VCEEncC64.exe"))) {
        if ($candPath -and (Test-Path -LiteralPath $candPath)) { $vceEncPath = $candPath; break }
    }
    if (-not $vceEncPath) {
        $vceCmd = Get-Command VCEEncC64.exe -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($vceCmd) { $vceEncPath = $vceCmd.Source }
    }
    $hasAmdGpu = ($amfPick -ne $null) -or (@($gpus | Where-Object { $_ -match 'AMD|Radeon' }).Count -gt 0)
    if ($vceEncPath) {
        Write-Ok "  [OK]  VCEEncC64  — обнаружен (опциональный инструмент: $vceEncPath)"
    } elseif ($hasAmdGpu) {
        Write-Host "  [—]   VCEEncC64  — не найден (опционально, rigaya/VCEEnc)" -ForegroundColor DarkGray
    }

    $cpuInfo = [PSCustomObject]@{ Mode = "cpu"; Codec = "libx264"; Label = "CPU libx264"; Args = (Get-CpuCodecArgs "veryfast"); Variant = "crf"; Hint = "универсально (все ядра)" }
    $encoders["cpu"] = $cpuInfo

    $best = if ($availableHw.Count -gt 0) { $availableHw[0] } else { $cpuInfo }
    return [PSCustomObject]@{
        CpuName     = $cpuName
        Threads     = $threads
        Gpus        = $gpus
        AvailableHw = $availableHw
        Encoders    = $encoders
        Best        = $best
        VceEncPath  = $vceEncPath
    }
}

function Resolve-EncoderChoice($s, $hw) {
    $mode = if ($s.EncoderMode) { $s.EncoderMode } else { "auto" }
    $preset = if ($s.CpuPreset) { $s.CpuPreset } else { "veryfast" }
    if ($mode -eq "auto") {
        $chosen = $hw.Best
        if ($chosen.Mode -eq "cpu") {
            return [PSCustomObject]@{ Mode = "cpu"; Codec = "libx264"; Label = "CPU libx264 ($preset) [авто]"; Args = (Get-CpuCodecArgs $preset); Variant = "crf"; IsHw = $false; CpuPreset = $preset }
        }
        return [PSCustomObject]@{ Mode = $chosen.Mode; Codec = $chosen.Codec; Label = "$($chosen.Label) ($($chosen.Codec)) [авто]"; Args = $chosen.Args; Variant = $chosen.Variant; IsHw = $true; CpuPreset = $preset }
    }
    if ($mode -ne "cpu" -and $hw.Encoders.ContainsKey($mode)) {
        $chosen = $hw.Encoders[$mode]
        return [PSCustomObject]@{ Mode = $chosen.Mode; Codec = $chosen.Codec; Label = "$($chosen.Label) ($($chosen.Codec))"; Args = $chosen.Args; Variant = $chosen.Variant; IsHw = $true; CpuPreset = $preset }
    }
    $fallbackNote = if ($mode -ne "cpu") { " [резерв, $mode недоступен]" } else { "" }
    return [PSCustomObject]@{ Mode = "cpu"; Codec = "libx264"; Label = "CPU libx264 ($preset)$fallbackNote"; Args = (Get-CpuCodecArgs $preset); Variant = "crf"; IsHw = $false; CpuPreset = $preset }
}

function Load-Settings {
    if (-not (Test-Path -LiteralPath $configPath)) { return $null }
    try {
        $raw = [System.IO.File]::ReadAllText($configPath, [System.Text.Encoding]::UTF8)
        $obj = $raw | ConvertFrom-Json
        if (-not $obj -or [string]::IsNullOrWhiteSpace($obj.OutDir)) { return $null }
        $encMode = if ($obj.PSObject.Properties['EncoderMode'] -and $obj.EncoderMode) {
            [string]$obj.EncoderMode
        } elseif ($obj.PSObject.Properties['UseNvenc'] -and [bool]$obj.UseNvenc) {
            "nvenc"
        } else {
            "cpu"
        }
        $cpuPreset = if ($obj.PSObject.Properties['CpuPreset'] -and $obj.CpuPreset) {
            [string]$obj.CpuPreset
        } else {
            "fast"
        }
        $gentleMode = if ($obj.PSObject.Properties['GentleMode'] -and $obj.GentleMode) {
            $rawGm = [string]$obj.GentleMode
            if ($rawGm -eq "auto") { "ask" } else { $rawGm }
        } else {
            ""
        }
        $lowPower = if ($obj.PSObject.Properties['LowPowerConvert']) {
            [bool]$obj.LowPowerConvert
        } else {
            $true
        }
        $subUrl = if ($obj.PSObject.Properties['SubUrl'] -and $obj.SubUrl) { [string]$obj.SubUrl } else { "" }
        $proxyUrl = if ($obj.PSObject.Properties['ProxyUrl'] -and $obj.ProxyUrl) { [string]$obj.ProxyUrl } else { "" }
        $proxyMode = if ($obj.PSObject.Properties['ProxyMode'] -and $obj.ProxyMode) {
            [string]$obj.ProxyMode
        } elseif ($subUrl) {
            "mihomo_sub"
        } elseif ($proxyUrl) {
            "local"
        } else {
            ""
        }
        $switchStep = if ($obj.PSObject.Properties['ProxySwitchStep'] -and [double]$obj.ProxySwitchStep -gt 0) {
            [double]$obj.ProxySwitchStep
        } else {
            3.0
        }
        $autoMihomo = if ($obj.PSObject.Properties['AutoMihomoLifecycle']) {
            [bool]$obj.AutoMihomoLifecycle
        } else {
            $true
        }
        $skipMihomoOnVpn = if ($obj.PSObject.Properties['SkipMihomoOnVpn']) {
            [bool]$obj.SkipMihomoOnVpn
        } else {
            $true
        }
        $loopMode = if ($obj.PSObject.Properties['LoopMode'] -and $obj.LoopMode) {
            [string]$obj.LoopMode
        } else {
            "off"
        }
        if ($loopMode -notin @("off", "before_ask", "after_ask", "before_auto", "after_auto")) {
            $loopMode = "off"
        }
        $activeProfile = if ($obj.PSObject.Properties['ActiveProfile'] -and $obj.ActiveProfile) {
            [string]$obj.ActiveProfile
        } else {
            "standard"
        }
        $customProfiles = @()
        if ($obj.PSObject.Properties['CustomProfiles'] -and $obj.CustomProfiles) {
            $customProfiles = @($obj.CustomProfiles)
        }
        $legacyTvMaxGB = 3.9
        if ($obj.PSObject.Properties['LegacyTvMaxGB']) {
            $parsedMax = 3.9
            if ([double]::TryParse(([string]$obj.LegacyTvMaxGB).Replace(',', '.'), [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$parsedMax) -and $parsedMax -ge 0) {
                $legacyTvMaxGB = $parsedMax
            }
        }
        $legacyTvContainer = "mkv"
        if ($obj.PSObject.Properties['LegacyTvContainer'] -and ([string]$obj.LegacyTvContainer -in @('mkv', 'mp4'))) {
            $legacyTvContainer = [string]$obj.LegacyTvContainer
        }
        $profileOverrides = $null
        if ($obj.PSObject.Properties['ProfileOverrides'] -and $obj.ProfileOverrides) {
            $profileOverrides = $obj.ProfileOverrides
        }
        $useArchive     = if ($obj.PSObject.Properties['UseArchive']) { [bool]$obj.UseArchive } else { $false }
        $archiveFile    = if ($obj.PSObject.Properties['ArchiveFile'] -and $obj.ArchiveFile) { [string]$obj.ArchiveFile } else { $defaultArchivePath }
        $sponsorMode    = if ($obj.PSObject.Properties['SponsorBlockMode'] -and ([string]$obj.SponsorBlockMode -in @('off','remove','mark'))) { [string]$obj.SponsorBlockMode } else { "off" }
        $embedSubs      = if ($obj.PSObject.Properties['EmbedSubs']) { [bool]$obj.EmbedSubs } else { $false }
        $subLangs       = if ($obj.PSObject.Properties['SubLangs'] -and $obj.SubLangs) { [string]$obj.SubLangs } else { "ru,en" }
        $embedThumbnail = if ($obj.PSObject.Properties['EmbedThumbnail']) { [bool]$obj.EmbedThumbnail } else { $false }
        $embedMetadata  = if ($obj.PSObject.Properties['EmbedMetadata']) { [bool]$obj.EmbedMetadata } else { $true }
        $customArgs     = if ($obj.PSObject.Properties['CustomArgs'] -and $obj.CustomArgs) { [string]$obj.CustomArgs } else { "" }
        $bgProxySearch  = if ($obj.PSObject.Properties['BgProxySearch']) { [bool]$obj.BgProxySearch } else { $true }
        $linkActionMode = if ($obj.PSObject.Properties['LinkActionMode'] -and ([string]$obj.LinkActionMode -in @('auto', 'prompt'))) { [string]$obj.LinkActionMode } else { "auto" }
        $subTpl         = if ($obj.PSObject.Properties['SubfolderTemplate']) { [string]$obj.SubfolderTemplate } else { "{channel}" }
        $fileTpl        = if ($obj.PSObject.Properties['FilenameTemplate'] -and $obj.FilenameTemplate) { [string]$obj.FilenameTemplate } else { "{date} - {title}" }
        $cleanTitle     = if ($obj.PSObject.Properties['CleanTitle']) { [bool]$obj.CleanTitle } else { $true }
        return [PSCustomObject]@{
            TargetHeight      = [int]$obj.TargetHeight
            QualityLabel      = [string]$obj.QualityLabel
            TvMode            = [bool]$obj.TvMode
            GentleMode        = $gentleMode
            LowPowerConvert   = $lowPower
            UseNvenc          = ($encMode -eq "nvenc")
            EncoderMode       = $encMode
            CpuPreset         = $cpuPreset
            Fragments         = [Math]::Max(1, [Math]::Min(16, [int]$obj.Fragments))
            MaxParallel       = [int]$obj.MaxParallel
            OutDir            = [string]$obj.OutDir
            CookieMode        = [string]$obj.CookieMode
            CookieFile        = [string]$obj.CookieFile
            CookieBrowser     = [string]$obj.CookieBrowser
            ProxyMode         = $proxyMode
            ProxyUrl          = $proxyUrl
            SubUrl            = $subUrl
            ProxySwitchStep   = $switchStep
            BgProxySearch     = [bool]$bgProxySearch
            LoopMode          = $loopMode
            ActiveProfile     = $activeProfile
            CustomProfiles    = $customProfiles
            LegacyTvMaxGB     = [double]$legacyTvMaxGB
            LegacyTvContainer = [string]$legacyTvContainer
            ProfileOverrides  = $profileOverrides
            UseArchive        = [bool]$useArchive
            ArchiveFile       = [string]$archiveFile
            SponsorBlockMode  = [string]$sponsorMode
            EmbedSubs         = [bool]$embedSubs
            SubLangs          = [string]$subLangs
            EmbedThumbnail    = [bool]$embedThumbnail
            EmbedMetadata     = [bool]$embedMetadata
            CustomArgs        = [string]$customArgs
            AutoMihomoLifecycle = [bool]$autoMihomo
            SkipMihomoOnVpn   = [bool]$skipMihomoOnVpn
            LinkActionMode    = [string]$linkActionMode
            SubfolderTemplate = [string]$subTpl
            FilenameTemplate  = [string]$fileTpl
            CleanTitle        = [bool]$cleanTitle
        }
    } catch {
        return $null
    }
}

function Save-Settings($s) {
    try {
        $json = $s | ConvertTo-Json -Depth 6
        [System.IO.File]::WriteAllText($configPath, $json, (New-Object System.Text.UTF8Encoding -ArgumentList @($false)))
        Write-Ok "`nНастройки сохранены в $configPath"
    } catch {
        Write-Warn "Не удалось сохранить настройки: $($_.Exception.Message)"
    }
}

function Get-GentleModeLabel([string]$gm) {
    switch ($gm) {
        "convert" { return "Обычный (всегда добиваться цели, при нужде конвертировать)" }
        default   { return "Бережный (спрашивать подтверждение, если нет точного потока 30fps)" }
    }
}

function Get-LoopModeLabel([string]$lm) {
    switch ($lm) {
        "before_ask"  { return "ДО конвертации (спрашивать; экономит время конвертации)" }
        "after_ask"   { return "ПОСЛЕ конвертации (спрашивать; сначала всё скачается и конвертируется)" }
        "before_auto" { return "ДО конвертации (АВТО при строгом цикле >=88%)" }
        "after_auto"  { return "ПОСЛЕ конвертации (АВТО при строгом цикле >=88%, полный файл сохраняется)" }
        default       { return "Выключено (вручную через [D])" }
    }
}

function Get-ConvertPolicyLabel([string]$policy) {
    switch ($policy) {
        "never"  { return "БЕЗ конвертации (копия)" }
        "always" { return "ВСЕГДА конвертировать" }
        default  { return "ПО УСЛОВИЮ (если нет подходящего)" }
    }
}

function Get-BuiltInProfiles {
    return @(
        [PSCustomObject]@{
            Id              = "yt_max"
            Name            = "YouTube Макс (оригинал)"
            BuiltIn         = $true
            TargetHeight    = 0
            MaxFps          = 0
            RequireH264     = $false
            ConvertPolicy   = "never"
            TvMode          = $false
            EncoderMode     = "auto"
            CpuPreset       = "veryfast"
            CodecVariant    = ""
            SegFormat       = "none"
            OutputContainer = "mkv"
            MaxBitrateKbps  = 0
            MaxFileGB       = 0.0
            StrictMaxSize   = $false
            Notes           = "Максимальное доступное качество (4K/8K, VP9/AV1/H.264, 60fps, HDR), строго БЕЗ конвертации, MKV"
        },
        [PSCustomObject]@{
            Id              = "yt_phone"
            Name            = "Телефон 1080p 30fps"
            BuiltIn         = $true
            TargetHeight    = 1080
            MaxFps          = 30
            RequireH264     = $false
            ConvertPolicy   = "never"
            TvMode          = $false
            EncoderMode     = "auto"
            CpuPreset       = "veryfast"
            CodecVariant    = ""
            SegFormat       = "none"
            OutputContainer = "mp4"
            MaxBitrateKbps  = 0
            MaxFileGB       = 0.0
            StrictMaxSize   = $false
            Notes           = "Приоритет 1080p 30fps (если нет — ближайший ниже/доступный), строго БЕЗ конвертации, MP4"
        },
        [PSCustomObject]@{
            Id              = "telegram_1080"
            Name            = "Telegram 1080p 30fps (MP4)"
            BuiltIn         = $true
            TargetHeight    = 1080
            MaxFps          = 30
            RequireH264     = $true
            ConvertPolicy   = "if_needed"
            TvMode          = $true
            EncoderMode     = "auto"
            CpuPreset       = "veryfast"
            CodecVariant    = ""
            SegFormat       = "ts"
            OutputContainer = "mp4"
            MaxBitrateKbps  = 0
            MaxFileGB       = 0.0
            StrictMaxSize   = $false
            Notes           = "Приоритет MP4 H.264 1080p 30fps; если есть только ниже — копирует ниже; если нет MP4 — конвертирует"
        },
        [PSCustomObject]@{
            Id              = "legacy_tv_x264"
            Name            = "Мой ТВ (PS50C490 — MKV, 3ч18м)"
            BuiltIn         = $true
            TargetHeight    = 1080
            MaxFps          = 30
            RequireH264     = $true
            ConvertPolicy   = "if_needed"
            TvMode          = $true
            EncoderMode     = "cpu"
            CpuPreset       = "veryfast"
            CodecVariant    = "tv_exact"
            SegFormat       = "mp4"
            OutputContainer = "mkv"
            MaxBitrateKbps  = 3800
            MaxFileGB       = 3.9
            StrictMaxSize   = $true
            Notes           = "Проверено 3ч18м в MKV, 1080p 30fps CFR, libx264 High@L4.0, макс 3800k, <=3.9 ГБ"
        },
        [PSCustomObject]@{
            Id              = "standard"
            Name            = "Универсальный ТВ / ПК (MP4)"
            BuiltIn         = $true
            TargetHeight    = 0
            MaxFps          = 30
            RequireH264     = $true
            ConvertPolicy   = "if_needed"
            TvMode          = $true
            EncoderMode     = "auto"
            CpuPreset       = "veryfast"
            CodecVariant    = ""
            SegFormat       = "ts"
            OutputContainer = "mp4"
            MaxBitrateKbps  = 0
            MaxFileGB       = 0.0
            StrictMaxSize   = $false
            Notes           = "Быстрый GPU (AMF/NVENC/QSV) или авто, сегменты .ts, MP4 (movie_timescale=1000)"
        },
        [PSCustomObject]@{
            Id              = "audio_only"
            Name            = "Только аудио (Музыка / Подкаст)"
            BuiltIn         = $true
            TargetHeight    = 0
            MaxFps          = 0
            RequireH264     = $false
            ConvertPolicy   = "never"
            TvMode          = $false
            EncoderMode     = "auto"
            CpuPreset       = "veryfast"
            CodecVariant    = ""
            SegFormat       = "none"
            OutputContainer = "mp3"
            AudioOnly       = $true
            AudioFormat     = "mp3"
            MaxBitrateKbps  = 0
            MaxFileGB       = 0.0
            StrictMaxSize   = $false
            CustomArgs      = ""
            Notes           = "Извлекает только аудио (MP3/M4A) с вшитой обложкой и метаданными"
        }
    )
}

function Get-ProfileOverridesMap($cfg) {
    $map = @{}
    if ($cfg -and $cfg.PSObject.Properties['ProfileOverrides'] -and $cfg.ProfileOverrides) {
        if ($cfg.ProfileOverrides -is [System.Collections.IDictionary]) {
            foreach ($k in $cfg.ProfileOverrides.Keys) { $map[[string]$k] = $cfg.ProfileOverrides[$k] }
        } else {
            foreach ($prop in $cfg.ProfileOverrides.PSObject.Properties) {
                $map[[string]$prop.Name] = $prop.Value
            }
        }
    }
    return $map
}

function Set-ProfileOverride($cfg, [string]$profileId, [string]$field, $value) {
    $map = Get-ProfileOverridesMap $cfg
    if (-not $map.ContainsKey($profileId) -or -not $map[$profileId]) {
        $map[$profileId] = [ordered]@{}
    }
    $entry = [ordered]@{}
    if ($map[$profileId] -is [System.Collections.IDictionary]) {
        foreach ($k in $map[$profileId].Keys) { $entry[[string]$k] = $map[$profileId][$k] }
    } else {
        foreach ($p in $map[$profileId].PSObject.Properties) { $entry[[string]$p.Name] = $p.Value }
    }
    $entry[$field] = $value
    $map[$profileId] = [PSCustomObject]$entry
    $ovObj = [PSCustomObject]$map
    if (-not $cfg.PSObject.Properties['ProfileOverrides']) {
        $cfg | Add-Member -NotePropertyName ProfileOverrides -NotePropertyValue $ovObj -Force
    } else {
        $cfg.ProfileOverrides = $ovObj
    }
}

function Get-AllProfiles($cfg) {
    $list = New-Object System.Collections.Generic.List[object]
    $legMax = 3.9
    if ($cfg -and $cfg.PSObject.Properties['LegacyTvMaxGB']) {
        $legMax = [double]$cfg.LegacyTvMaxGB
    }
    $legCont = "mkv"
    if ($cfg -and $cfg.PSObject.Properties['LegacyTvContainer'] -and ([string]$cfg.LegacyTvContainer -in @('mkv', 'mp4'))) {
        $legCont = [string]$cfg.LegacyTvContainer
    }
    $ovMap = Get-ProfileOverridesMap $cfg

    foreach ($bp in (Get-BuiltInProfiles)) {
        if ($bp.Id -eq "legacy_tv_x264") {
            $bp.OutputContainer = $legCont
            if ($legMax -gt 0) {
                $bp.MaxFileGB = $legMax
                $bp.StrictMaxSize = $true
            } else {
                $bp.MaxFileGB = 0.0
                $bp.StrictMaxSize = $false
            }
        }
        if ($ovMap.ContainsKey($bp.Id) -and $ovMap[$bp.Id]) {
            $ov = $ovMap[$bp.Id]
            if ($ov.PSObject.Properties['ConvertPolicy'] -and ([string]$ov.ConvertPolicy -in @('never', 'if_needed', 'always'))) {
                $bp.ConvertPolicy = [string]$ov.ConvertPolicy
                $bp.TvMode = ($bp.ConvertPolicy -ne 'never')
            }
            if ($ov.PSObject.Properties['OutputContainer'] -and ([string]$ov.OutputContainer -in @('mkv', 'mp4'))) {
                $bp.OutputContainer = [string]$ov.OutputContainer
            }
            if ($ov.PSObject.Properties['MaxFileGB']) {
                $bp.MaxFileGB = [double]$ov.MaxFileGB
                $bp.StrictMaxSize = ($bp.MaxFileGB -gt 0)
            }
            if ($ov.PSObject.Properties['AudioFormat'] -and ([string]$ov.AudioFormat -in @('mp3', 'm4a', 'opus'))) {
                $bp | Add-Member -NotePropertyName AudioFormat -NotePropertyValue ([string]$ov.AudioFormat) -Force
                if ($bp.PSObject.Properties['AudioOnly'] -and $bp.AudioOnly) { $bp.OutputContainer = [string]$ov.AudioFormat }
            }
            if ($ov.PSObject.Properties['AudioCodec'] -and ([string]$ov.AudioCodec -in @('auto', 'aac', 'ac3', 'mp3', 'opus'))) {
                $bp | Add-Member -NotePropertyName AudioCodec -NotePropertyValue ([string]$ov.AudioCodec) -Force
            }
            if ($ov.PSObject.Properties['AudioBitrate']) {
                $bp | Add-Member -NotePropertyName AudioBitrate -NotePropertyValue ([int]$ov.AudioBitrate) -Force
            }
            if ($ov.PSObject.Properties['CustomArgs']) {
                $bp | Add-Member -NotePropertyName CustomArgs -NotePropertyValue ([string]$ov.CustomArgs) -Force
            }
        }
        if (-not $bp.PSObject.Properties['AudioCodec']) { $bp | Add-Member -NotePropertyName AudioCodec -NotePropertyValue 'auto' -Force }
        if (-not $bp.PSObject.Properties['AudioBitrate']) { $bp | Add-Member -NotePropertyName AudioBitrate -NotePropertyValue 0 -Force }
        $list.Add($bp)
    }
    if ($cfg -and $cfg.CustomProfiles) {
        foreach ($cp in $cfg.CustomProfiles) {
            if ($cp -and $cp.Id -and $cp.Name) {
                if (-not $cp.PSObject.Properties['StrictMaxSize']) {
                    $cp | Add-Member -NotePropertyName StrictMaxSize -NotePropertyValue $false -Force
                }
                if (-not $cp.PSObject.Properties['OutputContainer']) {
                    $cp | Add-Member -NotePropertyName OutputContainer -NotePropertyValue "mp4" -Force
                }
                if (-not $cp.PSObject.Properties['ConvertPolicy']) {
                    $defPol = if ($cp.TvMode) { "if_needed" } else { "never" }
                    $cp | Add-Member -NotePropertyName ConvertPolicy -NotePropertyValue $defPol -Force
                }
                if (-not $cp.PSObject.Properties['MaxFps']) {
                    $defFps = if ($cp.TvMode) { 30 } else { 0 }
                    $cp | Add-Member -NotePropertyName MaxFps -NotePropertyValue $defFps -Force
                }
                if (-not $cp.PSObject.Properties['RequireH264']) {
                    $cp | Add-Member -NotePropertyName RequireH264 -NotePropertyValue ([bool]$cp.TvMode) -Force
                }
                if (-not $cp.PSObject.Properties['AudioCodec']) {
                    $cp | Add-Member -NotePropertyName AudioCodec -NotePropertyValue 'auto' -Force
                }
                if (-not $cp.PSObject.Properties['AudioBitrate']) {
                    $cp | Add-Member -NotePropertyName AudioBitrate -NotePropertyValue 0 -Force
                }
                $list.Add($cp)
            }
        }
    }
    return $list
}

function Get-AudioBitratesForCodec([string]$codec) {
    switch ($codec.ToLower()) {
        'aac'  { return @(0, 96, 128, 160, 192, 256, 320) }
        'ac3'  { return @(0, 128, 192, 256, 384, 448, 640) }
        'mp3'  { return @(0, 128, 160, 192, 256, 320) }
        'opus' { return @(0, 64, 96, 128, 160, 192, 256) }
        default { return @(0) }
    }
}

function Format-AudioSpecLabel([string]$codec, [int]$bitrate) {
    $c = if ($codec) { $codec.ToLower() } else { 'auto' }
    if ($c -eq 'auto') { return 'аудио: авто' }
    if ($bitrate -gt 0) { return "$($c.ToUpper()) ${bitrate}k" }
    return "$($c.ToUpper()) авто"
}

function Read-AudioCodecAndBitrate([string]$curCodec = 'auto', [int]$curBitrate = 0) {
    Write-Host "`n  Аудиокодек:" -ForegroundColor Cyan
    Write-Host "    [1] Авто (как у оригинала)"
    Write-Host "    [2] AAC (AAC-LC, универсальный)"
    Write-Host "    [3] AC3 (Dolby Digital, отлично для старых ТВ)"
    Write-Host "    [4] MP3 (макс. совместимость)"
    Write-Host "    [5] Opus (компактный, для MKV)"
    $defIdx = switch ($curCodec) { 'aac' { '2' } 'ac3' { '3' } 'mp3' { '4' } 'opus' { '5' } default { '1' } }
    $ca = (Read-Host "  Выбор кодека [Enter = $defIdx]").Trim()
    if (-not $ca) { $ca = $defIdx }
    $chosenCodec = switch ($ca) { '2' { 'aac' } '3' { 'ac3' } '4' { 'mp3' } '5' { 'opus' } default { 'auto' } }
    $chosenBr = 0
    if ($chosenCodec -ne 'auto') {
        $brOpts = Get-AudioBitratesForCodec $chosenCodec
        Write-Host "`n  Битрейт для $($chosenCodec.ToUpper()):" -ForegroundColor Cyan
        for ($bi = 0; $bi -lt $brOpts.Count; $bi++) {
            $lbl = if ($brOpts[$bi] -eq 0) { "Авто (как у оригинала)" } else { "$($brOpts[$bi]) кбит/с" }
            Write-Host "    [$($bi + 1)] $lbl"
        }
        $defBrIdx = [array]::IndexOf($brOpts, $curBitrate)
        if ($defBrIdx -lt 0) { $defBrIdx = 0 }
        $ba = (Read-Host "  Выбор битрейта [Enter = $($defBrIdx + 1)]").Trim()
        if ($ba -match '^\d+$') {
            $idx = [int]$ba - 1
            if ($idx -ge 0 -and $idx -lt $brOpts.Count) { $chosenBr = [int]$brOpts[$idx] }
        } else {
            $chosenBr = [int]$brOpts[$defBrIdx]
        }
    }
    return @{ Codec = $chosenCodec; Bitrate = $chosenBr }
}

function Write-CompactStreamTable($vFormats, $aFormats, [double]$durSecVal, [int]$effectiveH) {
    $sorted = @($vFormats | Sort-Object @{Expression={[int]$_.height}; Descending=$true}, @{Expression={ if($_.fps){[double]$_.fps}else{0} }; Descending=$true}, @{Expression={ Get-StreamBitrateKbps $_ }; Descending=$true} | Select-Object -First 8)
    if ($sorted.Count -eq 0) { return }
    Write-Host "`n  Доступные видеопотоки (топ $($sorted.Count) из $($vFormats.Count), нажмите L для полного списка):" -ForegroundColor DarkCyan
    foreach ($vf in $sorted) {
        $fid = [string]$vf.format_id
        $vh = if ($vf.height) { "$($vf.height)p" } else { "?" }
        $vfps = if ($vf.fps) { "$([math]::Round([double]$vf.fps))fps" } else { "?" }
        $vc = Get-FriendlyVideoCodec ([string]$vf.vcodec)
        $ext = ([string]$vf.ext).ToUpper()
        $hdr = if ($vf.dynamic_range -and $vf.dynamic_range -ne 'SDR') { " $($vf.dynamic_range)" } else { "" }
        $szMB = 0.0
        if ($vf.filesize) { $szMB = [double]$vf.filesize / 1MB }
        elseif ($vf.filesize_approx) { $szMB = [double]$vf.filesize_approx / 1MB }
        elseif ($durSecVal -gt 0) { $kbps = Get-StreamBitrateKbps $vf; if ($kbps -gt 0) { $szMB = ($kbps * 1000 / 8 * $durSecVal) / 1MB } }
        $szTxt = if ($szMB -gt 0) { "~$([Math]::Round($szMB)) МБ" } else { "?" }
        $mark = if ($effectiveH -gt 0 -and [int]$vf.height -eq $effectiveH -and $vf.vcodec -like 'avc1*' -and ([double]$vf.fps -le 30.5)) { " *" } else { "" }
        Write-Host ((("    itag {0,-4} | {1,-5} {2,-5} | {3,-9} {4,-4}{5} | {6}" -f $fid, $vh, $vfps, $vc, $ext, $hdr, $szTxt) + $mark)) -ForegroundColor Gray
    }
}

function Get-ActiveProfile($cfg) {
    $id = if ($cfg -and $cfg.PSObject.Properties['ActiveProfile'] -and $cfg.ActiveProfile) { [string]$cfg.ActiveProfile } else { "standard" }
    $all = Get-AllProfiles $cfg
    $match = $all | Where-Object { $_.Id -eq $id } | Select-Object -First 1
    if ($match) { return $match }
    return $all[0]
}

function Resolve-EffectiveEncoder($cfg, $hw) {
    $prof = Get-ActiveProfile $cfg
    if ($prof.Id -eq "standard") {
        return (Resolve-EncoderChoice $cfg $hw)
    }
    $encMode = if ($prof.EncoderMode) { [string]$prof.EncoderMode } else { "auto" }
    $preset  = if ($prof.CpuPreset)   { [string]$prof.CpuPreset }   else { "veryfast" }
    $variant = if ($prof.CodecVariant) { [string]$prof.CodecVariant } else { "" }
    if ($encMode -eq "cpu") {
        $lbl = if ($variant -eq "tv_exact") { "CPU libx264 ($preset, профиль $($prof.Name), avc1.640028)" } else { "CPU libx264 ($preset)" }
        return [PSCustomObject]@{ Mode = "cpu"; Codec = "libx264"; Label = $lbl; Args = (Get-CpuCodecArgs $preset); Variant = $variant; IsHw = $false; CpuPreset = $preset }
    }
    $tmpCfg = [PSCustomObject]@{ EncoderMode = $encMode; CpuPreset = $preset }
    $res = Resolve-EncoderChoice $tmpCfg $hw
    if ($variant) { $res.Variant = $variant }
    return $res
}

function Show-SettingsSummary($s, $hw) {
    $prof = Get-ActiveProfile $s
    $pol = if ($prof.ConvertPolicy) { [string]$prof.ConvertPolicy } else { "if_needed" }
    $polText = Get-ConvertPolicyLabel $pol
    $resText = if ([int]$prof.TargetHeight -gt 0) { "до $($prof.TargetHeight)p" } elseif ($s.TargetHeight -gt 0 -and $prof.Id -eq "standard") { "$($s.QualityLabel)" } else { "МАКС (оригинал)" }
    $fpsText = if ([int]$prof.MaxFps -gt 0) { "до $($prof.MaxFps) fps" } else { "любой FPS" }
    $contText = ([string]$prof.OutputContainer).ToUpper()
    $parText = if ($s.MaxParallel -le 0) { "все сразу" } else { "до $($s.MaxParallel) одновр." }
    $pxText  = if ($s.ProxyMode -eq "mihomo_sub" -and $s.SubUrl) { "Mihomo авто (+$($s.ProxySwitchStep) МБ/с)" }
               elseif ($s.ProxyUrl) { $s.ProxyUrl }
               else { "без прокси" }
    $ckText  = if ($s.ProxyMode -eq "mihomo_sub") { "откл. (безопасность)" }
               elseif ($s.CookieMode -eq "file") { Split-Path -Leaf $s.CookieFile }
               elseif ($s.CookieMode -eq "browser") { "браузер: $($s.CookieBrowser)" }
               else { "нет" }

    $ytdArch = if ($s.PSObject.Properties['UseArchive'] -and $s.UseArchive) { "архив ВКЛ" } else { "архив ВЫКЛ" }
    $ytdSb   = switch ($s.SponsorBlockMode) { "remove" { "SB: вырезать" } "mark" { "SB: главы" } default { "SB: выкл" } }
    $ytdTags = @()
    if ($s.EmbedSubs)      { $ytdTags += "субтитры" }
    if ($s.EmbedThumbnail) { $ytdTags += "обложка" }
    if ($s.EmbedMetadata)  { $ytdTags += "теги" }
    $ytdMetaTxt = if ($ytdTags.Count -gt 0) { $ytdTags -join "+" } else { "без тегов" }

    Write-Host "`n-----------------------------------------------------" -ForegroundColor DarkCyan
    Write-Host "  Профиль:     $($prof.Name)" -ForegroundColor Cyan
    Write-Host "  Конвертация: $polText" -ForegroundColor $(if($pol -eq 'never'){'Green'}elseif($pol -eq 'always'){'Yellow'}else{'White'})
    Write-Host "  Параметры:   $resText | $fpsText | $contText$(if($prof.StrictMaxSize -and [double]$prof.MaxFileGB -gt 0){" | <= $($prof.MaxFileGB) ГБ"}else{''})" -ForegroundColor Gray
    Write-Host "  Доп. опции:  $ytdArch | $ytdSb | $ytdMetaTxt$(if($s.CustomArgs){' | доп.флаги'}else{''})" -ForegroundColor DarkGray
    Write-Host "  Сеть / Куки: $pxText | cookies: $ckText | -N $($s.Fragments), $parText" -ForegroundColor DarkGray
    Write-Host "  Папка:       $($s.OutDir)" -ForegroundColor Gray
    Write-Host "-----------------------------------------------------" -ForegroundColor DarkCyan
}

function Invoke-ProfilesMenu($cfg, $hw, [string]$ffprobePath) {
    while ($true) {
        $all = Get-AllProfiles $cfg
        $curId = if ($cfg.ActiveProfile) { [string]$cfg.ActiveProfile } else { "standard" }
        Write-Host "`n=====================================================" -ForegroundColor DarkCyan
        Write-Host "  Профили устройств и задач" -ForegroundColor White
        Write-Host "=====================================================" -ForegroundColor DarkCyan
        for ($i = 0; $i -lt $all.Count; $i++) {
            $p = $all[$i]
            $mark = if ($p.Id -eq $curId) { "  <-- АКТИВЕН" } else { "" }
            $col  = if ($p.Id -eq $curId) { "Green" } else { "White" }
            $pPol = switch ($p.ConvertPolicy) { 'never' { 'БЕЗ конв.' } 'always' { 'ВСЕГДА конв.' } default { 'по условию' } }
            $pRes = if ([int]$p.TargetHeight -gt 0) { "$($p.TargetHeight)p" } else { "МАКС" }
            $pFps = if ([int]$p.MaxFps -gt 0) { "$($p.MaxFps)fps" } else { "любой fps" }
            $pLim = if ($p.StrictMaxSize -and [double]$p.MaxFileGB -gt 0) { " | <=$($p.MaxFileGB) ГБ" } else { "" }
            $pAud = Format-AudioSpecLabel ([string]$p.AudioCodec) ([int]$p.AudioBitrate)
            Write-Host ("  [{0}] {1}{2}" -f ($i + 1), $p.Name, $mark) -ForegroundColor $col
            Write-Host ("      {0} | {1} | {2} | {3} | {4}{5}" -f $pRes, $pFps, ([string]$p.OutputContainer).ToUpper(), $pPol, $pAud, $pLim) -ForegroundColor DarkGray
        }
        Write-Host ""
        Write-Host "  [C] Режим конвертации (никогда -> по условию -> всегда)"
        Write-Host "  [K] Контейнер выхода (MKV <-> MP4)"
        Write-Host "  [A] Аудиокодек и битрейт (авто / AAC / AC3 / MP3 / Opus)"
        Write-Host "  [S] Лимит размера файла (ГБ, 0 = выкл)"
        Write-Host "  [N] Создать свой профиль   |   [F] Из готового файла   |   [X] Удалить свой"
        Write-Host "  [0] Назад"
        $ch = (Read-Host "Ваш выбор [1-$($all.Count) / C / K / A / S / N / F / X / 0]").Trim()
        if ($ch -eq '0' -or [string]::IsNullOrWhiteSpace($ch)) { return $cfg }

        if ($ch -match '^(a|A|ф|Ф)$') {
            $curProf = Get-ActiveProfile $cfg
            $curAc = if ($curProf.PSObject.Properties['AudioCodec']) { [string]$curProf.AudioCodec } else { 'auto' }
            $curAb = if ($curProf.PSObject.Properties['AudioBitrate']) { [int]$curProf.AudioBitrate } else { 0 }
            $aPick = Read-AudioCodecAndBitrate $curAc $curAb
            if ($curProf.BuiltIn) {
                Set-ProfileOverride $cfg $curProf.Id 'AudioCodec' $aPick.Codec
                Set-ProfileOverride $cfg $curProf.Id 'AudioBitrate' ([int]$aPick.Bitrate)
            } else {
                $custArr = @($cfg.CustomProfiles)
                foreach ($cp in $custArr) {
                    if ($cp.Id -eq $curProf.Id) {
                        $cp | Add-Member -NotePropertyName AudioCodec -NotePropertyValue $aPick.Codec -Force
                        $cp | Add-Member -NotePropertyName AudioBitrate -NotePropertyValue ([int]$aPick.Bitrate) -Force
                    }
                }
                $cfg.CustomProfiles = $custArr
            }
            Save-Settings $cfg
            Write-Ok "  Аудио для «$($curProf.Name)»: $(Format-AudioSpecLabel $aPick.Codec $aPick.Bitrate)"
            continue
        }

        if ($ch -match '^(c|C|с|С)$') {
            $curProf = Get-ActiveProfile $cfg
            $curPol = if ($curProf.ConvertPolicy) { [string]$curProf.ConvertPolicy } else { "if_needed" }
            $nextPol = switch ($curPol) { 'never' { 'if_needed' } 'if_needed' { 'always' } default { 'never' } }
            if ($curProf.BuiltIn) {
                Set-ProfileOverride $cfg $curProf.Id 'ConvertPolicy' $nextPol
            } else {
                $custArr = @($cfg.CustomProfiles)
                foreach ($cp in $custArr) {
                    if ($cp.Id -eq $curProf.Id) {
                        if (-not $cp.PSObject.Properties['ConvertPolicy']) { $cp | Add-Member -NotePropertyName ConvertPolicy -NotePropertyValue $nextPol -Force }
                        else { $cp.ConvertPolicy = $nextPol }
                        $cp.TvMode = ($nextPol -ne 'never')
                    }
                }
                $cfg.CustomProfiles = $custArr
            }
            $cfg.TvMode = ($nextPol -ne 'never')
            Save-Settings $cfg
            Write-Ok "  Конвертация для «$($curProf.Name)»: $(Get-ConvertPolicyLabel $nextPol)"
            continue
        }

        if ($ch -match '^(k|K|л|Л)$') {
            $curProf = Get-ActiveProfile $cfg
            $newCont = if ($curProf.OutputContainer -eq "mkv") { "mp4" } else { "mkv" }
            if ($curProf.Id -eq "legacy_tv_x264") {
                if (-not $cfg.PSObject.Properties['LegacyTvContainer']) {
                    $cfg | Add-Member -NotePropertyName LegacyTvContainer -NotePropertyValue $newCont -Force
                } else {
                    $cfg.LegacyTvContainer = $newCont
                }
                Set-ProfileOverride $cfg $curProf.Id 'OutputContainer' $newCont
            } elseif ($curProf.BuiltIn) {
                Set-ProfileOverride $cfg $curProf.Id 'OutputContainer' $newCont
            } else {
                $custArr = @($cfg.CustomProfiles)
                foreach ($cp in $custArr) {
                    if ($cp.Id -eq $curProf.Id) {
                        if (-not $cp.PSObject.Properties['OutputContainer']) {
                            $cp | Add-Member -NotePropertyName OutputContainer -NotePropertyValue $newCont -Force
                        } else {
                            $cp.OutputContainer = $newCont
                        }
                    }
                }
                $cfg.CustomProfiles = $custArr
            }
            Save-Settings $cfg
            Write-Ok "  Контейнер выхода для «$($curProf.Name)»: $($newCont.ToUpper())"
            continue
        }

        if ($ch -match '^(s|S|ы|Ы)$') {
            $curProf = Get-ActiveProfile $cfg
            $curTxt = if ($curProf.StrictMaxSize -and [double]$curProf.MaxFileGB -gt 0) { "СТРОГО <= $($curProf.MaxFileGB) ГБ" } else { "выключен" }
            Write-Host "`n  Профиль: $($curProf.Name) | Текущий лимит: $curTxt" -ForegroundColor Cyan
            $limAns = (Read-Host "  Новый лимит в ГБ (0 = выкл, 3.9 = под FAT32/старый ТВ) [Enter = 3.9]").Trim().Replace(',', '.')
            $newLim = 3.9
            if ($limAns -ne '') {
                if (-not [double]::TryParse($limAns, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$newLim) -or $newLim -lt 0) {
                    Write-Warn "  Неверное число: $limAns"
                    continue
                }
            }
            if ($curProf.Id -eq "legacy_tv_x264") {
                if (-not $cfg.PSObject.Properties['LegacyTvMaxGB']) {
                    $cfg | Add-Member -NotePropertyName LegacyTvMaxGB -NotePropertyValue ([double]$newLim) -Force
                } else {
                    $cfg.LegacyTvMaxGB = [double]$newLim
                }
            } elseif ($curProf.BuiltIn) {
                Set-ProfileOverride $cfg $curProf.Id 'MaxFileGB' ([double]$newLim)
            } else {
                $custArr = @($cfg.CustomProfiles)
                foreach ($cp in $custArr) {
                    if ($cp.Id -eq $curProf.Id) {
                        $cp.MaxFileGB = [double]$newLim
                        if (-not $cp.PSObject.Properties['StrictMaxSize']) {
                            $cp | Add-Member -NotePropertyName StrictMaxSize -NotePropertyValue ($newLim -gt 0) -Force
                        } else {
                            $cp.StrictMaxSize = ($newLim -gt 0)
                        }
                    }
                }
                $cfg.CustomProfiles = $custArr
            }
            Save-Settings $cfg
            if ($newLim -gt 0) { Write-Ok "  Лимит размера: <= $newLim ГБ" } else { Write-Ok "  Лимит размера выключен." }
            continue
        }

        if ($ch -match '^\d+$') {
            $idx = [int]$ch - 1
            if ($idx -ge 0 -and $idx -lt $all.Count) {
                $sel = $all[$idx]
                $cfg.ActiveProfile = [string]$sel.Id
                if ([int]$sel.TargetHeight -gt 0) {
                    $cfg.TargetHeight = [int]$sel.TargetHeight
                    $cfg.QualityLabel = if ([int]$sel.TargetHeight -eq 2160) { "4K (2160p)" } else { "$($sel.TargetHeight)p" }
                } elseif ($sel.Id -eq "yt_max") {
                    $cfg.TargetHeight = 0
                    $cfg.QualityLabel = "МАКС"
                }
                $selPol = if ($sel.ConvertPolicy) { [string]$sel.ConvertPolicy } else { "if_needed" }
                $cfg.TvMode = ($selPol -ne "never")
                if ($sel.EncoderMode) { $cfg.EncoderMode = [string]$sel.EncoderMode }
                if ($sel.CpuPreset)   { $cfg.CpuPreset   = [string]$sel.CpuPreset }
                $cfg.UseNvenc = ($cfg.EncoderMode -eq "nvenc")
                Save-Settings $cfg
                Write-Ok "  Активирован профиль: $($sel.Name)"
                continue
            }
        }

        if ($ch -match '^(n|N|т|Т)$') {
            $pName = (Read-Host "`nНазвание профиля (например: Телеграм сжатый / ТВ на кухне)").Trim()
            if (-not $pName) { continue }
            $hAns = (Read-Host "Приоритетная высота (0 = МАКС / 1080 / 720 / 480 / 2160) [Enter = 1080]").Trim()
            $pH = if ($hAns -match '^\d+$') { [int]$hAns } else { 1080 }
            $polAns = (Read-Host "Конвертация [1 = НИКОГДА (только копия), 2 = ПО УСЛОВИЮ (если нет подходящего), 3 = ВСЕГДА] [Enter = 2]").Trim()
            switch ($polAns) {
                '1' { $pPol = 'never' }
                '3' { $pPol = 'always' }
                default { $pPol = 'if_needed' }
            }
            $fpsAns = (Read-Host "Макс. FPS (0 = любой / 30 / 60) [Enter = $(if($pPol -eq 'never'){'0'}else{'30'})]").Trim()
            $pFps = if ($fpsAns -match '^\d+$') { [int]$fpsAns } elseif ($pPol -eq 'never') { 0 } else { 30 }
            $contAns = (Read-Host "Контейнер выхода [1 = MP4, 2 = MKV] [Enter = 1]").Trim()
            $pCont = if ($contAns -eq '2') { 'mkv' } else { 'mp4' }
            $pReqH264 = ($pCont -eq 'mp4' -or $pPol -ne 'never')
            $pTv = ($pPol -ne 'never')
            $pEnc = 'auto'; $pVar = ''; $pSeg = 'none'; $pBr = 0; $pSz = 0.0; $pStrict = $false
            if ($pPol -ne 'never') {
                $eAns = Read-Host "Кодировщик [1 = auto (GPU), 2 = CPU libx264 (PS50C490), 3 = AMF, 4 = NVENC, 5 = QSV] [Enter = 1]"
                switch ($eAns) {
                    '2' { $pEnc = 'cpu';   $pVar = 'tv_exact' }
                    '3' { $pEnc = 'amf';   $pVar = '' }
                    '4' { $pEnc = 'nvenc'; $pVar = '' }
                    '5' { $pEnc = 'qsv';   $pVar = '' }
                    default { $pEnc = 'auto'; $pVar = '' }
                }
                $sAns = Read-Host "Сегментация [1 = .mp4, 2 = .ts, 3 = без сегментов (1 проход)] [Enter = $(if($pEnc -eq 'cpu'){'1'}else{'2'})]"
                switch ($sAns) {
                    '1' { $pSeg = 'mp4' }
                    '3' { $pSeg = 'none' }
                    '2' { $pSeg = 'ts' }
                    default { $pSeg = if ($pEnc -eq 'cpu') { 'mp4' } else { 'ts' } }
                }
                $brAns = (Read-Host "Макс. битрейт в кбит/с (0 = авто) [Enter = 0]").Trim()
                $pBr = if ($brAns -match '^\d+$') { [int]$brAns } else { 0 }
                $szAns = (Read-Host "Строгий лимит размера (ГБ, 0 = без лимита) [Enter = 0]").Trim().Replace(',', '.')
                [void][double]::TryParse($szAns, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$pSz)
                $pStrict = ($pSz -gt 0)
            }
            $aPickNew = Read-AudioCodecAndBitrate 'auto' 0

            $newProf = [PSCustomObject]@{
                Id              = "custom_" + [guid]::NewGuid().ToString("N").Substring(0, 6)
                Name            = $pName
                BuiltIn         = $false
                TargetHeight    = $pH
                MaxFps          = $pFps
                RequireH264     = [bool]$pReqH264
                ConvertPolicy   = $pPol
                TvMode          = $pTv
                EncoderMode     = $pEnc
                CpuPreset       = "veryfast"
                CodecVariant    = $pVar
                SegFormat       = $pSeg
                OutputContainer = $pCont
                MaxBitrateKbps  = $pBr
                MaxFileGB       = $pSz
                StrictMaxSize   = [bool]$pStrict
                AudioCodec      = [string]$aPickNew.Codec
                AudioBitrate    = [int]$aPickNew.Bitrate
                Notes           = ("{0} | {1} | {2} | {3} | {4}" -f $(if($pH -gt 0){"${pH}p"}else{'МАКС'}), $(if($pFps -gt 0){"${pFps}fps"}else{'любой fps'}), $pCont.ToUpper(), (Get-ConvertPolicyLabel $pPol), (Format-AudioSpecLabel $aPickNew.Codec $aPickNew.Bitrate))
            }
            $updated = @()
            if ($cfg.CustomProfiles) { $updated += @($cfg.CustomProfiles) }
            $updated += $newProf
            if (-not $cfg.PSObject.Properties['CustomProfiles']) {
                $cfg | Add-Member -NotePropertyName CustomProfiles -NotePropertyValue $updated -Force
            } else {
                $cfg.CustomProfiles = $updated
            }
            $cfg.ActiveProfile = $newProf.Id
            $cfg.TvMode = $pTv
            Save-Settings $cfg
            Write-Ok "  Профиль создан и активирован: $($newProf.Name)"
            continue
        }

        if ($ch -match '^(f|F|а|А)$') {
            $fp = (Read-Host "`nПеретащите РАБОЧЕЕ видео для этого устройства").Trim().Trim('"').Trim("'")
            if (-not $fp -or -not (Test-Path -LiteralPath $fp)) {
                Write-Warn "Файл не найден: $fp"
                continue
            }
            $d = Get-TvProbeDetails $ffprobePath $fp
            if (-not $d -or -not $d.VCodec) {
                Write-Warn "Не удалось прочитать параметры видео через ffprobe."
                continue
            }
            $pName = (Read-Host "Название устройства [Enter = Профиль из $($d.FileName)]").Trim()
            if (-not $pName) {
                $short = if ($d.FileName.Length -gt 28) { $d.FileName.Substring(0, 28) } else { $d.FileName }
                $pName = "Устройство ($short)"
            }
            $hVal = 1080
            if ($d.Resolution -match 'x(\d+)$') { $hVal = [int]$Matches[1] }
            $isX264 = ($d.VMimeCodec -eq 'avc1.640028' -or $d.VCodec -eq 'h264')
            $pEnc = if ($d.VMimeCodec -eq 'avc1.640028') { 'cpu' } else { 'auto' }
            $pVar = if ($pEnc -eq 'cpu') { 'tv_exact' } else { '' }
            $pBr = 3800
            if ($d.VBitRate -match '(\d+)') { $pBr = [Math]::Max(1500, [int]$Matches[1] + 800) }
            $pSz = if ($d.Over4GB) { 0.0 } else { 3.9 }
            $pStrict = ($pSz -gt 0)

            $newProf = [PSCustomObject]@{
                Id             = "custom_" + [guid]::NewGuid().ToString("N").Substring(0, 6)
                Name           = $pName
                BuiltIn        = $false
                TargetHeight   = $hVal
                TvMode         = $true
                EncoderMode    = $pEnc
                CpuPreset      = "veryfast"
                CodecVariant   = $pVar
                SegFormat      = "mp4"
                MaxBitrateKbps = $pBr
                MaxFileGB      = $pSz
                StrictMaxSize  = [bool]$pStrict
                Notes          = ("Из файла: {0}p 30fps, {1} ({2}), enc={3}, seg=.mp4, max={4}k, {5}{6} ГБ" -f $hVal, $d.VCodec, $d.VMimeCodec, $pEnc, $pBr, $(if($pStrict){'СТРОГО<='}else{'warn>'}), $pSz)
            }
            $updated = @()
            if ($cfg.CustomProfiles) { $updated += @($cfg.CustomProfiles) }
            $updated += $newProf
            if (-not $cfg.PSObject.Properties['CustomProfiles']) {
                $cfg | Add-Member -NotePropertyName CustomProfiles -NotePropertyValue $updated -Force
            } else {
                $cfg.CustomProfiles = $updated
            }
            $cfg.ActiveProfile = $newProf.Id
            Save-Settings $cfg
            Write-Ok "  Профиль создан из файла и активирован: $($newProf.Name)"
            continue
        }

        if ($ch -match '^(x|X|ч|Ч)$') {
            $customs = @()
            if ($cfg.CustomProfiles) { $customs = @($cfg.CustomProfiles) }
            if ($customs.Count -eq 0) {
                Write-Warn "  Нет пользовательских профилей для удаления."
                continue
            }
            for ($k = 0; $k -lt $customs.Count; $k++) {
                Write-Host ("  [{0}] {1}" -f ($k + 1), $customs[$k].Name)
            }
            $delNum = Read-Host "Номер для удаления [Enter = отмена]"
            if ($delNum -match '^\d+$') {
                $di = [int]$delNum - 1
                if ($di -ge 0 -and $di -lt $customs.Count) {
                    $removed = $customs[$di]
                    $remain = @($customs | Where-Object { $_.Id -ne $removed.Id })
                    $cfg.CustomProfiles = $remain
                    if ($cfg.ActiveProfile -eq $removed.Id) { $cfg.ActiveProfile = "standard" }
                    Save-Settings $cfg
                    Write-Ok "  Удалён профиль: $($removed.Name)"
                }
            }
        }
    }
}

function Run-SettingsWizard($prev, $hw) {
    $prevProxy = if ($prev -and $prev.ProxyUrl) { $prev.ProxyUrl } else { "" }
    $prevSub   = if ($prev -and $prev.SubUrl)   { $prev.SubUrl }   else { "" }
    $prevStep  = if ($prev -and $prev.ProxySwitchStep -gt 0) { [double]$prev.ProxySwitchStep } else { 3.0 }
    $prevBg    = if ($prev -and $prev.PSObject.Properties['BgProxySearch']) { [bool]$prev.BgProxySearch } else { $true }
    $proxyCfg  = Select-ProxyConfig $prevProxy $prevSub $prevStep $prevBg
    if ($proxyCfg.Mode -eq "mihomo_sub") {
        Write-Warn "`n[Безопасность] Выбран перебор серверов из подписки — cookies принудительно отключены (шаг выбора cookies пропущен)."
        $cookieCfg = @{ Mode = "none"; File = ""; Browser = "" }
    } else {
        $cookieCfg = Select-CookiesConfig
    }

    Write-Host "`nВыберите желаемое качество:" -ForegroundColor White
    Write-Host "  [1] 1080p Full HD (рекомендуется для ТВ)"
    Write-Host "  [2] 720p HD"
    Write-Host "  [3] 480p SD"
    Write-Host "  [4] 2160p 4K"
    Write-Host "  [5] Максимально доступное"
    $qChoice = Read-Host "Ваш выбор [Enter = 1]"
    switch ($qChoice) {
        "2" { $targetHeight = 720;  $qLabel = "720p" }
        "3" { $targetHeight = 480;  $qLabel = "480p" }
        "4" { $targetHeight = 2160; $qLabel = "4K (2160p)" }
        "5" { $targetHeight = 0;    $qLabel = "Максимум" }
        default { $targetHeight = 1080; $qLabel = "1080p" }
    }

    Write-Host "`nРежим частоты кадров и кодека:" -ForegroundColor White
    Write-Host "  [1] 30 fps макс. + H.264 / AAC (для старого ТВ, при необходимости конвертирует)"
    Write-Host "  [2] Оригинальный FPS (до 60), без перекодирования в 30 fps"
    $fpsChoice = Read-Host "Ваш выбор [Enter = 1]"
    $tvMode = ($fpsChoice -ne "2")

    $encoderMode = "auto"
    $cpuPreset = "veryfast"
    $gentleMode = "ask"
    $lowPowerConvert = $true
    if ($tvMode) {
        Write-Host "`nБережный режим (экономия времени, нагрева и батареи ноутбука):" -ForegroundColor White
        Write-Ok   "  [1] Бережный (рекомендуется) — если нет точного 1080p30, спросит перед скачиванием (720p30 / 60fps / конвертировать)"
        Write-Host "  [2] Всегда конвертировать до цели (максимум разрешения)"
        $gmChoice = Read-Host "Ваш выбор [Enter = 1]"
        if ($gmChoice -eq "2") {
            $gentleMode = "convert"
        } else {
            $gentleMode = "ask"
        }

        Write-Host "`nЧем перекодировать (если конвертация всё-таки понадобится):" -ForegroundColor White
        Write-Ok   "  [1] Автовыбор (сейчас лучший: $($hw.Best.Label) — $($hw.Best.Hint))"
        $idxOpt = 2
        $encMap = @{ "1" = "auto" }
        foreach ($h in $hw.AvailableHw) {
            Write-Host "  [$idxOpt] $($h.Label) ($($h.Codec)) — $($h.Hint)"
            $encMap["$idxOpt"] = $h.Mode
            $idxOpt++
        }
        Write-Host "  [$idxOpt] CPU — libx264 (универсально, все ядра)"
        $encMap["$idxOpt"] = "cpu"
        $encChoice = Read-Host "Ваш выбор [Enter = 1]"
        if ([string]::IsNullOrWhiteSpace($encChoice) -or -not $encMap.ContainsKey($encChoice)) {
            $encoderMode = "auto"
        } else {
            $encoderMode = $encMap[$encChoice]
        }

        $resolvedMode = if ($encoderMode -eq "auto") { $hw.Best.Mode } else { $encoderMode }
        if ($resolvedMode -eq "cpu") {
            Write-Host "`nСкорость CPU-кодирования (libx264):" -ForegroundColor White
            Write-Host "  [1] superfast — максимально быстро (~2x быстрее fast, чуть больше файл)"
            Write-Host "  [2] veryfast  — баланс скорости и качества (~1.6x быстрее fast)"
            Write-Host "  [3] fast      — медленнее, максимальная чёткость"
            $pChoice = Read-Host "Ваш выбор [Enter = 2]"
            switch ($pChoice) {
                "1" { $cpuPreset = "superfast" }
                "3" { $cpuPreset = "fast" }
                default { $cpuPreset = "veryfast" }
            }
        }

        $lpChoice = Read-Host "`nБеречь батарею при конвертации (тихий приоритет BelowNormal + d3d11va / лимит потоков CPU)? (Y/N) [Enter = Y]"
        $lowPowerConvert = ($lpChoice -notmatch '^(n|N|н|Н|no|нет)$')
    }

    Write-Host "`nОбрезка повторяющихся циклов (для 3-часовых заставок):" -ForegroundColor White
    Write-Host "  [1] Выключено (вручную через [D] в стартовом меню)"
    Write-Host "  [2] ДО конвертации (спрашивать; удобно рядом с ПК — меньше конвертировать)"
    Write-Host "  [3] ПОСЛЕ конвертации (спрашивать; удобно в фоне — сначала всё скачается и сконвертируется)"
    Write-Host "  [4] ДО конвертации (АВТО при строгом цикле >=88%; экономит время и диск)"
    Write-Host "  [5] ПОСЛЕ конвертации (АВТО при строгом цикле >=88%; сохраняет отдельный _loop.mp4)"
    $prevLoopNum = if ($prev -and $prev.LoopMode) {
        switch ($prev.LoopMode) {
            "before_ask"  { "2" }
            "after_ask"   { "3" }
            "before_auto" { "4" }
            "after_auto"  { "5" }
            default       { "1" }
        }
    } else { "1" }
    $lmChoice = Read-Host "Ваш выбор [Enter = $prevLoopNum]"
    if ([string]::IsNullOrWhiteSpace($lmChoice)) { $lmChoice = $prevLoopNum }
    switch ($lmChoice) {
        "2" { $loopMode = "before_ask" }
        "3" { $loopMode = "after_ask" }
        "4" { $loopMode = "before_auto" }
        "5" { $loopMode = "after_auto" }
        default { $loopMode = "off" }
    }

    Write-Host "`nУскорение скачивания:" -ForegroundColor White
    $fragInput = Read-Host "Параллельных потоков фрагментов на 1 видео (-N) [Enter = 8, макс 16]"
    $fragments = 8
    if ($fragInput -match '^\d+$') {
        $fragments = [Math]::Max(1, [Math]::Min(16, [int]$fragInput))
    }

    $simInput = Read-Host "Сколько видео качать ОДНОВРЕМЕННО [Enter = 3, 0 = все сразу]"
    $maxParallel = 3
    if ($simInput -match '^\d+$') {
        $maxParallel = [int]$simInput
    }

    $fallbackDir = if ($prev -and $prev.OutDir) { $prev.OutDir } else { Join-Path ([Environment]::GetFolderPath('UserProfile')) "Downloads" }
    $outDir = Select-DownloadFolder $fallbackDir

    $keepActiveProfile = if ($prev -and $prev.PSObject.Properties['ActiveProfile'] -and $prev.ActiveProfile) { [string]$prev.ActiveProfile } else { "standard" }
    $keepCustomProfiles = if ($prev -and $prev.PSObject.Properties['CustomProfiles'] -and $prev.CustomProfiles) { @($prev.CustomProfiles) } else { @() }
    $keepLegacyTvMaxGB = if ($prev -and $prev.PSObject.Properties['LegacyTvMaxGB']) { [double]$prev.LegacyTvMaxGB } else { 3.9 }
    $keepLegacyTvContainer = if ($prev -and $prev.PSObject.Properties['LegacyTvContainer'] -and ([string]$prev.LegacyTvContainer -in @('mkv', 'mp4'))) { [string]$prev.LegacyTvContainer } else { "mkv" }
    $keepProfileOverrides  = if ($prev -and $prev.PSObject.Properties['ProfileOverrides'] -and $prev.ProfileOverrides) { $prev.ProfileOverrides } else { $null }

    $keepUseArchive     = if ($prev -and $prev.PSObject.Properties['UseArchive']) { [bool]$prev.UseArchive } else { $false }
    $keepArchiveFile    = if ($prev -and $prev.PSObject.Properties['ArchiveFile'] -and $prev.ArchiveFile) { [string]$prev.ArchiveFile } else { $defaultArchivePath }
    $keepSponsorMode    = if ($prev -and $prev.PSObject.Properties['SponsorBlockMode'] -and $prev.SponsorBlockMode) { [string]$prev.SponsorBlockMode } else { "off" }
    $keepEmbedSubs      = if ($prev -and $prev.PSObject.Properties['EmbedSubs']) { [bool]$prev.EmbedSubs } else { $false }
    $keepSubLangs       = if ($prev -and $prev.PSObject.Properties['SubLangs'] -and $prev.SubLangs) { [string]$prev.SubLangs } else { "ru,en" }
    $keepEmbedThumbnail = if ($prev -and $prev.PSObject.Properties['EmbedThumbnail']) { [bool]$prev.EmbedThumbnail } else { $false }
    $keepEmbedMetadata  = if ($prev -and $prev.PSObject.Properties['EmbedMetadata']) { [bool]$prev.EmbedMetadata } else { $true }
    $keepCustomArgs     = if ($prev -and $prev.PSObject.Properties['CustomArgs'] -and $prev.CustomArgs) { [string]$prev.CustomArgs } else { "" }
    $keepLinkAction     = if ($prev -and $prev.PSObject.Properties['LinkActionMode'] -and ([string]$prev.LinkActionMode -in @('auto','prompt'))) { [string]$prev.LinkActionMode } else { "auto" }
    $keepSubTpl         = if ($prev -and $prev.PSObject.Properties['SubfolderTemplate']) { [string]$prev.SubfolderTemplate } else { "{channel}" }
    $keepFileTpl        = if ($prev -and $prev.PSObject.Properties['FilenameTemplate'] -and $prev.FilenameTemplate) { [string]$prev.FilenameTemplate } else { "{date} - {title}" }
    $keepCleanTitle     = if ($prev -and $prev.PSObject.Properties['CleanTitle']) { [bool]$prev.CleanTitle } else { $true }

    $newCfg = [PSCustomObject]@{
        TargetHeight      = [int]$targetHeight
        QualityLabel      = [string]$qLabel
        TvMode            = [bool]$tvMode
        GentleMode        = [string]$gentleMode
        LowPowerConvert   = [bool]$lowPowerConvert
        UseNvenc          = ($encoderMode -eq "nvenc")
        EncoderMode       = [string]$encoderMode
        CpuPreset         = [string]$cpuPreset
        Fragments         = [int]$fragments
        MaxParallel       = [int]$maxParallel
        OutDir            = [string]$outDir
        CookieMode        = [string]$cookieCfg.Mode
        CookieFile        = [string]$cookieCfg.File
        CookieBrowser     = [string]$cookieCfg.Browser
        ProxyMode         = [string]$proxyCfg.Mode
        ProxyUrl          = [string]$proxyCfg.ProxyUrl
        SubUrl            = [string]$proxyCfg.SubUrl
        ProxySwitchStep   = [double]$proxyCfg.SwitchStep
        BgProxySearch     = [bool]$proxyCfg.BgSearch
        LoopMode          = [string]$loopMode
        ActiveProfile     = [string]$keepActiveProfile
        CustomProfiles    = $keepCustomProfiles
        LegacyTvMaxGB     = [double]$keepLegacyTvMaxGB
        LegacyTvContainer = [string]$keepLegacyTvContainer
        ProfileOverrides  = $keepProfileOverrides
        UseArchive        = [bool]$keepUseArchive
        ArchiveFile       = [string]$keepArchiveFile
        SponsorBlockMode  = [string]$keepSponsorMode
        EmbedSubs         = [bool]$keepEmbedSubs
        SubLangs          = [string]$keepSubLangs
        EmbedThumbnail    = [bool]$keepEmbedThumbnail
        EmbedMetadata     = [bool]$keepEmbedMetadata
        CustomArgs        = [string]$keepCustomArgs
        LinkActionMode    = [string]$keepLinkAction
        SubfolderTemplate = [string]$keepSubTpl
        FilenameTemplate  = [string]$keepFileTpl
        CleanTitle        = [bool]$keepCleanTitle
    }
    Save-Settings $newCfg
    return $newCfg
}

function Get-SafeFileName([string]$name) {
    $clean = $name -replace '[\[\]]', ''
    $clean = $clean -replace '[\\/:*?"<>|]', '_'
    $clean = $clean -replace '\s+', ' '
    $clean = $clean.Trim().TrimEnd('.')
    if ($clean.Length -gt 200) { $clean = $clean.Substring(0, 200).Trim() }
    if ([string]::IsNullOrWhiteSpace($clean)) { $clean = "video" }
    return $clean
}

function Format-UploadDateStr([string]$raw) {
    if (-not $raw) { return "" }
    $d = $raw.Trim()
    if ($d -match '^(\d{4})(\d{2})(\d{2})$') { return "$($Matches[1]).$($Matches[2]).$($Matches[3])" }
    if ($d -match '^(\d{4})-(\d{2})-(\d{2})') { return "$($Matches[1]).$($Matches[2]).$($Matches[3])" }
    return ""
}

function Clean-VideoTitle([string]$raw, [bool]$forFileName = $true) {
    if (-not $raw) { if ($forFileName) { return "video" } else { return "" } }
    $s = $raw
    $s = [regex]::Replace($s, 'https?://\S+|www\.\S+', ' ')
    $s = [regex]::Replace($s, '[\u200B-\u200D\uFEFF]', '')
    $s = [regex]::Replace($s, '(?<!\w)#[\p{L}\p{N}_-]+', ' ')
    $s = [regex]::Replace($s, '[^\p{L}\p{N}\s.,!?:;\-\u2013\u2014()"''\u00AB\u00BB]', ' ')
    if ($forFileName) {
        $s = $s.Replace(':', ' -')
        $s = [regex]::Replace($s, '[\\/*?"<>|]', ' ')
    }
    $s = [regex]::Replace($s, '\s+', ' ').Trim()
    $s = [regex]::Replace($s, '\s+([.,!?;:])', '$1')
    $s = [regex]::Replace($s, '([.,!?;:])\1{2,}', '$1')
    if ($forFileName) {
        $s = $s.Trim(' ', '.', '-', '_', ',', ';', ':')
        if ($s.Length -gt 140) { $s = $s.Substring(0, 140).Trim(' ', '.', '-', '_') }
        if (-not $s) { $s = "video" }
    }
    return $s
}

function Sanitize-FolderSegment([string]$raw) {
    if (-not $raw) { return "" }
    $s = Clean-VideoTitle $raw $true
    $s = [regex]::Replace($s, '[\\/:*?"<>|]', ' ')
    $s = [regex]::Replace($s, '\s+', ' ').Trim(' ', '.', '-')
    if ($s.Length -gt 80) { $s = $s.Substring(0, 80).Trim(' ', '.', '-') }
    if ($s -eq "video") { return "" }
    return $s
}

function Expand-NamingTemplate([string]$tpl, [hashtable]$tokens) {
    $res = $tpl
    foreach ($k in $tokens.Keys) { $res = $res.Replace("{$k}", [string]$tokens[$k]) }
    $res = [regex]::Replace($res, '^\s*[-_.\u2013\u2014]+\s*|\s*[-_.\u2013\u2014]+\s*$', '')
    $res = [regex]::Replace($res, '\s+-\s+-\s+', ' - ')
    $res = [regex]::Replace($res, '\s+', ' ').Trim()
    return $res
}

function Extract-DirectFileName([string]$rawUrl) {
    if (-not $rawUrl -or ($rawUrl -notmatch '^https?://')) { return "" }
    try {
        $u = [System.Uri]$rawUrl
        $path = [System.Uri]::UnescapeDataString($u.AbsolutePath)
        $seg = [System.IO.Path]::GetFileName($path)
        if ($seg -and ($seg -match '\.(mp4|mkv|webm|avi|mov|m4v|flv|ts|m3u8|mp3|m4a|opus|ogg|wav|flac)$')) {
            return ([regex]::Replace([System.IO.Path]::GetFileNameWithoutExtension($seg), '[\\/:*?"<>|]', ' ')).Trim(' ', '.', '-')
        }
    } catch {}
    return ""
}

function Resolve-NamingOutputPath([string]$baseOutDir, $cfg, [hashtable]$meta) {
    $cleanOn = ($cfg.CleanTitle -ne $false)
    $rawTitle = [string]$meta.Title
    $directStem = Extract-DirectFileName $rawTitle
    $titleForName = if ($directStem) { $directStem } elseif ($cleanOn) { Clean-VideoTitle $rawTitle $true } else { Get-SafeFileName $rawTitle }
    if (-not $titleForName) { $titleForName = "video" }
    $dateStr = Format-UploadDateStr ([string]$meta.UploadDate)
    $yearStr = if ($dateStr.Length -ge 4) { $dateStr.Substring(0, 4) } else { "" }
    $ch = if ($meta.Channel) { [string]$meta.Channel } else { [string]$meta.Uploader }
    $up = if ($meta.Uploader) { [string]$meta.Uploader } else { $ch }
    $tokens = @{
        channel  = Sanitize-FolderSegment $ch
        uploader = Sanitize-FolderSegment $up
        date     = $dateStr
        year     = $yearStr
        title    = $titleForName
        playlist = Sanitize-FolderSegment ([string]$meta.Playlist)
        index    = [string]$meta.Index
        id       = [string]$meta.Id
        res      = [string]$meta.Res
    }
    $subTpl = if ($cfg.PSObject.Properties['SubfolderTemplate']) { [string]$cfg.SubfolderTemplate } else { "{channel}" }
    $subTpl = $subTpl.Trim()
    $finalDir = $baseOutDir
    if ($subTpl) {
        foreach ($seg in ($subTpl -split '[\\/]+')) {
            $expanded = Expand-NamingTemplate $seg $tokens
            $cleanSeg = Sanitize-FolderSegment $expanded
            if ($cleanSeg) { $finalDir = Join-Path $finalDir $cleanSeg }
        }
    }
    $fileTpl = if ($cfg.PSObject.Properties['FilenameTemplate'] -and $cfg.FilenameTemplate) { [string]$cfg.FilenameTemplate } else { "{date} - {title}" }
    $fileBase = Expand-NamingTemplate $fileTpl $tokens
    $fileBase = [regex]::Replace($fileBase, '^\s*[-_.\u2013\u2014]+\s*|\s*[-_.\u2013\u2014]+\s*$', '')
    $fileBase = [regex]::Replace($fileBase, '\s+-\s+-\s+', ' - ')
    $fileBase = [regex]::Replace($fileBase, '[\\/:*?"<>|]', ' ')
    $fileBase = [regex]::Replace($fileBase, '\s+', ' ').Trim(' ', '.', '-')
    if (-not $fileBase) { $fileBase = $titleForName }
    if ($fileBase.Length -gt 150) { $fileBase = $fileBase.Substring(0, 150).Trim(' ', '.', '-') }
    return @{ OutDir = $finalDir; BaseName = $fileBase }
}

function Format-Duration([double]$sec) {
    if ($sec -le 0) { return "?" }
    $ts = [TimeSpan]::FromSeconds($sec)
    if ($ts.TotalHours -ge 1) { return $ts.ToString("hh\:mm\:ss") }
    return $ts.ToString("mm\:ss")
}

function Format-SizeHuman([double]$bytes, [bool]$approx = $false) {
    if ($bytes -le 0) { return "?" }
    $prefix = if ($approx) { "~" } else { "" }
    if ($bytes -ge 1GB) { return ("$prefix{0:0.00} ГБ" -f ($bytes / 1GB)) }
    if ($bytes -ge 1MB) { return ("$prefix{0:0} МБ" -f ($bytes / 1MB)) }
    return ("$prefix{0:0} КБ" -f ($bytes / 1KB))
}

function Get-FriendlyVideoCodec([string]$vc) {
    if ([string]::IsNullOrWhiteSpace($vc) -or $vc -eq "none") { return "нет" }
    $low = $vc.ToLower()
    if ($low -like "avc1*" -or $low -like "h264*") { return "H.264 ($vc)" }
    if ($low -like "av01*" -or $low -like "av1*")  { return "AV1 ($vc)" }
    if ($low -like "vp09*" -or $low -like "vp9*")  { return "VP9 ($vc)" }
    if ($low -like "hev1*" -or $low -like "hvc1*" -or $low -like "hevc*") { return "H.265 ($vc)" }
    if ($low -like "vp8*") { return "VP8 ($vc)" }
    return $vc
}

function Get-FriendlyAudioCodec([string]$ac) {
    if ([string]::IsNullOrWhiteSpace($ac) -or $ac -eq "none") { return "нет" }
    $low = $ac.ToLower()
    if ($low -like "mp4a*") { return "AAC ($ac)" }
    if ($low -like "opus*") { return "Opus" }
    if ($low -like "ec-3*" -or $low -like "eac3*") { return "EAC3" }
    if ($low -like "ac-3*" -or $low -like "ac3*")  { return "AC3" }
    if ($low -like "vorbis*") { return "Vorbis" }
    return $ac
}

function Get-StreamBitrateKbps($fmt) {
    if (-not $fmt) { return 0.0 }
    if ($fmt.PSObject.Properties['vbr'] -and $fmt.vbr -and [double]$fmt.vbr -gt 0) { return [double]$fmt.vbr }
    if ($fmt.PSObject.Properties['abr'] -and $fmt.abr -and [double]$fmt.abr -gt 0) { return [double]$fmt.abr }
    if ($fmt.PSObject.Properties['tbr'] -and $fmt.tbr -and [double]$fmt.tbr -gt 0) { return [double]$fmt.tbr }
    return 0.0
}

function Format-BitrateText([double]$kbps) {
    if ($kbps -le 0) { return "? Мбит/с" }
    if ($kbps -ge 1000) { return ("{0:0.00} Мбит/с" -f ($kbps / 1000.0)) }
    return ("{0:0} кбит/с" -f $kbps)
}

function Get-StreamSizeInfo($fmt, [double]$durSec) {
    if ($fmt -and $fmt.PSObject.Properties['filesize'] -and $fmt.filesize -and [double]$fmt.filesize -gt 0) {
        return @{ Bytes = [double]$fmt.filesize; Approx = $false }
    }
    if ($fmt -and $fmt.PSObject.Properties['filesize_approx'] -and $fmt.filesize_approx -and [double]$fmt.filesize_approx -gt 0) {
        return @{ Bytes = [double]$fmt.filesize_approx; Approx = $true }
    }
    $kbps = Get-StreamBitrateKbps $fmt
    if ($kbps -gt 0 -and $durSec -gt 0) {
        return @{ Bytes = (($kbps * 1000.0 / 8.0) * $durSec); Approx = $true }
    }
    return @{ Bytes = 0.0; Approx = $true }
}

function Get-BestAudioForVideo($audioFormats, $videoFmt) {
    $isMuxed = ($videoFmt -and $videoFmt.acodec -and $videoFmt.acodec -ne 'none')
    if ($isMuxed) {
        $ac = Get-FriendlyAudioCodec ([string]$videoFmt.acodec)
        $abr = if ($videoFmt.PSObject.Properties['abr'] -and $videoFmt.abr) { [double]$videoFmt.abr } else { 0.0 }
        $abrTxt = if ($abr -gt 0) { " " + (Format-BitrateText $abr) } else { "" }
        $isAac = ([string]$videoFmt.acodec -like "mp4a*")
        return [PSCustomObject]@{
            FmtId    = ""
            IsMuxed  = $true
            Label    = "встроенное $ac$abrTxt"
            IsAac    = $isAac
            Bytes    = 0.0
            Approx   = $false
            Lang     = if ($videoFmt.language) { [string]$videoFmt.language } else { "" }
        }
    }
    if (-not $audioFormats -or $audioFormats.Count -eq 0) {
        return [PSCustomObject]@{
            FmtId   = ""
            IsMuxed = $false
            Label   = "без аудио"
            IsAac   = $false
            Bytes   = 0.0
            Approx  = $true
            Lang    = ""
        }
    }
    $aacList = @($audioFormats | Where-Object { $_.acodec -like 'mp4a*' } | Sort-Object -Property @{Expression={ if($_.ext -eq 'm4a'){1}else{0} }; Descending=$true}, @{Expression={ Get-StreamBitrateKbps $_ }; Descending=$true})
    $best = if ($aacList.Count -gt 0) {
        $aacList[0]
    } else {
        @($audioFormats | Sort-Object -Property @{Expression={ Get-StreamBitrateKbps $_ }; Descending=$true})[0]
    }
    $aCodec = Get-FriendlyAudioCodec ([string]$best.acodec)
    $aKbps  = Get-StreamBitrateKbps $best
    $aSize  = Get-StreamSizeInfo $best 0
    $isAac  = ([string]$best.acodec -like 'mp4a*')
    $lang   = if ($best.language) { " [$($best.language)]" } else { "" }
    $copyHint = if ($isAac) { " (копир.)" } else { " (-> AAC 192k)" }
    return [PSCustomObject]@{
        FmtId   = [string]$best.format_id
        IsMuxed = $false
        Label   = "$aCodec $(Format-BitrateText $aKbps)$lang$copyHint"
        IsAac   = $isAac
        Bytes   = $aSize.Bytes
        Approx  = $aSize.Approx
        Lang    = if ($best.language) { [string]$best.language } else { "" }
        RawFmt  = $best
    }
}

function Get-StreamConvertInfo($vFmt, [int]$targetHeight, [bool]$tvMode) {
    $reasons = New-Object System.Collections.Generic.List[string]
    $h = if ($vFmt.height) { [int]$vFmt.height } else { 0 }
    $fps = if ($vFmt.fps) { [double]$vFmt.fps } else { 0.0 }
    $vc = if ($vFmt.vcodec) { [string]$vFmt.vcodec } else { "" }
    $dr = if ($vFmt.dynamic_range) { [string]$vFmt.dynamic_range } else { "SDR" }

    if (-not $tvMode) {
        return [PSCustomObject]@{
            NeedsConvert = $false
            Reasons      = @()
            NeedsScale   = $false
            ConvertH     = $h
        }
    }

    if ($vc -notlike 'avc1*') { $reasons.Add("кодек $($vc.Split('.')[0])") }
    if ($fps -gt 30.5) { $reasons.Add("$([math]::Round($fps)) fps") }
    if ($dr -and $dr -ne 'SDR') { $reasons.Add($dr) }
    $needsScale = ($targetHeight -gt 0 -and $h -gt $targetHeight)
    if ($needsScale) { $reasons.Add("выше ${targetHeight}p") }
    $convH = if ($needsScale) { $targetHeight } else { $h }
    if ($vFmt.ext -ne 'mp4' -and $vc -like 'avc1*' -and $reasons.Count -eq 0) {
        # H.264 не в mp4 можно перепаковать, не перекодируя
    }
    return [PSCustomObject]@{
        NeedsConvert = ($reasons.Count -gt 0)
        Reasons      = $reasons.ToArray()
        NeedsScale   = $needsScale
        ConvertH     = $convH
    }
}

function Get-StreamTotalSizeText($vFmt, $audioInfo, [double]$durSec) {
    $vSz = Get-StreamSizeInfo $vFmt $durSec
    $aBytes = 0.0
    $aApprox = $false
    if ($audioInfo -and -not $audioInfo.IsMuxed -and $audioInfo.RawFmt) {
        $aSz = Get-StreamSizeInfo $audioInfo.RawFmt $durSec
        $aBytes = $aSz.Bytes
        $aApprox = $aSz.Approx
    }
    $total = $vSz.Bytes + $aBytes
    return Format-SizeHuman $total ($vSz.Approx -or $aApprox)
}

function Write-StreamCard([string]$prefix, $vFmt, $audioInfo, [double]$durSec, [int]$targetHeight, [bool]$tvMode, [bool]$isHighlight = $false) {
    $id   = [string]$vFmt.format_id
    $w    = if ($vFmt.width) { [int]$vFmt.width } else { 0 }
    $h    = if ($vFmt.height) { [int]$vFmt.height } else { 0 }
    $res  = if ($w -gt 0 -and $h -gt 0) { "${w}x${h}" } else { "${h}p" }
    $ext  = if ($vFmt.ext) { [string]$vFmt.ext } else { "?" }
    $vc   = Get-FriendlyVideoCodec ([string]$vFmt.vcodec)
    $fps  = if ($vFmt.fps) { "$([math]::Round([double]$vFmt.fps)) fps" } else { "? fps" }
    $dr   = if ($vFmt.dynamic_range) { [string]$vFmt.dynamic_range } else { "SDR" }
    $vbr  = Format-BitrateText (Get-StreamBitrateKbps $vFmt)
    $sz   = Get-StreamTotalSizeText $vFmt $audioInfo $durSec
    $conv = Get-StreamConvertInfo $vFmt $targetHeight $tvMode
    $note = if ($vFmt.format_note) { " [$($vFmt.format_note)]" } else { "" }
    $muxTag = if ($audioInfo.IsMuxed) { "видео+аудио" } else { "видео + отд. аудио" }

    $badge = if (-not $tvMode) {
        "[ОРИГИНАЛ]"
    } elseif (-not $conv.NeedsConvert) {
        "[ГОТОВ, БЕЗ КОНВЕРТ.]"
    } else {
        "[КОНВЕРТ. -> $($conv.ConvertH)p 30fps: $($conv.Reasons -join ', ')]"
    }
    $color = if ($isHighlight -or ($tvMode -and -not $conv.NeedsConvert)) { 'Green' } elseif ($tvMode -and $conv.NeedsConvert) { 'Yellow' } else { 'Cyan' }
    Write-Host "$prefix itag $id | $res$note | $ext | $fps | $dr | $vbr | $sz | $badge" -ForegroundColor $color
    Write-Host (" " * ($prefix.Length + 1) + "Видео: $vc | $muxTag | Аудио: $($audioInfo.Label)") -ForegroundColor DarkGray
}

function Show-DetailedStreamSelector($vFormats, $aFormats, [double]$durSec, [int]$targetHeight, [bool]$tvMode, $activeEnc, [bool]$lowPowerConvert) {
    $sorted = @(
        $vFormats | Sort-Object `
            @{Expression={ if($_.height){[int]$_.height}else{0} }; Descending=$true}, `
            @{Expression={ if($_.vcodec -like 'avc1*'){0} elseif($_.vcodec -like 'vp09*' -or $_.vcodec -like 'vp9*'){1} elseif($_.vcodec -like 'av01*'){2} else{3} }; Ascending=$true}, `
            @{Expression={ if($_.fps -and [double]$_.fps -le 30.5){0}else{1} }; Ascending=$true}, `
            @{Expression={ Get-StreamBitrateKbps $_ }; Descending=$true}
    )

    Write-Host "`n  -------------------------------------------------------------------------" -ForegroundColor DarkCyan
    Write-Host "  ВСЕ ДОСТУПНЫЕ ВИДЕОПОТОКИ ($($sorted.Count) шт.) | Длина: $(Format-Duration $durSec)" -ForegroundColor White
    if ($tvMode) {
        $tgtTxt = if ($targetHeight -gt 0) { "${targetHeight}p" } else { "ориг. высота" }
        $lpTag = if ($lowPowerConvert) { ", тихий режим" } else { "" }
        Write-Host "  Цель для ТВ: MP4 H.264 SDR <=30 fps до $tgtTxt ($($activeEnc.Label)$lpTag)" -ForegroundColor Gray
    } else {
        Write-Host "  Режим: оригинальный FPS и кодек (без конвертации)" -ForegroundColor Gray
    }
    Write-Host "  -------------------------------------------------------------------------" -ForegroundColor DarkCyan

    if ($aFormats -and $aFormats.Count -gt 0) {
        $audTop = @($aFormats | Sort-Object -Property @{Expression={ if($_.acodec -like 'mp4a*'){1}else{0} }; Descending=$true}, @{Expression={ Get-StreamBitrateKbps $_ }; Descending=$true} | Select-Object -First 3)
        Write-Host "  Доступные аудиодорожки (автоподбор к видео):" -ForegroundColor Gray
        foreach ($af in $audTop) {
            $aSz = Get-StreamSizeInfo $af $durSec
            $aLang = if ($af.language) { " [$($af.language)]" } else { "" }
            $aNote = if ($af.format_note) { " $($af.format_note)" } else { "" }
            $aCopy = if ($af.acodec -like 'mp4a*') { "AAC — копирование без пересжатия" } else { "перекодируется в AAC 192k" }
            Write-Host "    • itag $($af.format_id) | $(Get-FriendlyAudioCodec ([string]$af.acodec)) | $(Format-BitrateText (Get-StreamBitrateKbps $af)) | $(Format-SizeHuman $aSz.Bytes $aSz.Approx)$aLang$aNote ($aCopy)" -ForegroundColor DarkGray
        }
        Write-Host ""
    }

    $items = New-Object System.Collections.Generic.List[object]
    $n = 0
    foreach ($vf in $sorted) {
        $n++
        $audInfo = Get-BestAudioForVideo $aFormats $vf
        $convInfo = Get-StreamConvertInfo $vf $targetHeight $tvMode
        $items.Add([PSCustomObject]@{
            Num      = $n
            Fmt      = $vf
            Audio    = $audInfo
            Conv     = $convInfo
        })
        $tag = ("    [{0,2}]" -f $n)
        Write-StreamCard $tag $vf $audInfo $durSec $targetHeight $tvMode $false
    }

    Write-Host "  -------------------------------------------------------------------------" -ForegroundColor DarkCyan
    while ($true) {
        $pickRaw = Read-Host "  Выберите номер потока [1-$($items.Count) | 0 = пропустить видео | Enter = назад]"
        if ([string]::IsNullOrWhiteSpace($pickRaw)) { return @{ Action = "back" } }
        if ($pickRaw.Trim() -eq "0") { return @{ Action = "skip" } }
        if ($pickRaw -notmatch '^\d+$') {
            Write-Warn "  Введите число от 1 до $($items.Count), 0 или Enter."
            continue
        }
        $num = [int]$pickRaw
        if ($num -lt 1 -or $num -gt $items.Count) {
            Write-Warn "  Нет потока с номером $num."
            continue
        }
        $sel = $items[$num - 1]
        $vf = $sel.Fmt
        $aud = $sel.Audio
        $conv = $sel.Conv
        $w = if ($vf.width) { [int]$vf.width } else { 0 }
        $h = if ($vf.height) { [int]$vf.height } else { 0 }
        $fpsR = if ($vf.fps) { [math]::Round([double]$vf.fps) } else { 0 }
        $dr = if ($vf.dynamic_range) { [string]$vf.dynamic_range } else { "SDR" }
        $desc = "itag $($vf.format_id) ${w}x${h} @ ${fpsR}fps ($(Get-FriendlyVideoCodec ([string]$vf.vcodec)), $dr)"

        if ($tvMode -and $conv.NeedsConvert) {
            $lpTag = if ($lowPowerConvert) { ", тихий режим" } else { "" }
            Write-Warn "`n  Выбран поток: $desc"
            Write-Warn "  Отличие от цели ТВ: $($conv.Reasons -join ', ')."
            Write-Ok   "    [1] Скачать и сконвертировать в $($conv.ConvertH)p 30fps H.264 AAC ($($activeEnc.Label)$lpTag)"
            Write-Host "    [2] Скачать ЭТОТ поток КАК ЕСТЬ (без конвертации)"
            Write-Host "    [0] Выбрать другой поток из списка"
            $cAns = Read-Host "  Ваш выбор [Enter = 1]"
            if ($cAns -eq "0") { continue }
            if ($cAns -eq "2") {
                return @{
                    Action       = "chosen"
                    Fmt          = $vf
                    Audio        = $aud
                    NeedsConvert = $false
                    ConvertH     = $h
                    Desc         = $desc
                }
            }
            return @{
                Action       = "chosen"
                Fmt          = $vf
                Audio        = $aud
                NeedsConvert = $true
                ConvertH     = [int]$conv.ConvertH
                Desc         = $desc
            }
        }

        return @{
            Action       = "chosen"
            Fmt          = $vf
            Audio        = $aud
            NeedsConvert = $false
            ConvertH     = $h
            Desc         = $desc
        }
    }
}

function Write-YtDlpDiagnosis([string[]]$errLines) {
    $uniqueErrs = @($errLines | Where-Object { $_ -match '^ERROR:' } | Select-Object -Unique)
    $uniqueWarn = @($errLines | Where-Object { $_ -match '^WARNING:' -and $_ -notmatch '^WARNING:\s+Requested format is not available' } | Select-Object -Unique)

    foreach ($e in ($uniqueErrs | Select-Object -Last 3)) {
        Write-Host "  $e" -ForegroundColor DarkRed
    }
    foreach ($w in ($uniqueWarn | Select-Object -Last 5)) {
        Write-Host "  $w" -ForegroundColor DarkYellow
    }
    if ($uniqueErrs.Count -eq 0 -and $uniqueWarn.Count -eq 0 -and $errLines.Count -gt 0) {
        Write-Host "  Ответ yt-dlp: $($errLines[-1])" -ForegroundColor DarkRed
    }

    $joined = $errLines -join "`n"
    if ($joined -match 'No space left on device|Errno 28') {
        Write-Warn "  Подсказка: на диске закончилось свободное место! Освободите место или выберите другой диск."
    } elseif ($joined -match 'cookies are no longer valid|rotated in the browser') {
        Write-Warn "  Подсказка: YouTube аннулировал старые cookies. Экспортируйте свежие из окна инкогнито (войти -> экспортировать -> сразу закрыть инкогнито)."
    } elseif ($joined -match 'addOnDisposeCallback|Error solving n challenge') {
        Write-Warn "  Подсказка: сбой JS-решателя deno (из-за него падает скорость). Нажмите [3], чтобы обновить yt-dlp до nightly."
    } elseif ($joined -match 'DPAPI|App-Bound|decrypt') {
        Write-Warn "  Подсказка: браузер блокирует чтение cookies на Windows. Используйте Firefox или свежий cookies.txt."
    } elseif ($joined -match 'Could not copy.*cookie') {
        Write-Warn "  Подсказка: закройте браузер полностью, чтобы yt-dlp смог прочитать базу cookies."
    } elseif ($joined -match 'not a bot|Sign in to confirm') {
        Write-Warn "  Подсказка: YouTube требует подтверждение для этого IP. Попробуйте свежий cookies.txt или живой локальный прокси (Happ/Clash)."
    } elseif ($joined -match 'Requested format is not available|Only images are available') {
        Write-Warn "  Подсказка: YouTube не отдал видеопотоки. Чаще всего помогает [3] обновить yt-dlp до nightly или сменить IP/прокси."
    } elseif ($joined -match 'UNEXPECTED_EOF|SSL|timed out|Connection reset') {
        Write-Warn "  Подсказка: обрыв SSL-соединения (попробуйте повторить или сменить сервер VPN)."
    }
}

$script:LoopAnalyzerCs = @'
using System;
using System.Collections.Generic;

public class YtLoopShot {
    public int StartIdx;
    public int EndIdx;
    public bool IsUnique;
    public int MatchOf;
    public double Similarity;
}

public class YtLoopReport {
    public bool HasLoop;
    public int LoopStartIdx;
    public int LoopEndIdx;
    public int PeriodIdx;
    public double Confidence;
    public double MatchFrac;
    public double Repeats;
    public YtLoopShot[] Shots;
    public YtLoopShot[] LoopShots;
}

public static class YtLoopAnalyzer {
    private static float Sim(float[] norm, int dim, int a, int b) {
        int oa = a * dim;
        int ob = b * dim;
        float dot = 0f;
        for (int i = 0; i < dim; i++) {
            dot += norm[oa + i] * norm[ob + i];
        }
        return dot;
    }

    private static float CompareShots(float[] norm, bool[] flat, int dim, YtLoopShot a, YtLoopShot b) {
        int lenA = a.EndIdx - a.StartIdx;
        int lenB = b.EndIdx - b.StartIdx;
        if (lenA <= 0 || lenB <= 0) return 0f;
        double[] frac = new double[] { 0.25, 0.50, 0.75 };
        float sum = 0f;
        int cnt = 0;
        for (int k = 0; k < 3; k++) {
            int ia = a.StartIdx + (int)Math.Min(lenA - 1, Math.Floor(lenA * frac[k]));
            int ib = b.StartIdx + (int)Math.Min(lenB - 1, Math.Floor(lenB * frac[k]));
            if (flat[ia] || flat[ib]) continue;
            sum += Sim(norm, dim, ia, ib);
            cnt++;
        }
        if (cnt == 0) return 0f;
        return sum / cnt;
    }

    private static void ScoreShift(float[] norm, bool[] flat, int dim, int n, int edge, int shift, int stride, out double avgSim, out double matchFrac) {
        double sum = 0.0;
        int total = 0;
        int matched = 0;
        int limit = n - edge - shift;
        for (int t = edge; t < limit; t += stride) {
            if (flat[t] || flat[t + shift]) continue;
            float s = Sim(norm, dim, t, t + shift);
            sum += s;
            total++;
            if (s >= 0.84f) matched++;
        }
        if (total < 10) {
            avgSim = 0.0;
            matchFrac = 0.0;
            return;
        }
        avgSim = sum / total;
        matchFrac = (double)matched / total;
    }

    public static YtLoopReport Analyze(byte[] raw, int width, int height, double stepSec) {
        YtLoopReport rep = new YtLoopReport();
        int dim = width * height;
        int n = (dim > 0) ? (raw.Length / dim) : 0;
        rep.Shots = new YtLoopShot[0];
        rep.LoopShots = new YtLoopShot[0];
        if (n < 10 || dim <= 0) return rep;

        float[] norm = new float[n * dim];
        bool[] flat = new bool[n];

        for (int f = 0; f < n; f++) {
            int off = f * dim;
            double mean = 0.0;
            for (int i = 0; i < dim; i++) mean += raw[off + i];
            mean /= dim;
            double sq = 0.0;
            for (int i = 0; i < dim; i++) {
                double d = raw[off + i] - mean;
                sq += d * d;
            }
            double mag = Math.Sqrt(sq);
            if (mag < 25.0) {
                flat[f] = true;
            } else {
                float inv = (float)(1.0 / mag);
                for (int i = 0; i < dim; i++) {
                    norm[off + i] = (float)(raw[off + i] - mean) * inv;
                }
            }
        }

        // 1. Detect shot / plan boundaries (supports hard cuts and smooth crossfades)
        int minShot = Math.Max(4, (int)Math.Round(10.0 / stepSec));
        List<int> cuts = new List<int>();
        cuts.Add(0);
        int tIdx = minShot;
        while (tIdx < n - minShot) {
            float sAdj = (!flat[tIdx - 1] && !flat[tIdx]) ? Sim(norm, dim, tIdx - 1, tIdx) : 1f;
            float sWide = (tIdx >= 2 && tIdx + 2 < n && !flat[tIdx - 2] && !flat[tIdx + 2]) ? Sim(norm, dim, tIdx - 2, tIdx + 2) : 1f;
            float curMin = Math.Min(sAdj, sWide);
            if (curMin < 0.72f) {
                int bestPos = tIdx;
                float bestVal = curMin;
                int searchEnd = Math.Min(n - minShot, tIdx + Math.Max(3, (int)Math.Round(6.0 / stepSec)));
                for (int j = tIdx + 1; j < searchEnd; j++) {
                    float ja = (!flat[j - 1] && !flat[j]) ? Sim(norm, dim, j - 1, j) : 1f;
                    float jw = (j >= 2 && j + 2 < n && !flat[j - 2] && !flat[j + 2]) ? Sim(norm, dim, j - 2, j + 2) : 1f;
                    float jm = Math.Min(ja, jw);
                    if (jm < bestVal) {
                        bestVal = jm;
                        bestPos = j;
                    }
                }
                if (bestPos - cuts[cuts.Count - 1] >= minShot) {
                    cuts.Add(bestPos);
                    tIdx = bestPos + minShot;
                    continue;
                }
            }
            tIdx++;
        }
        cuts.Add(n);

        List<YtLoopShot> allShots = new List<YtLoopShot>();
        for (int i = 0; i < cuts.Count - 1; i++) {
            YtLoopShot s = new YtLoopShot();
            s.StartIdx = cuts[i];
            s.EndIdx = cuts[i + 1];
            s.IsUnique = true;
            s.MatchOf = -1;
            s.Similarity = 0.0;
            allShots.Add(s);
        }

        // Deduplicate shots globally
        List<int> uniqueIndices = new List<int>();
        for (int i = 0; i < allShots.Count; i++) {
            YtLoopShot cur = allShots[i];
            int bestU = -1;
            float bestUSim = 0f;
            for (int u = 0; u < uniqueIndices.Count; u++) {
                int ui = uniqueIndices[u];
                float cs = CompareShots(norm, flat, dim, cur, allShots[ui]);
                if (cs > bestUSim) {
                    bestUSim = cs;
                    bestU = ui;
                }
            }
            int durSec = (int)Math.Round((cur.EndIdx - cur.StartIdx) * stepSec);
            float thresh = (durSec < 40) ? 0.90f : 0.87f;
            if (bestU >= 0 && bestUSim >= thresh) {
                cur.IsUnique = false;
                cur.MatchOf = bestU;
                cur.Similarity = bestUSim;
            } else {
                uniqueIndices.Add(i);
            }
        }
        rep.Shots = allShots.ToArray();

        // 2. Detect fundamental periodic loop T
        int minShift = Math.Max(15, (int)Math.Round(60.0 / stepSec));
        int maxShift = (int)Math.Floor(n * 0.55);
        int edge = Math.Min(15, n / 20);
        if (maxShift > minShift + 5) {
            double bestSim = 0.0;
            double bestFrac = 0.0;
            int bestT = 0;
            List<int> peaks = new List<int>();

            int coarseStrideT = 2;
            int coarseStrideF = (n > 2500) ? 4 : 2;
            for (int sh = minShift; sh <= maxShift; sh += coarseStrideT) {
                double aSim, mFrac;
                ScoreShift(norm, flat, dim, n, edge, sh, coarseStrideF, out aSim, out mFrac);
                if (aSim >= 0.82 && mFrac >= 0.65) {
                    peaks.Add(sh);
                    if (aSim > bestSim) {
                        bestSim = aSim;
                        bestFrac = mFrac;
                        bestT = sh;
                    }
                }
            }

            // Refine around strongest coarse peaks
            double refBestSim = 0.0;
            double refBestFrac = 0.0;
            int refBestT = 0;
            if (bestT > 0) {
                int lo = Math.Max(minShift, bestT - 4);
                int hi = Math.Min(maxShift, bestT + 4);
                for (int sh = lo; sh <= hi; sh++) {
                    double aSim, mFrac;
                    ScoreShift(norm, flat, dim, n, edge, sh, 1, out aSim, out mFrac);
                    if (aSim > refBestSim) {
                        refBestSim = aSim;
                        refBestFrac = mFrac;
                        refBestT = sh;
                    }
                }
            }

            // Check divisors to find shortest fundamental period (avoid picking 2x or 3x loop)
            if (refBestT > 0 && refBestSim >= 0.85 && refBestFrac >= 0.68) {
                int finalT = refBestT;
                double finalSim = refBestSim;
                double finalFrac = refBestFrac;
                for (int div = 12; div >= 2; div--) {
                    int cand = (int)Math.Round((double)refBestT / div);
                    if (cand < minShift) continue;
                    int lo = Math.Max(minShift, cand - 5);
                    int hi = Math.Min(maxShift, cand + 5);
                    double subBestSim = 0.0;
                    double subBestFrac = 0.0;
                    int subBestT = 0;
                    for (int sh = lo; sh <= hi; sh++) {
                        double aSim, mFrac;
                        ScoreShift(norm, flat, dim, n, edge, sh, 1, out aSim, out mFrac);
                        if (aSim > subBestSim) {
                            subBestSim = aSim;
                            subBestFrac = mFrac;
                            subBestT = sh;
                        }
                    }
                    if (subBestT > 0 && subBestSim >= 0.85 && subBestFrac >= 0.68 && subBestSim >= (refBestSim - 0.06)) {
                        finalT = subBestT;
                        finalSim = subBestSim;
                        finalFrac = subBestFrac;
                        break;
                    }
                }

                // Refine loop start (skip non-repeating intro card if any)
                int startIdx = 0;
                int maxIntro = Math.Min(finalT / 3, (int)Math.Round(120.0 / stepSec));
                int foundStart = -1;
                for (int st = 0; st < maxIntro && st + finalT + 2 < n; st++) {
                    if (flat[st] || flat[st + finalT]) continue;
                    float s0 = Sim(norm, dim, st, st + finalT);
                    float s1 = (!flat[st + 1] && !flat[st + 1 + finalT]) ? Sim(norm, dim, st + 1, st + 1 + finalT) : s0;
                    float s2 = (!flat[st + 2] && !flat[st + 2 + finalT]) ? Sim(norm, dim, st + 2, st + 2 + finalT) : s1;
                    if (s0 >= 0.82f && s1 >= 0.82f && s2 >= 0.82f) {
                        foundStart = st;
                        break;
                    }
                }
                if (foundStart > (int)Math.Round(8.0 / stepSec)) {
                    startIdx = foundStart;
                }

                // Snap end boundary to nearest shot cut within +/-12s
                int endIdx = startIdx + finalT;
                int snapTol = Math.Max(3, (int)Math.Round(12.0 / stepSec));
                int snapBest = endIdx;
                int snapDist = snapTol + 1;
                for (int c = 0; c < cuts.Count; c++) {
                    int d = Math.Abs(cuts[c] - endIdx);
                    if (d < snapDist) {
                        snapDist = d;
                        snapBest = cuts[c];
                    }
                }
                endIdx = Math.Min(n, snapBest);

                rep.HasLoop = true;
                rep.LoopStartIdx = startIdx;
                rep.LoopEndIdx = endIdx;
                rep.PeriodIdx = Math.Max(1, endIdx - startIdx);
                rep.Confidence = finalSim;
                rep.MatchFrac = finalFrac;
                rep.Repeats = (double)(n - startIdx) / rep.PeriodIdx;

                List<YtLoopShot> loopShots = new List<YtLoopShot>();
                for (int i = 0; i < allShots.Count; i++) {
                    YtLoopShot s = allShots[i];
                    if (s.EndIdx <= startIdx + 2 || s.StartIdx >= endIdx - 2) continue;
                    YtLoopShot copy = new YtLoopShot();
                    copy.StartIdx = Math.Max(startIdx, s.StartIdx);
                    copy.EndIdx = Math.Min(endIdx, s.EndIdx);
                    copy.IsUnique = s.IsUnique;
                    copy.MatchOf = s.MatchOf;
                    copy.Similarity = s.Similarity;
                    loopShots.Add(copy);
                }
                rep.LoopShots = loopShots.ToArray();
            }
        }

        return rep;
    }
}
'@

function Initialize-LoopAnalyzer {
    if ('YtLoopAnalyzer' -as [type]) { return $true }
    try {
        Add-Type -TypeDefinition $script:LoopAnalyzerCs -ErrorAction Stop | Out-Null
        return $true
    } catch {
        Write-Err "Не удалось инициализировать анализатор повторов: $($_.Exception.Message)"
        return $false
    }
}

function Format-SecClock([double]$sec) {
    if ($sec -lt 0) { $sec = 0 }
    $ts = [TimeSpan]::FromSeconds([Math]::Floor($sec))
    if ($ts.TotalHours -ge 1) {
        return ('{0:00}:{1:00}:{2:00}' -f [int][Math]::Floor($ts.TotalHours), $ts.Minutes, $ts.Seconds)
    }
    return ('{0:00}:{1:00}' -f $ts.Minutes, $ts.Seconds)
}

function Format-SecFileTag([double]$sec) {
    if ($sec -lt 0) { $sec = 0 }
    $ts = [TimeSpan]::FromSeconds([Math]::Floor($sec))
    if ($ts.TotalHours -ge 1) {
        return ('{0:00}h{1:00}m{2:00}s' -f [int][Math]::Floor($ts.TotalHours), $ts.Minutes, $ts.Seconds)
    }
    return ('{0:00}m{1:00}s' -f $ts.Minutes, $ts.Seconds)
}

function Parse-TimeToSec([string]$txt) {
    if ([string]::IsNullOrWhiteSpace($txt)) { return -1.0 }
    $t = $txt.Trim()
    if ($t -match '^(\d+):(\d{1,2}):(\d{1,2})$') {
        return ([double]$Matches[1] * 3600) + ([double]$Matches[2] * 60) + [double]$Matches[3]
    }
    if ($t -match '^(\d+):(\d{1,2})$') {
        return ([double]$Matches[1] * 60) + [double]$Matches[2]
    }
    $num = 0.0
    if ([double]::TryParse($t.Replace(',', '.'), [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$num)) {
        return $num
    }
    return -1.0
}

function Invoke-FfmpegLosslessCut([string]$ffmpegPath, [string]$srcFile, [string]$outFile, [double]$startSec, [double]$durSec) {
    $sStr = [string]::Format([System.Globalization.CultureInfo]::InvariantCulture, '{0:0.###}', [Math]::Max(0.0, $startSec))
    $dStr = [string]::Format([System.Globalization.CultureInfo]::InvariantCulture, '{0:0.###}', [Math]::Max(1.0, $durSec))
    $argsList = @('-hide_banner', '-y', '-loglevel', 'error', '-ss', $sStr, '-i', $srcFile, '-t', $dStr, '-map_metadata', '-1', '-c', 'copy')
    if ($outFile -match '\.mp4$') {
        $argsList += @('-video_track_timescale', '15360') + (Get-MovieTimescaleArgs $ffmpegPath) + @('-movflags', '+faststart')
    }
    $argsList += @('-avoid_negative_ts', 'make_zero', $outFile)
    $argLine = ($argsList | ForEach-Object { Format-WinArg $_ }) -join ' '
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $ffmpegPath
    $psi.Arguments = $argLine
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8
    $proc = $null
    try {
        $proc = [System.Diagnostics.Process]::Start($psi)
        $outTask = $proc.StandardOutput.ReadToEndAsync()
        $errTask = $proc.StandardError.ReadToEndAsync()
        $proc.WaitForExit()
        [void]$outTask.GetAwaiter().GetResult()
        $errTxt = $errTask.GetAwaiter().GetResult()
        return @{ ExitCode = $proc.ExitCode; StdErr = $errTxt }
    } finally {
        if ($proc) { $proc.Dispose() }
    }
}

function Invoke-FfmpegConcatShots([string]$ffmpegPath, [string]$ffprobePath, [string]$srcFile, [object[]]$ranges, [string]$outFile) {
    $tmpDir = Join-Path $env:TEMP ("yt_dedupe_" + [guid]::NewGuid().ToString("N").Substring(0, 8))
    New-Item -ItemType Directory -Path $tmpDir -Force | Out-Null
    try {
        $vCodec = ""
        $aCodec = ""
        if ($ffprobePath -and (Test-Path -LiteralPath $ffprobePath)) {
            $vc = (& $ffprobePath -v error -select_streams v:0 -show_entries stream=codec_name -of default=noprint_wrappers=1:nokey=1 -- $srcFile 2>$null | Select-Object -First 1)
            $ac = (& $ffprobePath -v error -select_streams a:0 -show_entries stream=codec_name -of default=noprint_wrappers=1:nokey=1 -- $srcFile 2>$null | Select-Object -First 1)
            if ($vc) { $vCodec = $vc.Trim().ToLower() }
            if ($ac) { $aCodec = $ac.Trim().ToLower() }
        }
        $tsNames = New-Object System.Collections.Generic.List[string]
        $idx = 0
        foreach ($r in $ranges) {
            $tsName = ('seg_{0:000}.ts' -f $idx)
            $tsPath = Join-Path $tmpDir $tsName
            $sStr = [string]::Format([System.Globalization.CultureInfo]::InvariantCulture, '{0:0.###}', [Math]::Max(0.0, [double]$r.Start))
            $dStr = [string]::Format([System.Globalization.CultureInfo]::InvariantCulture, '{0:0.###}', [Math]::Max(1.0, ([double]$r.End - [double]$r.Start)))
            $vBsf = if ($vCodec -eq 'h264') { @('-bsf:v', 'h264_mp4toannexb') } else { @() }
            $cutArgs = @('-hide_banner', '-y', '-loglevel', 'error', '-ss', $sStr, '-i', $srcFile, '-t', $dStr, '-c', 'copy') + $vBsf + @('-f', 'mpegts', $tsPath)
            $argLine = ($cutArgs | ForEach-Object { Format-WinArg $_ }) -join ' '
            $psi = New-Object System.Diagnostics.ProcessStartInfo
            $psi.FileName = $ffmpegPath
            $psi.Arguments = $argLine
            $psi.UseShellExecute = $false
            $psi.CreateNoWindow = $true
            $psi.RedirectStandardError = $true
            $p = [System.Diagnostics.Process]::Start($psi)
            $eTask = $p.StandardError.ReadToEndAsync()
            $p.WaitForExit()
            $eTxt = $eTask.GetAwaiter().GetResult()
            $pCode = $p.ExitCode
            $p.Dispose()
            if ($pCode -ne 0 -or -not (Test-Path -LiteralPath $tsPath)) {
                return @{ ExitCode = 1; StdErr = "Ошибка нарезки плана #$($idx+1): $eTxt" }
            }
            $tsNames.Add($tsName)
            $idx++
        }

        $listPath = Join-Path $tmpDir 'filelist.txt'
        $listLines = $tsNames | ForEach-Object { "file '$_'" }
        [System.IO.File]::WriteAllLines($listPath, $listLines, (New-Object System.Text.UTF8Encoding -ArgumentList @($false)))

        $fullOut = [System.IO.Path]::GetFullPath($outFile)
        $aBsf = if ($aCodec -eq 'aac') { @('-bsf:a', 'aac_adtstoasc') } else { @() }
        $joinArgs = @('-hide_banner', '-y', '-loglevel', 'error', '-fflags', '+genpts', '-f', 'concat', '-safe', '0', '-i', 'filelist.txt', '-map_metadata', '-1', '-c', 'copy') + $aBsf + @('-video_track_timescale', '15360') + (Get-MovieTimescaleArgs $ffmpegPath) + @('-movflags', '+faststart', $fullOut)
        $jLine = ($joinArgs | ForEach-Object { Format-WinArg $_ }) -join ' '
        $jPsi = New-Object System.Diagnostics.ProcessStartInfo
        $jPsi.FileName = $ffmpegPath
        $jPsi.Arguments = $jLine
        $jPsi.WorkingDirectory = $tmpDir
        $jPsi.UseShellExecute = $false
        $jPsi.CreateNoWindow = $true
        $jPsi.RedirectStandardError = $true
        $jp = [System.Diagnostics.Process]::Start($jPsi)
        $jeTask = $jp.StandardError.ReadToEndAsync()
        $jp.WaitForExit()
        $jeTxt = $jeTask.GetAwaiter().GetResult()
        $jCode = $jp.ExitCode
        $jp.Dispose()
        return @{ ExitCode = $jCode; StdErr = $jeTxt }
    } finally {
        if (Test-Path -LiteralPath $tmpDir) {
            Remove-Item -LiteralPath $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

function Invoke-LoopDedupeMenu([string]$ffmpegPath, [string]$ffprobePath, [string]$defaultDir) {
    if (-not (Initialize-LoopAnalyzer)) { return }
    while ($true) {
        Write-Host "`n=====================================================" -ForegroundColor DarkCyan
        Write-Host "   Анализ повторов и нарезка на уникальные планы" -ForegroundColor White
        Write-Host "=====================================================" -ForegroundColor DarkCyan
        Write-Host "  Перетащите видеофайл сюда (или выберите из списка папки загрузки)." -ForegroundColor Gray
        $recent = @()
        if ($defaultDir -and (Test-Path -LiteralPath $defaultDir)) {
            $recent = @(Get-ChildItem -LiteralPath $defaultDir -File -ErrorAction SilentlyContinue |
                Where-Object { $_.Extension -in '.mp4', '.mkv', '.mov' -and $_.Name -notmatch '^_tmp_' -and $_.Name -notmatch '_loop\.mp4$' -and $_.Name -notmatch '_unique\.mp4$' } |
                Sort-Object LastWriteTime -Descending |
                Select-Object -First 8)
            if ($recent.Count -gt 0) {
                Write-Host "`n  Видео в папке ${defaultDir}:" -ForegroundColor White
                for ($i = 0; $i -lt $recent.Count; $i++) {
                    $szGb = [math]::Round($recent[$i].Length / 1GB, 2)
                    Write-Host ("    [{0}] {1} ({2} ГБ)" -f ($i + 1), $recent[$i].Name, $szGb) -ForegroundColor Gray
                }
            }
        }
        Write-Host "    [0] Вернуться назад" -ForegroundColor DarkGray
        $pick = Read-Host "`nНомер файла или путь к видео [0 = выход]"
        if ([string]::IsNullOrWhiteSpace($pick) -or $pick.Trim() -eq '0') { return }

        $targetFile = ""
        $pickTrim = $pick.Trim().Trim('"')
        $pickIdx = 0
        if ([int]::TryParse($pickTrim, [ref]$pickIdx) -and $pickIdx -ge 1 -and $pickIdx -le $recent.Count) {
            $targetFile = $recent[$pickIdx - 1].FullName
        } elseif (Test-Path -LiteralPath $pickTrim) {
            $targetFile = (Get-Item -LiteralPath $pickTrim).FullName
        } else {
            Write-Err "  Файл не найден: $pickTrim"
            continue
        }

        $fi = Get-Item -LiteralPath $targetFile
        $totalSec = 0.0
        if ($ffprobePath -and (Test-Path -LiteralPath $ffprobePath)) {
            $dRaw = (& $ffprobePath -v error -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 -- $targetFile 2>$null | Select-Object -First 1)
            if ($dRaw) {
                [void][double]::TryParse($dRaw.Trim(), [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$totalSec)
            }
        }
        $szGbNow = [math]::Round($fi.Length / 1GB, 2)
        Write-Info "`n  Файл: $($fi.Name) ($szGbNow ГБ | $(Format-SecClock $totalSec))"
        Write-Host "  Сканирую ключевые кадры на повторы (обычно 10–40 сек для 3 часов)..." -ForegroundColor Yellow

        $rawFile = Join-Path $env:TEMP ("yt_scan_" + [guid]::NewGuid().ToString("N").Substring(0, 8) + ".gray")
        $stepSec = 2.0
        $w = 16; $h = 9
        $scanOk = $false
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        try {
            $scanArgs = @('-hide_banner', '-y', '-loglevel', 'error', '-skip_frame', 'nokey', '-i', $targetFile, '-vf', "fps=0.5,scale=${w}:${h},format=gray", '-f', 'rawvideo', $rawFile)
            $scanLine = ($scanArgs | ForEach-Object { Format-WinArg $_ }) -join ' '
            $sPsi = New-Object System.Diagnostics.ProcessStartInfo
            $sPsi.FileName = $ffmpegPath
            $sPsi.Arguments = $scanLine
            $sPsi.UseShellExecute = $false
            $sPsi.CreateNoWindow = $true
            $sPsi.RedirectStandardError = $true
            $sp = [System.Diagnostics.Process]::Start($sPsi)
            $spErrTask = $sp.StandardError.ReadToEndAsync()
            while (-not $sp.WaitForExit(1000)) {
                [Console]::Write("`r  Извлечение миниатюр... прошло $(Format-SecClock $sw.Elapsed.TotalSeconds)   ")
            }
            [void]$spErrTask.GetAwaiter().GetResult()
            $sp.Dispose()
            [Console]::WriteLine("`r  Миниатюры готовы за $(Format-SecClock $sw.Elapsed.TotalSeconds)                 ")

            $rawBytes = if (Test-Path -LiteralPath $rawFile) { [System.IO.File]::ReadAllBytes($rawFile) } else { @() }
            if ($rawBytes.Length -lt ($w * $h * 15)) {
                Write-Warn "  Мало ключевых кадров — пробую резервное сканирование (каждые 4 сек)..."
                $stepSec = 4.0
                $scanArgs2 = @('-hide_banner', '-y', '-loglevel', 'error', '-i', $targetFile, '-vf', "fps=0.25,scale=${w}:${h},format=gray", '-f', 'rawvideo', $rawFile)
                $scanLine2 = ($scanArgs2 | ForEach-Object { Format-WinArg $_ }) -join ' '
                $sPsi.Arguments = $scanLine2
                $sp2 = [System.Diagnostics.Process]::Start($sPsi)
                $sp2ErrTask = $sp2.StandardError.ReadToEndAsync()
                while (-not $sp2.WaitForExit(1000)) {
                    [Console]::Write("`r  Сканирование... прошло $(Format-SecClock $sw.Elapsed.TotalSeconds)   ")
                }
                [void]$sp2ErrTask.GetAwaiter().GetResult()
                $sp2.Dispose()
                [Console]::WriteLine("")
                $rawBytes = if (Test-Path -LiteralPath $rawFile) { [System.IO.File]::ReadAllBytes($rawFile) } else { @() }
            }

            if ($rawBytes.Length -lt ($w * $h * 10)) {
                Write-Err "  Не удалось прочитать кадры из файла для анализа."
                continue
            }

            $nFrames = [int][Math]::Floor($rawBytes.Length / ($w * $h))
            if ($totalSec -le 0) { $totalSec = $nFrames * $stepSec }
            $rep = [YtLoopAnalyzer]::Analyze($rawBytes, $w, $h, $stepSec)
            $scanOk = $true
        } finally {
            if (Test-Path -LiteralPath $rawFile) { Remove-Item -LiteralPath $rawFile -Force -ErrorAction SilentlyContinue }
        }
        if (-not $scanOk) { continue }

        $uniqueGlobal = @($rep.Shots | Where-Object { $_.IsUnique })
        $loopStartSec = $rep.LoopStartIdx * $stepSec
        $loopEndSec   = [Math]::Min($totalSec, $rep.LoopEndIdx * $stepSec)
        $loopDurSec   = [Math]::Max(0.0, $loopEndSec - $loopStartSec)

        Write-Host "`n  --- Результат анализа ---" -ForegroundColor Cyan
        Write-Host "  Длительность:      $(Format-SecClock $totalSec) | Всего сцен (планов): $($rep.Shots.Count) | Уникальных: $($uniqueGlobal.Count)" -ForegroundColor White

        if ($rep.HasLoop) {
            $confPct = [int][Math]::Round($rep.Confidence * 100)
            $fracPct = [int][Math]::Round($rep.MatchFrac * 100)
            $estLoopGb = if ($totalSec -gt 0) { [math]::Round(($fi.Length * ($loopDurSec / $totalSec)) / 1GB, 2) } else { 0 }
            $savePct = if ($totalSec -gt 0) { [int][Math]::Round((1.0 - ($loopDurSec / $totalSec)) * 100) } else { 0 }
            Write-Ok "  [НАЙДЕН ЦИКЛ!]   $(Format-SecClock $loopStartSec) -> $(Format-SecClock $loopEndSec) (длина $(Format-SecClock $loopDurSec))"
            Write-Ok ("  Повторов в видео:  ~{0:0.0}x | Совпадение: {1}% (по {2}% кадров)" -f $rep.Repeats, $confPct, $fracPct)
            Write-Ok "  Экономия места:    ~$szGbNow ГБ -> ~$estLoopGb ГБ (-$savePct%)"
            if ($rep.LoopShots -and $rep.LoopShots.Count -gt 0) {
                Write-Host "`n  Планы внутри первого цикла ($($rep.LoopShots.Count) шт.):" -ForegroundColor Gray
                $showMax = [Math]::Min(20, $rep.LoopShots.Count)
                for ($i = 0; $i -lt $showMax; $i++) {
                    $ls = $rep.LoopShots[$i]
                    $sS = $ls.StartIdx * $stepSec
                    $eS = [Math]::Min($totalSec, $ls.EndIdx * $stepSec)
                    $mark = if ($ls.IsUnique) { "" } else { " [повтор]" }
                    Write-Host ("    #{0,-2} {1} -> {2}  ({3}){4}" -f ($i + 1), (Format-SecClock $sS), (Format-SecClock $eS), (Format-SecClock ($eS - $sS)), $mark) -ForegroundColor DarkGray
                }
                if ($rep.LoopShots.Count -gt $showMax) {
                    Write-Host "    ... и ещё $($rep.LoopShots.Count - $showMax) планов" -ForegroundColor DarkGray
                }
            }
        } else {
            Write-Warn "  Единый строгий цикл не найден (возможно, планы чередуются вразнобой или почти нет повторов)."
            if ($uniqueGlobal.Count -gt 0) {
                $showMax = [Math]::Min(20, $uniqueGlobal.Count)
                Write-Host "`n  Найденные уникальные планы ($($uniqueGlobal.Count) из $($rep.Shots.Count)):" -ForegroundColor Gray
                for ($i = 0; $i -lt $showMax; $i++) {
                    $us = $uniqueGlobal[$i]
                    $sS = $us.StartIdx * $stepSec
                    $eS = [Math]::Min($totalSec, $us.EndIdx * $stepSec)
                    Write-Host ("    #{0,-2} {1} -> {2}  ({3})" -f ($i + 1), (Format-SecClock $sS), (Format-SecClock $eS), (Format-SecClock ($eS - $sS))) -ForegroundColor DarkGray
                }
                if ($uniqueGlobal.Count -gt $showMax) {
                    Write-Host "    ... и ещё $($uniqueGlobal.Count - $showMax) планов" -ForegroundColor DarkGray
                }
            }
        }

        $dir = $fi.DirectoryName
        $base = [System.IO.Path]::GetFileNameWithoutExtension($fi.Name)
        Write-Host "`n  Что сделать с этим файлом? (исходник НЕ удаляется):" -ForegroundColor White
        if ($rep.HasLoop) {
            Write-Ok "    [1] Обрезать до одного полного цикла ($(Format-SecClock $loopStartSec) -> $(Format-SecClock $loopEndSec)) — без пересжатия"
        } else {
            Write-Host "    [1] (цикл не найден — недоступно)" -ForegroundColor DarkGray
        }
        Write-Host "    [2] Нарезать уникальные планы в отдельные файлы (_plans_$base\)"
        Write-Host "    [3] Склеить все уникальные планы в один MP4 без повторов"
        Write-Host "    [4] Ввести свой отрезок вручную (например 00:00-24:16)"
        Write-Host "    [5] Пересобрать весь файл для старого ТВ без обрезки (isom + 15360 + faststart)"
        Write-Host "    [0] Ничего не делать"
        $defOpt = if ($rep.HasLoop) { "1" } else { "0" }
        $act = Read-Host "  Ваш выбор [Enter = $defOpt]"
        if ([string]::IsNullOrWhiteSpace($act)) { $act = $defOpt }

        if ($act -eq '1' -and $rep.HasLoop) {
            $outLoop = Join-Path $dir ("${base}_loop.mp4")
            Write-Info "  Обрезаю до одного цикла -> $outLoop ..."
            $r = Invoke-FfmpegLosslessCut $ffmpegPath $targetFile $outLoop $loopStartSec $loopDurSec
            if ($r.ExitCode -eq 0 -and (Test-Path -LiteralPath $outLoop)) {
                $newGb = [math]::Round((Get-Item -LiteralPath $outLoop).Length / 1GB, 2)
                Write-Ok "  [ГОТОВО] $outLoop ($newGb ГБ) — совместимо с ТВ (isom + faststart)."
            } else {
                Write-Err "  [ОШИБКА] $($r.StdErr)"
            }
        } elseif ($act -eq '2' -and $uniqueGlobal.Count -gt 0) {
            $plansDir = Join-Path $dir ("_plans_$base")
            New-Item -ItemType Directory -Path $plansDir -Force | Out-Null
            Write-Info "  Сохраняю $($uniqueGlobal.Count) уникальных планов в $plansDir ..."
            $okCnt = 0
            for ($i = 0; $i -lt $uniqueGlobal.Count; $i++) {
                $us = $uniqueGlobal[$i]
                $sS = $us.StartIdx * $stepSec
                $eS = [Math]::Min($totalSec, $us.EndIdx * $stepSec)
                $pName = ("plan_{0:00}_{1}-{2}.mp4" -f ($i + 1), (Format-SecFileTag $sS), (Format-SecFileTag $eS))
                $pOut = Join-Path $plansDir $pName
                $r = Invoke-FfmpegLosslessCut $ffmpegPath $targetFile $pOut $sS ($eS - $sS)
                if ($r.ExitCode -eq 0 -and (Test-Path -LiteralPath $pOut)) { $okCnt++ }
                else { Write-Warn "    Не удалось сохранить $pName : $($r.StdErr)" }
            }
            Write-Ok "  [ГОТОВО] Сохранено планов: $okCnt из $($uniqueGlobal.Count) в $plansDir"
        } elseif ($act -eq '3' -and $uniqueGlobal.Count -gt 0) {
            $outUniq = Join-Path $dir ("${base}_unique.mp4")
            $ranges = @($uniqueGlobal | ForEach-Object { @{ Start = ($_.StartIdx * $stepSec); End = [Math]::Min($totalSec, $_.EndIdx * $stepSec) } })
            Write-Info "  Нарезаю и склеиваю $($ranges.Count) уникальных планов через .ts -> $outUniq ..."
            $r = Invoke-FfmpegConcatShots $ffmpegPath $ffprobePath $targetFile $ranges $outUniq
            if ($r.ExitCode -eq 0 -and (Test-Path -LiteralPath $outUniq)) {
                $newGb = [math]::Round((Get-Item -LiteralPath $outUniq).Length / 1GB, 2)
                Write-Ok "  [ГОТОВО] $outUniq ($newGb ГБ) — без повторов, совместимо с ТВ."
            } else {
                Write-Err "  [ОШИБКА] $($r.StdErr)"
            }
        } elseif ($act -eq '4') {
            $rng = Read-Host "  Введите отрезок (ЧЧ:ММ:СС-ЧЧ:ММ:СС или ММ:СС-ММ:СС, например 00:00-24:16)"
            if ($rng -match '^([^-\s]+)\s*-\s*([^-\s]+)$') {
                $sS = Parse-TimeToSec $Matches[1]
                $eS = Parse-TimeToSec $Matches[2]
                if ($sS -ge 0 -and $eS -gt $sS) {
                    $outCustom = Join-Path $dir ("${base}_cut_$(Format-SecFileTag $sS)-$(Format-SecFileTag $eS).mp4")
                    Write-Info "  Обрезаю $(Format-SecClock $sS) -> $(Format-SecClock $eS) ..."
                    $r = Invoke-FfmpegLosslessCut $ffmpegPath $targetFile $outCustom $sS ($eS - $sS)
                    if ($r.ExitCode -eq 0 -and (Test-Path -LiteralPath $outCustom)) {
                        $newGb = [math]::Round((Get-Item -LiteralPath $outCustom).Length / 1GB, 2)
                        Write-Ok "  [ГОТОВО] $outCustom ($newGb ГБ)"
                    } else {
                        Write-Err "  [ОШИБКА] $($r.StdErr)"
                    }
                } else {
                    Write-Warn "  Неверный интервал времени."
                }
            } else {
                Write-Warn "  Ожидается формат например 00:00-24:16"
            }
        } elseif ($act -eq '5') {
            $outFix = Join-Path $dir ("${base}_tvfix.mp4")
            Write-Info "  Пересобираю контейнер для ТВ (без пересжатия) -> $outFix ..."
            $fixArgs = @('-hide_banner', '-y', '-loglevel', 'error', '-fflags', '+genpts', '-i', $targetFile, '-map_metadata', '-1', '-c', 'copy', '-video_track_timescale', '15360') + (Get-MovieTimescaleArgs $ffmpegPath) + @('-movflags', '+faststart', $outFix)
            $fixLine = ($fixArgs | ForEach-Object { Format-WinArg $_ }) -join ' '
            $fPsi = New-Object System.Diagnostics.ProcessStartInfo
            $fPsi.FileName = $ffmpegPath
            $fPsi.Arguments = $fixLine
            $fPsi.UseShellExecute = $false
            $fPsi.CreateNoWindow = $true
            $fPsi.RedirectStandardError = $true
            $fp = [System.Diagnostics.Process]::Start($fPsi)
            $feTask = $fp.StandardError.ReadToEndAsync()
            $fp.WaitForExit()
            $feTxt = $feTask.GetAwaiter().GetResult()
            $fCode = $fp.ExitCode
            $fp.Dispose()
            if ($fCode -eq 0 -and (Test-Path -LiteralPath $outFix)) {
                Write-Ok "  [ГОТОВО] $outFix (isom + genpts + 15360 + faststart)"
            } else {
                Write-Err "  [ОШИБКА] $feTxt"
            }
        }
    }
}

function Get-TvProbeDetails([string]$ffprobePath, [string]$filePath) {
    if (-not $filePath -or -not (Test-Path -LiteralPath $filePath)) { return $null }
    $fi = Get-Item -LiteralPath $filePath -ErrorAction SilentlyContinue
    $sizeBytes = if ($fi) { [int64]$fi.Length } else { 0L }
    $info = [ordered]@{
        FileName     = if ($fi) { $fi.Name } else { $filePath }
        SizeGB       = [math]::Round($sizeBytes / 1GB, 3)
        SizeMB       = [math]::Round($sizeBytes / 1MB, 1)
        Over4GB      = ($sizeBytes -ge 4294967296L)
        FormatName   = ''
        MajorBrand   = ''
        CompatBrands = ''
        MinorVer     = ''
        EncoderTag   = ''
        DurationSec  = 0.0
        TotalBitrate = ''
        VCodec       = ''
        VMimeCodec   = ''
        VProfile     = ''
        VLevel       = ''
        VPixFmt      = ''
        Resolution   = ''
        VHasBFrames  = ''
        VRefs        = ''
        VTimeBase    = ''
        VRFrameRate  = ''
        VAvgFrameRate= ''
        VBitRate     = ''
        VColorSpace  = ''
        VColorRange  = ''
        VColorPrim   = ''
        VColorTrans  = ''
        VIsAvc       = ''
        VNalLen      = ''
        VFieldOrder  = ''
        ACodec       = ''
        AProfile     = ''
        ASampleRate  = ''
        AChannels    = ''
        AChanLayout  = ''
        ABitRate     = ''
        ATimeBase    = ''
        FirstPktPts  = ''
        FirstPktDts  = ''
        RawJson      = ''
        ProbeError   = ''
    }
    if (-not $ffprobePath -or -not (Test-Path -LiteralPath $ffprobePath)) {
        $info.ProbeError = 'ffprobe не найден'
        return [PSCustomObject]$info
    }
    try {
        $jsonLines = (& $ffprobePath -v error -print_format json -show_format -show_streams -- $filePath 2>$null)
        $jsonTxt = ($jsonLines -join "`n").Trim()
        if ($jsonTxt) {
            $info.RawJson = $jsonTxt
            $obj = $jsonTxt | ConvertFrom-Json
            if ($obj.format) {
                $f = $obj.format
                $info.FormatName = [string]$f.format_name
                if ($f.duration) {
                    $d = 0.0
                    if ([double]::TryParse([string]$f.duration, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$d)) {
                        $info.DurationSec = $d
                    }
                }
                if ($f.bit_rate) {
                    $info.TotalBitrate = ('{0} kbps' -f [int][Math]::Round([double]$f.bit_rate / 1000.0))
                }
                if ($f.tags) {
                    if ($f.tags.major_brand)       { $info.MajorBrand   = [string]$f.tags.major_brand }
                    if ($f.tags.minor_version)     { $info.MinorVer     = [string]$f.tags.minor_version }
                    if ($f.tags.compatible_brands) { $info.CompatBrands = [string]$f.tags.compatible_brands }
                    if ($f.tags.encoder)           { $info.EncoderTag   = [string]$f.tags.encoder }
                }
            }
            if ($obj.streams) {
                $v = $obj.streams | Where-Object { $_.codec_type -eq 'video' } | Select-Object -First 1
                if ($v) {
                    $info.VCodec        = [string]$v.codec_name
                    $info.VMimeCodec    = [string]$v.mime_codec_string
                    $info.VProfile      = [string]$v.profile
                    $info.VLevel        = [string]$v.level
                    $info.VPixFmt       = [string]$v.pix_fmt
                    $info.Resolution    = "$($v.width)x$($v.height)"
                    $info.VHasBFrames   = [string]$v.has_b_frames
                    $info.VRefs         = [string]$v.refs
                    $info.VTimeBase     = [string]$v.time_base
                    $info.VRFrameRate   = [string]$v.r_frame_rate
                    $info.VAvgFrameRate = [string]$v.avg_frame_rate
                    $info.VColorSpace   = [string]$v.color_space
                    $info.VColorRange   = [string]$v.color_range
                    $info.VColorPrim    = [string]$v.color_primaries
                    $info.VColorTrans   = [string]$v.color_transfer
                    $info.VIsAvc        = [string]$v.is_avc
                    $info.VNalLen       = [string]$v.nal_length_size
                    $info.VFieldOrder   = [string]$v.field_order
                    if ($v.bit_rate) {
                        $info.VBitRate = ('{0} kbps' -f [int][Math]::Round([double]$v.bit_rate / 1000.0))
                    }
                }
                $a = $obj.streams | Where-Object { $_.codec_type -eq 'audio' } | Select-Object -First 1
                if ($a) {
                    $info.ACodec      = [string]$a.codec_name
                    $info.AProfile    = [string]$a.profile
                    $info.ASampleRate = [string]$a.sample_rate
                    $info.AChannels   = [string]$a.channels
                    $info.AChanLayout = [string]$a.channel_layout
                    $info.ATimeBase   = [string]$a.time_base
                    if ($a.bit_rate) {
                        $info.ABitRate = ('{0} kbps' -f [int][Math]::Round([double]$a.bit_rate / 1000.0))
                    }
                }
            }
        }
        $pktLine = (& $ffprobePath -v error -select_streams v:0 -read_intervals '%+#3' -show_entries 'packet=pts_time,dts_time' -of 'csv=p=0' -- $filePath 2>$null | Select-Object -First 1)
        if ($pktLine) {
            $parts = [string]$pktLine -split ','
            if ($parts.Count -ge 1) { $info.FirstPktPts = $parts[0] }
            if ($parts.Count -ge 2) { $info.FirstPktDts = $parts[1] }
        }
    } catch {
        $info.ProbeError = $_.Exception.Message
    }
    return [PSCustomObject]$info
}

function Format-TvProbeLines($d, [string]$title) {
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add("=== $title : $($d.FileName) ===")
    $lines.Add(("  Размер:         {0} ГБ ({1} МБ){2}" -f $d.SizeGB, $d.SizeMB, $(if ($d.Over4GB) { '  [>4 ГБ! co64]' } else { '' })))
    $lines.Add(("  Длина:          {0}" -f (Format-SecClock $d.DurationSec)))
    $lines.Add(("  Контейнер:      {0} | brand={1} (minor={2}) | compat={3}" -f $d.FormatName, $d.MajorBrand, $d.MinorVer, $d.CompatBrands))
    $lines.Add(("  Общий битрейт:  {0} | encoder={1}" -f $d.TotalBitrate, $d.EncoderTag))
    $lines.Add(("  Видео:          {0} ({1}) | profile={2} | level={3} | pix_fmt={4} | {5}" -f $d.VCodec, $d.VMimeCodec, $d.VProfile, $d.VLevel, $d.VPixFmt, $d.Resolution))
    $lines.Add(("  Кадры/GOP:      r_fps={0} | avg_fps={1} | b_frames={2} | refs={3} | tb={4}" -f $d.VRFrameRate, $d.VAvgFrameRate, $d.VHasBFrames, $d.VRefs, $d.VTimeBase))
    $lines.Add(("  Видео-поток:    bitrate={0} | is_avc={1} | nal={2} | field={3}" -f $d.VBitRate, $d.VIsAvc, $d.VNalLen, $d.VFieldOrder))
    $lines.Add(("  Цвет:           space={0} | range={1} | prim={2} | trc={3}" -f $d.VColorSpace, $d.VColorRange, $d.VColorPrim, $d.VColorTrans))
    $lines.Add(("  1-й пакет (v0): pts={0} | dts={1}" -f $d.FirstPktPts, $d.FirstPktDts))
    $lines.Add(("  Аудио:          {0} | profile={1} | {2} Hz | {3} ch ({4}) | bitrate={5} | tb={6}" -f $d.ACodec, $d.AProfile, $d.ASampleRate, $d.AChannels, $d.AChanLayout, $d.ABitRate, $d.ATimeBase))
    return $lines
}

$script:movieTsCache = @{}
function Get-MovieTimescaleArgs([string]$ffmpegPath) {
    if (-not $ffmpegPath) { return @() }
    if (-not $script:movieTsCache.ContainsKey($ffmpegPath)) {
        $supported = $false
        try {
            $helpTxt = (& $ffmpegPath -hide_banner -h muxer=mp4 2>&1) | Out-String
            if ($helpTxt -match 'movie_timescale') { $supported = $true }
        } catch {}
        $script:movieTsCache[$ffmpegPath] = $supported
    }
    if ($script:movieTsCache[$ffmpegPath]) { return @('-movie_timescale', '1000') }
    return @()
}

function Run-FfmpegSimple([string]$ffmpegPath, [string[]]$argsList, [string]$workDir = '') {
    $clean = @($argsList | Where-Object { -not [string]::IsNullOrEmpty($_) })
    $argLine = ($clean | ForEach-Object { Format-WinArg $_ }) -join ' '
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $ffmpegPath
    $psi.Arguments = $argLine
    if ($workDir) { $psi.WorkingDirectory = $workDir }
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8
    $proc = $null
    try {
        $proc = [System.Diagnostics.Process]::Start($psi)
        $oTask = $proc.StandardOutput.ReadToEndAsync()
        $eTask = $proc.StandardError.ReadToEndAsync()
        $proc.WaitForExit()
        [void]$oTask.GetAwaiter().GetResult()
        $errTxt = $eTask.GetAwaiter().GetResult()
        $code = $proc.ExitCode
        return @{ ExitCode = $code; StdErr = $errTxt }
    } finally {
        if ($proc) { $proc.Dispose() }
    }
}

function Invoke-TvTestVariant {
    param(
        [string]$FfmpegPath,
        [string]$FfprobePath,
        [string]$SrcClip,
        [string]$OutFile,
        [string]$Label,
        [string[]]$VideoArgs,
        [string[]]$AudioArgs,
        [string[]]$MuxArgs,
        [bool]$UseSegments = $false,
        [string]$SegExt = 'ts'
    )
    Write-Host "  -> $Label ..." -ForegroundColor Cyan
    if (-not $UseSegments) {
        $fullArgs = @('-hide_banner', '-y', '-loglevel', 'error', '-i', $SrcClip, '-r', '30', '-max_muxing_queue_size', '4096') + $VideoArgs + $AudioArgs + $MuxArgs + @($OutFile)
        $r = Run-FfmpegSimple $FfmpegPath $fullArgs
    } else {
        $segDir = $OutFile + "_segs"
        if (Test-Path -LiteralPath $segDir) { Remove-Item -LiteralPath $segDir -Recurse -Force -ErrorAction SilentlyContinue }
        New-Item -ItemType Directory -Path $segDir -Force | Out-Null
        $segPat = Join-Path $segDir ("part_%03d." + $SegExt)
        $segFmt = if ($SegExt -eq 'ts') { 'mpegts' } else { 'mp4' }
        $encArgs = @('-hide_banner', '-y', '-loglevel', 'error', '-i', $SrcClip, '-r', '30', '-max_muxing_queue_size', '4096') + $VideoArgs + $AudioArgs + @('-g', '60', '-f', 'segment', '-segment_time', '15', '-segment_format', $segFmt, '-reset_timestamps', '1', $segPat)
        $r = Run-FfmpegSimple $FfmpegPath $encArgs
        if ($r.ExitCode -eq 0) {
            $parts = @(Get-ChildItem -LiteralPath $segDir -Filter ("part_*." + $SegExt) -ErrorAction SilentlyContinue | Sort-Object Name)
            if ($parts.Count -eq 0) {
                $r = @{ ExitCode = 1; StdErr = 'Не созданы сегменты.' }
            } else {
                $listFile = Join-Path $segDir 'filelist.txt'
                $listLines = $parts | ForEach-Object { "file '$($_.Name)'" }
                [System.IO.File]::WriteAllLines($listFile, $listLines, (New-Object System.Text.UTF8Encoding -ArgumentList @($false)))
                $bsf = if ($SegExt -eq 'ts') { @('-bsf:a', 'aac_adtstoasc') } else { @() }
                $genPts = if ($SegExt -eq 'ts') { @('-fflags', '+genpts') } else { @() }
                $joinArgs = @('-hide_banner', '-y', '-loglevel', 'error') + $genPts + @('-f', 'concat', '-safe', '0', '-i', 'filelist.txt', '-c', 'copy') + $bsf + (Get-MovieTimescaleArgs $FfmpegPath) + $MuxArgs + @([System.IO.Path]::GetFullPath($OutFile))
                $r = Run-FfmpegSimple $FfmpegPath $joinArgs $segDir
            }
        }
        if (Test-Path -LiteralPath $segDir) { Remove-Item -LiteralPath $segDir -Recurse -Force -ErrorAction SilentlyContinue }
    }

    if ($r.ExitCode -eq 0 -and (Test-Path -LiteralPath $OutFile) -and (Get-Item -LiteralPath $OutFile).Length -gt 0) {
        $d = Get-TvProbeDetails $FfprobePath $OutFile
        $summary = if ($d) {
            "$($d.SizeMB) МБ | $($d.MajorBrand) | $($d.VMimeCodec) bf=$($d.VHasBFrames) tb=$($d.VTimeBase) avg=$($d.VAvgFrameRate) | $($d.ACodec) $($d.ASampleRate)Hz"
        } else {
            "OK"
        }
        Write-Ok "     [OK] $summary"
        return [PSCustomObject]@{ File = [System.IO.Path]::GetFileName($OutFile); Label = $Label; Ok = $true; Summary = $summary; Error = '' }
    } else {
        if (Test-Path -LiteralPath $OutFile) { Remove-Item -LiteralPath $OutFile -Force -ErrorAction SilentlyContinue }
        $errShort = if ($r.StdErr) { ($r.StdErr -replace '[\r\n]+', ' ').Trim() } else { "код $($r.ExitCode)" }
        if ($errShort.Length -gt 140) { $errShort = $errShort.Substring(0, 140) + '...' }
        Write-Warn "     [ПРОПУЩЕНО] $errShort"
        return [PSCustomObject]@{ File = [System.IO.Path]::GetFileName($OutFile); Label = $Label; Ok = $false; Summary = ''; Error = $errShort }
    }
}

function Get-TvU32BE([byte[]]$buf, [int]$off) {
    return ([uint64]$buf[$off] * [uint64]16777216 + [uint64]$buf[$off + 1] * [uint64]65536 + [uint64]$buf[$off + 2] * [uint64]256 + [uint64]$buf[$off + 3])
}

function Get-TvU64BE([byte[]]$buf, [int]$off) {
    [uint64]$hi = Get-TvU32BE $buf $off
    [uint64]$lo = Get-TvU32BE $buf ($off + 4)
    return ($hi * [uint64]4294967296 + $lo)
}

function Get-TvHex([byte[]]$buf, [int]$off, [int]$len) {
    if ($off -lt 0 -or $len -le 0 -or ($off + $len) -gt $buf.Length) { return '' }
    $sb = New-Object System.Text.StringBuilder
    for ($i = 0; $i -lt $len; $i++) {
        [void]$sb.Append($buf[$off + $i].ToString('x2'))
    }
    return $sb.ToString()
}

function Get-TvDeepStructure([string]$ffmpegPath, [string]$ffprobePath, [string]$filePath, [double]$durationSec) {
    $res = [ordered]@{
        FileName      = [System.IO.Path]::GetFileName($filePath)
        NameLen       = [System.IO.Path]::GetFileName($filePath).Length
        HasBrackets   = ([System.IO.Path]::GetFileName($filePath) -match '[\[\]\(\)]')
        HasNonAscii   = ([System.IO.Path]::GetFileName($filePath) -match '[^\x00-\x7F]')
        AtomOrder     = ''
        MoovBeforeMdat = $false
        MoovSizeMB    = 0.0
        HasMoofOrSidx = $false
        StcoCount     = 0
        Co64Count     = 0
        MvhdTimescale = 0
        MvhdVersion   = -1
        ElstSummary   = @()
        HasElstV1     = $false
        CttsVersions  = @()
        HasSgpd       = $false
        HasSbgp       = $false
        EsdsHex       = ''
        AvcCHex       = ''
        SeamIssues    = @()
        SeamChecks    = 0
        AudioErrors   = @()
        AudioScanDone = $false
    }

    $ext = [System.IO.Path]::GetExtension($filePath).ToLower()
    if ($ext -in @('.mp4', '.m4v', '.mov')) {
        $fs = $null
        try {
            $fs = [System.IO.File]::Open($filePath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::Read)
            $fLen = $fs.Length
            $hdr = New-Object byte[] 16
            $pos = 0L
            $atoms = New-Object System.Collections.Generic.List[string]
            $moovPos = -1L
            $moovSize = 0L
            $mdatPos = -1L
            while (($pos + 8L) -le $fLen -and $atoms.Count -lt 40) {
                $fs.Position = $pos
                $got = $fs.Read($hdr, 0, 8)
                if ($got -lt 8) { break }
                [uint64]$sz = [uint64](Get-TvU32BE $hdr 0)
                $tag = [System.Text.Encoding]::ASCII.GetString($hdr, 4, 4)
                $hdrLen = 8L
                if ($sz -eq 1 -and ($pos + 16L) -le $fLen) {
                    $got2 = $fs.Read($hdr, 8, 8)
                    if ($got2 -lt 8) { break }
                    $sz = Get-TvU64BE $hdr 8
                    $hdrLen = 16L
                } elseif ($sz -eq 0) {
                    $sz = [uint64]($fLen - $pos)
                }
                if ($sz -lt [uint64]$hdrLen -or $sz -gt [uint64]($fLen - $pos)) {
                    $atoms.Add("$tag(TRUNC)")
                    break
                }
                $mb = [Math]::Round([double]$sz / 1048576.0, 2)
                $atoms.Add("$tag(${mb}MB)")
                if ($tag -eq 'moov' -and $moovPos -lt 0) { $moovPos = $pos; $moovSize = [long]$sz }
                if ($tag -eq 'mdat' -and $mdatPos -lt 0) { $mdatPos = $pos }
                if ($tag -in @('moof', 'sidx')) { $res.HasMoofOrSidx = $true }
                $pos += [long]$sz
            }
            $res.AtomOrder = ($atoms -join ' -> ')
            $res.MoovBeforeMdat = ($moovPos -ge 0 -and ($mdatPos -lt 0 -or $moovPos -lt $mdatPos))
            $res.MoovSizeMB = [Math]::Round([double]$moovSize / 1048576.0, 2)

            if ($moovPos -ge 0 -and $moovSize -gt 8 -and $moovSize -le 67108864L) {
                $moov = New-Object byte[] $moovSize
                $fs.Position = $moovPos
                $readTotal = 0
                while ($readTotal -lt $moovSize) {
                    $r = $fs.Read($moov, $readTotal, ($moovSize - $readTotal))
                    if ($r -le 0) { break }
                    $readTotal += $r
                }

                $containers = @('moov', 'trak', 'mdia', 'minf', 'stbl', 'edts', 'dinf', 'udta')
                $elstList = New-Object System.Collections.Generic.List[string]
                $cttsList = New-Object System.Collections.Generic.List[string]
                $stack = New-Object System.Collections.Generic.Stack[object]
                $stack.Push(@{ Start = 8; End = $readTotal; Track = '' })
                while ($stack.Count -gt 0) {
                    $frame = $stack.Pop()
                    $cur = [int]$frame.Start
                    $end = [int]$frame.End
                    $trk = [string]$frame.Track
                    while (($cur + 8) -le $end) {
                        [uint64]$bsz = [uint64](Get-TvU32BE $moov $cur)
                        $bt = [System.Text.Encoding]::ASCII.GetString($moov, $cur + 4, 4)
                        $bh = 8
                        if ($bsz -eq 1 -and ($cur + 16) -le $end) {
                            $bsz = Get-TvU64BE $moov ($cur + 8)
                            $bh = 16
                        } elseif ($bsz -eq 0) {
                            $bsz = [uint64]($end - $cur)
                        }
                        if ($bsz -lt [uint64]$bh -or $bsz -gt [uint64]($end - $cur)) { break }
                        $bend = $cur + [int]$bsz
                        if ($bt -eq 'trak') {
                            $stack.Push(@{ Start = ($cur + $bh); End = $bend; Track = "trak@$cur" })
                        } elseif ($bt -in $containers) {
                            $stack.Push(@{ Start = ($cur + $bh); End = $bend; Track = $trk })
                        } elseif ($bt -eq 'mvhd' -and ($cur + 28) -le $bend) {
                            $ver = [int]$moov[$cur + 8]
                            $res.MvhdVersion = $ver
                            $ts = if ($ver -eq 1 -and ($cur + 32) -le $bend) { [int](Get-TvU32BE $moov ($cur + 28)) } else { [int](Get-TvU32BE $moov ($cur + 20)) }
                            $res.MvhdTimescale = $ts
                        } elseif ($bt -eq 'stco') {
                            $res.StcoCount++
                        } elseif ($bt -eq 'co64') {
                            $res.Co64Count++
                        } elseif ($bt -eq 'sgpd') {
                            $res.HasSgpd = $true
                        } elseif ($bt -eq 'sbgp') {
                            $res.HasSbgp = $true
                        } elseif ($bt -eq 'ctts' -and ($cur + 12) -le $bend) {
                            $cver = [int]$moov[$cur + 8]
                            $ccnt = [int](Get-TvU32BE $moov ($cur + 12))
                            $cttsList.Add("v$cver(n=$ccnt)")
                        } elseif ($bt -eq 'elst' -and ($cur + 16) -le $bend) {
                            $ever = [int]$moov[$cur + 8]
                            $ecnt = [int](Get-TvU32BE $moov ($cur + 12))
                            if ($ever -ge 1) { $res.HasElstV1 = $true }
                            $eh = Get-TvHex $moov ($cur + 16) ([Math]::Min(32, $bend - $cur - 16))
                            $elstList.Add("v$ever(n=$ecnt):$eh")
                        } elseif ($bt -eq 'stsd' -and ($cur + 24) -le $bend) {
                            $entryTag = [System.Text.Encoding]::ASCII.GetString($moov, $cur + 20, 4)
                            if ($entryTag -eq 'mp4a') {
                                $esdsNeedle = [System.Text.Encoding]::ASCII.GetBytes('esds')
                                for ($k = $cur + 24; $k -le ($bend - 8); $k++) {
                                    if ($moov[$k] -eq $esdsNeedle[0] -and $moov[$k+1] -eq $esdsNeedle[1] -and $moov[$k+2] -eq $esdsNeedle[2] -and $moov[$k+3] -eq $esdsNeedle[3]) {
                                        $esz = [int](Get-TvU32BE $moov ($k - 4))
                                        if ($esz -gt 8 -and ($k - 4 + $esz) -le $bend) {
                                            $res.EsdsHex = Get-TvHex $moov ($k - 4) ([Math]::Min($esz, 64))
                                        }
                                        break
                                    }
                                }
                            } elseif ($entryTag -eq 'avc1') {
                                $avccNeedle = [System.Text.Encoding]::ASCII.GetBytes('avcC')
                                for ($k = $cur + 24; $k -le ($bend - 8); $k++) {
                                    if ($moov[$k] -eq $avccNeedle[0] -and $moov[$k+1] -eq $avccNeedle[1] -and $moov[$k+2] -eq $avccNeedle[2] -and $moov[$k+3] -eq $avccNeedle[3]) {
                                        $asz = [int](Get-TvU32BE $moov ($k - 4))
                                        if ($asz -gt 8 -and ($k - 4 + $asz) -le $bend) {
                                            $res.AvcCHex = Get-TvHex $moov ($k - 4) ([Math]::Min($asz, 72))
                                        }
                                        break
                                    }
                                }
                            }
                        }
                        $cur = $bend
                    }
                }
                $res.ElstSummary = $elstList.ToArray()
                $res.CttsVersions = $cttsList.ToArray()
            }
        } catch {
            $res.AtomOrder = "ERROR: $($_.Exception.Message)"
        } finally {
            if ($fs) { try { $fs.Dispose() } catch {} }
        }
    } else {
        $res.AtomOrder = "(контейнер $ext — не MP4)"
    }

    # Многоточечная проверка стыков сегментов (0с, 300с, 600с, 900с, середина, финал)
    if ($ffprobePath -and (Test-Path -LiteralPath $ffprobePath)) {
        $points = New-Object System.Collections.Generic.List[double]
        $points.Add(0.0)
        if ($durationSec -gt 320)  { $points.Add(297.0) }
        if ($durationSec -gt 620)  { $points.Add(597.0) }
        if ($durationSec -gt 920)  { $points.Add(897.0) }
        if ($durationSec -gt 1200) { $points.Add([Math]::Floor($durationSec / 2.0) - 3.0) }
        if ($durationSec -gt 30)   { $points.Add([Math]::Max(0.0, $durationSec - 15.0)) }

        $issues = New-Object System.Collections.Generic.List[string]
        foreach ($pt in $points) {
            $res.SeamChecks++
            $ptStr = [string]::Format([System.Globalization.CultureInfo]::InvariantCulture, "{0:0.#}", $pt)
            $interval = "${ptStr}%+7"
            $pLines = @(& $ffprobePath -v error -read_intervals $interval -show_packets -show_entries packet=codec_type,pts_time,dts_time,flags -of csv=p=0 -i $filePath 2>$null)
            $prevVDts = [double]::NaN; $prevVPts = [double]::NaN
            $prevADts = [double]::NaN; $firstVPts = [double]::NaN; $firstAPts = [double]::NaN
            foreach ($pl in $pLines) {
                $cols = $pl -split ','
                if ($cols.Count -lt 3) { continue }
                $ct = $cols[0].Trim()
                $pts = 0.0; $dts = 0.0
                $hasPts = [double]::TryParse($cols[1].Trim(), [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$pts)
                $hasDts = [double]::TryParse($cols[2].Trim(), [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$dts)
                if ($ct -eq 'video' -and $hasDts) {
                    if ([double]::IsNaN($firstVPts) -and $hasPts) { $firstVPts = $pts }
                    if (-not [double]::IsNaN($prevVDts)) {
                        $dd = $dts - $prevVDts
                        if ($dd -lt -0.001) { $issues.Add(("@{0}s V: скачок DTS назад ({1:0.000} -> {2:0.000})" -f $ptStr, $prevVDts, $dts)) }
                        elseif ($dd -gt 0.20) { $issues.Add(("@{0}s V: разрыв DTS ({1:0.000}s)" -f $ptStr, $dd)) }
                    }
                    $prevVDts = $dts
                    if ($hasPts) { $prevVPts = $pts }
                } elseif ($ct -eq 'audio' -and $hasDts) {
                    if ([double]::IsNaN($firstAPts) -and $hasPts) { $firstAPts = $pts }
                    if (-not [double]::IsNaN($prevADts)) {
                        $ad = $dts - $prevADts
                        if ($ad -lt -0.001) { $issues.Add(("@{0}s A: скачок DTS назад ({1:0.000} -> {2:0.000})" -f $ptStr, $prevADts, $dts)) }
                        elseif ($ad -gt 0.20) { $issues.Add(("@{0}s A: разрыв DTS ({1:0.000}s)" -f $ptStr, $ad)) }
                    }
                    $prevADts = $dts
                }
                if ($issues.Count -ge 12) { break }
            }
            if (-not [double]::IsNaN($firstVPts) -and -not [double]::IsNaN($firstAPts)) {
                $drift = [Math]::Abs($firstVPts - $firstAPts)
                if ($drift -gt 0.6) {
                    $issues.Add(("@{0}s A/V: сдвиг старта V={1:0.000}s vs A={2:0.000}s (разница {3:0.000}s)" -f $ptStr, $firstVPts, $firstAPts, $drift))
                }
            }
        }
        $res.SeamIssues = $issues.ToArray()
    }

    # Полная быстрая проверка аудиодорожки на битые фреймы после сна/сегментов
    if ($ffmpegPath -and (Test-Path -LiteralPath $ffmpegPath)) {
        $ar = Run-FfmpegSimple $ffmpegPath @('-hide_banner', '-v', 'error', '-i', $filePath, '-vn', '-f', 'null', '-')
        $res.AudioScanDone = $true
        if ($ar.StdErr -and -not [string]::IsNullOrWhiteSpace($ar.StdErr)) {
            $ae = @($ar.StdErr -split '\r?\n' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique | Select-Object -First 8)
            $res.AudioErrors = $ae
        } elseif ($ar.ExitCode -ne 0) {
            $res.AudioErrors = @("ffmpeg exit code $($ar.ExitCode)")
        }
    }

    return [PSCustomObject]$res
}

function Format-TvDeepLines($deep, [string]$title) {
    $lines = New-Object System.Collections.Generic.List[string]
    if (-not $deep) { return $lines }
    $lines.Add("--- ГЛУБОКИЙ АНАЛИЗ ($title) ---")
    $lines.Add(("  Имя файла:      len={0} | скобки={1} | не-ASCII={2}" -f $deep.NameLen, $deep.HasBrackets, $deep.HasNonAscii))
    $lines.Add(("  Атомы MP4:      {0}" -f $deep.AtomOrder))
    $lines.Add(("  faststart:      moov_before_mdat={0} | moov_size={1} MB | moof/sidx={2}" -f $deep.MoovBeforeMdat, $deep.MoovSizeMB, $deep.HasMoofOrSidx))
    $lines.Add(("  Таблицы MP4:    stco={0} | co64={1} | mvhd_v={2} | mvhd_ts={3} | ctts={4} | sgpd={5} | sbgp={6}" -f $deep.StcoCount, $deep.Co64Count, $deep.MvhdVersion, $deep.MvhdTimescale, ($deep.CttsVersions -join ','), $deep.HasSgpd, $deep.HasSbgp))
    if ($deep.MvhdTimescale -ge 1000000 -or $deep.MvhdVersion -ge 1 -or $deep.HasElstV1) {
        $lines.Add("  [!] ВНИМАНИЕ:   64-битные заголовки (mvhd v$($deep.MvhdVersion) / elst v1=$($deep.HasElstV1) / mvhd_ts=$($deep.MvhdTimescale)) — старые Samsung ТВ (PS50C490 и др.) не открывают такие файлы! Лечится -movie_timescale 1000.")
    }
    if ($deep.ElstSummary -and $deep.ElstSummary.Count -gt 0) {
        $lines.Add(("  elst:           {0}" -f ($deep.ElstSummary -join ' | ')))
    }
    if ($deep.EsdsHex) { $lines.Add(("  esds (audio):   {0}" -f $deep.EsdsHex)) }
    if ($deep.AvcCHex) { $lines.Add(("  avcC (SPS/PPS): {0}" -f $deep.AvcCHex)) }
    if ($deep.SeamIssues -and $deep.SeamIssues.Count -gt 0) {
        $lines.Add(("  [!] Стыки/DTS ({0} точек): НАЙДЕНО {1} проблем!" -f $deep.SeamChecks, $deep.SeamIssues.Count))
        foreach ($si in $deep.SeamIssues) { $lines.Add("      $si") }
    } else {
        $lines.Add(("  Стыки/DTS:      OK ({0} проверенных точек, скачков и разрывов нет)" -f $deep.SeamChecks))
    }
    if ($deep.AudioScanDone) {
        if ($deep.AudioErrors -and $deep.AudioErrors.Count -gt 0) {
            $lines.Add(("  [!] Аудио-декод: НАЙДЕНЫ ОШИБКИ ({0}):" -f $deep.AudioErrors.Count))
            foreach ($ae in $deep.AudioErrors) { $lines.Add("      $ae") }
        } else {
            $lines.Add("  Аудио-декод:    OK (ошибок при полном декодировании аудио нет)")
        }
    }
    return $lines
}

function Invoke-TvLabMenu([string]$ffmpegPath, [string]$ffprobePath, [string]$ytDlpPath, [string]$defaultDir, $hw, $cfg) {
    while ($true) {
        Write-Host "`n=====================================================" -ForegroundColor DarkCyan
        Write-Host "  ТВ-диагностика и тест совместимости (флешка)" -ForegroundColor White
        Write-Host "=====================================================" -ForegroundColor DarkCyan
        Write-Host "  [1] Сравнить РАБОЧЕЕ видео и НЕРАБОЧЕЕ (полный отчёт ffprobe в .txt)"
        Write-Host "  [2] Создать набор из 8 коротких тестов (45 сек) для проверки на ТВ"
        Write-Host "  [3] Samsung PS50C490: быстрая починка готового файла БЕЗ пересжатия видео (MKV/AC3/MP3)"
        Write-Host "  [0] Назад"
        $mode = Read-Host "Ваш выбор [Enter = 1]"
        if ([string]::IsNullOrWhiteSpace($mode)) { $mode = '1' }
        if ($mode -eq '0') { return }

        if ($mode -eq '1') {
            Write-Host "`nПеретащите РАБОЧЕЕ видео (которое телевизор открывает) и нажмите Enter:" -ForegroundColor Green
            $goodPath = (Read-Host "Рабочий файл").Trim().Trim('"').Trim("'")
            if (-not $goodPath -or -not (Test-Path -LiteralPath $goodPath)) {
                Write-Warn "Файл не найден: $goodPath"
                continue
            }
            Write-Host "Перетащите НЕРАБОЧЕЕ видео (или Enter чтобы проверить только рабочее):" -ForegroundColor Yellow
            $badPath = (Read-Host "Нерабочий файл").Trim().Trim('"').Trim("'")
            $good = Get-TvProbeDetails $ffprobePath $goodPath
            $bad  = if ($badPath -and (Test-Path -LiteralPath $badPath)) { Get-TvProbeDetails $ffprobePath $badPath } else { $null }

            $report = New-Object System.Collections.Generic.List[string]
            $report.Add("YouTube Downloader $scriptVersion — Отчёт совместимости с ТВ")
            $report.Add("Дата: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')")
            $report.Add("")
            foreach ($ln in (Format-TvProbeLines $good 'РАБОЧЕЕ')) { $report.Add($ln) }
            if ($bad) {
                $report.Add("")
                foreach ($ln in (Format-TvProbeLines $bad 'НЕРАБОЧЕЕ')) { $report.Add($ln) }
                $report.Add("")
                $report.Add("=== КЛЮЧЕВЫЕ ОТЛИЧИЯ ===")
                $cmpFields = @(
                    @{ Key = 'Over4GB';       Name = 'Размер > 4 ГБ' },
                    @{ Key = 'MajorBrand';    Name = 'major_brand' },
                    @{ Key = 'CompatBrands';  Name = 'compatible_brands' },
                    @{ Key = 'VCodec';        Name = 'Видео-кодек' },
                    @{ Key = 'VMimeCodec';    Name = 'mime_codec_string' },
                    @{ Key = 'VProfile';      Name = 'Профиль H.264' },
                    @{ Key = 'VLevel';        Name = 'Уровень H.264' },
                    @{ Key = 'VPixFmt';       Name = 'pix_fmt' },
                    @{ Key = 'Resolution';    Name = 'Разрешение' },
                    @{ Key = 'VHasBFrames';   Name = 'B-frames (has_b_frames)' },
                    @{ Key = 'VRefs';         Name = 'refs' },
                    @{ Key = 'VRFrameRate';   Name = 'r_frame_rate' },
                    @{ Key = 'VAvgFrameRate'; Name = 'avg_frame_rate' },
                    @{ Key = 'VTimeBase';     Name = 'video time_base' },
                    @{ Key = 'VBitRate';      Name = 'Битрейт видео' },
                    @{ Key = 'VColorSpace';   Name = 'color_space' },
                    @{ Key = 'VColorRange';   Name = 'color_range' },
                    @{ Key = 'VIsAvc';        Name = 'is_avc' },
                    @{ Key = 'VNalLen';       Name = 'nal_length_size' },
                    @{ Key = 'ACodec';        Name = 'Аудио-кодек' },
                    @{ Key = 'AProfile';      Name = 'Профиль аудио' },
                    @{ Key = 'ASampleRate';   Name = 'Частота аудио' },
                    @{ Key = 'AChannels';     Name = 'Каналы аудио' },
                    @{ Key = 'ATimeBase';     Name = 'audio time_base' },
                    @{ Key = 'FirstPktDts';   Name = 'DTS 1-го кадра' }
                )
                $diffCount = 0
                foreach ($cf in $cmpFields) {
                    $gv = [string]$good.($cf.Key)
                    $bv = [string]$bad.($cf.Key)
                    if ($gv -ne $bv) {
                        $diffCount++
                        $report.Add(("  [!] {0}: рабочее='{1}'  VS  нерабочее='{2}'" -f $cf.Name, $gv, $bv))
                    }
                }
                if ($diffCount -eq 0) { $report.Add("  Видимых отличий в заголовках не найдено — смотрим глубокий разбор атомов MP4, стыков и аудио ниже.") }
            }

            Write-Host "`n  Запускаю глубокий анализ MP4-атомов, стыков сегментов (0/300/600/900с/центр/конец) и декод аудио..." -ForegroundColor Cyan
            $gDur = if ($good -and $good.DurationSec -gt 0) { [double]$good.DurationSec } else { 0.0 }
            $deepGood = Get-TvDeepStructure $ffmpegPath $ffprobePath $goodPath $gDur
            $report.Add("")
            foreach ($ln in (Format-TvDeepLines $deepGood 'РАБОЧЕЕ')) { $report.Add($ln) }
            $deepBad = $null
            if ($bad) {
                $bDur = if ($bad -and $bad.DurationSec -gt 0) { [double]$bad.DurationSec } else { 0.0 }
                $deepBad = Get-TvDeepStructure $ffmpegPath $ffprobePath $badPath $bDur
                $report.Add("")
                foreach ($ln in (Format-TvDeepLines $deepBad 'НЕРАБОЧЕЕ')) { $report.Add($ln) }
                $report.Add("")
                $report.Add("=== ОТЛИЧИЯ ГЛУБОКОЙ СТРУКТУРЫ ===")
                $dDiff = 0
                if ($deepGood.HasBrackets -ne $deepBad.HasBrackets) { $dDiff++; $report.Add("  [!] Скобки в имени файла: рабочее='$($deepGood.HasBrackets)' VS нерабочее='$($deepBad.HasBrackets)'") }
                if ($deepGood.MoovBeforeMdat -ne $deepBad.MoovBeforeMdat) { $dDiff++; $report.Add("  [!] faststart (moov перед mdat): рабочее='$($deepGood.MoovBeforeMdat)' VS нерабочее='$($deepBad.MoovBeforeMdat)'") }
                if ($deepGood.MoovSizeMB -ne $deepBad.MoovSizeMB) { $dDiff++; $report.Add("  [!] Размер moov: рабочее='$($deepGood.MoovSizeMB) MB' VS нерабочее='$($deepBad.MoovSizeMB) MB'") }
                if ($deepGood.MvhdTimescale -ne $deepBad.MvhdTimescale) { $dDiff++; $report.Add("  [!] mvhd timescale: рабочее='$($deepGood.MvhdTimescale)' VS нерабочее='$($deepBad.MvhdTimescale)'") }
                if ($deepGood.StcoCount -ne $deepBad.StcoCount -or $deepGood.Co64Count -ne $deepBad.Co64Count) { $dDiff++; $report.Add("  [!] stco/co64: рабочее='$($deepGood.StcoCount)/$($deepGood.Co64Count)' VS нерабочее='$($deepBad.StcoCount)/$($deepBad.Co64Count)'") }
                if (($deepGood.ElstSummary -join '|') -ne ($deepBad.ElstSummary -join '|')) { $dDiff++; $report.Add("  [!] Разные elst (edit lists)!") }
                if ($deepGood.EsdsHex -ne $deepBad.EsdsHex) { $dDiff++; $report.Add("  [!] Разные esds (audio config): рабочее='$($deepGood.EsdsHex)' VS нерабочее='$($deepBad.EsdsHex)'") }
                if ($deepGood.AvcCHex -ne $deepBad.AvcCHex) { $dDiff++; $report.Add("  [!] Разные avcC (SPS/PPS)!") }
                if ($deepGood.SeamIssues.Count -ne $deepBad.SeamIssues.Count) { $dDiff++; $report.Add("  [!] Проблемы на стыках/DTS: рабочее=$($deepGood.SeamIssues.Count) VS нерабочее=$($deepBad.SeamIssues.Count)") }
                if ($deepGood.AudioErrors.Count -ne $deepBad.AudioErrors.Count) { $dDiff++; $report.Add("  [!] Ошибки декодирования аудио: рабочее=$($deepGood.AudioErrors.Count) VS нерабочее=$($deepBad.AudioErrors.Count)") }
                if ($dDiff -eq 0) { $report.Add("  Глубоких отличий не обнаружено.") }
            }

            Write-Host ""
            foreach ($ln in $report) {
                if ($ln -match '^=== |^--- ') { Write-Host $ln -ForegroundColor Cyan }
                elseif ($ln -match '\[!\]') { Write-Host $ln -ForegroundColor Yellow }
                else { Write-Host $ln -ForegroundColor Gray }
            }

            $repOutDir = if ($defaultDir -and (Test-Path -LiteralPath $defaultDir)) { $defaultDir } else { Split-Path -Parent $goodPath }
            $repPath = Join-Path $repOutDir '_tv_compare_report.txt'
            $fullReport = New-Object System.Collections.Generic.List[string]
            foreach ($ln in $report) { $fullReport.Add($ln) }
            $fullReport.Add("")
            $fullReport.Add("--- RAW FFPROBE (РАБОЧЕЕ) ---")
            $fullReport.Add($good.RawJson)
            if ($bad) {
                $fullReport.Add("")
                $fullReport.Add("--- RAW FFPROBE (НЕРАБОЧЕЕ) ---")
                $fullReport.Add($bad.RawJson)
            }
            [System.IO.File]::WriteAllLines($repPath, $fullReport, (New-Object System.Text.UTF8Encoding -ArgumentList @($false)))
            Write-Ok "`nПолный отчёт сохранён: $repPath"
            Write-Host "Скопируйте верхний блок (до RAW FFPROBE) и пришлите мне — сразу точно скажу причину." -ForegroundColor DarkGray
            continue
        }

        if ($mode -eq '2') {
            Write-Host "`nИсточник для короткого тестового фрагмента (45 сек):" -ForegroundColor White
            Write-Host "  [1] Взять кусок из локального видеофайла (быстро, за ~2 сек — РЕКОМЕНДУЕТСЯ)"
            Write-Host "  [2] Скачать 50 сек из ссылки YouTube (нужен интернет/прокси)"
            $srcRaw = (Read-Host "Ваш выбор [Enter = 1] (можно сразу вставить ссылку или путь к файлу)").Trim()
            $preUrl = ""
            $preFile = ""
            if ([string]::IsNullOrWhiteSpace($srcRaw)) {
                $srcChoice = '1'
            } elseif ($srcRaw -match '^https?://') {
                $srcChoice = '2'
                $preUrl = $srcRaw
            } elseif ($srcRaw -notin @('1', '2') -and (Test-Path -LiteralPath ($srcRaw.Trim('"').Trim("'")))) {
                $srcChoice = '1'
                $preFile = $srcRaw.Trim('"').Trim("'")
            } else {
                $srcChoice = $srcRaw
            }

            $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
            $baseDir = if ($defaultDir -and (Test-Path -LiteralPath $defaultDir)) { $defaultDir } else { $scriptDir }
            $packDir = Join-Path $baseDir "_tv_test_pack_$stamp"
            New-Item -ItemType Directory -Path $packDir -Force | Out-Null
            $srcClip = Join-Path $packDir '_src_45s.mkv'
            $gotClip = $false

            if ($srcChoice -eq '2') {
                $ytUrl = if ($preUrl) { $preUrl } else { (Read-Host "Вставьте ссылку на YouTube видео").Trim() }
                if (-not $ytUrl) {
                    Remove-Item -LiteralPath $packDir -Recurse -Force -ErrorAction SilentlyContinue
                    continue
                }
                $tempMihomo = $null
                $proxyForTest = ""
                if ($cfg -and $cfg.ProxyMode -eq 'mihomo_sub' -and $cfg.SubUrl) {
                    if ($script:mihomoSession -and $script:mihomoSession.ProxyUrl) {
                        $proxyForTest = $script:mihomoSession.ProxyUrl
                    } else {
                        Write-Info "  Запускаю автоподбор прокси Mihomo для тестового скачивания..."
                        $tempMihomo = Start-MihomoAutoProxy $cfg.SubUrl $cfg.ProxySwitchStep ($cfg.BgProxySearch -ne $false)
                        if ($tempMihomo -and $tempMihomo.ProxyUrl) {
                            $proxyForTest = $tempMihomo.ProxyUrl
                        } else {
                            Write-Warn "  Mihomo не запустился — пробую без прокси (и без cookies)."
                        }
                    }
                } elseif ($cfg -and $cfg.ProxyMode -eq 'local' -and $cfg.ProxyUrl) {
                    $proxyForTest = $cfg.ProxyUrl
                }

                try {
                    $clients = @('', 'youtube:player_client=android_vr', 'youtube:player_client=ios', 'youtube:player_client=web_safari,default', 'youtube:player_client=mweb,tv', 'youtube:player_client=tv,web_embedded')
                    $sections = @('*00:01:00-00:01:50', '*00:00:00-00:00:50')
                    foreach ($secRng in $sections) {
                        if ($gotClip) { break }
                        foreach ($cli in $clients) {
                            $cliLbl = if ($cli) { ($cli -replace '^youtube:player_client=', '') } else { 'авто' }
                            Write-Info "  Скачиваю кусок $secRng (клиент: $cliLbl)..."
                            $ytArgs = @('--no-playlist', '--remote-components', 'ejs:github', '--download-sections', $secRng, '-f', 'bv*[height<=1080][dynamic_range!=HDR10][vcodec^=avc1]+ba[ext=m4a]/bv*[height<=1080]+ba/b[height<=1080]/bv*+ba/b', '--merge-output-format', 'mkv', '-o', $srcClip)
                            if ($proxyForTest) { $ytArgs += @('--proxy', $proxyForTest) }
                            if ($cli) { $ytArgs += @('--extractor-args', $cli) }
                            if ($cfg -and $cfg.ProxyMode -ne 'mihomo_sub') {
                                if ($cfg.CookieMode -eq 'file' -and $cfg.CookieFile -and (Test-Path -LiteralPath $cfg.CookieFile)) {
                                    $ytArgs += @('--cookies', $cfg.CookieFile)
                                } elseif ($cfg.CookieMode -eq 'browser' -and $cfg.CookieBrowser) {
                                    $ytArgs += @('--cookies-from-browser', $cfg.CookieBrowser)
                                }
                            }
                            $ytArgs += @('--', $ytUrl)
                            & $ytDlpPath @ytArgs
                            if ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $srcClip) -and (Get-Item -LiteralPath $srcClip).Length -gt 0) {
                                $gotClip = $true
                                break
                            }
                        }
                    }
                } finally {
                    if ($tempMihomo) { Stop-MihomoAutoProxy $tempMihomo }
                }
            } else {
                $inFile = if ($preFile) { $preFile } else { (Read-Host "Перетащите локальное видео (желательно исходник или _tmp_)").Trim().Trim('"').Trim("'") }
                if (-not $inFile -or -not (Test-Path -LiteralPath $inFile)) {
                    Write-Warn "Файл не найден: $inFile"
                    Remove-Item -LiteralPath $packDir -Recurse -Force -ErrorAction SilentlyContinue
                    continue
                }
                $inProbe = Get-TvProbeDetails $ffprobePath $inFile
                $startS = if ($inProbe -and $inProbe.DurationSec -gt 90) { 30.0 } else { 0.0 }
                $durS   = if ($inProbe -and $inProbe.DurationSec -gt 10) { [Math]::Min(45.0, $inProbe.DurationSec - $startS) } else { 45.0 }
                Write-Info ("  Вырезаю тестовый фрагмент {0:0}с (с {1}) без пересжатия..." -f $durS, (Format-SecClock $startS))
                $cutArgs = @('-hide_banner', '-y', '-loglevel', 'error', '-ss', [string]::Format([System.Globalization.CultureInfo]::InvariantCulture, '{0:0.###}', $startS), '-i', $inFile, '-t', [string]::Format([System.Globalization.CultureInfo]::InvariantCulture, '{0:0.###}', $durS), '-c', 'copy', '-avoid_negative_ts', 'make_zero', $srcClip)
                $cutR = Run-FfmpegSimple $ffmpegPath $cutArgs
                if ($cutR.ExitCode -eq 0 -and (Test-Path -LiteralPath $srcClip) -and (Get-Item -LiteralPath $srcClip).Length -gt 0) {
                    $gotClip = $true
                } else {
                    Write-Err "  Не удалось вырезать фрагмент: $($cutR.StdErr)"
                }
            }

            if (-not $gotClip) {
                Remove-Item -LiteralPath $packDir -Recurse -Force -ErrorAction SilentlyContinue
                Write-Err "Не удалось подготовить тестовый фрагмент. Быстрее всего выбрать [1] и перетащить любой уже скачанный файл с диска."
                continue
            }

            $clipInfo = Get-TvProbeDetails $ffprobePath $srcClip
            $aCopyOrEnc = if ($clipInfo -and $clipInfo.ACodec -eq 'aac') { @('-c:a', 'copy') } else { @('-c:a', 'aac', '-profile:a', 'aac_low', '-ac', '2', '-ar', '48000', '-b:a', '192k') }
            $aForceAac  = @('-c:a', 'aac', '-profile:a', 'aac_low', '-ac', '2', '-ar', '48000', '-b:a', '192k')
            $hasAmf = ($hw -and $hw.AvailableHw -and (@($hw.AvailableHw | Where-Object { $_.Mode -eq 'amf' }).Count -gt 0))

            Write-Host "`nГенерирую тестовые ролики в $packDir ...`n" -ForegroundColor White
            $results = New-Object System.Collections.Generic.List[object]

            $cfrBtArgs = @('-fps_mode', 'cfr', '-color_primaries', 'bt709', '-color_trc', 'bt709', '-colorspace', 'bt709')
            $isomMux   = @('-video_track_timescale', '15360') + (Get-MovieTimescaleArgs $ffmpegPath) + @('-movflags', '+faststart')

            if ($hasAmf) {
                $results.Add((Invoke-TvTestVariant -FfmpegPath $ffmpegPath -FfprobePath $ffprobePath -SrcClip $srcClip -OutFile (Join-Path $packDir '01_amf_single_cqp26_isom_15360.mp4') -Label '01: 1 проход, AMF cqp26 (isom, CFR 30/1, tb=15360, bt709) — проверка avc1.640428' -VideoArgs ($cfrBtArgs + @('-c:v','h264_amf','-profile:v','high','-level:v','4.0','-rc','cqp','-qp_i','26','-qp_p','26','-quality','balanced','-pix_fmt','nv12')) -AudioArgs $aCopyOrEnc -MuxArgs $isomMux))
                $results.Add((Invoke-TvTestVariant -FfmpegPath $ffmpegPath -FfprobePath $ffprobePath -SrcClip $srcClip -OutFile (Join-Path $packDir '02_amf_single_vbr_peak_isom_15360.mp4') -Label '02: 1 проход, AMF VBR Peak (isom, CFR, tb=15360, bt709)' -VideoArgs ($cfrBtArgs + @('-c:v','h264_amf','-profile:v','high','-level:v','4.0','-rc','vbr_peak','-quality','balanced','-b:v','3000k','-maxrate','4000k','-bufsize','6000k','-preanalysis','0','-pix_fmt','nv12')) -AudioArgs $aCopyOrEnc -MuxArgs $isomMux))
                $results.Add((Invoke-TvTestVariant -FfmpegPath $ffmpegPath -FfprobePath $ffprobePath -SrcClip $srcClip -OutFile (Join-Path $packDir '03_amf_single_main40_isom_15360.mp4') -Label '03: 1 проход, AMF Main@L4.0 (isom, CFR, tb=15360) — без High-профиля' -VideoArgs ($cfrBtArgs + @('-c:v','h264_amf','-profile:v','main','-level:v','4.0','-rc','cqp','-qp_i','26','-qp_p','26','-quality','balanced','-pix_fmt','nv12')) -AudioArgs $aCopyOrEnc -MuxArgs $isomMux))
                $results.Add((Invoke-TvTestVariant -FfmpegPath $ffmpegPath -FfprobePath $ffprobePath -SrcClip $srcClip -OutFile (Join-Path $packDir '04_amf_single_qvbr_bf2_isom_15360.mp4') -Label '04: 1 проход, AMF QVBR + bf=2 (isom, CFR, tb=15360)' -VideoArgs ($cfrBtArgs + @('-c:v','h264_amf','-profile:v','high','-level:v','4.0','-quality','balanced','-rc','qvbr','-qvbr_quality_level','23','-bf','2','-b:v','3000k','-maxrate','4000k','-bufsize','6000k','-preanalysis','0','-pix_fmt','nv12')) -AudioArgs $aCopyOrEnc -MuxArgs $isomMux))
            } else {
                Write-Warn "  [!] GPU AMD AMF не найден — AMF-тесты 01..04 пропущены."
            }

            $results.Add((Invoke-TvTestVariant -FfmpegPath $ffmpegPath -FfprobePath $ffprobePath -SrcClip $srcClip -OutFile (Join-Path $packDir '05_x264_exact_working_clone.mp4') -Label '05: 1 проход, CPU libx264 High@L4.0 (ТОЧНЫЙ клон рабочего файла!)' -VideoArgs ($cfrBtArgs + @('-c:v','libx264','-profile:v','high','-level:v','4.0','-preset','veryfast','-crf','23','-maxrate','3800k','-bufsize','7600k','-pix_fmt','yuv420p')) -AudioArgs $aCopyOrEnc -MuxArgs $isomMux))

            if ($hasAmf) {
                $results.Add((Invoke-TvTestVariant -FfmpegPath $ffmpegPath -FfprobePath $ffprobePath -SrcClip $srcClip -OutFile (Join-Path $packDir '06_seg_ts_concat_amf_isom_15360.mp4') -Label '06: сегменты .ts (3x15с) + AMF + isom + tb=15360' -VideoArgs ($cfrBtArgs + @('-c:v','h264_amf','-profile:v','high','-level:v','4.0','-rc','cqp','-qp_i','26','-qp_p','26','-quality','balanced','-pix_fmt','nv12')) -AudioArgs $aCopyOrEnc -MuxArgs $isomMux -UseSegments $true -SegExt 'ts'))
                $results.Add((Invoke-TvTestVariant -FfmpegPath $ffmpegPath -FfprobePath $ffprobePath -SrcClip $srcClip -OutFile (Join-Path $packDir '07_seg_mp4_concat_amf_isom_15360.mp4') -Label '07: сегменты .mp4 (3x15с) + AMF + isom + tb=15360 (без .ts/adtstoasc)' -VideoArgs ($cfrBtArgs + @('-c:v','h264_amf','-profile:v','high','-level:v','4.0','-rc','cqp','-qp_i','26','-qp_p','26','-quality','balanced','-pix_fmt','nv12')) -AudioArgs $aCopyOrEnc -MuxArgs $isomMux -UseSegments $true -SegExt 'mp4'))
            } else {
                $results.Add((Invoke-TvTestVariant -FfmpegPath $ffmpegPath -FfprobePath $ffprobePath -SrcClip $srcClip -OutFile (Join-Path $packDir '06_seg_ts_concat_x264_isom_15360.mp4') -Label '06: сегменты .ts (3x15с) + libx264 + isom + tb=15360' -VideoArgs ($cfrBtArgs + @('-c:v','libx264','-profile:v','high','-level:v','4.0','-preset','veryfast','-crf','23','-maxrate','3800k','-bufsize','7600k','-pix_fmt','yuv420p')) -AudioArgs $aForceAac -MuxArgs $isomMux -UseSegments $true -SegExt 'ts'))
                $results.Add((Invoke-TvTestVariant -FfmpegPath $ffmpegPath -FfprobePath $ffprobePath -SrcClip $srcClip -OutFile (Join-Path $packDir '07_seg_mp4_concat_x264_isom_15360.mp4') -Label '07: сегменты .mp4 (3x15с) + libx264 + isom + tb=15360' -VideoArgs ($cfrBtArgs + @('-c:v','libx264','-profile:v','high','-level:v','4.0','-preset','veryfast','-crf','23','-maxrate','3800k','-bufsize','7600k','-pix_fmt','yuv420p')) -AudioArgs $aForceAac -MuxArgs $isomMux -UseSegments $true -SegExt 'mp4'))
            }
            $results.Add((Invoke-TvTestVariant -FfmpegPath $ffmpegPath -FfprobePath $ffprobePath -SrcClip $srcClip -OutFile (Join-Path $packDir '08_seg_mp4_concat_x264_clone.mp4') -Label '08: сегменты .mp4 (3x15с) + libx264 клон рабочего + isom + tb=15360' -VideoArgs ($cfrBtArgs + @('-c:v','libx264','-profile:v','high','-level:v','4.0','-preset','veryfast','-crf','23','-maxrate','3800k','-bufsize','7600k','-pix_fmt','yuv420p')) -AudioArgs $aCopyOrEnc -MuxArgs $isomMux -UseSegments $true -SegExt 'mp4'))

            if (Test-Path -LiteralPath $srcClip) { Remove-Item -LiteralPath $srcClip -Force -ErrorAction SilentlyContinue }

            $readmeLines = New-Object System.Collections.Generic.List[string]
            $readmeLines.Add("ТЕСТОВЫЙ НАБОР ДЛЯ ТЕЛЕВИЗОРА ($scriptVersion)")
            $readmeLines.Add("Скопируйте все .mp4 на флешку и отметьте, какие открываются (+) и какие нет (-):")
            $readmeLines.Add("")
            foreach ($res in $results) {
                if ($res.Ok) {
                    $readmeLines.Add("[ ] $($res.File) — $($res.Label)")
                    $readmeLines.Add("      $($res.Summary)")
                } else {
                    $readmeLines.Add("[пропущен] $($res.File) — $($res.Error)")
                }
            }
            $readmePath = Join-Path $packDir 'README_ТЕСТ_НА_ТВ.txt'
            [System.IO.File]::WriteAllLines($readmePath, $readmeLines, (New-Object System.Text.UTF8Encoding -ArgumentList @($false)))
            Write-Ok "`n[ГОТОВО] Набор сохранён в: $packDir"
            Write-Host "  Инструкция и список: $readmePath" -ForegroundColor Gray
            Write-Host "  Напишите номера, какие открылись на ТВ (например: 01, 02, 04, 05) — настроим скрипт ровно под них!" -ForegroundColor Cyan
        } elseif ($mode -eq '3') {
            Write-Host "`n=====================================================" -ForegroundColor DarkCyan
            Write-Host "  Samsung PS50C490 (T-VAL4DEUC): переупаковка БЕЗ пересжатия видео" -ForegroundColor White
            Write-Host "=====================================================" -ForegroundColor DarkCyan
            Write-Host "  Видеопоток копируется 1:1 (-c:v copy) — качество не меняется, работает в 50-100x быстрее." -ForegroundColor Gray
            Write-Host "  Файлы получают короткие латинские имена без скобок [4K]." -ForegroundColor DarkGray
            $srcPath = (Read-Host "`nПеретащите НЕРАБОЧИЙ файл (например, готовый .mp4) и нажмите Enter").Trim().Trim('"').Trim("'")
            if (-not $srcPath -or -not (Test-Path -LiteralPath $srcPath)) {
                Write-Warn "Файл не найден: $srcPath"
                continue
            }
            $srcItem = Get-Item -LiteralPath $srcPath
            $srcGB = [Math]::Round($srcItem.Length / 1GB, 2)
            $outParent = Split-Path -Parent $srcPath
            $freeGB = Get-FreeSpaceGB $outParent
            Write-Host "  Файл: $srcGB ГиБ | Свободно на диске: $freeGB ГиБ" -ForegroundColor Gray
            Write-Host "`n  Что сделать?" -ForegroundColor White
            Write-Host "    [4] МГНОВЕННО починить MP4 1:1 (movie_timescale=1000, elst v0 32-bit, faststart, без [4K]) — ~20 сек!" -ForegroundColor Green
            Write-Host "    [1] Сразу весь файл -> MKV + AC3 192k (запасной вариант для PS50C490, ~1 мин)"
            Write-Host "    [2] Короткий тест (45 сек, ~60 МБ): все 4 варианта (MKV/MP4 + AAC/AC3/MP3) за 5 сек!"
            Write-Host "    [3] Сразу весь файл -> все 4 варианта (нужно ~$([Math]::Round($srcGB * 4.2, 1)) ГиБ свободно)"
            Write-Host "    [0] Назад"
            $sub = (Read-Host "  Ваш выбор [Enter = 4]").Trim()
            if ([string]::IsNullOrWhiteSpace($sub)) { $sub = '4' }
            if ($sub -eq '0') { continue }

            $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
            $fixDir = Join-Path $outParent ("_ps50c490_fix_" + $stamp)
            New-Item -ItemType Directory -Path $fixDir -Force | Out-Null

            $mtFix = Get-MovieTimescaleArgs $ffmpegPath
            $cleanStem = (($srcItem.BaseName -replace '[\[\]]', '') -replace '\s+', ' ').Trim()
            if ([string]::IsNullOrWhiteSpace($cleanStem)) { $cleanStem = 'video' }
            $mp4FixName = "${cleanStem}_tv32bit.mp4"
            $trimArgs = if ($sub -eq '2') { @('-t', '45') } else { @() }
            $variants = @(
                @{ Id = '1'; File = '01_copy_aac.mkv'; Label = 'MKV + копия AAC (проверка парсера MP4)'; Args = @('-c', 'copy') },
                @{ Id = '2'; File = '02_ac3_192k.mkv'; Label = 'MKV + AC3 192k stereo 48kHz (родной Dolby Digital для PS50C490)'; Args = @('-c:v', 'copy', '-c:a', 'ac3', '-ac', '2', '-ar', '48000', '-b:a', '192k') },
                @{ Id = '3'; File = '03_mp3_192k.mp4'; Label = 'MP4 + MP3 192k stereo 44.1kHz (elst v0 32-bit)'; Args = @('-c:v', 'copy', '-c:a', 'libmp3lame', '-ac', '2', '-ar', '44100', '-b:a', '192k') + $mtFix + @('-movflags', '+faststart') },
                @{ Id = '4'; File = '04_ac3_192k.mp4'; Label = 'MP4 + AC3 192k stereo 48kHz (elst v0 32-bit)'; Args = @('-c:v', 'copy', '-c:a', 'ac3', '-ac', '2', '-ar', '48000', '-b:a', '192k') + $mtFix + @('-movflags', '+faststart') }
            )
            $mp4FixVariant = @{ Id = '0'; File = $mp4FixName; Label = 'MP4 1:1 (movie_timescale=1000, mvhd/elst v0 32-bit, faststart, без пересжатия)'; Args = @('-c', 'copy', '-video_track_timescale', '15360') + $mtFix + @('-movflags', '+faststart') }
            $runList = if ($sub -eq '4') { @($mp4FixVariant) } elseif ($sub -eq '1') { @($variants[1]) } else { $variants }
            if ($sub -eq '3' -and $freeGB -ge 0 -and $freeGB -lt ($srcGB * 4.1)) {
                Write-Warn "  [!] На диске может не хватить места ($freeGB ГиБ) для всех 4 полных копий. Продолжаю по очереди."
            }

            Write-Host "`n  Папка результата: $fixDir`n" -ForegroundColor Cyan
            $okCount = 0
            foreach ($v in $runList) {
                $outF = Join-Path $fixDir $v.File
                Write-Host "  -> $($v.File) — $($v.Label) ..." -ForegroundColor Cyan
                $ffArgs = @('-hide_banner', '-y', '-loglevel', 'error', '-i', $srcPath) + $trimArgs + $v.Args + @($outF)
                $r = Run-FfmpegSimple $ffmpegPath $ffArgs
                if ($r.ExitCode -eq 0 -and (Test-Path -LiteralPath $outF) -and (Get-Item -LiteralPath $outF).Length -gt 0) {
                    $szMB = [Math]::Round((Get-Item -LiteralPath $outF).Length / 1MB, 1)
                    Write-Ok "     [OK] $szMB МБ"
                    $okCount++
                } else {
                    if (Test-Path -LiteralPath $outF) { Remove-Item -LiteralPath $outF -Force -ErrorAction SilentlyContinue }
                    $eTxt = if ($r.StdErr) { ($r.StdErr -replace '[\r\n]+', ' ').Trim() } else { "код $($r.ExitCode)" }
                    Write-Warn "     [ОШИБКА] $eTxt"
                }
            }
            if ($okCount -gt 0) {
                Write-Ok "`n  Готово ($okCount/$($runList.Count))! Оригинал не тронут. Скопируйте папку на флешку:"
                Write-Host "  $fixDir" -ForegroundColor White
                if ($sub -eq '2') {
                    Write-Host "  Как только проверите 45-секундные файлы, запустите [3] -> [4] (или [1] для MKV+AC3)." -ForegroundColor Gray
                }
            } else {
                Write-Err "`n  Не удалось создать ни одного файла."
                Remove-Item -LiteralPath $fixDir -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Clear-Host
Write-Host "=====================================================" -ForegroundColor DarkCyan
Write-Host "   YouTube Downloader $scriptVersion (TV 1080p 30fps)" -ForegroundColor White
Write-Host "=====================================================" -ForegroundColor DarkCyan
Write-Host ""

# 1. Чекап и автоустановка yt-dlp / ffmpeg / deno
$dep = Invoke-DependencyCheck
$workerExtraPath = (@($dep.YtDlpDir, $dep.FfmpegDir, $dep.JsDir) | Where-Object { $_ } | Select-Object -Unique) -join ';'

# 1b. Проверка возможностей ноутбука (аппаратные кодировщики H.264)
$hw = Get-HardwareProfile $dep.FfmpegPath

$jsArgs = @("--remote-components", "ejs:github", "--retries", "5", "--socket-timeout", "30")
if ($dep.JsMode -eq "node") { $jsArgs += @("--js-runtimes", "node") }

# 2. Загрузка сохранённых настроек или первичная настройка
$cfg = Load-Settings
if ($cfg) {
    if ($cfg.ProxyMode -eq "mihomo_sub") {
        if ($cfg.CookieMode -ne "none" -or $cfg.CookieFile -or $cfg.CookieBrowser) {
            $cfg.CookieMode = "none"
            $cfg.CookieFile = ""
            $cfg.CookieBrowser = ""
            Save-Settings $cfg
        }
        Write-Warn "`n[Безопасность] Включён перебор серверов из подписки — cookies принудительно отключены."
    } else {
        $autoCookies = Find-BestCookiesFile
        if ($cfg.CookieMode -eq "file") {
            if ($cfg.CookieFile -eq "" -or -not (Test-Path -LiteralPath $cfg.CookieFile)) {
                Write-Warn "`nСохранённый cookies.txt не найден: $($cfg.CookieFile)"
                if ($autoCookies) {
                    $cfg.CookieFile = $autoCookies
                    Save-Settings $cfg
                    Write-Ok "Автоматически подхвачен файл cookies: $autoCookies"
                } else {
                    $cfg.CookieMode = "none"
                    $cfg.CookieFile = ""
                }
            } else {
                $ckCheck = Test-YouTubeCookiesFile $cfg.CookieFile
                if (-not $ckCheck.HasYoutube) {
                    Write-Err "`n[ВНИМАНИЕ] В сохранённом файле НЕТ cookies youtube.com!"
                    Write-Host "  Файл: $($cfg.CookieFile)" -ForegroundColor DarkRed
                    Write-Warn "  $($ckCheck.Reason)"
                    if ($autoCookies) {
                        $sw = Read-Host "  Заменить на найденный $autoCookies ? (Y/N) [Enter = Y]"
                        if ($sw -notmatch '^(n|N|н|Н|no|нет)$') {
                            $cfg.CookieFile = $autoCookies
                            Save-Settings $cfg
                        }
                    }
                } elseif (-not $ckCheck.HasLogin) {
                    Write-Warn "`n[ВНИМАНИЕ] $($ckCheck.Reason)"
                }
            }
        } elseif ($cfg.CookieMode -eq "none" -and $autoCookies) {
            Write-Info "`nОбнаружен файл с cookies YouTube: $autoCookies"
            $useFound = Read-Host "Подключить его автоматически? (Y/N) [Enter = Y]"
            if ($useFound -notmatch '^(n|N|н|Н|no|нет)$') {
                $cfg.CookieMode = "file"
                $cfg.CookieFile = $autoCookies
                Save-Settings $cfg
            }
        }
    }

    # Автопредложение ускорить конвертацию, если найден быстрый аппаратный кодировщик или стоит медленный пресет CPU
    if ($cfg.TvMode) {
        $curEnc = Resolve-EncoderChoice $cfg $hw
        if (-not $curEnc.IsHw -and $hw.AvailableHw.Count -gt 0) {
            Write-Ok "`n[УСКОРЕНИЕ] Найден аппаратный кодировщик: $($hw.Best.Label) ($($hw.Best.Codec)) — $($hw.Best.Hint)!"
            $swEnc = Read-Host "Переключиться на него для быстрой конвертации? (Y/N) [Enter = Y]"
            if ($swEnc -notmatch '^(n|N|н|Н|no|нет)$') {
                $cfg.EncoderMode = "auto"
                $cfg.UseNvenc = ($hw.Best.Mode -eq "nvenc")
                Save-Settings $cfg
            }
        } elseif (-not $curEnc.IsHw -and $cfg.CpuPreset -eq "fast") {
            Write-Info "`n[УСКОРЕНИЕ] Сейчас выбран медленный пресет CPU (fast)."
            $swPre = Read-Host "Ускорить конвертацию? [1 = superfast (~2x быстрее) | 2 = veryfast (~1.6x) | Enter = оставить fast]"
            if ($swPre -eq "1") {
                $cfg.CpuPreset = "superfast"
                Save-Settings $cfg
            } elseif ($swPre -eq "2") {
                $cfg.CpuPreset = "veryfast"
                Save-Settings $cfg
            }
        }
    }

    # Предложение включить Бережный режим для старых конфигов без этого поля
    if ($cfg.TvMode -and -not $cfg.GentleMode) {
        Write-Ok "`n[БЕРЕЖНЫЙ РЕЖИМ] Спрашивать перед снижением качества или конвертацией:"
        Write-Host "  Если на YouTube нет точного 1080p30, скрипт ничего не подменит сам — покажет варианты и спросит." -ForegroundColor Gray
        $gmAns = Read-Host "Включить? [1 = Бережный (спрашивать) | 2 = Всегда конвертировать | Enter = 1]"
        if ($gmAns -eq "2") {
            $cfg.GentleMode = "convert"
        } else {
            $cfg.GentleMode = "ask"
        }
        $cfg.LowPowerConvert = $true
        Save-Settings $cfg
    }

    while ($true) {
        Show-SettingsSummary $cfg $hw
        Write-Host "  [Enter] Начать загрузку (ссылки / плейлист / .txt)" -ForegroundColor Green
        Write-Host "  [P]     Профили устройств (выбор, конвертация, формат, лимит)"
        Write-Host "  [Y]     Расширенные опции (архив, SponsorBlock, субтитры, обложки, флаги)"
        Write-Host "  [S]     Настройки (качество, прокси, cookies, папка, повторы)"
        Write-Host "  [T]     Инструменты (ремонт ТВ, обрезка повторов, обновить yt-dlp)"
        Write-Host "  [Q]     Выход"
        $ansCfg = (Read-Host "`nВаш выбор [Enter / P / Y / S / T / Q]").Trim()
        if ([string]::IsNullOrWhiteSpace($ansCfg)) { break }
        if ($ansCfg -match '^(q|Q|й|Й)$') { exit 0 }
        if ($ansCfg -match '^(p|P|з|З)$') {
            $cfg = Invoke-ProfilesMenu $cfg $hw $dep.FfprobePath
            continue
        }
        if ($ansCfg -match '^(y|Y|н|Н)$') {
            while ($true) {
                $archTxt = if ($cfg.UseArchive) { "ВКЛ ($($cfg.ArchiveFile))" } else { "ВЫКЛ" }
                $sbTxt   = switch ($cfg.SponsorBlockMode) { "remove" { "ВЫРЕЗАТЬ рекламу/интро" } "mark" { "ОТМЕТИТЬ главами" } default { "ВЫКЛ" } }
                $subTxt  = if ($cfg.EmbedSubs) { "ВКЛ ($($cfg.SubLangs))" } else { "ВЫКЛ" }
                $thmTxt  = if ($cfg.EmbedThumbnail) { "ВКЛ" } else { "ВЫКЛ" }
                $metTxt  = if ($cfg.EmbedMetadata) { "ВКЛ" } else { "ВЫКЛ" }
                $cstTxt  = if ($cfg.CustomArgs) { $cfg.CustomArgs } else { "(пусто)" }
                Write-Host "`n=====================================================" -ForegroundColor DarkCyan
                Write-Host "  Расширенные опции" -ForegroundColor White
                Write-Host "=====================================================" -ForegroundColor DarkCyan
                Write-Host "  [1] Архив скачанных видео (--download-archive): $archTxt"
                Write-Host "  [2] SponsorBlock: $sbTxt"
                Write-Host "  [3] Вшивать субтитры: $subTxt"
                Write-Host "  [4] Вшивать обложку: $thmTxt"
                Write-Host "  [5] Вшивать метаданные: $metTxt"
                Write-Host "  [6] Доп. флаги yt-dlp (шаблон): $cstTxt"
                $lamTxt = if ($cfg.LinkActionMode -eq 'prompt') { "Меню выбора потока и профиля" } else { "Сразу качать по активному профилю" }
                $subTplShow = if ($cfg.PSObject.Properties['SubfolderTemplate']) { [string]$cfg.SubfolderTemplate } else { "{channel}" }
                if (-not $subTplShow) { $subTplShow = "(без подпапки)" }
                $fileTplShow = if ($cfg.PSObject.Properties['FilenameTemplate'] -and $cfg.FilenameTemplate) { [string]$cfg.FilenameTemplate } else { "{date} - {title}" }
                $clnTxt = if ($cfg.CleanTitle -ne $false) { "ВКЛ (убирать #хештеги, эмодзи, мусор)" } else { "ВЫКЛ" }
                Write-Host "  [7] При добавлении ссылки: $lamTxt"
                Write-Host "  [8] Шаблон подпапки: $subTplShow"
                Write-Host "  [9] Шаблон имени файла: $fileTplShow"
                Write-Host "  [10] Очистка названия видео: $clnTxt"
                $prevRes = Resolve-NamingOutputPath "C:\Downloads" $cfg @{
                    Title = "Обзор ТВ #shorts 🔥: тест (2026)!"; Channel = "Техно Обзоры"; Uploader = "Алексей"
                    UploadDate = "20261230"; Playlist = "Обзоры"; Index = "01"; Id = "abc123"; Res = "1080p"
                }
                Write-Host "      Пример: $($prevRes.OutDir.Replace('C:\Downloads','').TrimStart('\','/'))\$($prevRes.BaseName).mp4" -ForegroundColor DarkGray
                Write-Host "  [0] Назад"
                $yCh = (Read-Host "Ваш выбор [0-10]").Trim()
                if ($yCh -eq '0' -or [string]::IsNullOrWhiteSpace($yCh)) { break }
                if ($yCh -eq '1') {
                    $cfg.UseArchive = (-not [bool]$cfg.UseArchive)
                    if (-not $cfg.ArchiveFile) { $cfg.ArchiveFile = $defaultArchivePath }
                    Save-Settings $cfg
                } elseif ($yCh -eq '2') {
                    $cfg.SponsorBlockMode = switch ($cfg.SponsorBlockMode) { "off" { "remove" } "remove" { "mark" } default { "off" } }
                    Save-Settings $cfg
                } elseif ($yCh -eq '3') {
                    $cfg.EmbedSubs = (-not [bool]$cfg.EmbedSubs)
                    if ($cfg.EmbedSubs) {
                        $lg = (Read-Host "  Языки субтитров [Enter = $($cfg.SubLangs)]").Trim()
                        if ($lg) { $cfg.SubLangs = $lg }
                    }
                    Save-Settings $cfg
                } elseif ($yCh -eq '4') {
                    $cfg.EmbedThumbnail = (-not [bool]$cfg.EmbedThumbnail)
                    Save-Settings $cfg
                } elseif ($yCh -eq '5') {
                    $cfg.EmbedMetadata = (-not [bool]$cfg.EmbedMetadata)
                    Save-Settings $cfg
                } elseif ($yCh -eq '6') {
                    Write-Host "  Введите доп. флаги yt-dlp (или '-' чтобы очистить):" -ForegroundColor Gray
                    $ca = (Read-Host "  Флаги").Trim()
                    $cfg.CustomArgs = if ($ca -eq '-') { "" } else { $ca }
                    Save-Settings $cfg
                } elseif ($yCh -eq '7') {
                    $cfg.LinkActionMode = if ($cfg.LinkActionMode -eq 'prompt') { "auto" } else { "prompt" }
                    Save-Settings $cfg
                } elseif ($yCh -eq '8') {
                    Write-Host "  Теги: {channel}, {uploader}, {playlist}, {year}, {date}. Введите '-' для отключения подпапки." -ForegroundColor Gray
                    $st = (Read-Host "  Подпапка [Enter = оставить]").Trim()
                    if ($st -eq '-') { $cfg.SubfolderTemplate = "" } elseif ($st) { $cfg.SubfolderTemplate = $st }
                    Save-Settings $cfg
                } elseif ($yCh -eq '9') {
                    Write-Host "  Теги: {date}, {year}, {title}, {channel}, {uploader}, {playlist}, {index}, {id}, {res}." -ForegroundColor Gray
                    $ft = (Read-Host "  Имя файла [Enter = оставить]").Trim()
                    if ($ft) { $cfg.FilenameTemplate = $ft }
                    Save-Settings $cfg
                } elseif ($yCh -eq '10') {
                    $cfg.CleanTitle = (-not ($cfg.CleanTitle -ne $false))
                    Save-Settings $cfg
                }
            }
            continue
        }
        if ($ansCfg -match '^(s|S|ы|Ы)$') {
            $cfg = Run-SettingsWizard $cfg $hw
            continue
        }
        if ($ansCfg -match '^(t|T|е|Е)$') {
            while ($true) {
                Write-Host "`n=====================================================" -ForegroundColor DarkCyan
                Write-Host "  Инструменты" -ForegroundColor White
                Write-Host "=====================================================" -ForegroundColor DarkCyan
                Write-Host "  [1] Диагностика и починка для ТВ (сравнение, тесты, PS50C490)"
                Write-Host "  [2] Поиск и обрезка повторов (бесшовные циклы)"
                Write-Host "  [3] Обновить yt-dlp до последней версии"
                Write-Host "  [0] Назад"
                $tCh = (Read-Host "Ваш выбор [0-3]").Trim()
                if ($tCh -eq '0' -or [string]::IsNullOrWhiteSpace($tCh)) { break }
                if ($tCh -eq '1') { Invoke-TvLabMenu $dep.FfmpegPath $dep.FfprobePath $dep.YtDlpPath $cfg.OutDir $hw $cfg }
                elseif ($tCh -eq '2') { Invoke-LoopDedupeMenu $dep.FfmpegPath $dep.FfprobePath $cfg.OutDir }
                elseif ($tCh -eq '3') { Update-YtDlpNow $dep.YtDlpPath }
            }
            continue
        }
    }
} else {
    Write-Info "`nПервый запуск — настроим параметры один раз (потом они сохранятся)."
    $cfg = Run-SettingsWizard $null $hw
}

# Гарантируем существование папки сохранения
if (-not (Test-Path -LiteralPath $cfg.OutDir)) {
    try {
        New-Item -ItemType Directory -Path $cfg.OutDir -Force | Out-Null
    } catch {
        Write-Err "Не удалось создать папку: $($cfg.OutDir)"
        $cfg.OutDir = Select-DownloadFolder (Join-Path ([Environment]::GetFolderPath('UserProfile')) "Downloads")
        if (-not (Test-Path -LiteralPath $cfg.OutDir)) {
            New-Item -ItemType Directory -Path $cfg.OutDir -Force | Out-Null
        }
        Save-Settings $cfg
    }
}

$targetHeight    = $cfg.TargetHeight
$qLabel          = $cfg.QualityLabel
$tvMode          = $cfg.TvMode
$gentleMode      = if ($cfg.GentleMode) { $cfg.GentleMode } else { "ask" }
$lowPowerConvert = [bool]$cfg.LowPowerConvert
$loopMode        = if ($cfg.LoopMode) { [string]$cfg.LoopMode } else { "off" }
$activeProfile   = Get-ActiveProfile $cfg
$convertPolicy   = if ($activeProfile.ConvertPolicy) { [string]$activeProfile.ConvertPolicy } else { "if_needed" }
$profMaxFps      = if ($activeProfile.PSObject.Properties['MaxFps']) { [int]$activeProfile.MaxFps } else { if ($tvMode) { 30 } else { 0 } }
$profRequireH264 = if ($activeProfile.PSObject.Properties['RequireH264']) { [bool]$activeProfile.RequireH264 } else { [bool]$tvMode }
$profTargetH     = if ([int]$activeProfile.TargetHeight -gt 0) { [int]$activeProfile.TargetHeight } elseif ($activeProfile.Id -eq "yt_max") { 0 } else { [int]$cfg.TargetHeight }
$targetHeight    = $profTargetH
$qLabel          = if ($targetHeight -eq 0) { "МАКС" } elseif ($targetHeight -eq 2160) { "4K (2160p)" } else { "${targetHeight}p" }
$tvMode          = ($convertPolicy -ne "never")
$activeEnc       = Resolve-EffectiveEncoder $cfg $hw
$fragments       = $cfg.Fragments
$maxParallel     = $cfg.MaxParallel
$outDir          = $cfg.OutDir
$effectiveProxy  = $cfg.ProxyUrl
$allowCookies    = ($cfg.ProxyMode -ne "mihomo_sub" -and $cfg.CookieMode -ne "none")

# 2b. Автозапуск Mihomo с подпиской и фоновым поиском быстрого узла (выключится сам в finally)
function Test-SystemVpnActive {
    try {
        $vpnPattern = '(?i)(wintun|wireguard|openvpn|\btap\b|\btun\d*|\bvpn\b|amnezia|nekobox|v2ray|xray|sing-box|proton|mullvad|nordlynx|tailscale|zerotier|happ|clash|sstp|l2tp|ikev2|\bppp\b)'
        foreach ($ni in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
            if ($ni.OperationalStatus -ne [System.Net.NetworkInformation.OperationalStatus]::Up) { continue }
            if ($ni.NetworkInterfaceType -eq [System.Net.NetworkInformation.NetworkInterfaceType]::Loopback) { continue }
            if ("$($ni.Name) $($ni.Description)" -match $vpnPattern) { return $true }
        }
    } catch {}
    return $false
}

$autoMihomoEnabled = $true
if ($cfg.PSObject.Properties['AutoMihomoLifecycle']) { $autoMihomoEnabled = [bool]$cfg.AutoMihomoLifecycle }
$skipMihomoVpn = $true
if ($cfg.PSObject.Properties['SkipMihomoOnVpn']) { $skipMihomoVpn = [bool]$cfg.SkipMihomoOnVpn }
if ($cfg.ProxyMode -eq "mihomo_sub" -and $cfg.SubUrl -and $autoMihomoEnabled) {
    if ($skipMihomoVpn -and (Test-SystemVpnActive)) {
        Write-Info "Обнаружен активный системный VPN — Mihomo пропущен автоматически (работа без двойного туннеля)."
        $effectiveProxy = ""
    } else {
        $allowCookies = $false
        Write-Host "`n=====================================================" -ForegroundColor DarkCyan
        $bgFlag = ($cfg.BgProxySearch -ne $false)
        $bgTxt = if ($bgFlag) { "фон: ВКЛ" } else { "фон: ВЫКЛ" }
        Write-Info "Автозапуск Mihomo из подписки (шаг: +$($cfg.ProxySwitchStep) МБ/с, $bgTxt; автоостановка после скачивания)..."
        Write-Warn "  [Безопасность] Перебор серверов из подписки — cookies ПРИНУДИТЕЛЬНО отключены."
        $script:mihomoSession = Start-MihomoAutoProxy $cfg.SubUrl $cfg.ProxySwitchStep $bgFlag
        if ($script:mihomoSession) {
            $effectiveProxy = $script:mihomoSession.ProxyUrl
        } else {
            Write-Warn "  Автоподбор не запустился — продолжаю без прокси (и без cookies)."
            $effectiveProxy = ""
        }
    }
}

function Expand-PlaylistUrl([string]$rawUrl, [string]$ytDlpPath, [string]$proxyUrl, [bool]$useCookies, $cfgObj, [string]$baseOutDir) {
    $isPurePlaylist = ($rawUrl -match '/playlist\b')
    $hasListParam   = ($rawUrl -match '[?&]list=')
    if (-not $isPurePlaylist -and -not $hasListParam) {
        return @{ Urls = @($rawUrl); OutDir = $baseOutDir; IsPlaylist = $false }
    }
    if (-not $isPurePlaylist -and $hasListParam) {
        Write-Host "  Ссылка содержит плейлист!" -ForegroundColor Cyan
        $plMode = (Read-Host "  [1] Весь плейлист | [2] Только это видео [Enter = 1]").Trim()
        if ($plMode -eq '2') {
            $single = $rawUrl -replace '[?&]list=[^&]*', '' -replace '[?&]index=[^&]*', ''
            $single = $single -replace '\?&', '?' -replace '\?$', ''
            return @{ Urls = @($single); OutDir = $baseOutDir; IsPlaylist = $false }
        }
    }

    Write-Info "  Читаю список видео в плейлисте..."
    $plArgs = @('--flat-playlist', '--dump-single-json', '--socket-timeout', '15', '--retries', '2')
    if ($proxyUrl) { $plArgs += @('--proxy', $proxyUrl) }
    if ($useCookies -and $cfgObj.ProxyMode -ne 'mihomo_sub') {
        if ($cfgObj.CookieMode -eq 'file' -and $cfgObj.CookieFile -and (Test-Path -LiteralPath $cfgObj.CookieFile)) {
            $plArgs += @('--cookies', $cfgObj.CookieFile)
        } elseif ($cfgObj.CookieMode -eq 'browser' -and $cfgObj.CookieBrowser) {
            $plArgs += @('--cookies-from-browser', $cfgObj.CookieBrowser)
        }
    }
    $plArgs += @('--', $rawUrl)
    $rawJson = (& $ytDlpPath @plArgs 2>$null) | Out-String
    if (-not $rawJson -or $rawJson.Trim().Length -lt 2) {
        Write-Warn "  Не удалось получить список плейлиста — добавляю как обычную ссылку."
        return @{ Urls = @($rawUrl); OutDir = $baseOutDir; IsPlaylist = $false }
    }
    try {
        $plObj = $rawJson | ConvertFrom-Json
    } catch {
        Write-Warn "  Ошибка разбора JSON плейлиста — добавляю как обычную ссылку."
        return @{ Urls = @($rawUrl); OutDir = $baseOutDir; IsPlaylist = $false }
    }
    $entries = @($plObj.entries | Where-Object { $_ -and ($_.id -or $_.url) })
    if ($entries.Count -eq 0) {
        Write-Warn "  Плейлист пуст или недоступен."
        return @{ Urls = @(); OutDir = $baseOutDir; IsPlaylist = $true }
    }
    $plTitle = if ($plObj.title) { [string]$plObj.title } else { "Плейлист" }
    Write-Ok "`n  Плейлист: $plTitle ($($entries.Count) видео)"
    $showMax = [Math]::Min(40, $entries.Count)
    for ($pi = 0; $pi -lt $showMax; $pi++) {
        $e = $entries[$pi]
        $eTitle = if ($e.title) { [string]$e.title } else { [string]$e.id }
        $eDur = if ($e.duration) { " ($(Format-Duration ([double]$e.duration)))" } else { "" }
        Write-Host ("    [{0,2}] {1}{2}" -f ($pi + 1), $eTitle, $eDur) -ForegroundColor Gray
    }
    if ($entries.Count -gt $showMax) {
        Write-Host "    ... и ещё $($entries.Count - $showMax) видео" -ForegroundColor DarkGray
    }

    $selRaw = (Read-Host "  Какие скачать? [Enter = ВСЕ | пример: 1-5,8 | 0 = отмена]").Trim()
    if ($selRaw -eq '0' -or $selRaw -match '^(skip|отмена|cancel)$') {
        return @{ Urls = @(); OutDir = $baseOutDir; IsPlaylist = $true }
    }
    $chosenIdx = New-Object System.Collections.Generic.List[int]
    if ([string]::IsNullOrWhiteSpace($selRaw) -or $selRaw -match '^(all|все|всё)$') {
        for ($pi = 1; $pi -le $entries.Count; $pi++) { $chosenIdx.Add($pi) }
    } else {
        foreach ($tok in ($selRaw -split '[,\s]+')) {
            if ($tok -match '^(\d+)-(\d+)$') {
                $a = [int]$Matches[1]; $b = [int]$Matches[2]
                if ($a -gt $b) { $tmp = $a; $a = $b; $b = $tmp }
                for ($k = $a; $k -le $b; $k++) {
                    if ($k -ge 1 -and $k -le $entries.Count -and -not $chosenIdx.Contains($k)) { $chosenIdx.Add($k) }
                }
            } elseif ($tok -match '^\d+$') {
                $k = [int]$tok
                if ($k -ge 1 -and $k -le $entries.Count -and -not $chosenIdx.Contains($k)) { $chosenIdx.Add($k) }
            }
        }
    }
    if ($chosenIdx.Count -eq 0) {
        Write-Warn "  Ничего не выбрано."
        return @{ Urls = @(); OutDir = $baseOutDir; IsPlaylist = $true }
    }

    $targetDir = $baseOutDir
    $mkSub = Read-Host "  Сохранить в отдельную подпапку «$(Get-SafeFileName $plTitle)»? (Y/N) [Enter = Y]"
    if ($mkSub -notmatch '^(n|N|н|Н|no|нет)$') {
        $targetDir = Join-Path $baseOutDir (Get-SafeFileName $plTitle)
        if (-not (Test-Path -LiteralPath $targetDir)) {
            try { New-Item -ItemType Directory -Path $targetDir -Force | Out-Null } catch { $targetDir = $baseOutDir }
        }
    }

    $outUrls = New-Object System.Collections.Generic.List[string]
    foreach ($ci in $chosenIdx) {
        $e = $entries[$ci - 1]
        $u = if ($e.url -and ([string]$e.url -match '^https?://')) { [string]$e.url }
             elseif ($e.id) { "https://www.youtube.com/watch?v=$($e.id)" }
             else { "" }
        if ($u -and -not $outUrls.Contains($u)) { $outUrls.Add($u) }
    }
    Write-Ok "  Добавлено из плейлиста: $($outUrls.Count) видео -> $targetDir"
    return @{ Urls = $outUrls.ToArray(); OutDir = $targetDir; IsPlaylist = $true }
}

# 3. Ввод ссылок и плейлистов
Write-Host "`n=====================================================" -ForegroundColor DarkCyan
Write-Ok "Профиль: $($activeProfile.Name) | $(Get-ConvertPolicyLabel $convertPolicy) | $qLabel | $(([string]$activeProfile.OutputContainer).ToUpper())"
Write-Host "Вставьте ссылку на видео, ПЛЕЙЛИСТ (list=...), или путь к .txt файлу." -ForegroundColor White
Write-Host "Когда закончите ввод — нажмите Enter на пустой строке.`n" -ForegroundColor Yellow

$urls = New-Object System.Collections.Generic.List[string]
$urlOutDirs = @{}
while ($true) {
    $line = Read-Host "Ссылка"
    if ([string]::IsNullOrWhiteSpace($line)) { break }
    $trimmed = $line.Trim().Trim('"')
    if ($trimmed -match '\.txt$' -and (Test-Path -LiteralPath $trimmed)) {
        Get-Content -LiteralPath $trimmed -Encoding UTF8 | ForEach-Object {
            $u = $_.Trim()
            if ($u -match '^https?://') {
                if (-not $urls.Contains($u)) { $urls.Add($u); $urlOutDirs[$u] = $outDir }
            }
        }
        Write-Ok "Добавлены ссылки из файла: $trimmed (всего: $($urls.Count))"
        continue
    }
    $parts = $line -split '\s+'
    foreach ($p in $parts) {
        $u = $p.Trim().Trim('"')
        if ($u -match '^https?://') {
            $plRes = Expand-PlaylistUrl $u $dep.YtDlpPath $effectiveProxy $allowCookies $cfg $outDir
            foreach ($eu in $plRes.Urls) {
                if (-not $urls.Contains($eu)) {
                    $urls.Add($eu)
                    $urlOutDirs[$eu] = $plRes.OutDir
                }
            }
        }
    }
}

if ($urls.Count -eq 0) {
    Write-Warn "Ссылки не введены. Выход."
    Stop-MihomoAutoProxy $script:mihomoSession
    Read-Host "Нажмите Enter"
    exit 0
}

$autoLinkStart = ($cfg.LinkActionMode -ne 'prompt')
$batchAutoMode = $autoLinkStart
if (-not $autoLinkStart -and $urls.Count -gt 1) {
    $bmAns = (Read-Host "`nВ очереди $($urls.Count) видео. [Enter = настроить каждое видео (поток/профиль/конвертация) | A = авто по профилю]").Trim()
    $batchAutoMode = ($bmAns -match '^(a|A|ф|Ф)$')
}

$sessionSectionRange = ""
$sessionSplitChapters = $false
if (-not $autoLinkStart) {
    $cutAns = (Read-Host "Вырезать фрагмент? (пример: 00:01:00-00:05:30 | Enter = полностью)").Trim()
    if ($cutAns -and $cutAns -match '^\*?\d{1,2}:\d{2}(:\d{2})?-\d{1,2}:\d{2}(:\d{2})?$') {
        $sessionSectionRange = if ($cutAns.StartsWith("*")) { $cutAns } else { "*$cutAns" }
    }
    $chapAns = (Read-Host "Разбить видео по главам (--split-chapters)? (Y/N) [Enter = N]").Trim()
    $sessionSplitChapters = ($chapAns -match '^(y|Y|д|Д|yes|да)$')
}
$isAudioProfile = ($activeProfile.PSObject.Properties['AudioOnly'] -and [bool]$activeProfile.AudioOnly)

# 4. Проверка потоков каждого видео (с безопасной копией cookies.txt и повтором при сбое)
Write-Host "`n=====================================================" -ForegroundColor DarkCyan
Write-Info "Проверяю доступное качество для $($urls.Count) видео (профиль: $($activeProfile.Name))..."
Write-Host "=====================================================" -ForegroundColor DarkCyan

$jobs = New-Object System.Collections.Generic.List[object]

$idx = 0
foreach ($url in $urls) {
    $idx++
    Write-Host "`n[$idx/$($urls.Count)] $url" -ForegroundColor Cyan

    $info = $null
    $winningClient = ""
    $winningUseCookies = $allowCookies
    $startProfileIdx = 0

    $triedBadNodes = New-Object System.Collections.Generic.List[string]
    $autoNodeSwitches = 0
    $maxAutoNodeSwitches = 4

    while ($true) {
        $allowCookies = ($cfg.ProxyMode -ne "mihomo_sub" -and $cfg.CookieMode -ne "none")
        $clientProfiles = @(
            @{ Name = "по умолчанию";                  Arg = "";                                         UseCookies = $allowCookies },
            @{ Name = "tv,web_embedded";               Arg = "youtube:player_client=tv,web_embedded";    UseCookies = $allowCookies },
            @{ Name = "android_vr (без cookies)";      Arg = "youtube:player_client=android_vr";         UseCookies = $false },
            @{ Name = "web_safari,default";            Arg = "youtube:player_client=web_safari,default"; UseCookies = $allowCookies },
            @{ Name = "mweb,tv";                       Arg = "youtube:player_client=mweb,tv";            UseCookies = $allowCookies },
            @{ Name = "ios (без cookies)";             Arg = "youtube:player_client=ios";                UseCookies = $false },
            @{ Name = "по умолчанию (без cookies)";    Arg = "";                                         UseCookies = $false }
        )
        if ($script:mihomoSession -and $script:mihomoSession.Sync -and $script:mihomoSession.Sync.ActiveNode) {
            Write-Host "  Прокси Mihomo: $($script:mihomoSession.Sync.ActiveNode)" -ForegroundColor DarkGray
        }
        $probeErrors = New-Object System.Collections.Generic.List[string]
        $foundWithFormats = $false
        $bestInfo = $null
        $bestMaxH = 0
        $bestCount = 0
        $bestClient = ""
        $bestClientName = ""
        $bestUseCookies = $false
        $bestErrors = New-Object System.Collections.Generic.List[string]
        $wantMinH = if ($targetHeight -gt 0) { [int]$targetHeight } else { 1080 }
        $proxyArgs = if ($effectiveProxy) { @("--proxy", $effectiveProxy) } else { @() }
        $probeNetArgs = @("--socket-timeout", "15", "--retries", "2", "--fragment-retries", "1")
        $switchNodeRequested = $false

        for ($pIdx = $startProfileIdx; $pIdx -lt $clientProfiles.Count; $pIdx++) {
            $prof = $clientProfiles[$pIdx]
            # Не дублируем попытку без cookies, если cookies и так выключены
            if (-not $prof.UseCookies -and -not $allowCookies -and $prof.Arg -eq "") { continue }

            if ($pIdx -gt $startProfileIdx) {
                Write-Info "  Пробую запасной клиент YouTube: $($prof.Name)..."
            }

            $tempCk = ""
            $checkCookieArgs = @()
            if ($allowCookies -and $prof.UseCookies -and $cfg.CookieMode -ne "none") {
                $checkCookieArgs = Build-CookieArgs $cfg.CookieMode $cfg.CookieFile $cfg.CookieBrowser ([ref]$tempCk)
            }
            $clientArgs = if ($prof.Arg) { @("--extractor-args", $prof.Arg) } else { @() }

            $errBuf = New-Object System.Collections.Generic.List[string]
            $rawOut = & yt-dlp --no-playlist --ignore-no-formats-error @probeNetArgs @jsArgs @proxyArgs @clientArgs @checkCookieArgs -J -- $url 2>&1
            $exitCode = $LASTEXITCODE

            if ($tempCk) { Remove-Item -LiteralPath $tempCk -Force -ErrorAction SilentlyContinue }

            $jsonLines = @()
            foreach ($line in $rawOut) {
                if ($line -is [System.Management.Automation.ErrorRecord]) {
                    $errBuf.Add($line.ToString())
                } else {
                    $jsonLines += $line
                }
            }
            $jsonText = $jsonLines -join "`n"
            $errJoined = ($errBuf -join "`n")

            $candidateInfo = $null
            if (-not [string]::IsNullOrWhiteSpace($jsonText)) {
                try { $candidateInfo = $jsonText | ConvertFrom-Json } catch {}
            }

            $candFormats = @()
            if ($candidateInfo -and $candidateInfo.formats) {
                $candFormats = @($candidateInfo.formats | Where-Object { $_.vcodec -and $_.vcodec -ne 'none' -and $_.height -and [int]$_.height -gt 0 })
            }

            if ($candFormats.Count -gt 0) {
                $candMaxH = [int](($candFormats | Measure-Object -Property height -Maximum).Maximum)
                $candCount = $candFormats.Count
                if ($candMaxH -gt $bestMaxH -or ($candMaxH -eq $bestMaxH -and $candCount -gt $bestCount)) {
                    $bestInfo = $candidateInfo
                    $bestMaxH = $candMaxH
                    $bestCount = $candCount
                    $bestClient = $prof.Arg
                    $bestClientName = $prof.Name
                    $bestUseCookies = ($allowCookies -and $prof.UseCookies -and $cfg.CookieMode -ne "none")
                    $bestErrors.Clear()
                    foreach ($e in $errBuf) { $bestErrors.Add($e) }
                }
                if ($candMaxH -ge $wantMinH -and ($candCount -ge 2 -or $candMaxH -ge 720)) {
                    $info = $bestInfo
                    $winningClient = $bestClient
                    $winningUseCookies = $bestUseCookies
                    $foundWithFormats = $true
                    if ($pIdx -gt 0) {
                        Write-Ok "  Сработал клиент: $bestClientName (макс ${bestMaxH}p, видеопотоков: $bestCount)"
                    }
                    break
                } else {
                    Write-Warn "  Клиент '$($prof.Name)' вернул только ${candMaxH}p (потоков: $candCount) — ищу клиент с полным HD/2K..."
                    continue
                }
            }

            $probeErrors.Clear()
            foreach ($e in $errBuf) { $probeErrors.Add($e) }

            # Сразу показываем короткую причину сбоя клиента (чтобы не ждать молча)
            $shortErr = ($errBuf | Where-Object { $_ -match '^ERROR:' } | Select-Object -First 1)
            if (-not $shortErr) { $shortErr = ($errBuf | Where-Object { $_ -match '^WARNING:' } | Select-Object -First 1) }
            if ($shortErr) {
                if ($shortErr.Length -gt 140) { $shortErr = $shortErr.Substring(0, 140) + "..." }
                Write-Host "    -> $shortErr" -ForegroundColor DarkGray
            } else {
                Write-Host "    -> Видеопотоки не получены (код $exitCode)" -ForegroundColor DarkGray
            }

            # Если проблема в IP/прокси и работает Mihomo — сразу меняем сервер вместо перебора всех клиентов на мёртвом/забаненном IP
            $isNodeIssue = ($errJoined -match 'not a bot|Sign in to confirm|HTTP Error 429|ProxyError|Unable to connect|timed out|Connection reset|UNEXPECTED_EOF|SSL|Failed to establish|No route to host')
            if ($isNodeIssue -and $script:mihomoSession -and $autoNodeSwitches -lt $maxAutoNodeSwitches) {
                if ($script:mihomoSession.Sync.ActiveNode) {
                    $triedBadNodes.Add([string]$script:mihomoSession.Sync.ActiveNode)
                }
                $newNode = Switch-MihomoNextNode $script:mihomoSession $triedBadNodes.ToArray()
                if ($newNode) {
                    $autoNodeSwitches++
                    Write-Warn "  [⇄] Автосмена сервера Mihomo ($autoNodeSwitches/$maxAutoNodeSwitches) -> '$newNode'..."
                    $switchNodeRequested = $true
                    break
                }
            }

            # При DPAPI / блокировке базы cookies сразу останавливаем перебор с cookies
            if ($prof.UseCookies -and $errJoined -match 'DPAPI|App-Bound|Could not copy.*cookie') {
                break
            }
            if ($prof.UseCookies -and $errJoined -match 'not a bot|Sign in to confirm' -and $cfg.CookieMode -ne "none") {
                continue
            }
        }

        if ($switchNodeRequested) {
            $startProfileIdx = 0
            continue
        }

        if (-not $foundWithFormats -and $bestInfo) {
            $info = $bestInfo
            $winningClient = $bestClient
            $winningUseCookies = $bestUseCookies
            $foundWithFormats = $true
            Write-Warn "  Ни один клиент не отдал ${wantMinH}p — лучший результат у '$bestClientName': макс ${bestMaxH}p (потоков: $bestCount)."
            if ($bestErrors.Count -gt 0) {
                Write-YtDlpDiagnosis $bestErrors
            } elseif ($probeErrors.Count -gt 0) {
                Write-YtDlpDiagnosis $probeErrors
            }
        }

        if ($foundWithFormats -and $info) {
            break
        }

        # Если все клиенты перебраны, а Mihomo ещё есть куда переключить — пробуем свежий сервер автоматически
        if ($script:mihomoSession -and $autoNodeSwitches -lt $maxAutoNodeSwitches) {
            if ($script:mihomoSession.Sync.ActiveNode) {
                $triedBadNodes.Add([string]$script:mihomoSession.Sync.ActiveNode)
            }
            $newNode = Switch-MihomoNextNode $script:mihomoSession $triedBadNodes.ToArray()
            if ($newNode) {
                $autoNodeSwitches++
                Write-Warn "  [⇄] Ни один клиент не ответил — пробую другой сервер Mihomo ($autoNodeSwitches/$maxAutoNodeSwitches): '$newNode'..."
                $startProfileIdx = 0
                continue
            }
        }

        Write-Err "  Не удалось получить видеопотоки."
        Write-YtDlpDiagnosis $probeErrors

        Write-Host "`n  Что сделать с этим видео?" -ForegroundColor Yellow
        Write-Host "    [1] Повторить проверку (перебрать все клиенты YouTube)"
        if ($cfg.ProxyMode -eq "mihomo_sub") {
            Write-Host "    [2] Cookies недоступны (отключены принудительно при переборе серверов)" -ForegroundColor DarkGray
        } else {
            Write-Host "    [2] Сменить источник cookies (и сохранить) + повторить"
        }
        Write-Host "    [3] Обновить yt-dlp до nightly (часто чинит YouTube!) + повторить"
        Write-Host "    [4] Пропустить это видео"
        Write-Host "    [5] Настроить прокси / подписку Clash/Mihomo + повторить"
        if ($script:mihomoSession) {
            Write-Host "    [6] Сменить сервер Mihomo и повторить"
        }
        $retryAns = Read-Host "  Ваш выбор [Enter = 4]"
        if ($retryAns -eq "1") {
            $autoNodeSwitches = 0
            $startProfileIdx = 0
            continue
        } elseif ($retryAns -eq "6" -and $script:mihomoSession) {
            if ($script:mihomoSession.Sync.ActiveNode) {
                $triedBadNodes.Add([string]$script:mihomoSession.Sync.ActiveNode)
            }
            $newNode = Switch-MihomoNextNode $script:mihomoSession $triedBadNodes.ToArray()
            if (-not $newNode) {
                $triedBadNodes.Clear()
                $newNode = Switch-MihomoNextNode $script:mihomoSession @()
            }
            if ($newNode) {
                Write-Ok "  Переключился на сервер Mihomo: $newNode"
            } else {
                Write-Warn "  Других рабочих серверов в подписке пока не найдено."
            }
            $autoNodeSwitches = 0
            $startProfileIdx = 0
            continue
        } elseif ($retryAns -eq "2") {
            if ($cfg.ProxyMode -eq "mihomo_sub") {
                Write-Warn "  [Безопасность] Нельзя включать cookies в режиме перебора серверов из подписки. Сначала смените прокси в [5]."
                continue
            }
            $newCk = Select-CookiesConfig
            $cfg.CookieMode    = [string]$newCk.Mode
            $cfg.CookieFile    = [string]$newCk.File
            $cfg.CookieBrowser = [string]$newCk.Browser
            Save-Settings $cfg
            $allowCookies = ($cfg.CookieMode -ne "none")
            $startProfileIdx = 0
            continue
        } elseif ($retryAns -eq "3") {
            Update-YtDlpNow $dep.YtDlpPath $true
            $autoNodeSwitches = 0
            $startProfileIdx = 0
            continue
        } elseif ($retryAns -eq "5") {
            $newPx = Select-ProxyConfig $cfg.ProxyUrl $cfg.SubUrl $cfg.ProxySwitchStep ($cfg.BgProxySearch -ne $false)
            $cfg.ProxyMode       = [string]$newPx.Mode
            $cfg.ProxyUrl        = [string]$newPx.ProxyUrl
            $cfg.SubUrl          = [string]$newPx.SubUrl
            $cfg.ProxySwitchStep = [double]$newPx.SwitchStep
            if (-not $cfg.PSObject.Properties['BgProxySearch']) {
                $cfg | Add-Member -NotePropertyName BgProxySearch -NotePropertyValue ([bool]$newPx.BgSearch) -Force
            } else {
                $cfg.BgProxySearch = [bool]$newPx.BgSearch
            }
            if ($cfg.ProxyMode -eq "mihomo_sub") {
                $cfg.CookieMode    = "none"
                $cfg.CookieFile    = ""
                $cfg.CookieBrowser = ""
                Write-Warn "  [Безопасность] Cookies принудительно отключены и сброшены для перебора серверов из подписки."
            }
            Save-Settings $cfg
            Stop-MihomoAutoProxy $script:mihomoSession
            $script:mihomoSession = $null
            if ($cfg.ProxyMode -eq "mihomo_sub" -and $cfg.SubUrl) {
                $allowCookies = $false
                $script:mihomoSession = Start-MihomoAutoProxy $cfg.SubUrl $cfg.ProxySwitchStep ($cfg.BgProxySearch -ne $false)
                if ($script:mihomoSession) {
                    $effectiveProxy = $script:mihomoSession.ProxyUrl
                } else {
                    $effectiveProxy = ""
                }
            } else {
                $effectiveProxy = $cfg.ProxyUrl
                $allowCookies = ($cfg.CookieMode -ne "none")
            }
            $triedBadNodes.Clear()
            $autoNodeSwitches = 0
            $startProfileIdx = 0
            continue
        } else {
            $info = $null
            break
        }
    }

    if (-not $info) {
        Write-Warn "  Пропущено."
        continue
    }

    $rawTitle = if ($info.title) { [string]$info.title }
                elseif ($info.fulltitle) { [string]$info.fulltitle }
                else { "video_$idx" }
    $title    = if ($cfg.CleanTitle -ne $false) { Clean-VideoTitle $rawTitle $false } else { $rawTitle }
    $vidId    = if ($info.id) { [string]$info.id } else { "id$idx" }
    $vidChannel  = if ($info.channel) { [string]$info.channel } else { "" }
    $vidUploader = if ($info.uploader) { [string]$info.uploader } else { "" }
    $vidUploadDate = if ($info.upload_date) { [string]$info.upload_date } else { "" }
    $vidPlaylist = if ($info.playlist_title) { [string]$info.playlist_title } else { "" }
    $vidPlIndex  = if ($info.playlist_index) { [string]$info.playlist_index } else { "" }
    $durText  = Format-Duration ([double]($info.duration))

    $vFormats = @($info.formats | Where-Object { $_.vcodec -and $_.vcodec -ne 'none' -and $_.height -and [int]$_.height -gt 0 })
    $aFormats = @($info.formats | Where-Object { $_.acodec -and $_.acodec -ne 'none' -and (-not $_.vcodec -or $_.vcodec -eq 'none') })
    if ($vFormats.Count -eq 0) {
        Write-Err "  Видеопотоки не найдены. Пропускаю."
        continue
    }

    $durSecVal = 0.0
    if ($info.duration) {
        try { $durSecVal = [double]$info.duration } catch { $durSecVal = 0.0 }
    }

    $maxH   = ($vFormats | Measure-Object -Property height -Maximum).Maximum
    $atMax  = @($vFormats | Where-Object { [int]$_.height -eq [int]$maxH })
    $maxFps = ($atMax | Measure-Object -Property fps -Maximum).Maximum
    $hasHdr = (@($atMax | Where-Object { $_.dynamic_range -and $_.dynamic_range -ne 'SDR' }).Count -gt 0)

    Write-Host "  Название:  $title" -ForegroundColor White
    Write-Host "  Длина:     $durText | Максимум на YouTube: ${maxH}p @ $(if($maxFps){[math]::Round($maxFps)}else{'?'})fps$(if($hasHdr){' (HDR)'}else{''}) | Потоков видео: $($vFormats.Count), аудио: $($aFormats.Count)" -ForegroundColor Gray

    $effectiveH = if ($targetHeight -eq 0) { [int]$maxH } else { [int]$targetHeight }
    if ($targetHeight -gt 0 -and [int]$maxH -lt $targetHeight) {
        if ($batchAutoMode -or $activeProfile.Id -in @('yt_phone', 'telegram_1080')) {
            Write-Warn "  [НИЖЕ] Цель ${targetHeight}p, но доступно максимум ${maxH}p — беру ${maxH}p."
        } else {
            Write-Warn "  [ВНИМАНИЕ] Цель $qLabel, но поток меньше — максимум ${maxH}p!"
            $ans = Read-Host "  Согласиться и скачать в ${maxH}p? (Y/N) [Enter = Y]"
            if ($ans -match '^(n|N|н|Н|no|нет)$') {
                Write-Warn "  Пропущено пользователем."
                continue
            }
        }
        $effectiveH = [int]$maxH
    } else {
        Write-Ok "  [OK] Поток позволяет ${effectiveH}p!"
    }

    $needsConvert = $false
    $nativeFmtId  = $null
    $sourceFmtId  = $null
    $audioFmtId   = ""
    $srcIsMuxed   = $false
    $srcHeight    = [int]$effectiveH
    $convertH     = [int]$effectiveH
    $nativeDesc   = ""
    $skipVideo    = $false
    $manualChosen = $false
    $jobOutCont   = if ($activeProfile.PSObject.Properties['OutputContainer'] -and ([string]$activeProfile.OutputContainer -in @('mkv', 'mp4'))) { [string]$activeProfile.OutputContainer } else { 'mp4' }
    $jobOutDir    = if ($urlOutDirs.ContainsKey($url)) { [string]$urlOutDirs[$url] } else { $outDir }

    $jobAudioCodec   = if ($activeProfile.PSObject.Properties['AudioCodec'] -and ([string]$activeProfile.AudioCodec -in @('auto', 'aac', 'ac3', 'mp3', 'opus'))) { [string]$activeProfile.AudioCodec } else { 'auto' }
    $jobAudioBitrate = if ($activeProfile.PSObject.Properties['AudioBitrate']) { [int]$activeProfile.AudioBitrate } else { 0 }

    $jobProfName = [string]$activeProfile.Name
    $promptHandled = $false
    if (-not $batchAutoMode -and $cfg.LinkActionMode -eq 'prompt') {
        Write-Host "`n  [МЕНЮ ВЫБОРА] Выберите профиль (быстро) или конкретный поток (вручную):" -ForegroundColor Cyan
        Write-CompactStreamTable $vFormats $aFormats $durSecVal $effectiveH
        $allProfs = Get-MergedProfiles $cfg
        for ($pi = 0; $pi -lt $allProfs.Count; $pi++) {
            Write-Host "    [P$($pi + 1)] Профиль: $($allProfs[$pi].Name)" -ForegroundColor Gray
        }
        $mAns = (Read-Host "  [Enter = текущий профиль | P1..P$($allProfs.Count) = профиль | L = все потоки вручную | S = пропустить]").Trim()
        if ($mAns -match '^(s|S|ы|Ы)$') {
            $skipVideo = $true; $promptHandled = $true
        } elseif ($mAns -match '^[pPзЗ](\d+)$') {
            $pIdx = [int]$Matches[1] - 1
            if ($pIdx -ge 0 -and $pIdx -lt $allProfs.Count) {
                $selProf = $allProfs[$pIdx]
                $jobProfName = [string]$selProf.Name
                $jobOutCont = if ($selProf.OutputContainer -in @('mkv','mp4')) { [string]$selProf.OutputContainer } else { 'mp4' }
                $jobAudioCodec = if ($selProf.AudioCodec -in @('auto','aac','ac3','mp3','opus')) { [string]$selProf.AudioCodec } else { 'auto' }
                $jobAudioBitrate = if ($selProf.AudioBitrate) { [int]$selProf.AudioBitrate } else { 0 }
                $selPol = if ($selProf.ConvertPolicy) { [string]$selProf.ConvertPolicy } else { 'if_needed' }
                $selH = if ($selProf.TargetHeight -and [int]$selProf.TargetHeight -gt 0) { [int]$selProf.TargetHeight } else { [int]$maxH }
                $effectiveH = [Math]::Min([int]$maxH, $selH)
                $convertH = $effectiveH
                $needsConvert = ($selPol -eq 'always')
                if ($selProf.PSObject.Properties['AudioOnly'] -and [bool]$selProf.AudioOnly) {
                    $isAudioProfile = $true
                    $needsConvert = $false
                }
                Write-Ok "  [ПРОФИЛЬ] Применён профиль «$jobProfName» — запуск по его настройкам."
                $promptHandled = $true
            }
        } elseif ($mAns -match '^(l|L|д|Д)$') {
            $listRes = Show-DetailedStreamSelector $vFormats $aFormats $durSecVal $effectiveH $false $activeEnc $lowPowerConvert
            if ($listRes.Action -eq "skip") {
                $skipVideo = $true; $promptHandled = $true
            } elseif ($listRes.Action -eq "chosen") {
                $manualChosen = $true; $promptHandled = $true
                $pick = $listRes.Fmt; $pickAud = $listRes.Audio
                $sourceFmtId = [string]$pick.format_id; $audioFmtId = [string]$pickAud.FmtId; $srcIsMuxed = [bool]$pickAud.IsMuxed
                $srcHeight = if ($pick.height) { [int]$pick.height } else { $effectiveH }
                $nativeDesc = [string]$listRes.Desc
                $convQ = (Read-Host "  Конвертировать видео после скачивания? (Y/N) [Enter = N]").Trim()
                if ($convQ -match '^(y|Y|д|Д|yes|да)$') {
                    $needsConvert = $true; $nativeFmtId = $null; $convertH = $srcHeight
                    $cAns = (Read-Host "    Контейнер: [1] MP4  [2] MKV [Enter = 1]").Trim()
                    $jobOutCont = if ($cAns -eq '2') { 'mkv' } else { 'mp4' }
                    $audPick = Read-AudioCodecAndBitrate $jobAudioCodec $jobAudioBitrate
                    $jobAudioCodec = $audPick.Codec; $jobAudioBitrate = [int]$audPick.Bitrate
                    Write-Warn "  [РУЧНОЙ + КОНВ.] $nativeDesc -> $($jobOutCont.ToUpper()), аудио: $(Format-AudioSpecLabel $jobAudioCodec $jobAudioBitrate)"
                } else {
                    $needsConvert = $false; $nativeFmtId = $sourceFmtId; $convertH = $srcHeight
                    Write-Ok "  [РУЧНОЙ] $nativeDesc — без перекодирования."
                }
            }
        }
    }

    if ($promptHandled) {
        # Handled by prompt menu above
    } elseif ($isAudioProfile) {
        $afShow = if ($activeProfile.PSObject.Properties['AudioFormat'] -and $activeProfile.AudioFormat) { ([string]$activeProfile.AudioFormat).ToUpper() } else { "MP3" }
        $nativeDesc = "лучший аудиопоток -> $afShow (обложка + метаданные)"
        Write-Ok "  [АУДИО] $nativeDesc"
    } elseif ($convertPolicy -eq "always") {
        $bestConvSrc = @(
            $vFormats | Where-Object {
                [int]$_.height -le [int]$effectiveH -and
                (-not $_.dynamic_range -or $_.dynamic_range -ne 'HDR10')
            } | Sort-Object `
                @{Expression={[int]$_.height}; Descending=$true}, `
                @{Expression={ if($_.vcodec -like 'avc1*'){0}else{1} }; Ascending=$true}, `
                @{Expression={ Get-StreamBitrateKbps $_ }; Descending=$true} | Select-Object -First 1
        )
        $bestConvFmt = if ($bestConvSrc.Count -gt 0) { $bestConvSrc[0] } else { $vFormats[0] }
        $bcAud = Get-BestAudioForVideo $aFormats $bestConvFmt
        $needsConvert = $true
        $sourceFmtId  = [string]$bestConvFmt.format_id
        $audioFmtId   = [string]$bcAud.FmtId
        $srcIsMuxed   = [bool]$bcAud.IsMuxed
        $srcHeight    = if ($bestConvFmt.height) { [int]$bestConvFmt.height } else { $effectiveH }
        $convertH     = [int]$effectiveH
        $nativeDesc   = "itag $sourceFmtId $([int]$bestConvFmt.height)p -> ${convertH}p ($($jobOutCont.ToUpper()))"
        Write-Warn "  [ВСЕГДА КОНВ.] $nativeDesc ($($activeEnc.Label), $(Format-AudioSpecLabel $jobAudioCodec $jobAudioBitrate))"
        if (-not $batchAutoMode) {
            Write-CompactStreamTable $vFormats $aFormats $durSecVal $effectiveH
            $quickAns = Read-Host "  [Enter = применить | L = все потоки | A = аудио | S = пропустить]"
            if ($quickAns -match '^(s|S|ы|Ы)$') { $skipVideo = $true }
            elseif ($quickAns -match '^(a|A|ф|Ф)$') {
                $audPick = Read-AudioCodecAndBitrate $jobAudioCodec $jobAudioBitrate
                $jobAudioCodec = $audPick.Codec; $jobAudioBitrate = [int]$audPick.Bitrate
            } elseif ($quickAns -match '^(l|L|д|Д)$') {
                $listRes = Show-DetailedStreamSelector $vFormats $aFormats $durSecVal $effectiveH $true $activeEnc $lowPowerConvert
                if ($listRes.Action -eq "skip") { $skipVideo = $true }
                elseif ($listRes.Action -eq "chosen") {
                    $manualChosen = $true
                    $pick = $listRes.Fmt; $pickAud = $listRes.Audio
                    $sourceFmtId = [string]$pick.format_id; $audioFmtId = [string]$pickAud.FmtId; $srcIsMuxed = [bool]$pickAud.IsMuxed
                    $srcHeight = if ($pick.height) { [int]$pick.height } else { $effectiveH }
                    $needsConvert = [bool]$listRes.NeedsConvert; $convertH = [int]$listRes.ConvertH
                    $nativeFmtId = if (-not $needsConvert) { $sourceFmtId } else { $null }
                    $nativeDesc = [string]$listRes.Desc
                }
            }
        }
    } elseif ($convertPolicy -eq "never") {
        # Режим БЕЗ конвертации: yt_max или yt_phone
        $picked = $null
        if ($targetHeight -eq 0 -and $profMaxFps -eq 0) {
            $picked = @($vFormats | Sort-Object @{Expression={[int]$_.height}; Descending=$true}, @{Expression={ if($_.fps){[double]$_.fps}else{0} }; Descending=$true}, @{Expression={ Get-StreamBitrateKbps $_ }; Descending=$true})[0]
        } else {
            $fpsLim = if ($profMaxFps -gt 0) { $profMaxFps + 0.5 } else { 999 }
            $cand = @(
                $vFormats | Where-Object { [int]$_.height -le [int]$effectiveH -and ((-not $_.fps) -or [double]$_.fps -le $fpsLim) } |
                Sort-Object @{Expression={[int]$_.height}; Descending=$true}, @{Expression={ if($_.vcodec -like 'avc1*' -and $_.ext -eq 'mp4'){0}else{1} }; Ascending=$true}, @{Expression={ Get-StreamBitrateKbps $_ }; Descending=$true}
            )
            if ($cand.Count -eq 0) {
                $cand = @(
                    $vFormats | Where-Object { [int]$_.height -le [int]$effectiveH } |
                    Sort-Object @{Expression={[int]$_.height}; Descending=$true}, @{Expression={ if($_.vcodec -like 'avc1*' -and $_.ext -eq 'mp4'){0}else{1} }; Ascending=$true}, @{Expression={ Get-StreamBitrateKbps $_ }; Descending=$true}
                )
            }
            if ($cand.Count -eq 0) {
                $cand = @($vFormats | Sort-Object @{Expression={[int]$_.height}; Descending=$true}, @{Expression={ Get-StreamBitrateKbps $_ }; Descending=$true})
            }
            $picked = $cand[0]
        }
        $pickAud = Get-BestAudioForVideo $aFormats $picked
        $nativeFmtId = [string]$picked.format_id
        $sourceFmtId = $nativeFmtId
        $audioFmtId  = [string]$pickAud.FmtId
        $srcIsMuxed  = [bool]$pickAud.IsMuxed
        $srcHeight   = if ($picked.height) { [int]$picked.height } else { $effectiveH }
        $convertH    = $srcHeight
        $pFpsTxt     = if ($picked.fps) { "$([math]::Round([double]$picked.fps))fps" } else { "?fps" }
        $nativeDesc  = "itag $nativeFmtId ${srcHeight}p @ $pFpsTxt ($(Get-FriendlyVideoCodec ([string]$picked.vcodec)))"
        if ($jobOutCont -eq 'mp4' -and (($picked.vcodec -notlike 'avc1*') -or (-not $pickAud.IsMuxed -and -not $pickAud.IsAac))) {
            Write-Warn "  [!] Поток $(Get-FriendlyVideoCodec ([string]$picked.vcodec)) не укладывается безопасно в MP4 без конвертации -> сохраняю в MKV."
            $jobOutCont = 'mkv'
        }
        Write-Ok "  [БЕЗ КОНВ.] Выбран лучший подходящий поток: $nativeDesc -> $($jobOutCont.ToUpper()) ($(Format-AudioSpecLabel $jobAudioCodec $jobAudioBitrate))"
        if (-not $batchAutoMode) {
            Write-CompactStreamTable $vFormats $aFormats $durSecVal $effectiveH
            $quickAns = Read-Host "  [Enter = скачать этот поток | L = все потоки | A = аудио | S = пропустить]"
            if ($quickAns -match '^(s|S|ы|Ы)$') { $skipVideo = $true }
            elseif ($quickAns -match '^(a|A|ф|Ф)$') {
                $audPick = Read-AudioCodecAndBitrate $jobAudioCodec $jobAudioBitrate
                $jobAudioCodec = $audPick.Codec; $jobAudioBitrate = [int]$audPick.Bitrate
            } elseif ($quickAns -match '^(l|L|д|Д)$') {
                $listRes = Show-DetailedStreamSelector $vFormats $aFormats $durSecVal $effectiveH $false $activeEnc $lowPowerConvert
                if ($listRes.Action -eq "skip") { $skipVideo = $true }
                elseif ($listRes.Action -eq "chosen") {
                    $manualChosen = $true
                    $pick = $listRes.Fmt; $pickAud = $listRes.Audio
                    $sourceFmtId = [string]$pick.format_id; $nativeFmtId = $sourceFmtId
                    $audioFmtId  = [string]$pickAud.FmtId; $srcIsMuxed = [bool]$pickAud.IsMuxed
                    $srcHeight   = if ($pick.height) { [int]$pick.height } else { $effectiveH }
                    $convertH    = $srcHeight; $nativeDesc = [string]$listRes.Desc
                }
            }
        }
    } elseif ($tvMode) {
        $allReady30 = @(
            $vFormats | Where-Object {
                [int]$_.height -le [int]$effectiveH -and
                ($_.vcodec -like 'avc1*') -and
                $_.ext -eq 'mp4' -and
                ($_.fps -and [double]$_.fps -le 30.5) -and
                (-not $_.dynamic_range -or $_.dynamic_range -eq 'SDR')
            } | Sort-Object -Property @{Expression={[int]$_.height}; Descending=$true}, @{Expression={[double]$_.tbr}; Descending=$true}
        )

        $exactReady30 = @($allReady30 | Where-Object { [int]$_.height -eq [int]$effectiveH })
        $lowerReady30 = @($allReady30 | Where-Object { [int]$_.height -lt [int]$effectiveH })

        $ready60 = @(
            $vFormats | Where-Object {
                [int]$_.height -le [int]$effectiveH -and
                ($_.vcodec -like 'avc1*') -and
                $_.ext -eq 'mp4' -and
                ($_.fps -and [double]$_.fps -gt 30.5) -and
                (-not $_.dynamic_range -or $_.dynamic_range -eq 'SDR')
            } | Sort-Object -Property @{Expression={[int]$_.height}; Descending=$true}, @{Expression={[double]$_.tbr}; Descending=$true}
        )

        $bestLower30 = if ($lowerReady30.Count -gt 0) { $lowerReady30[0] } else { $null }
        $best60      = if ($ready60.Count -gt 0) { $ready60[0] } else { $null }
        $lpTag       = if ($lowPowerConvert) { ", тихий режим" } else { "" }

        $bestConvSrc = @(
            $vFormats | Where-Object {
                [int]$_.height -le [int]$effectiveH -and
                (-not $_.dynamic_range -or $_.dynamic_range -ne 'HDR10')
            } | Sort-Object `
                @{Expression={[int]$_.height}; Descending=$true}, `
                @{Expression={ if($_.vcodec -like 'avc1*'){0}else{1} }; Ascending=$true}, `
                @{Expression={ Get-StreamBitrateKbps $_ }; Descending=$true} | Select-Object -First 1
        )
        $bestConvFmt = if ($bestConvSrc.Count -gt 0) { $bestConvSrc[0] } else { $null }

        if ($exactReady30.Count -gt 0) {
            $pick = $exactReady30[0]
            $pickAud = Get-BestAudioForVideo $aFormats $pick
            Write-Ok "  [БЫСТРО] Найден готовый H.264 SDR поток — перекодирование видео НЕ нужно ($(Format-AudioSpecLabel $jobAudioCodec $jobAudioBitrate)):"
            Write-StreamCard "   •" $pick $pickAud $durSecVal $effectiveH $true $true
            if (-not $batchAutoMode) {
                Write-CompactStreamTable $vFormats $aFormats $durSecVal $effectiveH
                $quickAns = Read-Host "  [Enter = скачать этот поток | L = все потоки | A = аудио | S = пропустить]"
                if ($quickAns -match '^(s|S|ы|Ы)$') {
                    $skipVideo = $true
                } elseif ($quickAns -match '^(a|A|ф|Ф)$') {
                    $audPick = Read-AudioCodecAndBitrate $jobAudioCodec $jobAudioBitrate
                    $jobAudioCodec = $audPick.Codec; $jobAudioBitrate = [int]$audPick.Bitrate
                } elseif ($quickAns -match '^(l|L|д|Д)$') {
                    $listRes = Show-DetailedStreamSelector $vFormats $aFormats $durSecVal $effectiveH $true $activeEnc $lowPowerConvert
                    if ($listRes.Action -eq "skip") {
                        $skipVideo = $true
                    } elseif ($listRes.Action -eq "chosen") {
                        $manualChosen = $true
                        $pick = $listRes.Fmt
                        $pickAud = $listRes.Audio
                        $sourceFmtId = [string]$pick.format_id
                        $audioFmtId  = [string]$pickAud.FmtId
                        $srcIsMuxed  = [bool]$pickAud.IsMuxed
                        $srcHeight   = if ($pick.height) { [int]$pick.height } else { $effectiveH }
                        $needsConvert = [bool]$listRes.NeedsConvert
                        $convertH    = [int]$listRes.ConvertH
                        $nativeFmtId = if (-not $needsConvert) { $sourceFmtId } else { $null }
                        $nativeDesc  = [string]$listRes.Desc
                    }
                }
            }
            if (-not $skipVideo -and -not $manualChosen) {
                $nativeFmtId = [string]$pick.format_id
                $sourceFmtId = $nativeFmtId
                $audioFmtId  = [string]$pickAud.FmtId
                $srcIsMuxed  = [bool]$pickAud.IsMuxed
                $srcHeight   = if ($pick.height) { [int]$pick.height } else { $effectiveH }
                $convertH    = $srcHeight
                $nativeDesc  = "itag $nativeFmtId ${effectiveH}p @ $([math]::Round([double]$pick.fps))fps (H.264 SDR)"
            }
        } elseif ($gentleMode -eq "convert" -or $batchAutoMode -or $activeProfile.Id -eq 'telegram_1080') {
            Write-Warn "  [КОНВЕРТАЦИЯ] Готового H.264 ${effectiveH}p <=30fps нет. Авто-исходник для пережатия ($(Format-AudioSpecLabel $jobAudioCodec $jobAudioBitrate)):"
            if ($bestConvFmt) {
                $bcAud = Get-BestAudioForVideo $aFormats $bestConvFmt
                Write-StreamCard "   •" $bestConvFmt $bcAud $durSecVal $effectiveH $true $false
            }
            if (-not $batchAutoMode) { Write-CompactStreamTable $vFormats $aFormats $durSecVal $effectiveH }
            $quickAns = if ($batchAutoMode) { "" } else { Read-Host "  [Enter = конвертировать этот | L = все потоки | A = аудио | S = пропустить]" }
            if ($quickAns -match '^(s|S|ы|Ы)$') {
                $skipVideo = $true
            } elseif ($quickAns -match '^(a|A|ф|Ф)$') {
                $audPick = Read-AudioCodecAndBitrate $jobAudioCodec $jobAudioBitrate
                $jobAudioCodec = $audPick.Codec; $jobAudioBitrate = [int]$audPick.Bitrate
            } elseif ($quickAns -match '^(l|L|д|Д)$') {
                $listRes = Show-DetailedStreamSelector $vFormats $aFormats $durSecVal $effectiveH $true $activeEnc $lowPowerConvert
                if ($listRes.Action -eq "skip") {
                    $skipVideo = $true
                } elseif ($listRes.Action -eq "chosen") {
                    $manualChosen = $true
                    $pick = $listRes.Fmt
                    $pickAud = $listRes.Audio
                    $sourceFmtId = [string]$pick.format_id
                    $audioFmtId  = [string]$pickAud.FmtId
                    $srcIsMuxed  = [bool]$pickAud.IsMuxed
                    $srcHeight   = if ($pick.height) { [int]$pick.height } else { $effectiveH }
                    $needsConvert = [bool]$listRes.NeedsConvert
                    $convertH    = [int]$listRes.ConvertH
                    $nativeFmtId = if (-not $needsConvert) { $sourceFmtId } else { $null }
                    $nativeDesc  = [string]$listRes.Desc
                }
            }
            if (-not $skipVideo -and -not $manualChosen) {
                $needsConvert = $true
                if ($bestConvFmt) {
                    $bcAud = Get-BestAudioForVideo $aFormats $bestConvFmt
                    $sourceFmtId = [string]$bestConvFmt.format_id
                    $audioFmtId  = [string]$bcAud.FmtId
                    $srcIsMuxed  = [bool]$bcAud.IsMuxed
                    $srcHeight   = if ($bestConvFmt.height) { [int]$bestConvFmt.height } else { $effectiveH }
                }
                $convertH = [int]$effectiveH
            }
        } else {
            while ($true) {
                Write-Warn "`n  [ВЫБОР] Готового H.264 ${effectiveH}p <=30fps на YouTube нет."
                $optMap = @{}
                $optNum = 1
                if ($bestLower30) {
                    $blAud = Get-BestAudioForVideo $aFormats $bestLower30
                    Write-Ok "    [$optNum] Бережно, БЕЗ конвертации:"
                    Write-StreamCard "       " $bestLower30 $blAud $durSecVal $effectiveH $true $true
                    $optMap["$optNum"] = @{ Action = "ready"; Fmt = $bestLower30; Aud = $blAud }
                    $optNum++
                }
                if ($best60) {
                    $b60Aud = Get-BestAudioForVideo $aFormats $best60
                    Write-Host "    [$optNum] Попробовать БЕЗ конвертации (если ТВ потянет 60fps):" -ForegroundColor White
                    Write-StreamCard "       " $best60 $b60Aud $durSecVal $effectiveH $true $false
                    $optMap["$optNum"] = @{ Action = "ready"; Fmt = $best60; Aud = $b60Aud }
                    $optNum++
                }
                Write-Host "    [$optNum] Сконвертировать в ${effectiveH}p @ 30fps ($($activeEnc.Label)$lpTag)" -ForegroundColor Yellow
                if ($bestConvFmt) {
                    $bcAud = Get-BestAudioForVideo $aFormats $bestConvFmt
                    Write-StreamCard "        исходник:" $bestConvFmt $bcAud $durSecVal $effectiveH $true $false
                    $optMap["$optNum"] = @{ Action = "convert"; Fmt = $bestConvFmt; Aud = $bcAud }
                } else {
                    $optMap["$optNum"] = @{ Action = "convert"; Fmt = $null; Aud = $null }
                }
                $optNum++
                Write-CompactStreamTable $vFormats $aFormats $durSecVal $effectiveH
                Write-Ok   "    [L] Показать ВСЕ доступные потоки ($($vFormats.Count) шт.) с подробными характеристиками"
                Write-Host "    [A] Изменить аудиокодек / битрейт (сейчас: $(Format-AudioSpecLabel $jobAudioCodec $jobAudioBitrate))" -ForegroundColor Cyan
                Write-Host "    [$optNum] Пропустить это видео"
                $optMap["$optNum"] = @{ Action = "skip" }

                $selAns = Read-Host "  Ваш выбор [Enter = 1]"
                if ([string]::IsNullOrWhiteSpace($selAns)) { $selAns = "1" }
                if ($selAns -match '^(a|A|ф|Ф)$') {
                    $audPick = Read-AudioCodecAndBitrate $jobAudioCodec $jobAudioBitrate
                    $jobAudioCodec = $audPick.Codec; $jobAudioBitrate = [int]$audPick.Bitrate
                    continue
                }
                if ($selAns -match '^(l|L|д|Д)$') {
                    $listRes = Show-DetailedStreamSelector $vFormats $aFormats $durSecVal $effectiveH $true $activeEnc $lowPowerConvert
                    if ($listRes.Action -eq "back") { continue }
                    if ($listRes.Action -eq "skip") { $skipVideo = $true; break }
                    $manualChosen = $true
                    $pick = $listRes.Fmt
                    $pickAud = $listRes.Audio
                    $sourceFmtId = [string]$pick.format_id
                    $audioFmtId  = [string]$pickAud.FmtId
                    $srcIsMuxed  = [bool]$pickAud.IsMuxed
                    $srcHeight   = if ($pick.height) { [int]$pick.height } else { $effectiveH }
                    $needsConvert = [bool]$listRes.NeedsConvert
                    $convertH    = [int]$listRes.ConvertH
                    $nativeFmtId = if (-not $needsConvert) { $sourceFmtId } else { $null }
                    $nativeDesc  = [string]$listRes.Desc
                    break
                }

                $chosen = if ($optMap.ContainsKey($selAns)) { $optMap[$selAns] } else { $optMap["1"] }
                if ($chosen.Action -eq "ready") {
                    $pick = $chosen.Fmt
                    $pickAud = $chosen.Aud
                    $nativeFmtId = [string]$pick.format_id
                    $sourceFmtId = $nativeFmtId
                    $audioFmtId  = [string]$pickAud.FmtId
                    $srcIsMuxed  = [bool]$pickAud.IsMuxed
                    $srcHeight   = if ($pick.height) { [int]$pick.height } else { $effectiveH }
                    $convertH    = $srcHeight
                    $nativeDesc  = "itag $nativeFmtId $([int]$pick.height)p @ $([math]::Round([double]$pick.fps))fps (H.264 SDR)"
                    Write-Ok "  [БЫСТРО] Выбран готовый поток $nativeDesc — перекодирование НЕ нужно!"
                    break
                } elseif ($chosen.Action -eq "convert") {
                    $needsConvert = $true
                    if ($chosen.Fmt) {
                        $sourceFmtId = [string]$chosen.Fmt.format_id
                        $audioFmtId  = [string]$chosen.Aud.FmtId
                        $srcIsMuxed  = [bool]$chosen.Aud.IsMuxed
                        $srcHeight   = if ($chosen.Fmt.height) { [int]$chosen.Fmt.height } else { $effectiveH }
                        $nativeDesc  = "itag $sourceFmtId $([int]$chosen.Fmt.height)p @ $([math]::Round([double]$chosen.Fmt.fps))fps"
                    }
                    $convertH = [int]$effectiveH
                    Write-Warn "  [КОНВЕРТАЦИЯ] Скачаем $nativeDesc и пережмём в ${effectiveH}p 30fps ($($activeEnc.Label)$lpTag)."
                    break
                } else {
                    $skipVideo = $true
                    break
                }
            }
        }
    } else {
        Write-Ok "  [ОРИГИНАЛ] Автовыбор до ${effectiveH}p с оригинальным FPS ($(Format-AudioSpecLabel $jobAudioCodec $jobAudioBitrate))."
        if (-not $batchAutoMode) { Write-CompactStreamTable $vFormats $aFormats $durSecVal $effectiveH }
        $quickAns = if ($batchAutoMode) { "" } else { Read-Host "  [Enter = автовыбор | L = все потоки | A = аудио | S = пропустить]" }
        if ($quickAns -match '^(s|S|ы|Ы)$') {
            $skipVideo = $true
        } elseif ($quickAns -match '^(a|A|ф|Ф)$') {
            $audPick = Read-AudioCodecAndBitrate $jobAudioCodec $jobAudioBitrate
            $jobAudioCodec = $audPick.Codec; $jobAudioBitrate = [int]$audPick.Bitrate
        } elseif ($quickAns -match '^(l|L|д|Д)$') {
            $listRes = Show-DetailedStreamSelector $vFormats $aFormats $durSecVal $effectiveH $false $activeEnc $lowPowerConvert
            if ($listRes.Action -eq "skip") {
                $skipVideo = $true
            } elseif ($listRes.Action -eq "chosen") {
                $manualChosen = $true
                $pick = $listRes.Fmt
                $pickAud = $listRes.Audio
                $sourceFmtId = [string]$pick.format_id
                $nativeFmtId = $sourceFmtId
                $audioFmtId  = [string]$pickAud.FmtId
                $srcIsMuxed  = [bool]$pickAud.IsMuxed
                $srcHeight   = if ($pick.height) { [int]$pick.height } else { $effectiveH }
                $convertH    = $srcHeight
                $nativeDesc  = [string]$listRes.Desc
            }
        }
    }

    if ($skipVideo) {
        Write-Warn "  Пропущено пользователем."
        continue
    }

    if ($manualChosen) {
        if ($needsConvert) {
            Write-Warn "  [ВЫБРАНО] $nativeDesc -> конвертация в ${convertH}p 30fps H.264 AAC."
        } else {
            Write-Ok "  [ВЫБРАНО] $nativeDesc — без конвертации!"
        }
    }

    $namedPath = Resolve-NamingOutputPath $jobOutDir $cfg @{
        Title      = if ($rawTitle) { $rawTitle } else { $url }
        Channel    = $vidChannel
        Uploader   = $vidUploader
        UploadDate = $vidUploadDate
        Playlist   = $vidPlaylist
        Index      = $vidPlIndex
        Id         = $vidId
        Res        = if ($srcHeight -gt 0) { "${srcHeight}p" } else { "" }
    }
    $finalJobOutDir = $namedPath.OutDir
    if (-not (Test-Path -LiteralPath $finalJobOutDir)) {
        try { New-Item -ItemType Directory -Path $finalJobOutDir -Force | Out-Null } catch { $finalJobOutDir = $jobOutDir }
    }
    $convLabel = if ($needsConvert) { "Конвертация → ${convertH}p 30fps H.264 AAC ($jobOutCont)" } else { "Без конвертации (копия) · $jobOutCont" }
    Write-Host "  Поток:     $nativeDesc" -ForegroundColor Cyan
    Write-Host "  Обработка: $convLabel" -ForegroundColor $(if ($needsConvert) { "Yellow" } else { "Green" })
    Write-Host "  Файл:      $($finalJobOutDir.Replace($outDir,'').TrimStart('\','/'))\$($namedPath.BaseName).$jobOutCont" -ForegroundColor DarkGray

    $jobs.Add([PSCustomObject]@{
        Index           = $idx
        Url             = $url
        Id              = $vidId
        Title           = $title
        SafeTitle       = $namedPath.BaseName
        DurationSec     = $durSecVal
        EffectiveH      = [int]$effectiveH
        SrcHeight       = [int]$srcHeight
        ConvertH        = [int]$convertH
        TvMode          = $tvMode
        NeedsConvert    = $needsConvert
        NativeFmtId     = $nativeFmtId
        SourceFmtId     = $sourceFmtId
        AudioFmtId      = $audioFmtId
        SrcIsMuxed      = [bool]$srcIsMuxed
        NativeDesc      = $nativeDesc
        EncoderInfo     = $activeEnc
        LowPowerConvert = $lowPowerConvert
        LoopMode        = $loopMode
        ProfileName     = $jobProfName
        SegFormat       = [string]$activeProfile.SegFormat
        OutputContainer = $jobOutCont
        MaxBitrateKbps  = [int]$activeProfile.MaxBitrateKbps
        MaxFileGB       = [double]$activeProfile.MaxFileGB
        StrictMaxSize   = [bool]$activeProfile.StrictMaxSize
        Fragments       = $fragments
        OutDir          = $finalJobOutDir
        ClientArg       = $winningClient
        UseCookies      = [bool]$winningUseCookies
        AudioOnly       = [bool]$isAudioProfile
        AudioFormat     = if ($activeProfile.PSObject.Properties['AudioFormat'] -and $activeProfile.AudioFormat) { [string]$activeProfile.AudioFormat } else { "mp3" }
        AudioCodec      = [string]$jobAudioCodec
        AudioBitrate    = [int]$jobAudioBitrate
        SectionRange    = [string]$sessionSectionRange
        SplitChapters   = [bool]$sessionSplitChapters
        ProfileArgs     = if ($activeProfile.PSObject.Properties['CustomArgs'] -and $activeProfile.CustomArgs) { [string]$activeProfile.CustomArgs } else { "" }
    })
}

if ($jobs.Count -eq 0) {
    Write-Warn "`nНет видео для загрузки. Выход."
    Stop-MihomoAutoProxy $script:mihomoSession
    Read-Host "Нажмите Enter"
    exit 0
}

Write-Host "`n=====================================================" -ForegroundColor DarkCyan
$freeGB = Get-FreeSpaceGB $outDir
if ($freeGB -ge 0) {
    $drvRoot = [System.IO.Path]::GetPathRoot([System.IO.Path]::GetFullPath($outDir))
    Write-Info "Свободно на диске $drvRoot : $freeGB ГБ"
    if ($freeGB -lt 3) {
        Write-Warn "  [ВНИМАНИЕ] Очень мало свободного места! Для длинных 1080p видео с конвертацией нужно примерно 2x от размера файла (~8–12 ГБ)."
        $chg = Read-Host "  Выбрать другую папку для сохранения? (Y/N) [Enter = N]"
        if ($chg -match '^(y|Y|д|Д|yes|да)$') {
            $newDir = Select-DownloadFolder $outDir
            if ($newDir) {
                $outDir = $newDir
                $cfg.OutDir = $newDir
                if (-not (Test-Path -LiteralPath $outDir)) {
                    New-Item -ItemType Directory -Path $outDir -Force | Out-Null
                }
                Save-Settings $cfg
                foreach ($j in $jobs) { $j.OutDir = $outDir }
                Write-Ok "  Новая папка: $outDir (свободно: $(Get-FreeSpaceGB $outDir) ГБ)"
            }
        }
    }
}
Write-Ok "К загрузке готово видео: $($jobs.Count)"
if (-not $autoLinkStart) {
    $go = Read-Host "Начать загрузку? (Y/N) [Enter = Y]"
    if ($go -match '^(n|N|н|Н|no|нет)$') {
        Write-Warn "Отменено."
        Stop-MihomoAutoProxy $script:mihomoSession
        exit 0
    }
} else {
    Write-Info "Автозапуск по профилю «$($activeProfile.Name)» (без подтверждения)..."
}

# 5. Создание и параллельный запуск окон-загрузчиков
$limit = if ($maxParallel -le 0) { $jobs.Count } else { $maxParallel }
Write-Info "`nЗапускаю загрузку (одновременно до $limit видео, по $fragments фрагментов на каждое)...`n"

$active  = New-Object System.Collections.Generic.List[object]
$utf8Bom = New-Object System.Text.UTF8Encoding($true)

function Start-VideoWorker($job) {
    $runGuid    = [guid]::NewGuid().ToString("N").Substring(0, 6)
    $workerPath = Join-Path $env:TEMP ("yt_worker_" + $job.Id + "_" + $runGuid + ".ps1")
    $outExt     = if ($job.OutputContainer -eq 'mkv') { 'mkv' } else { 'mp4' }
    $outExtUp   = $outExt.ToUpper()
    $finalPath  = Join-Path $job.OutDir ("$($job.SafeTitle).$outExt")
    $tmpPrefix  = Join-Path $job.OutDir ("_tmp_$($job.Id)")
    $tmpOutTpl  = "$tmpPrefix.%(ext)s"

    # Общие параметры yt-dlp (EJS solver, чанки 10M и бесконечные повторы при обрывах SSL)
    $tmpCookieCopy = ""
    $ytExtraItems = New-Object System.Collections.Generic.List[string]
    $ytExtraItems.Add("'--remote-components'"); $ytExtraItems.Add("'ejs:github'")
    $ytExtraItems.Add("'--http-chunk-size'");   $ytExtraItems.Add("'10M'")
    $ytExtraItems.Add("'--retries'");           $ytExtraItems.Add("'infinite'")
    $ytExtraItems.Add("'--fragment-retries'");  $ytExtraItems.Add("'infinite'")
    $ytExtraItems.Add("'--retry-sleep'");       $ytExtraItems.Add("'3'")
    $ytExtraItems.Add("'--socket-timeout'");    $ytExtraItems.Add("'30'")

    if ($effectiveProxy) {
        $ytExtraItems.Add("'--proxy'")
        $ytExtraItems.Add("'" + $effectiveProxy.Replace("'", "''") + "'")
    }
    if ($job.ClientArg) {
        $ytExtraItems.Add("'--extractor-args'")
        $ytExtraItems.Add("'" + $job.ClientArg.Replace("'", "''") + "'")
    }
    if ($dep.JsMode -eq "node") {
        $ytExtraItems.Add("'--js-runtimes'")
        $ytExtraItems.Add("'node'")
    }
    if ($job.UseCookies -and $cfg.ProxyMode -ne "mihomo_sub") {
        if ($cfg.CookieMode -eq "file" -and $cfg.CookieFile -and (Test-Path -LiteralPath $cfg.CookieFile)) {
            $tmpCookieCopy = Join-Path $env:TEMP ("yt_cookies_" + $job.Id + "_" + $runGuid + ".txt")
            Copy-Item -LiteralPath $cfg.CookieFile -Destination $tmpCookieCopy -Force
            $ytExtraItems.Add("'--cookies'")
            $ytExtraItems.Add("'" + $tmpCookieCopy.Replace("'", "''") + "'")
        } elseif ($cfg.CookieMode -eq "browser" -and $cfg.CookieBrowser) {
            $ytExtraItems.Add("'--cookies-from-browser'")
            $ytExtraItems.Add("'" + $cfg.CookieBrowser.Replace("'", "''") + "'")
        }
    }
    if ($cfg.PSObject.Properties['UseArchive'] -and $cfg.UseArchive) {
        $archPath = if ($cfg.ArchiveFile) { [string]$cfg.ArchiveFile } else { $defaultArchivePath }
        $ytExtraItems.Add("'--download-archive'")
        $ytExtraItems.Add("'" + $archPath.Replace("'", "''") + "'")
    }
    if ($cfg.SponsorBlockMode -eq "remove") {
        $ytExtraItems.Add("'--sponsorblock-remove'"); $ytExtraItems.Add("'all'")
    } elseif ($cfg.SponsorBlockMode -eq "mark") {
        $ytExtraItems.Add("'--sponsorblock-mark'"); $ytExtraItems.Add("'all'")
    }
    if ($job.SectionRange) {
        $ytExtraItems.Add("'--download-sections'")
        $ytExtraItems.Add("'" + $job.SectionRange.Replace("'", "''") + "'")
        $ytExtraItems.Add("'--force-keyframes-at-cuts'")
    }
    if ($job.SplitChapters) {
        $ytExtraItems.Add("'--split-chapters'")
    }
    if ($cfg.EmbedSubs -and -not $job.AudioOnly) {
        $sLang = if ($cfg.SubLangs) { [string]$cfg.SubLangs } else { "ru,en" }
        $ytExtraItems.Add("'--write-subs'"); $ytExtraItems.Add("'--write-auto-subs'")
        $ytExtraItems.Add("'--embed-subs'"); $ytExtraItems.Add("'--sub-langs'")
        $ytExtraItems.Add("'" + $sLang.Replace("'", "''") + "'")
    }
    if ($cfg.EmbedThumbnail -or $job.AudioOnly) {
        $ytExtraItems.Add("'--embed-thumbnail'")
    }
    if ($cfg.EmbedMetadata -or $job.AudioOnly) {
        $ytExtraItems.Add("'--embed-metadata'")
    }
    $combinedCustom = ("$($cfg.CustomArgs) $($job.ProfileArgs)").Trim()
    if ($combinedCustom) {
        $tokMatches = [regex]::Matches($combinedCustom, '"([^"]*)"|''([^'']*)''|(\S+)')
        foreach ($tm in $tokMatches) {
            $tv = if ($tm.Groups[1].Success) { $tm.Groups[1].Value } elseif ($tm.Groups[2].Success) { $tm.Groups[2].Value } else { $tm.Groups[3].Value }
            if ($tv) { $ytExtraItems.Add("'" + $tv.Replace("'", "''") + "'") }
        }
    }
    $ytExtraLiteral = "@(" + ($ytExtraItems -join ", ") + ")"

    $qUrl       = $job.Url.Replace("'", "''")
    $qFinal     = $finalPath.Replace("'", "''")
    $qTmpTpl    = $tmpOutTpl.Replace("'", "''")
    $qTmpPref   = $tmpPrefix.Replace("'", "''")
    $qTitle     = $job.Title.Replace("'", "''")
    $qWorker    = $workerPath.Replace("'", "''")
    $qFmtId     = if ($job.NativeFmtId) { $job.NativeFmtId.Replace("'", "''") } else { "" }
    $qSrcFmtId  = if ($job.SourceFmtId) { $job.SourceFmtId.Replace("'", "''") } else { $qFmtId }
    $qAudFmtId  = if ($job.AudioFmtId)  { $job.AudioFmtId.Replace("'", "''") } else { "" }
    $srcIsMuxed = [bool]$job.SrcIsMuxed
    $convH      = if ($job.ConvertH -gt 0) { [int]$job.ConvertH } else { [int]$job.EffectiveH }
    $scaleMaxH  = if ($job.NeedsConvert -and $job.SrcHeight -gt $convH -and $convH -gt 0) { [int]$convH } else { 0 }
    $qExtraPath = $workerExtraPath.Replace("'", "''")
    $qTmpCookie = $tmpCookieCopy.Replace("'", "''")
    $qFfmpeg    = $dep.FfmpegPath.Replace("'", "''")
    $qFfprobe   = if ($dep.FfprobePath) { $dep.FfprobePath.Replace("'", "''") } else { "" }
    $encObj     = $job.EncoderInfo
    $qEncLabel  = $encObj.Label.Replace("'", "''")
    $qEncMode   = $encObj.Mode.Replace("'", "''")
    $qEncVar    = if ($encObj.Variant) { $encObj.Variant.Replace("'", "''") } else { "" }
    $qCpuPreset = if ($encObj.CpuPreset) { $encObj.CpuPreset.Replace("'", "''") } else { "veryfast" }
    $qNatDesc   = if ($job.NativeDesc) { $job.NativeDesc.Replace("'", "''") } else { "готовый поток" }
    $cpuThreads = if ($job.LowPowerConvert) { [Math]::Max(2, [int][Math]::Floor($hw.Threads / 2)) } else { 0 }
    $encIsHwLit = if ($encObj.IsHw) { '$true' } else { '$false' }
    $lpLit      = if ($job.LowPowerConvert) { '$true' } else { '$false' }
    $qLoopMode  = if ($job.LoopMode) { [string]$job.LoopMode } else { "off" }
    $qSegFmt    = if ($job.SegFormat -in @('mp4', 'ts', 'none')) { [string]$job.SegFormat } else { "ts" }
    $qProfName  = if ($job.ProfileName) { ([string]$job.ProfileName).Replace("'", "''") } else { "Универсальный" }
    $qMaxBr     = [int]$job.MaxBitrateKbps
    $qMaxGbInv  = [string]::Format([System.Globalization.CultureInfo]::InvariantCulture, "{0:0.##}", [double]$job.MaxFileGB)
    $strictLit  = if ($job.StrictMaxSize) { '$true' } else { '$false' }
    $durInv     = [string]::Format([System.Globalization.CultureInfo]::InvariantCulture, "{0:0.##}", [double]$job.DurationSec)
    $qAudioCodec = if ($job.PSObject.Properties['AudioCodec'] -and ([string]$job.AudioCodec -in @('auto', 'aac', 'ac3', 'mp3', 'opus'))) { [string]$job.AudioCodec } else { 'auto' }
    $qAudioBitrate = if ($job.PSObject.Properties['AudioBitrate']) { [int]$job.AudioBitrate } else { 0 }

    $progressHelper = @'
function Format-WinArg([string]$a) {
    if ([string]::IsNullOrEmpty($a)) { return '""' }
    if ($a -notmatch '[\s"]') { return $a }
    $escaped = $a -replace '(\\*)"', '$1$1\"'
    $escaped = $escaped -replace '(\\+)$', '$1$1'
    return '"' + $escaped + '"'
}

function Format-TimeShort([double]$sec) {
    if ($sec -lt 0 -or [double]::IsNaN($sec) -or [double]::IsInfinity($sec)) { return '--:--' }
    $ts = [TimeSpan]::FromSeconds([Math]::Floor($sec))
    if ($ts.TotalHours -ge 1) {
        return ('{0:00}:{1:00}:{2:00}' -f [int][Math]::Floor($ts.TotalHours), $ts.Minutes, $ts.Seconds)
    }
    return ('{0:00}:{1:00}' -f $ts.Minutes, $ts.Seconds)
}

$script:movieTsCache = @{}
function Get-MovieTimescaleArgs([string]$ffmpegPath) {
    if (-not $ffmpegPath) { return @() }
    if (-not $script:movieTsCache.ContainsKey($ffmpegPath)) {
        $supported = $false
        try {
            $helpTxt = (& $ffmpegPath -hide_banner -h muxer=mp4 2>&1) | Out-String
            if ($helpTxt -match 'movie_timescale') { $supported = $true }
        } catch {}
        $script:movieTsCache[$ffmpegPath] = $supported
    }
    if ($script:movieTsCache[$ffmpegPath]) { return @('-movie_timescale', '1000') }
    return @()
}

function Get-WorkerAudioArgs([string]$TargetCodec, [int]$TargetBitrate, [string]$SrcCodec, [int]$SrcBitrate) {
    $tc = if ($TargetCodec) { $TargetCodec.ToLower() } else { 'auto' }
    $sc = if ($SrcCodec) { $SrcCodec.ToLower() } else { '' }
    if ($tc -eq 'auto') {
        return @{ Args = @('-c:a', 'copy'); Note = "копирование ($sc)"; NeedsEncode = $false; Kbps = if ($SrcBitrate -ge 32 -and $SrcBitrate -le 640) { $SrcBitrate } else { 132 } }
    }
    $sameCodec = ($sc -eq $tc) -or ($tc -eq 'aac' -and $sc -eq 'aac')
    $brOk = ($TargetBitrate -le 0) -or ($SrcBitrate -gt 0 -and [Math]::Abs($SrcBitrate - $TargetBitrate) -le 24)
    if ($sameCodec -and $brOk) {
        return @{ Args = @('-c:a', 'copy'); Note = "копирование $($tc.ToUpper()) (совпадает)"; NeedsEncode = $false; Kbps = if ($SrcBitrate -gt 0) { $SrcBitrate } else { 160 } }
    }
    $effBr = if ($TargetBitrate -gt 0) { $TargetBitrate } else { switch ($tc) { 'ac3' { 384 } 'mp3' { 192 } 'opus' { 128 } default { 192 } } }
    switch ($tc) {
        'aac'  { return @{ Args = @('-c:a', 'aac', '-profile:a', 'aac_low', '-ac', '2', '-ar', '48000', '-b:a', "${effBr}k"); Note = "AAC-LC ${effBr}k 48kHz"; NeedsEncode = $true; Kbps = $effBr } }
        'ac3'  { return @{ Args = @('-c:a', 'ac3', '-ac', '2', '-ar', '48000', '-b:a', "${effBr}k"); Note = "AC3 ${effBr}k 48kHz"; NeedsEncode = $true; Kbps = $effBr } }
        'mp3'  { return @{ Args = @('-c:a', 'libmp3lame', '-ac', '2', '-ar', '44100', '-b:a', "${effBr}k"); Note = "MP3 ${effBr}k 44.1kHz"; NeedsEncode = $true; Kbps = $effBr } }
        'opus' { return @{ Args = @('-c:a', 'libopus', '-b:a', "${effBr}k"); Note = "Opus ${effBr}k"; NeedsEncode = $true; Kbps = $effBr } }
        default { return @{ Args = @('-c:a', 'copy'); Note = "копирование ($sc)"; NeedsEncode = $false; Kbps = 132 } }
    }
}

function Invoke-WorkerAudioRemux([string]$FfmpegExe, [string]$FfprobeExe, [string]$FilePath, [string]$TargetCodec, [int]$TargetBitrate, [string]$Container) {
    if (-not $TargetCodec -or $TargetCodec -eq 'auto') { return }
    if (-not $FfmpegExe -or -not (Test-Path -LiteralPath $FfmpegExe)) { return }
    if (-not (Test-Path -LiteralPath $FilePath)) { return }
    $srcCodec = ''; $srcBr = 0
    if ($FfprobeExe -and (Test-Path -LiteralPath $FfprobeExe)) {
        try {
            $lines = @(& $FfprobeExe -v error -select_streams a:0 -show_entries stream=codec_name,bit_rate -of default=noprint_wrappers=1 -- $FilePath 2>$null)
            foreach ($ln in $lines) {
                if ($ln -match '^codec_name=(.+)$') { $srcCodec = $Matches[1].Trim().ToLower() }
                elseif ($ln -match '^bit_rate=(\d+)$') {
                    $abps = [double]$Matches[1]
                    if ($abps -ge 16000 -and $abps -le 1500000) { $srcBr = [int][Math]::Round($abps / 1000.0) }
                }
            }
        } catch {}
    }
    $spec = Get-WorkerAudioArgs -TargetCodec $TargetCodec -TargetBitrate $TargetBitrate -SrcCodec $srcCodec -SrcBitrate $srcBr
    if (-not $spec.NeedsEncode) {
        Write-Host "  [Аудио] Перекодирование не требуется: $($spec.Note)" -ForegroundColor DarkGreen
        return
    }
    Write-Host "  [Аудио] Видео копируется без потерь, перекодирую ТОЛЬКО аудио -> $($spec.Note)..." -ForegroundColor Cyan
    $ext = [System.IO.Path]::GetExtension($FilePath)
    $tmpOut = [System.IO.Path]::Combine((Split-Path -Parent $FilePath), ([System.IO.Path]::GetFileNameWithoutExtension($FilePath) + '_audtmp' + $ext))
    $ffArgs = @('-y', '-hide_banner', '-loglevel', 'error', '-i', $FilePath, '-map', '0:v:0?', '-map', '0:a:0?', '-map', '0:s?', '-c:v', 'copy')
    $ffArgs += $spec.Args
    $ffArgs += @('-c:s', 'copy')
    if ($Container -eq 'mp4' -or $ext.ToLower() -eq '.mp4') {
        $ffArgs += (Get-MovieTimescaleArgs $FfmpegExe)
        $ffArgs += @('-movflags', '+faststart')
    }
    $ffArgs += @($tmpOut)
    & $FfmpegExe @ffArgs
    if ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $tmpOut) -and (Get-Item -LiteralPath $tmpOut).Length -gt 0) {
        Move-Item -LiteralPath $tmpOut -Destination $FilePath -Force
        Write-Host "  [Аудио] Готово: $($spec.Note) (видео осталось нетронутым)" -ForegroundColor Green
    } else {
        if (Test-Path -LiteralPath $tmpOut) { Remove-Item -LiteralPath $tmpOut -Force -ErrorAction SilentlyContinue }
        Write-Host "  [Аудио] Не удалось перекодировать аудио — сохранён оригинал." -ForegroundColor Yellow
    }
}

function Invoke-FfmpegWithProgress {
    param(
        [string]$FfmpegExe,
        [string]$InputFile,
        [string]$OutputFile,
        [string[]]$InputArgs = @(),
        [string[]]$VideoCodecArgs,
        [string[]]$AudioCodecArgs,
        [double]$TotalSec,
        [bool]$LowPower = $true,
        [int]$ScaleMaxHeight = 0,
        [double]$SeekSec = 0,
        [double]$OffsetSec = 0,
        [string]$SegmentPattern = '',
        [int]$SegmentStartNumber = 0,
        [int]$SegmentSeconds = 300,
        [string]$SegmentCsv = ''
    )

    $vfArgs = @()
    if ($ScaleMaxHeight -gt 0) {
        $vfArgs = @('-vf', "scale=-2:$ScaleMaxHeight")
    }
    $seekArgs = @()
    if ($SeekSec -gt 0.05) {
        $seekStr = [string]::Format([System.Globalization.CultureInfo]::InvariantCulture, '{0:0.###}', $SeekSec)
        $seekArgs = @('-ss', $seekStr)
    }

    $outArgs = @()
    if ($SegmentPattern) {
        $segListArgs = @()
        if ($SegmentCsv) {
            $segListArgs = @('-segment_list', $SegmentCsv, '-segment_list_flags', '+live')
        }
        $segFmt = if ($SegmentPattern -match '\.ts$') { 'mpegts' } else { 'mp4' }
        $segTsArgs = if ($segFmt -eq 'mp4') { @('-video_track_timescale', '15360') } else { @() }
        $outArgs = @('-g', '60', '-f', 'segment', '-segment_time', [string]$SegmentSeconds, '-segment_format', $segFmt, '-reset_timestamps', '1') + $segTsArgs + $segListArgs + @('-segment_start_number', [string]$SegmentStartNumber, $SegmentPattern)
    } elseif ($OutputFile -match '\.mkv$') {
        $outArgs = @('-map_metadata', '-1', $OutputFile)
    } else {
        $outArgs = @('-map_metadata', '-1', '-video_track_timescale', '15360') + (Get-MovieTimescaleArgs $FfmpegExe) + @('-movflags', '+faststart', $OutputFile)
    }

    $inClean  = @($InputArgs      | Where-Object { -not [string]::IsNullOrEmpty($_) })
    $vClean   = @($VideoCodecArgs | Where-Object { -not [string]::IsNullOrEmpty($_) })
    $aClean   = @($AudioCodecArgs | Where-Object { -not [string]::IsNullOrEmpty($_) })
    $rawArgs  = @('-hide_banner', '-y', '-nostats', '-loglevel', 'error', '-progress', 'pipe:1') + $inClean + $seekArgs + @('-i', $InputFile, '-fps_mode', 'cfr', '-r', '30', '-color_primaries', 'bt709', '-color_trc', 'bt709', '-colorspace', 'bt709', '-max_muxing_queue_size', '4096') + $vfArgs + $vClean + $aClean + $outArgs
    $allArgs  = @($rawArgs | Where-Object { -not [string]::IsNullOrEmpty($_) })

    $argLine = ($allArgs | ForEach-Object { Format-WinArg $_ }) -join ' '
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $FfmpegExe
    $psi.Arguments = $argLine
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $proc = $null
    $errText = ''
    $fillChar  = [char]0x2588
    $emptyChar = [char]0x2591
    $lastW = 0

    try {
        $proc = [System.Diagnostics.Process]::Start($psi)
        if ($LowPower) {
            try { $proc.PriorityClass = [System.Diagnostics.ProcessPriorityClass]::BelowNormal } catch {}
        }
        $errTask = $proc.StandardError.ReadToEndAsync()

        $curSec = 0.0
        $fpsText = '--'
        $spdNum = 0.0
        $spdText = '--'

        while (-not $proc.StandardOutput.EndOfStream) {
            $line = $proc.StandardOutput.ReadLine()
            if (-not $line) { continue }
            $eq = $line.IndexOf('=')
            if ($eq -lt 1) { continue }
            $k = $line.Substring(0, $eq).Trim()
            $v = $line.Substring($eq + 1).Trim()

            switch ($k) {
                'out_time_us' {
                    $tmp = 0.0
                    if ([double]::TryParse($v, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$tmp) -and $tmp -ge 0) {
                        $curSec = $tmp / 1000000.0
                    }
                }
                'out_time_ms' {
                    $tmp = 0.0
                    if ([double]::TryParse($v, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$tmp) -and $tmp -ge 0) {
                        $curSec = $tmp / 1000000.0
                    }
                }
                'out_time' {
                    if ($v -match '^(\d+):(\d+):(\d+(?:\.\d+)?)') {
                        $curSec = ([double]$Matches[1] * 3600) + ([double]$Matches[2] * 60) + [double]::Parse($Matches[3], [System.Globalization.CultureInfo]::InvariantCulture)
                    }
                }
                'fps' {
                    $tmp = 0.0
                    if ([double]::TryParse($v, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$tmp) -and $tmp -gt 0) {
                        $fpsText = ('{0:0}' -f $tmp)
                    }
                }
                'speed' {
                    $cleanSpd = $v.TrimEnd('x', 'X')
                    $tmp = 0.0
                    if ([double]::TryParse($cleanSpd, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$tmp) -and $tmp -gt 0) {
                        $spdNum = $tmp
                        $spdText = ('{0:0.0#}x' -f $tmp)
                    }
                }
                'progress' {
                    $winW = 92
                    try { $winW = [Math]::Max(55, $Host.UI.RawUI.WindowSize.Width - 2) } catch {}
                    $absSec = $OffsetSec + $curSec

                    if ($TotalSec -gt 0) {
                        $pct = [Math]::Min(100.0, [Math]::Max(0.0, ($absSec / $TotalSec) * 100.0))
                        if ($v -eq 'end') { $pct = 100.0; $absSec = $TotalSec }
                        $etaSec = -1.0
                        if ($v -ne 'end') {
                            if ($spdNum -gt 0.01) {
                                $etaSec = [Math]::Max(0.0, ($TotalSec - $absSec) / $spdNum)
                            } elseif ($curSec -gt 2.0 -and ($TotalSec - $absSec) -gt 0) {
                                $etaSec = $sw.Elapsed.TotalSeconds * (($TotalSec - $absSec) / $curSec)
                            }
                        }
                        $etaText = if ($v -eq 'end') { 'готово' } elseif ($etaSec -ge 0) { '~' + (Format-TimeShort $etaSec) } else { '--:--' }
                        $suffix = (' {0,5:0.0}% | {1}/{2} | {3}fps | {4} | {5}' -f $pct, (Format-TimeShort $absSec), (Format-TimeShort $TotalSec), $fpsText, $spdText, $etaText)
                        $barW = [Math]::Min(28, [Math]::Max(10, $winW - $suffix.Length - 5))
                        $filled = [int][Math]::Round(($pct / 100.0) * $barW)
                        $filled = [Math]::Max(0, [Math]::Min($barW, $filled))
                        $bar = ([string]$fillChar * $filled) + ([string]$emptyChar * ($barW - $filled))
                        $row = "  [$bar]$suffix"
                    } else {
                        $row = ('  Конвертация: {0} | {1}fps | {2} | прошло {3}' -f (Format-TimeShort $absSec), $fpsText, $spdText, (Format-TimeShort $sw.Elapsed.TotalSeconds))
                    }

                    if ($row.Length -gt $winW) { $row = $row.Substring(0, $winW) }
                    $padW = [Math]::Max($lastW, $row.Length)
                    $lastW = $row.Length
                    [Console]::Write("`r" + $row.PadRight($padW))
                }
            }
        }

        $proc.WaitForExit()
        $errText = $errTask.GetAwaiter().GetResult()
        $sw.Stop()

        if ($proc.ExitCode -eq 0) {
            $winW = 92
            try { $winW = [Math]::Max(55, $Host.UI.RawUI.WindowSize.Width - 2) } catch {}
            $doneLabel = if ($SegmentPattern) { 'Сегменты готовы за ' } else { 'Готово за ' }
            $doneMsg = ('  [' + ([string]$fillChar * 24) + '] 100.0% | ' + $doneLabel + (Format-TimeShort $sw.Elapsed.TotalSeconds))
            if ($doneMsg.Length -gt $winW) { $doneMsg = $doneMsg.Substring(0, $winW) }
            [Console]::WriteLine("`r" + $doneMsg.PadRight([Math]::Max($lastW, $doneMsg.Length)))
        } else {
            [Console]::WriteLine('')
        }

        $absReached = $OffsetSec + $curSec
        $reachedPct = if ($TotalSec -gt 0) { [Math]::Min(100.0, ($absReached / $TotalSec) * 100.0) } else { 0.0 }
        return @{ ExitCode = $proc.ExitCode; StdErr = $errText; ReachedSec = $absReached; ReachedPct = $reachedPct }
    } finally {
        if ($proc) { $proc.Dispose() }
    }
}

function Get-CompletedSegmentsInfo([string]$SegDir, [string]$FfprobeExe) {
    $empty = @{ Count = 0; NextIdx = 0; DoneSec = 0.0; Files = @() }
    if (-not $SegDir -or -not (Test-Path -LiteralPath $SegDir)) { return $empty }

    $candidates = @(Get-ChildItem -LiteralPath $SegDir -Filter 'part_*.ts' -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^part_(\d+)\.ts$' } |
        ForEach-Object { [PSCustomObject]@{ File = $_; Idx = [int]([regex]::Match($_.Name, '^part_(\d+)\.ts$').Groups[1].Value) } } |
        Sort-Object Idx)

    if ($candidates.Count -eq 0) {
        $candidates = @(Get-ChildItem -LiteralPath $SegDir -Filter 'part_*.mp4' -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match '^part_(\d+)\.mp4$' } |
            ForEach-Object { [PSCustomObject]@{ File = $_; Idx = [int]([regex]::Match($_.Name, '^part_(\d+)\.mp4$').Groups[1].Value) } } |
            Sort-Object Idx)
    }

    if ($candidates.Count -eq 0) { return $empty }

    $validFiles = New-Object System.Collections.Generic.List[string]
    $doneSec = 0.0
    $expectedIdx = 0
    $brokenFound = $false

    foreach ($item in $candidates) {
        if ($brokenFound -or $item.Idx -ne $expectedIdx) {
            Remove-Item -LiteralPath $item.File.FullName -Force -ErrorAction SilentlyContinue
            $brokenFound = $true
            continue
        }
        if ($item.File.Length -lt 1024) {
            Remove-Item -LiteralPath $item.File.FullName -Force -ErrorAction SilentlyContinue
            $brokenFound = $true
            continue
        }
        $hasVideo = $false
        $dur = 0.0
        if ($FfprobeExe -and (Test-Path -LiteralPath $FfprobeExe)) {
            try {
                $probeLines = @(& $FfprobeExe -v error -select_streams v:0 -show_entries stream=codec_type -show_entries format=duration -of default=noprint_wrappers=1 -- $item.File.FullName 2>$null)
                foreach ($pl in $probeLines) {
                    if ($pl -match '^codec_type=video$') { $hasVideo = $true }
                    elseif ($pl -match '^duration=(.+)$') {
                        $tmpD = 0.0
                        if ([double]::TryParse($Matches[1].Trim(), [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$tmpD)) {
                            $dur = $tmpD
                        }
                    }
                }
            } catch {}
        }
        if (-not $hasVideo -or $dur -lt 1.0) {
            Remove-Item -LiteralPath $item.File.FullName -Force -ErrorAction SilentlyContinue
            $brokenFound = $true
            continue
        }
        $validFiles.Add($item.File.Name)
        $doneSec += $dur
        $expectedIdx++
    }

    return @{
        Count   = $validFiles.Count
        NextIdx = $expectedIdx
        DoneSec = $doneSec
        Files   = $validFiles.ToArray()
    }
}

function Join-FfmpegSegments([string]$FfmpegExe, [string]$SegDir, [string[]]$FileNames, [string]$OutputFile) {
    if (-not $FileNames -or $FileNames.Count -eq 0) {
        return @{ ExitCode = 1; StdErr = 'Нет готовых сегментов для склейки.' }
    }
    $listPath = Join-Path $SegDir 'filelist.txt'
    $listLines = $FileNames | ForEach-Object { "file '$_'" }
    [System.IO.File]::WriteAllLines($listPath, $listLines, (New-Object System.Text.UTF8Encoding -ArgumentList @($false)))

    $fullOut = [System.IO.Path]::GetFullPath($OutputFile)
    $isTsSeg = ($FileNames[0] -match '\.ts$')
    $genPtsArgs = if ($isTsSeg) { @('-fflags', '+genpts') } else { @() }
    $metaArgs   = if ($isTsSeg) { @('-map_metadata', '-1') } else { @() }
    $bsfArgs    = if ($isTsSeg) { @('-bsf:a', 'aac_adtstoasc') } else { @() }
    $isMkvOut = ($fullOut -match '\.mkv$')
    $muxTail  = if ($isMkvOut) { @($fullOut) } else { @('-video_track_timescale', '15360') + (Get-MovieTimescaleArgs $FfmpegExe) + @('-movflags', '+faststart', $fullOut) }
    $rawJoin = @('-hide_banner', '-y', '-loglevel', 'error') + $genPtsArgs + @('-f', 'concat', '-safe', '0', '-i', 'filelist.txt') + $metaArgs + @('-c', 'copy') + $bsfArgs + $muxTail
    $allArgs = @($rawJoin | Where-Object { -not [string]::IsNullOrEmpty($_) })
    $argLine = ($allArgs | ForEach-Object { Format-WinArg $_ }) -join ' '

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $FfmpegExe
    $psi.Arguments = $argLine
    $psi.WorkingDirectory = $SegDir
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8

    $proc = $null
    try {
        $proc = [System.Diagnostics.Process]::Start($psi)
        $outTask = $proc.StandardOutput.ReadToEndAsync()
        $errTask = $proc.StandardError.ReadToEndAsync()
        $proc.WaitForExit()
        [void]$outTask.GetAwaiter().GetResult()
        $errText = $errTask.GetAwaiter().GetResult()
        if ($proc.ExitCode -ne 0 -and (Test-Path -LiteralPath $fullOut)) {
            Remove-Item -LiteralPath $fullOut -Force -ErrorAction SilentlyContinue
        }
        return @{ ExitCode = $proc.ExitCode; StdErr = $errText }
    } catch {
        if (Test-Path -LiteralPath $fullOut) {
            Remove-Item -LiteralPath $fullOut -Force -ErrorAction SilentlyContinue
        }
        return @{ ExitCode = 1; StdErr = $_.Exception.Message }
    } finally {
        if ($proc) { $proc.Dispose() }
    }
}

function Clear-SegmentFiles([string]$SegDir) {
    if (-not $SegDir -or -not (Test-Path -LiteralPath $SegDir)) { return }
    Get-ChildItem -LiteralPath $SegDir -Filter 'part_*.ts' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    Get-ChildItem -LiteralPath $SegDir -Filter 'part_*.mp4' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    foreach ($fn in @('manifest.csv', 'filelist.txt')) {
        $fp = Join-Path $SegDir $fn
        if (Test-Path -LiteralPath $fp) { Remove-Item -LiteralPath $fp -Force -ErrorAction SilentlyContinue }
    }
}

function Set-KeepAwake([bool]$enable) {
    try {
        if (-not ('YtSleepGuard' -as [type])) {
            Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; public static class YtSleepGuard { [DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint esFlags); }' -ErrorAction Stop | Out-Null
        }
        if ($enable) {
            [void][YtSleepGuard]::SetThreadExecutionState(0x80000001)
        } else {
            [void][YtSleepGuard]::SetThreadExecutionState(0x80000000)
        }
    } catch {}
}

function Format-ExitCodeHex([int]$code) {
    $u = [BitConverter]::ToUInt32([BitConverter]::GetBytes($code), 0)
    return ("{0} (0x{1:X8})" -f $code, $u)
}

function Write-FfmpegErrorLog([string]$logPath, [string]$stageLabel, $res) {
    $codeTxt = Format-ExitCodeHex ([int]$res.ExitCode)
    $pctTxt = ('{0:0.0}%' -f [double]$res.ReachedPct)
    $timeTxt = Format-TimeShort ([double]$res.ReachedSec)
    $errTrim = if ($res.StdErr) { $res.StdErr.Trim() } else { '' }
    Write-Host "  [!] Сбой ($stageLabel) на $pctTxt ($timeTxt) | Код выхода: $codeTxt" -ForegroundColor Red
    if ($errTrim) {
        $lines = @($errTrim -split '\r?\n' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Last 6)
        foreach ($ln in $lines) { Write-Host "      $ln" -ForegroundColor DarkRed }
    } else {
        Write-Host "      FFmpeg не оставил текста ошибки (часто это сброс драйвера GPU/TDR, нехватка VRAM/места или закрытие процесса)." -ForegroundColor DarkYellow
    }
    try {
        $stamp = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
        $body = "[$stamp] $stageLabel`r`nProgress: $pctTxt ($timeTxt)`r`nExitCode: $codeTxt`r`nStdErr:`r`n$errTrim`r`n`r`n"
        [System.IO.File]::AppendAllText($logPath, $body, (New-Object System.Text.UTF8Encoding -ArgumentList @($true)))
        Write-Host "      Лог сохранён: $logPath" -ForegroundColor DarkGray
    } catch {}
}

function Read-ChoiceWithTimeout([int]$seconds, [string]$defaultVal, [string[]]$validKeys) {
    try {
        while ([Console]::KeyAvailable) { [void][Console]::ReadKey($true) }
    } catch {
        return $defaultVal
    }
    $deadline = (Get-Date).AddSeconds($seconds)
    $lastSec = -1
    $lastLen = 0
    while ($true) {
        $rem = [int][Math]::Ceiling(($deadline - (Get-Date)).TotalSeconds)
        if ($rem -le 0) {
            $msg = "  [Таймер $seconds сек] Автовыбор: [$defaultVal]"
            [Console]::WriteLine("`r" + $msg.PadRight([Math]::Max($lastLen, $msg.Length)))
            return $defaultVal
        }
        if ($rem -ne $lastSec) {
            $lastSec = $rem
            $line = "  Ваш выбор [$($validKeys -join '/') | Enter = $defaultVal] — автовыбор [$defaultVal] через $rem сек... "
            $lastLen = [Math]::Max($lastLen, $line.Length)
            [Console]::Write("`r" + $line.PadRight($lastLen))
        }
        try {
            if ([Console]::KeyAvailable) {
                $key = [Console]::ReadKey($true)
                if ($key.Key -eq [ConsoleKey]::Enter) {
                    $msg = "  Выбрано: [$defaultVal]"
                    [Console]::WriteLine("`r" + $msg.PadRight([Math]::Max($lastLen, $msg.Length)))
                    return $defaultVal
                }
                $ch = [string]$key.KeyChar
                if ($validKeys -contains $ch) {
                    $msg = "  Выбрано: [$ch]"
                    [Console]::WriteLine("`r" + $msg.PadRight([Math]::Max($lastLen, $msg.Length)))
                    return $ch
                }
            }
        } catch {
            return $defaultVal
        }
        Start-Sleep -Milliseconds 100
    }
}

function Get-SmartBitratePlan([int]$Height, [int]$SrcVideoKbps) {
    if ($Height -le 480) {
        $minK = 500; $maxK = 1400; $defK = 1000
    } elseif ($Height -le 720) {
        $minK = 900; $maxK = 2600; $defK = 2000
    } elseif ($Height -le 1080) {
        $minK = 1400; $maxK = 4500; $defK = 3400
    } else {
        $minK = 4500; $maxK = 14000; $defK = 10000
    }

    if ($SrcVideoKbps -gt 200) {
        $targetK = [int][Math]::Max($minK, [Math]::Min($maxK, [Math]::Round($SrcVideoKbps * 0.90)))
    } else {
        $targetK = $defK
    }
    $maxRateK = [int][Math]::Round($targetK * 1.35)
    $bufSizeK = [int][Math]::Round($targetK * 2.0)
    return @{ TargetKbps = $targetK; MaxRateKbps = $maxRateK; BufSizeKbps = $bufSizeK }
}

function Build-SmartCodecArgs([string]$Mode, [string]$Variant, [int]$TargetK, [int]$MaxRateK, [int]$BufSizeK, [string]$CpuPreset, [int]$CpuThreads, [int]$Height = 1080) {
    $tk = "${TargetK}k"
    $mk = "${MaxRateK}k"
    $bk = "${BufSizeK}k"
    $h264Lvl = if ($Height -le 1080) { '4.0' } else { '5.1' }
    switch ($Mode) {
        'amf' {
            if ($Variant -eq 'qvbr_bf2') {
                return @('-c:v', 'h264_amf', '-profile:v', 'high', '-level:v', $h264Lvl, '-quality', 'balanced', '-rc', 'qvbr', '-qvbr_quality_level', '23', '-bf', '2', '-b:v', $tk, '-maxrate', $mk, '-bufsize', $bk, '-preanalysis', '0', '-pix_fmt', 'nv12')
            }
            if ($Variant -eq 'qvbr') {
                return @('-c:v', 'h264_amf', '-profile:v', 'high', '-level:v', $h264Lvl, '-quality', 'balanced', '-rc', 'qvbr', '-qvbr_quality_level', '23', '-b:v', $tk, '-maxrate', $mk, '-bufsize', $bk, '-preanalysis', '0', '-pix_fmt', 'nv12')
            }
            if ($Variant -eq 'cqp_safe') {
                return @('-c:v', 'h264_amf', '-profile:v', 'high', '-level:v', $h264Lvl, '-rc', 'cqp', '-qp_i', '26', '-qp_p', '26', '-quality', 'balanced', '-pix_fmt', 'nv12')
            }
            if ($Variant -eq 'vbr_peak_safe') {
                return @('-c:v', 'h264_amf', '-profile:v', 'high', '-level:v', $h264Lvl, '-rc', 'vbr_peak', '-quality', 'balanced', '-b:v', $tk, '-maxrate', $mk, '-bufsize', $bk, '-preanalysis', '0', '-pix_fmt', 'nv12')
            }
            if ($Variant -eq 'b_only') {
                return @('-c:v', 'h264_amf', '-quality', 'balanced', '-b:v', $tk, '-pix_fmt', 'nv12')
            }
            return @('-c:v', 'h264_amf', '-profile:v', 'high', '-level:v', $h264Lvl, '-rc', 'vbr_peak', '-quality', 'balanced', '-b:v', $tk, '-maxrate', $mk, '-bufsize', $bk, '-pix_fmt', 'nv12')
        }
        'nvenc' {
            if ($Variant -eq 'fast_vbr') {
                return @('-c:v', 'h264_nvenc', '-profile:v', 'high', '-level:v', $h264Lvl, '-preset', 'fast', '-cq', '26', '-b:v', $tk, '-maxrate', $mk, '-bufsize', $bk, '-pix_fmt', 'yuv420p')
            }
            return @('-c:v', 'h264_nvenc', '-profile:v', 'high', '-level:v', $h264Lvl, '-preset', 'p4', '-rc', 'vbr', '-cq', '26', '-b:v', $tk, '-maxrate', $mk, '-bufsize', $bk, '-pix_fmt', 'yuv420p')
        }
        'qsv' {
            if ($Variant -eq 'vbr_basic') {
                return @('-c:v', 'h264_qsv', '-profile:v', 'high', '-level:v', $h264Lvl, '-b:v', $tk, '-maxrate', $mk, '-bufsize', $bk, '-pix_fmt', 'nv12')
            }
            return @('-c:v', 'h264_qsv', '-profile:v', 'high', '-level:v', $h264Lvl, '-preset', 'veryfast', '-b:v', $tk, '-maxrate', $mk, '-bufsize', $bk, '-pix_fmt', 'nv12')
        }
        default {
            $thVal = if ($CpuThreads -gt 0) { [string]$CpuThreads } else { '0' }
            $crf = if ($Variant -eq 'tv_exact') { '23' } elseif ($CpuPreset -eq 'superfast') { '23' } elseif ($CpuPreset -eq 'fast') { '21' } else { '22' }
            return @('-c:v', 'libx264', '-profile:v', 'high', '-level:v', $h264Lvl, '-preset', $CpuPreset, '-crf', $crf, '-maxrate', $mk, '-bufsize', $bk, '-threads', $thVal, '-pix_fmt', 'yuv420p')
        }
    }
}
'@

    $workerLoopHelper = ""
    if ($qLoopMode -ne "off") {
        $workerLoopHelper = "`$script:LoopAnalyzerCs = @'`r`n" + $script:LoopAnalyzerCs + "`r`n'@`r`n" + @'
function Initialize-LoopAnalyzer {
    if ('YtLoopAnalyzer' -as [type]) { return $true }
    try {
        Add-Type -TypeDefinition $script:LoopAnalyzerCs -ErrorAction Stop | Out-Null
        return $true
    } catch {
        Write-Host "  [Повторы] Не удалось инициализировать анализатор: $($_.Exception.Message)" -ForegroundColor Yellow
        return $false
    }
}

function Format-SecClock([double]$sec) {
    if ($sec -lt 0) { $sec = 0 }
    $ts = [TimeSpan]::FromSeconds([Math]::Floor($sec))
    if ($ts.TotalHours -ge 1) {
        return ('{0:00}:{1:00}:{2:00}' -f [int][Math]::Floor($ts.TotalHours), $ts.Minutes, $ts.Seconds)
    }
    return ('{0:00}:{1:00}' -f $ts.Minutes, $ts.Seconds)
}

function Invoke-FfmpegLosslessCut([string]$ffmpegPath, [string]$srcFile, [string]$outFile, [double]$startSec, [double]$durSec) {
    $sStr = [string]::Format([System.Globalization.CultureInfo]::InvariantCulture, '{0:0.###}', [Math]::Max(0.0, $startSec))
    $dStr = [string]::Format([System.Globalization.CultureInfo]::InvariantCulture, '{0:0.###}', [Math]::Max(1.0, $durSec))
    $argsList = @('-hide_banner', '-y', '-loglevel', 'error', '-ss', $sStr, '-i', $srcFile, '-t', $dStr, '-map_metadata', '-1', '-c', 'copy')
    if ($outFile -match '\.mp4$') {
        $argsList += @('-video_track_timescale', '15360') + (Get-MovieTimescaleArgs $ffmpegPath) + @('-movflags', '+faststart')
    }
    $argsList += @('-avoid_negative_ts', 'make_zero', $outFile)
    $argLine = ($argsList | ForEach-Object { Format-WinArg $_ }) -join ' '
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $ffmpegPath
    $psi.Arguments = $argLine
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8
    $proc = $null
    try {
        $proc = [System.Diagnostics.Process]::Start($psi)
        $outTask = $proc.StandardOutput.ReadToEndAsync()
        $errTask = $proc.StandardError.ReadToEndAsync()
        $proc.WaitForExit()
        [void]$outTask.GetAwaiter().GetResult()
        $errTxt = $errTask.GetAwaiter().GetResult()
        $code = $proc.ExitCode
        return @{ ExitCode = $code; StdErr = $errTxt }
    } finally {
        if ($proc) { $proc.Dispose() }
    }
}

function Invoke-WorkerLoopTrim {
    param(
        [string]$FfmpegExe,
        [string]$FfprobeExe,
        [string]$InputPath,
        [string]$OutputPath,
        [double]$TotalSec,
        [string]$LoopMode
    )
    if ($LoopMode -eq 'off') { return $null }
    if ($TotalSec -lt 240) {
        Write-Host "  [Повторы] Видео короче 4 минут — проверка циклов пропущена." -ForegroundColor DarkGray
        return $null
    }
    if (-not (Initialize-LoopAnalyzer)) { return $null }

    $w = 16; $h = 9; $stepSec = 2.0
    $rawFile = Join-Path $env:TEMP ("yt_loop_w_" + [guid]::NewGuid().ToString("N").Substring(0, 8) + ".gray")
    Write-Host "`n  [Повторы] Сканирование кадров на повторяющиеся циклы..." -ForegroundColor Cyan
    try {
        $extractArgs = @('-hide_banner', '-y', '-loglevel', 'error', '-skip_frame', 'nokey', '-i', $InputPath, '-vf', "fps=0.5,scale=${w}:${h},format=gray", '-f', 'rawvideo', $rawFile)
        & $FfmpegExe @extractArgs 2>$null
        $rawSize = if (Test-Path -LiteralPath $rawFile) { (Get-Item -LiteralPath $rawFile).Length } else { 0 }
        if ($LASTEXITCODE -ne 0 -or $rawSize -lt ($w * $h * 20)) {
            $stepSec = 4.0
            $extractArgs = @('-hide_banner', '-y', '-loglevel', 'error', '-i', $InputPath, '-vf', "fps=0.25,scale=${w}:${h},format=gray", '-f', 'rawvideo', $rawFile)
            & $FfmpegExe @extractArgs 2>$null
            $rawSize = if (Test-Path -LiteralPath $rawFile) { (Get-Item -LiteralPath $rawFile).Length } else { 0 }
        }
        if ($rawSize -lt ($w * $h * 20)) {
            Write-Host "  [Повторы] Недостаточно кадров для анализа — оставляю ролик целиком." -ForegroundColor DarkGray
            return $null
        }
        $rawBytes = [System.IO.File]::ReadAllBytes($rawFile)
        $rep = [YtLoopAnalyzer]::Analyze($rawBytes, $w, $h, $stepSec)
    } catch {
        Write-Host "  [Повторы] Ошибка анализа: $($_.Exception.Message)" -ForegroundColor Yellow
        return $null
    } finally {
        if (Test-Path -LiteralPath $rawFile) { Remove-Item -LiteralPath $rawFile -Force -ErrorAction SilentlyContinue }
    }

    if (-not $rep.HasLoop) {
        Write-Host "  [Повторы] Явных повторяющихся циклов не найдено — оставляю ролик целиком." -ForegroundColor DarkGray
        return $null
    }

    $lStart = $rep.LoopStartIdx * $stepSec
    $lEnd   = [Math]::Min($TotalSec, $rep.LoopEndIdx * $stepSec)
    $lDur   = $lEnd - $lStart
    $savePct = if ($TotalSec -gt 0) { [Math]::Round((1.0 - ($lDur / $TotalSec)) * 100, 0) } else { 0 }
    if ($lDur -lt 60 -or $savePct -lt 15) {
        Write-Host "  [Повторы] Экономия меньше 15% — оставляю ролик целиком." -ForegroundColor DarkGray
        return $null
    }

    $confPct  = [Math]::Round($rep.Confidence * 100, 1)
    $matchPct = [Math]::Round($rep.MatchFrac * 100, 1)
    $repTxt   = ('{0:0.0}' -f $rep.Repeats)
    $sClock   = Format-SecClock $lStart
    $eClock   = Format-SecClock $lEnd
    Write-Host "  [Повторы] Найден цикл: $sClock -> $eClock (~${repTxt}x | экономия ~${savePct}% | совпадение ${matchPct}%, уверенность ${confPct}%)" -ForegroundColor Green

    $isAuto = ($LoopMode -eq 'before_auto' -or $LoopMode -eq 'after_auto')
    if ($isAuto) {
        if ($rep.Confidence -lt 0.88 -or $rep.MatchFrac -lt 0.72) {
            Write-Host "  [Повторы] АВТО пропущено (строгий порог: >=88% уверенности и >=72% кадров) — оставляю ролик целиком." -ForegroundColor Yellow
            return $null
        }
        Write-Host "  [Повторы] АВТО-обрезка одного цикла без пересжатия..." -ForegroundColor Cyan
    } else {
        Write-Host "    [1] Обрезать до одного цикла ($sClock -> $eClock)" -ForegroundColor White
        Write-Host "    [0] Оставить ролик целиком [АВТО через 30с]" -ForegroundColor Gray
        $pick = Read-ChoiceWithTimeout -seconds 30 -defaultVal '0' -validKeys @('1','0')
        if ($pick -ne '1') {
            Write-Host "  [Повторы] Оставляю ролик целиком." -ForegroundColor DarkGray
            return $null
        }
        Write-Host "  [Повторы] Обрезаю один цикл без пересжатия..." -ForegroundColor Cyan
    }

    $cutRes = Invoke-FfmpegLosslessCut -ffmpegPath $FfmpegExe -srcFile $InputPath -outFile $OutputPath -startSec $lStart -durSec $lDur
    if ($cutRes.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $OutputPath) -or (Get-Item -LiteralPath $OutputPath).Length -le 0) {
        if (Test-Path -LiteralPath $OutputPath) { Remove-Item -LiteralPath $OutputPath -Force -ErrorAction SilentlyContinue }
        Write-Host "  [Повторы] Сбой обрезки: $($cutRes.StdErr.Trim()) — оставляю ролик целиком." -ForegroundColor Yellow
        return $null
    }

    $newDur = $lDur
    if ($FfprobeExe -and (Test-Path -LiteralPath $FfprobeExe)) {
        try {
            $dRaw = (& $FfprobeExe -v error -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 -- $OutputPath 2>$null | Select-Object -First 1)
            $pd = 0.0
            if ($dRaw -and [double]::TryParse($dRaw.Trim(), [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$pd) -and $pd -gt 0) {
                $newDur = $pd
            }
        } catch {}
    }
    $outMb = [math]::Round((Get-Item -LiteralPath $OutputPath).Length / 1MB, 1)
    Write-Host "  [Повторы] Готово: $OutputPath ($outMb МБ, $(Format-SecClock $newDur))" -ForegroundColor Green
    return @{ Path = $OutputPath; DurationSec = $newDur; StartSec = $lStart; EndSec = $lEnd; SavedPct = $savePct }
}
'@
    }

    $exactSpec = if ($qSrcFmtId) {
        if ($srcIsMuxed) { "$qSrcFmtId" }
        elseif ($qAudFmtId) { "$qSrcFmtId+$qAudFmtId/$qSrcFmtId+ba[ext=m4a]/$qSrcFmtId+ba" }
        else { "$qSrcFmtId+ba[ext=m4a]/$qSrcFmtId+ba" }
    } else { "" }

    if ($job.AudioOnly) {
        $afmt = if ($job.AudioFormat) { [string]$job.AudioFormat } else { "mp3" }
        $qAudioFinal = ([System.IO.Path]::Combine($job.OutDir, "$($job.SafeTitle).%(ext)s")).Replace("'", "''")
        $actionBlock = @"
Write-Host '[1/1] Извлечение аудио ($($afmt.ToUpper())) с обложкой и тегами...' -ForegroundColor Green
& yt-dlp @ytExtra --no-playlist -N $($job.Fragments) -f 'bestaudio/best' -x --audio-format $afmt --audio-quality 0 -o '$qAudioFinal' -- '$qUrl'
if (`$LASTEXITCODE -ne 0) {
    Write-Host "`n[ОШИБКА] Не удалось извлечь аудио!" -ForegroundColor Red
    if ('$qTmpCookie') { Remove-Item -LiteralPath '$qTmpCookie' -Force -ErrorAction SilentlyContinue }
    Read-Host 'Нажмите Enter чтобы закрыть окно'
    exit 1
}
"@
    } elseif ($job.TvMode -and -not $job.NeedsConvert -and $qFmtId) {
        $dlFmt = if ($exactSpec) { "$exactSpec/bv*[height<=$($job.EffectiveH)][fps<=30][vcodec^=avc1]+ba/b[height<=$($job.EffectiveH)][fps<=30]/bv*+ba/b" } else { "$qFmtId+ba[ext=m4a]/bv*[height<=$($job.EffectiveH)][fps<=30][vcodec^=avc1]+ba/b[height<=$($job.EffectiveH)][fps<=30]/bv*+ba/b" }
        $actionBlock = @"
Write-Host '[1/1] Скачивание готового потока: $qNatDesc (без перекодирования)...' -ForegroundColor Green
& yt-dlp @ytExtra --no-playlist -N $($job.Fragments) -f '$dlFmt' --merge-output-format $outExt -o '$qFinal' -- '$qUrl'
if (`$LASTEXITCODE -ne 0) {
    Write-Host "`n[ОШИБКА] Не удалось скачать видео!" -ForegroundColor Red
    if ('$qTmpCookie') { Remove-Item -LiteralPath '$qTmpCookie' -Force -ErrorAction SilentlyContinue }
    Read-Host 'Нажмите Enter чтобы закрыть окно'
    exit 1
}
if ('$qAudioCodec' -ne 'auto') {
    `$fpRemux = '$qFfprobe'
    if (-not `$fpRemux) {
        `$fpCmd0 = Get-Command ffprobe.exe -ErrorAction SilentlyContinue | Select-Object -First 1
        if (`$fpCmd0) { `$fpRemux = `$fpCmd0.Source }
    }
    Invoke-WorkerAudioRemux -FfmpegExe '$qFfmpeg' -FfprobeExe `$fpRemux -FilePath '$qFinal' -TargetCodec '$qAudioCodec' -TargetBitrate $qAudioBitrate -Container '$outExt'
}
if ('$qLoopMode' -ne 'off') {
    `$ffprobeExe = '$qFfprobe'
    if (-not `$ffprobeExe) {
        `$fpCmd = Get-Command ffprobe.exe -ErrorAction SilentlyContinue | Select-Object -First 1
        if (`$fpCmd) { `$ffprobeExe = `$fpCmd.Source }
    }
    `$loopDur = [double]::Parse('$durInv', [System.Globalization.CultureInfo]::InvariantCulture)
    if (`$ffprobeExe -and (Test-Path -LiteralPath `$ffprobeExe)) {
        try {
            `$dRaw = (& `$ffprobeExe -v error -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 -- '$qFinal' 2>`$null | Select-Object -First 1)
            `$pd = 0.0
            if (`$dRaw -and [double]::TryParse(`$dRaw.Trim(), [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]`$pd) -and `$pd -gt 0) { `$loopDur = `$pd }
        } catch {}
    }
    `$loopFinalOut = [System.IO.Path]::Combine((Split-Path -Parent '$qFinal'), ([System.IO.Path]::GetFileNameWithoutExtension('$qFinal') + '_loop.$outExt'))
    [void](Invoke-WorkerLoopTrim -FfmpegExe '$qFfmpeg' -FfprobeExe `$ffprobeExe -InputPath '$qFinal' -OutputPath `$loopFinalOut -TotalSec `$loopDur -LoopMode '$qLoopMode')
}
"@
    } elseif ($job.TvMode -and $job.NeedsConvert) {
        $srcSelFmt = if ($exactSpec) { "$exactSpec/bv*[height<=$($job.EffectiveH)][dynamic_range!=HDR10][vcodec^=avc1]+ba[ext=m4a]/bv*[height<=$($job.EffectiveH)]+ba/b[height<=$($job.EffectiveH)]/bv*+ba/b" } else { "bv*[height<=$($job.EffectiveH)][dynamic_range!=HDR10][vcodec^=avc1]+ba[ext=m4a]/bv*[height<=$($job.EffectiveH)][dynamic_range!=HDR10]+ba/bv*[height<=$($job.EffectiveH)]+ba/b[height<=$($job.EffectiveH)]/bv*+ba/b" }
        $srcTitleHint = if ($qSrcFmtId) { "поток $qNatDesc" } else { "до $($job.EffectiveH)p" }
        $actionBlock = @"
Write-Host '[1/2] Скачивание исходника: $srcTitleHint...' -ForegroundColor Cyan
& yt-dlp @ytExtra --no-playlist -N $($job.Fragments) -f '$srcSelFmt' --merge-output-format mkv -o '$qTmpTpl' -- '$qUrl'
if (`$LASTEXITCODE -ne 0) {
    Write-Host "`n[ОШИБКА] Не удалось скачать видео!" -ForegroundColor Red
    if ('$qTmpCookie') { Remove-Item -LiteralPath '$qTmpCookie' -Force -ErrorAction SilentlyContinue }
    Read-Host 'Нажмите Enter чтобы закрыть окно'
    exit 1
}

`$srcFile = Get-ChildItem -LiteralPath (Split-Path -Parent '$qTmpPref') -Filter '_tmp_$($job.Id).*' | Where-Object { `$_.Extension -notin '.part','.ytdl' } | Select-Object -First 1
if (-not `$srcFile) {
    Write-Host "`n[ОШИБКА] Скачанный временный файл не найден!" -ForegroundColor Red
    if ('$qTmpCookie') { Remove-Item -LiteralPath '$qTmpCookie' -Force -ErrorAction SilentlyContinue }
    Read-Host 'Нажмите Enter чтобы закрыть окно'
    exit 1
}

`$totalSec = [double]::Parse('$durInv', [System.Globalization.CultureInfo]::InvariantCulture)
`$audioCodec = ''
`$srcAudioKbps = 0
`$srcAudioRate = ''
`$srcAudioCh = ''
`$srcVideoKbps = 0
`$ffprobeExe = '$qFfprobe'
if (-not `$ffprobeExe) {
    `$fpCmd = Get-Command ffprobe.exe -ErrorAction SilentlyContinue | Select-Object -First 1
    if (`$fpCmd) { `$ffprobeExe = `$fpCmd.Source }
}
if (`$ffprobeExe -and (Test-Path -LiteralPath `$ffprobeExe)) {
    try {
        `$durRaw = (& `$ffprobeExe -v error -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 -- `$srcFile.FullName 2>`$null | Select-Object -First 1)
        if (`$durRaw) {
            `$parsedDur = 0.0
            if ([double]::TryParse(`$durRaw.Trim(), [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]`$parsedDur) -and `$parsedDur -gt 0) {
                `$totalSec = `$parsedDur
            }
        }
        `$aInfoLines = @(& `$ffprobeExe -v error -select_streams a:0 -show_entries stream=codec_name,sample_rate,channels,bit_rate -of default=noprint_wrappers=1 -- `$srcFile.FullName 2>`$null)
        foreach (`$aln in `$aInfoLines) {
            if (`$aln -match '^codec_name=(.+)$') { `$audioCodec = `$Matches[1].Trim().ToLower() }
            elseif (`$aln -match '^sample_rate=(.+)$') { `$srcAudioRate = `$Matches[1].Trim() }
            elseif (`$aln -match '^channels=(.+)$') { `$srcAudioCh = `$Matches[1].Trim() }
            elseif (`$aln -match '^bit_rate=(\d+)$') {
                `$abps = [double]`$Matches[1]
                if (`$abps -ge 16000 -and `$abps -le 1000000) { `$srcAudioKbps = [int][Math]::Round(`$abps / 1000.0) }
            }
        }
        `$vbrRaw = (& `$ffprobeExe -v error -select_streams v:0 -show_entries stream=bit_rate -of default=noprint_wrappers=1:nokey=1 -- `$srcFile.FullName 2>`$null | Select-Object -First 1)
        if (`$vbrRaw) {
            `$parsedBps = 0.0
            if ([double]::TryParse(`$vbrRaw.Trim(), [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]`$parsedBps) -and `$parsedBps -gt 100000) {
                `$srcVideoKbps = [int][Math]::Round(`$parsedBps / 1000.0)
            }
        }
    } catch {}
}

if (`$srcVideoKbps -le 0 -and `$totalSec -gt 0 -and `$srcFile.Length -gt 0) {
    `$approxTotalKbps = [int][Math]::Round(((`$srcFile.Length * 8.0) / `$totalSec) / 1000.0)
    `$srcVideoKbps = [Math]::Max(300, `$approxTotalKbps - 160)
}

if ('$qAudioCodec' -ne 'auto') {
    `$aSpec = Get-WorkerAudioArgs -TargetCodec '$qAudioCodec' -TargetBitrate $qAudioBitrate -SrcCodec `$audioCodec -SrcBitrate `$srcAudioKbps
    `$aArgs = `$aSpec.Args
    `$aNote = `$aSpec.Note
    `$aKbpsForCalc = `$aSpec.Kbps
} elseif (`$audioCodec -eq 'aac') {
    `$aArgs = @('-c:a', 'copy')
    `$aMetaParts = @()
    if (`$srcAudioRate) { `$aMetaParts += "`$srcAudioRate Hz" }
    if (`$srcAudioCh)   { `$aMetaParts += "`${srcAudioCh}ch" }
    if (`$srcAudioKbps -gt 0) { `$aMetaParts += "`${srcAudioKbps}k" }
    `$aMetaTxt = if (`$aMetaParts.Count -gt 0) { " (`$(`$aMetaParts -join ', '))" } else { '' }
    `$aNote = "копирование AAC`$aMetaTxt"
    `$aKbpsForCalc = if (`$srcAudioKbps -ge 32 -and `$srcAudioKbps -le 512) { `$srcAudioKbps } else { 132 }
} else {
    `$aArgs = @('-c:a', 'aac', '-profile:a', 'aac_low', '-ac', '2', '-ar', '48000', '-b:a', '192k')
    `$aNote = 'AAC-LC 192k stereo 48kHz'
    `$aKbpsForCalc = 196
}

`$origSrcFile = `$srcFile
if ('$qLoopMode' -eq 'before_ask' -or '$qLoopMode' -eq 'before_auto') {
    `$preLoopPath = Join-Path (Split-Path -Parent `$srcFile.FullName) ('_tmp_$($job.Id)_loop' + `$srcFile.Extension)
    `$preLoopRes = Invoke-WorkerLoopTrim -FfmpegExe '$qFfmpeg' -FfprobeExe `$ffprobeExe -InputPath `$srcFile.FullName -OutputPath `$preLoopPath -TotalSec `$totalSec -LoopMode '$qLoopMode'
    if (`$preLoopRes -and `$preLoopRes.Path -and (Test-Path -LiteralPath `$preLoopRes.Path)) {
        `$srcFile = Get-Item -LiteralPath `$preLoopRes.Path
        if (`$preLoopRes.DurationSec -gt 0) { `$totalSec = `$preLoopRes.DurationSec }
        Write-Host "  [Повторы] В конвертацию пойдёт один цикл (`$(Format-SecClock `$totalSec), экономия ~`$(`$preLoopRes.SavedPct)%). Оригинал _tmp_ сохранён до конца." -ForegroundColor Green
    }
}

`$bp = Get-SmartBitratePlan -Height $convH -SrcVideoKbps `$srcVideoKbps
if ($qMaxBr -gt 0 -and `$bp.MaxRateKbps -gt $qMaxBr) {
    `$bp.MaxRateKbps = $qMaxBr
    `$bp.BufSizeKbps = $qMaxBr * 2
    `$bp.TargetKbps  = [Math]::Min(`$bp.TargetKbps, [int][Math]::Round($qMaxBr * 0.80))
}

`$maxGbLimit = [double]::Parse('$qMaxGbInv', [System.Globalization.CultureInfo]::InvariantCulture)
`$strictMaxSize = $strictLit
`$strictBytes = if (`$maxGbLimit -gt 0) { [double]`$maxGbLimit * 1000000000.0 } else { 0.0 }
`$strictCapApplied = `$false
`$strictCapWarnLow = `$false
`$overheadKbps = 24
if (`$strictMaxSize -and `$strictBytes -gt 0 -and `$totalSec -gt 0) {
    `$safeBytes = `$strictBytes * 0.96
    `$totalCapKbps = [int][Math]::Floor((`$safeBytes * 8.0) / `$totalSec / 1000.0)
    `$rawVidCapKbps = `$totalCapKbps - `$aKbpsForCalc - `$overheadKbps
    `$vidCapKbps = [Math]::Max(600, `$rawVidCapKbps)
    if (`$rawVidCapKbps -lt 900) { `$strictCapWarnLow = `$true }
    if (`$vidCapKbps -lt `$bp.MaxRateKbps -or `$vidCapKbps -lt `$bp.TargetKbps) {
        `$bp.MaxRateKbps = [Math]::Min(`$bp.MaxRateKbps, `$vidCapKbps)
        `$bp.TargetKbps  = [Math]::Min(`$bp.TargetKbps, [int][Math]::Round(`$vidCapKbps * 0.95))
        `$bp.BufSizeKbps = [int][Math]::Round(`$bp.MaxRateKbps * 1.5)
        `$strictCapApplied = `$true
    }
}
`$capTag = if (`$strictCapApplied) { "cap`$(`$bp.MaxRateKbps)" } else { 'cap0' }

`$activeEncArgs = Build-SmartCodecArgs -Mode '$qEncMode' -Variant '$qEncVar' -TargetK `$bp.TargetKbps -MaxRateK `$bp.MaxRateKbps -BufSizeK `$bp.BufSizeKbps -CpuPreset '$qCpuPreset' -CpuThreads $cpuThreads -Height $convH
`$cpuFallbackArgs = Build-SmartCodecArgs -Mode 'cpu' -Variant '$(if($qEncVar -eq 'tv_exact'){'tv_exact'}else{'crf'})' -TargetK `$bp.TargetKbps -MaxRateK `$bp.MaxRateKbps -BufSizeK `$bp.BufSizeKbps -CpuPreset '$qCpuPreset' -CpuThreads $cpuThreads -Height $convH

`$srcGb = [math]::Round(`$srcFile.Length / 1GB, 2)
`$estBytes = if (`$totalSec -gt 0) { ((`$bp.TargetKbps + `$aKbpsForCalc + `$overheadKbps) * 1000.0 / 8.0) * `$totalSec } else { 0 }
`$estGb = if (`$estBytes -gt 0) { [math]::Round(`$estBytes / 1000000000.0, 2) } else { 0 }
`$estGib = if (`$estBytes -gt 0) { [math]::Round(`$estBytes / 1GB, 2) } else { 0 }
`$maxGib = if (`$strictBytes -gt 0) { [math]::Round(`$strictBytes / 1GB, 2) } else { 0 }
`$srcMbps = [math]::Round(`$srcVideoKbps / 1000.0, 2)
`$tgtMbps = [math]::Round(`$bp.TargetKbps / 1000.0, 2)
`$maxMbps = [math]::Round(`$bp.MaxRateKbps / 1000.0, 2)

`$useHwDec = ($encIsHwLit -and $lpLit -and ('$qEncMode' -ne 'amf'))
`$hwDecArgs = @()
if (`$useHwDec) {
    `$hwDecArgs = @('-hwaccel', 'd3d11va')
}
`$lpNote = if ($lpLit) { ' | тихий режим' } else { '' }
`$decNote = if (`$hwDecArgs.Count -gt 0) { ' + d3d11va' } else { '' }
`$scaleNote = if ($scaleMaxH -gt 0) { " | масштаб -> ${scaleMaxH}p" } else { '' }
`$errLogPath = Join-Path (Split-Path -Parent '$qFinal') '_ffmpeg_error_$($job.Id).log'

`$audioTag = if ('$qAudioCodec' -ne 'auto') { "${qAudioCodec}${qAudioBitrate}" } elseif (`$audioCodec -eq 'aac') { 'copy' } else { 'aac192' }
`$outDirNow = Split-Path -Parent '$qFinal'
`$segDir = Join-Path `$outDirNow '_chunks_$($job.Id)'
`$segMetaPath = Join-Path `$segDir 'meta.txt'
`$segCsvPath  = Join-Path `$segDir 'manifest.csv'
`$segPattern  = Join-Path `$segDir 'part_%03d.$qSegFmt'
`$useSegments = ('$qSegFmt' -ne 'none' -and `$totalSec -ge 600 -and `$ffprobeExe -and (Test-Path -LiteralPath `$ffprobeExe))
`$segSeconds  = 300

try {
    `$outRoot = [System.IO.Path]::GetPathRoot([System.IO.Path]::GetFullPath('$qFinal'))
    `$drvInfo = New-Object System.IO.DriveInfo(`$outRoot)
    `$freeBytes = `$drvInfo.AvailableFreeSpace
    `$freeGbNow = [math]::Round(`$freeBytes / 1GB, 2)
    `$diskMult = if (`$useSegments) { 1.25 } else { 1.15 }
    `$needBytes = if (`$estBytes -gt 0) { `$estBytes * `$diskMult } else { `$srcFile.Length * `$diskMult }
    if (`$freeBytes -lt `$needBytes) {
        `$needGbTxt = [math]::Round(`$needBytes / 1GB, 1)
        Write-Host "  [ВНИМАНИЕ] Мало места на диске `$outRoot (свободно `$freeGbNow ГБ, нужно примерно ~`$needGbTxt ГБ)!" -ForegroundColor Yellow
    } else {
        Write-Host "  Диск:       `$outRoot свободно `$freeGbNow ГБ" -ForegroundColor DarkGray
    }
} catch {}

Write-Host "`n[2/2] Конвертация в $outExtUp H.264 30fps`$scaleNote..." -ForegroundColor Yellow
Write-Host "  Профиль:    $qProfName" -ForegroundColor Cyan
Write-Host "  Кодировщик: $qEncLabel`$decNote | Аудио: `$aNote`$lpNote" -ForegroundColor Gray
Write-Host "  Битрейт:    исходник ~`$srcMbps Мбит/с -> цель ~`$tgtMbps Мбит/с (макс `$maxMbps, оценка ~`$estGb ГБ / ~`$estGib ГиБ)" -ForegroundColor Gray
if (`$strictCapApplied) {
    Write-Host "  Лимит <4 ГБ: СТРОГО <= `$maxGbLimit ГБ (~`$maxGib ГиБ, без co64) -> видео сжато до макс `$maxMbps Мбит/с" -ForegroundColor Green
} elseif (`$strictMaxSize -and `$maxGbLimit -gt 0) {
    Write-Host "  Лимит <4 ГБ: СТРОГО <= `$maxGbLimit ГБ (~`$maxGib ГиБ) — исходный битрейт уже помещается с запасом" -ForegroundColor Green
} elseif (`$maxGbLimit -gt 0 -and `$estGb -gt `$maxGbLimit) {
    Write-Host "  [!] Прогноз размера (~`$estGb ГБ) выше лимита профиля (`$maxGbLimit ГБ) — для старых ТВ лучше обрезать повторы [D]." -ForegroundColor Yellow
}
if (`$strictCapWarnLow) {
    Write-Host "  [!] Видео очень длинное для лимита `$maxGbLimit ГБ — лучше сначала обрезать повторы [D], чтобы сохранить чёткость." -ForegroundColor Yellow
}
if (`$useSegments) {
    Write-Host "  Сегменты:   по 5 мин (.$qSegFmt) в _chunks_$($job.Id) (автосохранение и докачка после сбоя)" -ForegroundColor DarkCyan
}

function Invoke-ConversionStage {
    param(
        [string]`$StageMode,
        [string]`$StageVar,
        [string[]]`$StageEncArgs,
        [string[]]`$StageHwDecArgs,
        [string]`$StageLabel
    )
    if (-not `$useSegments) {
        return (Invoke-FfmpegWithProgress -FfmpegExe '$qFfmpeg' -InputFile `$srcFile.FullName -OutputFile '$qFinal' -InputArgs `$StageHwDecArgs -VideoCodecArgs `$StageEncArgs -AudioCodecArgs `$aArgs -TotalSec `$totalSec -LowPower $lpLit -ScaleMaxHeight $scaleMaxH)
    }

    if (-not (Test-Path -LiteralPath `$segDir)) {
        New-Item -ItemType Directory -Path `$segDir -Force | Out-Null
    }
    `$sig = "`$StageMode|`$StageVar|$convH|`$audioTag|`$(`$srcFile.Length)|$scaleMaxH|$qSegFmt|`$capTag"
    `$savedSig = ''
    if (Test-Path -LiteralPath `$segMetaPath) {
        try { `$savedSig = ([System.IO.File]::ReadAllText(`$segMetaPath, [System.Text.Encoding]::UTF8)).Trim() } catch {}
    }

    # Если все сегменты этого же исходника уже готовы от прошлого запуска (даже с другим вариантом кодировщика) — не стираем их, сразу склеиваем!
    `$skipEncodeToJoin = `$false
    if (`$savedSig -ne `$sig) {
        `$existingAny = @(Get-ChildItem -LiteralPath `$segDir -Filter 'part_*.*' -ErrorAction SilentlyContinue | Where-Object { `$_.Name -match '^part_\d+\.(ts|mp4)$' })
        if (`$existingAny.Count -gt 0 -and `$savedSig) {
            `$sParts = `$savedSig -split '\|'
            `$capMatch = (`$sParts.Count -lt 8 -or `$sParts[7] -eq `$capTag)
            `$sameSource = (`$sParts.Count -ge 7 -and `$sParts[2] -eq [string]$convH -and `$sParts[3] -eq `$audioTag -and `$sParts[4] -eq [string]`$srcFile.Length -and `$sParts[5] -eq [string]$scaleMaxH -and `$sParts[6] -eq '$qSegFmt' -and `$capMatch)
            if (`$sameSource) {
                `$preSeg = Get-CompletedSegmentsInfo -SegDir `$segDir -FfprobeExe `$ffprobeExe
                if (`$preSeg.Count -gt 0 -and `$preSeg.DoneSec -ge (`$totalSec - 2.0)) {
                    Write-Host "  [ВОЗОБНОВЛЕНИЕ] Найдены все готовые сегменты (`$(`$preSeg.Count) шт., `$(`$sParts[0])/`$(`$sParts[1])) — сразу склеиваю без перекодирования!" -ForegroundColor Green
                    `$skipEncodeToJoin = `$true
                }
            }
        }
        if (-not `$skipEncodeToJoin) {
            if (`$existingAny.Count -gt 0) {
                Write-Host "  [СБРОС] Параметры или формат сегментов изменились — старые сегменты очищены для совместимости с ТВ." -ForegroundColor DarkYellow
            }
            Clear-SegmentFiles `$segDir
            [System.IO.File]::WriteAllText(`$segMetaPath, `$sig, (New-Object System.Text.UTF8Encoding -ArgumentList @(`$false)))
        }
    }

    `$tdrRetriesLeft = 2
    while (`$true) {
        `$segInfo = Get-CompletedSegmentsInfo -SegDir `$segDir -FfprobeExe `$ffprobeExe
        `$prevCount = `$segInfo.Count

        if (`$skipEncodeToJoin -or (`$segInfo.Count -gt 0 -and `$segInfo.DoneSec -ge (`$totalSec - 2.0))) {
            if (-not `$skipEncodeToJoin) {
                Write-Host "  [ВОЗОБНОВЛЕНИЕ] Все сегменты уже готовы (`$(`$segInfo.Count) шт.) — сразу склеиваю..." -ForegroundColor Green
            }
            `$encRes = @{ ExitCode = 0; StdErr = ''; ReachedSec = `$segInfo.DoneSec; ReachedPct = 100.0 }
        } else {
            if (`$segInfo.Count -gt 0) {
                `$doneTxt = Format-TimeShort `$segInfo.DoneSec
                `$totTxt  = Format-TimeShort `$totalSec
                Write-Host "  [ВОЗОБНОВЛЕНИЕ] Найдено `$(`$segInfo.Count) готовых сегментов (`$doneTxt / `$totTxt) — продолжаю..." -ForegroundColor Cyan
            }
            `$encRes = Invoke-FfmpegWithProgress -FfmpegExe '$qFfmpeg' -InputFile `$srcFile.FullName -OutputFile '$qFinal' -InputArgs `$StageHwDecArgs -VideoCodecArgs `$StageEncArgs -AudioCodecArgs `$aArgs -TotalSec `$totalSec -LowPower $lpLit -ScaleMaxHeight $scaleMaxH -SeekSec `$segInfo.DoneSec -OffsetSec `$segInfo.DoneSec -SegmentPattern `$segPattern -SegmentStartNumber `$segInfo.NextIdx -SegmentSeconds `$segSeconds -SegmentCsv `$segCsvPath
        }

        if (`$encRes.ExitCode -eq 0) {
            `$finalSeg = Get-CompletedSegmentsInfo -SegDir `$segDir -FfprobeExe `$ffprobeExe
            if (`$finalSeg.Count -le 0) {
                return @{ ExitCode = 1; StdErr = 'Не найдено ни одного готового сегмента после кодирования.'; ReachedSec = 0.0; ReachedPct = 0.0 }
            }
            try {
                `$chunksBytes = 0L
                foreach (`$fn in `$finalSeg.Files) {
                    `$fi = Get-Item -LiteralPath (Join-Path `$segDir `$fn) -ErrorAction SilentlyContinue
                    if (`$fi) { `$chunksBytes += `$fi.Length }
                }
                `$jRoot = [System.IO.Path]::GetPathRoot([System.IO.Path]::GetFullPath('$qFinal'))
                `$jFree = (New-Object System.IO.DriveInfo(`$jRoot)).AvailableFreeSpace
                `$jNeed = [long](`$chunksBytes * 1.05)
                if (`$chunksBytes -gt 0 -and `$jFree -lt `$jNeed) {
                    `$jFreeGb = [math]::Round(`$jFree / 1GB, 2)
                    `$jNeedGb = [math]::Round(`$jNeed / 1GB, 2)
                    return @{ ExitCode = -28; StdErr = "Недостаточно места на `$jRoot для склейки: свободно `$jFreeGb ГБ, нужно примерно ~`$jNeedGb ГБ (после склейки _chunks_ и _tmp_ удалятся автоматически)."; ReachedSec = `$totalSec; ReachedPct = 100.0; JoinFailed = `$true }
                }
            } catch {}
            Write-Host "  Склейка `$(`$finalSeg.Count) сегментов без пересжатия в $outExtUp..." -ForegroundColor Cyan
            `$jRes = Join-FfmpegSegments -FfmpegExe '$qFfmpeg' -SegDir `$segDir -FileNames `$finalSeg.Files -OutputFile '$qFinal'
            if (`$jRes.ExitCode -eq 0) {
                return @{ ExitCode = 0; StdErr = ''; ReachedSec = `$totalSec; ReachedPct = 100.0; JoinFailed = `$false }
            }
            return @{ ExitCode = `$jRes.ExitCode; StdErr = `$jRes.StdErr; ReachedSec = `$totalSec; ReachedPct = 100.0; JoinFailed = `$true }
        }

        if (`$tdrRetriesLeft -gt 0) {
            `$afterSeg = Get-CompletedSegmentsInfo -SegDir `$segDir -FfprobeExe `$ffprobeExe
            if (`$afterSeg.Count -gt `$prevCount) {
                `$tdrRetriesLeft--
                Write-FfmpegErrorLog `$errLogPath "`$StageLabel (сегмент)" `$encRes
                Write-Host "  [!] Сохранено сегментов: `$(`$afterSeg.Count) (`$(Format-TimeShort `$afterSeg.DoneSec)). Автовозобновление через 3 сек (осталось попыток: `$tdrRetriesLeft)..." -ForegroundColor Yellow
                Start-Sleep -Seconds 3
                continue
            }
        }
        return `$encRes
    }
}

Set-KeepAwake `$true
try {
    `$triedHwSafe = (-not $encIsHwLit)
    `$triedCpu    = ('$qEncMode' -eq 'cpu')
    `$curMode     = '$qEncMode'
    `$curVar      = '$qEncVar'
    `$curLabel    = '$qEncLabel'

    `$res = Invoke-ConversionStage -StageMode `$curMode -StageVar `$curVar -StageEncArgs `$activeEncArgs -StageHwDecArgs `$hwDecArgs -StageLabel `$curLabel

    # Автоповтор без d3d11va только при раннем сбое (для nvenc/qsv)
    if (`$res.ExitCode -ne 0 -and `$hwDecArgs.Count -gt 0 -and `$res.ReachedPct -lt 5 -and `$res.ReachedSec -lt 60) {
        Write-FfmpegErrorLog `$errLogPath 'd3d11va' `$res
        Write-Host "  [!] Ранний сбой d3d11va — повторяю на обычном декодере..." -ForegroundColor Yellow
        `$triedHwSafe = `$true
        `$hwDecArgs = @()
        `$res = Invoke-ConversionStage -StageMode `$curMode -StageVar `$curVar -StageEncArgs `$activeEncArgs -StageHwDecArgs @() -StageLabel `$curLabel
    }

    # Автоповтор AMF в стабильном cqp 26 только при раннем сбое (<5% и <60с)
    if (`$res.ExitCode -ne 0 -and '$qEncMode' -eq 'amf' -and -not `$triedHwSafe -and `$res.ReachedPct -lt 5 -and `$res.ReachedSec -lt 60) {
        Write-FfmpegErrorLog `$errLogPath "h264_amf `$curVar" `$res
        Write-Host "  [!] Ранний сбой AMF (`$curVar) — пробую надёжный режим AMF cqp 26..." -ForegroundColor Yellow
        `$triedHwSafe = `$true
        `$curVar = 'cqp_safe'
        `$curLabel = 'GPU AMD AMF (cqp 26)'
        `$amfSafeArgs = Build-SmartCodecArgs -Mode 'amf' -Variant 'cqp_safe' -TargetK `$bp.TargetKbps -MaxRateK `$bp.MaxRateKbps -BufSizeK `$bp.BufSizeKbps -CpuPreset '$qCpuPreset' -CpuThreads $cpuThreads -Height $convH
        `$res = Invoke-ConversionStage -StageMode 'amf' -StageVar 'cqp_safe' -StageEncArgs `$amfSafeArgs -StageHwDecArgs @() -StageLabel `$curLabel
    }

    # Если все сегменты готовы, но сбоила только финальная склейка — не запускаем перекодирование заново
    if (`$res.ExitCode -ne 0 -and `$res.JoinFailed) {
        Write-FfmpegErrorLog `$errLogPath 'concat (склейка)' `$res
        Write-Host "  [!] Все сегменты сохранены в `$segDir — перекодирование не требуется." -ForegroundColor Yellow
        Write-Host "      Проверьте свободное место и запустите скрипт снова — он сразу склеит файл." -ForegroundColor Yellow
    } else {
        # Таймер 30 сек: если пользователь не вмешивается, выбирается лучший следующий вариант (без бесконечного цикла)
        while (`$res.ExitCode -ne 0) {
            Write-FfmpegErrorLog `$errLogPath 'ffmpeg' `$res

            `$bestOpt = if ($encIsHwLit -and -not `$triedHwSafe) { '1' }
                       elseif (-not `$triedCpu) { '2' }
                       else { '3' }

            `$validKeys = New-Object System.Collections.Generic.List[string]
            Write-Host "`n  Конвертация прервалась. Если не вмешиваться 30 сек — автоматически включится вариант [`$bestOpt]:" -ForegroundColor Yellow
            if (`$useSegments) {
                Write-Host "  Примечание: при смене кодировщика сегменты начнут записываться заново для совместимости с ТВ." -ForegroundColor DarkGray
            }
            if ($encIsHwLit) {
                `$tag1 = if (`$bestOpt -eq '1') { ' [АВТО через 30с]' } else { '' }
                `$col1 = if (`$bestOpt -eq '1') { 'Green' } else { 'White' }
                if ('$qEncMode' -eq 'amf') {
                    Write-Host "    [1] Повторить на GPU AMD AMF (надёжный режим cqp 26)`$tag1" -ForegroundColor `$col1
                } else {
                    Write-Host "    [1] Повторить на GPU ($qEncLabel) без аппаратного декодера`$tag1" -ForegroundColor `$col1
                }
                `$validKeys.Add('1')
            }
            `$tag2 = if (`$bestOpt -eq '2') { ' [АВТО через 30с]' } else { '' }
            `$col2 = if (`$bestOpt -eq '2') { 'Green' } else { 'White' }
            Write-Host "    [2] Запустить на CPU libx264 (медленнее, но максимально надёжно)`$tag2" -ForegroundColor `$col2
            `$validKeys.Add('2')
            `$tag3 = if (`$bestOpt -eq '3') { ' [АВТО через 30с]' } else { '' }
            `$col3 = if (`$bestOpt -eq '3') { 'Green' } else { 'Gray' }
            Write-Host "    [3] Остановиться и сохранить _tmp_ исходник и сегменты (не качать заново)`$tag3" -ForegroundColor `$col3
            `$validKeys.Add('3')

            `$recAns = Read-ChoiceWithTimeout -seconds 30 -defaultVal `$bestOpt -validKeys (`$validKeys.ToArray())
            if (`$recAns -eq '1' -and $encIsHwLit) {
                `$triedHwSafe = `$true
                if ('$qEncMode' -eq 'amf') {
                    `$curVar = 'cqp_safe'
                    `$curLabel = 'GPU AMD AMF (cqp 26)'
                    `$retryArgs = Build-SmartCodecArgs -Mode 'amf' -Variant 'cqp_safe' -TargetK `$bp.TargetKbps -MaxRateK `$bp.MaxRateKbps -BufSizeK `$bp.BufSizeKbps -CpuPreset '$qCpuPreset' -CpuThreads $cpuThreads -Height $convH
                    Write-Host "  Повторяю на GPU AMD AMF (cqp 26)..." -ForegroundColor Cyan
                } else {
                    `$retryArgs = `$activeEncArgs
                    Write-Host "  Повторяю на GPU ($qEncLabel)..." -ForegroundColor Cyan
                }
                `$res = Invoke-ConversionStage -StageMode `$curMode -StageVar `$curVar -StageEncArgs `$retryArgs -StageHwDecArgs @() -StageLabel `$curLabel
            } elseif (`$recAns -eq '2') {
                `$triedCpu = `$true
                `$curMode = 'cpu'
                `$curVar  = 'crf'
                `$curLabel = 'CPU libx264'
                Write-Host "  Запускаю на CPU libx264..." -ForegroundColor Cyan
                `$res = Invoke-ConversionStage -StageMode 'cpu' -StageVar 'crf' -StageEncArgs `$cpuFallbackArgs -StageHwDecArgs @() -StageLabel `$curLabel
            } else {
                break
            }
            if (`$res.JoinFailed) {
                Write-FfmpegErrorLog `$errLogPath 'concat (склейка)' `$res
                Write-Host "  [!] Все сегменты сохранены в `$segDir — перекодирование не требуется." -ForegroundColor Yellow
                break
            }
        }
    }
} finally {
    Set-KeepAwake `$false
}

if (`$res.ExitCode -eq 0 -and (Test-Path -LiteralPath '$qFinal') -and (Get-Item -LiteralPath '$qFinal').Length -gt 0) {
    `$outBytes = (Get-Item -LiteralPath '$qFinal').Length
    `$outGbDec = [math]::Round(`$outBytes / 1000000000.0, 2)
    `$outGib   = [math]::Round(`$outBytes / 1GB, 2)
    Write-Host "  Размер:     `$srcGb ГиБ -> `$outGbDec ГБ (`$outGib ГиБ)" -ForegroundColor Green
    if (`$ffprobeExe -and (Test-Path -LiteralPath `$ffprobeExe)) {
        try {
            `$vProbe = (& `$ffprobeExe -v error -select_streams v:0 -show_entries stream=codec_name,mime_codec_string,profile,level,pix_fmt,width,height,time_base,avg_frame_rate -of default=noprint_wrappers=1 -- '$qFinal' 2>`$null)
            `$aProbe = (& `$ffprobeExe -v error -select_streams a:0 -show_entries stream=codec_name,sample_rate,channels -of default=noprint_wrappers=1 -- '$qFinal' 2>`$null)
            `$vp = @{}; foreach (`$ln in `$vProbe) { if (`$ln -match '^([^=]+)=(.*)$') { `$vp[`$Matches[1]] = `$Matches[2].Trim() } }
            `$ap = @{}; foreach (`$ln in `$aProbe) { if (`$ln -match '^([^=]+)=(.*)$') { `$ap[`$Matches[1]] = `$Matches[2].Trim() } }
            `$lvlTxt = if (`$vp['level'] -and [int]`$vp['level'] -gt 0) { 'L' + ('{0:0.0}' -f ([double]`$vp['level'] / 10.0)) } else { '?' }
            `$mimeTxt = if (`$vp['mime_codec_string']) { " (`$(`$vp['mime_codec_string']))" } else { '' }
            `$tvSummary = "`$(`$vp['codec_name']) `$(`$vp['profile'])@`$lvlTxt`$mimeTxt, tb=`$(`$vp['time_base']), fps=`$(`$vp['avg_frame_rate']) | `$(`$ap['codec_name']) `$(`$ap['sample_rate'])Hz `$(`$ap['channels'])ch"
            `$tvOk = (`$vp['codec_name'] -eq 'h264' -and `$vp['pix_fmt'] -eq 'yuv420p' -and `$ap['codec_name'] -eq 'aac' -and (-not `$vp['level'] -or [int]`$vp['height'] -gt 1080 -or [int]`$vp['level'] -le 41))
            `$tvCol = if (`$tvOk) { 'Green' } else { 'Yellow' }
            Write-Host "  Для ТВ:     `$tvSummary" -ForegroundColor `$tvCol
            if (`$outBytes -ge 4294967296L) {
                Write-Host "  [!] Файл >= 4 ГиБ (co64): некоторые старые ТВ отказываются их открывать (помогает обрезка повторов [D])." -ForegroundColor Yellow
            } elseif (`$strictMaxSize -and `$strictBytes -gt 0 -and `$outBytes -gt `$strictBytes) {
                Write-Host "  [!] Итог (`$outGbDec ГБ) чуть превысил строгий лимит `$maxGbLimit ГБ, но остался < 4 ГиБ (stco)." -ForegroundColor Yellow
            } elseif (`$strictMaxSize -and `$strictBytes -gt 0) {
                Write-Host "  Лимит:      OK — строго в лимите (`$outGbDec ГБ <= `$maxGbLimit ГБ, stco без co64)" -ForegroundColor Green
            }
            if (`$vp['mime_codec_string'] -eq 'avc1.640428') {
                Write-Host "  [!] Обнаружен флаг AMF avc1.640428 — если ТВ не откроет, проверьте тест [T]->[2] (сравнение AMF vs libx264)." -ForegroundColor Yellow
            }
        } catch {}
    }
    if (Test-Path -LiteralPath `$segDir) {
        Remove-Item -LiteralPath `$segDir -Recurse -Force -ErrorAction SilentlyContinue
    }
    Remove-Item -LiteralPath `$srcFile.FullName -Force -ErrorAction SilentlyContinue
    if (`$origSrcFile -and `$origSrcFile.FullName -ne `$srcFile.FullName -and (Test-Path -LiteralPath `$origSrcFile.FullName)) {
        Remove-Item -LiteralPath `$origSrcFile.FullName -Force -ErrorAction SilentlyContinue
    }
    if ('$qLoopMode' -eq 'after_ask' -or '$qLoopMode' -eq 'after_auto') {
        `$postLoopOut = [System.IO.Path]::Combine((Split-Path -Parent '$qFinal'), ([System.IO.Path]::GetFileNameWithoutExtension('$qFinal') + '_loop.$outExt'))
        [void](Invoke-WorkerLoopTrim -FfmpegExe '$qFfmpeg' -FfprobeExe `$ffprobeExe -InputPath '$qFinal' -OutputPath `$postLoopOut -TotalSec `$totalSec -LoopMode '$qLoopMode')
    }
} else {
    Write-Host "`n[ОШИБКА] Конвертация не завершена. Временный файл сохранён: `$(`$srcFile.FullName)" -ForegroundColor Red
    if (Test-Path -LiteralPath `$segDir) {
        Write-Host "          Готовые сегменты сохранены: `$segDir" -ForegroundColor Yellow
    }
    if ('$qTmpCookie') { Remove-Item -LiteralPath '$qTmpCookie' -Force -ErrorAction SilentlyContinue }
    Read-Host 'Нажмите Enter чтобы закрыть окно'
    exit 1
}
"@
    } else {
        $origFmt = if ($exactSpec) { "$exactSpec/bv*[height<=$($job.EffectiveH)][vcodec^=avc1]+ba[ext=m4a]/bv*[height<=$($job.EffectiveH)]+ba/b[height<=$($job.EffectiveH)]/bv*+ba/b" } else { "bv*[height<=$($job.EffectiveH)][vcodec^=avc1]+ba[ext=m4a]/bv*[height<=$($job.EffectiveH)]+ba/b[height<=$($job.EffectiveH)]/bv*+ba/b" }
        $origHint = if ($qSrcFmtId) { "выбранный поток $qNatDesc" } else { "до $($job.EffectiveH)p (оригинальный FPS)" }
        $actionBlock = @"
Write-Host '[1/1] Скачивание: $origHint...' -ForegroundColor Green
& yt-dlp @ytExtra --no-playlist -N $($job.Fragments) -f '$origFmt' --merge-output-format $outExt -o '$qFinal' -- '$qUrl'
if (`$LASTEXITCODE -ne 0) {
    Write-Host "`n[ОШИБКА] Не удалось скачать видео!" -ForegroundColor Red
    if ('$qTmpCookie') { Remove-Item -LiteralPath '$qTmpCookie' -Force -ErrorAction SilentlyContinue }
    Read-Host 'Нажмите Enter чтобы закрыть окно'
    exit 1
}
if ('$qAudioCodec' -ne 'auto') {
    `$fpRemux2 = '$qFfprobe'
    if (-not `$fpRemux2) {
        `$fpCmd0 = Get-Command ffprobe.exe -ErrorAction SilentlyContinue | Select-Object -First 1
        if (`$fpCmd0) { `$fpRemux2 = `$fpCmd0.Source }
    }
    Invoke-WorkerAudioRemux -FfmpegExe '$qFfmpeg' -FfprobeExe `$fpRemux2 -FilePath '$qFinal' -TargetCodec '$qAudioCodec' -TargetBitrate $qAudioBitrate -Container '$outExt'
}
if ('$qLoopMode' -ne 'off') {
    `$ffprobeExe = '$qFfprobe'
    if (-not `$ffprobeExe) {
        `$fpCmd = Get-Command ffprobe.exe -ErrorAction SilentlyContinue | Select-Object -First 1
        if (`$fpCmd) { `$ffprobeExe = `$fpCmd.Source }
    }
    `$loopDur = [double]::Parse('$durInv', [System.Globalization.CultureInfo]::InvariantCulture)
    if (`$ffprobeExe -and (Test-Path -LiteralPath `$ffprobeExe)) {
        try {
            `$dRaw = (& `$ffprobeExe -v error -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 -- '$qFinal' 2>`$null | Select-Object -First 1)
            `$pd = 0.0
            if (`$dRaw -and [double]::TryParse(`$dRaw.Trim(), [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]`$pd) -and `$pd -gt 0) { `$loopDur = `$pd }
        } catch {}
    }
    `$loopFinalOut = [System.IO.Path]::Combine((Split-Path -Parent '$qFinal'), ([System.IO.Path]::GetFileNameWithoutExtension('$qFinal') + '_loop.$outExt'))
    [void](Invoke-WorkerLoopTrim -FfmpegExe '$qFfmpeg' -FfprobeExe `$ffprobeExe -InputPath '$qFinal' -OutputPath `$loopFinalOut -TotalSec `$loopDur -LoopMode '$qLoopMode')
}
"@
    }

    $scriptContent = @"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
if ('$qExtraPath') { `$env:Path = '$qExtraPath;' + `$env:Path }
$progressHelper
$workerLoopHelper
`$ytExtra = $ytExtraLiteral
`$Host.UI.RawUI.WindowTitle = '[$($job.Index)] $qTitle'
Write-Host 'Видео: $qTitle' -ForegroundColor White
Write-Host 'Файл:  $qFinal' -ForegroundColor Gray
Write-Host ''
$actionBlock
if ('$qTmpCookie') { Remove-Item -LiteralPath '$qTmpCookie' -Force -ErrorAction SilentlyContinue }
Write-Host "`n[ГОТОВО] Файл успешно сохранён!" -ForegroundColor Green
Remove-Item -LiteralPath '$qWorker' -Force -ErrorAction SilentlyContinue
Start-Sleep -Seconds 3
"@

    [System.IO.File]::WriteAllText($workerPath, $scriptContent, $utf8Bom)
    $proc = Start-Process -FilePath "powershell.exe" -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$workerPath`"") -PassThru
    return $proc
}

$queue = New-Object System.Collections.Generic.Queue[object]
foreach ($j in $jobs) { $queue.Enqueue($j) }

$lastProxyLineLen = 0
function Clear-ProxyStatusLine {
    if ($script:lastProxyLineLen -gt 0) {
        [Console]::Write("`r" + (" " * $script:lastProxyLineLen) + "`r")
        $script:lastProxyLineLen = 0
    }
}

try {
    while ($queue.Count -gt 0 -or $active.Count -gt 0) {
        if ($script:mihomoSession) {
            while ($script:mihomoSession.Sync.Events.Count -gt 0) {
                $ev = $script:mihomoSession.Sync.Events.Dequeue()
                Clear-ProxyStatusLine
                Write-Ok "  $ev"
            }
        }

        for ($i = $active.Count - 1; $i -ge 0; $i--) {
            if ($active[$i].Process.HasExited) {
                Clear-ProxyStatusLine
                $doneJob = $active[$i].Job
                if ($active[$i].Process.ExitCode -eq 0) {
                    Write-Ok "[ГОТОВО] $($doneJob.Title)"
                } else {
                    Write-Err "[ОШИБКА] $($doneJob.Title)"
                }
                $active.RemoveAt($i)
            }
        }

        while ($queue.Count -gt 0 -and $active.Count -lt $limit) {
            Clear-ProxyStatusLine
            $next = $queue.Dequeue()
            Write-Info "[СТАРТ] $($next.Title)"
            $p = Start-VideoWorker $next
            $active.Add([PSCustomObject]@{ Job = $next; Process = $p })
        }

        if ($script:mihomoSession -and ($queue.Count -gt 0 -or $active.Count -gt 0)) {
            $sy = $script:mihomoSession.Sync
            $spdStr = if ($sy.ActiveMBs -gt 0) { ("{0:0.0}" -f $sy.ActiveMBs) + " МБ/с" } else { "замер..." }
            $curNode = if ($sy.CurrentNode) { $sy.CurrentNode } else { "пауза" }
            if ($curNode.Length -gt 20) { $curNode = $curNode.Substring(0, 17) + "..." }
            $actNode = [string]$sy.ActiveNode
            if ($actNode.Length -gt 22) { $actNode = $actNode.Substring(0, 19) + "..." }
            $row = "  [Прокси] $actNode ($spdStr) | Поиск r$($sy.Round): $($sy.Checked)/$($sy.Total) ($curNode) | Перекл.: $($sy.Switches)"
            $winW = 96
            try { $winW = [Math]::Max(55, $Host.UI.RawUI.WindowSize.Width - 2) } catch {}
            if ($row.Length -gt $winW) { $row = $row.Substring(0, $winW) }
            $padW = [Math]::Max($script:lastProxyLineLen, $row.Length)
            $script:lastProxyLineLen = $row.Length
            [Console]::Write("`r" + $row.PadRight($padW))
        }

        if ($queue.Count -gt 0 -or $active.Count -gt 0) {
            Start-Sleep -Milliseconds 500
        }
    }
} finally {
    Clear-ProxyStatusLine
    Stop-MihomoAutoProxy $script:mihomoSession
    $script:mihomoSession = $null
}

Write-Host "`n=====================================================" -ForegroundColor DarkCyan
Write-Ok "Все задания завершены! Папка: $outDir"
Write-Host "=====================================================" -ForegroundColor DarkCyan
Read-Host "Нажмите Enter для выхода"
