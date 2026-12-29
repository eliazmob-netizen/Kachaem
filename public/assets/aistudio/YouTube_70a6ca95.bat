@echo off
chcp 65001 >nul
title YouTube Downloader (TV 1080p 30fps)
set "SELF=%~f0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$t=[IO.File]::ReadAllText($env:SELF,[Text.Encoding]::UTF8); $m='#@@'+'PS@@#'; $i=$t.IndexOf($m); iex $t.Substring($i+$m.Length)"
if errorlevel 1 pause
exit /b
#@@PS@@#

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
[Console]::InputEncoding  = [System.Text.Encoding]::UTF8
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$Host.UI.RawUI.WindowTitle = "YouTube Downloader — TV 1080p 30fps"

$scriptDir  = Split-Path -Parent $env:SELF
$toolsDir   = Join-Path $scriptDir "tools"
$configPath = Join-Path $scriptDir "youtube_tv_settings.json"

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

function Update-YtDlpNow([string]$ytdlpPath) {
    $hasWinget = [bool](Get-Command winget -ErrorAction SilentlyContinue)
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
            return @{
                YtDlpPath = $ytdlpPath
                YtDlpDir  = (Split-Path -Parent $ytdlpPath)
                FfmpegDir = (Split-Path -Parent $ffmpegPath)
                JsDir     = if ($denoPath) { Split-Path -Parent $denoPath } elseif ($nodePath) { Split-Path -Parent $nodePath } else { "" }
                JsMode    = if ($denoPath) { "deno" } elseif ($nodePath) { "node" } else { "none" }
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
            return @{
                YtDlpPath = $ytdlpPath
                YtDlpDir  = (Split-Path -Parent $ytdlpPath)
                FfmpegDir = (Split-Path -Parent $ffmpegPath)
                JsDir     = ""
                JsMode    = "none"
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

function Select-CookiesConfig {
    $autoCookies = Join-Path $scriptDir "cookies.txt"
    $hasAuto = Test-Path -LiteralPath $autoCookies

    Write-Host "`nАвторизация YouTube (обход 'Sign in to confirm you're not a bot'):" -ForegroundColor White
    if ($hasAuto) {
        Write-Ok "  [1] Использовать найденный cookies.txt рядом со скриптом (рекомендуется)"
        Write-Host "  [2] Выбрать другой файл cookies.txt"
        Write-Host "  [3] Взять cookies из Firefox"
        Write-Host "  [4] Взять cookies из Chrome / Edge / Brave / Opera (на Windows часто блокируется)"
        Write-Host "  [5] Без cookies"
        $cChoice = Read-Host "Ваш выбор [Enter = 1]"
        if ([string]::IsNullOrWhiteSpace($cChoice)) { $cChoice = "1" }
    } else {
        Write-Host "  [1] Без cookies"
        Write-Host "  [2] Указать файл cookies.txt (через расширение 'Get cookies.txt LOCALLY')"
        Write-Host "  [3] Взять cookies из Firefox (самый надёжный браузерный вариант на Windows)"
        Write-Host "  [4] Взять cookies из Chrome / Edge / Brave / Opera (на Windows часто блокируется)"
        $cChoice = Read-Host "Ваш выбор [Enter = 1]"
        if ([string]::IsNullOrWhiteSpace($cChoice)) { $cChoice = "1" }
    }

    if ($hasAuto -and $cChoice -eq "1") {
        Write-Ok "Использую: $autoCookies"
        return @{ Mode = "file"; File = $autoCookies; Browser = "" }
    }
    if ($cChoice -eq "2") {
        $picked = Select-CookiesFile $scriptDir
        if ($picked) {
            Write-Ok "Использую: $picked"
            return @{ Mode = "file"; File = $picked; Browser = "" }
        }
        Write-Warn "Файл не выбран — продолжаю без cookies."
        return @{ Mode = "none"; File = ""; Browser = "" }
    }
    if ($cChoice -eq "3") {
        Write-Info "Использую cookies из Firefox (при блокировке базы закройте Firefox)."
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

function Load-Settings {
    if (-not (Test-Path -LiteralPath $configPath)) { return $null }
    try {
        $raw = [System.IO.File]::ReadAllText($configPath, [System.Text.Encoding]::UTF8)
        $obj = $raw | ConvertFrom-Json
        if (-not $obj -or [string]::IsNullOrWhiteSpace($obj.OutDir)) { return $null }
        return [PSCustomObject]@{
            TargetHeight  = [int]$obj.TargetHeight
            QualityLabel  = [string]$obj.QualityLabel
            TvMode        = [bool]$obj.TvMode
            UseNvenc      = [bool]$obj.UseNvenc
            Fragments     = [Math]::Max(1, [Math]::Min(16, [int]$obj.Fragments))
            MaxParallel   = [int]$obj.MaxParallel
            OutDir        = [string]$obj.OutDir
            CookieMode    = [string]$obj.CookieMode
            CookieFile    = [string]$obj.CookieFile
            CookieBrowser = [string]$obj.CookieBrowser
        }
    } catch {
        return $null
    }
}

function Save-Settings($s) {
    try {
        $json = $s | ConvertTo-Json -Depth 3
        [System.IO.File]::WriteAllText($configPath, $json, [System.Text.UTF8Encoding]::new($false))
        Write-Ok "`nНастройки сохранены в $configPath"
    } catch {
        Write-Warn "Не удалось сохранить настройки: $($_.Exception.Message)"
    }
}

function Show-SettingsSummary($s) {
    $fpsText = if ($s.TvMode) { "до 30 fps, H.264 / AAC (для ТВ)" } else { "оригинальный FPS (до 60)" }
    $encText = if ($s.TvMode) { if ($s.UseNvenc) { "GPU NVIDIA NVENC" } else { "CPU libx264" } } else { "без перекодирования" }
    $parText = if ($s.MaxParallel -le 0) { "все сразу" } else { "до $($s.MaxParallel) одновременно" }
    $ckText  = if ($s.CookieMode -eq "file") { "файл: $($s.CookieFile)" }
               elseif ($s.CookieMode -eq "browser") { "браузер: $($s.CookieBrowser)" }
               else { "без cookies" }

    Write-Host "`nСохранённые настройки:" -ForegroundColor White
    Write-Host "  Качество:   $($s.QualityLabel) | $fpsText" -ForegroundColor Gray
    Write-Host "  Кодировщик: $encText" -ForegroundColor Gray
    Write-Host "  Скорость:   -N $($s.Fragments) фрагментов | видео: $parText" -ForegroundColor Gray
    Write-Host "  Cookies:    $ckText" -ForegroundColor Gray
    Write-Host "  Папка:      $($s.OutDir)" -ForegroundColor Gray
}

function Run-SettingsWizard($prev) {
    $cookieCfg = Select-CookiesConfig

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

    $useNvenc = $false
    if ($tvMode) {
        Write-Host "`nЧем перекодировать (если понадобится конвертация в 30 fps):" -ForegroundColor White
        Write-Host "  [1] CPU — libx264 (универсально, лучшее качество)"
        Write-Host "  [2] GPU — NVIDIA NVENC (гораздо быстрее, нужна видеокарта NVIDIA)"
        $encChoice = Read-Host "Ваш выбор [Enter = 1]"
        $useNvenc = ($encChoice -eq "2")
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

    $newCfg = [PSCustomObject]@{
        TargetHeight  = [int]$targetHeight
        QualityLabel  = [string]$qLabel
        TvMode        = [bool]$tvMode
        UseNvenc      = [bool]$useNvenc
        Fragments     = [int]$fragments
        MaxParallel   = [int]$maxParallel
        OutDir        = [string]$outDir
        CookieMode    = [string]$cookieCfg.Mode
        CookieFile    = [string]$cookieCfg.File
        CookieBrowser = [string]$cookieCfg.Browser
    }
    Save-Settings $newCfg
    return $newCfg
}

function Get-SafeFileName([string]$name) {
    $clean = $name -replace '[\\/:*?"<>|]', '_'
    $clean = $clean -replace '\s+', ' '
    $clean = $clean.Trim().TrimEnd('.')
    if ($clean.Length -gt 200) { $clean = $clean.Substring(0, 200).Trim() }
    if ([string]::IsNullOrWhiteSpace($clean)) { $clean = "video" }
    return $clean
}

function Format-Duration([double]$sec) {
    if ($sec -le 0) { return "?" }
    $ts = [TimeSpan]::FromSeconds($sec)
    if ($ts.TotalHours -ge 1) { return $ts.ToString("hh\:mm\:ss") }
    return $ts.ToString("mm\:ss")
}

Clear-Host
Write-Host "=====================================================" -ForegroundColor DarkCyan
Write-Host "   YouTube Downloader для ТВ (контроль качества/FPS) " -ForegroundColor White
Write-Host "=====================================================" -ForegroundColor DarkCyan
Write-Host ""

# 1. Чекап и автоустановка yt-dlp / ffmpeg / deno
$dep = Invoke-DependencyCheck
$workerExtraPath = (@($dep.YtDlpDir, $dep.FfmpegDir, $dep.JsDir) | Where-Object { $_ } | Select-Object -Unique) -join ';'

$jsArgs = @("--remote-components", "ejs:github")
if ($dep.JsMode -eq "node") { $jsArgs += @("--js-runtimes", "node") }

# 2. Загрузка сохранённых настроек или первичная настройка
$cfg = Load-Settings
if ($cfg) {
    if ($cfg.CookieMode -eq "file" -and ($cfg.CookieFile -eq "" -or -not (Test-Path -LiteralPath $cfg.CookieFile))) {
        Write-Warn "`nСохранённый cookies.txt не найден: $($cfg.CookieFile)"
        $cfg.CookieMode = "none"
        $cfg.CookieFile = ""
    }

    Show-SettingsSummary $cfg
    Write-Host ""
    $ansCfg = Read-Host "Изменить настройки? [Enter = нет, сразу к ссылкам | Y = изменить | U = обновить yt-dlp]"
    if ($ansCfg -match '^(u|U|г|Г)$') {
        Update-YtDlpNow $dep.YtDlpPath
        $ansCfg = Read-Host "Изменить настройки? [Enter = нет, сразу к ссылкам | Y = изменить]"
    }
    if ($ansCfg -match '^(y|Y|н|Н|yes|да)$') {
        $cfg = Run-SettingsWizard $cfg
    }
} else {
    Write-Info "`nПервый запуск — настроим параметры один раз (потом они сохранятся)."
    $cfg = Run-SettingsWizard $null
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

$targetHeight = $cfg.TargetHeight
$qLabel       = $cfg.QualityLabel
$tvMode       = $cfg.TvMode
$useNvenc     = $cfg.UseNvenc
$fragments    = $cfg.Fragments
$maxParallel  = $cfg.MaxParallel
$outDir       = $cfg.OutDir

$checkCookieArgs = @()
if ($cfg.CookieMode -eq "file" -and $cfg.CookieFile) {
    $checkCookieArgs = @("--cookies", $cfg.CookieFile)
} elseif ($cfg.CookieMode -eq "browser" -and $cfg.CookieBrowser) {
    $checkCookieArgs = @("--cookies-from-browser", $cfg.CookieBrowser)
}

# 3. Ввод ссылок
Write-Host "`n=====================================================" -ForegroundColor DarkCyan
Write-Ok "Папка: $outDir | Профиль: $qLabel $(if($tvMode){'30fps H.264'}else{'orig FPS'})"
Write-Host "Вставьте ссылки на видео (по одной на строке или через пробел)." -ForegroundColor White
Write-Host "Можно также указать путь к .txt файлу со списком ссылок." -ForegroundColor Gray
Write-Host "Когда закончите ввод — просто нажмите Enter на пустой строке.`n" -ForegroundColor Yellow

$urls = New-Object System.Collections.Generic.List[string]
while ($true) {
    $line = Read-Host "Ссылка"
    if ([string]::IsNullOrWhiteSpace($line)) { break }
    $trimmed = $line.Trim().Trim('"')
    if ($trimmed -match '\.txt$' -and (Test-Path -LiteralPath $trimmed)) {
        Get-Content -LiteralPath $trimmed -Encoding UTF8 | ForEach-Object {
            $u = $_.Trim()
            if ($u -match '^https?://') {
                if (-not $urls.Contains($u)) { $urls.Add($u) }
            }
        }
        Write-Ok "Добавлены ссылки из файла: $trimmed (всего: $($urls.Count))"
        continue
    }
    $parts = $line -split '\s+'
    foreach ($p in $parts) {
        $u = $p.Trim().Trim('"')
        if ($u -match '^https?://') {
            if (-not $urls.Contains($u)) { $urls.Add($u) }
        }
    }
}

if ($urls.Count -eq 0) {
    Write-Warn "Ссылки не введены. Выход."
    Read-Host "Нажмите Enter"
    exit 0
}

# 4. Проверка потоков каждого видео
Write-Host "`n=====================================================" -ForegroundColor DarkCyan
Write-Info "Проверяю доступное качество для $($urls.Count) видео..."
Write-Host "=====================================================" -ForegroundColor DarkCyan

$jobs = New-Object System.Collections.Generic.List[object]

$idx = 0
foreach ($url in $urls) {
    $idx++
    Write-Host "`n[$idx/$($urls.Count)] $url" -ForegroundColor Cyan
    $errBuf = New-Object System.Collections.Generic.List[string]
    $rawOut = & yt-dlp --no-playlist @jsArgs @checkCookieArgs -J -- $url 2>&1
    $exitCode = $LASTEXITCODE
    $jsonLines = @()
    foreach ($line in $rawOut) {
        if ($line -is [System.Management.Automation.ErrorRecord]) {
            $errBuf.Add($line.ToString())
        } else {
            $jsonLines += $line
        }
    }
    $jsonText = $jsonLines -join "`n"

    if ($exitCode -ne 0 -or [string]::IsNullOrWhiteSpace($jsonText)) {
        Write-Err "  Не удалось получить данные о видео. Пропускаю."
        $errAll = ($errBuf -join "`n")
        if ($errAll -match 'not a bot|cookies|DPAPI|App-Bound') {
            Write-Warn "  Причина: проблема с cookies / проверкой бота (попробуйте Firefox или свежий cookies.txt)."
        } elseif ($errAll) {
            Write-Host ("  " + ($errBuf | Select-Object -Last 1)) -ForegroundColor DarkRed
        }
        continue
    }

    try {
        $info = $jsonText | ConvertFrom-Json
    } catch {
        Write-Err "  Ошибка разбора данных о видео. Пропускаю."
        continue
    }

    $title    = if ($info.title) { [string]$info.title }
                elseif ($info.fulltitle) { [string]$info.fulltitle }
                else { "video_$idx" }
    $vidId    = if ($info.id) { [string]$info.id } else { "id$idx" }
    $durText  = Format-Duration ([double]($info.duration))

    $vFormats = @($info.formats | Where-Object { $_.vcodec -and $_.vcodec -ne 'none' -and $_.height -and [int]$_.height -gt 0 })
    if ($vFormats.Count -eq 0) {
        Write-Err "  Видеопотоки не найдены. Пропускаю."
        continue
    }

    $maxH   = ($vFormats | Measure-Object -Property height -Maximum).Maximum
    $atMax  = @($vFormats | Where-Object { [int]$_.height -eq [int]$maxH })
    $maxFps = ($atMax | Measure-Object -Property fps -Maximum).Maximum
    $hasHdr = (@($atMax | Where-Object { $_.dynamic_range -and $_.dynamic_range -ne 'SDR' }).Count -gt 0)

    Write-Host "  Название:  $title" -ForegroundColor White
    Write-Host "  Длина:     $durText | Максимум на YouTube: ${maxH}p @ $(if($maxFps){[math]::Round($maxFps)}else{'?'})fps$(if($hasHdr){' (HDR)'}else{''})" -ForegroundColor Gray

    $effectiveH = if ($targetHeight -eq 0) { [int]$maxH } else { [int]$targetHeight }
    if ($targetHeight -gt 0 -and [int]$maxH -lt $targetHeight) {
        Write-Warn "  [ВНИМАНИЕ] Вы выбрали $qLabel, но поток меньше — максимум ${maxH}p!"
        $ans = Read-Host "  Согласиться и скачать в ${maxH}p? (Y/N) [Enter = Y]"
        if ($ans -match '^(n|N|н|Н|no|нет)$') {
            Write-Warn "  Пропущено пользователем."
            continue
        }
        $effectiveH = [int]$maxH
    } else {
        Write-Ok "  [OK] Поток позволяет ${effectiveH}p!"
    }

    $needsConvert = $false
    $nativeFmtId  = $null

    if ($tvMode) {
        $candidates = @(
            $vFormats | Where-Object {
                [int]$_.height -eq [int]$effectiveH -and
                ($_.vcodec -like 'avc1*') -and
                $_.ext -eq 'mp4' -and
                ($_.fps -and [double]$_.fps -le 30.5) -and
                (-not $_.dynamic_range -or $_.dynamic_range -eq 'SDR')
            } | Sort-Object -Property @{Expression={[double]$_.tbr}; Descending=$true}
        )

        if ($candidates.Count -gt 0) {
            $nativeFmtId = [string]$candidates[0].format_id
            $nativeFps   = [math]::Round([double]$candidates[0].fps)
            Write-Ok "  [БЫСТРО] Найден готовый H.264 SDR поток ${effectiveH}p @ ${nativeFps}fps — перекодирование НЕ нужно!"
        } else {
            $needsConvert = $true
            $encName = if ($useNvenc) { "NVIDIA NVENC" } else { "CPU libx264" }
            Write-Warn "  [КОНВЕРТАЦИЯ] Готового H.264 ${effectiveH}p ≤30fps нет. Скачаем и пережмём в 30fps ($encName, yuv420p, AAC)."
        }
    } else {
        Write-Ok "  [ОРИГИНАЛ] Скачаем ${effectiveH}p с оригинальным FPS без перекодирования в 30fps."
    }

    $jobs.Add([PSCustomObject]@{
        Index        = $idx
        Url          = $url
        Id           = $vidId
        Title        = $title
        SafeTitle    = (Get-SafeFileName $title)
        EffectiveH   = [int]$effectiveH
        TvMode       = $tvMode
        NeedsConvert = $needsConvert
        NativeFmtId  = $nativeFmtId
        UseNvenc     = $useNvenc
        Fragments    = $fragments
        OutDir       = $outDir
    })
}

if ($jobs.Count -eq 0) {
    Write-Warn "`nНет видео для загрузки. Выход."
    Read-Host "Нажмите Enter"
    exit 0
}

Write-Host "`n=====================================================" -ForegroundColor DarkCyan
Write-Ok "К загрузке готово видео: $($jobs.Count)"
$go = Read-Host "Начать загрузку? (Y/N) [Enter = Y]"
if ($go -match '^(n|N|н|Н|no|нет)$') {
    Write-Warn "Отменено."
    exit 0
}

# 5. Создание и параллельный запуск окон-загрузчиков
$limit = if ($maxParallel -le 0) { $jobs.Count } else { $maxParallel }
Write-Info "`nЗапускаю загрузку (одновременно до $limit видео, по $fragments фрагментов на каждое)...`n"

$active  = New-Object System.Collections.Generic.List[object]
$utf8Bom = New-Object System.Text.UTF8Encoding($true)

function Start-VideoWorker($job) {
    $runGuid    = [guid]::NewGuid().ToString("N").Substring(0, 6)
    $workerPath = Join-Path $env:TEMP ("yt_worker_" + $job.Id + "_" + $runGuid + ".ps1")
    $finalPath  = Join-Path $job.OutDir ("$($job.SafeTitle).mp4")
    $tmpPrefix  = Join-Path $job.OutDir ("_tmp_$($job.Id)")
    $tmpOutTpl  = "$tmpPrefix.%(ext)s"

    # Общие параметры yt-dlp (включая EJS solver, чанки 10M и бесконечные повторы при обрывах SSL)
    $tmpCookieCopy = ""
    $ytExtraItems = New-Object System.Collections.Generic.List[string]
    $ytExtraItems.Add("'--remote-components'"); $ytExtraItems.Add("'ejs:github'")
    $ytExtraItems.Add("'--http-chunk-size'");   $ytExtraItems.Add("'10M'")
    $ytExtraItems.Add("'--retries'");           $ytExtraItems.Add("'infinite'")
    $ytExtraItems.Add("'--fragment-retries'");  $ytExtraItems.Add("'infinite'")
    $ytExtraItems.Add("'--retry-sleep'");       $ytExtraItems.Add("'3'")
    $ytExtraItems.Add("'--socket-timeout'");    $ytExtraItems.Add("'30'")

    if ($dep.JsMode -eq "node") {
        $ytExtraItems.Add("'--js-runtimes'")
        $ytExtraItems.Add("'node'")
    }
    if ($cfg.CookieMode -eq "file" -and $cfg.CookieFile -and (Test-Path -LiteralPath $cfg.CookieFile)) {
        $tmpCookieCopy = Join-Path $env:TEMP ("yt_cookies_" + $job.Id + "_" + $runGuid + ".txt")
        Copy-Item -LiteralPath $cfg.CookieFile -Destination $tmpCookieCopy -Force
        $ytExtraItems.Add("'--cookies'")
        $ytExtraItems.Add("'" + $tmpCookieCopy.Replace("'", "''") + "'")
    } elseif ($cfg.CookieMode -eq "browser" -and $cfg.CookieBrowser) {
        $ytExtraItems.Add("'--cookies-from-browser'")
        $ytExtraItems.Add("'" + $cfg.CookieBrowser.Replace("'", "''") + "'")
    }
    $ytExtraLiteral = "@(" + ($ytExtraItems -join ", ") + ")"

    $qUrl       = $job.Url.Replace("'", "''")
    $qFinal     = $finalPath.Replace("'", "''")
    $qTmpTpl    = $tmpOutTpl.Replace("'", "''")
    $qTmpPref   = $tmpPrefix.Replace("'", "''")
    $qTitle     = $job.Title.Replace("'", "''")
    $qWorker    = $workerPath.Replace("'", "''")
    $qFmtId     = if ($job.NativeFmtId) { $job.NativeFmtId.Replace("'", "''") } else { "" }
    $qExtraPath = $workerExtraPath.Replace("'", "''")
    $qTmpCookie = $tmpCookieCopy.Replace("'", "''")

    $vCodecArgs = if ($job.UseNvenc) {
        "-c:v h264_nvenc -preset p4 -cq 23 -pix_fmt yuv420p"
    } else {
        "-c:v libx264 -preset fast -crf 20 -pix_fmt yuv420p"
    }

    if ($job.TvMode -and -not $job.NeedsConvert -and $qFmtId) {
        $actionBlock = @"
Write-Host '[1/1] Скачивание готового H.264 потока <=30fps (без перекодирования)...' -ForegroundColor Green
& yt-dlp @ytExtra --no-playlist -N $($job.Fragments) -f '$qFmtId+ba[ext=m4a]/bv*[height<=$($job.EffectiveH)][fps<=30][vcodec^=avc1]+ba/b[height<=$($job.EffectiveH)][fps<=30]' --merge-output-format mp4 -o '$qFinal' -- '$qUrl'
if (`$LASTEXITCODE -ne 0) {
    Write-Host "`n[ОШИБКА] Не удалось скачать видео!" -ForegroundColor Red
    if ('$qTmpCookie') { Remove-Item -LiteralPath '$qTmpCookie' -Force -ErrorAction SilentlyContinue }
    Read-Host 'Нажмите Enter чтобы закрыть окно'
    exit 1
}
"@
    } elseif ($job.TvMode -and $job.NeedsConvert) {
        $actionBlock = @"
Write-Host '[1/2] Скачивание исходного потока до $($job.EffectiveH)p...' -ForegroundColor Cyan
& yt-dlp @ytExtra --no-playlist -N $($job.Fragments) -f 'bv*[height<=$($job.EffectiveH)][dynamic_range!=HDR10][vcodec^=avc1]+ba[ext=m4a]/bv*[height<=$($job.EffectiveH)][dynamic_range!=HDR10]+ba/bv*[height<=$($job.EffectiveH)]+ba/b[height<=$($job.EffectiveH)]' --merge-output-format mkv -o '$qTmpTpl' -- '$qUrl'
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

Write-Host "`n[2/2] Конвертация в MP4 H.264 30fps (yuv420p, AAC, faststart)..." -ForegroundColor Yellow
& ffmpeg -hide_banner -y -i `$srcFile.FullName -r 30 $vCodecArgs -c:a aac -b:a 192k -movflags +faststart '$qFinal'
if (`$LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath '$qFinal') -and (Get-Item -LiteralPath '$qFinal').Length -gt 0) {
    Remove-Item -LiteralPath `$srcFile.FullName -Force -ErrorAction SilentlyContinue
} else {
    Write-Host "`n[ОШИБКА] Ошибка конвертации ffmpeg! Временный файл сохранён." -ForegroundColor Red
    if ('$qTmpCookie') { Remove-Item -LiteralPath '$qTmpCookie' -Force -ErrorAction SilentlyContinue }
    Read-Host 'Нажмите Enter чтобы закрыть окно'
    exit 1
}
"@
    } else {
        $actionBlock = @"
Write-Host '[1/1] Скачивание до $($job.EffectiveH)p (оригинальный FPS)...' -ForegroundColor Green
& yt-dlp @ytExtra --no-playlist -N $($job.Fragments) -f 'bv*[height<=$($job.EffectiveH)][vcodec^=avc1]+ba[ext=m4a]/bv*[height<=$($job.EffectiveH)]+ba/b[height<=$($job.EffectiveH)]' --merge-output-format mp4 -o '$qFinal' -- '$qUrl'
if (`$LASTEXITCODE -ne 0) {
    Write-Host "`n[ОШИБКА] Не удалось скачать видео!" -ForegroundColor Red
    if ('$qTmpCookie') { Remove-Item -LiteralPath '$qTmpCookie' -Force -ErrorAction SilentlyContinue }
    Read-Host 'Нажмите Enter чтобы закрыть окно'
    exit 1
}
"@
    }

    $scriptContent = @"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
if ('$qExtraPath') { `$env:Path = '$qExtraPath;' + `$env:Path }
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

while ($queue.Count -gt 0 -or $active.Count -gt 0) {
    for ($i = $active.Count - 1; $i -ge 0; $i--) {
        if ($active[$i].Process.HasExited) {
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
        $next = $queue.Dequeue()
        Write-Info "[СТАРТ] $($next.Title)"
        $p = Start-VideoWorker $next
        $active.Add([PSCustomObject]@{ Job = $next; Process = $p })
    }

    if ($queue.Count -gt 0 -or $active.Count -gt 0) {
        Start-Sleep -Milliseconds 700
    }
}

Write-Host "`n=====================================================" -ForegroundColor DarkCyan
Write-Ok "Все задания завершены! Папка: $outDir"
Write-Host "=====================================================" -ForegroundColor DarkCyan
Read-Host "Нажмите Enter для выхода"