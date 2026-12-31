export type ConvertPolicy = 'never' | 'if_needed' | 'always';
export type SponsorBlockMode = 'off' | 'remove' | 'mark';
export type ContainerType = 'mkv' | 'mp4' | 'mp3' | 'm4a';
export type ProxyMode = '' | 'local' | 'mihomo_sub';
export type CookieMode = 'none' | 'file' | 'browser';
export type EncoderMode = 'auto' | 'cpu' | 'amf' | 'nvenc' | 'qsv';
export type LoopMode = 'off' | 'before_ask' | 'after_ask' | 'before_auto' | 'after_auto';
export type AudioCodec = 'auto' | 'aac' | 'ac3' | 'mp3' | 'opus';
export type LinkActionMode = 'auto' | 'prompt';

export const AUDIO_CODEC_OPTIONS: { value: AudioCodec; label: string }[] = [
  { value: 'auto', label: 'Авто (как у оригинала)' },
  { value: 'aac', label: 'AAC (AAC-LC, универсальный)' },
  { value: 'ac3', label: 'AC3 (Dolby Digital, для ТВ)' },
  { value: 'mp3', label: 'MP3 (макс. совместимость)' },
  { value: 'opus', label: 'Opus (компактный, для MKV)' },
];

export const AUDIO_BITRATES_BY_CODEC: Record<AudioCodec, number[]> = {
  auto: [0],
  aac: [0, 96, 128, 160, 192, 256, 320],
  ac3: [0, 128, 192, 256, 384, 448, 640],
  mp3: [0, 128, 160, 192, 256, 320],
  opus: [0, 64, 96, 128, 160, 192, 256],
};

export function getAudioBitrateOptions(codec: AudioCodec): { value: number; label: string }[] {
  const list = AUDIO_BITRATES_BY_CODEC[codec] || [0];
  return list.map((v) => ({ value: v, label: v === 0 ? 'Авто (как у оригинала)' : `${v} кбит/с` }));
}

export function getAudioCodecLabel(codec?: AudioCodec, bitrate?: number): string {
  const c = codec || 'auto';
  if (c === 'auto') return 'Аудио: авто';
  const br = bitrate && bitrate > 0 ? ` ${bitrate}k` : ' (авто)';
  return `${c.toUpperCase()}${br}`;
}

export interface ProfileItem {
  Id: string;
  Name: string;
  BuiltIn: boolean;
  TargetHeight: number;
  MaxFps: number;
  RequireH264: boolean;
  ConvertPolicy: ConvertPolicy;
  TvMode: boolean;
  EncoderMode: EncoderMode;
  CpuPreset: string;
  CodecVariant: string;
  SegFormat: 'none' | 'ts' | 'mp4';
  OutputContainer: ContainerType;
  MaxBitrateKbps: number;
  MaxFileGB: number;
  StrictMaxSize: boolean;
  AudioOnly: boolean;
  AudioFormat: 'mp3' | 'm4a' | 'opus';
  AudioCodec?: AudioCodec;
  AudioBitrate?: number;
  CustomArgs: string;
  Notes: string;
}

export interface AppSettings {
  TargetHeight: number;
  QualityLabel: string;
  TvMode: boolean;
  GentleMode: 'ask' | 'convert';
  LowPowerConvert: boolean;
  UseNvenc: boolean;
  EncoderMode: EncoderMode;
  CpuPreset: string;
  Fragments: number;
  MaxParallel: number;
  OutDir: string;
  CookieMode: CookieMode;
  CookieFile: string;
  CookieBrowser: string;
  ProxyMode: ProxyMode;
  ProxyUrl: string;
  SubUrl: string;
  ProxySwitchStep: number;
  BgProxySearch: boolean;
  AutoMihomoLifecycle: boolean;
  SkipMihomoOnVpn: boolean;
  AppIconId: string;
  LoopMode: LoopMode;
  ActiveProfile: string;
  CustomProfiles: ProfileItem[];
  LegacyTvMaxGB: number;
  LegacyTvContainer: 'mkv' | 'mp4';
  ProfileOverrides: Record<
    string,
    Partial<
      Pick<
        ProfileItem,
        | 'ConvertPolicy'
        | 'OutputContainer'
        | 'TargetHeight'
        | 'MaxFps'
        | 'MaxFileGB'
        | 'AudioFormat'
        | 'AudioCodec'
        | 'AudioBitrate'
        | 'CustomArgs'
      >
    >
  >;
  UseArchive: boolean;
  ArchiveFile: string;
  SponsorBlockMode: SponsorBlockMode;
  EmbedSubs: boolean;
  SubLangs: string;
  EmbedThumbnail: boolean;
  EmbedMetadata: boolean;
  CustomArgs: string;
  AutoUpdateTools: boolean;
  LinkActionMode: LinkActionMode;
  SubfolderTemplate: string;
  FilenameTemplate: string;
  CleanTitle: boolean;
}

export const PLATFORM_VERSION = '2026.12';
export const ENGINE_VERSION = 'v3.39';
export const STUDIO_VERSION = '2.13';
export const ANDROID_VERSION = '1.11';

export const BUILT_IN_PROFILES: ProfileItem[] = [
  {
    Id: 'yt_max',
    Name: 'YouTube Макс (оригинал)',
    BuiltIn: true,
    TargetHeight: 0,
    MaxFps: 0,
    RequireH264: false,
    ConvertPolicy: 'never',
    TvMode: false,
    EncoderMode: 'auto',
    CpuPreset: 'veryfast',
    CodecVariant: '',
    SegFormat: 'none',
    OutputContainer: 'mkv',
    MaxBitrateKbps: 0,
    MaxFileGB: 0,
    StrictMaxSize: false,
    AudioOnly: false,
    AudioFormat: 'mp3',
    CustomArgs: '',
    Notes: 'Максимальное качество (4K/8K, VP9/AV1/H.264, 60fps, HDR) строго без конвертации.',
  },
  {
    Id: 'yt_phone',
    Name: 'Телефон 1080p 30fps',
    BuiltIn: true,
    TargetHeight: 1080,
    MaxFps: 30,
    RequireH264: false,
    ConvertPolicy: 'never',
    TvMode: false,
    EncoderMode: 'auto',
    CpuPreset: 'veryfast',
    CodecVariant: '',
    SegFormat: 'none',
    OutputContainer: 'mp4',
    MaxBitrateKbps: 0,
    MaxFileGB: 0,
    StrictMaxSize: false,
    AudioOnly: false,
    AudioFormat: 'mp3',
    CustomArgs: '',
    Notes: 'Приоритет 1080p 30fps или ближайший ниже без конвертации; при несовместимости сохраняет в MKV.',
  },
  {
    Id: 'telegram_1080',
    Name: 'Telegram 1080p 30fps (MP4)',
    BuiltIn: true,
    TargetHeight: 1080,
    MaxFps: 30,
    RequireH264: true,
    ConvertPolicy: 'if_needed',
    TvMode: true,
    EncoderMode: 'auto',
    CpuPreset: 'veryfast',
    CodecVariant: '',
    SegFormat: 'ts',
    OutputContainer: 'mp4',
    MaxBitrateKbps: 0,
    MaxFileGB: 0,
    StrictMaxSize: false,
    AudioOnly: false,
    AudioFormat: 'mp3',
    CustomArgs: '',
    Notes: 'Приоритет MP4 H.264 1080p 30fps; ниже копирует без пережатия, иначе конвертирует.',
  },
  {
    Id: 'legacy_tv_x264',
    Name: 'Мой ТВ (PS50C490 — MKV)',
    BuiltIn: true,
    TargetHeight: 1080,
    MaxFps: 30,
    RequireH264: true,
    ConvertPolicy: 'if_needed',
    TvMode: true,
    EncoderMode: 'cpu',
    CpuPreset: 'veryfast',
    CodecVariant: 'tv_exact',
    SegFormat: 'mp4',
    OutputContainer: 'mkv',
    MaxBitrateKbps: 3800,
    MaxFileGB: 3.9,
    StrictMaxSize: true,
    AudioOnly: false,
    AudioFormat: 'mp3',
    CustomArgs: '',
    Notes: 'Проверено на 3ч18м видео: MKV, H.264 High@L4.0, 1080p 30fps CFR, до 3800k, ≤ 3.9 ГБ.',
  },
  {
    Id: 'standard',
    Name: 'Универсальный ТВ / ПК (MP4)',
    BuiltIn: true,
    TargetHeight: 1080,
    MaxFps: 30,
    RequireH264: true,
    ConvertPolicy: 'if_needed',
    TvMode: true,
    EncoderMode: 'auto',
    CpuPreset: 'veryfast',
    CodecVariant: '',
    SegFormat: 'ts',
    OutputContainer: 'mp4',
    MaxBitrateKbps: 0,
    MaxFileGB: 0,
    StrictMaxSize: false,
    AudioOnly: false,
    AudioFormat: 'mp3',
    CustomArgs: '',
    Notes: 'Быстрый GPU (AMF/NVENC/QSV) или авто, MP4 с -movie_timescale 1000.',
  },
  {
    Id: 'audio_only',
    Name: 'Только аудио (Музыка / Подкаст)',
    BuiltIn: true,
    TargetHeight: 0,
    MaxFps: 0,
    RequireH264: false,
    ConvertPolicy: 'never',
    TvMode: false,
    EncoderMode: 'auto',
    CpuPreset: 'veryfast',
    CodecVariant: '',
    SegFormat: 'none',
    OutputContainer: 'mp3',
    MaxBitrateKbps: 0,
    MaxFileGB: 0,
    StrictMaxSize: false,
    AudioOnly: true,
    AudioFormat: 'mp3',
    CustomArgs: '',
    Notes: 'Извлекает лучшую аудиодорожку в MP3/M4A с вшитой обложкой и метаданными.',
  },
];

export const DEFAULT_SETTINGS: AppSettings = {
  TargetHeight: 1080,
  QualityLabel: '1080p',
  TvMode: true,
  GentleMode: 'ask',
  LowPowerConvert: true,
  UseNvenc: false,
  EncoderMode: 'auto',
  CpuPreset: 'veryfast',
  Fragments: 4,
  MaxParallel: 3,
  OutDir: 'C:\\Users\\User\\Downloads',
  CookieMode: 'none',
  CookieFile: '',
  CookieBrowser: '',
  ProxyMode: '',
  ProxyUrl: '',
  SubUrl: '',
  ProxySwitchStep: 3,
  BgProxySearch: true,
  AutoMihomoLifecycle: true,
  SkipMihomoOnVpn: true,
  AppIconId: 'compass_k',
  LoopMode: 'off',
  ActiveProfile: 'legacy_tv_x264',
  CustomProfiles: [],
  LegacyTvMaxGB: 3.9,
  LegacyTvContainer: 'mkv',
  ProfileOverrides: {},
  UseArchive: false,
  ArchiveFile: 'youtube_tv_archive.txt',
  SponsorBlockMode: 'off',
  EmbedSubs: false,
  SubLangs: 'ru,en',
  EmbedThumbnail: false,
  EmbedMetadata: true,
  CustomArgs: '',
  AutoUpdateTools: true,
  LinkActionMode: 'auto',
  SubfolderTemplate: '{channel}',
  FilenameTemplate: '{date} - {title}',
  CleanTitle: true,
};

export function getMergedProfiles(settings: AppSettings): ProfileItem[] {
  const builtins = BUILT_IN_PROFILES.map((bp) => {
    const next: ProfileItem = { ...bp };
    if (next.Id === 'legacy_tv_x264') {
      next.OutputContainer = settings.LegacyTvContainer;
      next.MaxFileGB = settings.LegacyTvMaxGB;
      next.StrictMaxSize = settings.LegacyTvMaxGB > 0;
    }
    const ov = settings.ProfileOverrides?.[next.Id];
    if (ov) {
      if (ov.ConvertPolicy) {
        next.ConvertPolicy = ov.ConvertPolicy;
        next.TvMode = ov.ConvertPolicy !== 'never';
      }
      if (ov.OutputContainer) next.OutputContainer = ov.OutputContainer;
      if (typeof ov.TargetHeight === 'number') next.TargetHeight = ov.TargetHeight;
      if (typeof ov.MaxFps === 'number') next.MaxFps = ov.MaxFps;
      if (typeof ov.MaxFileGB === 'number') {
        next.MaxFileGB = ov.MaxFileGB;
        next.StrictMaxSize = ov.MaxFileGB > 0;
      }
      if (ov.AudioFormat) next.AudioFormat = ov.AudioFormat;
      if (ov.AudioCodec) next.AudioCodec = ov.AudioCodec;
      if (typeof ov.AudioBitrate === 'number') next.AudioBitrate = ov.AudioBitrate;
      if (typeof ov.CustomArgs === 'string') next.CustomArgs = ov.CustomArgs;
    }
    return next;
  });
  return [...builtins, ...(settings.CustomProfiles || [])];
}

export function getPolicyLabel(policy: ConvertPolicy, audioOnly?: boolean): string {
  if (audioOnly) return 'Только аудио';
  if (policy === 'never') return 'Без конвертации';
  if (policy === 'always') return 'Всегда конвертировать';
  return 'По условию';
}

export function cleanVideoTitle(raw: string, forFileName = false): string {
  if (!raw || !raw.trim()) return '';
  let text = raw
    .replace(/[\u200B-\u200F\u202A-\u202E\u2060\uFE0F]/g, '')
    .replace(/(?:https?:\/\/|www\.)\S+/gi, ' ')
    .replace(/(?:^|\s)#[^\s#.,!?;:()\[\]{}"'«»—–-]+/g, ' ')
    .replace(/#[\p{L}\p{N}_-]+/gu, ' ')
    .replace(/_/g, ' ')
    .replace(/[^\p{L}\p{N}\s.,!?;:\-–—()"'«»]/gu, ' ')
    .replace(/[()[\]{}]+\s*[()[\]{}]+/g, ' ')
    .replace(/([,!?;:])\s*\1+/g, '$1')
    .replace(/(?:\s*[-–—]\s*){2,}/g, ' - ')
    .replace(/\s{2,}/g, ' ')
    .replace(/^[\s\-–—,;:./|]+|[\s\-–—,;:./|]+$/g, '');

  if (!text) {
    text = raw.replace(/[\\/*?"<>|]/g, ' ').replace(/\s{2,}/g, ' ').trim();
  }

  if (forFileName) {
    text = text
      .replace(/:/g, ' -')
      .replace(/[\\/*?"<>|]/g, ' ')
      .replace(/["']/g, '')
      .replace(/(?:\s*[-–—]\s*){2,}/g, ' - ')
      .replace(/\s{2,}/g, ' ')
      .replace(/^[\s.\-–—_,;:]+|[\s.\-–—_,;:]+$/g, '')
      .slice(0, 130)
      .replace(/^[\s.\-–—_,;:]+|[\s.\-–—_,;:]+$/g, '');
  }

  return text || 'video';
}

export function extractDirectFileName(rawUrl: string): string {
  const trimmed = rawUrl.trim();
  if (!/^https?:\/\//i.test(trimmed)) return '';
  try {
    const pathname = decodeURIComponent(new URL(trimmed).pathname);
    const seg = pathname.split('/').pop() || '';
    const match = seg.match(/^(.+)\.(mp4|mkv|webm|avi|mov|m4v|flv|ts|m3u8|mp3|m4a|opus|ogg|wav|flac)$/i);
    if (!match) return '';
    return match[1].replace(/[\\/*?"<>|:]/g, ' ').replace(/^[\s.\-_]+|[\s.\-_]+$/g, '');
  } catch {
    return '';
  }
}

export function buildOutputPathPreview(
  settings: Pick<AppSettings, 'SubfolderTemplate' | 'FilenameTemplate' | 'CleanTitle'>,
  sampleRawTitle = '🔥 Куда исчезли рыцарские ордена? #история #shorts [HD]',
  isPlaylist = false,
  uploadDate = '2026.12.28'
): string {
  const directStem = extractDirectFileName(sampleRawTitle);
  const titleStr = directStem
    ? directStem
    : settings.CleanTitle
    ? cleanVideoTitle(sampleRawTitle, true)
    : sampleRawTitle.replace(/:/g, ' -').replace(/[\\/*?"<>|]/g, ' ').replace(/\s{2,}/g, ' ').trim() || 'video';

  const dateVal = directStem ? '' : uploadDate;
  const tokens: Record<string, string> = {
    title: titleStr,
    channel: directStem ? '' : 'Redroom',
    uploader: directStem ? '' : 'Егор Зырянов',
    date: dateVal,
    year: dateVal.slice(0, 4),
    playlist: directStem ? '' : 'Средневековье',
    index: isPlaylist ? '01' : '',
    id: directStem ? '' : 'dQw4w9WgXcQ',
    res: '1080p',
  };

  const apply = (tpl: string) =>
    Object.entries(tokens).reduce((acc, [k, v]) => acc.split(`{${k}}`).join(v), tpl);

  const subParts = (settings.SubfolderTemplate || '')
    .replace(/\\/g, '/')
    .split('/')
    .map((s) => {
      const expanded = apply(s).trim();
      return expanded ? cleanVideoTitle(expanded, true) : '';
    })
    .filter((s) => s && s !== 'video');

  const tplName = (settings.FilenameTemplate || '').trim() || '{date} - {title}';
  let fileName = apply(tplName)
    .replace(/:/g, ' -')
    .replace(/[\\/*?"<>|]/g, ' ')
    .replace(/(?:\s*[-–—]\s*){2,}/g, ' - ')
    .replace(/\s{2,}/g, ' ')
    .replace(/^[\s\-_.,]+|[\s\-_.,]+$/g, '');

  if (!fileName) fileName = titleStr;
  return subParts.length ? `${subParts.join('/')}/${fileName}.mp4` : `${fileName}.mp4`;
}

export function buildYtDlpOutputTemplate(
  settings: Pick<AppSettings, 'SubfolderTemplate' | 'FilenameTemplate'>,
  isPlaylist = false
): string {
  const mapToken = (tpl: string) =>
    tpl
      .split('{date}').join('%(upload_date>%Y.%m.%d,release_date>%Y.%m.%d|0000.00.00)s')
      .split('{year}').join('%(upload_date>%Y,release_date>%Y|0000)s')
      .split('{channel}').join('%(channel,uploader,creator|Канал)s')
      .split('{uploader}').join('%(uploader,channel,creator|Автор)s')
      .split('{title}').join('%(title).120s')
      .split('{playlist}').join('%(playlist_title,channel,uploader|Видео)s')
      .split('{index}').join('%(playlist_index&{:02d}|)s')
      .split('{id}').join('%(id)s')
      .split('{res}').join('%(height&{}p|)s');

  const subTpl = (settings.SubfolderTemplate || '').trim().replace(/\\/g, '/').replace(/^\/+|\/+$/g, '');
  const rawNameTpl = (settings.FilenameTemplate || '').trim() || '{date} - {title}';
  const nameTpl = isPlaylist && !rawNameTpl.includes('{index}') ? `{index} - ${rawNameTpl}` : rawNameTpl;
  const fullTpl = subTpl ? `${subTpl}/${nameTpl}.%(ext)s` : `${nameTpl}.%(ext)s`;
  return mapToken(fullTpl);
}

export function buildYtDlpCommand(opts: {
  url: string;
  isPlaylist: boolean;
  profile: ProfileItem;
  settings: AppSettings;
  sectionRange: string;
  splitChapters: boolean;
  sponsorBlock: SponsorBlockMode;
  useArchive: boolean;
  embedSubs: boolean;
  embedThumbnail: boolean;
  embedMetadata: boolean;
  extraArgs: string;
}): string {
  const { url, isPlaylist, profile, settings, sectionRange, splitChapters, sponsorBlock, useArchive, embedSubs, embedThumbnail, embedMetadata, extraArgs } = opts;
  const parts: string[] = ['yt-dlp'];

  parts.push('--remote-components ejs:github');
  parts.push(`-N ${settings.Fragments}`);
  if (!isPlaylist) parts.push('--no-playlist');

  if (settings.ProxyMode === 'local' && settings.ProxyUrl.trim()) {
    parts.push(`--proxy "${settings.ProxyUrl.trim()}"`);
  }
  if (settings.ProxyMode !== 'mihomo_sub') {
    if (settings.CookieMode === 'file' && settings.CookieFile.trim()) {
      parts.push(`--cookies "${settings.CookieFile.trim()}"`);
    } else if (settings.CookieMode === 'browser' && settings.CookieBrowser.trim()) {
      parts.push(`--cookies-from-browser ${settings.CookieBrowser.trim()}`);
    }
  }

  if (profile.AudioOnly) {
    const af = profile.AudioFormat || 'mp3';
    parts.push('-f "bestaudio/best"');
    parts.push(`-x --audio-format ${af} --audio-quality 0`);
  } else {
    const h = profile.TargetHeight > 0 ? `[height<=${profile.TargetHeight}]` : '';
    const fps = profile.MaxFps > 0 ? `[fps<=${profile.MaxFps + 1}]` : '';
    const fmt = profile.RequireH264
      ? `bv*${h}${fps}[vcodec^=avc1][dynamic_range!=HDR10]+ba[ext=m4a]/bv*${h}${fps}+ba/b${h}/bv*+ba/b`
      : `bv*${h}${fps}+ba/bv*${h}+ba/b${h}/bv*+ba/b`;
    parts.push(`-f "${fmt}"`);
    const cont = profile.OutputContainer === 'mkv' ? 'mkv' : 'mp4';
    parts.push(`--merge-output-format ${cont}`);
    if (cont === 'mp4') {
      parts.push('--postprocessor-args "Merger:-movie_timescale 1000"');
    }
    const aCodec = profile.AudioCodec || 'auto';
    if (aCodec !== 'auto') {
      const ffCodec = aCodec === 'mp3' ? 'libmp3lame' : aCodec === 'opus' ? 'libopus' : aCodec;
      const br = profile.AudioBitrate && profile.AudioBitrate > 0 ? ` -b:a ${profile.AudioBitrate}k` : '';
      const extraAudio =
        aCodec === 'ac3'
          ? ' -ac 2 -ar 48000'
          : aCodec === 'mp3'
          ? ' -ac 2 -ar 44100'
          : aCodec === 'aac'
          ? ' -profile:a aac_low -ac 2 -ar 48000'
          : '';
      parts.push(`--postprocessor-args "ffmpeg:-c:v copy -c:a ${ffCodec}${extraAudio}${br}"`);
    }
  }

  if (useArchive) {
    parts.push(`--download-archive "${settings.ArchiveFile || 'youtube_tv_archive.txt'}"`);
  }
  if (sponsorBlock === 'remove') {
    parts.push('--sponsorblock-remove all');
  } else if (sponsorBlock === 'mark') {
    parts.push('--sponsorblock-mark all');
  }
  const cleanSec = sectionRange.trim();
  if (cleanSec) {
    const secVal = cleanSec.startsWith('*') ? cleanSec : `*${cleanSec}`;
    parts.push(`--download-sections "${secVal}" --force-keyframes-at-cuts`);
  }
  if (splitChapters) parts.push('--split-chapters');

  if (embedSubs && !profile.AudioOnly) {
    parts.push(`--write-subs --write-auto-subs --embed-subs --sub-langs "${settings.SubLangs || 'ru,en'}"`);
  }
  if (embedThumbnail || profile.AudioOnly) parts.push('--embed-thumbnail');
  if (embedMetadata || profile.AudioOnly) parts.push('--embed-metadata');

  const combined = [settings.CustomArgs, profile.CustomArgs, extraArgs].map((x) => x.trim()).filter(Boolean).join(' ');
  if (combined) parts.push(combined);

  const outTpl = buildYtDlpOutputTemplate(settings, isPlaylist);
  parts.push(`-o "${outTpl}"`);
  parts.push(`-- "${url.trim() || 'https://www.youtube.com/watch?v=VIDEO_ID'}"`);

  return parts.join(' \\\n  ');
}
