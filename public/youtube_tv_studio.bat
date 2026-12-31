@echo off
title Kachaem 2.13
set "SELF=%~f0"
set "ERR_LOG=%~dp0youtube_tv_studio_error.log"
set "TMP_PS1=%TEMP%\yt_tv_studio_%RANDOM%%RANDOM%.ps1"
set "TMP_ERR=%TEMP%\yt_tv_studio_%RANDOM%%RANDOM%.err"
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
echo [ERROR] Kachaem stopped with code %RC%.
if exist "%TMP_ERR%" copy /y "%TMP_ERR%" "%ERR_LOG%" >nul 2>&1
if exist "%TMP_ERR%" type "%TMP_ERR%"
if exist "%TMP_ERR%" del /f /q "%TMP_ERR%" >nul 2>&1
echo.
echo Log saved to: %ERR_LOG%
pause
exit /b %RC%
#@@PS@@#

$ErrorActionPreference = "Continue"
Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.IO.Compression.FileSystem
try { Add-Type -AssemblyName System.Drawing } catch {}

try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 -bor [Net.SecurityProtocolType]::Tls13 } catch {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
}

$script:platformVersion = "2026.12"
$script:appVersion = "2.13"
$script:engineVersion = "v3.39"
$script:androidVersion = "1.11"
$script:mihomoAutoStarted = $false
$script:appIconPath = ""
$script:hwInfo = $null
$script:scriptDir = Split-Path -Parent $env:SELF
if (-not $script:scriptDir) { $script:scriptDir = (Get-Location).Path }
$script:toolsDir = Join-Path $script:scriptDir "tools"
$script:configPath = Join-Path $script:scriptDir "youtube_tv_settings.json"
$script:defaultArchivePath = Join-Path $script:scriptDir "youtube_tv_archive.txt"
$script:defaultOutDir = Join-Path ([Environment]::GetFolderPath('UserProfile')) "Downloads"

if (-not (Test-Path -LiteralPath $script:toolsDir)) {
    New-Item -ItemType Directory -Path $script:toolsDir -Force | Out-Null
}
if ($env:Path -notlike "*$($script:toolsDir)*") {
    $env:Path = "$($script:toolsDir);$env:Path"
}

$script:sync = [hashtable]::Synchronized(@{
    Toast = ""
    ToastAt = [DateTime]::MinValue
    CompBusy = $false
    CompStatusText = "Проверка компонентов..."
    CompProgress = 0
    CompAutoRan = $false
    CompNeedCheck = $true
    CompNeedAutoUpdate = $false
    Tools = @{
        ytdlp  = [hashtable]::Synchronized(@{ Name = "yt-dlp";  Installed = ""; Latest = ""; Status = "Проверка..."; Path = ""; AssetUrl = ""; Tag = "" })
        ffmpeg = [hashtable]::Synchronized(@{ Name = "ffmpeg";  Installed = ""; Latest = ""; Status = "Проверка..."; Path = ""; AssetUrl = ""; Tag = "" })
        deno   = [hashtable]::Synchronized(@{ Name = "deno";    Installed = ""; Latest = ""; Status = "Проверка..."; Path = ""; AssetUrl = ""; Tag = "" })
        mihomo = [hashtable]::Synchronized(@{ Name = "mihomo";  Installed = ""; Latest = ""; Status = "Проверка..."; Path = ""; AssetUrl = ""; Tag = "" })
    }
    ProbeBusy = $false
    ProbeDone = $false
    ProbeError = ""
    ProbeIsPlaylist = $false
    ProbeTitle = ""
    ProbeMeta = ""
    ProbeUrl = ""
    ProbeDuration = 0.0
    ProbeChannel = ""
    ProbeUploader = ""
    ProbeUploadDate = ""
    ProbeVideoId = ""
    ProbeThumbUrl = ""
    ProbeThumbPath = ""
    ProbeForStagedId = ""
    ProbeOpenStreams = $false
    ProbeEntries = [System.Collections.ArrayList]::Synchronized((New-Object System.Collections.ArrayList))
    ProbeStreams = [System.Collections.ArrayList]::Synchronized((New-Object System.Collections.ArrayList))
    RepairBusy = $false
    RepairText = ""
    QueueChanged = $true
    MihomoBusy = $false
    MihomoStatus = "Остановлен"
    MihomoActiveNode = ""
    MihomoActiveMBs = 0.0
    MihomoChecked = 0
    MihomoTotal = 0
    MihomoRound = 0
    MihomoSwitches = 0
    MihomoError = ""
})

$script:jobs = [System.Collections.ArrayList]::Synchronized((New-Object System.Collections.ArrayList))
$script:jobProcs = [hashtable]::Synchronized(@{})
$script:hasMovieTimescale = $null
$script:mihomoSession = $null
$script:batchRunning = $false
$script:editingStagedId = ""

function Set-Toast([string]$msg) {
    $script:sync.Toast = $msg
    $script:sync.ToastAt = [DateTime]::Now
}

function Find-LocalTool([string]$exeName) {
    $inTools = Join-Path $script:toolsDir $exeName
    if (Test-Path -LiteralPath $inTools) { return $inTools }
    $cmd = Get-Command $exeName -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd -and $cmd.Source) { return $cmd.Source }
    $found = Get-ChildItem -LiteralPath $script:toolsDir -Recurse -Filter $exeName -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($found) { return $found.FullName }
    return ""
}

function Get-ToolVersionLine([string]$path, [string]$kind) {
    if (-not $path -or -not (Test-Path -LiteralPath $path)) { return "" }
    try {
        $arg = if ($kind -eq "ffmpeg" -or $kind -eq "ffprobe") { "-version" } elseif ($kind -eq "mihomo") { "-v" } else { "--version" }
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $path
        $psi.Arguments = $arg
        $psi.UseShellExecute = $false
        $psi.RedirectStandardOutput = $true
        $psi.CreateNoWindow = $true
        $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
        $p = New-Object System.Diagnostics.Process
        $p.StartInfo = $psi
        [void]$p.Start()
        $first = $p.StandardOutput.ReadLine()
        [void]$p.WaitForExit(4000)
        try { if (-not $p.HasExited) { $p.Kill() } } catch {}
        if ($first) { return ([string]$first).Trim() }
    } catch {}
    return ""
}

function Test-MovieTimescaleSupport([string]$ffmpegPath) {
    if ($null -ne $script:hasMovieTimescale) { return [bool]$script:hasMovieTimescale }
    $script:hasMovieTimescale = $false
    if ($ffmpegPath -and (Test-Path -LiteralPath $ffmpegPath)) {
        try {
            $psi = New-Object System.Diagnostics.ProcessStartInfo
            $psi.FileName = $ffmpegPath
            $psi.Arguments = "-hide_banner -h muxer=mp4"
            $psi.UseShellExecute = $false
            $psi.RedirectStandardOutput = $true
            $psi.RedirectStandardError = $true
            $psi.CreateNoWindow = $true
            $p = New-Object System.Diagnostics.Process
            $p.StartInfo = $psi
            [void]$p.Start()
            $txt = $p.StandardOutput.ReadToEnd() + $p.StandardError.ReadToEnd()
            [void]$p.WaitForExit(5000)
            if ($txt -match 'movie_timescale') { $script:hasMovieTimescale = $true }
        } catch {}
    }
    return [bool]$script:hasMovieTimescale
}

# Audio Codec & Bitrate Helpers
function Get-AudioBitratesForCodec([string]$codec) {
    $c = if ($codec) { $codec.ToLower() } else { "auto" }
    switch ($c) {
        "aac"  { return @(0, 96, 128, 160, 192, 256, 320) }
        "ac3"  { return @(0, 128, 192, 256, 384, 448, 640) }
        "mp3"  { return @(0, 128, 160, 192, 256, 320) }
        "opus" { return @(0, 64, 96, 128, 160, 192, 256) }
        default { return @(0) }
    }
}

function Format-AudioSpecLabel([string]$codec, [int]$bitrate) {
    $c = if ($codec) { $codec.ToLower() } else { "auto" }
    if ($c -eq "auto") { return "авто" }
    if ($bitrate -gt 0) { return "$($c.ToUpper()) ${bitrate}k" }
    return "$($c.ToUpper()) авто"
}

function Get-FriendlyVCodec([string]$vc) {
    if (-not $vc) { return "?" }
    if ($vc -like "avc1*" -or $vc -eq "h264") { return "H.264" }
    if ($vc -like "vp09*" -or $vc -like "vp9*") { return "VP9" }
    if ($vc -like "av01*" -or $vc -eq "av1") { return "AV1" }
    if ($vc -like "hev1*" -or $vc -like "hvc1*" -or $vc -eq "hevc") { return "H.265" }
    return $vc
}

function Get-VideoModeLabel([string]$vm) {
    switch ($vm) {
        "copy_all"                  { return "Копия (без конв.)" }
        "copy_video_reencode_audio" { return "Видео копия + аудио" }
        "reencode_video"            { return "Перекод. видео" }
        default                     { return "Авто по профилю" }
    }
}

function Set-AudioBitrateCombo($cmbBr, [string]$codec, [int]$preferBitrate) {
    $cmbBr.Items.Clear()
    $opts = Get-AudioBitratesForCodec $codec
    $selected = $null
    foreach ($br in $opts) {
        $ci = New-Object System.Windows.Controls.ComboBoxItem
        $ci.Tag = [string]$br
        $ci.Content = if ($br -eq 0) { "Авто (как у оригинала)" } else { "$br кбит/с" }
        [void]$cmbBr.Items.Add($ci)
        if ($br -eq $preferBitrate) { $selected = $ci }
    }
    if ($selected) { $cmbBr.SelectedItem = $selected }
    elseif ($cmbBr.Items.Count -gt 0) { $cmbBr.SelectedIndex = 0 }
    $cmbBr.IsEnabled = ($codec -ne "auto")
}

function Select-ComboByTag($cmb, [string]$tagVal) {
    foreach ($it in $cmb.Items) {
        if ([string]$it.Tag -eq $tagVal) {
            $cmb.SelectedItem = $it
            return
        }
    }
    if ($cmb.Items.Count -gt 0) { $cmb.SelectedIndex = 0 }
}

function Get-BuiltInProfiles {
    return @(
        [PSCustomObject]@{
            Id = "yt_max"; Name = "YouTube Макс (оригинал)"; BuiltIn = $true
            TargetHeight = 0; MaxFps = 0; RequireH264 = $false; ConvertPolicy = "never"
            TvMode = $false; EncoderMode = "auto"; CpuPreset = "veryfast"; CodecVariant = ""
            SegFormat = "none"; OutputContainer = "mkv"; MaxBitrateKbps = 0; MaxFileGB = 0.0
            StrictMaxSize = $false; AudioOnly = $false; AudioFormat = "mp3"
            AudioCodec = "auto"; AudioBitrate = 0; CustomArgs = ""
            Notes = "Макс. качество (4K/8K, VP9/AV1/H.264, 60fps, HDR), строго без конвертации"
        },
        [PSCustomObject]@{
            Id = "yt_phone"; Name = "Телефон 1080p 30fps"; BuiltIn = $true
            TargetHeight = 1080; MaxFps = 30; RequireH264 = $false; ConvertPolicy = "never"
            TvMode = $false; EncoderMode = "auto"; CpuPreset = "veryfast"; CodecVariant = ""
            SegFormat = "none"; OutputContainer = "mp4"; MaxBitrateKbps = 0; MaxFileGB = 0.0
            StrictMaxSize = $false; AudioOnly = $false; AudioFormat = "mp3"
            AudioCodec = "auto"; AudioBitrate = 0; CustomArgs = ""
            Notes = "Приоритет 1080p 30fps или ближайший ниже, без конвертации"
        },
        [PSCustomObject]@{
            Id = "telegram_1080"; Name = "Telegram 1080p 30fps (MP4)"; BuiltIn = $true
            TargetHeight = 1080; MaxFps = 30; RequireH264 = $true; ConvertPolicy = "if_needed"
            TvMode = $true; EncoderMode = "auto"; CpuPreset = "veryfast"; CodecVariant = ""
            SegFormat = "ts"; OutputContainer = "mp4"; MaxBitrateKbps = 0; MaxFileGB = 0.0
            StrictMaxSize = $false; AudioOnly = $false; AudioFormat = "mp3"
            AudioCodec = "aac"; AudioBitrate = 128; CustomArgs = ""
            Notes = "Приоритет MP4 H.264 1080p 30fps; аудио AAC 128k"
        },
        [PSCustomObject]@{
            Id = "legacy_tv_x264"; Name = "Мой ТВ (PS50C490 — MKV, 3ч18м)"; BuiltIn = $true
            TargetHeight = 1080; MaxFps = 30; RequireH264 = $true; ConvertPolicy = "if_needed"
            TvMode = $true; EncoderMode = "cpu"; CpuPreset = "veryfast"; CodecVariant = "tv_exact"
            SegFormat = "mp4"; OutputContainer = "mkv"; MaxBitrateKbps = 3800; MaxFileGB = 3.9
            StrictMaxSize = $true; AudioOnly = $false; AudioFormat = "mp3"
            AudioCodec = "auto"; AudioBitrate = 0; CustomArgs = ""
            Notes = "Проверено на PS50C490 (3ч18м MKV), H.264 High@L4.0, 1080p 30fps, <=3.9 ГБ"
        },
        [PSCustomObject]@{
            Id = "standard"; Name = "Универсальный ТВ / ПК (MP4)"; BuiltIn = $true
            TargetHeight = 1080; MaxFps = 30; RequireH264 = $true; ConvertPolicy = "if_needed"
            TvMode = $true; EncoderMode = "auto"; CpuPreset = "veryfast"; CodecVariant = ""
            SegFormat = "ts"; OutputContainer = "mp4"; MaxBitrateKbps = 0; MaxFileGB = 0.0
            StrictMaxSize = $false; AudioOnly = $false; AudioFormat = "mp3"
            AudioCodec = "auto"; AudioBitrate = 0; CustomArgs = ""
            Notes = "Универсальный MP4 с -movie_timescale 1000"
        },
        [PSCustomObject]@{
            Id = "audio_only"; Name = "Только аудио (Музыка / Подкаст)"; BuiltIn = $true
            TargetHeight = 0; MaxFps = 0; RequireH264 = $false; ConvertPolicy = "never"
            TvMode = $false; EncoderMode = "auto"; CpuPreset = "veryfast"; CodecVariant = ""
            SegFormat = "none"; OutputContainer = "mp3"; MaxBitrateKbps = 0; MaxFileGB = 0.0
            StrictMaxSize = $false; AudioOnly = $true; AudioFormat = "mp3"
            AudioCodec = "mp3"; AudioBitrate = 0; CustomArgs = ""
            Notes = "Извлекает аудио в MP3/M4A с обложкой и метаданными"
        }
    )
}

function Get-DefaultSettings {
    return [PSCustomObject]@{
        TargetHeight      = 1080
        QualityLabel      = "1080p"
        TvMode            = $true
        GentleMode        = "ask"
        LowPowerConvert   = $true
        UseNvenc          = $false
        EncoderMode       = "auto"
        CpuPreset         = "veryfast"
        Fragments         = 4
        MaxParallel       = 3
        OutDir            = $script:defaultOutDir
        CookieMode        = "none"
        CookieFile        = ""
        CookieBrowser     = ""
        ProxyMode         = ""
        ProxyUrl          = ""
        SubUrl            = ""
        ProxySwitchStep   = 3.0
        BgProxySearch     = $true
        AutoMihomoLifecycle = $true
        SkipMihomoOnVpn   = $true
        AppIconId         = "compass_k"
        LoopMode          = "off"
        ActiveProfile     = "legacy_tv_x264"
        CustomProfiles    = @()
        LegacyTvMaxGB     = 3.9
        LegacyTvContainer = "mkv"
        ProfileOverrides  = [PSCustomObject]@{}
        UseArchive        = $false
        ArchiveFile       = $script:defaultArchivePath
        SponsorBlockMode  = "off"
        EmbedSubs         = $false
        SubLangs          = "ru,en"
        EmbedThumbnail    = $false
        EmbedMetadata     = $true
        CustomArgs        = ""
        AutoUpdateTools   = $true
        LinkActionMode    = "auto"
        SubfolderTemplate = "{channel}"
        FilenameTemplate  = "{date} - {title}"
        CleanTitle        = $true
    }
}

function Load-AppSettings {
    $def = Get-DefaultSettings
    if (-not (Test-Path -LiteralPath $script:configPath)) { return $def }
    try {
        $raw = [System.IO.File]::ReadAllText($script:configPath, [System.Text.Encoding]::UTF8)
        $obj = $raw | ConvertFrom-Json
        if (-not $obj) { return $def }
        foreach ($p in $def.PSObject.Properties) {
            if ($obj.PSObject.Properties[$p.Name] -and $null -ne $obj.$($p.Name)) {
                $def.$($p.Name) = $obj.$($p.Name)
            }
        }
        if ($def.ProxyMode -eq "mihomo_sub") {
            $def.CookieMode = "none"
            $def.CookieFile = ""
            $def.CookieBrowser = ""
        }
        if (-not $def.OutDir) { $def.OutDir = $script:defaultOutDir }
        if (-not $def.ArchiveFile) { $def.ArchiveFile = $script:defaultArchivePath }
        return $def
    } catch { return $def }
}

function Save-AppSettings($s) {
    if ($s.ProxyMode -eq "mihomo_sub") {
        $s.CookieMode = "none"
        $s.CookieFile = ""
        $s.CookieBrowser = ""
    }
    $json = $s | ConvertTo-Json -Depth 8
    [System.IO.File]::WriteAllText($script:configPath, $json, (New-Object System.Text.UTF8Encoding -ArgumentList @($false)))
}

function Get-MergedProfiles($cfg) {
    $list = New-Object System.Collections.Generic.List[object]
    $ovMap = @{}
    if ($cfg.ProfileOverrides) {
        foreach ($prop in $cfg.ProfileOverrides.PSObject.Properties) {
            $ovMap[[string]$prop.Name] = $prop.Value
        }
    }
    foreach ($bp in (Get-BuiltInProfiles)) {
        if ($bp.Id -eq "legacy_tv_x264") {
            if ($cfg.LegacyTvContainer -in @("mkv", "mp4")) { $bp.OutputContainer = [string]$cfg.LegacyTvContainer }
            if ($null -ne $cfg.LegacyTvMaxGB) {
                $bp.MaxFileGB = [double]$cfg.LegacyTvMaxGB
                $bp.StrictMaxSize = ($bp.MaxFileGB -gt 0)
            }
        }
        if ($ovMap.ContainsKey($bp.Id) -and $ovMap[$bp.Id]) {
            $ov = $ovMap[$bp.Id]
            foreach ($f in @("ConvertPolicy", "OutputContainer", "TargetHeight", "MaxFps", "MaxFileGB", "AudioFormat", "AudioCodec", "AudioBitrate", "CustomArgs")) {
                if ($ov.PSObject.Properties[$f] -and $null -ne $ov.$f) {
                    if (-not $bp.PSObject.Properties[$f]) {
                        $bp | Add-Member -NotePropertyName $f -NotePropertyValue $ov.$f -Force
                    } else {
                        $bp.$f = $ov.$f
                    }
                }
            }
            $bp.TvMode = ($bp.ConvertPolicy -ne "never")
            $bp.StrictMaxSize = ([double]$bp.MaxFileGB -gt 0)
        }
        if (-not $bp.PSObject.Properties["AudioCodec"] -or -not $bp.AudioCodec) { $bp | Add-Member -NotePropertyName AudioCodec -NotePropertyValue "auto" -Force }
        if (-not $bp.PSObject.Properties["AudioBitrate"]) { $bp | Add-Member -NotePropertyName AudioBitrate -NotePropertyValue 0 -Force }
        $list.Add($bp)
    }
    if ($cfg.CustomProfiles) {
        foreach ($cp in @($cfg.CustomProfiles)) {
            if ($cp -and $cp.Id -and $cp.Name) {
                if (-not $cp.PSObject.Properties["AudioCodec"] -or -not $cp.AudioCodec) { $cp | Add-Member -NotePropertyName AudioCodec -NotePropertyValue "auto" -Force }
                if (-not $cp.PSObject.Properties["AudioBitrate"]) { $cp | Add-Member -NotePropertyName AudioBitrate -NotePropertyValue 0 -Force }
                $list.Add($cp)
            }
        }
    }
    return $list
}

function Split-CustomArgs([string]$raw) {
    $res = New-Object System.Collections.Generic.List[string]
    if ([string]::IsNullOrWhiteSpace($raw)) { return @() }
    $matches = [regex]::Matches($raw, '"([^"]*)"|''([^'']*)''|(\S+)')
    foreach ($m in $matches) {
        if ($m.Groups[1].Success) { $res.Add($m.Groups[1].Value) }
        elseif ($m.Groups[2].Success) { $res.Add($m.Groups[2].Value) }
        elseif ($m.Groups[3].Success) { $res.Add($m.Groups[3].Value) }
    }
    return $res.ToArray()
}

function Build-QuoteArg([string]$s) {
    if ($s -match '[\s"]') {
        return '"' + ($s -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"'
    }
    return $s
}

function Get-PolicyText($prof) {
    if ($prof.AudioOnly) { return "Только аудио" }
    if ($prof.ConvertPolicy -eq "never") { return "Без конвертации" }
    if ($prof.ConvertPolicy -eq "always") { return "Всегда конвертировать" }
    return "По условию"
}

function Build-YtDlpFormat($prof, [string]$exactFmtId = "") {
    if ($prof.AudioOnly) { return "bestaudio/best" }
    if ($exactFmtId) {
        return "$exactFmtId+ba[ext=m4a]/$exactFmtId+ba/$exactFmtId/bv*+ba/b"
    }
    $h = [int]$prof.TargetHeight
    $fps = [int]$prof.MaxFps
    $hFilter = if ($h -gt 0) { "[height<=$h]" } else { "" }
    $fpsFilter = if ($fps -gt 0) { "[fps<=$($fps + 1)]" } else { "" }
    if ($prof.RequireH264) {
        return "bv*${hFilter}${fpsFilter}[vcodec^=avc1][dynamic_range!=HDR10]+ba[ext=m4a]/bv*${hFilter}${fpsFilter}+ba/bv*${hFilter}+ba/b${hFilter}/bv*+ba/b"
    }
    return "bv*${hFilter}${fpsFilter}+ba/bv*${hFilter}+ba/b${hFilter}/bv*+ba/b"
}

# ================= MIHOMO AUTO-PROXY ENGINE =================
function Get-FreeLocalPort([int]$preferred) {
    if ($preferred -gt 0) {
        try {
            $tl = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, $preferred)
            $tl.Start(); $tl.Stop()
            return $preferred
        } catch {}
    }
    $tl2 = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
    $tl2.Start()
    $port = ([System.Net.IPEndPoint]$tl2.LocalEndpoint).Port
    $tl2.Stop()
    return $port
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
        throw "В подписке не найден блок proxies: или proxy-providers: (нужен формат Clash/Mihomo YAML)."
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
    $cfgFile = Join-Path $env:TEMP ("mihomo_studio_cfg_" + [guid]::NewGuid().ToString("N").Substring(0, 8) + ".yaml")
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
    $reqStream = $null; $resp = $null; $sr = $null
    try {
        if ($null -ne $bodyObj) {
            $json = $bodyObj | ConvertTo-Json -Compress
            $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
            $req.ContentType = "application/json; charset=utf-8"
            $req.ContentLength = $bytes.Length
            $reqStream = $req.GetRequestStream()
            $reqStream.Write($bytes, 0, $bytes.Length)
            $reqStream.Close(); $reqStream = $null
        }
        $resp = $req.GetResponse()
        $sr = New-Object System.IO.StreamReader -ArgumentList @($resp.GetResponseStream(), [System.Text.Encoding]::UTF8)
        $text = $sr.ReadToEnd()
        if ([string]::IsNullOrWhiteSpace($text)) { return $null }
        return ($text | ConvertFrom-Json)
    } finally {
        if ($sr) { try { $sr.Close() } catch {} }
        if ($resp) { try { $resp.Close() } catch {} }
        if ($reqStream) { try { $reqStream.Close() } catch {} }
    }
}

function Stop-MihomoEngine {
    if ($script:mihomoSession) {
        try { $script:mihomoSession.Sync.Stop = $true } catch {}
        try { if ($script:mihomoSession.PowerShell) { $script:mihomoSession.PowerShell.Stop(); $script:mihomoSession.PowerShell.Dispose() } } catch {}
        try { if ($script:mihomoSession.Runspace) { $script:mihomoSession.Runspace.Close(); $script:mihomoSession.Runspace.Dispose() } } catch {}
        try { if ($script:mihomoSession.Process -and -not $script:mihomoSession.Process.HasExited) { $script:mihomoSession.Process.Kill() } } catch {}
        try { if ($script:mihomoSession.ConfigFile -and (Test-Path -LiteralPath $script:mihomoSession.ConfigFile)) { Remove-Item -LiteralPath $script:mihomoSession.ConfigFile -Force -ErrorAction SilentlyContinue } } catch {}
        $script:mihomoSession = $null
    }
    $script:sync.MihomoBusy = $false
    $script:sync.MihomoStatus = "Остановлен"
    $script:sync.MihomoActiveNode = ""
    $script:sync.MihomoActiveMBs = 0.0
    $script:sync.MihomoChecked = 0
    $script:sync.MihomoTotal = 0
    $script:sync.MihomoRound = 0
}

function Test-SystemVpnActive {
    try {
        $vpnPattern = '(?i)(wintun|wireguard|openvpn|\btap\b|\btun\d*|\bvpn\b|amnezia|nekobox|v2ray|xray|sing-box|proton|mullvad|nordlynx|tailscale|zerotier|happ|clash|sstp|l2tp|ikev2|\bppp\b)'
        foreach ($ni in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
            if ($ni.OperationalStatus -ne [System.Net.NetworkInformation.OperationalStatus]::Up) { continue }
            if ($ni.NetworkInterfaceType -eq [System.Net.NetworkInformation.NetworkInterfaceType]::Loopback) { continue }
            $label = "$($ni.Name) $($ni.Description)"
            if ($label -match $vpnPattern) { return $true }
        }
    } catch {}
    return $false
}

function Start-MihomoEngine([string]$subSource, [double]$switchStepMBs, [bool]$bgSearch) {
    Stop-MihomoEngine
    if (($script:cfg.SkipMihomoOnVpn -ne $false) -and (Test-SystemVpnActive)) {
        $script:sync.MihomoError = ""
        $script:sync.MihomoStatus = "Системный VPN активен — Mihomo пропущен"
        Set-Toast "Системный VPN активен — Mihomo пропущен (снимите галочку, если добавили mihomo.exe в исключения VPN)"
        return
    }
    if ([string]::IsNullOrWhiteSpace($subSource)) {
        $script:sync.MihomoError = "Не указана ссылка или путь к подписке Mihomo."
        Set-Toast $script:sync.MihomoError
        return
    }
    $mihomoExe = Find-LocalTool "mihomo.exe"
    if (-not $mihomoExe) {
        $script:sync.MihomoError = "mihomo.exe не установлен — откройте «Компоненты» и нажмите Обновить."
        Set-Toast $script:sync.MihomoError
        return
    }
    $activePort = Get-FreeLocalPort 17890
    $probePort = Get-FreeLocalPort 17891
    if ($probePort -eq $activePort) { $probePort = Get-FreeLocalPort 0 }
    $apiPort = Get-FreeLocalPort 19090
    $secret = [guid]::NewGuid().ToString("N").Substring(0, 16)
    $mihomoData = Join-Path (Split-Path -Parent $mihomoExe) "mihomo_data"
    if (-not (Test-Path -LiteralPath $mihomoData)) {
        try { New-Item -ItemType Directory -Path $mihomoData -Force | Out-Null } catch {}
    }

    $cfgFile = $null
    try {
        $cfgFile = Build-MihomoConfigFromSub $subSource $activePort $probePort $apiPort $secret
    } catch {
        $script:sync.MihomoError = "Ошибка подписки: $($_.Exception.Message)"
        $script:sync.MihomoStatus = "Ошибка подписки"
        Set-Toast $script:sync.MihomoError
        return
    }

    $script:sync.MihomoBusy = $true
    $script:sync.MihomoStatus = "Запуск mihomo..."
    $script:sync.MihomoError = ""
    try {
        $proc = Start-Process -FilePath $mihomoExe -ArgumentList @("-f", "`"$cfgFile`"", "-d", "`"$mihomoData`"") -WorkingDirectory (Split-Path -Parent $mihomoExe) -WindowStyle Hidden -PassThru
    } catch {
        $script:sync.MihomoError = "Не удалось запустить mihomo.exe: $($_.Exception.Message)"
        $script:sync.MihomoBusy = $false
        $script:sync.MihomoStatus = "Ошибка запуска"
        return
    }

    $apiBase = "http://127.0.0.1:$apiPort"
    $apiReady = $false
    $proxiesResp = $null
    for ($attempt = 0; $attempt -lt 35; $attempt++) {
        if ($proc.HasExited) { break }
        Start-Sleep -Milliseconds 300
        try {
            $proxiesResp = Invoke-MihomoApi $apiBase $secret "GET" "/proxies" $null 3
            if ($proxiesResp -and $proxiesResp.proxies -and $proxiesResp.proxies.PSObject.Properties["YT_ACTIVE"]) {
                $apiReady = $true
                break
            }
        } catch {}
    }
    if (-not $apiReady) {
        try { if ($proc -and -not $proc.HasExited) { $proc.Kill() } } catch {}
        if ($cfgFile) { Remove-Item -LiteralPath $cfgFile -Force -ErrorAction SilentlyContinue }
        $script:sync.MihomoError = "Mihomo не ответил на API."
        $script:sync.MihomoStatus = "Ошибка API"
        $script:sync.MihomoBusy = $false
        return
    }

    $rawList = @($proxiesResp.proxies.YT_ACTIVE.all)
    $ignoreNames = @("DIRECT", "REJECT", "COMPATIBLE", "PASS", "GLOBAL", "YT_ACTIVE", "YT_PROBE")
    $nodes = @($rawList | Where-Object { $_ -and ($ignoreNames -notcontains $_) })
    if ($nodes.Count -eq 0) {
        try { if ($proc -and -not $proc.HasExited) { $proc.Kill() } } catch {}
        if ($cfgFile) { Remove-Item -LiteralPath $cfgFile -Force -ErrorAction SilentlyContinue }
        $script:sync.MihomoError = "В подписке не найдено ни одного узла."
        $script:sync.MihomoStatus = "Нет узлов"
        $script:sync.MihomoBusy = $false
        return
    }

    $firstNode = $null
    for ($i = 0; $i -lt $nodes.Count; $i++) {
        $cand = [string]$nodes[$i]
        $enc = [System.Uri]::EscapeDataString($cand)
        try {
            $d = Invoke-MihomoApi $apiBase $secret "GET" "/proxies/$enc/delay?timeout=2000&url=https://www.gstatic.com/generate_204" $null 3
            if ($d -and $d.delay -gt 0) { $firstNode = $cand; break }
        } catch {}
    }
    if (-not $firstNode) { $firstNode = [string]$nodes[0] }
    try { Invoke-MihomoApi $apiBase $secret "PUT" "/proxies/YT_ACTIVE" @{ name = $firstNode } 4 | Out-Null } catch {}

    $mSync = [hashtable]::Synchronized(@{
        Stop = $false
        ApiBase = $apiBase
        Secret = $secret
        ProbePort = $probePort
        SwitchStep = [double]$switchStepMBs
        Nodes = [string[]]$nodes
        ActiveNode = $firstNode
        ActiveMBs = 0.0
        Checked = 0
        Total = $nodes.Count
        Round = 1
        Switches = 0
    })

    $rs = [runspacefactory]::CreateRunspace(); $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    [void]$ps.AddScript({
        param($sync, $uiSync)
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $apiBase = [string]$sync.ApiBase
        $probeProxy = New-Object System.Net.WebProxy("http://127.0.0.1:$($sync.ProbePort)")
        $nodes = [string[]]$sync.Nodes
        $step = [double]$sync.SwitchStep
        $bestNode = ""
        $bestMBs = 0.0

        function Close-AllConnections {
            $resp = $null
            try {
                $req = [System.Net.HttpWebRequest]::Create("$apiBase/connections")
                $req.Method = "DELETE"; $req.Proxy = $null; $req.Timeout = 2000; $req.ReadWriteTimeout = 2000
                $req.Headers.Add("Authorization", "Bearer $($sync.Secret)")
                $resp = $req.GetResponse()
            } catch {} finally {
                if ($resp) { try { $resp.Close() } catch {} }
            }
        }
        function Set-GroupNode([string]$group, [string]$nodeName) {
            $reqStream = $null; $resp = $null
            try {
                $body = (@{ name = $nodeName } | ConvertTo-Json -Compress)
                $bytes = [System.Text.Encoding]::UTF8.GetBytes($body)
                $req = [System.Net.HttpWebRequest]::Create("$apiBase/proxies/$group")
                $req.Method = "PUT"; $req.Proxy = $null; $req.Timeout = 4000; $req.ReadWriteTimeout = 4000
                $req.Headers.Add("Authorization", "Bearer $($sync.Secret)")
                $req.ContentType = "application/json; charset=utf-8"; $req.ContentLength = $bytes.Length
                $reqStream = $req.GetRequestStream(); $reqStream.Write($bytes, 0, $bytes.Length); $reqStream.Close(); $reqStream = $null
                $resp = $req.GetResponse()
                if ($group -eq "YT_ACTIVE") { Close-AllConnections }
                return $true
            } catch { return $false } finally {
                if ($resp) { try { $resp.Close() } catch {} }
                if ($reqStream) { try { $reqStream.Close() } catch {} }
            }
        }
        function Test-Delay([string]$nodeName) {
            $resp = $null; $sr = $null
            try {
                $enc = [System.Uri]::EscapeDataString($nodeName)
                $req = [System.Net.HttpWebRequest]::Create("$apiBase/proxies/$enc/delay?timeout=2500&url=https://www.gstatic.com/generate_204")
                $req.Method = "GET"; $req.Proxy = $null; $req.Timeout = 4000; $req.ReadWriteTimeout = 4000
                $req.Headers.Add("Authorization", "Bearer $($sync.Secret)")
                $resp = $req.GetResponse()
                $sr = New-Object System.IO.StreamReader -ArgumentList @($resp.GetResponseStream(), [System.Text.Encoding]::UTF8)
                $res = ($sr.ReadToEnd()) | ConvertFrom-Json
                if ($res -and $res.delay -gt 0) { return [int]$res.delay }
            } catch {} finally {
                if ($sr) { try { $sr.Close() } catch {} }
                if ($resp) { try { $resp.Close() } catch {} }
            }
            return 0
        }
        function Measure-MBs([string]$probeUrl) {
            $resp = $null; $stream = $null
            $sw = [System.Diagnostics.Stopwatch]::StartNew()
            try {
                $req = [System.Net.HttpWebRequest]::Create($probeUrl)
                $req.Proxy = $probeProxy; $req.Timeout = 4500; $req.ReadWriteTimeout = 4500
                $req.AllowAutoRedirect = $true; $req.UserAgent = "Mozilla/5.0"
                $resp = $req.GetResponse(); $stream = $resp.GetResponseStream()
                $buf = New-Object byte[] 65536; $total = 0L; $sw.Restart()
                while (-not $sync.Stop -and $sw.Elapsed.TotalSeconds -lt 4.5) {
                    $r = $stream.Read($buf, 0, $buf.Length)
                    if ($r -le 0) { break }
                    $total += $r
                    if ($total -ge 4194304) { break }
                }
                $sw.Stop(); $sec = $sw.Elapsed.TotalSeconds
                if ($total -ge 131072 -and $sec -ge 0.25) { return [Math]::Round(($total / 1048576.0) / $sec, 2) }
            } catch {} finally {
                if ($stream) { try { $stream.Close() } catch {} }
                if ($resp) { try { $resp.Close() } catch {} }
            }
            return 0.0
        }

        $testUrl = "https://speed.cloudflare.com/__down?bytes=4000000"
        $hasActive = $false
        while (-not $sync.Stop) {
            $sync.Checked = 0
            for ($i = 0; $i -lt $nodes.Count; $i++) {
                if ($sync.Stop) { break }
                $node = $nodes[$i]
                $sync.Checked = ($i + 1)
                $uiSync.MihomoChecked = $sync.Checked
                $uiSync.MihomoTotal = $nodes.Count
                $uiSync.MihomoRound = $sync.Round
                $d = Test-Delay $node
                if ($d -le 0) {
                    if ($node -eq $sync.ActiveNode -and $bestNode -and $bestNode -ne $node) {
                        if (Set-GroupNode "YT_ACTIVE" $bestNode) {
                            $sync.ActiveNode = $bestNode; $sync.ActiveMBs = $bestMBs; $sync.Switches++
                            $uiSync.MihomoActiveNode = $bestNode; $uiSync.MihomoActiveMBs = $bestMBs; $uiSync.MihomoSwitches = $sync.Switches
                        }
                    }
                    continue
                }
                if (-not (Set-GroupNode "YT_PROBE" $node)) { continue }
                $spd = Measure-MBs $testUrl
                if ($sync.Stop -or $spd -le 0) { continue }
                if ($spd -gt $bestMBs) { $bestNode = $node; $bestMBs = $spd }
                if ($node -eq $sync.ActiveNode) {
                    $sync.ActiveMBs = $spd; $hasActive = $true
                    $uiSync.MihomoActiveMBs = $spd
                    continue
                }
                if (-not $hasActive -or ($spd -ge ($sync.ActiveMBs + $step))) {
                    if (Set-GroupNode "YT_ACTIVE" $node) {
                        $sync.ActiveNode = $node; $sync.ActiveMBs = $spd; $hasActive = $true; $sync.Switches++
                        $uiSync.MihomoActiveNode = $node; $uiSync.MihomoActiveMBs = $spd; $uiSync.MihomoSwitches = $sync.Switches
                    }
                }
            }
            $sync.Round++
            $uiSync.MihomoRound = $sync.Round
            for ($w = 0; $w -lt 20 -and -not $sync.Stop; $w++) { Start-Sleep -Milliseconds 150 }
        }
    }).AddArgument($mSync).AddArgument($script:sync)

    if ($bgSearch) { [void]$ps.BeginInvoke() }

    $script:mihomoSession = [PSCustomObject]@{
        ProxyUrl   = "http://127.0.0.1:$activePort"
        ActivePort = $activePort
        ProbePort  = $probePort
        ApiPort    = $apiPort
        Process    = $proc
        ConfigFile = $cfgFile
        Sync       = $mSync
        PowerShell = $ps
        Runspace   = $rs
    }
    $script:sync.MihomoBusy = $false
    $script:sync.MihomoStatus = if ($bgSearch) { "Активен (фон: ВКЛ)" } else { "Активен (фон: ВЫКЛ)" }
    $script:sync.MihomoActiveNode = $firstNode
    $script:sync.MihomoActiveMBs = 0.0
    $script:sync.MihomoChecked = 0
    $script:sync.MihomoTotal = $nodes.Count
    $script:sync.MihomoRound = 1
    $script:sync.MihomoSwitches = 0
    Set-Toast "Mihomo запущен: $firstNode ($($nodes.Count) узлов)"
}

# ================= COMPONENTS AUTO-UPDATER =================
function Start-ComponentCheck([bool]$autoInstallIfNeeded = $false) {
    if ($script:sync.CompBusy) { return }
    $script:sync.CompBusy = $true
    $script:sync.CompStatusText = "Проверяю версии yt-dlp, ffmpeg, deno и mihomo..."
    $script:sync.CompProgress = 10

    $rs = [runspacefactory]::CreateRunspace(); $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    [void]$ps.AddScript({
        param($sync, $toolsDir, $autoInstall)
        try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 -bor [Net.SecurityProtocolType]::Tls13 } catch {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        }
        function Find-InTools([string]$exeName, [string]$dir) {
            $p = Join-Path $dir $exeName
            if (Test-Path -LiteralPath $p) { return $p }
            $cmd = Get-Command $exeName -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($cmd -and $cmd.Source) { return $cmd.Source }
            return ""
        }
        function Read-Ver([string]$exe, [string]$arg) {
            if (-not $exe -or -not (Test-Path -LiteralPath $exe)) { return "" }
            try {
                $psi = New-Object System.Diagnostics.ProcessStartInfo
                $psi.FileName = $exe; $psi.Arguments = $arg
                $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.CreateNoWindow = $true
                $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
                $pr = New-Object System.Diagnostics.Process; $pr.StartInfo = $psi
                [void]$pr.Start()
                $ln = $pr.StandardOutput.ReadLine()
                [void]$pr.WaitForExit(4000)
                try { if (-not $pr.HasExited) { $pr.Kill() } } catch {}
                if ($ln) { return ([string]$ln).Trim() }
            } catch {}
            return ""
        }
        function Get-GhLatest([string]$repo) {
            $wr = [System.Net.HttpWebRequest]::Create("https://api.github.com/repos/$repo/releases/latest")
            $wr.Method = "GET"; $wr.UserAgent = "YouTubeTVStudio/2.1"
            $wr.Accept = "application/vnd.github+json"; $wr.Timeout = 12000
            $resp = $wr.GetResponse()
            $sr = New-Object System.IO.StreamReader -ArgumentList @($resp.GetResponseStream(), [System.Text.Encoding]::UTF8)
            $json = $sr.ReadToEnd(); $sr.Close(); $resp.Close()
            return ($json | ConvertFrom-Json)
        }

        $ytPath = Find-InTools "yt-dlp.exe" $toolsDir
        $ffPath = Find-InTools "ffmpeg.exe" $toolsDir
        $dnPath = Find-InTools "deno.exe" $toolsDir
        $mhPath = Find-InTools "mihomo.exe" $toolsDir

        $ytVer = Read-Ver $ytPath "--version"
        $ffRaw = Read-Ver $ffPath "-version"
        $dnRaw = Read-Ver $dnPath "--version"
        $mhRaw = Read-Ver $mhPath "-v"

        $ffVer = if ($ffRaw -match 'ffmpeg version\s+([^\s]+)') { $Matches[1] } elseif ($ffRaw) { $ffRaw } else { "" }
        $dnVer = if ($dnRaw -match 'deno\s+([^\s]+)') { $Matches[1] } elseif ($dnRaw) { $dnRaw } else { "" }
        $mhVer = if ($mhRaw -match 'v(\d+\.\d+\.\d+)') { $Matches[1] } elseif ($mhRaw) { $mhRaw } else { "" }

        $sync.Tools.ytdlp.Path = $ytPath;  $sync.Tools.ytdlp.Installed  = if ($ytVer) { $ytVer } else { "не установлен" }
        $sync.Tools.ffmpeg.Path = $ffPath; $sync.Tools.ffmpeg.Installed = if ($ffVer) { $ffVer } else { "не установлен" }
        $sync.Tools.deno.Path = $dnPath;   $sync.Tools.deno.Installed   = if ($dnVer) { $dnVer } else { "не установлен" }
        $sync.Tools.mihomo.Path = $mhPath; $sync.Tools.mihomo.Installed = if ($mhVer) { $mhVer } else { "не установлен" }
        $sync.CompProgress = 25

        $needAny = $false
        try {
            $rel = Get-GhLatest "yt-dlp/yt-dlp"
            $tag = ([string]$rel.tag_name).TrimStart('v')
            $asset = @($rel.assets | Where-Object { $_.name -eq "yt-dlp.exe" }) | Select-Object -First 1
            $sync.Tools.ytdlp.Tag = $tag; $sync.Tools.ytdlp.Latest = $tag
            $sync.Tools.ytdlp.AssetUrl = if ($asset) { [string]$asset.browser_download_url } else { "https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp.exe" }
            if (-not $ytVer) { $sync.Tools.ytdlp.Status = "Не установлен"; $needAny = $true }
            elseif ($ytVer -ne $tag) { $sync.Tools.ytdlp.Status = "Доступно обновление"; $needAny = $true }
            else { $sync.Tools.ytdlp.Status = "Актуален" }
        } catch {
            $sync.Tools.ytdlp.Status = if ($ytVer) { "Установлен (офлайн)" } else { "Не установлен" }
            $sync.Tools.ytdlp.AssetUrl = "https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp.exe"
            if (-not $ytVer) { $needAny = $true }
        }
        $sync.CompProgress = 45

        try {
            $rel = Get-GhLatest "GyanD/codexffmpeg"
            $tag = ([string]$rel.tag_name).TrimStart('v')
            $asset = @($rel.assets | Where-Object { $_.name -match 'essentials_build\.zip$' }) | Select-Object -First 1
            $sync.Tools.ffmpeg.Tag = $tag; $sync.Tools.ffmpeg.Latest = "$tag-essentials"
            if ($asset) { $sync.Tools.ffmpeg.AssetUrl = [string]$asset.browser_download_url }
            $ffShort = if ($ffVer -match '^(\d+\.\d+(?:\.\d+)?)') { $Matches[1] } else { $ffVer }
            $tagShort = if ($tag -match '^(\d+\.\d+(?:\.\d+)?)') { $Matches[1] } else { $tag }
            if (-not $ffVer) { $sync.Tools.ffmpeg.Status = "Не установлен"; $needAny = $true }
            elseif ($ffShort -ne $tagShort -and $tagShort) { $sync.Tools.ffmpeg.Status = "Доступно обновление"; $needAny = $true }
            else { $sync.Tools.ffmpeg.Status = "Актуален" }
        } catch {
            $sync.Tools.ffmpeg.Status = if ($ffVer) { "Установлен (офлайн)" } else { "Не установлен" }
            if (-not $ffVer) { $needAny = $true }
        }
        $sync.CompProgress = 65

        try {
            $rel = Get-GhLatest "denoland/deno"
            $tag = ([string]$rel.tag_name).TrimStart('v')
            $asset = @($rel.assets | Where-Object { $_.name -eq "deno-x86_64-pc-windows-msvc.zip" }) | Select-Object -First 1
            $sync.Tools.deno.Tag = $tag; $sync.Tools.deno.Latest = $tag
            if ($asset) { $sync.Tools.deno.AssetUrl = [string]$asset.browser_download_url }
            if (-not $dnVer) { $sync.Tools.deno.Status = "Не установлен"; $needAny = $true }
            elseif ($dnVer -ne $tag) { $sync.Tools.deno.Status = "Доступно обновление"; $needAny = $true }
            else { $sync.Tools.deno.Status = "Актуален" }
        } catch {
            $sync.Tools.deno.Status = if ($dnVer) { "Установлен (офлайн)" } else { "Не установлен" }
            if (-not $dnVer) { $needAny = $true }
        }
        $sync.CompProgress = 85

        try {
            $rel = Get-GhLatest "MetaCubeX/mihomo"
            $tag = ([string]$rel.tag_name).TrimStart('v')
            $asset = @($rel.assets | Where-Object { $_.name -match 'mihomo-windows-amd64-v1.*\.zip$' }) | Select-Object -First 1
            if (-not $asset) { $asset = @($rel.assets | Where-Object { $_.name -match 'mihomo-windows-amd64.*\.zip$' }) | Select-Object -First 1 }
            $sync.Tools.mihomo.Tag = $tag; $sync.Tools.mihomo.Latest = $tag
            if ($asset) { $sync.Tools.mihomo.AssetUrl = [string]$asset.browser_download_url }
            if (-not $mhVer) { $sync.Tools.mihomo.Status = "Не установлен" }
            elseif ($mhVer -ne $tag) { $sync.Tools.mihomo.Status = "Доступно обновление"; $needAny = $true }
            else { $sync.Tools.mihomo.Status = "Актуален" }
        } catch {
            $sync.Tools.mihomo.Status = if ($mhVer) { "Установлен (офлайн)" } else { "Не установлен" }
        }

        $sync.CompProgress = 100
        if ($needAny -and $autoInstall) {
            $sync.CompStatusText = "Найдены обновления — запускаю установку..."
            $sync.CompNeedAutoUpdate = $true
        } elseif ($needAny) {
            $sync.CompStatusText = "Есть отсутствующие или устаревшие компоненты."
        } else {
            $sync.CompStatusText = "Все компоненты актуальны."
        }
        $sync.CompBusy = $false
    }).AddArgument($script:sync).AddArgument($script:toolsDir).AddArgument($autoInstallIfNeeded)
    [void]$ps.BeginInvoke()
}

function Start-ComponentInstall([string[]]$targets, [bool]$ytNightly = $false) {
    if ($script:sync.CompBusy) { return }
    $script:sync.CompBusy = $true
    $script:sync.CompProgress = 5
    $script:sync.CompStatusText = "Подготовка загрузки компонентов..."

    $rs = [runspacefactory]::CreateRunspace(); $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    [void]$ps.AddScript({
        param($sync, $toolsDir, $targets, $ytNightly)
        try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 -bor [Net.SecurityProtocolType]::Tls13 } catch {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        }
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        function Download-FileWithProgress([string]$url, [string]$destPath, [string]$label, $syncObj, [int]$basePct, [int]$spanPct) {
            $wr = [System.Net.HttpWebRequest]::Create($url)
            $wr.UserAgent = "YouTubeTVStudio/2.1"; $wr.Timeout = 30000; $wr.AllowAutoRedirect = $true
            $resp = $wr.GetResponse(); $total = $resp.ContentLength
            $inStream = $resp.GetResponseStream()
            $outStream = [System.IO.File]::Create($destPath)
            $buf = New-Object byte[] 65536; $got = 0L
            try {
                while (($read = $inStream.Read($buf, 0, $buf.Length)) -gt 0) {
                    $outStream.Write($buf, 0, $read); $got += $read
                    if ($total -gt 0) {
                        $frac = [double]$got / [double]$total
                        $syncObj.CompProgress = [int][Math]::Min(99, $basePct + ($frac * $spanPct))
                        $syncObj.CompStatusText = "$label : $([Math]::Round($got / 1MB, 1)) / $([Math]::Round($total / 1MB, 1)) МБ"
                    } else {
                        $syncObj.CompStatusText = "$label : $([Math]::Round($got / 1MB, 1)) МБ"
                    }
                }
            } finally { $outStream.Close(); $inStream.Close(); $resp.Close() }
        }
        function Replace-ExeSafe([string]$src, [string]$dest) {
            if (Test-Path -LiteralPath $dest) {
                $bak = "$dest.old"
                if (Test-Path -LiteralPath $bak) { Remove-Item -LiteralPath $bak -Force -ErrorAction SilentlyContinue }
                try { Move-Item -LiteralPath $dest -Destination $bak -Force -ErrorAction Stop } catch {}
                Remove-Item -LiteralPath $bak -Force -ErrorAction SilentlyContinue
            }
            Move-Item -LiteralPath $src -Destination $dest -Force
        }
        function Read-VerLine([string]$exe, [string]$arg) {
            if (-not (Test-Path -LiteralPath $exe)) { return "" }
            try {
                $psi = New-Object System.Diagnostics.ProcessStartInfo
                $psi.FileName = $exe; $psi.Arguments = $arg
                $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.CreateNoWindow = $true
                $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
                $pr = New-Object System.Diagnostics.Process; $pr.StartInfo = $psi
                [void]$pr.Start()
                $ln = $pr.StandardOutput.ReadLine()
                [void]$pr.WaitForExit(4000)
                try { if (-not $pr.HasExited) { $pr.Kill() } } catch {}
                if ($ln) { return ([string]$ln).Trim() }
            } catch {}
            return ""
        }
        $idx = 0; $count = [Math]::Max(1, $targets.Count)
        foreach ($t in $targets) {
            $base = [int](($idx / [double]$count) * 100)
            $span = [int](90 / [double]$count)
            $idx++
            try {
                if ($t -eq "ytdlp") {
                    $sync.Tools.ytdlp.Status = "Загрузка..."
                    $url = if ($ytNightly) { "https://github.com/yt-dlp/yt-dlp-nightly-builds/releases/latest/download/yt-dlp.exe" }
                           elseif ($sync.Tools.ytdlp.AssetUrl) { [string]$sync.Tools.ytdlp.AssetUrl }
                           else { "https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp.exe" }
                    $tmp = Join-Path $toolsDir "_ytdlp_new.exe"
                    Download-FileWithProgress $url $tmp "Скачиваю yt-dlp" $sync $base $span
                    if ((Get-Item -LiteralPath $tmp).Length -gt 100000) {
                        $dest = Join-Path $toolsDir "yt-dlp.exe"
                        Replace-ExeSafe $tmp $dest
                        $sync.Tools.ytdlp.Path = $dest
                        $sync.Tools.ytdlp.Installed = Read-VerLine $dest "--version"
                        $sync.Tools.ytdlp.Status = "Актуален"
                    }
                } elseif ($t -eq "ffmpeg") {
                    $sync.Tools.ffmpeg.Status = "Загрузка..."
                    $url = [string]$sync.Tools.ffmpeg.AssetUrl
                    if (-not $url) {
                        $wr = [System.Net.HttpWebRequest]::Create("https://api.github.com/repos/GyanD/codexffmpeg/releases/latest")
                        $wr.UserAgent = "YouTubeTVStudio/2.1"; $wr.Timeout = 12000
                        $resp = $wr.GetResponse()
                        $sr = New-Object System.IO.StreamReader -ArgumentList @($resp.GetResponseStream(), [System.Text.Encoding]::UTF8)
                        $rel = ($sr.ReadToEnd()) | ConvertFrom-Json; $sr.Close(); $resp.Close()
                        $asset = @($rel.assets | Where-Object { $_.name -match 'essentials_build\.zip$' }) | Select-Object -First 1
                        if ($asset) { $url = [string]$asset.browser_download_url }
                    }
                    if (-not $url) { throw "Не найдена ссылка на ffmpeg essentials zip" }
                    $zip = Join-Path $toolsDir "_ffmpeg_tmp.zip"; $extDir = Join-Path $toolsDir "_ffmpeg_ext"
                    if (Test-Path -LiteralPath $extDir) { Remove-Item -LiteralPath $extDir -Recurse -Force -ErrorAction SilentlyContinue }
                    Download-FileWithProgress $url $zip "Скачиваю ffmpeg" $sync $base $span
                    [System.IO.Compression.ZipFile]::ExtractToDirectory($zip, $extDir)
                    $ffSrc = Get-ChildItem -LiteralPath $extDir -Recurse -Filter "ffmpeg.exe" | Select-Object -First 1
                    $fpSrc = Get-ChildItem -LiteralPath $extDir -Recurse -Filter "ffprobe.exe" | Select-Object -First 1
                    if ($ffSrc) { Replace-ExeSafe $ffSrc.FullName (Join-Path $toolsDir "ffmpeg.exe") }
                    if ($fpSrc) { Replace-ExeSafe $fpSrc.FullName (Join-Path $toolsDir "ffprobe.exe") }
                    Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
                    Remove-Item -LiteralPath $extDir -Recurse -Force -ErrorAction SilentlyContinue
                    $dest = Join-Path $toolsDir "ffmpeg.exe"; $raw = Read-VerLine $dest "-version"
                    $sync.Tools.ffmpeg.Path = $dest
                    $sync.Tools.ffmpeg.Installed = if ($raw -match 'ffmpeg version\s+([^\s]+)') { $Matches[1] } else { $raw }
                    $sync.Tools.ffmpeg.Status = "Актуален"
                } elseif ($t -eq "deno") {
                    $sync.Tools.deno.Status = "Загрузка..."
                    $url = [string]$sync.Tools.deno.AssetUrl
                    if (-not $url) {
                        $wr = [System.Net.HttpWebRequest]::Create("https://api.github.com/repos/denoland/deno/releases/latest")
                        $wr.UserAgent = "YouTubeTVStudio/2.1"; $wr.Timeout = 12000
                        $resp = $wr.GetResponse()
                        $sr = New-Object System.IO.StreamReader -ArgumentList @($resp.GetResponseStream(), [System.Text.Encoding]::UTF8)
                        $rel = ($sr.ReadToEnd()) | ConvertFrom-Json; $sr.Close(); $resp.Close()
                        $asset = @($rel.assets | Where-Object { $_.name -eq "deno-x86_64-pc-windows-msvc.zip" }) | Select-Object -First 1
                        if ($asset) { $url = [string]$asset.browser_download_url }
                    }
                    if (-not $url) { throw "Не найдена ссылка на deno zip" }
                    $zip = Join-Path $toolsDir "_deno_tmp.zip"; $extDir = Join-Path $toolsDir "_deno_ext"
                    if (Test-Path -LiteralPath $extDir) { Remove-Item -LiteralPath $extDir -Recurse -Force -ErrorAction SilentlyContinue }
                    Download-FileWithProgress $url $zip "Скачиваю deno" $sync $base $span
                    [System.IO.Compression.ZipFile]::ExtractToDirectory($zip, $extDir)
                    $dnSrc = Get-ChildItem -LiteralPath $extDir -Recurse -Filter "deno.exe" | Select-Object -First 1
                    if ($dnSrc) { Replace-ExeSafe $dnSrc.FullName (Join-Path $toolsDir "deno.exe") }
                    Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
                    Remove-Item -LiteralPath $extDir -Recurse -Force -ErrorAction SilentlyContinue
                    $dest = Join-Path $toolsDir "deno.exe"; $raw = Read-VerLine $dest "--version"
                    $sync.Tools.deno.Path = $dest
                    $sync.Tools.deno.Installed = if ($raw -match 'deno\s+([^\s]+)') { $Matches[1] } else { $raw }
                    $sync.Tools.deno.Status = "Актуален"
                } elseif ($t -eq "mihomo") {
                    $sync.Tools.mihomo.Status = "Загрузка..."
                    $url = [string]$sync.Tools.mihomo.AssetUrl
                    if (-not $url) {
                        $wr = [System.Net.HttpWebRequest]::Create("https://api.github.com/repos/MetaCubeX/mihomo/releases/latest")
                        $wr.UserAgent = "YouTubeTVStudio/2.1"; $wr.Timeout = 12000
                        $resp = $wr.GetResponse()
                        $sr = New-Object System.IO.StreamReader -ArgumentList @($resp.GetResponseStream(), [System.Text.Encoding]::UTF8)
                        $rel = ($sr.ReadToEnd()) | ConvertFrom-Json; $sr.Close(); $resp.Close()
                        $asset = @($rel.assets | Where-Object { $_.name -match 'mihomo-windows-amd64-v1.*\.zip$' }) | Select-Object -First 1
                        if (-not $asset) { $asset = @($rel.assets | Where-Object { $_.name -match 'mihomo-windows-amd64.*\.zip$' }) | Select-Object -First 1 }
                        if ($asset) { $url = [string]$asset.browser_download_url }
                    }
                    if (-not $url) { throw "Не найдена ссылка на mihomo windows zip" }
                    $zip = Join-Path $toolsDir "_mihomo_tmp.zip"; $extDir = Join-Path $toolsDir "_mihomo_ext"
                    if (Test-Path -LiteralPath $extDir) { Remove-Item -LiteralPath $extDir -Recurse -Force -ErrorAction SilentlyContinue }
                    Download-FileWithProgress $url $zip "Скачиваю mihomo" $sync $base $span
                    [System.IO.Compression.ZipFile]::ExtractToDirectory($zip, $extDir)
                    $mhSrc = Get-ChildItem -LiteralPath $extDir -Recurse -Filter "mihomo*.exe" | Select-Object -First 1
                    if ($mhSrc) { Replace-ExeSafe $mhSrc.FullName (Join-Path $toolsDir "mihomo.exe") }
                    Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
                    Remove-Item -LiteralPath $extDir -Recurse -Force -ErrorAction SilentlyContinue
                    $dest = Join-Path $toolsDir "mihomo.exe"; $raw = Read-VerLine $dest "-v"
                    $sync.Tools.mihomo.Path = $dest
                    $sync.Tools.mihomo.Installed = if ($raw -match 'v(\d+\.\d+\.\d+)') { $Matches[1] } else { $raw }
                    $sync.Tools.mihomo.Status = "Актуален"
                }
            } catch {
                $sync.Tools[$t].Status = "Ошибка: $($_.Exception.Message)"
            }
        }
        $sync.CompProgress = 100
        $sync.CompStatusText = "Обновление компонентов завершено."
        $sync.Toast = "Компоненты обновлены"
        $sync.ToastAt = [DateTime]::Now
        $sync.CompBusy = $false
    }).AddArgument($script:sync).AddArgument($script:toolsDir).AddArgument($targets).AddArgument($ytNightly)
    [void]$ps.BeginInvoke()
}

# ================= TITLE CLEANER, NAMING TEMPLATES & THUMBNAILS =================
$script:thumbCacheDir = Join-Path $env:TEMP "kachaem_thumbs"
if (-not (Test-Path -LiteralPath $script:thumbCacheDir)) {
    New-Item -ItemType Directory -Path $script:thumbCacheDir -Force | Out-Null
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
    foreach ($k in $tokens.Keys) {
        $res = $res.Replace("{$k}", [string]$tokens[$k])
    }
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
    $titleForName = if ($directStem) { $directStem } elseif ($cleanOn) { Clean-VideoTitle $rawTitle $true } else { [regex]::Replace($rawTitle, '[\\/:*?"<>|]', '_').Trim() }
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
    $subTpl = if ($null -ne $cfg.SubfolderTemplate) { [string]$cfg.SubfolderTemplate } else { "{channel}" }
    $subTpl = $subTpl.Trim()
    $finalDir = $baseOutDir
    if ($subTpl) {
        $segs = $subTpl -split '[\\/]+'
        foreach ($seg in $segs) {
            $expanded = Expand-NamingTemplate $seg $tokens
            $cleanSeg = Sanitize-FolderSegment $expanded
            if ($cleanSeg) {
                $finalDir = Join-Path $finalDir $cleanSeg
            }
        }
    }
    $fileTpl = if ($cfg.FilenameTemplate) { [string]$cfg.FilenameTemplate } else { "{date} - {title}" }
    $fileBase = Expand-NamingTemplate $fileTpl $tokens
    $fileBase = [regex]::Replace($fileBase, '^\s*[-_.\u2013\u2014]+\s*|\s*[-_.\u2013\u2014]+\s*$', '')
    $fileBase = [regex]::Replace($fileBase, '\s+-\s+-\s+', ' - ')
    $fileBase = [regex]::Replace($fileBase, '[\\/:*?"<>|]', ' ')
    $fileBase = [regex]::Replace($fileBase, '\s+', ' ').Trim(' ', '.', '-')
    if (-not $fileBase) { $fileBase = $titleForName }
    if ($fileBase.Length -gt 150) { $fileBase = $fileBase.Substring(0, 150).Trim(' ', '.', '-') }
    return @{ OutDir = $finalDir; BaseName = $fileBase }
}

function Get-NamingPreview($cfg) {
    $sample = @{
        Title = "Обзор нового ТВ #shorts #4k 🔥 https://example.com: тест (2026)!"
        Channel = "Техно Обзоры"
        Uploader = "Алексей"
        UploadDate = "20261230"
        Playlist = "Обзоры"
        Index = "01"
        Id = "dQw4w9WgXcQ"
        Res = "1080p"
    }
    $r = Resolve-NamingOutputPath "C:\Downloads" $cfg $sample
    $rel = $r.OutDir.Replace("C:\Downloads", "").TrimStart('\', '/')
    $prefix = if ($rel) { "$rel\" } else { "" }
    return "$prefix$($r.BaseName).mp4"
}

function Download-ThumbnailFile([string]$url, [string]$proxyUrl) {
    if (-not $url -or ($url -notmatch '^https?://')) { return "" }
    try {
        $sha = [System.Security.Cryptography.SHA256]::Create()
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($url)
        $hash = ([System.BitConverter]::ToString($sha.ComputeHash($bytes))).Replace("-", "").Substring(0, 24).ToLower()
        $dest = Join-Path $script:thumbCacheDir "$hash.jpg"
        if ((Test-Path -LiteralPath $dest) -and (Get-Item -LiteralPath $dest).Length -gt 512) {
            return $dest
        }
        $tryUrls = @($proxyUrl, "")
        foreach ($px in $tryUrls) {
            try {
                $req = [System.Net.HttpWebRequest]::Create($url)
                $req.Timeout = 10000
                $req.UserAgent = "Mozilla/5.0"
                if ($px) { $req.Proxy = New-Object System.Net.WebProxy($px) }
                else { $req.Proxy = $null }
                $resp = $req.GetResponse()
                try {
                    $st = $resp.GetResponseStream()
                    $fs = [System.IO.File]::Create($dest)
                    try { $st.CopyTo($fs) } finally { $fs.Dispose() }
                } finally { $resp.Dispose() }
                if ((Test-Path -LiteralPath $dest) -and (Get-Item -LiteralPath $dest).Length -gt 512) {
                    return $dest
                }
            } catch {}
        }
    } catch {}
    return ""
}

function Get-ThumbBitmap([string]$path) {
    if (-not $path -or -not (Test-Path -LiteralPath $path)) { return $null }
    try {
        $bi = New-Object System.Windows.Media.Imaging.BitmapImage
        $bi.BeginInit()
        $bi.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
        $bi.CreateOptions = [System.Windows.Media.Imaging.BitmapCreateOptions]::IgnoreImageCache
        $bi.UriSource = New-Object System.Uri($path, [System.UriKind]::Absolute)
        $bi.EndInit()
        $bi.Freeze()
        return $bi
    } catch { return $null }
}

# ================= 3-MODE DOWNLOAD & ENCODING WORKER =================
function Start-DownloadJob($item, $cfg, $prof) {
    $ytDlp = Find-LocalTool "yt-dlp.exe"
    $ffmpeg = Find-LocalTool "ffmpeg.exe"
    $ffprobe = Find-LocalTool "ffprobe.exe"
    if (-not $ytDlp) {
        $item.Status = "error"; $item.Stage = "Ошибка"; $item.Speed = "yt-dlp не найден"
        $script:sync.QueueChanged = $true
        return
    }
    $outDir = if ($item.OutDir) { [string]$item.OutDir } else { [string]$cfg.OutDir }
    if (-not (Test-Path -LiteralPath $outDir)) {
        New-Item -ItemType Directory -Path $outDir -Force | Out-Null
    }
    $cont = if ($item.Container -in @("mkv", "mp4")) { [string]$item.Container } elseif ($prof.OutputContainer -in @("mkv", "mp4")) { [string]$prof.OutputContainer } else { "mp4" }
    $targetAudioCodec = if ($item.AudioCodec -in @("auto", "aac", "ac3", "mp3", "opus")) { [string]$item.AudioCodec } elseif ($prof.AudioCodec -in @("auto", "aac", "ac3", "mp3", "opus")) { [string]$prof.AudioCodec } else { "auto" }
    $targetAudioBitrate = if ($item.AudioBitrate -gt 0) { [int]$item.AudioBitrate } elseif ($item.AudioCodec -and $item.AudioCodec -ne "auto") { 0 } elseif ($prof.AudioBitrate -gt 0) { [int]$prof.AudioBitrate } else { 0 }
    $videoMode = if ($item.VideoMode) { [string]$item.VideoMode } else { "auto" }
    $exactFmt = if ($item.FormatId) { [string]$item.FormatId } else { "" }
    $targetH = if ($prof.TargetHeight -gt 0) { [int]$prof.TargetHeight } else { 0 }

    $activeProxy = ""
    if ($cfg.ProxyMode -eq "mihomo_sub" -and $script:mihomoSession -and $script:mihomoSession.ProxyUrl) {
        $activeProxy = [string]$script:mihomoSession.ProxyUrl
    } elseif ($cfg.ProxyMode -eq "local" -and $cfg.ProxyUrl) {
        $activeProxy = [string]$cfg.ProxyUrl
    }

    $argsList = New-Object System.Collections.Generic.List[string]
    $argsList.Add("--newline"); $argsList.Add("--progress"); $argsList.Add("--no-playlist")
    $argsList.Add("--remote-components"); $argsList.Add("ejs:github")
    $argsList.Add("--retries"); $argsList.Add("infinite")
    $argsList.Add("--fragment-retries"); $argsList.Add("infinite")
    $argsList.Add("--retry-sleep"); $argsList.Add("3")
    $argsList.Add("--socket-timeout"); $argsList.Add("30")
    $argsList.Add("--http-chunk-size"); $argsList.Add("10M")
    $argsList.Add("-N"); $argsList.Add([string][Math]::Max(1, [Math]::Min(16, [int]$cfg.Fragments)))
    if ($ffmpeg) { $argsList.Add("--ffmpeg-location"); $argsList.Add((Split-Path -Parent $ffmpeg)) }
    if ($activeProxy) { $argsList.Add("--proxy"); $argsList.Add($activeProxy) }
    if ($cfg.ProxyMode -ne "mihomo_sub") {
        if ($cfg.CookieMode -eq "file" -and $cfg.CookieFile -and (Test-Path -LiteralPath $cfg.CookieFile)) {
            $argsList.Add("--cookies"); $argsList.Add([string]$cfg.CookieFile)
        } elseif ($cfg.CookieMode -eq "browser" -and $cfg.CookieBrowser) {
            $argsList.Add("--cookies-from-browser"); $argsList.Add([string]$cfg.CookieBrowser)
        }
    }
    $argsList.Add("-f"); $argsList.Add((Build-YtDlpFormat $prof $exactFmt))
    $useTs = ($cont -eq "mp4" -and (Test-MovieTimescaleSupport $ffmpeg))
    if ($prof.AudioOnly) {
        $af = if ($prof.AudioFormat) { [string]$prof.AudioFormat } else { "mp3" }
        $argsList.Add("-x"); $argsList.Add("--audio-format"); $argsList.Add($af)
        $argsList.Add("--audio-quality"); $argsList.Add("0")
    } else {
        $argsList.Add("--merge-output-format"); $argsList.Add($cont)
        if ($useTs) { $argsList.Add("--postprocessor-args"); $argsList.Add("Merger:-movie_timescale 1000") }
    }
    if ($item.UseArchive) {
        $arch = if ($cfg.ArchiveFile) { [string]$cfg.ArchiveFile } else { $script:defaultArchivePath }
        $argsList.Add("--download-archive"); $argsList.Add($arch)
    }
    if ($item.SponsorBlock -eq "remove") { $argsList.Add("--sponsorblock-remove"); $argsList.Add("all") }
    elseif ($item.SponsorBlock -eq "mark") { $argsList.Add("--sponsorblock-mark"); $argsList.Add("all") }
    if ($item.SectionRange) {
        $sec = $item.SectionRange.Trim()
        if ($sec -notmatch '^\*') { $sec = "*$sec" }
        $argsList.Add("--download-sections"); $argsList.Add($sec)
        $argsList.Add("--force-keyframes-at-cuts")
    }
    if ($item.SplitChapters) { $argsList.Add("--split-chapters") }
    if ($item.EmbedSubs -and -not $prof.AudioOnly) {
        $langs = if ($cfg.SubLangs) { [string]$cfg.SubLangs } else { "ru,en" }
        $argsList.Add("--write-subs"); $argsList.Add("--write-auto-subs")
        $argsList.Add("--embed-subs"); $argsList.Add("--sub-langs"); $argsList.Add($langs)
    }
    if ($item.EmbedThumbnail -or $prof.AudioOnly) { $argsList.Add("--embed-thumbnail") }
    if ($item.EmbedMetadata -or $prof.AudioOnly) { $argsList.Add("--embed-metadata") }
    $extra = ("$($cfg.CustomArgs) $($prof.CustomArgs) $($item.CustomArgs)").Trim()
    foreach ($tok in (Split-CustomArgs $extra)) { $argsList.Add($tok) }

    $baseArgsArr = $argsList.ToArray()
    $metaProbeArgs = New-Object System.Collections.Generic.List[string]
    $metaProbeArgs.Add("--no-playlist"); $metaProbeArgs.Add("--dump-single-json"); $metaProbeArgs.Add("--skip-download")
    $metaProbeArgs.Add("--socket-timeout"); $metaProbeArgs.Add("15"); $metaProbeArgs.Add("--retries"); $metaProbeArgs.Add("1")
    if ($activeProxy) { $metaProbeArgs.Add("--proxy"); $metaProbeArgs.Add($activeProxy) }
    if ($cfg.ProxyMode -ne "mihomo_sub") {
        if ($cfg.CookieMode -eq "file" -and $cfg.CookieFile -and (Test-Path -LiteralPath $cfg.CookieFile)) {
            $metaProbeArgs.Add("--cookies"); $metaProbeArgs.Add([string]$cfg.CookieFile)
        } elseif ($cfg.CookieMode -eq "browser" -and $cfg.CookieBrowser) {
            $metaProbeArgs.Add("--cookies-from-browser"); $metaProbeArgs.Add([string]$cfg.CookieBrowser)
        }
    }
    $metaProbeArgs.Add("--"); $metaProbeArgs.Add([string]$item.Url)
    $metaProbeStr = ($metaProbeArgs | ForEach-Object { Build-QuoteArg $_ }) -join " "

    $item.Status = "running"; $item.Stage = "Метаданные..."; $item.Progress = 0
    $script:sync.QueueChanged = $true

    $convertPolicy = [string]$prof.ConvertPolicy
    $isAudioOnly = [bool]$prof.AudioOnly
    $maxBitrateKbps = [int]$prof.MaxBitrateKbps
    $cleanTitleOn = ($cfg.CleanTitle -ne $false)
    $subTplCfg = if ($null -ne $cfg.SubfolderTemplate) { [string]$cfg.SubfolderTemplate } else { "{channel}" }
    $fileTplCfg = if ($cfg.FilenameTemplate) { [string]$cfg.FilenameTemplate } else { "{date} - {title}" }
    $thumbDirCfg = $script:thumbCacheDir
    $resHint = if ($targetH -gt 0) { "${targetH}p" } else { "" }

    $rs = [runspacefactory]::CreateRunspace(); $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    [void]$ps.AddScript({
        param($ytExe, $ffExe, $fpExe, $baseArgs, $metaProbeStr, $baseOutDir, $item, $procMap, $syncObj, $cont, $targetAudioCodec, $targetAudioBitrate, $videoMode, $convertPolicy, $isAudioOnly, $targetH, $useTs, $maxBitrateKbps, $cleanTitleOn, $subTplCfg, $fileTplCfg, $activeProxy, $thumbDirCfg, $resHint)

        function Get-AudioArgsLocal([string]$tc, [int]$tb, [string]$sc, [int]$sb) {
            $t = if ($tc) { $tc.ToLower() } else { "auto" }
            $s = if ($sc) { $sc.ToLower() } else { "" }
            if ($t -eq "auto") { return @{ Args = @("-c:a", "copy"); Note = "копия ($s)"; Needs = $false } }
            $same = ($s -eq $t)
            $brOk = ($tb -le 0) -or ($sb -gt 0 -and [Math]::Abs($sb - $tb) -le 24)
            if ($same -and $brOk) { return @{ Args = @("-c:a", "copy"); Note = "копия $($t.ToUpper())"; Needs = $false } }
            $effBr = if ($tb -gt 0) { $tb } else { switch ($t) { "ac3" { 384 } "mp3" { 192 } "opus" { 128 } default { 192 } } }
            switch ($t) {
                "aac"  { return @{ Args = @("-c:a", "aac", "-profile:a", "aac_low", "-ac", "2", "-ar", "48000", "-b:a", "${effBr}k"); Note = "AAC ${effBr}k"; Needs = $true } }
                "ac3"  { return @{ Args = @("-c:a", "ac3", "-ac", "2", "-ar", "48000", "-b:a", "${effBr}k"); Note = "AC3 ${effBr}k"; Needs = $true } }
                "mp3"  { return @{ Args = @("-c:a", "libmp3lame", "-ac", "2", "-ar", "44100", "-b:a", "${effBr}k"); Note = "MP3 ${effBr}k"; Needs = $true } }
                "opus" { return @{ Args = @("-c:a", "libopus", "-b:a", "${effBr}k"); Note = "Opus ${effBr}k"; Needs = $true } }
                default { return @{ Args = @("-c:a", "copy"); Note = "копия ($s)"; Needs = $false } }
            }
        }

        function Run-FfmpegQuiet([string]$exe, [string[]]$ffArgs, $itemRef, $pMap) {
            $psi = New-Object System.Diagnostics.ProcessStartInfo
            $psi.FileName = $exe
            $psi.Arguments = ($ffArgs | ForEach-Object { if ($_ -match '[\s"]') { '"' + $_ + '"' } else { $_ } }) -join " "
            $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
            $psi.RedirectStandardError = $true
            $p = New-Object System.Diagnostics.Process; $p.StartInfo = $psi
            [void]$p.Start()
            $pMap[$itemRef.Id] = $p
            $err = $p.StandardError.ReadToEnd()
            $p.WaitForExit()
            $pMap.Remove($itemRef.Id)
            return @{ Code = $p.ExitCode; Err = $err }
        }

        function Clean-LocalTitle([string]$raw, [bool]$forFile) {
            if (-not $raw) { if ($forFile) { return "video" } else { return "" } }
            $s = [regex]::Replace($raw, 'https?://\S+|www\.\S+', ' ')
            $s = [regex]::Replace($s, '[\u200B-\u200D\uFEFF]', '')
            $s = [regex]::Replace($s, '(?<!\w)#[\p{L}\p{N}_-]+', ' ')
            $s = [regex]::Replace($s, '[^\p{L}\p{N}\s.,!?:;\-\u2013\u2014()"''\u00AB\u00BB]', ' ')
            if ($forFile) { $s = $s.Replace(':', ' -'); $s = [regex]::Replace($s, '[\\/*?"<>|]', ' ') }
            $s = [regex]::Replace($s, '\s+', ' ').Trim()
            $s = [regex]::Replace($s, '\s+([.,!?;:])', '$1')
            if ($forFile) {
                $s = $s.Trim(' ', '.', '-', '_', ',', ';', ':')
                if ($s.Length -gt 140) { $s = $s.Substring(0, 140).Trim(' ', '.', '-', '_') }
                if (-not $s) { $s = "video" }
            }
            return $s
        }
        function Sanitize-LocalSeg([string]$raw) {
            if (-not $raw) { return "" }
            $s = Clean-LocalTitle $raw $true
            $s = [regex]::Replace($s, '[\\/:*?"<>|]', ' ')
            $s = [regex]::Replace($s, '\s+', ' ').Trim(' ', '.', '-')
            if ($s.Length -gt 80) { $s = $s.Substring(0, 80).Trim(' ', '.', '-') }
            if ($s -eq "video") { return "" }
            return $s
        }
        function Format-LocalDate([string]$raw) {
            if ($raw -match '^(\d{4})(\d{2})(\d{2})$') { return "$($Matches[1]).$($Matches[2]).$($Matches[3])" }
            if ($raw -match '^(\d{4})-(\d{2})-(\d{2})') { return "$($Matches[1]).$($Matches[2]).$($Matches[3])" }
            return ""
        }
        function Quote-LocalArg([string]$a) {
            if ($a -match '[\s"]') { return '"' + ($a -replace '"', '\"') + '"' }
            return $a
        }
        function Fetch-LocalThumb([string]$url, [string]$pxUrl, [string]$cacheDir) {
            if (-not $url -or $url -notmatch '^https?://') { return "" }
            try {
                if (-not (Test-Path -LiteralPath $cacheDir)) { New-Item -ItemType Directory -Path $cacheDir -Force | Out-Null }
                $sha = [System.Security.Cryptography.SHA256]::Create()
                $h = ([System.BitConverter]::ToString($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($url)))).Replace("-", "").Substring(0, 24).ToLower()
                $dst = Join-Path $cacheDir "$h.jpg"
                if ((Test-Path -LiteralPath $dst) -and (Get-Item -LiteralPath $dst).Length -gt 512) { return $dst }
                foreach ($p in @($pxUrl, "")) {
                    try {
                        $rq = [System.Net.HttpWebRequest]::Create($url)
                        $rq.Timeout = 10000; $rq.UserAgent = "Mozilla/5.0"
                        $rq.Proxy = if ($p) { New-Object System.Net.WebProxy($p) } else { $null }
                        $rp = $rq.GetResponse()
                        try {
                            $st = $rp.GetResponseStream()
                            $fs = [System.IO.File]::Create($dst)
                            try { $st.CopyTo($fs) } finally { $fs.Dispose() }
                        } finally { $rp.Dispose() }
                        if ((Test-Path -LiteralPath $dst) -and (Get-Item -LiteralPath $dst).Length -gt 512) { return $dst }
                    } catch {}
                }
            } catch {}
            return ""
        }

        function Format-LocalCodec([string]$c) {
            if (-not $c -or $c -eq "none" -or $c -eq "unknown") { return "" }
            $low = $c.ToLower()
            if ($low.StartsWith("av01") -or $low.StartsWith("av1")) { return "AV1" }
            if ($low.StartsWith("vp09") -or $low.StartsWith("vp9")) { return "VP9" }
            if ($low.StartsWith("vp08") -or $low.StartsWith("vp8")) { return "VP8" }
            if ($low.StartsWith("avc1") -or $low.StartsWith("h264")) { return "H.264" }
            if ($low.StartsWith("hev1") -or $low.StartsWith("hvc1") -or $low.StartsWith("hevc") -or $low.StartsWith("h265")) { return "H.265" }
            if ($low.StartsWith("mp4a") -or $low -eq "aac") { return "AAC" }
            if ($low.StartsWith("opus")) { return "Opus" }
            if ($low.StartsWith("ec-3") -or $low.StartsWith("eac3")) { return "EAC3" }
            if ($low.StartsWith("ac-3") -or $low.StartsWith("ac3")) { return "AC3" }
            if ($low.StartsWith("mp3") -or $low.StartsWith("libmp3")) { return "MP3" }
            return ($c.Split('.')[0]).ToUpper()
        }
        function Format-LocalKbps([double]$kbps) {
            if ($kbps -le 1) { return "" }
            if ($kbps -ge 1000) { return ("{0:0.0} Мбит/с" -f ($kbps / 1000.0)) }
            return ("{0:0} кбит/с" -f $kbps)
        }
        function Extract-LocalDirectName([string]$rawUrl) {
            if (-not $rawUrl -or ($rawUrl -notmatch '^https?://')) { return "" }
            try {
                $u = [System.Uri]$rawUrl
                $seg = [System.IO.Path]::GetFileName([System.Uri]::UnescapeDataString($u.AbsolutePath))
                if ($seg -and ($seg -match '\.(mp4|mkv|webm|avi|mov|m4v|flv|ts|m3u8|mp3|m4a|opus|ogg|wav|flac)$')) {
                    return ([regex]::Replace([System.IO.Path]::GetFileNameWithoutExtension($seg), '[\\/:*?"<>|]', ' ')).Trim(' ', '.', '-')
                }
            } catch {}
            return ""
        }
        try {
            $directStem = Extract-LocalDirectName ([string]$item.Url)
            if ($directStem -and (-not $item.RawTitle -or [string]$item.RawTitle -match '^https?://')) {
                $item.RawTitle = $directStem
                $item.Title = $directStem
            }
            $contUp = if ($cont) { $cont.ToUpper() } else { "MP4" }
            $resLbl = if ($targetH -gt 0) { "${targetH}p" } else { "исх." }
            $acLbl = if ($targetAudioCodec -and $targetAudioCodec -ne "auto") { " · $($targetAudioCodec.ToUpper())$(if ($targetAudioBitrate -gt 0) { " ${targetAudioBitrate}к" } else { "" })" } else { "" }
            $item.ConvertInfo = if ($isAudioOnly) {
                "Конвертация → аудио $contUp$acLbl"
            } elseif ($videoMode -eq "reencode_video" -or $convertPolicy -eq "always") {
                "Конвертация → $contUp H.264 $resLbl$acLbl"
            } elseif ($videoMode -eq "copy_video_reencode_audio" -or ($targetAudioCodec -and $targetAudioCodec -ne "auto")) {
                "Видео копия → $contUp$acLbl"
            } elseif ($convertPolicy -eq "if_needed") {
                "Если нужно → $contUp H.264 $resLbl"
            } else {
                "Без конвертации (копия) · $contUp"
            }
            # Auto-probe metadata if missing (ensures auto-mode gets thumbnail, clean title, channel, date & stream info)
            if ((-not $item.MetaLoaded) -or (-not $item.ThumbPath) -or (-not $item.MediaInfo)) {
                try {
                    $mPsi = New-Object System.Diagnostics.ProcessStartInfo
                    $mPsi.FileName = $ytExe; $mPsi.Arguments = $metaProbeStr
                    $mPsi.UseShellExecute = $false; $mPsi.RedirectStandardOutput = $true; $mPsi.RedirectStandardError = $true
                    $mPsi.CreateNoWindow = $true; $mPsi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
                    $mPr = New-Object System.Diagnostics.Process; $mPr.StartInfo = $mPsi
                    [void]$mPr.Start()
                    $mRaw = $mPr.StandardOutput.ReadToEnd()
                    $mPr.WaitForExit()
                    if ($mRaw -and $mRaw.Trim().Length -gt 2) {
                        $mObj = $mRaw | ConvertFrom-Json
                        if ($mObj.title -and (-not $directStem -or [string]$mObj.title -notmatch '^https?://')) { $item.RawTitle = [string]$mObj.title }
                        if ($mObj.channel) { $item.Channel = [string]$mObj.channel }
                        if ($mObj.uploader) { $item.Uploader = [string]$mObj.uploader }
                        if ($mObj.upload_date) { $item.UploadDate = [string]$mObj.upload_date }
                        if ($mObj.id) { $item.VideoId = [string]$mObj.id }
                        if ($mObj.thumbnail) { $item.ThumbUrl = [string]$mObj.thumbnail }
                        $mParts = New-Object System.Collections.Generic.List[string]
                        if ($mObj.height -and [int]$mObj.height -gt 0) { $mParts.Add("$($mObj.height)p") }
                        if ($mObj.fps -and [double]$mObj.fps -gt 0) { $mParts.Add("$([Math]::Round([double]$mObj.fps))fps") }
                        $vcName = Format-LocalCodec ([string]$mObj.vcodec)
                        $vbVal = if ($mObj.vbr) { [double]$mObj.vbr } elseif ($mObj.tbr) { [double]$mObj.tbr } else { 0 }
                        $vbStr = Format-LocalKbps $vbVal
                        if ($vcName -and $vbStr) { $mParts.Add("$vcName $vbStr") } elseif ($vcName) { $mParts.Add($vcName) } elseif ($vbStr) { $mParts.Add($vbStr) }
                        $acName = Format-LocalCodec ([string]$mObj.acodec)
                        $abStr = if ($mObj.abr) { Format-LocalKbps ([double]$mObj.abr) } else { "" }
                        if ($acName -and $abStr) { $mParts.Add("$acName $abStr") } elseif ($acName) { $mParts.Add($acName) } elseif ($abStr) { $mParts.Add($abStr) }
                        if ($mParts.Count -gt 0) { $item.MediaInfo = ($mParts -join " · ") }
                        $item.MetaLoaded = $true
                    }
                } catch {}
            }
            if ($item.RawTitle) {
                $item.Title = if ($cleanTitleOn -and -not $directStem) { Clean-LocalTitle ([string]$item.RawTitle) $false } else { [string]$item.RawTitle }
            }
            if ($item.ThumbUrl -and -not $item.ThumbPath) {
                $item.ThumbPath = Fetch-LocalThumb ([string]$item.ThumbUrl) $activeProxy $thumbDirCfg
            }
            $syncObj.QueueChanged = $true

            # Resolve subfolder & filename templates
            $finalOutDir = $baseOutDir
            $dateStr = Format-LocalDate ([string]$item.UploadDate)
            $yearStr = if ($dateStr.Length -ge 4) { $dateStr.Substring(0, 4) } else { "" }
            $chVal = if ($item.Channel) { [string]$item.Channel } else { [string]$item.Uploader }
            $upVal = if ($item.Uploader) { [string]$item.Uploader } else { $chVal }
            $hasRealTitle = ($item.RawTitle -and ([string]$item.RawTitle -notmatch '^https?://'))
            $titleForFile = if ($directStem) {
                $directStem
            } elseif ($hasRealTitle) {
                if ($cleanTitleOn) { Clean-LocalTitle ([string]$item.RawTitle) $true } else { [regex]::Replace([string]$item.RawTitle, '[\\/:*?"<>|]', '_').Trim() }
            } else { "" }
            $tokMap = @{
                channel  = Sanitize-LocalSeg $chVal
                uploader = Sanitize-LocalSeg $upVal
                date     = $dateStr
                year     = $yearStr
                title    = if ($titleForFile) { $titleForFile } else { "%(title).120s" }
                playlist = Sanitize-LocalSeg ([string]$item.Playlist)
                index    = ""
                id       = [string]$item.VideoId
                res      = $resHint
            }
            if ($subTplCfg -and $subTplCfg.Trim()) {
                foreach ($seg in ($subTplCfg.Trim() -split '[\\/]+')) {
                    $exp = $seg
                    foreach ($k in $tokMap.Keys) { if ($k -ne "title") { $exp = $exp.Replace("{$k}", [string]$tokMap[$k]) } }
                    $cs = Sanitize-LocalSeg $exp
                    if ($cs) { $finalOutDir = Join-Path $finalOutDir $cs }
                }
            }
            if (-not (Test-Path -LiteralPath $finalOutDir)) { New-Item -ItemType Directory -Path $finalOutDir -Force | Out-Null }
            $fTpl = if ($fileTplCfg) { $fileTplCfg } else { "{date} - {title}" }
            $fName = $fTpl
            foreach ($k in $tokMap.Keys) { $fName = $fName.Replace("{$k}", [string]$tokMap[$k]) }
            $fName = [regex]::Replace($fName, '^\s*[-_.\u2013\u2014]+\s*|\s*[-_.\u2013\u2014]+\s*$', '')
            $fName = [regex]::Replace($fName, '\s+-\s+-\s+', ' - ')
            $fName = [regex]::Replace($fName, '[\\/:*?"<>|]', ' ')
            $fName = [regex]::Replace($fName, '\s+', ' ').Trim(' ', '.', '-')
            if (-not $fName) { $fName = if ($titleForFile) { $titleForFile } else { "%(title).120s" } }
            $outTpl = Join-Path $finalOutDir "$fName.%(ext)s"

            $fullArgs = New-Object System.Collections.Generic.List[string]
            foreach ($ba in $baseArgs) { $fullArgs.Add([string]$ba) }
            $fullArgs.Add("-o"); $fullArgs.Add($outTpl)
            $fullArgs.Add("--"); $fullArgs.Add([string]$item.Url)
            $argString = ($fullArgs | ForEach-Object { Quote-LocalArg $_ }) -join " "

            $item.Stage = "Запуск..."
            $syncObj.QueueChanged = $true

            $psi = New-Object System.Diagnostics.ProcessStartInfo
            $psi.FileName = $ytExe; $psi.Arguments = $argString
            $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
            $psi.CreateNoWindow = $true
            $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
            $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8
            $proc = New-Object System.Diagnostics.Process; $proc.StartInfo = $psi
            [void]$proc.Start()
            $procMap[$item.Id] = $proc

            $lastErr = ""
            $finalPath = ""
            while (-not $proc.StandardOutput.EndOfStream) {
                $ln = $proc.StandardOutput.ReadLine()
                if (-not $ln) { continue }
                if ($ln -match '\[download\]\s+(\d+(?:\.\d+)?)%') {
                    $pct = 0.0
                    [void][double]::TryParse($Matches[1], [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$pct)
                    $item.Progress = [int][Math]::Min(95, [Math]::Round($pct * 0.95))
                    $item.Stage = "Загрузка"
                    $spd = ""; $eta = ""
                    if ($ln -match 'at\s+(\S+/s)') { $spd = $Matches[1] }
                    if ($ln -match 'ETA\s+(\S+)') { $eta = "ETA " + $Matches[1] }
                    $item.Speed = ($spd + " " + $eta).Trim()
                    $syncObj.QueueChanged = $true
                } elseif ($ln -match '\[Merger\] Merging formats into "(.+)"') {
                    $finalPath = $Matches[1].Trim()
                    $item.Stage = "Сборка"; $item.Progress = 96; $syncObj.QueueChanged = $true
                } elseif ($ln -match '\[Merger\]|\[ExtractAudio\]|\[EmbedSubtitle\]|\[EmbedThumbnail\]|\[Metadata\]') {
                    $item.Stage = "Сборка"; $item.Progress = 96; $syncObj.QueueChanged = $true
                } elseif ($ln -match 'already been recorded in the archive') {
                    $item.Stage = "В архиве"; $item.Progress = 100; $syncObj.QueueChanged = $true
                } elseif ($ln -match 'Destination:\s*(.+)$') {
                    $cand = $Matches[1].Trim()
                    if (-not $finalPath) { $finalPath = $cand }
                    if (-not $item.RawTitle) {
                        $bn = [System.IO.Path]::GetFileNameWithoutExtension($cand)
                        $item.Title = if ($cleanTitleOn) { Clean-LocalTitle $bn $false } else { $bn }
                    }
                    $syncObj.QueueChanged = $true
                } else {
                    $lastErr = $ln
                }
            }
            $errText = $proc.StandardError.ReadToEnd()
            $proc.WaitForExit()
            $procMap.Remove($item.Id)
            if ($item.Status -eq "cancelled") { return }

            if ($proc.ExitCode -ne 0) {
                $item.Status = "error"; $item.Stage = "Ошибка"
                $msg = if ($errText) { ($errText -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -Last 1) } else { $lastErr }
                $item.Speed = if ($msg) { $msg.Substring(0, [Math]::Min(70, $msg.Length)) } else { "Код $($proc.ExitCode)" }
                $syncObj.QueueChanged = $true
                return
            }

            # Post-download 3-mode audio/video encoding if needed
            if (-not $isAudioOnly -and $ffExe -and $finalPath -and (Test-Path -LiteralPath $finalPath)) {
                $vCodec = ""; $vH = 0; $vFps = 0.0; $aCodec = ""; $aBr = 0
                if ($fpExe -and (Test-Path -LiteralPath $fpExe)) {
                    try {
                        $vp = (& $fpExe -v error -select_streams v:0 -show_entries stream=codec_name,height,avg_frame_rate -of default=noprint_wrappers=1 -- $finalPath 2>$null)
                        foreach ($l in $vp) {
                            if ($l -match '^codec_name=(.+)$') { $vCodec = $Matches[1].Trim().ToLower() }
                            elseif ($l -match '^height=(\d+)$') { $vH = [int]$Matches[1] }
                            elseif ($l -match '^avg_frame_rate=(\d+)/(\d+)$') { if ([double]$Matches[2] -gt 0) { $vFps = [double]$Matches[1] / [double]$Matches[2] } }
                        }
                        $ap = (& $fpExe -v error -select_streams a:0 -show_entries stream=codec_name,bit_rate -of default=noprint_wrappers=1 -- $finalPath 2>$null)
                        foreach ($l in $ap) {
                            if ($l -match '^codec_name=(.+)$') { $aCodec = $Matches[1].Trim().ToLower() }
                            elseif ($l -match '^bit_rate=(\d+)$') { $bps = [double]$Matches[1]; if ($bps -ge 16000) { $aBr = [int][Math]::Round($bps / 1000.0) } }
                        }
                    } catch {}
                }

                $needVideoEncode = $false
                if ($videoMode -eq "reencode_video") {
                    $needVideoEncode = $true
                } elseif ($videoMode -eq "copy_all" -or $videoMode -eq "copy_video_reencode_audio") {
                    $needVideoEncode = $false
                } else {
                    # auto by profile policy
                    if ($convertPolicy -eq "always") { $needVideoEncode = $true }
                    elseif ($convertPolicy -eq "if_needed") {
                        $hOk = ($targetH -le 0) -or ($vH -le $targetH)
                        $fpsOk = ($vFps -le 0) -or ($vFps -le 30.5)
                        if ($vCodec -and ($vCodec -ne "h264" -or -not $hOk -or -not $fpsOk)) { $needVideoEncode = $true }
                    }
                }

                $aSpec = Get-AudioArgsLocal $targetAudioCodec $targetAudioBitrate $aCodec $aBr
                $needAudioEncode = ($videoMode -ne "copy_all" -and $aSpec.Needs)

                if ($needVideoEncode) {
                    $item.Stage = "Кодировка видео"; $item.Progress = 97
                    $item.Speed = "H.264 30fps + $($aSpec.Note)"
                    $syncObj.QueueChanged = $true
                    $ext = [System.IO.Path]::GetExtension($finalPath)
                    $tmpOut = [System.IO.Path]::Combine((Split-Path -Parent $finalPath), ([System.IO.Path]::GetFileNameWithoutExtension($finalPath) + "_convtmp." + $cont))
                    $vArgs = @("-y", "-hide_banner", "-loglevel", "error", "-i", $finalPath, "-map", "0:v:0?", "-map", "0:a:0?", "-map", "0:s?")
                    if ($targetH -gt 0 -and $vH -gt $targetH) { $vArgs += @("-vf", "scale=-2:${targetH}") }
                    $vArgs += @("-c:v", "libx264", "-preset", "veryfast", "-profile:v", "high", "-level:v", "4.0", "-pix_fmt", "yuv420p", "-r", "30")
                    if ($maxBitrateKbps -gt 0) { $vArgs += @("-maxrate", "${maxBitrateKbps}k", "-bufsize", "$($maxBitrateKbps * 2)k") }
                    else { $vArgs += @("-crf", "22") }
                    if ($targetAudioCodec -eq "auto" -and $aCodec -ne "aac") {
                        $vArgs += @("-c:a", "aac", "-profile:a", "aac_low", "-ac", "2", "-ar", "48000", "-b:a", "192k")
                    } else {
                        $vArgs += $aSpec.Args
                    }
                    $vArgs += @("-c:s", "copy")
                    if ($cont -eq "mp4") {
                        if ($useTs) { $vArgs += @("-movie_timescale", "1000") }
                        $vArgs += @("-movflags", "+faststart")
                    }
                    $vArgs += @($tmpOut)
                    $r = Run-FfmpegQuiet $ffExe $vArgs $item $procMap
                    if ($item.Status -eq "cancelled") { return }
                    if ($r.Code -eq 0 -and (Test-Path -LiteralPath $tmpOut) -and (Get-Item -LiteralPath $tmpOut).Length -gt 0) {
                        $destFinal = [System.IO.Path]::Combine((Split-Path -Parent $finalPath), ([System.IO.Path]::GetFileNameWithoutExtension($finalPath) + "." + $cont))
                        if ($destFinal -ne $finalPath) { Remove-Item -LiteralPath $finalPath -Force -ErrorAction SilentlyContinue }
                        Move-Item -LiteralPath $tmpOut -Destination $destFinal -Force
                        $item.Speed = "Готово (H.264 + $($aSpec.Note))"
                    } else {
                        if (Test-Path -LiteralPath $tmpOut) { Remove-Item -LiteralPath $tmpOut -Force -ErrorAction SilentlyContinue }
                        $item.Speed = "Сохранен оригинал (ошибка ffmpeg)"
                    }
                } elseif ($needAudioEncode) {
                    $item.Stage = "Аудио (видео копия)"; $item.Progress = 97
                    $item.Speed = "Видео без потерь -> $($aSpec.Note)"
                    $syncObj.QueueChanged = $true
                    $ext = [System.IO.Path]::GetExtension($finalPath)
                    $tmpOut = [System.IO.Path]::Combine((Split-Path -Parent $finalPath), ([System.IO.Path]::GetFileNameWithoutExtension($finalPath) + "_audtmp" + $ext))
                    $aArgsList = @("-y", "-hide_banner", "-loglevel", "error", "-i", $finalPath, "-map", "0:v:0?", "-map", "0:a:0?", "-map", "0:s?", "-c:v", "copy")
                    $aArgsList += $aSpec.Args
                    $aArgsList += @("-c:s", "copy")
                    if ($cont -eq "mp4" -or $ext.ToLower() -eq ".mp4") {
                        if ($useTs) { $aArgsList += @("-movie_timescale", "1000") }
                        $aArgsList += @("-movflags", "+faststart")
                    }
                    $aArgsList += @($tmpOut)
                    $r = Run-FfmpegQuiet $ffExe $aArgsList $item $procMap
                    if ($item.Status -eq "cancelled") { return }
                    if ($r.Code -eq 0 -and (Test-Path -LiteralPath $tmpOut) -and (Get-Item -LiteralPath $tmpOut).Length -gt 0) {
                        Move-Item -LiteralPath $tmpOut -Destination $finalPath -Force
                        $item.Speed = "Видео копия + $($aSpec.Note)"
                    } else {
                        if (Test-Path -LiteralPath $tmpOut) { Remove-Item -LiteralPath $tmpOut -Force -ErrorAction SilentlyContinue }
                        $item.Speed = "Сохранен оригинал (ошибка аудио)"
                    }
                }
            }

            $item.Status = "done"; $item.Progress = 100
            if ($item.Stage -ne "В архиве") { $item.Stage = "Готово" }
            if ($item.Speed -match 'ETA|/s') { $item.Speed = "" }
        } catch {
            $item.Status = "error"; $item.Stage = "Ошибка"; $item.Speed = $_.Exception.Message
        }
        $syncObj.QueueChanged = $true
    }).AddArgument($ytDlp).AddArgument($ffmpeg).AddArgument($ffprobe).AddArgument($baseArgsArr).AddArgument($metaProbeStr).AddArgument($outDir).AddArgument($item).AddArgument($script:jobProcs).AddArgument($script:sync).AddArgument($cont).AddArgument($targetAudioCodec).AddArgument($targetAudioBitrate).AddArgument($videoMode).AddArgument($convertPolicy).AddArgument($isAudioOnly).AddArgument($targetH).AddArgument($useTs).AddArgument($maxBitrateKbps).AddArgument($cleanTitleOn).AddArgument($subTplCfg).AddArgument($fileTplCfg).AddArgument($activeProxy).AddArgument($thumbDirCfg).AddArgument($resHint)
    [void]$ps.BeginInvoke()
}

# ================= MODERN LIGHT WPF XAML UI (v2.13) =================
$xamlString = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Качаем 2.13"
        Width="1220" Height="780" MinWidth="980" MinHeight="640"
        WindowStartupLocation="CenterScreen"
        Background="#F4F6FA"
        FontFamily="Segoe UI" FontSize="13"
        UseLayoutRounding="True" TextOptions.TextFormattingMode="Display">
  <Window.Resources>
    <Style x:Key="CardBorder" TargetType="Border">
      <Setter Property="Background" Value="#FFFFFF"/>
      <Setter Property="BorderBrush" Value="#E2E8F0"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="CornerRadius" Value="10"/>
      <Setter Property="Padding" Value="18"/>
    </Style>
    <Style x:Key="NavBtn" TargetType="Button">
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Foreground" Value="#475569"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Padding" Value="14,10"/>
      <Setter Property="HorizontalContentAlignment" Value="Left"/>
      <Setter Property="FontSize" Value="13.5"/>
      <Setter Property="FontWeight" Value="Medium"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="8" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Left" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="bd" Property="Background" Value="#F1F5F9"/>
                <Setter Property="Foreground" Value="#0F172A"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="PrimaryBtn" TargetType="Button">
      <Setter Property="Background" Value="#2563EB"/>
      <Setter Property="Foreground" Value="#FFFFFF"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Padding" Value="14,8"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="7" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="bd" Property="Background" Value="#1D4ED8"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter TargetName="bd" Property="Background" Value="#94A3B8"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="SecondaryBtn" TargetType="Button">
      <Setter Property="Background" Value="#FFFFFF"/>
      <Setter Property="Foreground" Value="#0F172A"/>
      <Setter Property="BorderBrush" Value="#CBD5E1"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="Padding" Value="12,8"/>
      <Setter Property="FontWeight" Value="Medium"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="7" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="bd" Property="Background" Value="#F1F5F9"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter Property="Foreground" Value="#94A3B8"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="InputBox" TargetType="TextBox">
      <Setter Property="Background" Value="#FFFFFF"/>
      <Setter Property="Foreground" Value="#0F172A"/>
      <Setter Property="BorderBrush" Value="#CBD5E1"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="Padding" Value="9,6"/>
      <Setter Property="VerticalContentAlignment" Value="Center"/>
    </Style>
    <Style x:Key="FieldLabel" TargetType="TextBlock">
      <Setter Property="Foreground" Value="#64748B"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="Margin" Value="0,0,0,4"/>
    </Style>
  </Window.Resources>

  <Grid>
    <Grid.ColumnDefinitions>
      <ColumnDefinition Width="242"/>
      <ColumnDefinition Width="*"/>
    </Grid.ColumnDefinitions>

    <Border Grid.Column="0" Background="#FFFFFF" BorderBrush="#E2E8F0" BorderThickness="0,0,1,0">
      <DockPanel Margin="14,18">
        <StackPanel DockPanel.Dock="Top" Margin="10,0,10,18">
          <TextBlock Text="Качаем" FontSize="18" FontWeight="Bold" Foreground="#0F172A"/>
          <TextBlock Text="Windows 2.13 · CLI v3.39 · APK 1.11" FontSize="11.5" Foreground="#64748B" Margin="0,2,0,0"/>
        </StackPanel>

        <Border DockPanel.Dock="Bottom" BorderBrush="#E2E8F0" BorderThickness="0,1,0,0" Padding="8,12,8,0">
          <StackPanel>
            <TextBlock x:Name="SideMihomoSummary" Text="Mihomo: выкл." FontSize="11.5" Foreground="#2563EB" FontWeight="SemiBold" TextWrapping="Wrap" Margin="0,0,0,6"/>
            <TextBlock x:Name="SideToolSummary" Text="yt-dlp: проверка..." FontSize="11.5" Foreground="#64748B" TextWrapping="Wrap"/>
            <Button x:Name="BtnOpenFolderSide" Content="Открыть папку" Style="{StaticResource SecondaryBtn}" Margin="0,10,0,0"/>
          </StackPanel>
        </Border>

        <StackPanel>
          <Button x:Name="NavQueue" Content="Загрузка и пакет" Style="{StaticResource NavBtn}" Margin="0,0,0,4"/>
          <Button x:Name="NavProfiles" Content="Профили и аудио" Style="{StaticResource NavBtn}" Margin="0,0,0,4"/>
          <Button x:Name="NavSettings" Content="Настройки и Mihomo" Style="{StaticResource NavBtn}" Margin="0,0,0,4"/>
          <Button x:Name="NavComponents" Content="Компоненты и обновления" Style="{StaticResource NavBtn}" Margin="0,0,0,4"/>
          <Button x:Name="NavDiag" Content="Диагностика и железо" Style="{StaticResource NavBtn}" Margin="0,0,0,4"/>
          <Button x:Name="NavTools" Content="Инструменты ТВ" Style="{StaticResource NavBtn}" Margin="0,0,0,4"/>
        </StackPanel>
      </DockPanel>
    </Border>

    <Grid Grid.Column="1">
      <Grid.RowDefinitions>
        <RowDefinition Height="58"/>
        <RowDefinition Height="*"/>
        <RowDefinition Height="34"/>
      </Grid.RowDefinitions>

      <Border Grid.Row="0" Background="#FFFFFF" BorderBrush="#E2E8F0" BorderThickness="0,0,0,1" Padding="24,0">
        <DockPanel>
          <TextBlock x:Name="HeaderTitle" Text="Загрузка и пакет" FontSize="17" FontWeight="SemiBold" Foreground="#0F172A" VerticalAlignment="Center"/>
          <TextBlock x:Name="HeaderMeta" DockPanel.Dock="Right" Text="Профиль: —" FontSize="12.5" Foreground="#64748B" VerticalAlignment="Center" HorizontalAlignment="Right"/>
        </DockPanel>
      </Border>

      <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto" Padding="22,18">
        <Grid MaxWidth="1020" HorizontalAlignment="Stretch">

          <!-- PAGE 1: QUEUE + BATCH STAGING + STREAM PICKER -->
          <StackPanel x:Name="PageQueue" Visibility="Visible">
            <Border Style="{StaticResource CardBorder}" Margin="0,0,0,14">
              <StackPanel>
                <TextBlock Text="Добавить видео или несколько ссылок (по одной на строку)" FontSize="14.5" FontWeight="SemiBold" Foreground="#0F172A" Margin="0,0,0,8"/>
                <Grid Margin="0,0,0,10">
                  <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                  </Grid.ColumnDefinitions>
                  <TextBox x:Name="TxtUrl" Style="{StaticResource InputBox}" Grid.Column="0" Margin="0,0,10,0" AcceptsReturn="True" TextWrapping="Wrap" MinHeight="52" MaxHeight="110" VerticalScrollBarVisibility="Auto" VerticalContentAlignment="Top"/>
                  <StackPanel Grid.Column="1" VerticalAlignment="Top">
                    <StackPanel Orientation="Horizontal" Margin="0,0,0,6">
                      <Button x:Name="BtnProbe" Content="Проверить" Style="{StaticResource SecondaryBtn}" Margin="0,0,6,0"/>
                      <Button x:Name="BtnStreams" Content="Потоки (L)" Style="{StaticResource SecondaryBtn}"/>
                    </StackPanel>
                    <StackPanel Orientation="Horizontal">
                      <Button x:Name="BtnStage" Content="В подготовку" Style="{StaticResource SecondaryBtn}" Margin="0,0,6,0"/>
                      <Button x:Name="BtnAddQueue" Content="Скачать сразу" Style="{StaticResource PrimaryBtn}"/>
                    </StackPanel>
                  </StackPanel>
                </Grid>

                <Grid Margin="0,0,0,10">
                  <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="1.6*"/><ColumnDefinition Width="10"/>
                    <ColumnDefinition Width="*"/><ColumnDefinition Width="10"/>
                    <ColumnDefinition Width="*"/><ColumnDefinition Width="10"/>
                    <ColumnDefinition Width="*"/>
                  </Grid.ColumnDefinitions>
                  <StackPanel Grid.Column="0">
                    <TextBlock Text="Профиль по умолчанию" Style="{StaticResource FieldLabel}"/>
                    <ComboBox x:Name="CmbQueueProfile" Padding="8,5" Background="#FFFFFF" BorderBrush="#CBD5E1"/>
                  </StackPanel>
                  <StackPanel Grid.Column="2">
                    <TextBlock Text="Поток (itag, пусто = авто)" Style="{StaticResource FieldLabel}"/>
                    <TextBox x:Name="TxtSelectedFmt" Style="{StaticResource InputBox}" FontFamily="Consolas" FontSize="12"/>
                  </StackPanel>
                  <StackPanel Grid.Column="4">
                    <TextBlock Text="Отрезок (00:01:00-00:05:30)" Style="{StaticResource FieldLabel}"/>
                    <TextBox x:Name="TxtSection" Style="{StaticResource InputBox}"/>
                  </StackPanel>
                  <StackPanel Grid.Column="6">
                    <TextBlock Text="SponsorBlock" Style="{StaticResource FieldLabel}"/>
                    <ComboBox x:Name="CmbQueueSponsor" Padding="8,5" Background="#FFFFFF" BorderBrush="#CBD5E1">
                      <ComboBoxItem Content="По умолчанию" Tag=""/>
                      <ComboBoxItem Content="Выключено" Tag="off"/>
                      <ComboBoxItem Content="Вырезать рекламу" Tag="remove"/>
                      <ComboBoxItem Content="Отметить главами" Tag="mark"/>
                    </ComboBox>
                  </StackPanel>
                </Grid>

                <WrapPanel Margin="0,0,0,6">
                  <CheckBox x:Name="ChkChapters" Content="Разбить по главам" Margin="0,0,16,4" Foreground="#334155"/>
                  <CheckBox x:Name="ChkArchive" Content="Архив скачанных" Margin="0,0,16,4" Foreground="#334155"/>
                  <CheckBox x:Name="ChkSubs" Content="Субтитры" Margin="0,0,16,4" Foreground="#334155"/>
                  <CheckBox x:Name="ChkThumb" Content="Обложка" Margin="0,0,16,4" Foreground="#334155"/>
                  <CheckBox x:Name="ChkMeta" Content="Метаданные" IsChecked="True" Margin="0,0,16,4" Foreground="#334155"/>
                </WrapPanel>
                <TextBox x:Name="TxtTaskArgs" Style="{StaticResource InputBox}" FontFamily="Consolas" FontSize="11.5" ToolTip="Доп. флаги yt-dlp для этой задачи"/>

                <!-- Playlist / Info Probe Panel -->
                <Border x:Name="ProbePanel" Visibility="Collapsed" Margin="0,12,0,0" Padding="12" Background="#F8FAFC" BorderBrush="#E2E8F0" BorderThickness="1" CornerRadius="8">
                  <StackPanel>
                    <DockPanel Margin="0,0,0,6">
                      <TextBlock x:Name="TxtProbeTitle" FontWeight="SemiBold" Foreground="#0F172A" VerticalAlignment="Center" TextWrapping="Wrap"/>
                      <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
                        <Button x:Name="BtnStagePlaylist" Content="В подготовку" Style="{StaticResource SecondaryBtn}" Visibility="Collapsed" Margin="0,0,6,0"/>
                        <Button x:Name="BtnAddPlaylist" Content="Скачать выбранные" Style="{StaticResource PrimaryBtn}" Visibility="Collapsed"/>
                      </StackPanel>
                    </DockPanel>
                    <TextBlock x:Name="TxtProbeMeta" Foreground="#64748B" FontSize="12" Margin="0,0,0,6"/>
                    <ListBox x:Name="LstPlaylist" MaxHeight="170" BorderBrush="#E2E8F0" Background="#FFFFFF" Visibility="Collapsed"/>
                  </StackPanel>
                </Border>

                <!-- Stream & Profile Picker Panel (Hotkey L or LinkActionMode=prompt) -->
                <Border x:Name="StreamsPanel" Visibility="Collapsed" Margin="0,12,0,0" Padding="12" Background="#EFF6FF" BorderBrush="#BFDBFE" BorderThickness="1" CornerRadius="8">
                  <StackPanel>
                    <Border x:Name="ProbeHeaderCard" CornerRadius="8" ClipToBounds="True" Margin="0,0,0,10" Background="#0F172A" MinHeight="68">
                      <Grid>
                        <Image x:Name="ImgProbeThumb" Stretch="UniformToFill" Opacity="0.85"/>
                        <Border>
                          <Border.Background>
                            <LinearGradientBrush StartPoint="0,0" EndPoint="1,0">
                              <GradientStop Color="#E80F172A" Offset="0"/>
                              <GradientStop Color="#C80F172A" Offset="0.65"/>
                              <GradientStop Color="#980F172A" Offset="1"/>
                            </LinearGradientBrush>
                          </Border.Background>
                        </Border>
                        <DockPanel Margin="12,10">
                          <Button x:Name="BtnCloseStreams" DockPanel.Dock="Right" Content="Скрыть" Style="{StaticResource SecondaryBtn}" VerticalAlignment="Center" Margin="8,0,0,0"/>
                          <StackPanel VerticalAlignment="Center">
                            <TextBlock x:Name="TxtStreamsTitle" Text="Доступные потоки (нажмите L в любом месте)" FontWeight="SemiBold" FontSize="13.5" Foreground="#FFFFFF" TextWrapping="Wrap"/>
                            <TextBlock x:Name="TxtStreamsMeta" Text="" FontSize="11.5" Foreground="#CBD5E1" Margin="0,2,0,0"/>
                          </StackPanel>
                        </DockPanel>
                      </Grid>
                    </Border>

                    <!-- Quick Profile Launch -->
                    <Border Background="#FFFFFF" BorderBrush="#DBEAFE" BorderThickness="1" CornerRadius="6" Padding="10,8" Margin="0,0,0,10">
                      <DockPanel>
                        <Button x:Name="BtnProbeRunProfile" DockPanel.Dock="Right" Content="Запустить по профилю" Style="{StaticResource PrimaryBtn}" Margin="8,0,0,0"/>
                        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                          <TextBlock Text="Быстрый запуск по профилю:" FontWeight="SemiBold" Foreground="#1E3A8A" VerticalAlignment="Center" Margin="0,0,8,0"/>
                          <ComboBox x:Name="CmbProbeProfile" MinWidth="240" Padding="8,4" Background="#FFFFFF" BorderBrush="#CBD5E1"/>
                        </StackPanel>
                      </DockPanel>
                    </Border>

                    <!-- Manual Stream Selection -->
                    <DockPanel Margin="0,0,0,6">
                      <TextBlock Text="Или выберите конкретный поток вручную:" FontWeight="SemiBold" Foreground="#1E3A8A" VerticalAlignment="Center"/>
                      <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
                        <Button x:Name="BtnResetStream" Content="Сброс (Авто)" Style="{StaticResource SecondaryBtn}" Margin="0,0,6,0"/>
                        <Button x:Name="BtnPickStream" Content="Скачать этот поток" Style="{StaticResource PrimaryBtn}"/>
                      </StackPanel>
                    </DockPanel>
                    <ListView x:Name="LvStreams" MaxHeight="190" BorderBrush="#BFDBFE" Background="#FFFFFF" Margin="0,0,0,8">
                      <ListView.View>
                        <GridView>
                          <GridViewColumn Header="itag" Width="70" DisplayMemberBinding="{Binding FormatId}"/>
                          <GridViewColumn Header="Качество" Width="90" DisplayMemberBinding="{Binding HeightText}"/>
                          <GridViewColumn Header="FPS" Width="65" DisplayMemberBinding="{Binding FpsText}"/>
                          <GridViewColumn Header="Кодек" Width="90" DisplayMemberBinding="{Binding CodecText}"/>
                          <GridViewColumn Header="Формат" Width="70" DisplayMemberBinding="{Binding ExtText}"/>
                          <GridViewColumn Header="HDR" Width="70" DisplayMemberBinding="{Binding HdrText}"/>
                          <GridViewColumn Header="Битрейт" Width="95" DisplayMemberBinding="{Binding BrText}"/>
                          <GridViewColumn Header="Оценка" Width="100" DisplayMemberBinding="{Binding SizeText}"/>
                        </GridView>
                      </ListView.View>
                    </ListView>

                    <!-- Conversion Question for Manual Stream Mode -->
                    <Border Background="#FFFFFF" BorderBrush="#DBEAFE" BorderThickness="1" CornerRadius="6" Padding="10,8">
                      <StackPanel>
                        <CheckBox x:Name="ChkStreamConvert" Content="Конвертировать видео после скачивания?" FontWeight="SemiBold" Foreground="#0F172A"/>
                        <Grid x:Name="StreamConvertOpts" Visibility="Collapsed" Margin="0,8,0,0">
                          <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="0.8*"/><ColumnDefinition Width="10"/>
                            <ColumnDefinition Width="1.6*"/><ColumnDefinition Width="10"/>
                            <ColumnDefinition Width="*"/><ColumnDefinition Width="10"/>
                            <ColumnDefinition Width="*"/>
                          </Grid.ColumnDefinitions>
                          <StackPanel Grid.Column="0">
                            <TextBlock Text="Контейнер" Style="{StaticResource FieldLabel}"/>
                            <ComboBox x:Name="StreamCont" Padding="6,4" Background="#FFFFFF">
                              <ComboBoxItem Content="MP4" Tag="mp4" IsSelected="True"/>
                              <ComboBoxItem Content="MKV" Tag="mkv"/>
                            </ComboBox>
                          </StackPanel>
                          <StackPanel Grid.Column="2">
                            <TextBlock Text="Видео / режим" Style="{StaticResource FieldLabel}"/>
                            <ComboBox x:Name="StreamVideoMode" Padding="6,4" Background="#FFFFFF">
                              <ComboBoxItem Content="Видео копия + перекод. аудио" Tag="copy_video_reencode_audio" IsSelected="True"/>
                              <ComboBoxItem Content="Перекодировать видео (H.264 30fps)" Tag="reencode_video"/>
                            </ComboBox>
                          </StackPanel>
                          <StackPanel Grid.Column="4">
                            <TextBlock Text="Аудиокодек" Style="{StaticResource FieldLabel}"/>
                            <ComboBox x:Name="StreamAudioCodec" Padding="6,4" Background="#FFFFFF">
                              <ComboBoxItem Content="Авто (оригинал)" Tag="auto" IsSelected="True"/>
                              <ComboBoxItem Content="AAC (AAC-LC)" Tag="aac"/>
                              <ComboBoxItem Content="AC3" Tag="ac3"/>
                              <ComboBoxItem Content="MP3" Tag="mp3"/>
                              <ComboBoxItem Content="Opus" Tag="opus"/>
                            </ComboBox>
                          </StackPanel>
                          <StackPanel Grid.Column="6">
                            <TextBlock Text="Битрейт аудио" Style="{StaticResource FieldLabel}"/>
                            <ComboBox x:Name="StreamAudioBitrate" Padding="6,4" Background="#FFFFFF"/>
                          </StackPanel>
                        </Grid>
                      </StackPanel>
                    </Border>
                  </StackPanel>
                </Border>
              </StackPanel>
            </Border>

            <!-- Staged Item Editor (shown when selecting a staged video) -->
            <Border x:Name="StagedEditorPanel" Visibility="Collapsed" Style="{StaticResource CardBorder}" Margin="0,0,0,14" Background="#FFFBEB" BorderBrush="#FCD34D">
              <StackPanel>
                <DockPanel Margin="0,0,0,10">
                  <TextBlock x:Name="TxtEdTitle" Text="Настройка видео перед запуском пакета" FontWeight="SemiBold" Foreground="#92400E" VerticalAlignment="Center" TextWrapping="Wrap"/>
                  <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
                    <Button x:Name="BtnEdLoadStreams" Content="Потоки (L)" Style="{StaticResource SecondaryBtn}" Margin="0,0,6,0"/>
                    <Button x:Name="BtnApplyStaged" Content="Применить к видео" Style="{StaticResource PrimaryBtn}"/>
                  </StackPanel>
                </DockPanel>
                <Grid Margin="0,0,0,8">
                  <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="1.5*"/><ColumnDefinition Width="10"/>
                    <ColumnDefinition Width="*"/><ColumnDefinition Width="10"/>
                    <ColumnDefinition Width="1.6*"/><ColumnDefinition Width="10"/>
                    <ColumnDefinition Width="0.7*"/>
                  </Grid.ColumnDefinitions>
                  <StackPanel Grid.Column="0">
                    <TextBlock Text="Профиль" Style="{StaticResource FieldLabel}"/>
                    <ComboBox x:Name="EdProfile" Padding="6,4" Background="#FFFFFF"/>
                  </StackPanel>
                  <StackPanel Grid.Column="2">
                    <TextBlock Text="Поток (itag)" Style="{StaticResource FieldLabel}"/>
                    <TextBox x:Name="EdFormatId" Style="{StaticResource InputBox}" FontFamily="Consolas" FontSize="12"/>
                  </StackPanel>
                  <StackPanel Grid.Column="4">
                    <TextBlock Text="Режим кодирования" Style="{StaticResource FieldLabel}"/>
                    <ComboBox x:Name="EdVideoMode" Padding="6,4" Background="#FFFFFF">
                      <ComboBoxItem Content="Авто по профилю" Tag="auto"/>
                      <ComboBoxItem Content="Копировать всё (без конв.)" Tag="copy_all"/>
                      <ComboBoxItem Content="Видео копия + перекодировать аудио" Tag="copy_video_reencode_audio"/>
                      <ComboBoxItem Content="Перекодировать видео (H.264 30fps)" Tag="reencode_video"/>
                    </ComboBox>
                  </StackPanel>
                  <StackPanel Grid.Column="6">
                    <TextBlock Text="Контейнер" Style="{StaticResource FieldLabel}"/>
                    <ComboBox x:Name="EdContainer" Padding="6,4" Background="#FFFFFF">
                      <ComboBoxItem Content="MKV" Tag="mkv"/>
                      <ComboBoxItem Content="MP4" Tag="mp4"/>
                    </ComboBox>
                  </StackPanel>
                </Grid>
                <Grid>
                  <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/><ColumnDefinition Width="10"/>
                    <ColumnDefinition Width="*"/><ColumnDefinition Width="10"/>
                    <ColumnDefinition Width="*"/><ColumnDefinition Width="10"/>
                    <ColumnDefinition Width="*"/>
                  </Grid.ColumnDefinitions>
                  <StackPanel Grid.Column="0">
                    <TextBlock Text="Аудиокодек" Style="{StaticResource FieldLabel}"/>
                    <ComboBox x:Name="EdAudioCodec" Padding="6,4" Background="#FFFFFF">
                      <ComboBoxItem Content="Авто (как у оригинала)" Tag="auto"/>
                      <ComboBoxItem Content="AAC (AAC-LC)" Tag="aac"/>
                      <ComboBoxItem Content="AC3 (Dolby Digital)" Tag="ac3"/>
                      <ComboBoxItem Content="MP3" Tag="mp3"/>
                      <ComboBoxItem Content="Opus" Tag="opus"/>
                    </ComboBox>
                  </StackPanel>
                  <StackPanel Grid.Column="2">
                    <TextBlock Text="Битрейт аудио" Style="{StaticResource FieldLabel}"/>
                    <ComboBox x:Name="EdAudioBitrate" Padding="6,4" Background="#FFFFFF"/>
                  </StackPanel>
                  <StackPanel Grid.Column="4">
                    <TextBlock Text="Отрезок" Style="{StaticResource FieldLabel}"/>
                    <TextBox x:Name="EdSection" Style="{StaticResource InputBox}"/>
                  </StackPanel>
                  <StackPanel Grid.Column="6">
                    <TextBlock Text="SponsorBlock" Style="{StaticResource FieldLabel}"/>
                    <ComboBox x:Name="EdSponsor" Padding="6,4" Background="#FFFFFF">
                      <ComboBoxItem Content="По умолчанию" Tag=""/>
                      <ComboBoxItem Content="Выкл." Tag="off"/>
                      <ComboBoxItem Content="Вырезать" Tag="remove"/>
                      <ComboBoxItem Content="Главы" Tag="mark"/>
                    </ComboBox>
                  </StackPanel>
                </Grid>
              </StackPanel>
            </Border>

            <!-- Queue Card -->
            <Border Style="{StaticResource CardBorder}">
              <StackPanel>
                <DockPanel Margin="0,0,0,10">
                  <TextBlock Text="Пакет и очередь загрузок (клик по «Настройка» открывает редактор)" FontSize="14.5" FontWeight="SemiBold" Foreground="#0F172A" VerticalAlignment="Center"/>
                  <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
                    <Button x:Name="BtnRunStaged" Content="Запустить все подготовленные" Style="{StaticResource PrimaryBtn}" Margin="0,0,8,0"/>
                    <Button x:Name="BtnCancelSelected" Content="Остановить" Style="{StaticResource SecondaryBtn}" Margin="0,0,6,0"/>
                    <Button x:Name="BtnClearDone" Content="Очистить" Style="{StaticResource SecondaryBtn}"/>
                  </StackPanel>
                </DockPanel>
                <ListView x:Name="LvQueue" MinHeight="190" BorderThickness="0" Background="Transparent" ScrollViewer.HorizontalScrollBarVisibility="Disabled">
                  <ListView.ItemContainerStyle>
                    <Style TargetType="ListViewItem">
                      <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
                      <Setter Property="Padding" Value="0"/>
                      <Setter Property="Margin" Value="0,0,0,8"/>
                      <Setter Property="Background" Value="Transparent"/>
                      <Setter Property="BorderThickness" Value="0"/>
                      <Setter Property="Template">
                        <Setter.Value>
                          <ControlTemplate TargetType="ListViewItem">
                            <ContentPresenter/>
                          </ControlTemplate>
                        </Setter.Value>
                      </Setter>
                    </Style>
                  </ListView.ItemContainerStyle>
                  <ListView.ItemTemplate>
                    <DataTemplate>
                      <Border x:Name="CardRoot" CornerRadius="10" ClipToBounds="True" BorderBrush="#CBD5E1" BorderThickness="1" Background="#F8FAFC" MinHeight="82">
                        <Grid>
                          <Image Source="{Binding ThumbSource}" Stretch="UniformToFill" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                          <Border x:Name="CardScrim" Visibility="Collapsed">
                            <Border.Background>
                              <LinearGradientBrush StartPoint="0,0" EndPoint="1,0">
                                <GradientStop Color="#EB0F172A" Offset="0"/>
                                <GradientStop Color="#D60F172A" Offset="0.58"/>
                                <GradientStop Color="#B00F172A" Offset="1"/>
                              </LinearGradientBrush>
                            </Border.Background>
                          </Border>
                          <StackPanel Margin="14,10">
                            <DockPanel Margin="0,0,0,4">
                              <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center" Margin="10,0,0,0">
                                <TextBlock x:Name="TxtStage" Text="{Binding Stage}" FontSize="11.5" FontWeight="SemiBold" Foreground="#2563EB" Margin="0,0,10,0"/>
                                <TextBlock x:Name="TxtPct" Text="{Binding ProgressText}" FontSize="12" FontWeight="Bold" Foreground="#0F172A" MinWidth="36" TextAlignment="Right"/>
                              </StackPanel>
                              <TextBlock x:Name="TxtTitle" Text="{Binding Title}" FontSize="13.5" FontWeight="SemiBold" Foreground="#0F172A" TextTrimming="CharacterEllipsis"/>
                            </DockPanel>
                            <DockPanel Margin="0,0,0,3">
                              <TextBlock x:Name="TxtSpeed" DockPanel.Dock="Right" Text="{Binding Speed}" FontSize="11.5" Foreground="#475569" Margin="10,0,0,0"/>
                              <TextBlock x:Name="TxtMeta" Text="{Binding MetaLine}" FontSize="11.5" Foreground="#64748B" TextTrimming="CharacterEllipsis"/>
                            </DockPanel>
                            <TextBlock x:Name="TxtStreamInfo" Text="{Binding StreamInfoLine}" FontSize="10.5" Foreground="#2563EB" Margin="0,0,0,6" TextTrimming="CharacterEllipsis"/>
                            <ProgressBar x:Name="PbJob" Minimum="0" Maximum="100" Value="{Binding Progress}" Height="6" BorderThickness="0" Background="#E2E8F0" Foreground="#2563EB"/>
                          </StackPanel>
                        </Grid>
                      </Border>
                      <DataTemplate.Triggers>
                        <DataTrigger Binding="{Binding HasThumb}" Value="True">
                          <Setter TargetName="CardScrim" Property="Visibility" Value="Visible"/>
                          <Setter TargetName="CardRoot" Property="BorderBrush" Value="#334155"/>
                          <Setter TargetName="TxtTitle" Property="Foreground" Value="#FFFFFF"/>
                          <Setter TargetName="TxtMeta" Property="Foreground" Value="#E2E8F0"/>
                          <Setter TargetName="TxtStreamInfo" Property="Foreground" Value="#BAE6FD"/>
                          <Setter TargetName="TxtSpeed" Property="Foreground" Value="#F1F5F9"/>
                          <Setter TargetName="TxtPct" Property="Foreground" Value="#FFFFFF"/>
                          <Setter TargetName="TxtStage" Property="Foreground" Value="#7DD3FC"/>
                          <Setter TargetName="PbJob" Property="Background" Value="#55FFFFFF"/>
                          <Setter TargetName="PbJob" Property="Foreground" Value="#38BDF8"/>
                        </DataTrigger>
                        <DataTrigger Binding="{Binding Status}" Value="error">
                          <Setter TargetName="TxtStage" Property="Foreground" Value="#DC2626"/>
                          <Setter TargetName="PbJob" Property="Foreground" Value="#DC2626"/>
                        </DataTrigger>
                        <MultiDataTrigger>
                          <MultiDataTrigger.Conditions>
                            <Condition Binding="{Binding HasThumb}" Value="True"/>
                            <Condition Binding="{Binding Status}" Value="error"/>
                          </MultiDataTrigger.Conditions>
                          <Setter TargetName="TxtStage" Property="Foreground" Value="#FCA5A5"/>
                          <Setter TargetName="PbJob" Property="Foreground" Value="#EF4444"/>
                        </MultiDataTrigger>
                        <DataTrigger Binding="{Binding Status}" Value="done">
                          <Setter TargetName="PbJob" Property="Foreground" Value="#22C55E"/>
                        </DataTrigger>
                      </DataTemplate.Triggers>
                    </DataTemplate>
                  </ListView.ItemTemplate>
                </ListView>
              </StackPanel>
            </Border>
          </StackPanel>

          <!-- PAGE 2: PROFILES + AUDIO CODEC / BITRATE -->
          <StackPanel x:Name="PageProfiles" Visibility="Collapsed">
            <Border Style="{StaticResource CardBorder}" Margin="0,0,0,14">
              <StackPanel>
                <DockPanel Margin="0,0,0,10">
                  <TextBlock Text="Профили устройств и задач" FontSize="15" FontWeight="SemiBold" Foreground="#0F172A" VerticalAlignment="Center"/>
                  <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
                    <Button x:Name="BtnActivateProf" Content="Сделать активным" Style="{StaticResource PrimaryBtn}" Margin="0,0,8,0"/>
                    <Button x:Name="BtnDeleteProf" Content="Удалить свой" Style="{StaticResource SecondaryBtn}"/>
                  </StackPanel>
                </DockPanel>
                <ListView x:Name="LvProfiles" MinHeight="185" BorderBrush="#E2E8F0" Background="#FFFFFF">
                  <ListView.View>
                    <GridView>
                      <GridViewColumn Header="Профиль" Width="230" DisplayMemberBinding="{Binding Name}"/>
                      <GridViewColumn Header="Качество" Width="110" DisplayMemberBinding="{Binding QualityText}"/>
                      <GridViewColumn Header="Формат" Width="70" DisplayMemberBinding="{Binding FormatText}"/>
                      <GridViewColumn Header="Аудио" Width="110" DisplayMemberBinding="{Binding AudioText}"/>
                      <GridViewColumn Header="Конвертация" Width="140" DisplayMemberBinding="{Binding PolicyText}"/>
                      <GridViewColumn Header="Лимит" Width="85" DisplayMemberBinding="{Binding LimitText}"/>
                      <GridViewColumn Header="Статус" Width="85" DisplayMemberBinding="{Binding ActiveText}"/>
                    </GridView>
                  </ListView.View>
                </ListView>
              </StackPanel>
            </Border>

            <!-- Edit Selected Profile -->
            <Border x:Name="EditProfCard" Style="{StaticResource CardBorder}" Margin="0,0,0,14">
              <StackPanel>
                <TextBlock x:Name="TxtEditProfTitle" Text="Редактировать выбранный профиль" FontSize="14.5" FontWeight="SemiBold" Foreground="#0F172A" Margin="0,0,0,10"/>
                <Grid Margin="0,0,0,10">
                  <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/><ColumnDefinition Width="10"/>
                    <ColumnDefinition Width="*"/><ColumnDefinition Width="10"/>
                    <ColumnDefinition Width="*"/><ColumnDefinition Width="10"/>
                    <ColumnDefinition Width="*"/>
                  </Grid.ColumnDefinitions>
                  <StackPanel Grid.Column="0">
                    <TextBlock Text="Конвертация" Style="{StaticResource FieldLabel}"/>
                    <ComboBox x:Name="EpPolicy" Padding="7,5">
                      <ComboBoxItem Content="Без конвертации" Tag="never"/>
                      <ComboBoxItem Content="По условию" Tag="if_needed"/>
                      <ComboBoxItem Content="Всегда" Tag="always"/>
                    </ComboBox>
                  </StackPanel>
                  <StackPanel Grid.Column="2">
                    <TextBlock Text="Контейнер" Style="{StaticResource FieldLabel}"/>
                    <ComboBox x:Name="EpFormat" Padding="7,5">
                      <ComboBoxItem Content="MKV" Tag="mkv"/>
                      <ComboBoxItem Content="MP4" Tag="mp4"/>
                      <ComboBoxItem Content="MP3" Tag="mp3"/>
                      <ComboBoxItem Content="M4A" Tag="m4a"/>
                    </ComboBox>
                  </StackPanel>
                  <StackPanel Grid.Column="4">
                    <TextBlock Text="Высота" Style="{StaticResource FieldLabel}"/>
                    <ComboBox x:Name="EpHeight" Padding="7,5">
                      <ComboBoxItem Content="МАКС" Tag="0"/>
                      <ComboBoxItem Content="2160p" Tag="2160"/>
                      <ComboBoxItem Content="1080p" Tag="1080"/>
                      <ComboBoxItem Content="720p" Tag="720"/>
                      <ComboBoxItem Content="480p" Tag="480"/>
                    </ComboBox>
                  </StackPanel>
                  <StackPanel Grid.Column="6">
                    <TextBlock Text="Макс. FPS" Style="{StaticResource FieldLabel}"/>
                    <ComboBox x:Name="EpFps" Padding="7,5">
                      <ComboBoxItem Content="Любой" Tag="0"/>
                      <ComboBoxItem Content="30 fps" Tag="30"/>
                      <ComboBoxItem Content="60 fps" Tag="60"/>
                    </ComboBox>
                  </StackPanel>
                </Grid>
                <Grid Margin="0,0,0,10">
                  <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/><ColumnDefinition Width="10"/>
                    <ColumnDefinition Width="*"/><ColumnDefinition Width="10"/>
                    <ColumnDefinition Width="0.8*"/><ColumnDefinition Width="10"/>
                    <ColumnDefinition Width="1.6*"/>
                  </Grid.ColumnDefinitions>
                  <StackPanel Grid.Column="0">
                    <TextBlock Text="Аудиокодек" Style="{StaticResource FieldLabel}"/>
                    <ComboBox x:Name="EpAudioCodec" Padding="7,5">
                      <ComboBoxItem Content="Авто (как у оригинала)" Tag="auto"/>
                      <ComboBoxItem Content="AAC (AAC-LC)" Tag="aac"/>
                      <ComboBoxItem Content="AC3 (Dolby Digital)" Tag="ac3"/>
                      <ComboBoxItem Content="MP3" Tag="mp3"/>
                      <ComboBoxItem Content="Opus" Tag="opus"/>
                    </ComboBox>
                  </StackPanel>
                  <StackPanel Grid.Column="2">
                    <TextBlock Text="Битрейт аудио" Style="{StaticResource FieldLabel}"/>
                    <ComboBox x:Name="EpAudioBitrate" Padding="7,5"/>
                  </StackPanel>
                  <StackPanel Grid.Column="4">
                    <TextBlock Text="Лимит (ГБ)" Style="{StaticResource FieldLabel}"/>
                    <TextBox x:Name="EpLimit" Style="{StaticResource InputBox}"/>
                  </StackPanel>
                  <StackPanel Grid.Column="6">
                    <TextBlock Text="Доп. флаги yt-dlp" Style="{StaticResource FieldLabel}"/>
                    <TextBox x:Name="EpArgs" Style="{StaticResource InputBox}" FontFamily="Consolas" FontSize="12"/>
                  </StackPanel>
                </Grid>
                <Button x:Name="BtnSaveProfEdit" Content="Сохранить изменения профиля" Style="{StaticResource PrimaryBtn}" HorizontalAlignment="Left"/>
              </StackPanel>
            </Border>

            <!-- Create Custom Profile -->
            <Border Style="{StaticResource CardBorder}">
              <StackPanel>
                <TextBlock Text="Создать свой профиль" FontSize="14.5" FontWeight="SemiBold" Foreground="#0F172A" Margin="0,0,0,10"/>
                <Grid Margin="0,0,0,10">
                  <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="2*"/><ColumnDefinition Width="10"/>
                    <ColumnDefinition Width="*"/><ColumnDefinition Width="10"/>
                    <ColumnDefinition Width="*"/>
                  </Grid.ColumnDefinitions>
                  <StackPanel Grid.Column="0">
                    <TextBlock Text="Название" Style="{StaticResource FieldLabel}"/>
                    <TextBox x:Name="NpName" Style="{StaticResource InputBox}"/>
                  </StackPanel>
                  <StackPanel Grid.Column="2">
                    <TextBlock Text="Формат" Style="{StaticResource FieldLabel}"/>
                    <ComboBox x:Name="NpFormat" Padding="7,5" SelectedIndex="0">
                      <ComboBoxItem Content="MKV" Tag="mkv"/>
                      <ComboBoxItem Content="MP4" Tag="mp4"/>
                      <ComboBoxItem Content="MP3 (аудио)" Tag="mp3"/>
                      <ComboBoxItem Content="M4A (аудио)" Tag="m4a"/>
                    </ComboBox>
                  </StackPanel>
                  <StackPanel Grid.Column="4">
                    <TextBlock Text="Конвертация" Style="{StaticResource FieldLabel}"/>
                    <ComboBox x:Name="NpPolicy" Padding="7,5" SelectedIndex="1">
                      <ComboBoxItem Content="Без конвертации" Tag="never"/>
                      <ComboBoxItem Content="По условию" Tag="if_needed"/>
                      <ComboBoxItem Content="Всегда" Tag="always"/>
                    </ComboBox>
                  </StackPanel>
                </Grid>
                <Grid Margin="0,0,0,10">
                  <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/><ColumnDefinition Width="10"/>
                    <ColumnDefinition Width="*"/><ColumnDefinition Width="10"/>
                    <ColumnDefinition Width="*"/><ColumnDefinition Width="10"/>
                    <ColumnDefinition Width="*"/>
                  </Grid.ColumnDefinitions>
                  <StackPanel Grid.Column="0">
                    <TextBlock Text="Высота" Style="{StaticResource FieldLabel}"/>
                    <ComboBox x:Name="NpHeight" Padding="7,5" SelectedIndex="2">
                      <ComboBoxItem Content="МАКС" Tag="0"/>
                      <ComboBoxItem Content="2160p" Tag="2160"/>
                      <ComboBoxItem Content="1080p" Tag="1080"/>
                      <ComboBoxItem Content="720p" Tag="720"/>
                      <ComboBoxItem Content="480p" Tag="480"/>
                    </ComboBox>
                  </StackPanel>
                  <StackPanel Grid.Column="2">
                    <TextBlock Text="Макс. FPS" Style="{StaticResource FieldLabel}"/>
                    <ComboBox x:Name="NpFps" Padding="7,5" SelectedIndex="1">
                      <ComboBoxItem Content="Любой" Tag="0"/>
                      <ComboBoxItem Content="30 fps" Tag="30"/>
                      <ComboBoxItem Content="60 fps" Tag="60"/>
                    </ComboBox>
                  </StackPanel>
                  <StackPanel Grid.Column="4">
                    <TextBlock Text="Аудиокодек" Style="{StaticResource FieldLabel}"/>
                    <ComboBox x:Name="NpAudioCodec" Padding="7,5" SelectedIndex="0">
                      <ComboBoxItem Content="Авто (как у оригинала)" Tag="auto"/>
                      <ComboBoxItem Content="AAC (AAC-LC)" Tag="aac"/>
                      <ComboBoxItem Content="AC3 (Dolby Digital)" Tag="ac3"/>
                      <ComboBoxItem Content="MP3" Tag="mp3"/>
                      <ComboBoxItem Content="Opus" Tag="opus"/>
                    </ComboBox>
                  </StackPanel>
                  <StackPanel Grid.Column="6">
                    <TextBlock Text="Битрейт аудио" Style="{StaticResource FieldLabel}"/>
                    <ComboBox x:Name="NpAudioBitrate" Padding="7,5"/>
                  </StackPanel>
                </Grid>
                <Grid Margin="0,0,0,12">
                  <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/><ColumnDefinition Width="10"/><ColumnDefinition Width="3*"/>
                  </Grid.ColumnDefinitions>
                  <StackPanel Grid.Column="0">
                    <TextBlock Text="Лимит (ГБ)" Style="{StaticResource FieldLabel}"/>
                    <TextBox x:Name="NpLimit" Text="0" Style="{StaticResource InputBox}"/>
                  </StackPanel>
                  <StackPanel Grid.Column="2">
                    <TextBlock Text="Доп. флаги yt-dlp" Style="{StaticResource FieldLabel}"/>
                    <TextBox x:Name="NpArgs" Style="{StaticResource InputBox}" FontFamily="Consolas" FontSize="12"/>
                  </StackPanel>
                </Grid>
                <Button x:Name="BtnCreateProf" Content="Добавить профиль" Style="{StaticResource PrimaryBtn}" HorizontalAlignment="Left"/>
              </StackPanel>
            </Border>
          </StackPanel>

          <!-- PAGE 3: SETTINGS + FULL MIHOMO AUTO-PROXY -->
          <StackPanel x:Name="PageSettings" Visibility="Collapsed">
            <Border Style="{StaticResource CardBorder}" Margin="0,0,0,14">
              <StackPanel>
                <TextBlock Text="Основные параметры (общие с youtube_tv_downloader.bat v3.39)" FontSize="15" FontWeight="SemiBold" Foreground="#0F172A" Margin="0,0,0,12"/>
                <Grid Margin="0,0,0,10">
                  <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="2*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="14"/><ColumnDefinition Width="1.4*"/>
                  </Grid.ColumnDefinitions>
                  <StackPanel Grid.Column="0">
                    <TextBlock Text="Папка сохранения" Style="{StaticResource FieldLabel}"/>
                    <TextBox x:Name="SetOutDir" Style="{StaticResource InputBox}"/>
                  </StackPanel>
                  <Button x:Name="BtnBrowseOut" Content="Обзор..." Style="{StaticResource SecondaryBtn}" Grid.Column="1" VerticalAlignment="Bottom" Margin="8,0,0,0"/>
                  <StackPanel Grid.Column="3">
                    <TextBlock Text="Файл архива (--download-archive)" Style="{StaticResource FieldLabel}"/>
                    <TextBox x:Name="SetArchiveFile" Style="{StaticResource InputBox}" FontFamily="Consolas" FontSize="12"/>
                  </StackPanel>
                </Grid>
                <Grid Margin="0,0,0,10">
                  <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/><ColumnDefinition Width="12"/><ColumnDefinition Width="*"/><ColumnDefinition Width="12"/><ColumnDefinition Width="2*"/>
                  </Grid.ColumnDefinitions>
                  <StackPanel Grid.Column="0">
                    <TextBlock Text="Фрагменты (-N)" Style="{StaticResource FieldLabel}"/>
                    <TextBox x:Name="SetFragments" Style="{StaticResource InputBox}"/>
                  </StackPanel>
                  <StackPanel Grid.Column="2">
                    <TextBlock Text="Параллельно видео" Style="{StaticResource FieldLabel}"/>
                    <TextBox x:Name="SetParallel" Style="{StaticResource InputBox}"/>
                  </StackPanel>
                  <StackPanel Grid.Column="4">
                    <TextBlock Text="SponsorBlock по умолчанию" Style="{StaticResource FieldLabel}"/>
                    <ComboBox x:Name="SetSponsor" Padding="8,5">
                      <ComboBoxItem Content="Выключено" Tag="off"/>
                      <ComboBoxItem Content="Вырезать рекламу/интро" Tag="remove"/>
                      <ComboBoxItem Content="Отметить главами" Tag="mark"/>
                    </ComboBox>
                  </StackPanel>
                </Grid>
                <WrapPanel Margin="0,2,0,10">
                  <CheckBox x:Name="SetUseArchive" Content="Вести архив плейлистов" Margin="0,0,18,6" Foreground="#334155"/>
                  <CheckBox x:Name="SetEmbedSubs" Content="Вшивать субтитры" Margin="0,0,18,6" Foreground="#334155"/>
                  <CheckBox x:Name="SetEmbedThumb" Content="Вшивать обложку" Margin="0,0,18,6" Foreground="#334155"/>
                  <CheckBox x:Name="SetEmbedMeta" Content="Вшивать метаданные" Margin="0,0,18,6" Foreground="#334155"/>
                  <CheckBox x:Name="SetAutoUpdate" Content="Автообновление yt-dlp / ffmpeg / deno / mihomo" Margin="0,0,18,6" Foreground="#0F172A" FontWeight="SemiBold"/>
                </WrapPanel>
                <Grid>
                  <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/><ColumnDefinition Width="12"/><ColumnDefinition Width="2*"/>
                  </Grid.ColumnDefinitions>
                  <StackPanel Grid.Column="0">
                    <TextBlock Text="Языки субтитров" Style="{StaticResource FieldLabel}"/>
                    <TextBox x:Name="SetSubLangs" Style="{StaticResource InputBox}" FontFamily="Consolas" FontSize="12"/>
                  </StackPanel>
                  <StackPanel Grid.Column="2">
                    <TextBlock Text="Глобальные доп. флаги yt-dlp" Style="{StaticResource FieldLabel}"/>
                    <TextBox x:Name="SetCustomArgs" Style="{StaticResource InputBox}" FontFamily="Consolas" FontSize="12"/>
                  </StackPanel>
                </Grid>
              </StackPanel>
            </Border>

            <!-- Link Action & File Naming Card -->
            <Border Style="{StaticResource CardBorder}" Margin="0,0,0,14">
              <StackPanel>
                <TextBlock Text="Поведение при добавлении ссылки и именование файлов" FontSize="15" FontWeight="SemiBold" Foreground="#0F172A" Margin="0,0,0,10"/>
                <StackPanel Margin="0,0,0,12">
                  <TextBlock Text="Что делать при вставке ссылки" Style="{StaticResource FieldLabel}"/>
                  <ComboBox x:Name="SetLinkActionMode" Padding="8,5" MaxWidth="420" HorizontalAlignment="Left">
                    <ComboBoxItem Content="Сразу качать по активному профилю (без подтверждения)" Tag="auto"/>
                    <ComboBoxItem Content="Меню выбора потока и профиля (с вопросом о конвертации)" Tag="prompt"/>
                  </ComboBox>
                </StackPanel>
                <Grid Margin="0,0,0,8">
                  <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/><ColumnDefinition Width="12"/><ColumnDefinition Width="1.4*"/>
                  </Grid.ColumnDefinitions>
                  <StackPanel Grid.Column="0">
                    <TextBlock Text="Шаблон подпапки (пусто = без подпапки)" Style="{StaticResource FieldLabel}"/>
                    <TextBox x:Name="SetSubfolderTpl" Style="{StaticResource InputBox}" FontFamily="Consolas" FontSize="12"/>
                    <WrapPanel Margin="0,6,0,0">
                      <Button x:Name="BtnSubCh" Content="{channel}" Style="{StaticResource SecondaryBtn}" Padding="8,3" FontSize="11.5" Margin="0,0,6,4"/>
                      <Button x:Name="BtnSubChPl" Content="{channel}/{playlist}" Style="{StaticResource SecondaryBtn}" Padding="8,3" FontSize="11.5" Margin="0,0,6,4"/>
                      <Button x:Name="BtnSubNone" Content="Без подпапки" Style="{StaticResource SecondaryBtn}" Padding="8,3" FontSize="11.5" Margin="0,0,6,4"/>
                    </WrapPanel>
                  </StackPanel>
                  <StackPanel Grid.Column="2">
                    <TextBlock Text="Шаблон имени файла" Style="{StaticResource FieldLabel}"/>
                    <TextBox x:Name="SetFilenameTpl" Style="{StaticResource InputBox}" FontFamily="Consolas" FontSize="12"/>
                    <WrapPanel Margin="0,6,0,0">
                      <Button x:Name="BtnTokDate" Content="+ {date}" Style="{StaticResource SecondaryBtn}" Padding="7,3" FontSize="11" Margin="0,0,5,4"/>
                      <Button x:Name="BtnTokTitle" Content="+ {title}" Style="{StaticResource SecondaryBtn}" Padding="7,3" FontSize="11" Margin="0,0,5,4"/>
                      <Button x:Name="BtnTokChannel" Content="+ {channel}" Style="{StaticResource SecondaryBtn}" Padding="7,3" FontSize="11" Margin="0,0,5,4"/>
                      <Button x:Name="BtnTokUploader" Content="+ {uploader}" Style="{StaticResource SecondaryBtn}" Padding="7,3" FontSize="11" Margin="0,0,5,4"/>
                      <Button x:Name="BtnTokYear" Content="+ {year}" Style="{StaticResource SecondaryBtn}" Padding="7,3" FontSize="11" Margin="0,0,5,4"/>
                      <Button x:Name="BtnTokId" Content="+ {id}" Style="{StaticResource SecondaryBtn}" Padding="7,3" FontSize="11" Margin="0,0,5,4"/>
                      <Button x:Name="BtnTokRes" Content="+ {res}" Style="{StaticResource SecondaryBtn}" Padding="7,3" FontSize="11" Margin="0,0,5,4"/>
                    </WrapPanel>
                  </StackPanel>
                </Grid>
                <CheckBox x:Name="SetCleanTitle" Content="Очищать название видео от хештегов (#...), ссылок, эмодзи и мусора (оставлять знаки препинания)" Margin="0,4,0,8" Foreground="#0F172A"/>
                <Border Background="#F1F5F9" CornerRadius="6" Padding="10,7">
                  <TextBlock x:Name="TxtNamingPreview" Text="Предпросмотр: ..." FontFamily="Consolas" FontSize="12" Foreground="#334155" TextWrapping="Wrap"/>
                </Border>
              </StackPanel>
            </Border>

            <!-- Mihomo & Network Card -->
            <Border Style="{StaticResource CardBorder}">
              <StackPanel>
                <DockPanel Margin="0,0,0,10">
                  <TextBlock Text="Сеть, автоподбор Mihomo и cookies" FontSize="15" FontWeight="SemiBold" Foreground="#0F172A" VerticalAlignment="Center"/>
                  <Button x:Name="BtnMihomoToggle" DockPanel.Dock="Right" Content="Запустить Mihomo" Style="{StaticResource SecondaryBtn}"/>
                </DockPanel>
                <Grid Margin="0,0,0,10">
                  <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/><ColumnDefinition Width="12"/><ColumnDefinition Width="*"/>
                  </Grid.ColumnDefinitions>
                  <StackPanel Grid.Column="0">
                    <TextBlock Text="Режим прокси" Style="{StaticResource FieldLabel}"/>
                    <ComboBox x:Name="SetProxyMode" Padding="8,5">
                      <ComboBoxItem Content="Без прокси" Tag=""/>
                      <ComboBoxItem Content="Локальный прокси (HTTP/SOCKS)" Tag="local"/>
                      <ComboBoxItem Content="Подписка Mihomo (автоподбор + cookies выкл.)" Tag="mihomo_sub"/>
                    </ComboBox>
                  </StackPanel>
                  <StackPanel Grid.Column="2">
                    <TextBlock Text="Адрес локального прокси" Style="{StaticResource FieldLabel}"/>
                    <TextBox x:Name="SetProxyUrl" Style="{StaticResource InputBox}" FontFamily="Consolas" FontSize="12"/>
                  </StackPanel>
                </Grid>

                <!-- Dedicated Mihomo Settings Panel -->
                <Border x:Name="MihomoSettingsBox" Background="#EFF6FF" BorderBrush="#BFDBFE" BorderThickness="1" CornerRadius="8" Padding="14" Margin="0,0,0,12">
                  <StackPanel>
                    <TextBlock Text="Автоподбор самого быстрого сервера Mihomo" FontWeight="SemiBold" Foreground="#1E3A8A" Margin="0,0,0,8"/>
                    <Grid Margin="0,0,0,8">
                      <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="3*"/><ColumnDefinition Width="12"/><ColumnDefinition Width="*"/>
                      </Grid.ColumnDefinitions>
                      <StackPanel Grid.Column="0">
                        <TextBlock Text="Ссылка или путь к подписке Clash/Mihomo (.yaml / URL)" Style="{StaticResource FieldLabel}"/>
                        <TextBox x:Name="SetSubUrl" Style="{StaticResource InputBox}" FontFamily="Consolas" FontSize="12"/>
                      </StackPanel>
                      <StackPanel Grid.Column="2">
                        <TextBlock Text="Шаг переключения (МБ/с)" Style="{StaticResource FieldLabel}"/>
                        <TextBox x:Name="SetProxySwitchStep" Style="{StaticResource InputBox}"/>
                      </StackPanel>
                    </Grid>
                    <CheckBox x:Name="SetBgProxySearch" Content="Фоновый поиск самого быстрого сервера по кругу (автоматическое переключение при ускорении)" Foreground="#1E3A8A" FontWeight="Medium" Margin="0,0,0,6"/>
                    <CheckBox x:Name="SetAutoMihomo" Content="Автоматически запускать Mihomo вместе со скачиванием и выключать после окончания" Foreground="#1E3A8A" FontWeight="Medium" Margin="0,0,0,6"/>
                    <CheckBox x:Name="SetSkipMihomoOnVpn" Content="При активном VPN не запускать Mihomo (выкл., если mihomo.exe добавлен в исключения VPN)" Foreground="#1E3A8A" FontWeight="Medium" Margin="0,0,0,8"/>
                    <TextBlock x:Name="TxtMihomoLive" Text="Статус Mihomo: остановлен" Foreground="#1E40AF" FontFamily="Consolas" FontSize="12" TextWrapping="Wrap"/>
                  </StackPanel>
                </Border>

                <Grid Margin="0,0,0,10">
                  <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/><ColumnDefinition Width="12"/><ColumnDefinition Width="*"/>
                  </Grid.ColumnDefinitions>
                  <StackPanel Grid.Column="0">
                    <TextBlock Text="Режим cookies" Style="{StaticResource FieldLabel}"/>
                    <ComboBox x:Name="SetCookieMode" Padding="8,5">
                      <ComboBoxItem Content="Без cookies" Tag="none"/>
                      <ComboBoxItem Content="Файл cookies.txt" Tag="file"/>
                      <ComboBoxItem Content="Из браузера" Tag="browser"/>
                    </ComboBox>
                  </StackPanel>
                  <StackPanel Grid.Column="2">
                    <TextBlock Text="Путь к cookies.txt или браузер" Style="{StaticResource FieldLabel}"/>
                    <TextBox x:Name="SetCookieVal" Style="{StaticResource InputBox}" FontFamily="Consolas" FontSize="12"/>
                  </StackPanel>
                </Grid>
                <TextBlock x:Name="TxtCookieWarn" Visibility="Collapsed" Text="В режиме подписки Mihomo cookies принудительно отключены ради безопасности аккаунта." Foreground="#B45309" FontSize="12" Margin="0,0,0,10"/>
                <Button x:Name="BtnSaveSettings" Content="Сохранить настройки" Style="{StaticResource PrimaryBtn}" HorizontalAlignment="Left"/>
              </StackPanel>
            </Border>
          </StackPanel>

          <!-- PAGE 4: COMPONENTS AUTO-UPDATER -->
          <StackPanel x:Name="PageComponents" Visibility="Collapsed">
            <Border Style="{StaticResource CardBorder}" Margin="0,0,0,16">
              <StackPanel>
                <DockPanel Margin="0,0,0,8">
                  <TextBlock Text="Автономные компоненты в папке tools" FontSize="15" FontWeight="SemiBold" Foreground="#0F172A" VerticalAlignment="Center"/>
                  <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
                    <Button x:Name="BtnCheckTools" Content="Проверить обновления" Style="{StaticResource SecondaryBtn}" Margin="0,0,8,0"/>
                    <Button x:Name="BtnUpdateAllTools" Content="Установить / обновить всё" Style="{StaticResource PrimaryBtn}"/>
                  </StackPanel>
                </DockPanel>
                <TextBlock Text="Программа сама скачивает и обновляет последние официальные сборки yt-dlp, ffmpeg (gyan.dev essentials), deno и mihomo в свою папку tools." Foreground="#64748B" FontSize="12.5" TextWrapping="Wrap" Margin="0,0,0,14"/>

                <Border Background="#F8FAFC" BorderBrush="#E2E8F0" BorderThickness="1" CornerRadius="8" Padding="14" Margin="0,0,0,10">
                  <Grid>
                    <Grid.ColumnDefinitions><ColumnDefinition Width="120"/><ColumnDefinition Width="*"/><ColumnDefinition Width="180"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                    <TextBlock Text="yt-dlp" FontWeight="SemiBold" FontSize="14" Foreground="#0F172A" VerticalAlignment="Center"/>
                    <StackPanel Grid.Column="1" VerticalAlignment="Center">
                      <TextBlock x:Name="CompYtdlpInst" Text="Установлен: —" Foreground="#0F172A" FontFamily="Consolas" FontSize="12"/>
                      <TextBlock x:Name="CompYtdlpLat" Text="Последний: —" Foreground="#64748B" FontFamily="Consolas" FontSize="11.5"/>
                    </StackPanel>
                    <TextBlock x:Name="CompYtdlpStat" Grid.Column="2" Text="Проверка..." VerticalAlignment="Center" Foreground="#475569"/>
                    <Button x:Name="BtnUpdYtdlp" Grid.Column="3" Content="Обновить" Style="{StaticResource SecondaryBtn}"/>
                  </Grid>
                </Border>

                <Border Background="#F8FAFC" BorderBrush="#E2E8F0" BorderThickness="1" CornerRadius="8" Padding="14" Margin="0,0,0,10">
                  <Grid>
                    <Grid.ColumnDefinitions><ColumnDefinition Width="120"/><ColumnDefinition Width="*"/><ColumnDefinition Width="180"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                    <TextBlock Text="ffmpeg" FontWeight="SemiBold" FontSize="14" Foreground="#0F172A" VerticalAlignment="Center"/>
                    <StackPanel Grid.Column="1" VerticalAlignment="Center">
                      <TextBlock x:Name="CompFfmpegInst" Text="Установлен: —" Foreground="#0F172A" FontFamily="Consolas" FontSize="12"/>
                      <TextBlock x:Name="CompFfmpegLat" Text="Последний: —" Foreground="#64748B" FontFamily="Consolas" FontSize="11.5"/>
                    </StackPanel>
                    <TextBlock x:Name="CompFfmpegStat" Grid.Column="2" Text="Проверка..." VerticalAlignment="Center" Foreground="#475569"/>
                    <Button x:Name="BtnUpdFfmpeg" Grid.Column="3" Content="Обновить" Style="{StaticResource SecondaryBtn}"/>
                  </Grid>
                </Border>

                <Border Background="#F8FAFC" BorderBrush="#E2E8F0" BorderThickness="1" CornerRadius="8" Padding="14" Margin="0,0,0,10">
                  <Grid>
                    <Grid.ColumnDefinitions><ColumnDefinition Width="120"/><ColumnDefinition Width="*"/><ColumnDefinition Width="180"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                    <TextBlock Text="deno (JS)" FontWeight="SemiBold" FontSize="14" Foreground="#0F172A" VerticalAlignment="Center"/>
                    <StackPanel Grid.Column="1" VerticalAlignment="Center">
                      <TextBlock x:Name="CompDenoInst" Text="Установлен: —" Foreground="#0F172A" FontFamily="Consolas" FontSize="12"/>
                      <TextBlock x:Name="CompDenoLat" Text="Последний: —" Foreground="#64748B" FontFamily="Consolas" FontSize="11.5"/>
                    </StackPanel>
                    <TextBlock x:Name="CompDenoStat" Grid.Column="2" Text="Проверка..." VerticalAlignment="Center" Foreground="#475569"/>
                    <Button x:Name="BtnUpdDeno" Grid.Column="3" Content="Обновить" Style="{StaticResource SecondaryBtn}"/>
                  </Grid>
                </Border>

                <Border Background="#F8FAFC" BorderBrush="#E2E8F0" BorderThickness="1" CornerRadius="8" Padding="14" Margin="0,0,0,14">
                  <Grid>
                    <Grid.ColumnDefinitions><ColumnDefinition Width="120"/><ColumnDefinition Width="*"/><ColumnDefinition Width="180"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                    <TextBlock Text="mihomo" FontWeight="SemiBold" FontSize="14" Foreground="#0F172A" VerticalAlignment="Center"/>
                    <StackPanel Grid.Column="1" VerticalAlignment="Center">
                      <TextBlock x:Name="CompMihomoInst" Text="Установлен: —" Foreground="#0F172A" FontFamily="Consolas" FontSize="12"/>
                      <TextBlock x:Name="CompMihomoLat" Text="Последний: —" Foreground="#64748B" FontFamily="Consolas" FontSize="11.5"/>
                    </StackPanel>
                    <TextBlock x:Name="CompMihomoStat" Grid.Column="2" Text="Проверка..." VerticalAlignment="Center" Foreground="#475569"/>
                    <Button x:Name="BtnUpdMihomo" Grid.Column="3" Content="Обновить" Style="{StaticResource SecondaryBtn}"/>
                  </Grid>
                </Border>

                <ProgressBar x:Name="CompProgBar" Height="8" Minimum="0" Maximum="100" Value="0" Foreground="#2563EB" Background="#E2E8F0" BorderThickness="0" Margin="0,0,0,8"/>
                <DockPanel>
                  <TextBlock x:Name="CompProgText" Text="Готово" Foreground="#475569" FontSize="12.5" VerticalAlignment="Center"/>
                  <Button x:Name="BtnUpdYtdlpNightly" DockPanel.Dock="Right" Content="yt-dlp Nightly" Style="{StaticResource SecondaryBtn}"/>
                </DockPanel>
              </StackPanel>
            </Border>
          </StackPanel>

          <!-- PAGE 5: TV TOOLS -->
          <!-- PAGE: DIAGNOSTICS, HARDWARE CHECK & SELF-CHECK -->
          <StackPanel x:Name="PageDiag" Visibility="Collapsed">
            <Border Style="{StaticResource CardBorder}" Margin="0,0,0,16">
              <StackPanel>
                <TextBlock Text="Проверка возможностей компьютера" FontSize="15" FontWeight="SemiBold" Foreground="#0F172A" Margin="0,0,0,8"/>
                <TextBlock x:Name="TxtHwSummary" Text="Анализирую процессор, ОЗУ, видеокарту и свободное место..." Foreground="#334155" FontFamily="Consolas" FontSize="12" TextWrapping="Wrap" Margin="0,0,0,12"/>
                <TextBlock x:Name="TxtHwRecommend" Text="" Foreground="#1E40AF" FontSize="12.5" TextWrapping="Wrap" Margin="0,0,0,12"/>
                <StackPanel Orientation="Horizontal">
                  <Button x:Name="BtnRescanHw" Content="Перепроверить железо" Style="{StaticResource SecondaryBtn}" Margin="0,0,10,0"/>
                  <Button x:Name="BtnApplyHwTune" Content="Применить оптимальные настройки" Style="{StaticResource PrimaryBtn}"/>
                </StackPanel>
              </StackPanel>
            </Border>

            <Border Style="{StaticResource CardBorder}">
              <StackPanel>
                <TextBlock Text="Самопроверка компонентов и готовности" FontSize="15" FontWeight="SemiBold" Foreground="#0F172A" Margin="0,0,0,6"/>
                <TextBlock Text="Проверяет yt-dlp, ffmpeg, deno, Mihomo, защиту cookies, доступность папки, свободное место и иконку приложения. При проблемах показывает предупреждение и инструкцию по исправлению." Foreground="#64748B" TextWrapping="Wrap" Margin="0,0,0,12"/>
                <ListView x:Name="LvSelfCheck" MinHeight="220" MaxHeight="360" Margin="0,0,0,12" BorderBrush="#E2E8F0">
                  <ListView.View>
                    <GridView>
                      <GridViewColumn Header="Компонент" Width="170" DisplayMemberBinding="{Binding Name}"/>
                      <GridViewColumn Header="Статус" Width="105" DisplayMemberBinding="{Binding Status}"/>
                      <GridViewColumn Header="Детали" Width="250" DisplayMemberBinding="{Binding Detail}"/>
                      <GridViewColumn Header="Как исправить" Width="380" DisplayMemberBinding="{Binding Fix}"/>
                    </GridView>
                  </ListView.View>
                </ListView>
                <StackPanel Orientation="Horizontal">
                  <Button x:Name="BtnRunSelfCheck" Content="Запустить самопроверку" Style="{StaticResource PrimaryBtn}" Margin="0,0,10,0"/>
                  <Button x:Name="BtnAutoFixChecks" Content="Исправить автоматически" Style="{StaticResource SecondaryBtn}"/>
                </StackPanel>
              </StackPanel>
            </Border>
          </StackPanel>

          <StackPanel x:Name="PageTools" Visibility="Collapsed">
            <Border Style="{StaticResource CardBorder}" Margin="0,0,0,16">
              <StackPanel>
                <TextBlock Text="Быстрый ремонт видео для Samsung PS50C490" FontSize="15" FontWeight="SemiBold" Foreground="#0F172A" Margin="0,0,0,8"/>
                <TextBlock Text="Перепаковка без перекодирования (~20 секунд). Исходный файл не удаляется. Исправляет проблему FFmpeg 9.0 (mvhd v1 на видео длиннее 190.2 с)." Foreground="#64748B" TextWrapping="Wrap" Margin="0,0,0,14"/>
                <StackPanel Orientation="Horizontal" Margin="0,0,0,10">
                  <Button x:Name="BtnRepairMkv" Content="Перепаковать в MKV (рекомендуется)" Style="{StaticResource PrimaryBtn}" Margin="0,0,10,0"/>
                  <Button x:Name="BtnRepairMp4" Content="Починить MP4 (-movie_timescale 1000)" Style="{StaticResource SecondaryBtn}"/>
                </StackPanel>
                <TextBlock x:Name="TxtRepairStatus" Text="" Foreground="#475569" FontFamily="Consolas" FontSize="12" TextWrapping="Wrap"/>
              </StackPanel>
            </Border>
            <Border Style="{StaticResource CardBorder}">
              <StackPanel>
                <TextBlock Text="Ярлык с иконкой и совместимость" FontSize="15" FontWeight="SemiBold" Foreground="#0F172A" Margin="0,0,0,8"/>
                <TextBlock Text="Создайте ярлык «Качаем» на рабочем столе — ему автоматически назначается выбранная иконка #5 «Буква К» (tools\kachaem.ico) вместо стандартного значка .bat. Настройки едины с youtube_tv_downloader.bat v3.39 и Android 1.11." Foreground="#64748B" TextWrapping="Wrap" Margin="0,0,0,12"/>
                <StackPanel Orientation="Horizontal">
                  <Button x:Name="BtnCreateShortcut" Content="Создать ярлык «Качаем»" Style="{StaticResource SecondaryBtn}" Margin="0,0,10,0"/>
                  <Button x:Name="BtnOpenToolsDir" Content="Открыть папку tools" Style="{StaticResource SecondaryBtn}"/>
                </StackPanel>
              </StackPanel>
            </Border>
          </StackPanel>

        </Grid>
      </ScrollViewer>

      <Border Grid.Row="2" Background="#FFFFFF" BorderBrush="#E2E8F0" BorderThickness="0,1,0,0" Padding="24,0">
        <DockPanel>
          <TextBlock x:Name="FooterStatus" Text="Готово" Foreground="#475569" FontSize="12" VerticalAlignment="Center"/>
          <TextBlock x:Name="FooterVersion" DockPanel.Dock="Right" Text="Качаем 2.13 · CLI v3.39 · Android 1.11" Foreground="#94A3B8" FontSize="12" VerticalAlignment="Center" HorizontalAlignment="Right"/>
        </DockPanel>
      </Border>
    </Grid>
  </Grid>
</Window>
'@

$reader = New-Object System.Xml.XmlNodeReader ([xml]$xamlString)
$window = [Windows.Markup.XamlReader]::Load($reader)

function Get-Ctl([string]$name) { return $window.FindName($name) }

$navQueue       = Get-Ctl "NavQueue"
$navProfiles    = Get-Ctl "NavProfiles"
$navSettings    = Get-Ctl "NavSettings"
$navComponents  = Get-Ctl "NavComponents"
$navDiag        = Get-Ctl "NavDiag"
$navTools       = Get-Ctl "NavTools"
$pageQueue      = Get-Ctl "PageQueue"
$pageProfiles   = Get-Ctl "PageProfiles"
$pageSettings   = Get-Ctl "PageSettings"
$pageComponents = Get-Ctl "PageComponents"
$pageDiag       = Get-Ctl "PageDiag"
$pageTools      = Get-Ctl "PageTools"
$headerTitle    = Get-Ctl "HeaderTitle"
$headerMeta     = Get-Ctl "HeaderMeta"
$sideToolSum    = Get-Ctl "SideToolSummary"
$sideMihomoSum  = Get-Ctl "SideMihomoSummary"
$footerStatus   = Get-Ctl "FooterStatus"

$script:cfg = Load-AppSettings
$script:brushConverter = New-Object System.Windows.Media.BrushConverter
function Get-Brush([string]$hex) { return $script:brushConverter.ConvertFromString($hex) }

function Ensure-KachaemIcon {
    $icoPath = Join-Path $script:toolsDir "kachaem.ico"
    $icoMark = Join-Path $script:toolsDir "kachaem_icon.id"
    $wantId = "compass_k"
    $customIco = Get-ChildItem -LiteralPath $script:scriptDir -Filter "kachaem_*.ico" -File -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($customIco) {
        try {
            Copy-Item -LiteralPath $customIco.FullName -Destination $icoPath -Force
            [System.IO.File]::WriteAllText($icoMark, $customIco.BaseName)
        } catch {}
    }
    $curMark = ""
    if (Test-Path -LiteralPath $icoMark) {
        try { $curMark = ([System.IO.File]::ReadAllText($icoMark)).Trim() } catch {}
    }
    if ((-not (Test-Path -LiteralPath $icoPath)) -or ((-not $customIco) -and $curMark -ne $wantId)) {
        try {
            $sizes = @(64, 128)
            $pngList = New-Object System.Collections.Generic.List[byte[]]
            foreach ($sz in $sizes) {
                $bmp = New-Object System.Drawing.Bitmap($sz, $sz)
                $g = [System.Drawing.Graphics]::FromImage($bmp)
                $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
                $g.Clear([System.Drawing.Color]::Transparent)
                $bgBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 30, 41, 59))
                $r = [int]($sz * 0.24)
                $path = New-Object System.Drawing.Drawing2D.GraphicsPath
                $d = $r * 2
                $path.AddArc(0, 0, $d, $d, 180, 90)
                $path.AddArc($sz - $d, 0, $d, $d, 270, 90)
                $path.AddArc($sz - $d, $sz - $d, $d, $d, 0, 90)
                $path.AddArc(0, $sz - $d, $d, $d, 90, 90)
                $path.CloseFigure()
                $g.FillPath($bgBrush, $path)

                # Icon #5: compass_k monogram "K"
                $stemW = [single]([Math]::Max(4, $sz * 0.125))
                $whitePen = New-Object System.Drawing.Pen([System.Drawing.Color]::White, $stemW)
                $whitePen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
                $whitePen.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
                $bluePen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(255, 96, 165, 250), [single]([Math]::Max(4, $sz * 0.118)))
                $bluePen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
                $bluePen.EndCap = [System.Drawing.Drawing2D.LineCap]::Round

                $sx = [single]($sz * 0.30)
                $g.DrawLine($whitePen, $sx, [single]($sz * 0.28), $sx, [single]($sz * 0.72))
                $g.DrawLine($bluePen, [single]($sz * 0.36), [single]($sz * 0.50), [single]($sz * 0.64), [single]($sz * 0.27))
                $g.DrawLine($whitePen, [single]($sz * 0.36), [single]($sz * 0.50), [single]($sz * 0.64), [single]($sz * 0.73))

                $dotBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 59, 130, 246))
                $dr = [single]($sz * 0.125)
                $g.FillEllipse($dotBrush, [single]($sz * 0.67), [single]($sz * 0.66), $dr, $dr)

                $ms = New-Object System.IO.MemoryStream
                $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
                $pngList.Add($ms.ToArray())
                $ms.Dispose(); $dotBrush.Dispose(); $bluePen.Dispose(); $whitePen.Dispose(); $path.Dispose(); $bgBrush.Dispose(); $g.Dispose(); $bmp.Dispose()
            }
            $fs = [System.IO.File]::Create($icoPath)
            $bw = New-Object System.IO.BinaryWriter($fs)
            $bw.Write([uint16]0); $bw.Write([uint16]1); $bw.Write([uint16]$sizes.Count)
            $off = 6 + (16 * $sizes.Count)
            for ($i = 0; $i -lt $sizes.Count; $i++) {
                $s = $sizes[$i]
                $bytes = $pngList[$i]
                $bw.Write([byte]($(if ($s -ge 256) { 0 } else { $s })))
                $bw.Write([byte]($(if ($s -ge 256) { 0 } else { $s })))
                $bw.Write([byte]0); $bw.Write([byte]0)
                $bw.Write([uint16]1); $bw.Write([uint16]32)
                $bw.Write([uint32]$bytes.Length); $bw.Write([uint32]$off)
                $off += $bytes.Length
            }
            foreach ($bytes in $pngList) { $bw.Write($bytes) }
            $bw.Flush(); $bw.Close(); $fs.Dispose()
            [System.IO.File]::WriteAllText($icoMark, $wantId)
        } catch {}
    }
    if (Test-Path -LiteralPath $icoPath) {
        $script:appIconPath = $icoPath
        try {
            $bi = New-Object System.Windows.Media.Imaging.BitmapImage
            $bi.BeginInit()
            $bi.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
            $bi.UriSource = New-Object System.Uri($icoPath)
            $bi.EndInit()
            $bi.Freeze()
            $window.Icon = $bi
        } catch {}
    }
}

function Get-HardwareCapabilities {
    $cpuName = "Не определён"; $cores = 2; $threads = [Environment]::ProcessorCount
    $ramGb = 8.0; $gpuName = "Стандартный"; $freeGb = 0.0
    $hwEnc = @()
    try {
        $cpu = Get-CimInstance -ClassName Win32_Processor -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($cpu) {
            if ($cpu.Name) { $cpuName = ($cpu.Name -replace '\s+', ' ').Trim() }
            if ($cpu.NumberOfCores) { $cores = [int]$cpu.NumberOfCores }
            if ($cpu.NumberOfLogicalProcessors) { $threads = [int]$cpu.NumberOfLogicalProcessors }
        }
    } catch {}
    try {
        $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($cs -and $cs.TotalPhysicalMemory) { $ramGb = [Math]::Round([double]$cs.TotalPhysicalMemory / 1GB, 1) }
    } catch {}
    try {
        $gpus = @(Get-CimInstance -ClassName Win32_VideoController -ErrorAction SilentlyContinue | Where-Object { $_.Name })
        if ($gpus.Count -gt 0) { $gpuName = ($gpus | ForEach-Object { $_.Name }) -join ", " }
    } catch {}
    try {
        $root = [System.IO.Path]::GetPathRoot($script:cfg.OutDir)
        if ($root) {
            $di = New-Object System.IO.DriveInfo($root)
            if ($di.IsReady) { $freeGb = [Math]::Round($di.AvailableFreeSpace / 1GB, 1) }
        }
    } catch {}
    $ff = Find-LocalTool "ffmpeg.exe"
    if ($ff) {
        try {
            $encOut = & $ff -hide_banner -encoders 2>&1 | Out-String
            if ($encOut -match "h264_nvenc") { $hwEnc += "nvenc" }
            if ($encOut -match "h264_amf")   { $hwEnc += "amf" }
            if ($encOut -match "h264_qsv")   { $hwEnc += "qsv" }
        } catch {}
    }
    $recEnc = if ($hwEnc -contains "nvenc" -and $gpuName -match "NVIDIA") { "nvenc" }
              elseif ($hwEnc -contains "amf" -and $gpuName -match "AMD|Radeon") { "amf" }
              elseif ($hwEnc -contains "qsv" -and $gpuName -match "Intel") { "qsv" }
              else { "cpu" }
    $recPar = if ($ramGb -ge 16 -and $threads -ge 8) { 3 } elseif ($ramGb -ge 8 -and $threads -ge 4) { 2 } else { 1 }
    $recFrag = if ($threads -ge 8) { 6 } elseif ($threads -ge 4) { 4 } else { 2 }
    $recPreset = if ($threads -ge 8) { "veryfast" } else { "superfast" }
    $recLowPower = ($threads -le 6 -or $ramGb -lt 12)
    return [PSCustomObject]@{
        CpuName = $cpuName; Cores = $cores; Threads = $threads; RamGb = $ramGb
        GpuName = $gpuName; FreeGb = $freeGb; HwEncoders = ($hwEnc -join ", ")
        RecEncoder = $recEnc; RecParallel = $recPar; RecFragments = $recFrag
        RecPreset = $recPreset; RecLowPower = $recLowPower
    }
}

function Refresh-HardwareUI {
    $script:hwInfo = Get-HardwareCapabilities
    $h = $script:hwInfo
    $encTxt = if ($h.HwEncoders) { $h.HwEncoders } else { "нет (только CPU)" }
    (Get-Ctl "TxtHwSummary").Text = "CPU: $($h.CpuName) ($($h.Cores) ядер / $($h.Threads) потоков)`nОЗУ: $($h.RamGb) ГБ | Видео: $($h.GpuName)`nСвободно на диске: $($h.FreeGb) ГБ | Аппаратные энкодеры: $encTxt"
    (Get-Ctl "TxtHwRecommend").Text = "Рекомендуемые настройки под это железо: энкодер $($h.RecEncoder.ToUpper()), пресет $($h.RecPreset), потоков загрузки: $($h.RecParallel), фрагменты -N $($h.RecFragments), бережный режим: $(if($h.RecLowPower){'ВКЛ'}else{'ВЫКЛ'})."
}

function Invoke-SelfCheck {
    $lv = Get-Ctl "LvSelfCheck"
    $lv.Items.Clear()
    $rows = New-Object System.Collections.Generic.List[object]

    foreach ($spec in @(
        @{ Name="yt-dlp.exe"; Exe="yt-dlp.exe"; Arg="--version"; Fix="Откройте «Компоненты и обновления» и нажмите «Установить / обновить всё»." },
        @{ Name="ffmpeg.exe"; Exe="ffmpeg.exe"; Arg="-version";  Fix="Откройте «Компоненты и обновления» и обновите ffmpeg (essentials_build)." },
        @{ Name="ffprobe.exe"; Exe="ffprobe.exe"; Arg="-version"; Fix="Установите ffmpeg через «Компоненты и обновления» — ffprobe ставится вместе с ним." },
        @{ Name="deno.exe"; Exe="deno.exe"; Arg="--version"; Fix="Откройте «Компоненты и обновления» и установите deno (JS-среда для YouTube)." }
    )) {
        $p = Find-LocalTool $spec.Exe
        if (-not $p) {
            $rows.Add([PSCustomObject]@{ Name=$spec.Name; Status="Ошибка"; Detail="Файл не найден в tools\"; Fix=$spec.Fix })
        } else {
            try {
                $v = (& $p $spec.Arg 2>&1 | Select-Object -First 1)
                $rows.Add([PSCustomObject]@{ Name=$spec.Name; Status="OK"; Detail=([string]$v).Trim(); Fix="Работает штатно" })
            } catch {
                $rows.Add([PSCustomObject]@{ Name=$spec.Name; Status="Ошибка"; Detail="Не удалось запустить файл"; Fix=$spec.Fix })
            }
        }
    }

    # Mihomo & cookies safety check
    $mhPath = Find-LocalTool "mihomo.exe"
    if ($script:cfg.ProxyMode -eq "mihomo_sub") {
        if (-not $mhPath) {
            $rows.Add([PSCustomObject]@{ Name="Mihomo (прокси)"; Status="Ошибка"; Detail="mihomo.exe не найден"; Fix="Установите mihomo на вкладке «Компоненты и обновления»." })
        } elseif (-not $script:cfg.SubUrl) {
            $rows.Add([PSCustomObject]@{ Name="Mihomo (подписка)"; Status="Внимание"; Detail="Не указана ссылка на подписку"; Fix="Откройте «Настройки и Mihomo» и вставьте URL/путь к .yaml подписке." })
        } elseif ($script:mihomoSession) {
            $rows.Add([PSCustomObject]@{ Name="Mihomo (движок)"; Status="OK"; Detail="Запущен и готов (авто-остановка вкл.)"; Fix="Работает штатно" })
        } else {
            $okTxt = if ($script:cfg.AutoMihomoLifecycle -ne $false) { "Остановлен (запустится сам при загрузке)" } else { "Остановлен (автозапуск выкл.)" }
            $rows.Add([PSCustomObject]@{ Name="Mihomo (движок)"; Status="OK"; Detail=$okTxt; Fix="Нажмите «Запустить Mihomo» или просто добавьте видео в очередь." })
        }
        $ckOk = ($script:cfg.CookieMode -eq "none" -and -not $script:cfg.CookieFile -and -not $script:cfg.CookieBrowser)
        $rows.Add([PSCustomObject]@{
            Name="Защита cookies"
            Status=$(if ($ckOk) { "OK" } else { "Внимание" })
            Detail=$(if ($ckOk) { "Cookies отключены при Mihomo" } else { "Обнаружены активные cookies!" })
            Fix=$(if ($ckOk) { "Безопасно" } else { "Нажмите «Исправить автоматически», чтобы принудительно очистить cookies." })
        })
    } else {
        $rows.Add([PSCustomObject]@{ Name="Mihomo (прокси)"; Status="OK"; Detail="Режим подписки не выбран"; Fix="Не требуется (при желании включите в «Настройки и Mihomo»)." })
    }

    # Output folder & free disk
    $outOk = $false
    $freeTxt = ""
    try {
        if (-not (Test-Path -LiteralPath $script:cfg.OutDir)) { New-Item -ItemType Directory -Path $script:cfg.OutDir -Force | Out-Null }
        $probeFile = Join-Path $script:cfg.OutDir ".kachaem_write_test.tmp"
        [System.IO.File]::WriteAllText($probeFile, "ok")
        Remove-Item -LiteralPath $probeFile -Force -ErrorAction SilentlyContinue
        $outOk = $true
        $root = [System.IO.Path]::GetPathRoot($script:cfg.OutDir)
        if ($root) {
            $di = New-Object System.IO.DriveInfo($root)
            if ($di.IsReady) {
                $fg = [Math]::Round($di.AvailableFreeSpace / 1GB, 1)
                $freeTxt = "$fg ГБ свободно"
                if ($fg -lt 3.0) {
                    $rows.Add([PSCustomObject]@{ Name="Свободное место"; Status="Внимание"; Detail=$freeTxt; Fix="Освободите место или выберите другой диск в «Настройки и Mihomo»." })
                } else {
                    $rows.Add([PSCustomObject]@{ Name="Свободное место"; Status="OK"; Detail=$freeTxt; Fix="Достаточно для загрузки" })
                }
            }
        }
    } catch {}
    $rows.Add([PSCustomObject]@{
        Name="Папка сохранения"
        Status=$(if ($outOk) { "OK" } else { "Ошибка" })
        Detail=$(if ($outOk) { $script:cfg.OutDir } else { "Нет прав на запись" })
        Fix=$(if ($outOk) { "Готово к сохранению" } else { "Выберите другую папку (например, Загрузки) в разделе «Настройки и Mihomo»." })
    })

    # Icon check
    $icoOk = ($script:appIconPath -and (Test-Path -LiteralPath $script:appIconPath))
    $rows.Add([PSCustomObject]@{
        Name="Иконка «Качаем»"
        Status=$(if ($icoOk) { "OK" } else { "Внимание" })
        Detail=$(if ($icoOk) { "tools\kachaem.ico подключена" } else { "Не создана" })
        Fix=$(if ($icoOk) { "Отображается в окне и ярлыке" } else { "Нажмите «Исправить автоматически» — программа пересоздаст tools\kachaem.ico." })
    })

    foreach ($r in $rows) { [void]$lv.Items.Add($r) }
}

function Switch-Page([string]$key) {
    $pages = @{ queue=$pageQueue; profiles=$pageProfiles; settings=$pageSettings; components=$pageComponents; diag=$pageDiag; tools=$pageTools }
    $navs  = @{ queue=$navQueue;  profiles=$navProfiles;  settings=$navSettings;  components=$navComponents;  diag=$navDiag;  tools=$navTools }
    $titles = @{
        queue = "Загрузка и пакет"
        profiles = "Профили и аудио"
        settings = "Настройки и Mihomo"
        components = "Компоненты и обновления"
        diag = "Диагностика и железо"
        tools = "Инструменты ТВ"
    }
    foreach ($k in $pages.Keys) {
        $pages[$k].Visibility = if ($k -eq $key) { "Visible" } else { "Collapsed" }
        $navs[$k].Background = Get-Brush $(if ($k -eq $key) { "#EFF6FF" } else { "Transparent" })
        $navs[$k].Foreground = Get-Brush $(if ($k -eq $key) { "#1D4ED8" } else { "#475569" })
    }
    $headerTitle.Text = $titles[$key]
    if ($key -eq "diag") { Refresh-HardwareUI; Invoke-SelfCheck }
}

$navQueue.Add_Click({ Switch-Page "queue" })
$navProfiles.Add_Click({ Switch-Page "profiles" })
$navSettings.Add_Click({ Switch-Page "settings" })
$navComponents.Add_Click({ Switch-Page "components" })
$navDiag.Add_Click({ Switch-Page "diag" })
$navTools.Add_Click({ Switch-Page "tools" })
Ensure-KachaemIcon
Switch-Page "queue"

# Dynamic bitrate wiring for Create Profile, Edit Profile, and Staged Item Editor
(Get-Ctl "NpAudioCodec").Add_SelectionChanged({
    $it = (Get-Ctl "NpAudioCodec").SelectedItem
    $c = if ($it) { [string]$it.Tag } else { "auto" }
    Set-AudioBitrateCombo (Get-Ctl "NpAudioBitrate") $c 0
})
(Get-Ctl "EpAudioCodec").Add_SelectionChanged({
    $it = (Get-Ctl "EpAudioCodec").SelectedItem
    $c = if ($it) { [string]$it.Tag } else { "auto" }
    Set-AudioBitrateCombo (Get-Ctl "EpAudioBitrate") $c 0
})
(Get-Ctl "EdAudioCodec").Add_SelectionChanged({
    $it = (Get-Ctl "EdAudioCodec").SelectedItem
    $c = if ($it) { [string]$it.Tag } else { "auto" }
    Set-AudioBitrateCombo (Get-Ctl "EdAudioBitrate") $c 0
})
Set-AudioBitrateCombo (Get-Ctl "NpAudioBitrate") "auto" 0
Set-AudioBitrateCombo (Get-Ctl "EpAudioBitrate") "auto" 0
Set-AudioBitrateCombo (Get-Ctl "EdAudioBitrate") "auto" 0
(Get-Ctl "StreamAudioCodec").Add_SelectionChanged({
    $it = (Get-Ctl "StreamAudioCodec").SelectedItem
    $c = if ($it) { [string]$it.Tag } else { "auto" }
    Set-AudioBitrateCombo (Get-Ctl "StreamAudioBitrate") $c 0
})
Set-AudioBitrateCombo (Get-Ctl "StreamAudioBitrate") "auto" 0
(Get-Ctl "ChkStreamConvert").Add_Checked({ (Get-Ctl "StreamConvertOpts").Visibility = "Visible" })
(Get-Ctl "ChkStreamConvert").Add_Unchecked({ (Get-Ctl "StreamConvertOpts").Visibility = "Collapsed" })

function Refresh-ProfilesUI {
    $all = Get-MergedProfiles $script:cfg
    $cmb = Get-Ctl "CmbQueueProfile"
    $edCmb = Get-Ctl "EdProfile"
    $prCmb = Get-Ctl "CmbProbeProfile"
    $prevId = if ($cmb.SelectedItem) { [string]$cmb.SelectedItem.Tag } else { [string]$script:cfg.ActiveProfile }
    $cmb.Items.Clear()
    $edCmb.Items.Clear()
    $prCmb.Items.Clear()
    $lv = Get-Ctl "LvProfiles"
    $lv.Items.Clear()
    $activeName = "—"
    foreach ($p in $all) {
        $ci = New-Object System.Windows.Controls.ComboBoxItem
        $ci.Content = $p.Name; $ci.Tag = $p.Id
        [void]$cmb.Items.Add($ci)
        if ($p.Id -eq $prevId) { $cmb.SelectedItem = $ci }
        $ci2 = New-Object System.Windows.Controls.ComboBoxItem
        $ci2.Content = $p.Name; $ci2.Tag = $p.Id
        [void]$edCmb.Items.Add($ci2)
        $ci3 = New-Object System.Windows.Controls.ComboBoxItem
        $ci3.Content = $p.Name; $ci3.Tag = $p.Id
        [void]$prCmb.Items.Add($ci3)
        if ($p.Id -eq $script:cfg.ActiveProfile) { $prCmb.SelectedItem = $ci3 }
        $isAct = ($p.Id -eq $script:cfg.ActiveProfile)
        if ($isAct) { $activeName = $p.Name }
        $qTxt = if ($p.AudioOnly) { $af = ([string]$p.AudioFormat).ToUpper(); if ($af) { $af } else { "MP3" } } elseif ($p.TargetHeight -gt 0) { "$($p.TargetHeight)p / $(if($p.MaxFps -gt 0){"$($p.MaxFps)fps"}else{"любой"})" } else { "МАКС" }
        $ac = if ($p.AudioCodec) { [string]$p.AudioCodec } else { "auto" }
        $ab = if ($p.AudioBitrate) { [int]$p.AudioBitrate } else { 0 }
        $row = [PSCustomObject]@{
            Id = $p.Id; BuiltIn = [bool]$p.BuiltIn; Name = $p.Name
            QualityText = $qTxt; FormatText = ([string]$p.OutputContainer).ToUpper()
            AudioText = (Format-AudioSpecLabel $ac $ab)
            PolicyText = (Get-PolicyText $p)
            LimitText = if ($p.MaxFileGB -gt 0) { "<= $($p.MaxFileGB) ГБ" } else { "—" }
            ActiveText = if ($isAct) { "Активен" } else { "" }
        }
        [void]$lv.Items.Add($row)
    }
    if (-not $cmb.SelectedItem -and $cmb.Items.Count -gt 0) { $cmb.SelectedIndex = 0 }
    $headerMeta.Text = "Профиль: $activeName"
}

(Get-Ctl "LvProfiles").Add_SelectionChanged({
    $sel = (Get-Ctl "LvProfiles").SelectedItem
    if (-not $sel) { return }
    $all = Get-MergedProfiles $script:cfg
    $p = $all | Where-Object { $_.Id -eq $sel.Id } | Select-Object -First 1
    if (-not $p) { return }
    (Get-Ctl "TxtEditProfTitle").Text = "Редактирование: $($p.Name)"
    Select-ComboByTag (Get-Ctl "EpPolicy") ([string]$p.ConvertPolicy)
    Select-ComboByTag (Get-Ctl "EpFormat") ([string]$p.OutputContainer)
    Select-ComboByTag (Get-Ctl "EpHeight") ([string]$p.TargetHeight)
    Select-ComboByTag (Get-Ctl "EpFps") ([string]$p.MaxFps)
    $ac = if ($p.AudioCodec) { [string]$p.AudioCodec } else { "auto" }
    $ab = if ($p.AudioBitrate) { [int]$p.AudioBitrate } else { 0 }
    Select-ComboByTag (Get-Ctl "EpAudioCodec") $ac
    Set-AudioBitrateCombo (Get-Ctl "EpAudioBitrate") $ac $ab
    (Get-Ctl "EpLimit").Text = [string]$p.MaxFileGB
    (Get-Ctl "EpArgs").Text = [string]$p.CustomArgs
})

(Get-Ctl "BtnSaveProfEdit").Add_Click({
    $sel = (Get-Ctl "LvProfiles").SelectedItem
    if (-not $sel) { Set-Toast "Сначала выберите профиль в таблице"; return }
    $pol = [string](Get-Ctl "EpPolicy").SelectedItem.Tag
    $cont = [string](Get-Ctl "EpFormat").SelectedItem.Tag
    $h = [int](Get-Ctl "EpHeight").SelectedItem.Tag
    $fps = [int](Get-Ctl "EpFps").SelectedItem.Tag
    $ac = [string](Get-Ctl "EpAudioCodec").SelectedItem.Tag
    $ab = [int](Get-Ctl "EpAudioBitrate").SelectedItem.Tag
    $lim = 0.0
    [void][double]::TryParse(((Get-Ctl "EpLimit").Text.Trim().Replace(',', '.')), [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$lim)
    $argsTxt = (Get-Ctl "EpArgs").Text.Trim()

    if ($sel.BuiltIn) {
        if (-not $script:cfg.ProfileOverrides) {
            $script:cfg | Add-Member -NotePropertyName ProfileOverrides -NotePropertyValue ([PSCustomObject]@{}) -Force
        }
        $ov = [PSCustomObject]@{
            ConvertPolicy = $pol; OutputContainer = $cont; TargetHeight = $h; MaxFps = $fps
            AudioCodec = $ac; AudioBitrate = $ab; MaxFileGB = [Math]::Max(0, $lim); CustomArgs = $argsTxt
        }
        if ($sel.Id -eq "legacy_tv_x264") {
            if ($cont -in @("mkv", "mp4")) { $script:cfg.LegacyTvContainer = $cont }
            $script:cfg.LegacyTvMaxGB = [Math]::Max(0, $lim)
        }
        $script:cfg.ProfileOverrides | Add-Member -NotePropertyName ([string]$sel.Id) -NotePropertyValue $ov -Force
    } else {
        foreach ($cp in @($script:cfg.CustomProfiles)) {
            if ($cp.Id -eq $sel.Id) {
                $cp.ConvertPolicy = $pol; $cp.OutputContainer = $cont; $cp.TargetHeight = $h; $cp.MaxFps = $fps
                $cp | Add-Member -NotePropertyName AudioCodec -NotePropertyValue $ac -Force
                $cp | Add-Member -NotePropertyName AudioBitrate -NotePropertyValue $ab -Force
                $cp.MaxFileGB = [Math]::Max(0, $lim); $cp.StrictMaxSize = ($lim -gt 0); $cp.CustomArgs = $argsTxt
                $cp.TvMode = (-not $cp.AudioOnly -and $pol -ne "never")
            }
        }
    }
    Save-AppSettings $script:cfg
    Refresh-ProfilesUI
    Set-Toast "Профиль «$($sel.Name)» сохранён"
})

function Refresh-SettingsUI {
    (Get-Ctl "SetOutDir").Text = [string]$script:cfg.OutDir
    (Get-Ctl "SetArchiveFile").Text = [string]$script:cfg.ArchiveFile
    (Get-Ctl "SetFragments").Text = [string]$script:cfg.Fragments
    (Get-Ctl "SetParallel").Text = [string]$script:cfg.MaxParallel
    (Get-Ctl "SetUseArchive").IsChecked = [bool]$script:cfg.UseArchive
    (Get-Ctl "SetEmbedSubs").IsChecked = [bool]$script:cfg.EmbedSubs
    (Get-Ctl "SetEmbedThumb").IsChecked = [bool]$script:cfg.EmbedThumbnail
    (Get-Ctl "SetEmbedMeta").IsChecked = [bool]$script:cfg.EmbedMetadata
    (Get-Ctl "SetAutoUpdate").IsChecked = [bool]$script:cfg.AutoUpdateTools
    (Get-Ctl "SetSubLangs").Text = [string]$script:cfg.SubLangs
    (Get-Ctl "SetCustomArgs").Text = [string]$script:cfg.CustomArgs
    (Get-Ctl "SetProxyUrl").Text = [string]$script:cfg.ProxyUrl
    (Get-Ctl "SetSubUrl").Text = [string]$script:cfg.SubUrl
    (Get-Ctl "SetProxySwitchStep").Text = [string]$script:cfg.ProxySwitchStep
    (Get-Ctl "SetBgProxySearch").IsChecked = ($script:cfg.BgProxySearch -ne $false)
    (Get-Ctl "SetAutoMihomo").IsChecked = ($script:cfg.AutoMihomoLifecycle -ne $false)
    (Get-Ctl "SetSkipMihomoOnVpn").IsChecked = ($script:cfg.SkipMihomoOnVpn -ne $false)
    (Get-Ctl "SetCookieVal").Text = if ($script:cfg.CookieMode -eq "browser") { [string]$script:cfg.CookieBrowser } else { [string]$script:cfg.CookieFile }

    (Get-Ctl "ChkArchive").IsChecked = [bool]$script:cfg.UseArchive
    (Get-Ctl "ChkSubs").IsChecked = [bool]$script:cfg.EmbedSubs
    (Get-Ctl "ChkThumb").IsChecked = [bool]$script:cfg.EmbedThumbnail
    (Get-Ctl "ChkMeta").IsChecked = [bool]$script:cfg.EmbedMetadata

    Select-ComboByTag (Get-Ctl "SetSponsor") ([string]$script:cfg.SponsorBlockMode)
    Select-ComboByTag (Get-Ctl "SetProxyMode") ([string]$script:cfg.ProxyMode)
    Select-ComboByTag (Get-Ctl "SetCookieMode") ([string]$script:cfg.CookieMode)
    $lam = if ($script:cfg.LinkActionMode -eq "prompt") { "prompt" } else { "auto" }
    Select-ComboByTag (Get-Ctl "SetLinkActionMode") $lam
    (Get-Ctl "SetSubfolderTpl").Text = if ($null -ne $script:cfg.SubfolderTemplate) { [string]$script:cfg.SubfolderTemplate } else { "{channel}" }
    (Get-Ctl "SetFilenameTpl").Text = if ($script:cfg.FilenameTemplate) { [string]$script:cfg.FilenameTemplate } else { "{date} - {title}" }
    (Get-Ctl "SetCleanTitle").IsChecked = ($script:cfg.CleanTitle -ne $false)
    (Get-Ctl "BtnAddQueue").Content = if ($lam -eq "prompt") { "Выбрать поток / профиль" } else { "Скачать сразу" }
    Update-NamingPreviewUI
    (Get-Ctl "CmbQueueSponsor").SelectedIndex = 0
    Update-CookieLockUI
}

function Update-NamingPreviewUI {
    $tmpCfg = [PSCustomObject]@{
        SubfolderTemplate = (Get-Ctl "SetSubfolderTpl").Text
        FilenameTemplate  = (Get-Ctl "SetFilenameTpl").Text
        CleanTitle        = [bool](Get-Ctl "SetCleanTitle").IsChecked
    }
    (Get-Ctl "TxtNamingPreview").Text = "Предпросмотр: " + (Get-NamingPreview $tmpCfg)
}
(Get-Ctl "SetSubfolderTpl").Add_TextChanged({ Update-NamingPreviewUI })
(Get-Ctl "SetFilenameTpl").Add_TextChanged({ Update-NamingPreviewUI })
(Get-Ctl "SetCleanTitle").Add_Checked({ Update-NamingPreviewUI })
(Get-Ctl "SetCleanTitle").Add_Unchecked({ Update-NamingPreviewUI })
(Get-Ctl "BtnSubCh").Add_Click({ (Get-Ctl "SetSubfolderTpl").Text = "{channel}" })
(Get-Ctl "BtnSubChPl").Add_Click({ (Get-Ctl "SetSubfolderTpl").Text = "{channel}/{playlist}" })
(Get-Ctl "BtnSubNone").Add_Click({ (Get-Ctl "SetSubfolderTpl").Text = "" })
foreach ($tokBtn in @(
    @("BtnTokDate", "{date}"), @("BtnTokTitle", "{title}"), @("BtnTokChannel", "{channel}"),
    @("BtnTokUploader", "{uploader}"), @("BtnTokYear", "{year}"), @("BtnTokId", "{id}"), @("BtnTokRes", "{res}")
)) {
    $bName = $tokBtn[0]; $tokVal = $tokBtn[1]
    (Get-Ctl $bName).Tag = $tokVal
    (Get-Ctl $bName).Add_Click({
        $tb = Get-Ctl "SetFilenameTpl"
        $tok = if ($this -and $this.Tag) { [string]$this.Tag } else { "" }
        if ($tok) {
            $sep = if ($tb.Text.Trim()) { " - " } else { "" }
            $tb.Text = $tb.Text.Trim() + $sep + $tok
        }
    })
}

function Update-CookieLockUI {
    $pmItem = (Get-Ctl "SetProxyMode").SelectedItem
    $locked = ($pmItem -and $pmItem.Tag -eq "mihomo_sub")
    (Get-Ctl "SetCookieMode").IsEnabled = (-not $locked)
    (Get-Ctl "SetCookieVal").IsEnabled = (-not $locked)
    (Get-Ctl "TxtCookieWarn").Visibility = if ($locked) { "Visible" } else { "Collapsed" }
}
(Get-Ctl "SetProxyMode").Add_SelectionChanged({ Update-CookieLockUI })

function Refresh-QueueUI {
    $lv = Get-Ctl "LvQueue"
    $prevSelId = if ($lv.SelectedItem) { [string]$lv.SelectedItem.Id } else { "" }
    $lv.Items.Clear()
    $toSelect = $null
    foreach ($j in $script:jobs) {
        $fmtTxt = if ($j.FormatId) { "itag $($j.FormatId)" } else { "авто" }
        $modeTxt = "$fmtTxt · $(Get-VideoModeLabel $j.VideoMode) · $(Format-AudioSpecLabel $j.AudioCodec $j.AudioBitrate)"
        if ($j.ThumbPath -and (-not $j.ThumbSource)) {
            $j.ThumbSource = Get-ThumbBitmap ([string]$j.ThumbPath)
        }
        $hasThumb = ($null -ne $j.ThumbSource)
        $streamParts = New-Object System.Collections.Generic.List[string]
        if ($j.MediaInfo) { $streamParts.Add([string]$j.MediaInfo) }
        if ($j.ConvertInfo) { $streamParts.Add([string]$j.ConvertInfo) }
        $row = [PSCustomObject]@{
            Id = $j.Id; Title = $j.Title; ProfileName = $j.ProfileName
            ModeText = $modeTxt; MetaLine = "$($j.ProfileName) · $modeTxt"
            StreamInfoLine = ($streamParts -join "  |  ")
            Stage = $j.Stage; Progress = [double]$j.Progress
            ProgressText = if ($j.Status -eq "staged") { "—" } else { "$($j.Progress)%" }
            Speed = $j.Speed; Status = $j.Status
            ThumbSource = $j.ThumbSource; HasThumb = $hasThumb
        }
        [void]$lv.Items.Add($row)
        if ($j.Id -eq $prevSelId) { $toSelect = $row }
    }
    if ($toSelect) { $lv.SelectedItem = $toSelect }
    $script:sync.QueueChanged = $false
}

function Refresh-ComponentsUI {
    $yt = $script:sync.Tools.ytdlp
    $ff = $script:sync.Tools.ffmpeg
    $dn = $script:sync.Tools.deno
    $mh = $script:sync.Tools.mihomo
    foreach ($pair in @(
        @("CompYtdlp", $yt), @("CompFfmpeg", $ff), @("CompDeno", $dn), @("CompMihomo", $mh)
    )) {
        $pref = $pair[0]; $obj = $pair[1]
        (Get-Ctl "${pref}Inst").Text = "Установлен: $($obj.Installed)"
        (Get-Ctl "${pref}Lat").Text  = "Последний:  $(if($obj.Latest){$obj.Latest}else{'—'})"
        (Get-Ctl "${pref}Stat").Text = $obj.Status
        (Get-Ctl "${pref}Stat").Foreground = Get-Brush $(if ($obj.Status -eq "Актуален") { "#16A34A" } elseif ($obj.Status -match "Ошибка|Не установлен") { "#DC2626" } elseif ($obj.Status -match "обновление") { "#D97706" } else { "#475569" })
    }
    (Get-Ctl "CompProgBar").Value = [double]$script:sync.CompProgress
    (Get-Ctl "CompProgText").Text = [string]$script:sync.CompStatusText
    $busy = [bool]$script:sync.CompBusy
    foreach ($bn in @("BtnCheckTools","BtnUpdateAllTools","BtnUpdYtdlp","BtnUpdFfmpeg","BtnUpdDeno","BtnUpdMihomo","BtnUpdYtdlpNightly")) {
        (Get-Ctl $bn).IsEnabled = (-not $busy)
    }
    $sideToolSum.Text = "yt-dlp: $($yt.Installed)`nffmpeg: $($ff.Installed)`ndeno:   $($dn.Installed)`nmihomo: $($mh.Installed)"
}

function Refresh-MihomoUI {
    $running = ($null -ne $script:mihomoSession)
    (Get-Ctl "BtnMihomoToggle").Content = if ($running) { "Остановить Mihomo" } else { "Запустить Mihomo" }
    if ($running) {
        $node = if ($script:sync.MihomoActiveNode) { $script:sync.MihomoActiveNode } else { "поиск..." }
        $spd = if ($script:sync.MihomoActiveMBs -gt 0) { "$($script:sync.MihomoActiveMBs) МБ/с" } else { "замер..." }
        $line = "$($script:sync.MihomoStatus) | Узел: $node ($spd) | Проверено: $($script:sync.MihomoChecked)/$($script:sync.MihomoTotal) | Раунд $($script:sync.MihomoRound) | Перекл.: $($script:sync.MihomoSwitches)"
        (Get-Ctl "TxtMihomoLive").Text = $line
        $sideMihomoSum.Text = "Mihomo: $node ($spd)"
        $sideMihomoSum.Foreground = Get-Brush "#16A34A"
    } else {
        $msg = if ($script:sync.MihomoError) { "Ошибка: $($script:sync.MihomoError)" } else { "Статус Mihomo: $($script:sync.MihomoStatus)" }
        (Get-Ctl "TxtMihomoLive").Text = $msg
        $sideMihomoSum.Text = "Mihomo: выкл."
        $sideMihomoSum.Foreground = Get-Brush "#64748B"
    }
}

# Buttons
(Get-Ctl "BtnOpenFolderSide").Add_Click({
    if (-not (Test-Path -LiteralPath $script:cfg.OutDir)) { New-Item -ItemType Directory -Path $script:cfg.OutDir -Force | Out-Null }
    Start-Process explorer.exe -ArgumentList @($script:cfg.OutDir) | Out-Null
})
(Get-Ctl "BtnOpenToolsDir").Add_Click({
    Start-Process explorer.exe -ArgumentList @($script:toolsDir) | Out-Null
})
(Get-Ctl "BtnBrowseOut").Add_Click({
    $d = New-Object System.Windows.Forms.FolderBrowserDialog
    $d.Description = "Выберите папку сохранения"
    $d.ShowNewFolderButton = $true
    if (Test-Path -LiteralPath $script:cfg.OutDir) { $d.SelectedPath = $script:cfg.OutDir }
    if ($d.ShowDialog() -eq "OK") {
        (Get-Ctl "SetOutDir").Text = $d.SelectedPath
        Set-Toast "Папка выбрана — нажмите Сохранить настройки"
    }
})

function Save-SettingsFromUI {
    $script:cfg.OutDir = (Get-Ctl "SetOutDir").Text.Trim()
    $script:cfg.ArchiveFile = (Get-Ctl "SetArchiveFile").Text.Trim()
    $fr = 4; [void][int]::TryParse((Get-Ctl "SetFragments").Text.Trim(), [ref]$fr)
    $script:cfg.Fragments = [Math]::Max(1, [Math]::Min(16, $fr))
    $mp = 3; [void][int]::TryParse((Get-Ctl "SetParallel").Text.Trim(), [ref]$mp)
    $script:cfg.MaxParallel = [Math]::Max(0, [Math]::Min(10, $mp))
    $script:cfg.UseArchive = [bool](Get-Ctl "SetUseArchive").IsChecked
    $script:cfg.EmbedSubs = [bool](Get-Ctl "SetEmbedSubs").IsChecked
    $script:cfg.EmbedThumbnail = [bool](Get-Ctl "SetEmbedThumb").IsChecked
    $script:cfg.EmbedMetadata = [bool](Get-Ctl "SetEmbedMeta").IsChecked
    $script:cfg.AutoUpdateTools = [bool](Get-Ctl "SetAutoUpdate").IsChecked
    $script:cfg.SubLangs = (Get-Ctl "SetSubLangs").Text.Trim()
    $script:cfg.CustomArgs = (Get-Ctl "SetCustomArgs").Text.Trim()
    $script:cfg.SponsorBlockMode = [string](Get-Ctl "SetSponsor").SelectedItem.Tag
    $script:cfg.ProxyMode = [string](Get-Ctl "SetProxyMode").SelectedItem.Tag
    $script:cfg.ProxyUrl = (Get-Ctl "SetProxyUrl").Text.Trim()
    $script:cfg.SubUrl = (Get-Ctl "SetSubUrl").Text.Trim()
    $st = 3.0
    [void][double]::TryParse(((Get-Ctl "SetProxySwitchStep").Text.Trim().Replace(',', '.')), [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$st)
    $script:cfg.ProxySwitchStep = if ($st -gt 0) { $st } else { 3.0 }
    $script:cfg.BgProxySearch = [bool](Get-Ctl "SetBgProxySearch").IsChecked
    $script:cfg.AutoMihomoLifecycle = [bool](Get-Ctl "SetAutoMihomo").IsChecked
    $script:cfg.SkipMihomoOnVpn = [bool](Get-Ctl "SetSkipMihomoOnVpn").IsChecked
    $cm = [string](Get-Ctl "SetCookieMode").SelectedItem.Tag
    $cv = (Get-Ctl "SetCookieVal").Text.Trim()
    $script:cfg.CookieMode = $cm
    $script:cfg.CookieFile = if ($cm -eq "file") { $cv } else { "" }
    $script:cfg.CookieBrowser = if ($cm -eq "browser") { $cv } else { "" }
    $script:cfg.LinkActionMode = if ((Get-Ctl "SetLinkActionMode").SelectedItem) { [string](Get-Ctl "SetLinkActionMode").SelectedItem.Tag } else { "auto" }
    $script:cfg.SubfolderTemplate = (Get-Ctl "SetSubfolderTpl").Text.Trim()
    $script:cfg.FilenameTemplate = (Get-Ctl "SetFilenameTpl").Text.Trim()
    $script:cfg.CleanTitle = [bool](Get-Ctl "SetCleanTitle").IsChecked
    Save-AppSettings $script:cfg
    Refresh-SettingsUI
}

(Get-Ctl "BtnSaveSettings").Add_Click({
    Save-SettingsFromUI
    Set-Toast "Настройки сохранены в youtube_tv_settings.json"
})

(Get-Ctl "BtnMihomoToggle").Add_Click({
    if ($script:mihomoSession) {
        Stop-MihomoEngine
        Set-Toast "Mihomo остановлен"
    } else {
        Save-SettingsFromUI
        if (-not $script:cfg.SubUrl) { Set-Toast "Введите ссылку или путь к подписке Mihomo"; return }
        $script:cfg.ProxyMode = "mihomo_sub"
        Save-AppSettings $script:cfg
        Refresh-SettingsUI
        Start-MihomoEngine $script:cfg.SubUrl $script:cfg.ProxySwitchStep ([bool]$script:cfg.BgProxySearch)
    }
    Refresh-MihomoUI
})

(Get-Ctl "BtnActivateProf").Add_Click({
    $sel = (Get-Ctl "LvProfiles").SelectedItem
    if (-not $sel) { Set-Toast "Выберите профиль в списке"; return }
    $script:cfg.ActiveProfile = [string]$sel.Id
    Save-AppSettings $script:cfg
    Refresh-ProfilesUI
    Set-Toast "Активирован профиль: $($sel.Name)"
})
(Get-Ctl "BtnDeleteProf").Add_Click({
    $sel = (Get-Ctl "LvProfiles").SelectedItem
    if (-not $sel -or $sel.BuiltIn) { Set-Toast "Встроенный профиль нельзя удалить"; return }
    $script:cfg.CustomProfiles = @($script:cfg.CustomProfiles | Where-Object { $_.Id -ne $sel.Id })
    if ($script:cfg.ActiveProfile -eq $sel.Id) { $script:cfg.ActiveProfile = "legacy_tv_x264" }
    Save-AppSettings $script:cfg
    Refresh-ProfilesUI
    Set-Toast "Профиль удалён"
})
(Get-Ctl "BtnCreateProf").Add_Click({
    $name = (Get-Ctl "NpName").Text.Trim()
    if (-not $name) { Set-Toast "Введите название профиля"; return }
    $cont = [string](Get-Ctl "NpFormat").SelectedItem.Tag
    $isAudio = ($cont -eq "mp3" -or $cont -eq "m4a")
    $lim = 0.0; [void][double]::TryParse(((Get-Ctl "NpLimit").Text.Trim().Replace(',', '.')), [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$lim)
    $pol = if ($isAudio) { "never" } else { [string](Get-Ctl "NpPolicy").SelectedItem.Tag }
    $h = if ($isAudio) { 0 } else { [int](Get-Ctl "NpHeight").SelectedItem.Tag }
    $fps = if ($isAudio) { 0 } else { [int](Get-Ctl "NpFps").SelectedItem.Tag }
    $ac = [string](Get-Ctl "NpAudioCodec").SelectedItem.Tag
    $ab = [int](Get-Ctl "NpAudioBitrate").SelectedItem.Tag
    $np = [PSCustomObject]@{
        Id = "custom_" + [guid]::NewGuid().ToString("N").Substring(0, 6)
        Name = $name; BuiltIn = $false; TargetHeight = $h; MaxFps = $fps
        RequireH264 = ($cont -eq "mp4"); ConvertPolicy = $pol; TvMode = (-not $isAudio -and $pol -ne "never")
        EncoderMode = "auto"; CpuPreset = "veryfast"; CodecVariant = ""; SegFormat = "ts"
        OutputContainer = $cont; MaxBitrateKbps = 0; MaxFileGB = [Math]::Max(0, $lim)
        StrictMaxSize = ($lim -gt 0); AudioOnly = $isAudio; AudioFormat = if ($isAudio) { $cont } else { "mp3" }
        AudioCodec = $ac; AudioBitrate = $ab
        CustomArgs = (Get-Ctl "NpArgs").Text.Trim(); Notes = "Пользовательский профиль"
    }
    $script:cfg.CustomProfiles = @($script:cfg.CustomProfiles) + @($np)
    $script:cfg.ActiveProfile = $np.Id
    Save-AppSettings $script:cfg
    (Get-Ctl "NpName").Text = ""
    (Get-Ctl "NpArgs").Text = ""
    Refresh-ProfilesUI
    Set-Toast "Создан профиль: $name ($(Format-AudioSpecLabel $ac $ab))"
})

function Parse-InputUrls {
    $raw = (Get-Ctl "TxtUrl").Text
    $list = New-Object System.Collections.Generic.List[string]
    foreach ($ln in ($raw -split '\r?\n')) {
        $u = $ln.Trim()
        if ($u -match '^https?://') { $list.Add($u) }
    }
    return $list
}

function Create-JobObject([string]$url, [string]$title, [bool]$staged) {
    $all = Get-MergedProfiles $script:cfg
    $selTag = if ((Get-Ctl "CmbQueueProfile").SelectedItem) { [string](Get-Ctl "CmbQueueProfile").SelectedItem.Tag } else { [string]$script:cfg.ActiveProfile }
    $prof = $all | Where-Object { $_.Id -eq $selTag } | Select-Object -First 1
    if (-not $prof) { $prof = $all[0] }
    $sbItem = (Get-Ctl "CmbQueueSponsor").SelectedItem
    $sb = if ($sbItem -and $sbItem.Tag) { [string]$sbItem.Tag } else { [string]$script:cfg.SponsorBlockMode }
    $ac = if ($prof.AudioCodec) { [string]$prof.AudioCodec } else { "auto" }
    $ab = if ($prof.AudioBitrate) { [int]$prof.AudioBitrate } else { 0 }
    $cont = if ($prof.OutputContainer -in @("mkv", "mp4")) { [string]$prof.OutputContainer } else { "mp4" }
    $job = [PSCustomObject]@{
        Id = [guid]::NewGuid().ToString("N").Substring(0, 8)
        Url = $url; Title = if ($title) { $title } else { $url }
        ProfileId = [string]$prof.Id; ProfileName = [string]$prof.Name
        FormatId = (Get-Ctl "TxtSelectedFmt").Text.Trim()
        VideoMode = "auto"; Container = $cont
        AudioCodec = $ac; AudioBitrate = $ab
        Status = if ($staged) { "staged" } else { "pending" }
        Stage = if ($staged) { "Настройка" } else { "В очереди" }
        Progress = 0; Speed = ""; OutDir = [string]$script:cfg.OutDir
        SectionRange = (Get-Ctl "TxtSection").Text.Trim()
        SponsorBlock = $sb
        SplitChapters = [bool](Get-Ctl "ChkChapters").IsChecked
        UseArchive = [bool](Get-Ctl "ChkArchive").IsChecked
        EmbedSubs = [bool](Get-Ctl "ChkSubs").IsChecked
        EmbedThumbnail = [bool](Get-Ctl "ChkThumb").IsChecked
        EmbedMetadata = [bool](Get-Ctl "ChkMeta").IsChecked
        CustomArgs = (Get-Ctl "TxtTaskArgs").Text.Trim()
        RawTitle = ""; Channel = ""; Uploader = ""; UploadDate = ""; VideoId = ""; Playlist = ""
        ThumbUrl = ""; ThumbPath = ""; ThumbSource = $null; MetaLoaded = $false
        MediaInfo = ""; ConvertInfo = ""
    }
    [void]$script:jobs.Add($job)
    return @{ Job = $job; Profile = $prof }
}

(Get-Ctl "BtnAddQueue").Add_Click({
    $urls = Parse-InputUrls
    if ($urls.Count -eq 0) { Set-Toast "Вставьте ссылку http:// или https://"; return }
    if ($script:cfg.LinkActionMode -eq "prompt" -and $urls.Count -eq 1) {
        Invoke-UrlProbe $urls[0] "" $true
        Set-Toast "Загружаю потоки и профили..."
        return
    }
    foreach ($u in $urls) {
        $pair = Create-JobObject $u $u $false
        Start-DownloadJob $pair.Job $script:cfg $pair.Profile
    }
    (Get-Ctl "TxtUrl").Text = ""
    (Get-Ctl "TxtSelectedFmt").Text = ""
    Refresh-QueueUI
    Set-Toast "Запущено загрузок: $($urls.Count)"
})

(Get-Ctl "BtnStage").Add_Click({
    $urls = Parse-InputUrls
    if ($urls.Count -eq 0) { Set-Toast "Вставьте одну или несколько ссылок"; return }
    foreach ($u in $urls) {
        [void](Create-JobObject $u $u $true)
    }
    (Get-Ctl "TxtUrl").Text = ""
    Refresh-QueueUI
    Set-Toast "Добавлено в подготовку: $($urls.Count) (выберите видео в таблице ниже)"
})

(Get-Ctl "LvQueue").Add_SelectionChanged({
    $sel = (Get-Ctl "LvQueue").SelectedItem
    if (-not $sel) { (Get-Ctl "StagedEditorPanel").Visibility = "Collapsed"; return }
    $job = $script:jobs | Where-Object { $_.Id -eq $sel.Id } | Select-Object -First 1
    if (-not $job -or $job.Status -ne "staged") {
        (Get-Ctl "StagedEditorPanel").Visibility = "Collapsed"
        return
    }
    $script:editingStagedId = [string]$job.Id
    (Get-Ctl "StagedEditorPanel").Visibility = "Visible"
    (Get-Ctl "TxtEdTitle").Text = "Настройка: $($job.Title)"
    Select-ComboByTag (Get-Ctl "EdProfile") ([string]$job.ProfileId)
    (Get-Ctl "EdFormatId").Text = [string]$job.FormatId
    Select-ComboByTag (Get-Ctl "EdVideoMode") ([string]$job.VideoMode)
    Select-ComboByTag (Get-Ctl "EdContainer") ([string]$job.Container)
    Select-ComboByTag (Get-Ctl "EdAudioCodec") ([string]$job.AudioCodec)
    Set-AudioBitrateCombo (Get-Ctl "EdAudioBitrate") ([string]$job.AudioCodec) ([int]$job.AudioBitrate)
    (Get-Ctl "EdSection").Text = [string]$job.SectionRange
    Select-ComboByTag (Get-Ctl "EdSponsor") ([string]$job.SponsorBlock)
})

(Get-Ctl "BtnApplyStaged").Add_Click({
    if (-not $script:editingStagedId) { return }
    $job = $script:jobs | Where-Object { $_.Id -eq $script:editingStagedId } | Select-Object -First 1
    if (-not $job) { return }
    $profId = [string](Get-Ctl "EdProfile").SelectedItem.Tag
    $prof = (Get-MergedProfiles $script:cfg) | Where-Object { $_.Id -eq $profId } | Select-Object -First 1
    if ($prof) { $job.ProfileId = [string]$prof.Id; $job.ProfileName = [string]$prof.Name }
    $job.FormatId = (Get-Ctl "EdFormatId").Text.Trim()
    $job.VideoMode = [string](Get-Ctl "EdVideoMode").SelectedItem.Tag
    $job.Container = [string](Get-Ctl "EdContainer").SelectedItem.Tag
    $job.AudioCodec = [string](Get-Ctl "EdAudioCodec").SelectedItem.Tag
    $job.AudioBitrate = [int](Get-Ctl "EdAudioBitrate").SelectedItem.Tag
    $job.SectionRange = (Get-Ctl "EdSection").Text.Trim()
    $job.SponsorBlock = [string](Get-Ctl "EdSponsor").SelectedItem.Tag
    Refresh-QueueUI
    Set-Toast "Параметры применены к «$($job.Title)»"
})

(Get-Ctl "BtnRunStaged").Add_Click({
    $stagedCount = 0
    foreach ($j in $script:jobs) {
        if ($j.Status -eq "staged") {
            $j.Status = "pending"; $j.Stage = "В очереди"
            $stagedCount++
        }
    }
    if ($stagedCount -eq 0) { Set-Toast "Нет видео со статусом «Настройка»"; return }
    $script:batchRunning = $true
    (Get-Ctl "StagedEditorPanel").Visibility = "Collapsed"
    Refresh-QueueUI
    Set-Toast "Запуск пакета: $stagedCount видео (автовыполнение)"
})

function Invoke-UrlProbe([string]$u, [string]$forStagedId, [bool]$openStreams) {
    if ($u -notmatch '^https?://') { Set-Toast "Вставьте корректную ссылку"; return }
    $ytExe = Find-LocalTool "yt-dlp.exe"
    if (-not $ytExe) { Set-Toast "yt-dlp ещё не установлен — откройте Компоненты"; Switch-Page "components"; return }
    $script:sync.ProbeBusy = $true
    $script:sync.ProbeDone = $false
    $script:sync.ProbeError = ""
    $script:sync.ProbeUrl = $u
    $script:sync.ProbeForStagedId = $forStagedId
    $script:sync.ProbeOpenStreams = $openStreams
    $script:sync.ProbeEntries.Clear()
    $script:sync.ProbeStreams.Clear()
    (Get-Ctl "ProbePanel").Visibility = "Visible"
    (Get-Ctl "TxtProbeTitle").Text = "Анализирую ссылку и потоки через yt-dlp..."
    (Get-Ctl "TxtProbeMeta").Text = ""
    (Get-Ctl "LstPlaylist").Visibility = "Collapsed"
    (Get-Ctl "BtnAddPlaylist").Visibility = "Collapsed"
    (Get-Ctl "BtnStagePlaylist").Visibility = "Collapsed"

    $activeProxy = ""
    if ($script:cfg.ProxyMode -eq "mihomo_sub" -and $script:mihomoSession -and $script:mihomoSession.ProxyUrl) {
        $activeProxy = [string]$script:mihomoSession.ProxyUrl
    } elseif ($script:cfg.ProxyMode -eq "local" -and $script:cfg.ProxyUrl) {
        $activeProxy = [string]$script:cfg.ProxyUrl
    }

    $rs = [runspacefactory]::CreateRunspace(); $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    [void]$ps.AddScript({
        param($ytExe, $url, $cfg, $proxyUrl, $sync)
        try {
            $pArgs = @("--flat-playlist", "--dump-single-json", "--socket-timeout", "15", "--retries", "2")
            if ($proxyUrl) { $pArgs += @("--proxy", $proxyUrl) }
            if ($cfg.ProxyMode -ne "mihomo_sub") {
                if ($cfg.CookieMode -eq "file" -and $cfg.CookieFile -and (Test-Path -LiteralPath $cfg.CookieFile)) { $pArgs += @("--cookies", [string]$cfg.CookieFile) }
                elseif ($cfg.CookieMode -eq "browser" -and $cfg.CookieBrowser) { $pArgs += @("--cookies-from-browser", [string]$cfg.CookieBrowser) }
            }
            $pArgs += @("--", $url)
            $psi = New-Object System.Diagnostics.ProcessStartInfo
            $psi.FileName = $ytExe
            $psi.Arguments = ($pArgs | ForEach-Object { if ($_ -match '[\s"]') { '"' + $_ + '"' } else { $_ } }) -join " "
            $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.CreateNoWindow = $true
            $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
            $pr = New-Object System.Diagnostics.Process; $pr.StartInfo = $psi
            [void]$pr.Start()
            $raw = $pr.StandardOutput.ReadToEnd()
            $pr.WaitForExit()
            if (-not $raw -or $raw.Trim().Length -lt 2) { throw "yt-dlp не вернул данные" }
            $obj = $raw | ConvertFrom-Json
            if ($obj.PSObject.Properties["entries"] -and $obj.entries) {
                $sync.ProbeIsPlaylist = $true
                $sync.ProbeTitle = if ($obj.title) { "Плейлист: $($obj.title)" } else { "Плейлист" }
                foreach ($e in @($obj.entries)) {
                    if (-not $e) { continue }
                    $eu = if ($e.url -and ([string]$e.url -match '^https?://')) { [string]$e.url } elseif ($e.id) { "https://www.youtube.com/watch?v=$($e.id)" } else { "" }
                    if ($eu) {
                        [void]$sync.ProbeEntries.Add([PSCustomObject]@{ Url = $eu; Title = if ($e.title) { [string]$e.title } else { [string]$e.id } })
                    }
                }
                $sync.ProbeMeta = "Видео найдено: $($sync.ProbeEntries.Count) — можно добавить в «Подготовку» и настроить каждое!"
            } else {
                $sync.ProbeIsPlaylist = $false
                $rawT = if ($obj.title) { [string]$obj.title } else { $url }
                $sync.ProbeTitle = $rawT
                $sync.ProbeChannel = if ($obj.channel) { [string]$obj.channel } else { "" }
                $sync.ProbeUploader = if ($obj.uploader) { [string]$obj.uploader } else { "" }
                $sync.ProbeUploadDate = if ($obj.upload_date) { [string]$obj.upload_date } else { "" }
                $sync.ProbeVideoId = if ($obj.id) { [string]$obj.id } else { "" }
                $sync.ProbeThumbUrl = if ($obj.thumbnail) { [string]$obj.thumbnail } else { "" }
                $sync.ProbeThumbPath = ""
                if ($sync.ProbeThumbUrl) {
                    try {
                        $shaP = [System.Security.Cryptography.SHA256]::Create()
                        $hP = ([System.BitConverter]::ToString($shaP.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($sync.ProbeThumbUrl)))).Replace("-", "").Substring(0, 24).ToLower()
                        $td = Join-Path $env:TEMP "kachaem_thumbs"
                        if (-not (Test-Path -LiteralPath $td)) { New-Item -ItemType Directory -Path $td -Force | Out-Null }
                        $dstP = Join-Path $td "$hP.jpg"
                        if (-not (Test-Path -LiteralPath $dstP)) {
                            $rqP = [System.Net.HttpWebRequest]::Create($sync.ProbeThumbUrl)
                            $rqP.Timeout = 8000; $rqP.UserAgent = "Mozilla/5.0"
                            if ($proxyUrl) { $rqP.Proxy = New-Object System.Net.WebProxy($proxyUrl) }
                            $rpP = $rqP.GetResponse()
                            try {
                                $stP = $rpP.GetResponseStream()
                                $fsP = [System.IO.File]::Create($dstP)
                                try { $stP.CopyTo($fsP) } finally { $fsP.Dispose() }
                            } finally { $rpP.Dispose() }
                        }
                        if ((Test-Path -LiteralPath $dstP) -and (Get-Item -LiteralPath $dstP).Length -gt 512) {
                            $sync.ProbeThumbPath = $dstP
                        }
                    } catch {}
                }
                $dur = if ($obj.duration) { [double]$obj.duration } else { 0.0 }
                $sync.ProbeDuration = $dur
                $vList = New-Object System.Collections.ArrayList
                if ($obj.formats) {
                    foreach ($f in @($obj.formats)) {
                        if (-not $f -or -not $f.vcodec -or $f.vcodec -eq "none" -or -not $f.height) { continue }
                        $vcRaw = [string]$f.vcodec
                        $vc = if ($vcRaw -like "avc1*") { "H.264" } elseif ($vcRaw -like "vp09*" -or $vcRaw -like "vp9*") { "VP9" } elseif ($vcRaw -like "av01*") { "AV1" } else { $vcRaw }
                        $br = if ($f.vbr -and [double]$f.vbr -gt 0) { [int][Math]::Round([double]$f.vbr) } elseif ($f.tbr -and [double]$f.tbr -gt 0) { [int][Math]::Round([double]$f.tbr) } else { 0 }
                        $szMb = 0.0
                        if ($f.filesize) { $szMb = [double]$f.filesize / 1MB }
                        elseif ($f.filesize_approx) { $szMb = [double]$f.filesize_approx / 1MB }
                        elseif ($dur -gt 0 -and $br -gt 0) { $szMb = ($br * 1000 / 8 * $dur) / 1MB }
                        [void]$vList.Add([PSCustomObject]@{
                            FormatId = [string]$f.format_id
                            Height = [int]$f.height
                            HeightText = "$($f.height)p"
                            Fps = if ($f.fps) { [double]$f.fps } else { 0.0 }
                            FpsText = if ($f.fps) { "$([Math]::Round([double]$f.fps))" } else { "?" }
                            CodecText = $vc
                            ExtText = ([string]$f.ext).ToUpper()
                            HdrText = if ($f.dynamic_range -and $f.dynamic_range -ne "SDR") { [string]$f.dynamic_range } else { "SDR" }
                            Br = $br
                            BrText = if ($br -gt 0) { "$br кбит/с" } else { "?" }
                            SizeText = if ($szMb -gt 0) { "~$([Math]::Round($szMb)) МБ" } else { "?" }
                        })
                    }
                }
                $sorted = $vList | Sort-Object -Property @{Expression={$_.Height};Descending=$true}, @{Expression={$_.Fps};Descending=$true}, @{Expression={$_.Br};Descending=$true}
                foreach ($sf in $sorted) { [void]$sync.ProbeStreams.Add($sf) }
                $maxH = if ($sorted.Count -gt 0) { $sorted[0].Height } else { 0 }
                $sync.ProbeMeta = "Макс. качество: $(if($maxH -gt 0){"${maxH}p"}else{'?'}) · Найдено видеопотоков: $($sync.ProbeStreams.Count) (нажмите L для выбора)"
            }
        } catch {
            $sync.ProbeError = $_.Exception.Message
        }
        $sync.ProbeBusy = $false
        $sync.ProbeDone = $true
    }).AddArgument($ytExe).AddArgument($u).AddArgument($script:cfg).AddArgument($activeProxy).AddArgument($script:sync)
    [void]$ps.BeginInvoke()
}

(Get-Ctl "BtnProbe").Add_Click({
    $urls = Parse-InputUrls
    if ($urls.Count -eq 0) { Set-Toast "Вставьте ссылку"; return }
    Invoke-UrlProbe $urls[0] "" $true
})
(Get-Ctl "BtnStreams").Add_Click({
    $sp = Get-Ctl "StreamsPanel"
    if ($sp.Visibility -eq "Visible" -and (Get-Ctl "LvStreams").Items.Count -gt 0) {
        $sp.Visibility = "Collapsed"
    } else {
        $urls = Parse-InputUrls
        if ($urls.Count -gt 0) { Invoke-UrlProbe $urls[0] "" $true }
        elseif ($script:editingStagedId) {
            $job = $script:jobs | Where-Object { $_.Id -eq $script:editingStagedId } | Select-Object -First 1
            if ($job) { Invoke-UrlProbe $job.Url $job.Id $true }
        } else { Set-Toast "Вставьте ссылку или выберите видео в «Подготовке»" }
    }
})
(Get-Ctl "BtnEdLoadStreams").Add_Click({
    if (-not $script:editingStagedId) { return }
    $job = $script:jobs | Where-Object { $_.Id -eq $script:editingStagedId } | Select-Object -First 1
    if ($job) { Invoke-UrlProbe $job.Url $job.Id $true }
})
(Get-Ctl "BtnProbeRunProfile").Add_Click({
    $u = [string]$script:sync.ProbeUrl
    if (-not $u) { return }
    $pId = if ((Get-Ctl "CmbProbeProfile").SelectedItem) { [string](Get-Ctl "CmbProbeProfile").SelectedItem.Tag } else { [string]$script:cfg.ActiveProfile }
    $prof = (Get-MergedProfiles $script:cfg) | Where-Object { $_.Id -eq $pId } | Select-Object -First 1
    if (-not $prof) { $prof = (Get-MergedProfiles $script:cfg)[0] }
    $cleanT = if ($script:cfg.CleanTitle -ne $false) { Clean-VideoTitle ([string]$script:sync.ProbeTitle) $false } else { [string]$script:sync.ProbeTitle }
    $pair = Create-JobObject $u $cleanT $false
    $j = $pair.Job
    $j.ProfileId = [string]$prof.Id; $j.ProfileName = [string]$prof.Name
    $j.FormatId = ""; $j.VideoMode = "auto"
    $j.Container = if ($prof.OutputContainer -in @("mkv", "mp4")) { [string]$prof.OutputContainer } else { "mp4" }
    $j.AudioCodec = if ($prof.AudioCodec) { [string]$prof.AudioCodec } else { "auto" }
    $j.AudioBitrate = if ($prof.AudioBitrate) { [int]$prof.AudioBitrate } else { 0 }
    $j.RawTitle = [string]$script:sync.ProbeTitle; $j.Channel = [string]$script:sync.ProbeChannel
    $j.Uploader = [string]$script:sync.ProbeUploader; $j.UploadDate = [string]$script:sync.ProbeUploadDate
    $j.VideoId = [string]$script:sync.ProbeVideoId; $j.ThumbUrl = [string]$script:sync.ProbeThumbUrl
    $j.ThumbPath = [string]$script:sync.ProbeThumbPath; $j.MetaLoaded = $true
    Start-DownloadJob $j $script:cfg $prof
    (Get-Ctl "StreamsPanel").Visibility = "Collapsed"
    (Get-Ctl "ProbePanel").Visibility = "Collapsed"
    (Get-Ctl "TxtUrl").Text = ""
    Refresh-QueueUI
    Set-Toast "Запущено по профилю «$($prof.Name)»"
})
(Get-Ctl "BtnPickStream").Add_Click({
    $sel = (Get-Ctl "LvStreams").SelectedItem
    if (-not $sel) { Set-Toast "Выберите поток в таблице"; return }
    $wantConv = [bool](Get-Ctl "ChkStreamConvert").IsChecked
    $vMode = if ($wantConv -and (Get-Ctl "StreamVideoMode").SelectedItem) { [string](Get-Ctl "StreamVideoMode").SelectedItem.Tag } else { "copy_all" }
    $sCont = if ($wantConv -and (Get-Ctl "StreamCont").SelectedItem) { [string](Get-Ctl "StreamCont").SelectedItem.Tag } else { ([string]$sel.ExtText).ToLower() }
    if ($sCont -notin @("mp4", "mkv")) { $sCont = "mp4" }
    $sAc = if ($wantConv -and (Get-Ctl "StreamAudioCodec").SelectedItem) { [string](Get-Ctl "StreamAudioCodec").SelectedItem.Tag } else { "auto" }
    $sAb = if ($wantConv -and (Get-Ctl "StreamAudioBitrate").SelectedItem) { [int](Get-Ctl "StreamAudioBitrate").SelectedItem.Tag } else { 0 }
    if ($script:sync.ProbeForStagedId) {
        (Get-Ctl "EdFormatId").Text = [string]$sel.FormatId
        Select-ComboByTag (Get-Ctl "EdVideoMode") $vMode
        Select-ComboByTag (Get-Ctl "EdContainer") $sCont
        Select-ComboByTag (Get-Ctl "EdAudioCodec") $sAc
        Set-AudioBitrateCombo (Get-Ctl "EdAudioBitrate") $sAc $sAb
        Set-Toast "Выбран поток itag $($sel.FormatId) ($($sel.HeightText) $($sel.CodecText)) — нажмите «Применить к видео»"
    } else {
        $u = [string]$script:sync.ProbeUrl
        if (-not $u) {
            (Get-Ctl "TxtSelectedFmt").Text = [string]$sel.FormatId
            Set-Toast "Выбран поток itag $($sel.FormatId)"
            return
        }
        $cleanT = if ($script:cfg.CleanTitle -ne $false) { Clean-VideoTitle ([string]$script:sync.ProbeTitle) $false } else { [string]$script:sync.ProbeTitle }
        $pair = Create-JobObject $u $cleanT $false
        $j = $pair.Job
        $j.FormatId = [string]$sel.FormatId
        $j.VideoMode = $vMode
        $j.Container = $sCont
        $j.AudioCodec = $sAc
        $j.AudioBitrate = $sAb
        $j.ProfileName = "Вручную ($($sel.HeightText))"
        $j.RawTitle = [string]$script:sync.ProbeTitle; $j.Channel = [string]$script:sync.ProbeChannel
        $j.Uploader = [string]$script:sync.ProbeUploader; $j.UploadDate = [string]$script:sync.ProbeUploadDate
        $j.VideoId = [string]$script:sync.ProbeVideoId; $j.ThumbUrl = [string]$script:sync.ProbeThumbUrl
        $j.ThumbPath = [string]$script:sync.ProbeThumbPath; $j.MetaLoaded = $true
        Start-DownloadJob $j $script:cfg $pair.Profile
        (Get-Ctl "StreamsPanel").Visibility = "Collapsed"
        (Get-Ctl "ProbePanel").Visibility = "Collapsed"
        (Get-Ctl "TxtUrl").Text = ""
        Refresh-QueueUI
        Set-Toast "Запущен поток itag $($sel.FormatId) ($($sel.HeightText))$(if($wantConv){' + конвертация'})"
    }
})
(Get-Ctl "BtnResetStream").Add_Click({
    if ($script:sync.ProbeForStagedId) { (Get-Ctl "EdFormatId").Text = "" }
    else { (Get-Ctl "TxtSelectedFmt").Text = "" }
    Set-Toast "Выбор потока сброшен на Авто"
})
(Get-Ctl "BtnCloseStreams").Add_Click({ (Get-Ctl "StreamsPanel").Visibility = "Collapsed" })

# Global Hotkey L -> open/toggle Stream Picker (when not typing inside a TextBox)
$window.Add_KeyDown({
    param($sender, $e)
    if ($e.Key -eq [System.Windows.Input.Key]::L) {
        $focused = [System.Windows.Input.Keyboard]::FocusedElement
        if ($focused -is [System.Windows.Controls.TextBox]) { return }
        $e.Handled = $true
        if ($script:editingStagedId -and (Get-Ctl "StagedEditorPanel").Visibility -eq "Visible") {
            $job = $script:jobs | Where-Object { $_.Id -eq $script:editingStagedId } | Select-Object -First 1
            if ($job) { Invoke-UrlProbe $job.Url $job.Id $true; return }
        }
        $urls = Parse-InputUrls
        if ($urls.Count -gt 0) { Invoke-UrlProbe $urls[0] "" $true }
        elseif ((Get-Ctl "LvStreams").Items.Count -gt 0) { (Get-Ctl "StreamsPanel").Visibility = "Visible" }
        else { Set-Toast "Вставьте ссылку или выберите видео для показа потоков (L)" }
    }
})

(Get-Ctl "BtnAddPlaylist").Add_Click({
    $lst = Get-Ctl "LstPlaylist"
    $added = 0
    foreach ($cb in $lst.Items) {
        if ($cb.IsChecked -and $cb.Tag) {
            $pair = Create-JobObject ([string]$cb.Tag.Url) ([string]$cb.Tag.Title) $false
            Start-DownloadJob $pair.Job $script:cfg $pair.Profile
            $added++
        }
    }
    (Get-Ctl "ProbePanel").Visibility = "Collapsed"
    Refresh-QueueUI
    Set-Toast "Запущено из плейлиста: $added"
})
(Get-Ctl "BtnStagePlaylist").Add_Click({
    $lst = Get-Ctl "LstPlaylist"
    $added = 0
    foreach ($cb in $lst.Items) {
        if ($cb.IsChecked -and $cb.Tag) {
            [void](Create-JobObject ([string]$cb.Tag.Url) ([string]$cb.Tag.Title) $true)
            $added++
        }
    }
    (Get-Ctl "ProbePanel").Visibility = "Collapsed"
    Refresh-QueueUI
    Set-Toast "В подготовку из плейлиста: $added (настройте каждое видео и запустите пакет)"
})

(Get-Ctl "BtnCancelSelected").Add_Click({
    $sel = (Get-Ctl "LvQueue").SelectedItem
    if (-not $sel) { return }
    foreach ($j in $script:jobs) {
        if ($j.Id -eq $sel.Id) {
            $j.Status = "cancelled"; $j.Stage = "Отменено"
            if ($script:jobProcs.ContainsKey($j.Id)) {
                try { $script:jobProcs[$j.Id].Kill() } catch {}
                $script:jobProcs.Remove($j.Id)
            }
        }
    }
    Refresh-QueueUI
})
(Get-Ctl "BtnClearDone").Add_Click({
    $keep = New-Object System.Collections.ArrayList
    foreach ($j in $script:jobs) { if ($j.Status -in @("running", "pending", "staged")) { [void]$keep.Add($j) } }
    $script:jobs.Clear()
    foreach ($k in $keep) { [void]$script:jobs.Add($k) }
    Refresh-QueueUI
})

(Get-Ctl "BtnCheckTools").Add_Click({ Start-ComponentCheck $false })
(Get-Ctl "BtnUpdateAllTools").Add_Click({ Start-ComponentInstall @("ytdlp","ffmpeg","deno","mihomo") $false })
(Get-Ctl "BtnUpdYtdlp").Add_Click({ Start-ComponentInstall @("ytdlp") $false })
(Get-Ctl "BtnUpdYtdlpNightly").Add_Click({ Start-ComponentInstall @("ytdlp") $true })
(Get-Ctl "BtnUpdFfmpeg").Add_Click({ Start-ComponentInstall @("ffmpeg") $false })
(Get-Ctl "BtnUpdDeno").Add_Click({ Start-ComponentInstall @("deno") $false })
(Get-Ctl "BtnUpdMihomo").Add_Click({ Start-ComponentInstall @("mihomo") $false })

function Start-TvRepair([string]$mode) {
    $ffExe = Find-LocalTool "ffmpeg.exe"
    if (-not $ffExe) { (Get-Ctl "TxtRepairStatus").Text = "ffmpeg.exe не найден. Установите его в разделе «Компоненты»."; return }
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = "Выберите видеофайл для ремонта под PS50C490"
    $dlg.Filter = "Видео (*.mp4;*.mkv;*.mov)|*.mp4;*.mkv;*.mov|Все файлы (*.*)|*.*"
    if (Test-Path -LiteralPath $script:cfg.OutDir) { $dlg.InitialDirectory = $script:cfg.OutDir }
    if ($dlg.ShowDialog() -ne "OK") { return }
    $src = $dlg.FileName; $dir = Split-Path -Parent $src
    $base = [System.IO.Path]::GetFileNameWithoutExtension($src)
    $out = Join-Path $dir ("${base}_ps50_fixed.$mode")
    (Get-Ctl "TxtRepairStatus").Text = "Перепаковка в $mode..."
    $useTs = ($mode -eq "mp4" -and (Test-MovieTimescaleSupport $ffExe))
    $rs = [runspacefactory]::CreateRunspace(); $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    [void]$ps.AddScript({
        param($ffExe, $src, $out, $mode, $useTs, $sync)
        $argsList = @("-y", "-i", $src, "-map", "0:v:0", "-map", "0:a:0?", "-c", "copy")
        if ($mode -eq "mp4") {
            if ($useTs) { $argsList += @("-movie_timescale", "1000") }
            $argsList += @("-movflags", "+faststart")
        }
        $argsList += $out
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $ffExe
        $psi.Arguments = ($argsList | ForEach-Object { if ($_ -match '[\s"]') { '"' + $_ + '"' } else { $_ } }) -join " "
        $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
        $pr = New-Object System.Diagnostics.Process; $pr.StartInfo = $psi
        [void]$pr.Start(); $pr.WaitForExit()
        $sync.RepairText = if ($pr.ExitCode -eq 0 -and (Test-Path -LiteralPath $out)) { "Готово: $out" } else { "Ошибка перепаковки (код $($pr.ExitCode))" }
    }).AddArgument($ffExe).AddArgument($src).AddArgument($out).AddArgument($mode).AddArgument($useTs).AddArgument($script:sync)
    [void]$ps.BeginInvoke()
}
(Get-Ctl "BtnRepairMkv").Add_Click({ Start-TvRepair "mkv" })
(Get-Ctl "BtnRepairMp4").Add_Click({ Start-TvRepair "mp4" })

(Get-Ctl "BtnRescanHw").Add_Click({
    Refresh-HardwareUI
    Set-Toast "Проверка железа обновлена"
})
(Get-Ctl "BtnApplyHwTune").Add_Click({
    if (-not $script:hwInfo) { $script:hwInfo = Get-HardwareCapabilities }
    $h = $script:hwInfo
    $script:cfg.EncoderMode = [string]$h.RecEncoder
    $script:cfg.CpuPreset = [string]$h.RecPreset
    $script:cfg.MaxParallel = [int]$h.RecParallel
    $script:cfg.Fragments = [int]$h.RecFragments
    $script:cfg.LowPowerConvert = [bool]$h.RecLowPower
    Save-AppSettings $script:cfg
    Refresh-SettingsUI
    Set-Toast "Оптимальные параметры под железо применены"
})
(Get-Ctl "BtnRunSelfCheck").Add_Click({
    Invoke-SelfCheck
    Set-Toast "Самопроверка завершена"
})
(Get-Ctl "BtnAutoFixChecks").Add_Click({
    Ensure-KachaemIcon
    if ($script:cfg.ProxyMode -eq "mihomo_sub") {
        $script:cfg.CookieMode = "none"; $script:cfg.CookieFile = ""; $script:cfg.CookieBrowser = ""
    }
    if (-not (Test-Path -LiteralPath $script:cfg.OutDir)) {
        try { New-Item -ItemType Directory -Path $script:cfg.OutDir -Force | Out-Null } catch { $script:cfg.OutDir = $script:defaultOutDir }
    }
    Save-AppSettings $script:cfg
    Refresh-SettingsUI
    $missing = @()
    foreach ($pair in @(@("ytdlp","yt-dlp.exe"),@("ffmpeg","ffmpeg.exe"),@("deno","deno.exe"),@("mihomo","mihomo.exe"))) {
        if (-not (Find-LocalTool $pair[1])) { $missing += $pair[0] }
    }
    if ($missing.Count -gt 0 -and -not $script:sync.CompBusy) {
        Start-ComponentInstall $missing $false
        Set-Toast "Доустанавливаю недостающие компоненты..."
    } else {
        Set-Toast "Авто-исправление выполнено"
    }
    Invoke-SelfCheck
})

(Get-Ctl "BtnCreateShortcut").Add_Click({
    try {
        Ensure-KachaemIcon
        $desk = [Environment]::GetFolderPath('Desktop')
        $lnkPath = Join-Path $desk "Качаем.lnk"
        $ws = New-Object -ComObject WScript.Shell
        $sc = $ws.CreateShortcut($lnkPath)
        $sc.TargetPath = $env:SELF; $sc.WorkingDirectory = $script:scriptDir
        $sc.WindowStyle = 7; $sc.Description = "Качаем 2.13 (Windows)"
        if ($script:appIconPath -and (Test-Path -LiteralPath $script:appIconPath)) {
            $sc.IconLocation = "$($script:appIconPath),0"
        }
        $sc.Save()
        Set-Toast "Ярлык «Качаем» создан на рабочем столе с собственной иконкой"
    } catch { Set-Toast "Не удалось создать ярлык: $($_.Exception.Message)" }
})

Refresh-HardwareUI
Refresh-ProfilesUI
Refresh-SettingsUI
Refresh-ComponentsUI
Refresh-MihomoUI

# DispatcherTimer for UI sync + unattended batch queue scheduler + auto Mihomo lifecycle
$timer = New-Object System.Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(250)
$timer.Add_Tick({
    try {
        if ($script:sync.CompNeedCheck) {
            $script:sync.CompNeedCheck = $false
            Start-ComponentCheck ([bool]$script:cfg.AutoUpdateTools)
        }
        if ($script:sync.CompNeedAutoUpdate -and -not $script:sync.CompBusy -and -not $script:sync.CompAutoRan) {
            $script:sync.CompAutoRan = $true; $script:sync.CompNeedAutoUpdate = $false
            $toUpd = @()
            foreach ($k in @("ytdlp","ffmpeg","deno","mihomo")) {
                if ($script:sync.Tools[$k].Status -in @("Не установлен", "Доступно обновление")) { $toUpd += $k }
            }
            if ($toUpd.Count -gt 0) { Start-ComponentInstall $toUpd $false }
        }
        Refresh-ComponentsUI
        Refresh-MihomoUI

        # Unattended batch scheduler honoring MaxParallel + Auto Mihomo Lifecycle
        $runningNow = @($script:jobs | Where-Object { $_.Status -eq "running" }).Count
        $pendingAll = @($script:jobs | Where-Object { $_.Status -eq "pending" })
        if ($script:cfg.ProxyMode -eq "mihomo_sub" -and $script:cfg.SubUrl -and ($script:cfg.AutoMihomoLifecycle -ne $false)) {
            $vpnSkipNow = ($script:cfg.SkipMihomoOnVpn -ne $false) -and (Test-SystemVpnActive)
            if ($vpnSkipNow) {
                if ($script:mihomoAutoStarted -and $script:mihomoSession) {
                    Stop-MihomoEngine
                    $script:mihomoAutoStarted = $false
                }
                $script:sync.MihomoStatus = "Системный VPN активен — Mihomo пропущен"
            } elseif (($runningNow -gt 0 -or $pendingAll.Count -gt 0) -and (-not $script:mihomoSession)) {
                Start-MihomoEngine $script:cfg.SubUrl $script:cfg.ProxySwitchStep ([bool]$script:cfg.BgProxySearch)
                if ($script:mihomoSession) {
                    $script:mihomoAutoStarted = $true
                    Set-Toast "Mihomo автоматически запущен для очереди загрузок"
                }
            } elseif ($runningNow -eq 0 -and $pendingAll.Count -eq 0 -and $script:mihomoAutoStarted -and $script:mihomoSession) {
                Stop-MihomoEngine
                $script:mihomoAutoStarted = $false
                Set-Toast "Все загрузки завершены — Mihomo автоматически выключен"
            }
        }

        $limit = if ([int]$script:cfg.MaxParallel -gt 0) { [int]$script:cfg.MaxParallel } else { 99 }
        if ($runningNow -lt $limit -and $pendingAll.Count -gt 0) {
            $slots = $limit - $runningNow
            $allProfs = Get-MergedProfiles $script:cfg
            for ($si = 0; $si -lt [Math]::Min($slots, $pendingAll.Count); $si++) {
                $pj = $pendingAll[$si]
                $prof = $allProfs | Where-Object { $_.Id -eq $pj.ProfileId } | Select-Object -First 1
                if (-not $prof) { $prof = $allProfs[0] }
                Start-DownloadJob $pj $script:cfg $prof
            }
        }

        if ($script:sync.QueueChanged) { Refresh-QueueUI }
        if ($script:sync.ProbeDone) {
            $script:sync.ProbeDone = $false
            if ($script:sync.ProbeError) {
                (Get-Ctl "TxtProbeTitle").Text = "Ошибка: $($script:sync.ProbeError)"
            } elseif ($script:sync.ProbeIsPlaylist) {
                (Get-Ctl "TxtProbeTitle").Text = $script:sync.ProbeTitle
                (Get-Ctl "TxtProbeMeta").Text = $script:sync.ProbeMeta
                $lst = Get-Ctl "LstPlaylist"
                $lst.Items.Clear()
                foreach ($e in $script:sync.ProbeEntries) {
                    $cb = New-Object System.Windows.Controls.CheckBox
                    $cb.Content = $e.Title; $cb.IsChecked = $true; $cb.Tag = $e
                    $cb.Margin = New-Object System.Windows.Thickness -ArgumentList @(2, 3, 2, 3)
                    [void]$lst.Items.Add($cb)
                }
                $lst.Visibility = "Visible"
                (Get-Ctl "BtnAddPlaylist").Visibility = "Visible"
                (Get-Ctl "BtnStagePlaylist").Visibility = "Visible"
            } else {
                (Get-Ctl "TxtProbeTitle").Text = $script:sync.ProbeTitle
                (Get-Ctl "TxtProbeMeta").Text = $script:sync.ProbeMeta
                $lvS = Get-Ctl "LvStreams"
                $lvS.Items.Clear()
                foreach ($st in $script:sync.ProbeStreams) { [void]$lvS.Items.Add($st) }
                if ($script:sync.ProbeOpenStreams -and $lvS.Items.Count -gt 0) {
                    $dispTitle = if ($script:cfg.CleanTitle -ne $false) { Clean-VideoTitle ([string]$script:sync.ProbeTitle) $false } else { [string]$script:sync.ProbeTitle }
                    (Get-Ctl "TxtStreamsTitle").Text = $dispTitle
                    $chInfo = if ($script:sync.ProbeChannel) { $script:sync.ProbeChannel } else { $script:sync.ProbeUploader }
                    $dtInfo = Format-UploadDateStr ([string]$script:sync.ProbeUploadDate)
                    (Get-Ctl "TxtStreamsMeta").Text = (@($chInfo, $dtInfo, "потоков: $($lvS.Items.Count)") | Where-Object { $_ }) -join " · "
                    (Get-Ctl "ImgProbeThumb").Source = Get-ThumbBitmap ([string]$script:sync.ProbeThumbPath)
                    (Get-Ctl "ChkStreamConvert").IsChecked = $false
                    (Get-Ctl "StreamConvertOpts").Visibility = "Collapsed"
                    (Get-Ctl "StreamsPanel").Visibility = "Visible"
                }
            }
        }
        if ($script:sync.RepairText) {
            (Get-Ctl "TxtRepairStatus").Text = $script:sync.RepairText
            $script:sync.RepairText = ""
        }
        if ($script:sync.Toast -and ([DateTime]::Now - $script:sync.ToastAt).TotalSeconds -lt 4) {
            $footerStatus.Text = $script:sync.Toast
        } elseif ($script:sync.CompBusy) {
            $footerStatus.Text = $script:sync.CompStatusText
        } else {
            $footerStatus.Text = "Готово · горячая клавиша L — выбор потока"
        }
    } catch {
        $footerStatus.Text = "Ошибка UI: $($_.Exception.Message)"
    }
})
$timer.Start()

$window.Add_Closed({
    $timer.Stop()
    Stop-MihomoEngine
    foreach ($k in @($script:jobProcs.Keys)) {
        try { $script:jobProcs[$k].Kill() } catch {}
    }
})

$errLogPath = Join-Path $script:scriptDir "youtube_tv_studio_error.log"
[System.Windows.Threading.Dispatcher]::CurrentDispatcher.Add_UnhandledException({
    param($sender, $e)
    $msg = $e.Exception.ToString()
    try { [System.IO.File]::WriteAllText($errLogPath, $msg, (New-Object System.Text.UTF8Encoding -ArgumentList @($false))) } catch {}
    try { [System.Windows.MessageBox]::Show($msg, "YouTube TV Studio - Error", "OK", "Error") | Out-Null } catch {}
    $e.Handled = $true
})

$cw = [IntPtr]::Zero
try {
    Add-Type -Name Win32Hide -Namespace Native -MemberDefinition '[DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow(); [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);' -ErrorAction SilentlyContinue
    $cw = [Native.Win32Hide]::GetConsoleWindow()
    if ($cw -ne [IntPtr]::Zero) { [void][Native.Win32Hide]::ShowWindow($cw, 0) }
} catch {}

try {
    [void]$window.ShowDialog()
} catch {
    $msg = $_.Exception.ToString()
    try { [System.IO.File]::WriteAllText($errLogPath, $msg, (New-Object System.Text.UTF8Encoding -ArgumentList @($false))) } catch {}
    try { if ($cw -ne [IntPtr]::Zero) { [void][Native.Win32Hide]::ShowWindow($cw, 5) } } catch {}
    Write-Host ("[ERROR] " + $msg) -ForegroundColor Red
    try { [System.Windows.MessageBox]::Show($msg, "YouTube TV Studio - Error", "OK", "Error") | Out-Null } catch {}
    exit 1
}
